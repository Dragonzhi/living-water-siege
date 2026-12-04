extends Control
## 竖屏局内操控盘按键：直接绘制宣纸雕版样式，按 pointer/touch index 独立跟踪，
## 因此四门、引水阀与守望令可以真正多指同时按住，不依赖鼠标模拟。

signal pad_pressed(id: StringName)
signal pad_released(id: StringName)

enum Kind { GATE, VALVE, SKILL }

const PAPER_DAY := Color("#F4EFE6")
const PAPER_NIGHT := Color("#16202A")
const INK_DAY := Color("#1A2026")
const INK_NIGHT := Color("#EFE8DA")
const MUTED_DAY := Color("#6C747B")
const MUTED_NIGHT := Color("#8998A6")
const CRIMSON := Color("#B83B2A")
const CRIMSON_DEEP := Color("#93281C")
const CRIMSON_NIGHT := Color("#D65442")
const TEAL_DAY := Color("#276870")
const TEAL_NIGHT := Color("#4EA3AC")
const PAPER_LIGHT := Color("#F7F1E4")

var kind: Kind = Kind.GATE
var button_id: StringName = &""
var main_text: String = ""
var sub_text: String = ""
var night_mode: bool = false
var active: bool = false
var available: bool = true
var charge: float = 1.0
var main_font_size: int = 52
var sub_font_size: int = 28

var _pressed: bool = false
var _touches: Dictionary = {}
var _last_touch_msec: int = -10000


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = false


func setup(
	p_kind: Kind,
	p_id: StringName,
	p_main: String,
	p_sub: String,
	p_night: bool,
	p_main_size: int,
	p_sub_size: int
) -> void:
	kind = p_kind
	button_id = p_id
	main_text = p_main
	sub_text = p_sub
	night_mode = p_night
	main_font_size = p_main_size
	sub_font_size = p_sub_size
	queue_redraw()


func set_state(p_active: bool, p_available: bool, p_charge: float = 1.0) -> void:
	var next_charge := clampf(p_charge, 0.0, 1.0)
	if active == p_active and available == p_available and is_equal_approx(charge, next_charge):
		return
	active = p_active
	available = p_available
	charge = next_charge
	queue_redraw()


func set_night_mode(value: bool) -> void:
	if night_mode == value:
		return
	night_mode = value
	queue_redraw()


func release_all() -> void:
	_touches.clear()
	if _pressed:
		_pressed = false
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		_last_touch_msec = Time.get_ticks_msec()
		if touch.pressed:
			if _touches.has(touch.index):
				accept_event()
				return
			_touches[touch.index] = true
			_set_pressed(true)
		else:
			if not _touches.has(touch.index):
				return
			_touches.erase(touch.index)
			if _touches.is_empty():
				_set_pressed(false)
		accept_event()
		return
	if event is InputEventMouseButton:
		# 触屏浏览器通常把触摸补发成鼠标事件；若同一时刻已收到原生触摸就忽略补发，
		# 反之（GUI 只收到鼠标）仍能正常按下，避免移动端整块操控盘失灵。
		if Time.get_ticks_msec() - _last_touch_msec < 600:
			return
		var mouse := event as InputEventMouseButton
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse.pressed:
			_set_pressed(true)
		elif _pressed:
			_set_pressed(false)
		accept_event()


func _set_pressed(value: bool) -> void:
	if _pressed == value:
		return
	_pressed = value
	queue_redraw()
	if value:
		pad_pressed.emit(button_id)
	else:
		pad_released.emit(button_id)


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 4.0 or h <= 4.0:
		return
	var bg := PAPER_NIGHT if night_mode else PAPER_DAY
	var ink := INK_NIGHT if night_mode else INK_DAY
	var muted := MUTED_NIGHT if night_mode else MUTED_DAY
	var border := Color(0.91, 0.87, 0.80, 0.22) if night_mode else Color(0.10, 0.125, 0.15, 0.30)
	var inner := Color(0.91, 0.87, 0.80, 0.09) if night_mode else Color(0.10, 0.125, 0.15, 0.10)
	var press_tint := Color(0.84, 0.30, 0.22, 0.16) if not night_mode else Color(0.84, 0.33, 0.26, 0.24)
	var teal := TEAL_NIGHT if night_mode else TEAL_DAY

	if kind == Kind.SKILL:
		var base := CRIMSON_DEEP if not _pressed else CRIMSON_DEEP.darkened(0.16)
		if night_mode:
			base = CRIMSON_NIGHT.darkened(0.18) if _pressed else CRIMSON_DEEP
		bg = base
		border = CRIMSON
		inner = Color(1.0, 0.97, 0.92, 0.40)
	elif kind == Kind.VALVE and active:
		bg = Color(teal.r, teal.g, teal.b, 0.16)
		border = teal
	elif _pressed:
		bg = bg.lerp(press_tint, 0.35)
		border = CRIMSON

	draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), bg, true)
	if kind == Kind.SKILL and charge > 0.001:
		var fill_h: float = maxf(0.0, (h - 6.0) * charge)
		draw_rect(
			Rect2(3.0, h - 3.0 - fill_h, w - 6.0, fill_h),
			Color(1.0, 0.91, 0.76, 0.20),
			true
		)
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), border, false, 1.0)
	draw_rect(Rect2(3.0, 3.0, w - 6.0, h - 6.0), inner, false, 1.0)

	var serif := ThemePalette.serif_font()
	var mono := ThemePalette.mono_font()
	if kind == Kind.SKILL:
		var text := main_text
		var font := serif
		var text_color := PAPER_LIGHT
		var step: float = float(main_font_size) * 1.22
		var total: float = step * float(text.length()) - (step - float(main_font_size))
		var start_y: float = (h - total) * 0.5 + font.get_ascent(main_font_size)
		for i in range(text.length()):
			var char := text.substr(i, 1)
			var char_size: Vector2 = font.get_string_size(char, HORIZONTAL_ALIGNMENT_CENTER, -1, main_font_size)
			draw_string(
				font,
				Vector2((w - char_size.x) * 0.5, start_y + step * float(i)),
				char,
				HORIZONTAL_ALIGNMENT_CENTER,
				font.get_string_size(char, HORIZONTAL_ALIGNMENT_CENTER, -1, main_font_size).x,
				main_font_size,
				text_color
			)
		if sub_text != "":
			var sub_size := font.get_string_size(sub_text, HORIZONTAL_ALIGNMENT_CENTER, -1, sub_font_size)
			draw_string(
				serif,
				Vector2((w - sub_size.x) * 0.5, h - 16.0),
				sub_text,
				HORIZONTAL_ALIGNMENT_CENTER,
				sub_size.x,
				sub_font_size,
				Color(1.0, 0.95, 0.86, 0.82)
			)
		return

	var main_font := serif if kind == Kind.GATE else mono
	var sub_font := mono if kind == Kind.GATE else serif
	var main_color := ink
	var sub_color := muted
	if kind == Kind.VALVE and active:
		main_color = teal
		sub_color = teal
	if not available:
		main_color = muted
		sub_color = Color(muted.r, muted.g, muted.b, 0.62)
	var main_size: int = main_font_size
	var sub_size_px: int = sub_font_size
	var main_metrics := main_font.get_string_size(main_text, HORIZONTAL_ALIGNMENT_CENTER, -1, main_size)
	var sub_metrics := sub_font.get_string_size(sub_text, HORIZONTAL_ALIGNMENT_CENTER, -1, sub_size_px)
	var gap: float = 4.0
	var total_h: float = main_metrics.y + gap + sub_metrics.y
	var top: float = (h - total_h) * 0.5
	draw_string(
		main_font,
		Vector2((w - main_metrics.x) * 0.5, top + main_font.get_ascent(main_size)),
		main_text,
		HORIZONTAL_ALIGNMENT_CENTER,
		main_metrics.x,
		main_size,
		main_color
	)
	draw_string(
		sub_font,
		Vector2((w - sub_metrics.x) * 0.5, top + main_metrics.y + gap + sub_font.get_ascent(sub_size_px)),
		sub_text,
		HORIZONTAL_ALIGNMENT_CENTER,
		sub_metrics.x,
		sub_size_px,
		sub_color
	)
