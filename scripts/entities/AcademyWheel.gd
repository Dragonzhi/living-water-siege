class_name AcademyWheel
extends Node2D
## 中央「十三进士书院 · 活水水车」。
## 水车转速由健康水田数量驱动；底座外环以石青→鎏金显示守望令充能。

const HIT_RADIUS := 62.0

var academy: WaterNetwork.Academy = null
var network: WaterNetwork = null
var hovered: bool = false

var _time: float = 0.0
var _wheel_angle: float = 0.0
var _wheel_speed: float = 0.0
var _font_sans: Font
var _font_serif: Font


func setup(p_academy: WaterNetwork.Academy, p_network: WaterNetwork) -> void:
	academy = p_academy
	network = p_network
	position = academy.position
	name = "AcademyWheel"
	z_index = 18
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	queue_redraw()


func _process(delta: float) -> void:
	if academy == null:
		return
	_time += delta
	var avg_pressure: float = 0.0
	if network != null:
		avg_pressure = network.get_average_pressure()
	var healthy: int = network.get_healthy_field_count() if network != null else 0
	# 健康水田越多，水车转得越快；全田旱涝时明显迟滞。
	var target_speed: float = 0.28 + float(healthy) * 0.95 + avg_pressure / 100.0 * 0.55
	_wheel_speed = lerpf(_wheel_speed, target_speed, minf(1.0, delta * 2.2))
	_wheel_angle += delta * _wheel_speed
	queue_redraw()


func set_hovered(value: bool) -> void:
	if hovered == value:
		return
	hovered = value
	queue_redraw()


func get_hit_radius() -> float:
	return HIT_RADIUS


func _draw() -> void:
	if academy == null:
		return
	var avg_pressure: float = 0.0
	if network != null:
		avg_pressure = network.get_average_pressure()
	var ready := academy.charge >= 100.0

	if ready:
		var halo: float = 0.14 + 0.06 * sin(_time * 5.0)
		DrawKit.glow_circle(self, Vector2.ZERO, 82.0, ThemePalette.with_alpha(ThemePalette.AMBER, halo), 4)

	_draw_basin(avg_pressure)
	_draw_charge_ring(ready)
	_draw_pavilion()
	_draw_wheel()

	if hovered:
		draw_arc(Vector2.ZERO, HIT_RADIUS - 4.0, 0.0, TAU, 48, ThemePalette.AMBER, 2.2, true)
		var hint := "点击 · 活水守望令" if ready else "书院 · 守望令蓄能"
		var box := Rect2(-62.0, 76.0, 124.0, 22.0)
		DrawKit.fill(self, box, ThemePalette.with_alpha(ThemePalette.INK, 0.92), 5.0, ThemePalette.AMBER, 1.2)
		DrawKit.label_center(self, _font_sans, box.get_center(), hint, 10, ThemePalette.PAPER_LIGHT, 116.0)

	_draw_label(ready)


func _draw_basin(avg_pressure: float) -> void:
	draw_circle(Vector2(6.0, 9.0), 53.0, ThemePalette.SHADOW)
	draw_circle(Vector2(0.0, 5.0), 52.0, ThemePalette.WALL_SIDE)
	draw_circle(Vector2.ZERO, 52.0, ThemePalette.WALL_TOP)
	draw_arc(Vector2.ZERO, 52.0, 0.0, TAU, 48, ThemePalette.INK, 2.0, true)

	var water_color := ThemePalette.water_color(avg_pressure)
	draw_circle(Vector2.ZERO, 45.0, water_color)
	draw_circle(Vector2.ZERO, 45.0, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.06))
	draw_arc(Vector2.ZERO, 45.0, 0.0, TAU, 48, ThemePalette.with_alpha(ThemePalette.INK, 0.62), 1.6, true)

	# 石砌水枢边缘刻度
	for i in range(16):
		var a: float = TAU * float(i) / 16.0
		var inner := Vector2(cos(a), sin(a)) * 46.0
		var outer := Vector2(cos(a), sin(a)) * 51.0
		draw_line(inner, outer, ThemePalette.with_alpha(ThemePalette.INK, 0.32), 1.2, true)

	# 水面涟漪
	for i in range(2):
		var phase: float = fposmod(_time * 0.4 + float(i) * 0.5, 1.0)
		var radius: float = 8.0 + phase * 34.0
		var alpha: float = (1.0 - phase) * 0.16
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha), 1.2, true)


func _draw_charge_ring(ready: bool) -> void:
	var radius := 59.0
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 56, ThemePalette.with_alpha(ThemePalette.INK, 0.22), 4.2, true)
	var ratio: float = clampf(academy.charge / 100.0, 0.0, 1.0)
	var color := ThemePalette.WATER_LOW.lerp(ThemePalette.AMBER, ratio)
	if ready:
		color = ThemePalette.AMBER_LIGHT
	draw_arc(
		Vector2.ZERO,
		radius,
		-PI * 0.5,
		-PI * 0.5 + TAU * ratio,
		56,
		color,
		4.2,
		true
	)
	# 四处石青刻度，读环不读数字
	for i in range(4):
		var angle: float = -PI * 0.5 + TAU * float(i) / 4.0
		var inner := Vector2(cos(angle), sin(angle)) * (radius - 3.0)
		var outer := Vector2(cos(angle), sin(angle)) * (radius + 3.0)
		draw_line(inner, outer, ThemePalette.with_alpha(ThemePalette.INK, 0.34), 1.0, true)
	if ratio > 0.01:
		var head_angle: float = -PI * 0.5 + TAU * ratio
		draw_circle(Vector2(cos(head_angle), sin(head_angle)) * radius, 2.4, color)
	if ready:
		draw_arc(Vector2.ZERO, radius + 3.0, 0.0, TAU, 56, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.4), 1.2, true)


func _draw_pavilion() -> void:
	var base := Rect2(-31.0, -35.0, 24.0, 20.0)
	DrawKit.slab(self, base, ThemePalette.PAPER_SHADE, ThemePalette.WALL_SIDE, ThemePalette.INK, 4.0, 2.0, Vector2(3.0, 4.0))

	for x in [-9.0, 9.0]:
		draw_line(
			Vector2(-19.0 + x, -17.0),
			Vector2(-19.0 + x, -29.0),
			ThemePalette.WOOD_DARK,
			2.0,
			true
		)

	var roof_center := Vector2(-19.0, -32.0)
	var roof := PackedVector2Array([
		roof_center + Vector2(-18.0, 3.0),
		roof_center + Vector2(-10.0, -7.0),
		roof_center + Vector2(0.0, -11.0),
		roof_center + Vector2(10.0, -7.0),
		roof_center + Vector2(18.0, 3.0),
		roof_center + Vector2(7.0, 1.0),
		roof_center + Vector2(0.0, 2.5),
		roof_center + Vector2(-7.0, 1.0),
	])
	draw_colored_polygon(roof, ThemePalette.WALL_SIDE)
	roof.append(roof[0])
	draw_polyline(roof, ThemePalette.INK, 1.8, true)
	for i in range(1, 4):
		var t: float = float(i) / 4.0
		draw_line(
			roof_center + Vector2(-16.0 * t, 2.0),
			roof_center + Vector2(16.0 * t, 2.0),
			ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.4),
			1.0,
			true
		)
	draw_circle(roof_center + Vector2(0.0, -8.0), 1.8, ThemePalette.AMBER_LIGHT)

	# 檐下暖灯
	var lamp_alpha: float = 0.55 + 0.2 * sin(_time * 3.6)
	draw_circle(Vector2(-19.0, -18.0), 5.5, ThemePalette.with_alpha(ThemePalette.AMBER, lamp_alpha * 0.35))
	draw_circle(Vector2(-19.0, -18.0), 2.2, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, lamp_alpha))


func _draw_wheel() -> void:
	var center := Vector2(13.0, 8.0)
	var radius := 29.0
	draw_circle(center + Vector2(2.0, 3.0), radius + 1.5, ThemePalette.with_alpha(ThemePalette.INK, 0.2))

	var rim_color := ThemePalette.WOOD
	if academy.charge >= 100.0:
		rim_color = ThemePalette.WOOD_LIGHT
	for i in range(8):
		var a: float = _wheel_angle + TAU * float(i) / 8.0
		var spoke_end := center + Vector2(cos(a), sin(a)) * radius
		draw_line(center, spoke_end, ThemePalette.WOOD_DARK, 2.2, true)
		var paddle_dir := Vector2(-sin(a), cos(a))
		draw_line(spoke_end - paddle_dir * 4.0, spoke_end + paddle_dir * 4.0, rim_color, 2.4, true)

	draw_arc(center, radius, 0.0, TAU, 40, ThemePalette.WOOD_DARK, 2.0, true)
	draw_circle(center, 5.0, ThemePalette.WOOD_LIGHT)
	draw_arc(center, 5.0, 0.0, TAU, 18, ThemePalette.INK, 1.4, true)
	draw_circle(center, 1.8, ThemePalette.INK)


func _draw_label(ready: bool) -> void:
	var crowded := _central_valve_nearby()
	if crowded:
		# 四阀关卡里南北引水闸贴近水车，改用左侧小印，避免与闸门名牌互叠。
		DrawKit.seal(self, _font_serif, Rect2(-80.0, -68.0, 24.0, 24.0), "书", ThemePalette.CRIMSON, 13)
		if ready:
			draw_circle(Vector2(-68.0, -80.0), 2.4, ThemePalette.AMBER_LIGHT)
	else:
		var tag_rect := Rect2(-48.0, -76.0, 96.0, 21.0)
		DrawKit.fill(self, Rect2(tag_rect.position + Vector2(2.0, 3.0), tag_rect.size), ThemePalette.SHADOW_SOFT, 4.0)
		DrawKit.fill(self, tag_rect, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.95), 4.0, ThemePalette.with_alpha(ThemePalette.INK, 0.6), 1.0)
		DrawKit.label_center(self, _font_serif, tag_rect.get_center(), "十三进士书院", 10, ThemePalette.INK, 90.0)

	# 未满时只保留环槽；满 100% 才浮现印章式 [Space] 提示。
	if not ready:
		return
	var prompt := Rect2(-62.0, 56.0, 124.0, 21.0)
	if crowded:
		# 四阀关卡：提示移到水车左下，避开南引水闸。
		prompt = Rect2(-158.0, 60.0, 124.0, 21.0)
	DrawKit.fill(self, Rect2(prompt.position + Vector2(2.0, 3.0), prompt.size), ThemePalette.with_alpha(ThemePalette.INK, 0.22), 4.0)
	DrawKit.fill(
		self,
		prompt,
		ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.94),
		4.0,
		ThemePalette.AMBER,
		1.4
	)
	draw_rect(Rect2(prompt.position.x + 4.0, prompt.position.y + 5.0, 3.0, prompt.size.y - 10.0), ThemePalette.CRIMSON)
	DrawKit.label_center(
		self,
		_font_serif,
		prompt.get_center() + Vector2(2.0, 0.0),
		"[Space] 守望令",
		10,
		ThemePalette.CRIMSON_DEEP,
		112.0
	)


func _central_valve_nearby() -> bool:
	if network == null or academy == null:
		return false
	for valve_id in network.valve_order:
		var valve := network.get_valve(valve_id)
		if valve == null:
			continue
		if absf(valve.position.x - academy.position.x) < 70.0 and absf(valve.position.y - academy.position.y) < 100.0:
			return true
	return false
