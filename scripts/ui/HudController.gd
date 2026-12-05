class_name HudController
extends Control
## 宣纸无框 HUD：把中轴线完整让给南北河道。
## 左上：图标 + 双细轨 + 圆环潮汐；右上：等宽计时 + 三枚圆形 SVG 系统键；
## 左下：小方印 + 单行墨字战报；开局只留 2 秒竖排印章标题。

signal pause_requested
signal restart_requested
signal next_level_requested
signal menu_requested
signal skill_requested
signal help_toggled(open: bool)
signal gate_requested(gate_id: StringName)
signal valve_requested(valve_id: StringName)

const HUD_MORALE := preload("res://assets/icons/hud_morale.svg")
const HUD_PADDY := preload("res://assets/icons/hud_paddy.svg")
const HUD_TIDE_RISE := preload("res://assets/icons/hud_tide_rise.svg")
const HUD_TIDE_FLAT := preload("res://assets/icons/hud_tide_flat.svg")
const HUD_TIDE_EBB := preload("res://assets/icons/hud_tide_ebb.svg")
const HUD_PAUSE := preload("res://assets/icons/hud_pause.svg")
const HUD_RESTART := preload("res://assets/icons/hud_restart.svg")
const HUD_HELP := preload("res://assets/icons/hud_help.svg")
const TouchPadButton := preload("res://scripts/ui/TouchPadButton.gd")

const MORALE_COLOR := Color("#C23B2B")
const PADDY_COLOR := Color("#C89B3C")

## 竖屏操控盘：与 390px 物理宽对齐的逻辑尺寸（1280 逻辑宽 / 390 物理宽 ≈ 3.282）。
const PAD_KEY := 144.0
const PAD_GAP := 12.0
const PAD_CROSS := PAD_KEY * 3.0 + PAD_GAP * 2.0
const PAD_PLAQUE_W := 168.0
const PAD_CAPTION_H := 30.0
const PAD_BOTTOM := 171.0
const PAD_HEIGHT := 510.0
const PAD_TOP := PAD_BOTTOM + PAD_HEIGHT


class HudMeter extends Control:
	## 纯平锐角细进度轨：底色 + 实色填充 + 3 道极细等分刻度，无圆角大灰壳。
	var max_value: float = 100.0
	var value: float = 0.0
	var fill_color: Color = Color.WHITE
	var track_color: Color = Color(0.1, 0.12, 0.15, 0.16)
	var tick_color: Color = Color(0.1, 0.12, 0.15, 0.32)
	var track_height: float = 4.0
	## 受击延迟白条：主红条先截断，暖白残影停留 0.20s 后平滑缩回。
	var ghost_ratio: float = -1.0
	var ghost_hold: float = 0.0
	var flash_timer: float = 0.0
	var _ghost_active: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		custom_minimum_size = Vector2(60.0, 8.0)
		set_process(false)

	func set_value(p_value: float, p_max: float = max_value) -> void:
		max_value = maxf(0.001, p_max)
		value = clampf(p_value, 0.0, max_value)
		queue_redraw()

	func set_colors(p_fill: Color, p_track: Color, p_tick: Color) -> void:
		fill_color = p_fill
		track_color = p_track
		tick_color = p_tick
		queue_redraw()

	func play_hit(p_old_value: float, p_new_value: float, p_max_value: float, delta: float) -> void:
		var maxv: float = maxf(0.001, p_max_value)
		var old_ratio: float = clampf(p_old_value / maxv, 0.0, 1.0)
		var new_ratio: float = clampf(p_new_value / maxv, 0.0, 1.0)
		set_value(p_new_value, maxv)
		if delta < -0.001 and old_ratio > new_ratio + 0.001:
			ghost_ratio = old_ratio
			ghost_hold = 0.20
			_ghost_active = true
		elif delta > 0.001:
			flash_timer = 0.34
		if _ghost_active or flash_timer > 0.0:
			set_process(true)
		queue_redraw()

	func _process(delta: float) -> void:
		if _ghost_active:
			if ghost_hold > 0.0:
				ghost_hold = maxf(0.0, ghost_hold - delta)
			else:
				var target: float = clampf(value / maxf(0.001, max_value), 0.0, 1.0)
				ghost_ratio = move_toward(ghost_ratio, target, delta * 0.62)
				if ghost_ratio <= target + 0.001:
					ghost_ratio = target
					_ghost_active = false
		if flash_timer > 0.0:
			flash_timer = maxf(0.0, flash_timer - delta)
		if not _ghost_active and flash_timer <= 0.0:
			set_process(false)
		queue_redraw()

	func _draw() -> void:
		var h: float = minf(track_height, size.y)
		var y: float = (size.y - h) * 0.5
		draw_rect(Rect2(0.0, y, size.x, h), track_color, true)
		var ratio: float = clampf(value / maxf(0.001, max_value), 0.0, 1.0)
		if _ghost_active and ghost_ratio > ratio:
			draw_rect(
				Rect2(0.0, y, size.x * ghost_ratio, h),
				Color(1.0, 0.945, 0.855, 0.5),
				true
			)
		if ratio > 0.0:
			draw_rect(Rect2(0.0, y, size.x * ratio, h), fill_color, true)
		if flash_timer > 0.0:
			# 士气回升：整条红轨一次短促朱砂高光。
			var glow: float = clampf(flash_timer / 0.34, 0.0, 1.0)
			draw_rect(
				Rect2(0.0, y, size.x, h),
				Color(0.86, 0.27, 0.19, 0.48 * glow),
				true
			)
		for step in [0.25, 0.5, 0.75]:
			var x: float = size.x * float(step)
			draw_line(Vector2(x, y), Vector2(x, y + h), tick_color, 1.0)


class TideRing extends Control:
	## 38px 无底色圆环潮汐指示器：外圈 2px 细弧绘倒计时，中心只放潮汐图标。
	var phase_id: StringName = &"normal"
	var tint: Color = Color("#5B7C8A")
	var progress: float = 0.0
	var enabled: bool = false
	var warning: bool = false
	var icon: Texture2D = null
	var _time: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(38.0, 38.0)
		mouse_filter = Control.MOUSE_FILTER_PASS

	func set_state(p_phase: StringName, p_tint: Color, p_progress: float, p_enabled: bool, p_warning: bool, p_icon: Texture2D) -> void:
		phase_id = p_phase
		tint = p_tint
		progress = clampf(p_progress, 0.0, 1.0)
		enabled = p_enabled
		warning = p_warning
		icon = p_icon
		queue_redraw()

	func _process(delta: float) -> void:
		_time += delta
		if warning:
			queue_redraw()
		elif enabled and phase_id == &"high":
			queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var radius: float = minf(size.x, size.y) * 0.5 - 2.5
		var alpha: float = 1.0
		if warning:
			alpha = 0.72 + 0.28 * (0.5 + 0.5 * sin(_time * 9.5))
		draw_arc(c, radius, 0.0, TAU, 56, Color(tint.r, tint.g, tint.b, 0.20 * alpha), 2.0, true)
		if enabled and progress > 0.001:
			var start: float = -PI * 0.5
			draw_arc(
				c,
				radius,
				start,
				start + TAU * progress,
				56,
				Color(tint.r, tint.g, tint.b, 0.88 * alpha),
				2.0,
				true
			)
		if icon != null:
			var side: float = minf(size.x, size.y) * 0.47
			var icon_color := Color(tint.r, tint.g, tint.b, (1.0 if enabled else 0.82) * alpha)
			draw_texture_rect(icon, Rect2(c - Vector2(side, side) * 0.5, Vector2(side, side)), false, icon_color)


class MoraleLink extends Control:
	## 望楼→左上角士气条末端的 2.5px 稻金抛物线流光，0.40 秒抵达；抵达瞬间发声。
	const TRAIL_SPAN: float = 0.32
	const FADE_TIME: float = 0.14

	var start: Vector2 = Vector2.ZERO
	var target: Vector2 = Vector2.ZERO
	var control: Vector2 = Vector2.ZERO
	var main_color: Color = Color.WHITE
	var tail_color: Color = Color.WHITE
	var elapsed: float = 0.0
	var duration: float = 0.40
	var morale_up: bool = true
	var _impact_played: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		set_process(true)

	func setup(p_start: Vector2, p_target: Vector2, p_morale_up: bool, p_viewport_size: Vector2) -> void:
		start = p_start
		target = p_target
		morale_up = p_morale_up
		var bounds: Vector2 = p_viewport_size
		if bounds.x < 1.0 or bounds.y < 1.0:
			bounds = get_viewport_rect().size
		# 控制点钳在屏幕安全区内：端点都在屏内时，弧线整体不会越过顶边。
		control = Vector2(
			lerpf(start.x, target.x, 0.52),
			clampf(minf(start.y, target.y) + 14.0, 22.0, maxf(22.0, bounds.y - 24.0))
		)
		if morale_up:
			main_color = ThemePalette.CRIMSON_LIGHT
			tail_color = ThemePalette.CRIMSON
		else:
			main_color = ThemePalette.AMBER_LIGHT
			tail_color = Color("#BFE8E6")

	func _process(delta: float) -> void:
		elapsed += delta
		# 抵达红条末端的同一帧发声，与延迟白条、数字弹跳同步。
		if not _impact_played and elapsed >= duration:
			_impact_played = true
			AudioManager.play_morale_hit(morale_up)
		if elapsed >= duration + FADE_TIME:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		var head: float = clampf(elapsed / maxf(0.01, duration), 0.0, 1.0)
		if head <= 0.001:
			return
		# 飞行中只保留 0.32 段行进尾迹；抵达后 0.14 秒收拢淡出。
		var fade: float = clampf((elapsed - duration) / FADE_TIME, 0.0, 1.0)
		var alpha_scale: float = 1.0 - fade
		var tail: float = maxf(0.0, head - TRAIL_SPAN)
		if fade > 0.0:
			tail = lerpf(tail, head, fade)
		var steps := 18
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		var rim_colors := PackedColorArray()
		points.resize(steps + 1)
		colors.resize(steps + 1)
		rim_colors.resize(steps + 1)
		for i in range(steps + 1):
			var weight: float = float(i) / float(steps)
			points[i] = _bezier(lerpf(tail, head, weight))
			var color: Color = tail_color.lerp(main_color, weight)
			color.a = alpha_scale * pow(weight, 0.85)
			colors[i] = color
			# 宣纸底上的稻金过淡：先铺一道半透明墨线作轮廓，再叠金色主线。
			var rim := ThemePalette.INK
			rim.a = 0.28 * alpha_scale * pow(weight, 0.90)
			rim_colors[i] = rim
		draw_polyline_colors(points, rim_colors, 3.4, true)
		draw_polyline_colors(points, colors, 2.5, true)
		if alpha_scale > 0.001:
			var head_pos: Vector2 = _bezier(head)
			draw_circle(head_pos, 7.0, ThemePalette.with_alpha(main_color, 0.16 * alpha_scale))
			draw_circle(head_pos, 3.5, ThemePalette.with_alpha(ThemePalette.INK, 0.30 * alpha_scale))
			draw_circle(head_pos, 2.4, ThemePalette.with_alpha(main_color, alpha_scale))
			draw_circle(head_pos, 1.0, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.95 * alpha_scale))

	func _bezier(t: float) -> Vector2:
		var u: float = 1.0 - t
		return u * u * start + 2.0 * u * t * control + t * t * target


class RoundIconButton extends Button:
	## 与主界面同源的 1.9px 线性 SVG 圆钮：视觉 36px，控件 48px 透明热区。
	var icon_texture: Texture2D = null
	var surface_color: Color = Color(0.957, 0.933, 0.882, 0.90)
	var border_color: Color = Color(0.102, 0.125, 0.149, 0.14)
	var icon_color: Color = Color("#1A2026")
	var accent_color: Color = Color("#8E241B")
	var active: bool = false
	var icon_side: float = 19.0

	func _ready() -> void:
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(48.0, 48.0)
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func set_icon_texture(value: Texture2D) -> void:
		icon_texture = value
		queue_redraw()

	func set_colors(p_surface: Color, p_border: Color, p_icon: Color, p_accent: Color) -> void:
		surface_color = p_surface
		border_color = p_border
		icon_color = p_icon
		accent_color = p_accent
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var radius: float = minf(19.0, minf(size.x, size.y) * 0.375)
		var hovered: bool = is_hovered() or is_pressed()
		var bg: Color = surface_color
		if hovered:
			bg = bg.lerp(accent_color, 0.10)
		var ring: Color = accent_color if (hovered or active) else border_color
		draw_circle(c, radius, bg, true, -1.0, true)
		draw_arc(c, radius, 0.0, TAU, 48, ring, 1.0, true)
		if icon_texture != null:
			var side: float = icon_side
			draw_texture_rect(
				icon_texture,
				Rect2(c - Vector2(side, side) * 0.5, Vector2(side, side)),
				false,
				icon_color
			)


var _network: WaterNetwork = null
var _watchtower: WatchtowerScout = null
var _elapsed: float = 0.0
var _level_chapter: String = ""
var _level_name: String = ""
var _level_objective: String = ""
var _endless_mode: bool = false
var _night_mode: bool = false
var _built: bool = false
var _has_next: bool = false
var _next_label: String = ""

var _status_panel: PanelContainer
var _control_panel: PanelContainer
var _night_labels: NightWorldLabels
var _modal_root: Control
var _safe_margin: MarginContainer
var _ui_stage: Control
var _time_label: Label
var _wave_label: Label
var _morale_bar: HudMeter
var _morale_value: Label
var _rice_bar: HudMeter
var _rice_value: Label
var _morale_icon: TextureRect
var _paddy_icon: TextureRect
var _morale_row: HBoxContainer
var _rice_row: HBoxContainer
var _morale_link_layer: Control
var _morale_bounce_tween: Tween
var _morale_icon_tween: Tween
var _tide_panel: TideRing
var _pause_button: RoundIconButton
var _restart_button: RoundIconButton
var _skill_button: Button
var _skill_bar: ProgressBar
var _skill_ready_visual: bool = false
var _is_portrait: bool = false
var _touch_pad: Control
var _touch_pad_buttons: Dictionary = {}
var _touch_pad_skill: TouchPadButton
var _touch_pad_tween: Tween = null
var _touch_pad_visible: bool = false
var _end_visible: bool = false
var _tide_warning: bool = false
var _tide_pulse: float = 0.0
var _tide_banner_root: PanelContainer
var _tide_banner_title: Label
var _tide_banner_sub: Label
var _tide_banner_tween: Tween = null

var _help_button: RoundIconButton
var _help_overlay: Control
var _help_folio: PanelContainer
var _help_eyebrow: Label
var _help_summary: Label
var _help_close_button: Button
var _help_key_caps: Dictionary = {}
var _help_visible: bool = false
var _help_opened_msec: int = 0
var _key_hint_buttons: Array[Button] = []

var _pause_overlay: Control
var _pause_level_label: Label
var _pause_resume_button: Button
var _pause_restart_button: Button
var _pause_keys_button: Button
var _pause_menu_button: Button

var _tutorial_root: Control
var _tutorial_card: PanelContainer
var _tutorial_heading: Label
var _tutorial_label: Label
var _tutorial_continue: Button
var _tutorial_skip: Button
var _tutorial_anchor: Vector2
var _tutorial_note: Dictionary = {}
var _tutorial_queue: Array[Dictionary] = []
var _tutorial_seen: Dictionary = {}
var _tutorial_enabled: bool = false
var _tutorial_steps: Array[Dictionary] = []
var _tutorial_index: int = -1
var _tutorial_active: bool = false

var _end_overlay: Control
var _end_seal_panel: PanelContainer
var _end_seal_label: Label
var _end_badge_label: Label
var _end_title_label: Label
var _end_desc_label: Label
var _end_stat_values: Array[Label] = []
var _end_stat_captions: Array[Label] = []
var _end_next_button: Button
var _end_restart_button: Button
var _end_menu_button: Button

var _toast_root: PanelContainer
var _toast_row: HBoxContainer
var _toast_seal_panel: PanelContainer
var _toast_seal: Label
var _toast_title: Label
var _toast_text: Label
var _toast_queue: Array[Dictionary] = []
var _toast_busy: bool = false
var _toast_tween: Tween = null
var _end_tween: Tween = null

var _intro_node: Control = null
var _intro_tween: Tween = null

var _shown_morale: int = -1
var _shown_rice: int = -1
var _shown_wave: int = -1
var _last_tide_key: String = ""
var _paused: bool = false

# 昼 / 夜两套 UI 色，构建时统一取用
var _c_panel: Color = ThemePalette.PAPER_LIGHT
var _c_panel_alt: Color = ThemePalette.PAPER_DEEP
var _c_border: Color = ThemePalette.INK
var _c_text: Color = ThemePalette.INK
var _c_text_soft: Color = ThemePalette.INK_SOFT
var _c_text_mist: Color = ThemePalette.INK_MIST
var _c_accent: Color = ThemePalette.CRIMSON
var _c_accent_deep: Color = ThemePalette.CRIMSON_DEEP
var _c_rice: Color = ThemePalette.RIPE.darkened(0.28)
var _c_bar_bg: Color = ThemePalette.INK
var _c_button_bg: Color = ThemePalette.PAPER_LIGHT
var _c_button_text: Color = ThemePalette.INK
var _c_button_hover: Color = ThemePalette.INK
var _c_button_hover_text: Color = ThemePalette.PAPER_LIGHT
var _c_veil: Color = Color(0.06, 0.08, 0.1, 0.7)
var _c_tile_bg: Color = ThemePalette.PAPER_DEEP
var _c_shadow: Color = Color(0.094, 0.118, 0.141, 0.2)
var _c_toast_outline: Color = ThemePalette.PAPER_LIGHT


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_palette()
	_build_safe_shell()
	_bind_modal_layer()
	_rebuild_ui()
	_built = true
	resized.connect(_apply_responsive_layout)
	get_viewport().size_changed.connect(_on_viewport_resized)
	call_deferred("_apply_safe_area")
	call_deferred("_apply_responsive_layout")


func _input(event: InputEvent) -> void:
	## 军情弹窗打开时优先吞掉 P / Esc 关闭，不再触发暂停菜单。
	if not _help_visible:
		return
	if event is InputEventKey and event.is_action_pressed("pause_game"):
		_set_help_visible(false)
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	if _touch_pad_tween != null and _touch_pad_tween.is_valid():
		_touch_pad_tween.kill()
	_touch_pad_tween = null
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()


func prepare_scene_exit() -> void:
	## 场景重载前主动收束 HUD 上的 Tween 与临时节点，避免旧 UI 在释放后回写。
	_toast_queue.clear()
	_toast_busy = false
	if _morale_bounce_tween != null and _morale_bounce_tween.is_valid():
		_morale_bounce_tween.kill()
	_morale_bounce_tween = null
	if _morale_icon_tween != null and _morale_icon_tween.is_valid():
		_morale_icon_tween.kill()
	_morale_icon_tween = null
	if _morale_link_layer != null:
		for child in _morale_link_layer.get_children():
			_morale_link_layer.remove_child(child)
			child.queue_free()
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = null
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	_end_tween = null
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()
	_tide_banner_tween = null
	_hide_tutorial()
	_clear_intro()
	_set_help_visible(false)
	if _toast_root != null and is_instance_valid(_toast_root):
		_toast_root.visible = false
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		_pause_overlay.visible = false
	if _end_overlay != null and is_instance_valid(_end_overlay):
		_end_overlay.visible = false
	if _tide_banner_root != null and is_instance_valid(_tide_banner_root):
		_tide_banner_root.visible = false
	_paused = false


func _process(delta: float) -> void:
	if _tutorial_root != null and _tutorial_root.visible:
		_layout_tutorial_card()
		_tutorial_root.queue_redraw()
	if _time_label != null:
		var time_text := _format_time(_elapsed)
		if _time_label.text != time_text:
			_time_label.text = time_text
	if _tide_panel != null:
		if _tide_warning:
			_tide_pulse += delta
			var pulse: float = 0.72 + 0.28 * (0.5 + 0.5 * sin(_tide_pulse * 9.5))
			_tide_panel.modulate = Color(1.0, 1.0, 1.0, pulse)
		else:
			_tide_panel.modulate = Color.WHITE


func set_night_mode(enabled: bool) -> void:
	if _night_mode == enabled:
		return
	_night_mode = enabled
	_apply_palette()
	if _built:
		_rebuild_ui()


func set_level_info(chapter: String, level_name: String, objective: String, endless: bool = false) -> void:
	_level_chapter = chapter
	_level_name = level_name
	_level_objective = objective
	_endless_mode = endless
	_refresh_level_texts()


func set_control_hints(network: WaterNetwork) -> void:
	_network = network
	if _network != null and _morale_bar != null:
		_morale_bar.max_value = _network.morale_max
	if _night_labels != null:
		_night_labels.set_context(_network, _watchtower)
	_setup_tutorial()
	_refresh_level_texts()
	_refresh_touch_pad_labels()
	_update_touch_pad_state()


func set_watchtower(tower: WatchtowerScout) -> void:
	_watchtower = tower
	if _night_labels != null:
		_night_labels.set_context(_network, _watchtower)


func configure_end_actions(has_next: bool, next_label: String) -> void:
	_has_next = has_next
	_next_label = next_label
	if _end_next_button != null:
		_end_next_button.text = next_label if next_label != "" else "下一关"
		_end_next_button.visible = has_next


func set_paused(paused: bool) -> void:
	_paused = paused
	if _pause_overlay != null:
		_pause_overlay.visible = paused
	if paused:
		# 暂停菜单接管时只收起军情页，不触发「军情关闭 → 解除暂停」的回退。
		_set_help_visible(false, false)
		if _pause_resume_button != null and is_instance_valid(_pause_resume_button):
			_pause_resume_button.grab_focus()
	_refresh_touch_pad_visibility()


func update_runtime(network: WaterNetwork, elapsed: float, morale: float, wave_number: int) -> void:
	_network = network
	_elapsed = elapsed
	var max_morale: float = network.morale_max if network != null else 100.0
	var morale_int: int = int(round(clampf(morale, 0.0, max_morale)))
	if morale_int != _shown_morale:
		_shown_morale = morale_int
		_morale_bar.set_value(float(morale_int), max_morale)
		_morale_value.text = "%d%%" % int(round(morale_int / maxf(1.0, max_morale) * 100.0))
	var rice: float = network.get_average_maturity() if network != null else 0.0
	var rice_int: int = int(round(clampf(rice, 0.0, 100.0)))
	if rice_int != _shown_rice:
		_shown_rice = rice_int
		_rice_bar.set_value(float(rice_int), 100.0)
		_rice_value.text = "%d%%" % rice_int
	if wave_number != _shown_wave:
		_shown_wave = wave_number
		_wave_label.text = _chapter_tag_text(wave_number)
	_update_skill_state(network)
	_update_touch_pad_state()


func play_morale_link(world_start: Vector2, morale_delta: float) -> void:
	## 望楼世界坐标 → 视口坐标 → 士气条红条当前末端；弧线走高处方留白，不压城堡主体。
	if _morale_link_layer == null or _morale_bar == null or not is_instance_valid(_morale_bar):
		return
	var canvas_start: Vector2 = get_viewport().get_canvas_transform() * world_start
	var bar_transform: Transform2D = _morale_bar.get_global_transform_with_canvas()
	var ratio: float = clampf(_morale_bar.value / maxf(0.001, _morale_bar.max_value), 0.0, 1.0)
	var track_h: float = minf(_morale_bar.track_height, _morale_bar.size.y)
	var fill_rect := Rect2(
		0.0,
		(_morale_bar.size.y - track_h) * 0.5,
		_morale_bar.size.x,
		track_h
	)
	# 终点取主红条填充末端的中点，不落到数值文字或潮汐圆环上。
	var fill_end_local: Vector2 = fill_rect.position + Vector2(
		fill_rect.size.x * ratio,
		fill_rect.size.y * 0.5
	)
	var canvas_target: Vector2 = bar_transform * fill_end_local
	var to_layer: Transform2D = _morale_link_layer.get_global_transform_with_canvas().affine_inverse()
	var link := MoraleLink.new()
	link.setup(
		to_layer * canvas_start,
		to_layer * canvas_target,
		morale_delta > 0.0,
		_morale_link_layer.size
	)
	_morale_link_layer.add_child(link)


func play_morale_impact(old_value: float, new_value: float, max_value: float, delta: float) -> void:
	## 流光抵达瞬间：主条截断、延迟白条、数字弹跳、战旗轻抖与浮字。
	if _morale_bar == null or _morale_value == null:
		return
	var maxv: float = maxf(1.0, max_value)
	var clamped_new: float = clampf(new_value, 0.0, maxv)
	_morale_bar.play_hit(old_value, clamped_new, maxv, delta)
	_shown_morale = int(round(clamped_new))
	_morale_value.text = "%d%%" % int(round(clamped_new / maxv * 100.0))
	_bounce_morale_value()
	_shake_morale_icon()
	_spawn_morale_delta_text(delta, maxv)


func _bounce_morale_value() -> void:
	if _morale_value == null:
		return
	if _morale_bounce_tween != null and _morale_bounce_tween.is_valid():
		_morale_bounce_tween.kill()
	_morale_value.pivot_offset = _morale_value.size * 0.5
	_morale_value.scale = Vector2.ONE
	_morale_bounce_tween = create_tween()
	_morale_bounce_tween.tween_property(_morale_value, "scale", Vector2(1.28, 1.28), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_morale_bounce_tween.tween_property(_morale_value, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


func _shake_morale_icon() -> void:
	if _morale_icon == null:
		return
	if _morale_icon_tween != null and _morale_icon_tween.is_valid():
		_morale_icon_tween.kill()
	_morale_icon.pivot_offset = _morale_icon.size * 0.5
	_morale_icon.rotation = 0.0
	_morale_icon_tween = create_tween()
	_morale_icon_tween.tween_property(_morale_icon, "rotation", 0.13, 0.045)
	_morale_icon_tween.tween_property(_morale_icon, "rotation", -0.11, 0.06)
	_morale_icon_tween.tween_property(_morale_icon, "rotation", 0.06, 0.055)
	_morale_icon_tween.tween_property(_morale_icon, "rotation", 0.0, 0.055)


func _spawn_morale_delta_text(delta: float, max_value: float) -> void:
	if _ui_stage == null or _morale_value == null or absf(delta) < 0.05:
		return
	var percent: int = int(round(absf(delta) / maxf(1.0, max_value) * 100.0))
	if percent <= 0:
		percent = 1
	var color: Color = ThemePalette.AMBER_LIGHT if delta < 0.0 else ThemePalette.CRIMSON_LIGHT
	var label := Label.new()
	label.name = "MoraleDelta"
	label.text = "%s%d%%" % ["-" if delta < 0.0 else "+", percent]
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", ThemePalette.serif_font())
	var font_size: int = 15 if _is_portrait else 10
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", _c_panel)
	label.add_theme_constant_override("outline_size", 3)
	_ui_stage.add_child(label)
	label.global_position = _morale_value.global_position + Vector2(-4.0, _morale_value.size.y - 1.0)
	var start_pos: Vector2 = label.position
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position", start_pos + Vector2(0.0, 18.0), 0.72).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.52).set_delay(0.20)
	tween.set_parallel(false)
	tween.tween_callback(label.queue_free)


func _update_skill_state(network: WaterNetwork) -> void:
	if _skill_button == null or _skill_bar == null:
		return
	if network == null or network.academy == null:
		_skill_button.visible = false
		return
	var charge: float = clampf(network.academy.charge, 0.0, 100.0)
	_skill_bar.value = charge
	var ready: bool = charge >= 99.9
	_skill_button.disabled = not ready
	_skill_button.text = "活水守望令 · 就绪" if ready else "活水守望令 %d%%" % int(charge)
	if ready != _skill_ready_visual:
		_skill_ready_visual = ready
		if ready:
			# 满能：整枚印章转亮金，一眼可点。
			_skill_button.add_theme_stylebox_override(
				"normal",
				_button_style(ThemePalette.AMBER_LIGHT, ThemePalette.CRIMSON_DEEP)
			)
			_skill_button.add_theme_stylebox_override(
				"hover",
				_button_style(ThemePalette.AMBER, ThemePalette.CRIMSON_DEEP)
			)
			_skill_button.add_theme_stylebox_override(
				"pressed",
				_button_style(ThemePalette.AMBER_LIGHT.darkened(0.08), ThemePalette.CRIMSON_DEEP)
			)
			_skill_button.add_theme_color_override("font_color", ThemePalette.INK)
			_skill_button.add_theme_color_override("font_hover_color", ThemePalette.CRIMSON_DEEP)
			_skill_button.add_theme_color_override("font_pressed_color", ThemePalette.INK)
		else:
			_skill_button.add_theme_stylebox_override(
				"normal",
				_button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.AMBER_LIGHT)
			)
			_skill_button.add_theme_stylebox_override(
				"hover",
				_button_style(ThemePalette.CRIMSON, ThemePalette.AMBER_LIGHT)
			)
			_skill_button.add_theme_stylebox_override(
				"pressed",
				_button_style(ThemePalette.CRIMSON_DEEP.darkened(0.15), ThemePalette.AMBER_LIGHT)
			)
			_skill_button.add_theme_color_override("font_color", ThemePalette.PAPER_LIGHT)
			_skill_button.add_theme_color_override("font_hover_color", Color("#FFF4D8"))
			_skill_button.add_theme_color_override("font_pressed_color", ThemePalette.PAPER_LIGHT)


func update_tide(snapshot: Dictionary) -> void:
	var enabled := bool(snapshot.get("enabled", false))
	var warning := enabled and bool(snapshot.get("warning", false))
	var phase_id := StringName(str(snapshot.get("id", "normal")))
	var ratio: float = clampf(float(snapshot.get("ratio", 0.0)), 0.0, 1.0)
	var color: Color = _c_text_mist
	var icon: Texture2D = HUD_TIDE_FLAT
	var full_text := "潮信未起 · 暗渠自济"
	var seconds: int = 0
	var next_name := str(snapshot.get("next_name", "涨潮"))
	if enabled:
		var phase_name := str(snapshot.get("name", "平潮"))
		var tag := str(snapshot.get("tag", ""))
		seconds = int(ceil(float(snapshot.get("seconds_left", 0.0))))
		full_text = "%s · %s · %ds" % [phase_name, tag, seconds]
		match phase_id:
			&"high":
				color = ThemePalette.TIDE_HIGH_NIGHT if _night_mode else ThemePalette.TIDE_HIGH
				icon = HUD_TIDE_RISE
			&"low":
				color = ThemePalette.TIDE_LOW_NIGHT if _night_mode else ThemePalette.TIDE_LOW
				icon = HUD_TIDE_EBB
			_:
				color = ThemePalette.TIDE_NORMAL_NIGHT if _night_mode else ThemePalette.TIDE_NORMAL
				icon = HUD_TIDE_FLAT
		if warning:
			full_text += " · 三秒后转%s" % next_name
	_tide_warning = warning
	if _tide_panel != null:
		_tide_panel.visible = true
		_tide_panel.set_state(phase_id, color, ratio, enabled, warning, icon)
	var key := "%s|%d|%s|%s|%s" % [phase_id, seconds, color.to_html(), str(warning), str(enabled)]
	if key == _last_tide_key:
		return
	_last_tide_key = key
	if _tide_panel != null:
		_tide_panel.tooltip_text = full_text


func show_end(victory: bool, stats: Dictionary, reason: String) -> void:
	_set_help_visible(false)
	_clear_intro()
	_hide_tutorial()
	_toast_queue.clear()
	_toast_busy = false
	if _toast_root != null:
		_toast_root.visible = false
	if _pause_overlay != null:
		_pause_overlay.visible = false
	_paused = false
	_end_visible = true
	_end_overlay.visible = true
	_refresh_touch_pad_visibility()
	_end_overlay.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	_end_tween = create_tween()
	_end_tween.tween_property(_end_overlay, "modulate:a", 1.0, 0.28)

	var endless: bool = bool(stats.get("endless", false)) or _endless_mode
	var wave: int = int(stats.get("wave", _shown_wave))
	if endless:
		_end_seal_label.text = "守"
		_end_badge_label.text = "无尽守望 · 第 %d 潮" % wave
		_end_title_label.text = "守望止息"
		_end_desc_label.text = "水门告破，此夜守望止于第 %d 潮。击沉敌船 %d 艘，稻浪熟度 %d%%。" % [
			wave,
			int(stats.get("ships", 0)),
			int(stats.get("rice", 0)),
		]
		_set_end_captions(["稻浪熟度", "慑敌次数", "击沉敌船", "守城潮数"])
		_set_end_values([
			"%d%%" % int(stats.get("rice", 0)),
			"%d 次" % int(stats.get("deter", 0)),
			"%d" % int(stats.get("ships", 0)),
			"%d" % wave,
		])
	else:
		_end_seal_label.text = "退" if victory else "失"
		if victory:
			var finale: bool = _network != null and String(_network.level_id) == "level_06"
			if finale:
				_end_badge_label.text = "六关终局 · 千亩稻浪尽归守望"
				_end_title_label.text = "守望功成"
				_end_desc_label.text = "四门水枢、暗渠稻浪皆已守成。敌酋远遁，永昌堡自此活水长流；愿再入无尽潮头，续守此城。"
			else:
				_end_badge_label.text = "明嘉靖史载 · 见堡内水田，遂退"
				_end_title_label.text = "望田退敌"
				_end_desc_label.text = "四门暗渠守望相助，城内百亩稻浪翻涌。敌酋登高望田心怯，士气瓦解、全军溃退！"
		else:
			_end_badge_label.text = "水门告破 · %s" % (reason if reason != "" else "城防失守")
			_end_title_label.text = "城门失守"
			_end_desc_label.text = "水门自行蓄压，暗渠会自动驰援危门。30% 涌流、55% 急流、80% 狂澜三段分化；留意望楼号角，及时稳田。"
		_set_end_captions(["稻浪熟度", "慑敌次数", "击沉敌船", "暗渠相济"])
		_set_end_values([
			"%d%%" % int(stats.get("rice", 0)),
			"%d 次" % int(stats.get("deter", 0)),
			"%d" % int(stats.get("ships", 0)),
			"%d 次" % int(stats.get("culvert", 0)),
		])

	if _end_seal_panel != null:
		var seal_color: Color = UiDesign.defeat(_night_mode) if not victory and not endless else _c_accent_deep
		_end_seal_panel.add_theme_stylebox_override(
			"panel",
			_panel_style(seal_color, seal_color.lightened(0.12), 1, 2, false, 0.0, 0.0)
		)
	if _end_next_button != null:
		_end_next_button.visible = _has_next and victory
		_end_next_button.text = _next_label if _next_label != "" else "下一关"
	_apply_end_button_tiers(victory)
	call_deferred("_focus_end_primary")


func _apply_end_button_tiers(victory: bool) -> void:
	## 唯一主钮：有下一关时是「下一关」，否则「再守一局」接替主钮。
	var next_primary: bool = victory and _has_next and _end_next_button != null and _end_next_button.visible
	if _end_next_button != null:
		UiDesign.style_tier_button(_end_next_button, _night_mode, "primary" if next_primary else "secondary")
	if _end_restart_button != null:
		UiDesign.style_tier_button(
			_end_restart_button,
			_night_mode,
			"secondary" if next_primary else "primary"
		)
	if _end_menu_button != null:
		UiDesign.style_tier_button(_end_menu_button, _night_mode, "tertiary")


func _focus_end_primary() -> void:
	var target: Button = _end_next_button if _end_next_button != null and _end_next_button.visible else _end_restart_button
	if target != null and is_instance_valid(target) and target.is_visible_in_tree():
		target.grab_focus()


func show_toast(seal_text: String, title: String, subtitle: String, warn: bool = false) -> void:
	if not is_inside_tree() or _toast_root == null:
		return
	if not _toast_queue.is_empty():
		var last: Dictionary = _toast_queue[_toast_queue.size() - 1]
		if str(last.get("title", "")) == title and str(last.get("subtitle", "")) == subtitle:
			return
	_toast_queue.append({
		"seal": seal_text,
		"title": title,
		"subtitle": subtitle,
		"warn": warn,
	})
	while _toast_queue.size() > 2:
		_toast_queue.pop_front()
	if not _toast_busy:
		_play_toast_queue()


func show_intro_title(chapter: String, level_name: String, endless: bool = false) -> void:
	if not is_inside_tree():
		return
	_clear_intro()
	var intro := VBoxContainer.new()
	intro.name = "IntroTitle"
	intro.position = Vector2(24.0, 146.0)
	intro.add_theme_constant_override("separation", 0)
	intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_stage.add_child(intro)

	var seal_panel := PanelContainer.new()
	seal_panel.custom_minimum_size = Vector2(24.0, 24.0)
	seal_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	seal_panel.add_theme_stylebox_override("panel", _panel_style(_c_accent, _c_accent_deep, 1, 3, false, 2, 1))
	intro.add_child(seal_panel)
	var seal_label := _make_label("望", 12, ThemePalette.PAPER_LIGHT, true)
	seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_panel.add_child(seal_label)

	for character in ["活", "水", "围", "城"]:
		var label := _make_label(character, 26, ThemePalette.with_alpha(_c_text, 0.84), true)
		label.custom_minimum_size = Vector2(36.0, 29.0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		intro.add_child(label)

	var caption := ""
	if endless:
		caption = "无尽守望 · %s" % level_name
	else:
		caption = "%s · %s" % [chapter, level_name]
	var subtitle := _make_label(caption, 9, ThemePalette.with_alpha(_c_text, 0.68), false)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	intro.add_child(subtitle)

	intro.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_intro_node = intro
	_refresh_touch_pad_visibility()
	_intro_tween = create_tween()
	_intro_tween.tween_property(intro, "modulate:a", 1.0, 0.28)
	_intro_tween.tween_interval(1.38)
	_intro_tween.tween_property(intro, "modulate:a", 0.0, 0.34)
	_intro_tween.tween_callback(_finish_intro)


# ---------------------------------------------------------------------------
# 主题与重建
# ---------------------------------------------------------------------------
func _apply_palette() -> void:
	if _night_mode:
		_c_panel = Color("#101B26")
		_c_panel_alt = Color("#1A2836")
		_c_border = Color("#A97735")
		_c_text = Color("#F4ECE0")
		_c_text_soft = Color("#D8CBB6")
		_c_text_mist = Color("#9DAEB8")
		_c_accent = Color("#D9543D")
		_c_accent_deep = Color("#B93B2C")
		_c_rice = ThemePalette.RIPE_LIGHT
		_c_bar_bg = Color("#060B10")
		_c_button_bg = Color("#1B2A37")
		_c_button_text = Color("#F3E3C4")
		_c_button_hover = Color("#C74A38")
		_c_button_hover_text = Color("#FFF3D8")
		_c_veil = Color(0.02, 0.035, 0.06, 0.74)
		_c_tile_bg = Color("#15222E")
		_c_shadow = Color(0.0, 0.0, 0.0, 0.38)
		_c_toast_outline = Color(0.02, 0.035, 0.06, 0.88)
	else:
		_c_panel = ThemePalette.PAPER_LIGHT
		_c_panel_alt = ThemePalette.PAPER_DEEP
		_c_border = ThemePalette.INK
		_c_text = ThemePalette.INK
		_c_text_soft = ThemePalette.INK_SOFT
		_c_text_mist = ThemePalette.INK_MIST
		_c_accent = ThemePalette.CRIMSON
		_c_accent_deep = ThemePalette.CRIMSON_DEEP
		_c_rice = ThemePalette.RIPE.darkened(0.28)
		_c_bar_bg = ThemePalette.INK
		_c_button_bg = ThemePalette.PAPER_LIGHT
		_c_button_text = ThemePalette.INK
		_c_button_hover = ThemePalette.INK
		_c_button_hover_text = ThemePalette.PAPER_LIGHT
		_c_veil = Color(0.06, 0.08, 0.1, 0.7)
		_c_tile_bg = ThemePalette.PAPER_DEEP
		_c_shadow = Color(0.094, 0.118, 0.141, 0.2)
		_c_toast_outline = ThemePalette.PAPER_LIGHT


func _build_safe_shell() -> void:
	## 全屏宣纸画卷不在 HUD 上再套白卡；只保留一层安全区边距，
	## 竖屏与全面屏手势条不会压住四角信息。
	_safe_margin = MarginContainer.new()
	_safe_margin.name = "SafeAreaMargin"
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_safe_margin)
	_ui_stage = Control.new()
	_ui_stage.name = "Stage"
	_ui_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_margin.add_child(_ui_stage)
	# 士气流光层直接挂全屏 HUD 根：坐标即视口坐标，不受安全区边距影响。
	_morale_link_layer = Control.new()
	_morale_link_layer.name = "MoraleLinkLayer"
	_morale_link_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_morale_link_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_morale_link_layer)


func _apply_safe_area() -> void:
	if _safe_margin == null:
		return
	var left := 0
	var top := 0
	var right := 0
	var bottom := 0
	var safe := Rect2i(DisplayServer.get_display_safe_area())
	var window := Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
	if safe.size.x > 0 and safe.size.y > 0 and window.size.x > 0 and window.size.y > 0:
		var inner := safe.intersection(window)
		var viewport_size := get_viewport_rect().size
		var to_ui := Vector2(
			viewport_size.x / maxf(1.0, float(window.size.x)),
			viewport_size.y / maxf(1.0, float(window.size.y))
		)
		left = int(maxf(0.0, float(inner.position.x - window.position.x) * to_ui.x))
		top = int(maxf(0.0, float(inner.position.y - window.position.y) * to_ui.y))
		right = int(maxf(0.0, float(window.end.x - inner.end.x) * to_ui.x))
		bottom = int(maxf(0.0, float(window.end.y - inner.end.y) * to_ui.y))
	var limit := 160
	_safe_margin.add_theme_constant_override("margin_left", mini(left, limit))
	_safe_margin.add_theme_constant_override("margin_top", mini(top, limit))
	_safe_margin.add_theme_constant_override("margin_right", mini(right, limit))
	_safe_margin.add_theme_constant_override("margin_bottom", mini(bottom, limit))
	_apply_responsive_layout()


func _on_viewport_resized() -> void:
	_apply_safe_area()


func _rebuild_ui() -> void:
	var tutorial_was_reading := is_tutorial_reading()
	_clear_intro()
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = null
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	_end_tween = null
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()
	_tide_banner_tween = null
	_tide_warning = false
	_tide_pulse = 0.0
	if _touch_pad_tween != null and _touch_pad_tween.is_valid():
		_touch_pad_tween.kill()
	_touch_pad_tween = null
	_touch_pad = null
	_touch_pad_buttons.clear()
	_touch_pad_skill = null
	_touch_pad_visible = false
	_end_visible = false
	_clear_modal_root()
	if _morale_bounce_tween != null and _morale_bounce_tween.is_valid():
		_morale_bounce_tween.kill()
	_morale_bounce_tween = null
	if _morale_icon_tween != null and _morale_icon_tween.is_valid():
		_morale_icon_tween.kill()
	_morale_icon_tween = null
	if _morale_link_layer != null:
		for child in _morale_link_layer.get_children():
			_morale_link_layer.remove_child(child)
			child.queue_free()
	if _ui_stage != null:
		for child in _ui_stage.get_children():
			_ui_stage.remove_child(child)
			child.queue_free()
	_end_stat_values.clear()
	_end_stat_captions.clear()
	_key_hint_buttons.clear()
	_toast_queue.clear()
	_toast_busy = false
	_shown_morale = -1
	_shown_rice = -1
	_shown_wave = -1
	_last_tide_key = ""
	_help_visible = false
	_build_night_labels()
	_build_status_strip()
	_build_top_right()
	_build_skill_button()
	_build_touch_pad()
	_build_toast()
	_build_tide_banner()
	_build_tutorial()
	_build_help_panel()
	_build_pause_overlay()
	_build_end_overlay()
	if _help_overlay != null:
		_help_overlay.visible = false
	_end_overlay.visible = false
	_pause_overlay.visible = false
	_refresh_level_texts()
	if _network != null:
		if _morale_bar != null:
			_morale_bar.max_value = _network.morale_max
	_refresh_key_hint_buttons()
	if tutorial_was_reading:
		_present_tutorial_note(_tutorial_note)
	_apply_responsive_layout()
	_refresh_touch_pad_visibility(false)


# ---------------------------------------------------------------------------
# 构建 UI
# ---------------------------------------------------------------------------
func _bind_modal_layer() -> void:
	## 全屏弹窗由 GamePlay 场景的独立 CanvasLayer 50 承载，
	## 与 HUD 的 z_index 完全解耦：世界水尺无论 z 多高都排在弹窗之下。
	var host: Node = get_parent()
	if host != null:
		host = host.get_parent()
	if host != null:
		_modal_root = host.get_node_or_null("Modals/ModalRoot") as Control
	if _modal_root == null:
		push_error("HudController: 未找到 Modals/ModalRoot，全屏弹窗将不可用")


func _clear_modal_root() -> void:
	if _modal_root == null:
		return
	for child in _modal_root.get_children():
		_modal_root.remove_child(child)
		child.queue_free()


func _build_night_labels() -> void:
	# 世界状态层昼夜共用：极简水门组件必须盖在后处理之上，避免白框与压暗。
	# 它按世界坐标绘制，因此挂在 HUD 全屏根节点上，不随安全区收缩。
	if _night_labels != null and is_instance_valid(_night_labels):
		move_child(_night_labels, 0)
		_night_labels.set_night_mode(_night_mode)
		_night_labels.set_active(true)
		_night_labels.set_context(_network, _watchtower)
		return
	_night_labels = NightWorldLabels.new()
	_night_labels.name = "NightWorldLabels"
	add_child(_night_labels)
	move_child(_night_labels, 0)
	_night_labels.set_night_mode(_night_mode)
	_night_labels.set_active(true)
	_night_labels.set_context(_network, _watchtower)


func _build_status_strip() -> void:
	_status_panel = PanelContainer.new()
	_status_panel.anchor_left = 0.0
	_status_panel.anchor_right = 0.0
	_status_panel.anchor_top = 0.0
	_status_panel.anchor_bottom = 0.0
	_status_panel.offset_left = 16.0
	_status_panel.offset_right = 400.0
	_status_panel.offset_top = 8.0
	_status_panel.offset_bottom = 58.0
	_status_panel.custom_minimum_size = Vector2(240.0, 50.0)
	_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_panel.add_theme_stylebox_override("panel", _spacing_style())
	_ui_stage.add_child(_status_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_panel.add_child(row)

	var bars := VBoxContainer.new()
	bars.add_theme_constant_override("separation", 4)
	bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bars)

	var morale_color: Color = MORALE_COLOR if not _night_mode else Color("#F07A63")
	var rice_color: Color = PADDY_COLOR if not _night_mode else ThemePalette.RIPE_LIGHT
	var track_color := ThemePalette.with_alpha(_c_text, 0.15 if not _night_mode else 0.20)
	var tick_color := ThemePalette.with_alpha(_c_text, 0.32 if not _night_mode else 0.36)

	_morale_row = HBoxContainer.new()
	_morale_row.add_theme_constant_override("separation", 6)
	_morale_row.mouse_filter = Control.MOUSE_FILTER_PASS
	_morale_row.tooltip_text = "敌军士气 · 归零即胜"
	bars.add_child(_morale_row)
	_morale_icon = _make_icon(HUD_MORALE, 18.0, morale_color)
	_morale_row.add_child(_morale_icon)
	_morale_bar = HudMeter.new()
	_morale_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_morale_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_morale_bar.custom_minimum_size = Vector2(96.0, 10.0)
	_morale_bar.tooltip_text = "敌军士气 · 归零即胜"
	_morale_bar.set_colors(morale_color, track_color, tick_color)
	_morale_row.add_child(_morale_bar)
	_morale_value = _make_label("100%", 10, morale_color, false, true)
	_morale_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_morale_value.custom_minimum_size = Vector2(36.0, 0.0)
	_morale_value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_add_text_outline(_morale_value, 2)
	_morale_row.add_child(_morale_value)

	_rice_row = HBoxContainer.new()
	_rice_row.add_theme_constant_override("separation", 6)
	_rice_row.mouse_filter = Control.MOUSE_FILTER_PASS
	_rice_row.tooltip_text = "稻浪熟度 · 满额守成"
	bars.add_child(_rice_row)
	_paddy_icon = _make_icon(HUD_PADDY, 18.0, rice_color)
	_rice_row.add_child(_paddy_icon)
	_rice_bar = HudMeter.new()
	_rice_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rice_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rice_bar.custom_minimum_size = Vector2(96.0, 10.0)
	_rice_bar.tooltip_text = "稻浪熟度 · 满额守成"
	_rice_bar.set_colors(rice_color, track_color, tick_color)
	_rice_row.add_child(_rice_bar)
	_rice_value = _make_label("0%", 10, rice_color, false, true)
	_rice_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_rice_value.custom_minimum_size = Vector2(36.0, 0.0)
	_rice_value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_add_text_outline(_rice_value, 2)
	_rice_row.add_child(_rice_value)

	_tide_panel = TideRing.new()
	_tide_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tide_panel.tooltip_text = "潮信未起 · 暗渠自济"
	row.add_child(_tide_panel)


func _build_top_right() -> void:
	_control_panel = PanelContainer.new()
	_control_panel.anchor_left = 1.0
	_control_panel.anchor_right = 1.0
	_control_panel.anchor_top = 0.0
	_control_panel.anchor_bottom = 0.0
	_control_panel.offset_left = -312.0
	_control_panel.offset_right = -16.0
	_control_panel.offset_top = 8.0
	_control_panel.offset_bottom = 64.0
	_control_panel.custom_minimum_size = Vector2(238.0, 56.0)
	_control_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_control_panel.add_theme_stylebox_override("panel", _spacing_style())
	_ui_stage.add_child(_control_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_END
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_control_panel.add_child(row)

	var time_col := VBoxContainer.new()
	time_col.add_theme_constant_override("separation", -3)
	time_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_col.mouse_filter = Control.MOUSE_FILTER_PASS
	time_col.tooltip_text = "关卡计时 · 潮汐不停"
	row.add_child(time_col)
	_wave_label = _make_label("第 1 潮", 9, _c_text, false, true)
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_add_text_outline(_wave_label, 2)
	time_col.add_child(_wave_label)
	_time_label = _make_label("00:00", 18, _c_text, false, true)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_add_text_outline(_time_label, 3)
	time_col.add_child(_time_label)

	_pause_button = _make_round_icon_button(HUD_PAUSE, "暂停 (P / Esc)")
	_pause_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		pause_requested.emit()
	)
	row.add_child(_pause_button)
	_restart_button = _make_round_icon_button(HUD_RESTART, "重开 (Backspace)")
	_restart_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		restart_requested.emit()
	)
	row.add_child(_restart_button)
	_help_button = _make_round_icon_button(HUD_HELP, "键位与规则")
	_help_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_toggle_help()
	)
	row.add_child(_help_button)


func _build_skill_button() -> void:
	## 竖屏拇指区大印章施法钮：替代键盘 Space，带横条充能。
	_skill_button = Button.new()
	_skill_button.name = "SkillButton"
	_skill_button.anchor_left = 0.5
	_skill_button.anchor_right = 0.5
	_skill_button.anchor_top = 1.0
	_skill_button.anchor_bottom = 1.0
	_skill_button.offset_left = -120.0
	_skill_button.offset_right = 120.0
	_skill_button.offset_top = -114.0
	_skill_button.offset_bottom = -30.0
	_skill_button.focus_mode = Control.FOCUS_NONE
	_skill_button.add_theme_font_override("font", ThemePalette.serif_font())
	_skill_button.add_theme_font_size_override("font_size", 22)
	_skill_button.add_theme_color_override("font_color", ThemePalette.PAPER_LIGHT)
	_skill_button.add_theme_color_override("font_hover_color", Color("#FFF4D8"))
	_skill_button.add_theme_color_override("font_pressed_color", ThemePalette.PAPER_LIGHT)
	_skill_button.add_theme_color_override("font_disabled_color", ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.88))
	_skill_button.add_theme_stylebox_override(
		"normal",
		_button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.AMBER_LIGHT)
	)
	_skill_button.add_theme_stylebox_override(
		"hover",
		_button_style(ThemePalette.CRIMSON, ThemePalette.AMBER_LIGHT)
	)
	_skill_button.add_theme_stylebox_override(
		"pressed",
		_button_style(ThemePalette.CRIMSON_DEEP.darkened(0.15), ThemePalette.AMBER_LIGHT)
	)
	var disabled_style := _button_style(
		ThemePalette.CRIMSON_DEEP.lerp(ThemePalette.INK, 0.42),
		ThemePalette.with_alpha(ThemePalette.AMBER, 0.62)
	)
	_skill_button.add_theme_stylebox_override("disabled", disabled_style)
	_skill_button.pressed.connect(func() -> void:
		if _skill_button.disabled:
			return
		skill_requested.emit()
	)
	_skill_button.visible = false
	_ui_stage.add_child(_skill_button)

	_skill_bar = ProgressBar.new()
	_skill_bar.name = "SkillChargeBar"
	_skill_bar.anchor_left = 0.0
	_skill_bar.anchor_right = 1.0
	_skill_bar.anchor_top = 1.0
	_skill_bar.anchor_bottom = 1.0
	_skill_bar.offset_left = 14.0
	_skill_bar.offset_right = -14.0
	_skill_bar.offset_top = -16.0
	_skill_bar.offset_bottom = -7.0
	_skill_bar.show_percentage = false
	_skill_bar.max_value = 100.0
	_skill_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = ThemePalette.with_alpha(ThemePalette.NIGHT_BG, 0.78)
	bar_bg.set_corner_radius_all(2)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = ThemePalette.AMBER_LIGHT
	bar_fill.set_corner_radius_all(2)
	_skill_bar.add_theme_stylebox_override("background", bar_bg)
	_skill_bar.add_theme_stylebox_override("fill", bar_fill)
	_skill_button.add_child(_skill_bar)


func _build_touch_pad() -> void:
	## 竖屏局内操控盘：四门十字 / 竖排守望令 / 引水阀十字。
	## 显隐完全由 HUD 状态机接管：主界面、暂停、军情、战报时一律收起。
	_touch_pad = Control.new()
	_touch_pad.name = "TouchPad"
	_touch_pad.anchor_left = 0.0
	_touch_pad.anchor_right = 1.0
	_touch_pad.anchor_top = 1.0
	_touch_pad.anchor_bottom = 1.0
	_touch_pad.offset_left = 0.0
	_touch_pad.offset_right = 0.0
	_touch_pad.offset_top = -PAD_TOP
	_touch_pad.offset_bottom = -PAD_BOTTOM
	_touch_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_pad.visible = false
	_touch_pad.modulate.a = 0.0
	_ui_stage.add_child(_touch_pad)

	var dock := PanelContainer.new()
	dock.name = "Dock"
	dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dock_style := StyleBoxFlat.new()
	dock_style.bg_color = _panel_color(0.90)
	dock_style.border_color = UiDesign.hairline_strong(_night_mode)
	dock_style.border_width_top = 1
	dock_style.border_width_bottom = 1
	dock_style.content_margin_left = 8.0
	dock_style.content_margin_right = 8.0
	dock_style.content_margin_top = 12.0
	dock_style.content_margin_bottom = 12.0
	dock.add_theme_stylebox_override("panel", dock_style)
	_touch_pad.add_child(dock)

	var row := HBoxContainer.new()
	row.name = "PadRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.add_child(row)

	row.add_child(_build_pad_cluster(true))
	var middle := VBoxContainer.new()
	middle.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_theme_constant_override("separation", 0)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(middle)
	var middle_spacer := Control.new()
	middle_spacer.custom_minimum_size = Vector2(PAD_PLAQUE_W, PAD_CAPTION_H)
	middle_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(middle_spacer)
	_touch_pad_skill = TouchPadButton.new()
	_touch_pad_skill.name = "PadSkill"
	_touch_pad_skill.custom_minimum_size = Vector2(PAD_PLAQUE_W, PAD_CROSS)
	_touch_pad_skill.setup(
		TouchPadButton.Kind.SKILL,
		&"skill",
		"活水守望令",
		"空格",
		_night_mode,
		44,
		24
	)
	_touch_pad_skill.pad_pressed.connect(_on_pad_pressed)
	_touch_pad_skill.pad_released.connect(_on_pad_released)
	middle.add_child(_touch_pad_skill)
	row.add_child(_build_pad_cluster(false))

	_sync_pad_connection()
	_refresh_touch_pad_labels()


func _build_pad_cluster(gates: bool) -> VBoxContainer:
	var cluster := VBoxContainer.new()
	cluster.name = "PadGates" if gates else "PadValves"
	cluster.alignment = BoxContainer.ALIGNMENT_CENTER
	cluster.add_theme_constant_override("separation", 0)
	cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var caption := _make_label("四门放浪" if gates else "引水阀", 34, _c_text_mist, false)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.custom_minimum_size = Vector2(PAD_CROSS, PAD_CAPTION_H)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cluster.add_child(caption)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", int(PAD_GAP))
	grid.add_theme_constant_override("v_separation", int(PAD_GAP))
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cluster.add_child(grid)

	var ids: Array[StringName]
	if gates:
		ids = [&"gate_north", &"gate_west", &"gate_east", &"gate_south"]
	else:
		ids = [&"valve_north", &"valve_west", &"valve_east", &"valve_south"]
	var slots := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(2, 1), Vector2i(1, 2)]
	for row in range(3):
		for col in range(3):
			var slot := Vector2i(col, row)
			var found := -1
			for i in range(slots.size()):
				if slots[i] == slot:
					found = i
					break
			if found >= 0:
				var button := TouchPadButton.new()
				button.name = "Pad%s" % str(ids[found])
				button.custom_minimum_size = Vector2(PAD_KEY, PAD_KEY)
				var main_text := ""
				var sub_text := ""
				if gates:
					main_text = ["北", "西", "东", "南"][found]
					sub_text = ["W", "A", "D", "S"][found]
				else:
					main_text = ["R", "Q", "E", "F"][found]
					sub_text = ["北", "西", "东", "南"][found]
				button.setup(
					TouchPadButton.Kind.GATE if gates else TouchPadButton.Kind.VALVE,
					ids[found],
					main_text,
					sub_text,
					_night_mode,
					58 if gates else 52,
					28
				)
				button.pad_pressed.connect(_on_pad_pressed)
				button.pad_released.connect(_on_pad_released)
				_touch_pad_buttons[ids[found]] = button
				grid.add_child(button)
			elif slot == Vector2i(1, 1):
				var core := _make_label("城" if gates else "引", 42, UiDesign.muted(_night_mode), false)
				core.custom_minimum_size = Vector2(PAD_KEY, PAD_KEY)
				core.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				core.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				core.modulate = Color(1.0, 1.0, 1.0, 0.55)
				grid.add_child(core)
			else:
				var spacer := Control.new()
				spacer.custom_minimum_size = Vector2(PAD_KEY, PAD_KEY)
				spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
				grid.add_child(spacer)
	return cluster


func _sync_pad_connection() -> void:
	if _touch_pad_skill != null and not _touch_pad_skill.pad_pressed.is_connected(_on_pad_pressed):
		_touch_pad_skill.pad_pressed.connect(_on_pad_pressed)
		_touch_pad_skill.pad_released.connect(_on_pad_released)


func _refresh_touch_pad_labels() -> void:
	if _touch_pad_buttons.is_empty():
		return
	var gate_ids: Array[StringName] = [&"gate_north", &"gate_west", &"gate_east", &"gate_south"]
	var gate_dirs := ["北", "西", "东", "南"]
	for i in range(gate_ids.size()):
		var button := _touch_pad_buttons.get(gate_ids[i]) as TouchPadButton
		if button == null:
			continue
		var gate := _network.get_gate(gate_ids[i]) if _network != null else null
		button.main_text = gate_dirs[i]
		button.sub_text = gate.shortcut if gate != null and gate.shortcut != "" else ["W", "A", "D", "S"][i]
		button.available = gate != null and gate.enabled
		button.queue_redraw()
	var valve_ids: Array[StringName] = [&"valve_north", &"valve_west", &"valve_east", &"valve_south"]
	var valve_dirs := ["北", "西", "东", "南"]
	for i in range(valve_ids.size()):
		var button := _touch_pad_buttons.get(valve_ids[i]) as TouchPadButton
		if button == null:
			continue
		var valve := _network.get_valve(valve_ids[i]) if _network != null else null
		button.main_text = valve.shortcut if valve != null and valve.shortcut != "" else ["R", "Q", "E", "F"][i]
		button.sub_text = valve_dirs[i]
		button.available = valve != null
		button.queue_redraw()


func _update_touch_pad_state() -> void:
	if _touch_pad == null or _touch_pad_buttons.is_empty():
		return
	var gate_ids: Array[StringName] = [&"gate_north", &"gate_west", &"gate_east", &"gate_south"]
	for gate_id in gate_ids:
		var button := _touch_pad_buttons.get(gate_id) as TouchPadButton
		if button == null:
			continue
		var gate := _network.get_gate(gate_id) if _network != null else null
		button.set_state(false, gate != null and gate.enabled)
	var valve_ids: Array[StringName] = [&"valve_north", &"valve_west", &"valve_east", &"valve_south"]
	for valve_id in valve_ids:
		var button := _touch_pad_buttons.get(valve_id) as TouchPadButton
		if button == null:
			continue
		var valve := _network.get_valve(valve_id) if _network != null else null
		button.set_state(valve != null and valve.is_open, valve != null)
	if _touch_pad_skill != null:
		var ratio := 0.0
		if _network != null and _network.academy != null:
			ratio = clampf(_network.academy.charge / 100.0, 0.0, 1.0)
		_touch_pad_skill.set_state(ratio >= 0.999, true, ratio)


func _on_pad_pressed(id: StringName) -> void:
	if _paused or _end_visible:
		return
	match id:
		&"skill":
			skill_requested.emit()
		&"gate_north", &"gate_west", &"gate_east", &"gate_south":
			gate_requested.emit(id)
		&"valve_north", &"valve_west", &"valve_east", &"valve_south":
			valve_requested.emit(id)


func _on_pad_released(_id: StringName) -> void:
	pass


func _refresh_touch_pad_visibility(animated: bool = true) -> void:
	if _touch_pad == null or not is_instance_valid(_touch_pad):
		return
	if not is_inside_tree():
		return
	var should_show := (
		_is_portrait
		and not _paused
		and not _help_visible
		and not _end_visible
		and _intro_node == null
	)
	if should_show == _touch_pad_visible and _touch_pad.visible == should_show:
		return
	_touch_pad_visible = should_show
	if _touch_pad_tween != null and _touch_pad_tween.is_valid():
		_touch_pad_tween.kill()
	_touch_pad_tween = null
	if should_show:
		_touch_pad.visible = true
		for button in _touch_pad_buttons.values():
			(button as TouchPadButton).release_all()
		if animated:
			_touch_pad.modulate.a = 0.0
			_touch_pad_tween = create_tween()
			_touch_pad_tween.set_trans(Tween.TRANS_SINE)
			_touch_pad_tween.tween_property(_touch_pad, "modulate:a", 1.0, 0.22)
		else:
			_touch_pad.modulate.a = 1.0
	else:
		for button in _touch_pad_buttons.values():
			(button as TouchPadButton).release_all()
		if _touch_pad_skill != null:
			_touch_pad_skill.release_all()
		if animated and _touch_pad.visible:
			_touch_pad_tween = create_tween()
			_touch_pad_tween.set_trans(Tween.TRANS_SINE)
			_touch_pad_tween.tween_property(_touch_pad, "modulate:a", 0.0, 0.18)
			_touch_pad_tween.tween_callback(func() -> void:
				if _touch_pad != null and is_instance_valid(_touch_pad):
					_touch_pad.visible = false
			)
		else:
			_touch_pad.visible = false
			_touch_pad.modulate.a = 0.0


func _build_toast() -> void:
	_toast_root = PanelContainer.new()
	_toast_root.anchor_left = 0.0
	_toast_root.anchor_right = 0.0
	_toast_root.anchor_top = 1.0
	_toast_root.anchor_bottom = 1.0
	_toast_root.offset_left = 16.0
	_toast_root.offset_right = 620.0
	_toast_root.offset_top = -42.0
	_toast_root.offset_bottom = -18.0
	_toast_root.add_theme_stylebox_override("panel", _toast_style())
	_toast_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_root.visible = false
	_ui_stage.add_child(_toast_root)

	_toast_row = HBoxContainer.new()
	_toast_row.add_theme_constant_override("separation", 7)
	_toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_root.add_child(_toast_row)

	_toast_seal_panel = PanelContainer.new()
	_toast_seal_panel.custom_minimum_size = Vector2(20.0, 20.0)
	_toast_seal_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toast_seal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_row.add_child(_toast_seal_panel)
	_toast_seal = _make_label("渠", 10, ThemePalette.PAPER_LIGHT, true)
	_toast_seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_seal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_seal_panel.add_child(_toast_seal)

	_toast_title = _make_label("暗渠相济", 11, _c_text, false)
	_toast_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_title.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_title.add_theme_constant_override("outline_size", 4)
	_toast_row.add_child(_toast_title)

	_toast_text = _make_label("", 11, _c_text, false)
	_toast_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toast_text.clip_text = true
	_toast_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_toast_text.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_text.add_theme_constant_override("outline_size", 4)
	_toast_row.add_child(_toast_text)


func _build_tide_banner() -> void:
	_tide_banner_root = PanelContainer.new()
	_tide_banner_root.anchor_left = 0.5
	_tide_banner_root.anchor_right = 0.5
	_tide_banner_root.anchor_top = 0.0
	_tide_banner_root.anchor_bottom = 0.0
	_tide_banner_root.offset_left = -190.0
	_tide_banner_root.offset_right = 190.0
	_tide_banner_root.offset_top = 7.0
	_tide_banner_root.offset_bottom = 41.0
	_tide_banner_root.custom_minimum_size = Vector2(320.0, 32.0)
	_tide_banner_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tide_banner_root.add_theme_stylebox_override(
		"panel",
		_panel_style(Color(0.043, 0.070, 0.094, 0.88), ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.72), 1, 3, false, 10, 4)
	)
	_tide_banner_root.visible = false
	_ui_stage.add_child(_tide_banner_root)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tide_banner_root.add_child(row)
	_tide_banner_title = _make_label("东海涨潮", 13, ThemePalette.WATER_FOAM, true)
	_tide_banner_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_tide_banner_title)
	var divider := ColorRect.new()
	divider.color = ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.55)
	divider.custom_minimum_size = Vector2(1.0, 14.0)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(divider)
	_tide_banner_sub = _make_label("蓄压倍增，谨防淹田", 10, Color("#E6D8BE"), false)
	_tide_banner_sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_tide_banner_sub)


func show_tide_banner(title: String, subtitle: String, accent: Color) -> void:
	if _tide_banner_root == null or not is_inside_tree():
		return
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()
	_tide_banner_title.text = title
	_tide_banner_sub.text = subtitle
	_tide_banner_title.add_theme_color_override("font_color", accent)
	_tide_banner_root.add_theme_stylebox_override(
		"panel",
		_panel_style(Color(0.043, 0.070, 0.094, 0.90), ThemePalette.with_alpha(accent, 0.78), 1, 3, false, 10, 4)
	)
	_tide_banner_root.visible = true
	_tide_banner_root.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_tide_banner_tween = create_tween()
	_tide_banner_tween.tween_property(_tide_banner_root, "modulate:a", 1.0, 0.22)
	_tide_banner_tween.tween_interval(1.0)
	_tide_banner_tween.tween_property(_tide_banner_root, "modulate:a", 0.0, 0.38)
	_tide_banner_tween.tween_callback(func() -> void:
		if _tide_banner_root != null and is_instance_valid(_tide_banner_root):
			_tide_banner_root.visible = false
	)


func _build_tutorial() -> void:
	_tutorial_root = Control.new()
	_tutorial_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tutorial_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_tutorial_root.z_index = 20
	_tutorial_root.hide()
	_ui_stage.add_child(_tutorial_root)
	_tutorial_root.draw.connect(_draw_tutorial_leader)

	_tutorial_card = PanelContainer.new()
	_tutorial_card.add_theme_stylebox_override("panel", _panel_style(
		_panel_color(0.98), _c_text, 1, 2, true, 16.0, 12.0
	))
	_tutorial_root.add_child(_tutorial_card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	_tutorial_card.add_child(content)
	_tutorial_heading = _make_label("", 20, _c_text, true)
	content.add_child(_tutorial_heading)
	_tutorial_label = _make_label("", 16, _c_text)
	_tutorial_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_tutorial_label)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(actions)
	_tutorial_skip = UiDesign.make_tier_button(_night_mode, "跳过", "tertiary", 14, 34.0)
	_tutorial_continue = UiDesign.make_tier_button(_night_mode, "继续守望", "primary", 14, 34.0)
	actions.add_child(_tutorial_skip)
	actions.add_child(_tutorial_continue)
	_tutorial_skip.pressed.connect(_hide_tutorial)
	_tutorial_continue.pressed.connect(_dismiss_tutorial_card)


func _layout_tutorial_card() -> void:
	var target: Vector2 = _tutorial_note.get("target", _network.fort_center)
	var note_id := str(_tutorial_note.get("id"))
	match note_id:
		"gate":
			target = _network.get_gate(&"gate_east").position
		"valve":
			target = _network.get_valve(&"valve_east").position

	var to_overlay := _tutorial_root.get_global_transform_with_canvas().affine_inverse()
	var bounds := _tutorial_root.size
	if bounds.x < 100.0 or bounds.y < 100.0:
		return
	if note_id == "meters":
		_tutorial_anchor = to_overlay * (_rice_bar.get_global_transform_with_canvas() * Vector2(_rice_bar.size.x * 0.5, _rice_bar.size.y))
	else:
		_tutorial_anchor = to_overlay * (get_viewport().get_canvas_transform() * target)
	var width := 520.0 if _is_portrait else 280.0
	var font_scale := 2.0 if _is_portrait else 1.0
	var card_width := minf(width, bounds.x - 24.0)
	if _tutorial_heading.get_theme_font_size("font_size") != int(19 * font_scale):
		_tutorial_heading.add_theme_font_size_override("font_size", int(19 * font_scale))
		_tutorial_label.add_theme_font_size_override("font_size", int(15 * font_scale))
		for button in [_tutorial_skip, _tutorial_continue]:
			button.add_theme_font_size_override("font_size", int(14 * font_scale))
			button.custom_minimum_size.y = 36.0 * font_scale
	_tutorial_card.size = Vector2(card_width, 0.0)
	var card_size := _tutorial_card.size
	var gap := 44.0 if _is_portrait else 28.0
	var place_left := _tutorial_anchor.x > bounds.x * 0.5
	var x := _tutorial_anchor.x - card_size.x - gap if place_left else _tutorial_anchor.x + gap
	var y := _tutorial_anchor.y + gap if note_id == "meters" else _tutorial_anchor.y - card_size.y * 0.75
	_tutorial_card.position = Vector2(
		clampf(x, 12.0, maxf(12.0, bounds.x - card_size.x - 12.0)),
		clampf(y, 105.0 if _is_portrait else 64.0, maxf(105.0, bounds.y - card_size.y - 24.0))
	)


func _draw_tutorial_leader() -> void:
	if not is_tutorial_reading():
		return
	var rect := _tutorial_card.get_rect()
	var anchor := _tutorial_anchor.clamp(Vector2(8, 8), _tutorial_root.size - Vector2(8, 8))
	var from := anchor.clamp(rect.position, rect.end)
	var ink := Color(_c_text, 0.66)
	_tutorial_root.draw_line(from, anchor, ink, 1.5, true)
	_tutorial_root.draw_colored_polygon(PackedVector2Array([
		anchor + Vector2(0, -4), anchor + Vector2(4, 0),
		anchor + Vector2(0, 4), anchor + Vector2(-4, 0)
	]), ink)


func _setup_tutorial() -> void:
	_tutorial_steps.clear()
	_tutorial_index = -1
	_hide_tutorial()
	if _network == null or _network.level_id not in [&"level_01", &"level_02", &"level_03", &"level_04", &"level_05", &"level_06"]:
		return
	_tutorial_enabled = true
	if _network.level_id != &"level_01":
		return
	_tutorial_active = true
	_tutorial_steps = [
		{"id": "gate", "title": "东门 · 放浪", "text": "水门会自行蓄压。等敌船靠近，再点东门或按 D 放浪。", "done": false},
		{"id": "valve", "title": "引水闸 · 润田", "text": "点引水闸或按 Q / E 把水引进田。田水足了就关闸，守住绿区。", "done": false},
		{"id": "scout", "done": false},
	]
	_tutorial_index = 0
	_queue_tutorial_note({
		"id": "meters", "title": "士气与稻熟",
		"text": "红旗是敌军士气，降到零即可退敌。金穗是全城稻田的平均熟度，涨满也能取胜。"
	})
	_show_tutorial_step()


func _show_tutorial_step() -> void:
	var step := _tutorial_steps[_tutorial_index]
	if step.has("title"):
		_queue_tutorial_note(step)


func show_tutorial_event(
	id: String, title: String, text: String, target: Vector2, first_chapter_only: bool = true
) -> bool:
	if not _tutorial_enabled or _tutorial_seen.has(id):
		return false
	if first_chapter_only and _network.level_id != &"level_01":
		return false
	_tutorial_seen[id] = true
	_queue_tutorial_note({"id": id, "title": title, "text": text, "target": target})
	return true


func _queue_tutorial_note(note: Dictionary) -> void:
	if is_tutorial_reading():
		_tutorial_queue.append(note)
	else:
		_present_tutorial_note(note)


func _present_tutorial_note(note: Dictionary) -> void:
	_tutorial_note = note
	_tutorial_heading.text = str(note.get("title"))
	_tutorial_label.text = str(note.get("text"))
	_tutorial_root.show()
	_layout_tutorial_card()
	_tutorial_continue.grab_focus()


func _advance_tutorial() -> void:
	_tutorial_index += 1
	while _tutorial_index < _tutorial_steps.size() and bool(_tutorial_steps[_tutorial_index].get("done", false)):
		_tutorial_index += 1
	if _tutorial_index >= _tutorial_steps.size():
		_tutorial_active = false
	else:
		_show_tutorial_step()


func _dismiss_tutorial_card() -> void:
	if not _tutorial_queue.is_empty():
		_present_tutorial_note(_tutorial_queue.pop_front())
		return
	if _tutorial_root != null:
		_tutorial_root.hide()


func _hide_tutorial() -> void:
	_tutorial_enabled = false
	_tutorial_seen.clear()
	_tutorial_queue.clear()
	_tutorial_active = false
	_dismiss_tutorial_card()


func is_tutorial_reading() -> bool:
	return is_instance_valid(_tutorial_root) and _tutorial_root.visible


func is_tutorial_step_pending(step_id: String) -> bool:
	if _tutorial_active:
		for step in _tutorial_steps:
			if step.get("id") == step_id:
				return not bool(step.get("done", false))
	return false


func mark_tutorial_step(step_id: String) -> void:
	if not _tutorial_active:
		return
	var current_done := false
	for step in _tutorial_steps:
		if str(step.get("id", "")) == step_id and not bool(step.get("done", false)):
			step["done"] = true
			current_done = true
	if not current_done:
		return
	var all_done := true
	for step in _tutorial_steps:
		if not bool(step.get("done", false)):
			all_done = false
			break
	if all_done:
		_tutorial_active = false
		return
	if _tutorial_index >= 0 and _tutorial_index < _tutorial_steps.size():
		if str(_tutorial_steps[_tutorial_index].get("id", "")) == step_id:
			_advance_tutorial()


func _build_help_panel() -> void:
	_help_key_caps.clear()
	_key_hint_buttons.clear()
	_help_overlay = Control.new()
	_help_overlay.name = "HelpOverlay"
	_help_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_help_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_overlay.visible = false
	_help_overlay.z_index = 30
	_help_overlay.gui_input.connect(_on_help_backdrop_input)
	_modal_root.add_child(_help_overlay)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = UiDesign.scrim(_night_mode)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	if _is_portrait:
		center.offset_bottom = -171.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_overlay.add_child(center)

	var view_size := get_viewport_rect().size
	var k := _ui_scale()
	var folio := UiDesign.make_folio(_night_mode, 20.0 * k, 18.0 * k)
	folio.custom_minimum_size = Vector2(
		minf(680.0 * k, view_size.x * 0.92),
		0.0
	)
	folio.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(folio)
	_help_folio = folio
	var body: VBoxContainer = folio.get_meta("folio_body") as VBoxContainer
	body.add_theme_constant_override("separation", int(10.0 * k))

	# 标题与极简 × 关闭钮
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", int(12.0 * k))
	body.add_child(header)
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 2)
	header.add_child(title_col)
	_help_eyebrow = _make_label("", int(10.0 * k), _c_accent, false)
	title_col.add_child(_help_eyebrow)
	title_col.add_child(_make_label("军情 · 操作", int(20.0 * k), _c_text, true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_help_close_button = Button.new()
	_help_close_button.text = "×"
	_help_close_button.custom_minimum_size = Vector2(
		maxf(34.0 * k, 144.0) if _is_portrait else 34.0 * k,
		maxf(34.0 * k, 144.0) if _is_portrait else 34.0 * k
	)
	_help_close_button.focus_mode = Control.FOCUS_ALL
	_help_close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_help_close_button.add_theme_font_size_override("font_size", int(20.0 * k))
	_help_close_button.add_theme_color_override("font_color", _c_text)
	_help_close_button.add_theme_color_override("font_hover_color", _c_accent)
	_help_close_button.add_theme_color_override("font_focus_color", _c_text)
	_help_close_button.add_theme_stylebox_override("normal", UiDesign.round_button_style(_night_mode, false))
	_help_close_button.add_theme_stylebox_override("hover", UiDesign.round_button_style(_night_mode, true))
	_help_close_button.add_theme_stylebox_override("pressed", UiDesign.round_button_style(_night_mode, true))
	_help_close_button.add_theme_stylebox_override("focus", UiDesign.focus_style(_night_mode, 999.0, 1.5, 1.0))
	_help_close_button.pressed.connect(func() -> void: _set_help_visible(false))
	header.add_child(_help_close_button)
	body.add_child(UiDesign.rule(_night_mode))

	# 军情摘要：2px 朱砂竖线标出重点
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", int(10.0 * k))
	body.add_child(summary_row)
	var summary_bar := ColorRect.new()
	summary_bar.color = _c_accent
	summary_bar.custom_minimum_size = Vector2(2.0 * k, 0.0)
	summary_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	summary_row.add_child(summary_bar)
	_help_summary = _make_label("", int(11.0 * k), _c_text_soft, false)
	_help_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_row.add_child(_help_summary)

	var cols: BoxContainer
	if _is_portrait:
		var stack := VBoxContainer.new()
		stack.add_theme_constant_override("separation", int(10.0 * k))
		cols = stack
	else:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		cols = row
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.custom_minimum_size = Vector2(0.0 if _is_portrait else 240.0 * k, 0.0)
	cols.add_child(left)
	left.add_child(_help_heading("键位操作", k))
	_help_key_row(left, "开闸放浪", "gate", k)
	_help_key_row(left, "引水闸", "valve", k)
	_help_key_row(left, "活水守望令", "order", k, ["Space"])
	_help_key_row(left, "暂歇", "pause", k, ["P", "Esc"])
	_help_key_row(left, "重开本关", "restart", k, ["Backspace"], true)
	var touch_hint := _make_label("亦可直接点按水门、引水闸与中央书院，或使用竖屏底部操控盘。", int(10.0 * k), _c_text_mist, false)
	touch_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(touch_hint)

	if _is_portrait:
		cols.add_child(UiDesign.rule(_night_mode))
	else:
		cols.add_child(UiDesign.rule(_night_mode, true))

	var right_pad := MarginContainer.new()
	right_pad.add_theme_constant_override(
		"margin_top" if _is_portrait else "margin_left",
		int(8.0 * k) if _is_portrait else int(20.0 * k)
	)
	right_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right_pad)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", int(8.0 * k))
	right_pad.add_child(right)
	right.add_child(_help_heading("水网要诀", k))
	right.add_child(UiDesign.make_surge_grid(_night_mode, int(14.0 * k), int(11.0 * k), 48.0 * k))
	right.add_child(UiDesign.make_paddy_meter(_night_mode, int(11.0 * k), int(9.0 * k)))
	var right_hint := _make_label("底部金槽满额即稻浪成熟，稳守可挫敌锐气。", int(10.0 * k), _c_text_mist, false)
	right_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(right_hint)

	body.add_child(UiDesign.rule(_night_mode))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", int(10.0 * k))
	body.add_child(foot)
	var seg_label := _make_label("键位提示", int(12.0 * k), _c_text, true)
	seg_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(seg_label)
	var foot_gap := Control.new()
	foot_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(foot_gap)
	var group := UiDesign.make_segment_group(
		_night_mode,
		[
			{"mode": "hover", "text": "悬停显示"},
			{"mode": "always", "text": "常驻显示"},
			{"mode": "off", "text": "关闭"},
		],
		int(11.0 * k)
	)
	foot.add_child(group["root"])
	for button in group["buttons"]:
		var mode_button := button as Button
		mode_button.pressed.connect(_set_key_hint_mode.bind(str(mode_button.get_meta("mode", ""))))
		_key_hint_buttons.append(mode_button)
	_refresh_key_hint_buttons()
	_refresh_help_content()


func _on_help_backdrop_input(event: InputEvent) -> void:
	if Time.get_ticks_msec() - _help_opened_msec < 300:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_set_help_visible(false)
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			_set_help_visible(false)


func _help_heading(text: String, k: float = 1.0) -> Label:
	return _make_label(text, int(11.0 * k), _c_text_mist, false)


func _help_key_row(
	parent: VBoxContainer,
	title: String,
	id: String,
	k: float = 1.0,
	fixed_keys: Array = [],
	last: bool = false
) -> void:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", int(4.0 * k))
	parent.add_child(wrap)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(6.0 * k))
	wrap.add_child(row)
	var label := _make_label(title, int(12.0 * k), _c_text, false)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var caps := HBoxContainer.new()
	caps.add_theme_constant_override("separation", int(4.0 * k))
	caps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(caps)
	_help_key_caps[id] = caps
	if not fixed_keys.is_empty():
		_fill_help_caps(id, fixed_keys)
	if not last:
		wrap.add_child(UiDesign.rule(_night_mode))


func _fill_help_caps(id: String, keys: Array) -> void:
	var caps := _help_key_caps.get(id) as HBoxContainer
	if caps == null or not is_instance_valid(caps):
		return
	for child in caps.get_children():
		caps.remove_child(child)
		child.queue_free()
	for key in keys:
		var text := str(key)
		if text == "":
			continue
		caps.add_child(UiDesign.make_keycap(_night_mode, text, int(9.0 * _ui_scale())))


func _refresh_help_caps() -> void:
	var gate_keys: Array = []
	var gate_text := _shortcut_list(true)
	if gate_text != "":
		gate_keys = gate_text.split("/")
	var valve_keys: Array = []
	var valve_text := _shortcut_list(false)
	if valve_text != "":
		valve_keys = valve_text.split("/")
	_fill_help_caps("gate", gate_keys)
	_fill_help_caps("valve", valve_keys)


func _build_pause_overlay() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	_modal_root.add_child(_pause_overlay)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = UiDesign.scrim(_night_mode)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	if _is_portrait:
		center.offset_bottom = -171.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(center)

	# 窄竖宣纸签：眉题 → 暂歇 → 细分割线 → 三级按钮 → 键位小字。
	var k := _ui_scale()
	var folio := UiDesign.make_folio(_night_mode, 26.0 * k, 24.0 * k)
	folio.custom_minimum_size = Vector2(
		minf(330.0 * k, get_viewport_rect().size.x * 0.91),
		0.0
	)
	folio.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(folio)

	var col: VBoxContainer = folio.get_meta("folio_body") as VBoxContainer
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", int(9.0 * k))
	_pause_level_label = _make_label("", int(10.0 * k), _c_accent, false)
	_pause_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_pause_level_label)
	var title := _make_label("暂歇", int(26.0 * k), _c_text, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	col.add_child(UiDesign.rule(_night_mode))

	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", int(8.0 * k))
	col.add_child(buttons)
	_pause_resume_button = UiDesign.make_tier_button(_night_mode, "继续守望", "primary", int(13.0 * k), 38.0 * k)
	_pause_resume_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_resume_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		pause_requested.emit()
	)
	buttons.add_child(_pause_resume_button)
	_pause_restart_button = UiDesign.make_tier_button(_night_mode, "重开本关", "secondary", int(13.0 * k), 38.0 * k)
	_pause_restart_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_restart_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		restart_requested.emit()
	)
	buttons.add_child(_pause_restart_button)
	_pause_keys_button = UiDesign.make_tier_button(_night_mode, "军情与键位", "secondary", int(13.0 * k), 38.0 * k)
	_pause_keys_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_keys_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		_set_help_visible(true)
	)
	buttons.add_child(_pause_keys_button)
	_pause_menu_button = UiDesign.make_tier_button(
		_night_mode,
		"返回营地",
		"tertiary",
		int(13.0 * k),
		(38.0 if _is_portrait else 34.0) * k
	)
	_pause_menu_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_menu_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		menu_requested.emit()
	)
	buttons.add_child(_pause_menu_button)

	col.add_child(UiDesign.rule(_night_mode))
	var hint := _make_label("P / Esc 继续守望", int(9.0 * k), _c_text_mist, false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


func _build_end_overlay() -> void:
	_end_overlay = Control.new()
	_end_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_end_overlay.visible = false
	_modal_root.add_child(_end_overlay)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = UiDesign.scrim(_night_mode)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	if _is_portrait:
		center.offset_bottom = -171.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_overlay.add_child(center)

	var k := _ui_scale()
	var folio := UiDesign.make_folio(_night_mode, 24.0 * k, 20.0 * k)
	folio.custom_minimum_size = Vector2(
		minf(660.0 * k, get_viewport_rect().size.x * 0.92),
		0.0
	)
	folio.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(folio)
	var col: VBoxContainer = folio.get_meta("folio_body") as VBoxContainer
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", int(10.0 * k))

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", int(16.0 * k))
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(header)

	_end_seal_panel = PanelContainer.new()
	_end_seal_panel.custom_minimum_size = Vector2(56.0 * k, 56.0 * k)
	_end_seal_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(_c_accent_deep, _c_accent, 1, 2, false, 0.0, 0.0)
	)
	header.add_child(_end_seal_panel)
	var seal_frame_margin := MarginContainer.new()
	seal_frame_margin.add_theme_constant_override("margin_left", int(4.0 * k))
	seal_frame_margin.add_theme_constant_override("margin_right", int(4.0 * k))
	seal_frame_margin.add_theme_constant_override("margin_top", int(4.0 * k))
	seal_frame_margin.add_theme_constant_override("margin_bottom", int(4.0 * k))
	seal_frame_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_seal_panel.add_child(seal_frame_margin)
	var seal_frame := Panel.new()
	var seal_frame_style := StyleBoxFlat.new()
	seal_frame_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	seal_frame_style.border_color = Color(1.0, 0.976, 0.953, 0.38)
	seal_frame_style.set_border_width_all(1)
	seal_frame.add_theme_stylebox_override("panel", seal_frame_style)
	seal_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal_frame_margin.add_child(seal_frame)
	_end_seal_label = _make_label("退", int(28.0 * k), ThemePalette.PAPER_LIGHT, true)
	_end_seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_end_seal_panel.add_child(_end_seal_label)

	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 2)
	header.add_child(title_col)
	_end_badge_label = _make_label("明嘉靖史载 · 见堡内水田，遂退", int(10.0 * k), _c_accent, false)
	title_col.add_child(_end_badge_label)
	_end_title_label = _make_label("望田退敌", int(30.0 * k), _c_text, true)
	title_col.add_child(_end_title_label)

	_end_desc_label = _make_label("", int(11.0 * k), _c_text_soft, false)
	_end_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_desc_label.custom_minimum_size = Vector2(
		0.0 if _is_portrait else 540.0 * k,
		42.0 * k
	)
	_end_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_end_desc_label)

	var captions := ["稻浪熟度", "慑敌次数", "击沉敌船", "暗渠相济"]
	if _is_portrait:
		# 竖屏 2×2 无底框细线四格：1px 十字墨线由底衬透出。
		var frame := PanelContainer.new()
		var frame_style := StyleBoxFlat.new()
		frame_style.bg_color = UiDesign.hairline(_night_mode)
		frame_style.set_border_width_all(0)
		frame_style.set_corner_radius_all(1)
		frame_style.content_margin_left = 1.0
		frame_style.content_margin_right = 1.0
		frame_style.content_margin_top = 1.0
		frame_style.content_margin_bottom = 1.0
		frame.add_theme_stylebox_override("panel", frame_style)
		col.add_child(frame)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 1)
		grid.add_theme_constant_override("v_separation", 1)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		frame.add_child(grid)
		for i in range(captions.size()):
			var cell := PanelContainer.new()
			var cell_style := StyleBoxFlat.new()
			cell_style.bg_color = _c_panel
			cell_style.set_border_width_all(0)
			cell_style.set_corner_radius_all(0)
			cell_style.content_margin_left = 6.0 * k
			cell_style.content_margin_right = 6.0 * k
			cell_style.content_margin_top = 8.0 * k
			cell_style.content_margin_bottom = 8.0 * k
			cell.add_theme_stylebox_override("panel", cell_style)
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(cell)
			var stat_col := VBoxContainer.new()
			stat_col.alignment = BoxContainer.ALIGNMENT_CENTER
			stat_col.add_theme_constant_override("separation", 3)
			cell.add_child(stat_col)
			var caption_label := _make_label(captions[i], int(10.0 * k), _c_text_mist, false)
			caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stat_col.add_child(caption_label)
			_end_stat_captions.append(caption_label)
			var value_label := _make_label("0", int(24.0 * k), _c_text, false, true)
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stat_col.add_child(value_label)
			_end_stat_values.append(value_label)
	else:
		# 横屏无底框四栏：仅 1px 细竖线分隔，数据大字居中，指标名极轻。
		var strip := VBoxContainer.new()
		strip.add_theme_constant_override("separation", int(12.0 * k))
		col.add_child(strip)
		strip.add_child(UiDesign.rule(_night_mode))
		var stats_row := HBoxContainer.new()
		stats_row.add_theme_constant_override("separation", 0)
		strip.add_child(stats_row)
		for i in range(captions.size()):
			var stat_col := VBoxContainer.new()
			stat_col.alignment = BoxContainer.ALIGNMENT_CENTER
			stat_col.add_theme_constant_override("separation", 3)
			stat_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			stats_row.add_child(stat_col)
			var caption_label := _make_label(captions[i], int(10.0 * k), _c_text_mist, false)
			caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stat_col.add_child(caption_label)
			_end_stat_captions.append(caption_label)
			var value_label := _make_label("0", int(24.0 * k), _c_text, false, true)
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stat_col.add_child(value_label)
			_end_stat_values.append(value_label)
			if i < captions.size() - 1:
				stats_row.add_child(UiDesign.rule(_night_mode, true))
		strip.add_child(UiDesign.rule(_night_mode))

	var actions: BoxContainer
	if _is_portrait:
		var stack := VBoxContainer.new()
		stack.add_theme_constant_override("separation", int(8.0 * k))
		stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions = stack
	else:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", int(12.0 * k))
		actions = row
	col.add_child(actions)
	_end_next_button = UiDesign.make_tier_button(_night_mode, "下一关", "primary", int(12.0 * k), 38.0 * k)
	_end_next_button.custom_minimum_size.x = 0.0 if _is_portrait else 132.0 * k
	_end_next_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_next_button.visible = _has_next
	_end_next_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		next_level_requested.emit()
	)
	_end_restart_button = UiDesign.make_tier_button(_night_mode, "再守一局", "secondary", int(12.0 * k), 38.0 * k)
	_end_restart_button.custom_minimum_size.x = 0.0 if _is_portrait else 132.0 * k
	_end_restart_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_restart_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		restart_requested.emit()
	)
	_end_menu_button = UiDesign.make_tier_button(_night_mode, "返回营地", "tertiary", int(12.0 * k), 38.0 * k)
	_end_menu_button.custom_minimum_size.x = 0.0 if _is_portrait else 112.0 * k
	_end_menu_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_menu_button.pressed.connect(func() -> void:
		AudioManager.play_ui_click()
		menu_requested.emit()
	)
	if _is_portrait:
		actions.add_child(_end_next_button)
		var sub := HBoxContainer.new()
		sub.add_theme_constant_override("separation", int(8.0 * k))
		sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(sub)
		sub.add_child(_end_restart_button)
		sub.add_child(_end_menu_button)
	else:
		actions.add_child(_end_next_button)
		actions.add_child(_end_restart_button)
		actions.add_child(_end_menu_button)

	var hint := _make_label("按 Backspace 亦可重开", int(9.0 * k), _c_text_mist, false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


func _set_end_captions(captions: Array[String]) -> void:
	for i in range(mini(captions.size(), _end_stat_captions.size())):
		_end_stat_captions[i].text = captions[i]


func _set_end_values(values: Array[String]) -> void:
	for i in range(mini(values.size(), _end_stat_values.size())):
		_end_stat_values[i].text = values[i]


# ---------------------------------------------------------------------------
# 运行态刷新
# ---------------------------------------------------------------------------
func _chapter_tag_text(wave_number: int) -> String:
	var prefix := "永昌堡"
	if _endless_mode:
		prefix = "无尽守望"
	elif _level_chapter != "":
		prefix = _level_chapter
	return "%s · 第 %d 潮" % [prefix, wave_number]


func _refresh_level_texts() -> void:
	var prefix := _level_chapter
	if prefix == "":
		prefix = "永昌堡"
	var tag_text := "%s · %s" % [prefix, _level_name]
	if _endless_mode:
		tag_text = "无尽守望 · %s" % _level_name
	if _pause_level_label != null:
		_pause_level_label.text = tag_text
	_refresh_help_content()


func _refresh_help_content() -> void:
	var prefix := _level_chapter
	if prefix == "":
		prefix = "永昌堡"
	if _help_eyebrow != null:
		if _endless_mode:
			_help_eyebrow.text = "无尽守望 · %s" % _level_name
		else:
			_help_eyebrow.text = "%s · %s" % [prefix, _level_name]
	if _help_summary != null:
		var objective := _level_objective
		if objective == "":
			objective = "水门自行蓄压，开闸放浪，守住四门与稻田。"
		_help_summary.text = "军情：%s" % objective
	_refresh_help_caps()


func _shortcut_list(gates: bool) -> String:
	if _network == null:
		return "W/A/S/D" if gates else "Q/E"
	var keys: Array[String] = []
	var order: Array[StringName] = _network.gate_order if gates else _network.valve_order
	for node_id in order:
		var shortcut := ""
		if gates:
			var gate := _network.get_gate(node_id)
			if gate != null and gate.enabled:
				shortcut = gate.shortcut
		else:
			var valve := _network.get_valve(node_id)
			if valve != null:
				shortcut = valve.shortcut
		if shortcut != "" and not keys.has(shortcut):
			keys.append(shortcut)
	return "/".join(keys)


func _key_hint_mode() -> String:
	var mode := GameState.key_hint_mode_for(_network.level_id if _network != null else &"")
	if mode == "always" or mode == "off":
		return mode
	return "hover"


func _set_key_hint_mode(mode: String) -> void:
	if mode != "hover" and mode != "always" and mode != "off":
		return
	GameState.settings["key_hint_mode"] = mode
	GameState.save_profile()
	_refresh_key_hint_buttons()
	if _night_labels != null:
		_night_labels.queue_redraw()


func _refresh_key_hint_buttons() -> void:
	var current := _key_hint_mode()
	var fixed := _network != null and _network.level_id == &"level_01"
	for button in _key_hint_buttons:
		if button == null or not is_instance_valid(button):
			continue
		var active := str(button.get_meta("mode", "")) == current
		button.disabled = fixed
		UiDesign.style_segment_button(
			button,
			_night_mode,
			active,
			bool(button.get_meta("segment_last", false))
		)


# ---------------------------------------------------------------------------
# 播报
# ---------------------------------------------------------------------------
func _play_toast_queue() -> void:
	if _toast_busy or _toast_queue.is_empty():
		return
	_toast_busy = true
	var data: Dictionary = _toast_queue.pop_front()
	_apply_toast(data)
	_toast_root.visible = true
	_toast_root.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_root, "modulate:a", 1.0, 0.14)
	_toast_tween.tween_interval(2.72)
	_toast_tween.tween_property(_toast_root, "modulate:a", 0.0, 0.30)
	_toast_tween.tween_callback(_on_toast_finished)


func _apply_toast(data: Dictionary) -> void:
	var warn: bool = bool(data.get("warn", false))
	var night := _night_mode
	var seal_text := str(data.get("seal", "渠"))
	_toast_seal.text = seal_text
	var title := str(data.get("title", ""))
	var subtitle := str(data.get("subtitle", ""))
	_toast_title.text = title + (" · " if subtitle != "" else "")
	_toast_text.text = subtitle
	_toast_text.visible = subtitle != ""
	var seal_color: Color = _c_accent_deep
	if seal_text == "敌" or seal_text == "火":
		seal_color = Color("#C23B2B") if not night else Color("#D9543D")
	elif seal_text == "潮" or seal_text == "雾":
		seal_color = Color("#3E6B7A") if not night else Color("#7FA3AD")
	_toast_seal_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(seal_color, Color(0.0, 0.0, 0.0, 0.0), 0, 2, false, 2, 1)
	)
	var title_color: Color = _c_accent if warn else _c_text
	if night and warn:
		title_color = ThemePalette.CRIMSON_LIGHT
	var subtitle_color: Color = title_color
	_toast_title.add_theme_color_override("font_color", title_color)
	_toast_title.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_text.add_theme_color_override("font_color", subtitle_color)
	_toast_text.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_root.add_theme_stylebox_override("panel", _toast_style())


func _on_toast_finished() -> void:
	_toast_tween = null
	_toast_root.visible = false
	_toast_busy = false
	if not _toast_queue.is_empty():
		_play_toast_queue()


# ---------------------------------------------------------------------------
# 响应式与辅助
# ---------------------------------------------------------------------------
func set_portrait(value: bool) -> void:
	if _is_portrait == value:
		_apply_responsive_layout()
		return
	var modal_open := _paused or _help_visible or _end_visible
	_is_portrait = value
	if _built and not modal_open:
		# 正常游玩中旋转屏幕：重建一次，让 HUD 单行布局、弹窗结构与操控盘同步换向。
		_rebuild_ui()
	else:
		_apply_responsive_layout()


func _ui_scale() -> float:
	## 竖屏逻辑宽仍为 1280，物理窗口约 390px：按真实物理宽度算出 44px 触控目标，
	## 使弹窗按钮、关闭键与文字在窄屏上达到可点可读的物理尺寸。
	var vp := get_viewport_rect().size
	if vp.y <= vp.x * 1.05:
		return 1.0
	var window_px: float = float(get_viewport().size.x)
	if window_px >= 300.0 and window_px <= 900.0:
		return clampf(44.0 * (vp.x / window_px) / 38.0, 3.4, 4.35)
	# Web canvas/backing 可能报告为 1280；按 390px 设计基准固定 3.8。
	return 3.8


func _apply_responsive_layout() -> void:
	if _status_panel == null or _control_panel == null:
		return
	var width: float = size.x
	if _ui_stage != null and _ui_stage.size.x > 1.0:
		width = _ui_stage.size.x
	width = maxf(320.0, width)
	if _is_portrait:
		# 竖屏单行顶栏：左侧士气/稻浪 + 潮汐，右侧计时 + 三枚系统钮；
		# 两组成组靠边，390px 宽下不重叠、不折行。
		var status_width: float = 566.0
		_status_panel.anchor_left = 0.0
		_status_panel.anchor_right = 0.0
		_status_panel.anchor_top = 0.0
		_status_panel.anchor_bottom = 0.0
		_status_panel.offset_left = 46.0
		_status_panel.offset_right = 46.0 + status_width
		_status_panel.offset_top = 20.0
		_status_panel.offset_bottom = 184.0
		_control_panel.anchor_left = 1.0
		_control_panel.anchor_right = 1.0
		_control_panel.anchor_top = 0.0
		_control_panel.anchor_bottom = 0.0
		_control_panel.offset_left = -606.0
		_control_panel.offset_right = -46.0
		_control_panel.offset_top = 20.0
		_control_panel.offset_bottom = 184.0
		if _toast_root != null:
			# 紧贴操控盘上沿，不压城市南门与南河道。
			_toast_root.anchor_left = 0.0
			_toast_root.anchor_right = 1.0
			_toast_root.offset_left = 36.0
			_toast_root.offset_right = -36.0
			_toast_root.offset_top = -(PAD_TOP + 52.0 + 98.0)
			_toast_root.offset_bottom = -(PAD_TOP + 52.0)
		if _tide_banner_root != null:
			_tide_banner_root.offset_left = -380.0
			_tide_banner_root.offset_right = 380.0
			_tide_banner_root.offset_top = 200.0
			_tide_banner_root.offset_bottom = 292.0
		if _skill_button != null:
			# 竖屏大施法钮已并入底部操控盘中央，避免与令旗重复。
			_skill_button.visible = false
		if _touch_pad != null:
			_touch_pad.offset_top = -PAD_TOP
			_touch_pad.offset_bottom = -PAD_BOTTOM
		_set_portrait_fonts(true)
	else:
		_status_panel.anchor_left = 0.0
		_status_panel.anchor_right = 0.0
		_status_panel.offset_left = 16.0
		_status_panel.offset_right = 400.0
		_status_panel.offset_top = 8.0
		_status_panel.offset_bottom = 58.0
		_control_panel.anchor_left = 1.0
		_control_panel.anchor_right = 1.0
		_control_panel.offset_left = -312.0
		_control_panel.offset_right = -16.0
		_control_panel.offset_top = 8.0
		_control_panel.offset_bottom = 64.0
		var max_side: float = maxf(190.0, width * 0.5 - 58.0)
		var status_width: float = minf(330.0, max_side)
		var control_width: float = minf(270.0, max_side)
		_status_panel.offset_right = 16.0 + status_width
		_control_panel.offset_left = -16.0 - control_width
		_control_panel.offset_right = -16.0
		if _toast_root != null:
			_toast_root.anchor_left = 0.0
			_toast_root.anchor_right = 0.0
			_toast_root.offset_left = 16.0
			_toast_root.offset_right = 16.0 + minf(604.0, max_side * 1.6)
			_toast_root.offset_top = -42.0
			_toast_root.offset_bottom = -18.0
		if _skill_button != null:
			_skill_button.visible = false
		_set_portrait_fonts(false)
	_refresh_touch_pad_visibility()


func _set_portrait_fonts(portrait: bool) -> void:
	var value_size: int = 34 if portrait else 10
	var icon_side: float = 43.0 if portrait else 18.0
	if _morale_value != null:
		_morale_value.add_theme_font_size_override("font_size", value_size)
		_morale_value.custom_minimum_size.x = 92.0 if portrait else 36.0
	if _rice_value != null:
		_rice_value.add_theme_font_size_override("font_size", value_size)
		_rice_value.custom_minimum_size.x = 92.0 if portrait else 36.0
	if _morale_icon != null:
		_morale_icon.custom_minimum_size = Vector2(icon_side, icon_side)
	if _paddy_icon != null:
		_paddy_icon.custom_minimum_size = Vector2(icon_side, icon_side)
	if _morale_bar != null:
		_morale_bar.track_height = 12.0 if portrait else 4.0
		_morale_bar.custom_minimum_size = Vector2(230.0 if portrait else 96.0, 18.0 if portrait else 10.0)
	if _rice_bar != null:
		_rice_bar.track_height = 12.0 if portrait else 4.0
		_rice_bar.custom_minimum_size = Vector2(230.0 if portrait else 96.0, 18.0 if portrait else 10.0)
	if _morale_row != null:
		_morale_row.add_theme_constant_override("separation", 20 if portrait else 6)
	if _rice_row != null:
		_rice_row.add_theme_constant_override("separation", 20 if portrait else 6)
	if _tide_panel != null:
		_tide_panel.custom_minimum_size = Vector2(112.0, 112.0) if portrait else Vector2(38.0, 38.0)
	if _wave_label != null:
		_wave_label.add_theme_font_size_override("font_size", 34 if portrait else 9)
	if _time_label != null:
		_time_label.add_theme_font_size_override("font_size", 46 if portrait else 18)
	var hit_side: float = 108.0 if portrait else 48.0
	for button in [_pause_button, _restart_button, _help_button]:
		if button != null:
			button.custom_minimum_size = Vector2(hit_side, hit_side)
			button.icon_side = 52.0 if portrait else 19.0
	if _toast_seal_panel != null:
		_toast_seal_panel.custom_minimum_size = Vector2(44.0, 44.0) if portrait else Vector2(20.0, 20.0)
	if _toast_seal != null:
		_toast_seal.add_theme_font_size_override("font_size", 32 if portrait else 10)
	if _toast_title != null:
		_toast_title.add_theme_font_size_override("font_size", 32 if portrait else 11)
	if _toast_text != null:
		_toast_text.add_theme_font_size_override("font_size", 32 if portrait else 11)
	if _toast_row != null:
		_toast_row.add_theme_constant_override("separation", 14 if portrait else 7)
	if _tide_banner_title != null:
		_tide_banner_title.add_theme_font_size_override("font_size", 34 if portrait else 13)
	if _tide_banner_sub != null:
		_tide_banner_sub.add_theme_font_size_override("font_size", 28 if portrait else 10)


func _toggle_help() -> void:
	_set_help_visible(not _help_visible)


func _set_help_visible(value: bool, notify: bool = true) -> void:
	if _help_visible == value:
		return
	_help_visible = value
	if _help_overlay != null and is_instance_valid(_help_overlay):
		_help_overlay.visible = value
		if value:
			_help_opened_msec = Time.get_ticks_msec()
		if value and _modal_root != null:
			# 从暂停菜单打开时盖在暂停签之上。
			_modal_root.move_child(_help_overlay, _modal_root.get_child_count() - 1)
	if _help_button != null:
		_help_button.active = value
		_help_button.tooltip_text = "关闭规则" if value else "键位与规则"
		_help_button.queue_redraw()
	if value:
		if _help_close_button != null and is_instance_valid(_help_close_button):
			_help_close_button.grab_focus()
	else:
		if _pause_overlay != null and _pause_overlay.visible and _pause_resume_button != null:
			_pause_resume_button.grab_focus()
	if notify:
		help_toggled.emit(value)
	_refresh_touch_pad_visibility()


func _finish_intro() -> void:
	_intro_tween = null
	if _intro_node != null and is_instance_valid(_intro_node):
		_intro_node.queue_free()
	_intro_node = null
	_refresh_touch_pad_visibility()


func _clear_intro() -> void:
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	_intro_tween = null
	if _intro_node != null and is_instance_valid(_intro_node):
		_intro_node.queue_free()
	_intro_node = null
	_refresh_touch_pad_visibility()


func _panel_color(alpha: float) -> Color:
	return ThemePalette.with_alpha(_c_panel, alpha)


func _toast_style() -> StyleBox:
	## 战报不再铺长条底框：只留小方印与一行描边墨字，任何环境都不出现灰白盒子。
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = 0.0
	empty.content_margin_right = 0.0
	empty.content_margin_top = 0.0
	empty.content_margin_bottom = 0.0
	return empty


func _spacing_style() -> StyleBoxFlat:
	## 顶栏直接用宣纸留白，不再铺两块白卡；只保留内容边距，减少面板自身绘制。
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _panel_style(
	background: Color,
	border: Color,
	border_width: int = 1,
	radius: int = 5,
	with_shadow: bool = false,
	margin_h: float = 8.0,
	margin_v: float = 5.0
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_h
	style.content_margin_right = margin_h
	style.content_margin_top = margin_v
	style.content_margin_bottom = margin_v
	if with_shadow:
		style.shadow_color = _c_shadow
		style.shadow_size = 5
		style.shadow_offset = Vector2(2.0, 3.0)
	return style


func _add_text_outline(label: Label, outline_size: int) -> void:
	## 极轻底衬描边：宣纸、海雾与夜色下都能压住浅底，不额外加面板。
	label.add_theme_color_override("font_outline_color", _c_toast_outline)
	label.add_theme_constant_override("outline_size", outline_size)


func _make_icon(texture: Texture2D, side: float, color: Color) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(side, side)
	icon.self_modulate = color
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return icon


func _make_round_icon_button(texture: Texture2D, tip: String) -> RoundIconButton:
	var button := RoundIconButton.new()
	button.tooltip_text = tip
	button.set_icon_texture(texture)
	var surface := Color(0.957, 0.933, 0.882, 0.90) if not _night_mode else Color(0.071, 0.110, 0.165, 0.90)
	var border := Color(0.102, 0.125, 0.149, 0.16) if not _night_mode else Color(0.957, 0.925, 0.878, 0.16)
	button.set_colors(surface, border, _c_text, _c_accent)
	return button


func _make_label(text: String, size: int, color: Color, serif: bool = false, mono: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	if serif:
		label.add_theme_font_override("font", ThemePalette.serif_font())
	elif mono:
		label.add_theme_font_override("font", ThemePalette.mono_font())
	else:
		label.add_theme_font_override("font", ThemePalette.sans_font())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 10)
	button.add_theme_font_override("font", ThemePalette.sans_font())
	button.add_theme_color_override("font_color", _c_button_text)
	button.add_theme_color_override("font_hover_color", _c_button_hover_text)
	button.add_theme_color_override("font_pressed_color", _c_button_hover_text)
	button.add_theme_stylebox_override("normal", _button_style(_c_button_bg, ThemePalette.with_alpha(_c_border, 0.72)))
	button.add_theme_stylebox_override("hover", _button_style(_c_button_hover, _c_border))
	button.add_theme_stylebox_override("pressed", _button_style(_c_accent_deep, _c_border))
	button.custom_minimum_size = Vector2(52.0, 26.0)
	return button


func _button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 7.0
	style.content_margin_right = 7.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style


func _format_time(seconds: float) -> String:
	var total := int(maxf(0.0, seconds))
	var minutes := total / 60
	var secs := total % 60
	return "%02d:%02d" % [minutes, secs]
