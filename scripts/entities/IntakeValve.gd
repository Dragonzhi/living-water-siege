class_name IntakeValve
extends Node2D
## 城内引水闸 / 单向分流阀。
## 菱形石闸 + 可旋转木轮，开启时引水润田，关闭时防涝。

const HIT_RADIUS := 36.0

var valve: WaterNetwork.Valve = null
var network: WaterNetwork = null
var hovered: bool = false

var _time: float = 0.0
var _wheel_angle: float = 0.0
var _font_sans: Font
var _font_serif: Font


func setup(p_valve: WaterNetwork.Valve, p_network: WaterNetwork) -> void:
	valve = p_valve
	network = p_network
	position = valve.position
	name = "Valve_%s" % String(valve.id)
	z_index = 24
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	queue_redraw()


func _process(delta: float) -> void:
	if valve == null:
		return
	_time += delta
	var target: float = 1.0 if valve.is_open else 0.0
	valve.open_anim = lerpf(valve.open_anim, target, minf(1.0, delta * 12.0))
	_wheel_angle += delta * (0.35 + valve.open_anim * 2.4)
	queue_redraw()


func set_hovered(value: bool) -> void:
	if hovered == value:
		return
	hovered = value
	queue_redraw()


func get_hit_radius() -> float:
	return HIT_RADIUS


func _draw() -> void:
	if valve == null:
		return
	if _has_fire():
		var pulse: float = 0.5 + 0.35 * sin(_time * 10.0)
		draw_arc(Vector2.ZERO, 31.0 + pulse * 3.0, 0.0, TAU, 32, ThemePalette.with_alpha(ThemePalette.CRIMSON, 0.8), 2.2, true)

	if hovered:
		DrawKit.bracket(self, Rect2(-34.0, -34.0, 68.0, 66.0), ThemePalette.AMBER, 10.0, 2.2)
		var hint := "点击闭阀 · 防涝" if valve.is_open else "点击引水 · 润田"
		var hint_y: float = -92.0
		if _labels_below():
			hint_y = 58.0
		var box := Rect2(-56.0, hint_y, 112.0, 22.0)
		DrawKit.fill(self, box, ThemePalette.with_alpha(ThemePalette.INK, 0.92), 5.0, ThemePalette.AMBER, 1.2)
		DrawKit.label_center(self, _font_sans, box.get_center(), hint, 10, ThemePalette.PAPER_LIGHT, 104.0)

	_draw_base()
	_draw_wheel()
	_draw_labels()


func _draw_base() -> void:
	var shadow := PackedVector2Array([
		Vector2(5.0, -21.0), Vector2(30.0, 4.0), Vector2(5.0, 29.0), Vector2(-20.0, 4.0),
	])
	draw_colored_polygon(shadow, ThemePalette.SHADOW)

	var side := PackedVector2Array([
		Vector2(0.0, -20.0), Vector2(26.0, 6.0), Vector2(0.0, 32.0), Vector2(-26.0, 6.0),
	])
	draw_colored_polygon(side, ThemePalette.WALL_SIDE)
	side.append(side[0])
	draw_polyline(side, ThemePalette.INK, 1.6, true)

	var top := PackedVector2Array([
		Vector2(0.0, -26.0), Vector2(26.0, 0.0), Vector2(0.0, 26.0), Vector2(-26.0, 0.0),
	])
	var supply := 0.0
	if network != null:
		supply = network.get_valve_supply(valve.id)
	var top_color := ThemePalette.WALL_TOP
	if valve.is_open:
		top_color = ThemePalette.WALL_TOP.lerp(ThemePalette.WATER_LOW, 0.35)
	draw_colored_polygon(top, top_color)
	top.append(top[0])
	draw_polyline(top, ThemePalette.INK, 2.0, true)

	# 阀门内胆：开启时透出活水
	var inner := PackedVector2Array([
		Vector2(0.0, -16.0), Vector2(16.0, 0.0), Vector2(0.0, 16.0), Vector2(-16.0, 0.0),
	])
	var channel_color := ThemePalette.WATER_LOW.darkened(0.4)
	if valve.is_open:
		channel_color = ThemePalette.water_color(supply)
	draw_colored_polygon(inner, channel_color)
	inner.append(inner[0])
	draw_polyline(inner, ThemePalette.with_alpha(ThemePalette.INK, 0.7), 1.2, true)

	# 四角铆钉
	for p in [Vector2(0.0, -19.0), Vector2(19.0, 0.0), Vector2(0.0, 19.0), Vector2(-19.0, 0.0)]:
		draw_circle(p, 1.8, ThemePalette.with_alpha(ThemePalette.PAPER_SHADE, 0.85))


func _draw_wheel() -> void:
	var center := Vector2(0.0, 1.0)
	var radius: float = 9.0 + valve.open_anim * 2.0
	draw_circle(center + Vector2(1.5, 2.0), radius + 2.0, ThemePalette.with_alpha(ThemePalette.INK, 0.22))
	draw_circle(center, radius, ThemePalette.WOOD_LIGHT)
	draw_arc(center, radius, 0.0, TAU, 24, ThemePalette.INK, 1.6, true)
	for i in range(6):
		var a: float = _wheel_angle + TAU * float(i) / 6.0
		draw_line(center, center + Vector2(cos(a), sin(a)) * (radius - 1.5), ThemePalette.WOOD_DARK, 1.8, true)
	draw_circle(center, 2.4, ThemePalette.INK)


func _draw_labels() -> void:
	var state_text := "引水" if valve.is_open else "闭阀"
	var state_color := ThemePalette.JADE if valve.is_open else ThemePalette.AMBER
	var pill_y: float = 38.0 if _labels_below() else -54.0
	var pill := Rect2(-33.0, pill_y, 66.0, 21.0)
	DrawKit.fill(self, Rect2(pill.position + Vector2(2.0, 3.0), pill.size), ThemePalette.SHADOW_SOFT, 4.0)
	DrawKit.fill(self, pill, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.96), 4.0, ThemePalette.INK, 1.2)
	draw_rect(Rect2(pill.position.x + 3.0, pill.position.y + 4.0, 3.0, pill.size.y - 8.0), state_color)
	DrawKit.label_center(
		self,
		_font_sans,
		pill.get_center() + Vector2(2.0, 0.0),
		"%s · %s" % [valve.shortcut, state_text],
		10,
		ThemePalette.INK,
		60.0
	)


func _labels_below() -> bool:
	# 南侧引水闸贴近书院水车，名牌下挂以免遮住轮盘。
	return valve != null and valve.position.y > 400.0


func _has_fire() -> bool:
	if network == null:
		return false
	for field_id in network.get_valve_fields(valve.id):
		var field := network.get_field(field_id)
		if field != null and field.fire > 0.0:
			return true
	return false
