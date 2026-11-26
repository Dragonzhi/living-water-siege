class_name WaterGate
extends Node2D
## 上桥下闸的外水门实体视图。
## 数值在 WaterNetwork.Gate，本脚本只负责 2.5D 沙盘绘制与悬停反馈。

const HIT_RADIUS := 62.0

var gate: WaterNetwork.Gate = null
var network: WaterNetwork = null
var hovered: bool = false

var _time: float = 0.0
var _font_sans: Font
var _font_serif: Font
var _steam: CPUParticles2D = null
var _steam_texture: ImageTexture = null


func setup(p_gate: WaterNetwork.Gate, p_network: WaterNetwork) -> void:
	gate = p_gate
	network = p_network
	position = gate.position
	name = "Gate_%s" % String(gate.id)
	z_index = 20
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_build_steam()
	add_to_group("water_gates")
	queue_redraw()


func _process(delta: float) -> void:
	if gate == null:
		return
	_time += delta
	var target: float = 1.0 if gate.is_open else 0.0
	gate.open_anim = lerpf(gate.open_anim, target, minf(1.0, delta * 14.0))
	var wants_steam: bool = gate.enabled and not gate.is_open and gate.pressure >= 75.0
	if _steam != null and _steam.emitting != wants_steam:
		_steam.emitting = wants_steam
	queue_redraw()


func set_hovered(value: bool) -> void:
	if hovered == value:
		return
	hovered = value
	queue_redraw()


func get_hit_radius() -> float:
	return HIT_RADIUS


func get_nameplate_rect() -> Rect2:
	if gate == null or not gate.enabled:
		return Rect2(-54.0, -62.0, 108.0, 44.0)
	if absf(gate.facing.x) >= absf(gate.facing.y):
		var side: float = 1.0 if gate.facing.x >= 0.0 else -1.0
		return Rect2(-54.0 + side * 58.0, 50.0, 108.0, 44.0)
	if gate.facing.y < 0.0:
		# 北门：上方是 HUD 顶栏，名牌改挂门内左侧城墙上。
		return Rect2(-150.0, -26.0, 108.0, 44.0)
	# 南门：下方是河道视野，名牌改挂门内左侧。
	return Rect2(-150.0, 4.0, 108.0, 44.0)


func _is_horizontal() -> bool:
	return absf(gate.facing.x) >= absf(gate.facing.y)


func _draw() -> void:
	if gate == null:
		return
	if not gate.enabled:
		_draw_sealed_gate()
		return

	if gate.culvert_glow > 0.02:
		DrawKit.glow_circle(
			self,
			Vector2.ZERO,
			76.0,
			ThemePalette.with_alpha(ThemePalette.WATER_HIGH, gate.culvert_glow * 0.45),
			4
		)
	if gate.durability < 35.0:
		var danger_pulse: float = 0.35 + 0.25 * sin(_time * 8.0)
		draw_arc(
			Vector2.ZERO,
			50.0 + danger_pulse * 5.0,
			0.0,
			TAU,
			40,
			ThemePalette.with_alpha(ThemePalette.CRIMSON, danger_pulse),
			2.2,
			true
		)

	var jitter := 0.0
	if not gate.is_open and gate.pressure >= 75.0:
		# 高压只让门体自身轻微发颤，绝不推动相机。
		jitter = sin(_time * 41.0) * 1.05 + sin(_time * 67.0) * 0.3
		jitter = clampf(jitter, -1.4, 1.4)
	draw_set_transform(Vector2(jitter, 0.0), 0.0, Vector2.ONE)
	_draw_structure()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	_draw_nameplate()

	if hovered:
		DrawKit.bracket(self, Rect2(-60.0, -58.0, 120.0, 122.0), ThemePalette.AMBER, 15.0, 2.6)
		DrawKit.bracket(self, get_nameplate_rect().grow(3.0), ThemePalette.AMBER, 10.0, 2.0)
		_draw_hover_hint()


func _draw_structure() -> void:
	var horizontal := _is_horizontal()
	var water_color := ThemePalette.water_color(gate.pressure)
	var channel_rect: Rect2
	if horizontal:
		channel_rect = Rect2(-38.0, -20.0, 76.0, 40.0)
	else:
		channel_rect = Rect2(-20.0, -38.0, 40.0, 76.0)

	# 门下水面：压力越高越澄亮，开闸时白沫加速
	DrawKit.fill(self, channel_rect, water_color, 3.0, ThemePalette.INK, 1.8)
	_draw_channel_surface(channel_rect, horizontal)

	# 石砌桥台（分列水渠两侧）
	if horizontal:
		DrawKit.slab(self, Rect2(-30.0, -50.0, 60.0, 15.0), ThemePalette.WALL_TOP, ThemePalette.WALL_SIDE, ThemePalette.INK, 5.0, 2.0, Vector2(4.0, 5.0))
		DrawKit.slab(self, Rect2(-30.0, 35.0, 60.0, 15.0), ThemePalette.WALL_TOP, ThemePalette.WALL_SIDE, ThemePalette.INK, 5.0, 2.0, Vector2(4.0, 5.0))
	else:
		DrawKit.slab(self, Rect2(-50.0, -30.0, 15.0, 60.0), ThemePalette.WALL_TOP, ThemePalette.WALL_SIDE, ThemePalette.INK, 5.0, 2.0, Vector2(4.0, 5.0))
		DrawKit.slab(self, Rect2(35.0, -30.0, 15.0, 60.0), ThemePalette.WALL_TOP, ThemePalette.WALL_SIDE, ThemePalette.INK, 5.0, 2.0, Vector2(4.0, 5.0))

	# 压力鼓包：闭闸蓄压时水在门下微微鼓起
	if not gate.is_open:
		var bulge: float = 6.0 + gate.pressure * 0.1
		var bulge_color := ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.16 + gate.pressure / 100.0 * 0.22)
		if horizontal:
			draw_circle(Vector2(0.0, 2.0), bulge, bulge_color)
		else:
			draw_circle(Vector2(2.0, 0.0), bulge, bulge_color)

	# 木桥面
	var bridge_rect: Rect2
	if horizontal:
		bridge_rect = Rect2(-13.0, -46.0, 26.0, 92.0)
	else:
		bridge_rect = Rect2(-46.0, -13.0, 92.0, 26.0)
	DrawKit.slab(self, bridge_rect, ThemePalette.WOOD_LIGHT, ThemePalette.WOOD_DARK, ThemePalette.INK, 5.0, 3.0, Vector2(4.0, 5.0))

	# 桥板横纹与栏杆
	if horizontal:
		for y in range(-40, 38, 9):
			draw_line(Vector2(-12.0, float(y)), Vector2(12.0, float(y)), ThemePalette.with_alpha(ThemePalette.WOOD_DARK, 0.55), 1.0, true)
		draw_line(Vector2(-13.0, -44.0), Vector2(-13.0, 44.0), ThemePalette.INK, 2.0, true)
		draw_line(Vector2(13.0, -44.0), Vector2(13.0, 44.0), ThemePalette.INK, 2.0, true)
	else:
		for x in range(-40, 38, 9):
			draw_line(Vector2(float(x), -12.0), Vector2(float(x), 12.0), ThemePalette.with_alpha(ThemePalette.WOOD_DARK, 0.55), 1.0, true)
		draw_line(Vector2(-44.0, -13.0), Vector2(44.0, -13.0), ThemePalette.INK, 2.0, true)
		draw_line(Vector2(-44.0, 13.0), Vector2(44.0, 13.0), ThemePalette.INK, 2.0, true)

	# 两扇闸板：开闸时沿桥轴滑开
	_draw_gate_doors(horizontal)


func _build_steam() -> void:
	if _steam != null:
		return
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y in range(8):
		for x in range(8):
			var distance: float = Vector2(float(x) - 3.5, float(y) - 3.5).length() / 4.0
			var alpha: float = clampf(1.0 - distance, 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha * alpha))
	_steam_texture = ImageTexture.create_from_image(image)

	_steam = CPUParticles2D.new()
	_steam.name = "PressureSteam"
	_steam.amount = 14
	_steam.lifetime = 0.95
	_steam.one_shot = false
	_steam.emitting = false
	_steam.explosiveness = 0.0
	_steam.randomness = 0.55
	_steam.local_coords = false
	_steam.texture = _steam_texture
	_steam.position = Vector2(0.0, -9.0)
	_steam.direction = Vector2.UP
	_steam.spread = 34.0
	_steam.gravity = Vector2(0.0, -12.0)
	_steam.initial_velocity_min = 7.0
	_steam.initial_velocity_max = 18.0
	_steam.damping_min = 3.0
	_steam.damping_max = 8.0
	_steam.scale_amount_min = 1.2
	_steam.scale_amount_max = 3.0
	_steam.color = ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.4)
	_steam.z_index = 2
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.72, 1.0])
	gradient.colors = PackedColorArray([
		ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.42),
		ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.2),
		ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.0),
	])
	_steam.color_ramp = gradient
	add_child(_steam)


func _draw_channel_surface(channel_rect: Rect2, horizontal: bool) -> void:
	var speed: float = 42.0 + gate.pressure * 0.9
	if gate.is_open:
		speed += 110.0
	var count := 4
	for i in range(count):
		var phase: float = fposmod(_time * speed + float(i) * 37.0, 100.0) / 100.0
		var alpha: float = 0.16 + gate.pressure / 100.0 * 0.32
		if gate.is_open:
			alpha += 0.18
		if horizontal:
			var x: float = channel_rect.position.x + 6.0 + phase * (channel_rect.size.x - 12.0)
			var y: float = channel_rect.position.y + 8.0 + float(i % 2) * 20.0
			draw_line(Vector2(x, y), Vector2(x + 12.0, y), ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha), 1.6, true)
		else:
			var y2: float = channel_rect.position.y + 6.0 + phase * (channel_rect.size.y - 12.0)
			var x2: float = channel_rect.position.x + 8.0 + float(i % 2) * 20.0
			draw_line(Vector2(x2, y2), Vector2(x2, y2 + 12.0), ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha), 1.6, true)

	if gate.is_open and gate.pressure >= 45.0:
		var gap_alpha: float = 0.2 + gate.pressure / 100.0 * 0.25
		if horizontal:
			draw_rect(Rect2(-16.0, -10.0, 32.0, 20.0), ThemePalette.with_alpha(ThemePalette.WATER_FOAM, gap_alpha))
		else:
			draw_rect(Rect2(-10.0, -16.0, 20.0, 32.0), ThemePalette.with_alpha(ThemePalette.WATER_FOAM, gap_alpha))


func _draw_gate_doors(horizontal: bool) -> void:
	var open_offset: float = gate.open_anim * 18.0
	var door_color: Color = ThemePalette.WALL_PLUG
	var door_outline: Color = ThemePalette.INK
	if gate.hit_flash > 0.0:
		door_color = ThemePalette.CRIMSON.lerp(ThemePalette.WALL_PLUG, 1.0 - gate.hit_flash)
		door_outline = ThemePalette.CRIMSON_DEEP

	if horizontal:
		var top_rect := Rect2(-17.0, -18.0 - open_offset, 34.0, 17.0)
		var bottom_rect := Rect2(-17.0, 1.0 + open_offset, 34.0, 17.0)
		DrawKit.slab(self, top_rect, door_color, door_color.darkened(0.28), door_outline, 3.0, 2.0, Vector2(2.0, 3.0))
		DrawKit.slab(self, bottom_rect, door_color, door_color.darkened(0.28), door_outline, 3.0, 2.0, Vector2(2.0, 3.0))
		for rect in [top_rect, bottom_rect]:
			draw_line(Vector2(rect.position.x + 4.0, rect.get_center().y), Vector2(rect.end.x - 4.0, rect.get_center().y), ThemePalette.with_alpha(ThemePalette.INK, 0.5), 1.2, true)
	else:
		var left_rect := Rect2(-18.0 - open_offset, -17.0, 17.0, 34.0)
		var right_rect := Rect2(1.0 + open_offset, -17.0, 17.0, 34.0)
		DrawKit.slab(self, left_rect, door_color, door_color.darkened(0.28), door_outline, 3.0, 2.0, Vector2(2.0, 3.0))
		DrawKit.slab(self, right_rect, door_color, door_color.darkened(0.28), door_outline, 3.0, 2.0, Vector2(2.0, 3.0))
		for rect in [left_rect, right_rect]:
			draw_line(Vector2(rect.get_center().x, rect.position.y + 4.0), Vector2(rect.get_center().x, rect.end.y - 4.0), ThemePalette.with_alpha(ThemePalette.INK, 0.5), 1.2, true)


func _draw_nameplate() -> void:
	var plate := get_nameplate_rect()
	DrawKit.fill(self, Rect2(plate.position + Vector2(2.0, 3.0), plate.size), ThemePalette.with_alpha(ThemePalette.INK, 0.12), 5.0)
	DrawKit.fill(
		self,
		plate,
		ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.86),
		5.0,
		ThemePalette.with_alpha(ThemePalette.INK, 0.52),
		1.0
	)

	var cx: float = plate.get_center().x
	var band_color := _status_color()
	draw_rect(Rect2(plate.position.x + 4.0, plate.position.y + 5.0, 3.0, plate.size.y - 10.0), ThemePalette.with_alpha(band_color, 0.86))

	var title := gate.full_name
	if gate.shortcut != "":
		title = "[%s] %s" % [gate.shortcut, gate.full_name]
	DrawKit.label_center(
		self,
		_font_sans,
		Vector2(cx, plate.position.y + 13.0),
		title,
		10,
		ThemePalette.INK,
		100.0
	)

	var status := _status_text()
	var status_color := _status_color()
	DrawKit.label_center(
		self,
		_font_serif,
		Vector2(cx, plate.position.y + 26.0),
		status,
		9,
		ThemePalette.with_alpha(status_color, 0.92),
		98.0
	)

	# 水压条：45% / 75% 两个刻度点，不写百分比
	var bar := Rect2(cx - 43.0, plate.end.y - 13.0, 86.0, 4.0)
	draw_rect(bar, ThemePalette.with_alpha(ThemePalette.INK, 0.78))
	var fill_rect := Rect2(bar.position, Vector2(bar.size.x * clampf(gate.pressure / 100.0, 0.0, 1.0), bar.size.y))
	draw_rect(fill_rect, ThemePalette.water_color(gate.pressure))
	draw_line(Vector2(bar.position.x + bar.size.x * 0.45, bar.position.y), Vector2(bar.position.x + bar.size.x * 0.45, bar.end.y), ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.7), 1.0)
	draw_line(Vector2(bar.position.x + bar.size.x * 0.75, bar.position.y), Vector2(bar.position.x + bar.size.x * 0.75, bar.end.y), ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.9), 1.0)
	draw_rect(bar, ThemePalette.with_alpha(ThemePalette.INK, 0.62), false, 1.0)

	# 耐久条始终可见，让玩家在敌船围攻时能读懂水门还剩多少
	var hp_rect := Rect2(cx - 43.0, plate.end.y - 6.5, 86.0, 3.0)
	draw_rect(hp_rect, ThemePalette.with_alpha(ThemePalette.INK, 0.7))
	var hp_ratio: float = clampf(gate.durability / maxf(0.01, gate.max_durability), 0.0, 1.0)
	var hp_color := ThemePalette.JADE
	if hp_ratio <= 0.35:
		hp_color = ThemePalette.CRIMSON
	elif hp_ratio <= 0.6:
		hp_color = ThemePalette.AMBER
	draw_rect(Rect2(hp_rect.position, Vector2(hp_rect.size.x * hp_ratio, hp_rect.size.y)), hp_color)
	draw_rect(hp_rect, ThemePalette.with_alpha(ThemePalette.INK, 0.42), false, 1.0)

	# 闭门蓄压修补中：牌角一枚青绿「修」印
	if gate.repairing:
		var badge := Vector2(plate.end.x - 10.0, plate.position.y + 10.0)
		draw_circle(badge, 7.0, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.92))
		draw_arc(badge, 7.0, 0.0, TAU, 18, ThemePalette.JADE, 1.1, true)
		draw_line(badge + Vector2(-3.0, 0.0), badge + Vector2(3.0, 0.0), ThemePalette.JADE.darkened(0.22), 1.4, true)
		draw_line(badge + Vector2(0.0, -3.0), badge + Vector2(0.0, 3.0), ThemePalette.JADE.darkened(0.22), 1.4, true)
		var pulse: float = 0.35 + 0.2 * sin(_time * 6.0)
		draw_circle(badge, 10.5, ThemePalette.with_alpha(ThemePalette.JADE_LIGHT, pulse * 0.2))


func _status_text() -> String:
	if gate.is_open:
		return "开闸 · 泄流"
	if gate.pressure >= 75.0:
		return "狂澜将倾"
	if gate.pressure >= 45.0:
		return "澄蓝可冲"
	return "闭闸蓄压"


func _status_color() -> Color:
	if gate.is_open:
		return ThemePalette.WATER_LOW.darkened(0.08)
	if gate.pressure >= 75.0:
		return ThemePalette.CRIMSON_DEEP
	if gate.pressure >= 45.0:
		return ThemePalette.WATER_LOW
	return ThemePalette.INK_SOFT


func _draw_hover_hint() -> void:
	var hint := "点击闭闸 · 蓄压" if gate.is_open else "点击开闸 · 泄洪"
	var box := Rect2(-54.0, -76.0, 108.0, 22.0)
	DrawKit.fill(self, box, ThemePalette.with_alpha(ThemePalette.INK, 0.92), 5.0, ThemePalette.AMBER, 1.2)
	DrawKit.label_center(self, _font_sans, box.get_center(), hint, 11, ThemePalette.PAPER_LIGHT, 100.0)


func _draw_sealed_gate() -> void:
	var horizontal := _is_horizontal()
	var channel_rect: Rect2
	if horizontal:
		channel_rect = Rect2(-36.0, -18.0, 72.0, 36.0)
	else:
		channel_rect = Rect2(-18.0, -36.0, 36.0, 72.0)
	DrawKit.fill(self, channel_rect, ThemePalette.PAPER_SHADE.darkened(0.18), 3.0, ThemePalette.INK, 1.8)

	var bridge_rect: Rect2
	if horizontal:
		bridge_rect = Rect2(-14.0, -44.0, 28.0, 88.0)
	else:
		bridge_rect = Rect2(-44.0, -14.0, 88.0, 28.0)
	DrawKit.slab(self, bridge_rect, ThemePalette.WALL_TOP.darkened(0.16), ThemePalette.WALL_SIDE, ThemePalette.INK, 4.0, 3.0, Vector2(4.0, 5.0))

	if horizontal:
		for y in range(-38, 36, 11):
			draw_line(Vector2(-13.0, float(y)), Vector2(13.0, float(y)), ThemePalette.with_alpha(ThemePalette.INK, 0.4), 1.0)
	else:
		for x in range(-38, 36, 11):
			draw_line(Vector2(float(x), -13.0), Vector2(float(x), 13.0), ThemePalette.with_alpha(ThemePalette.INK, 0.4), 1.0)

	# 封存门不设悬浮牌，只在桥心盖一枚退色朱印，避免遮挡水田
	DrawKit.seal(
		self,
		_font_serif,
		Rect2(-14.0, -44.0, 28.0, 28.0),
		"封",
		ThemePalette.with_alpha(ThemePalette.CRIMSON_DEEP, 0.78),
		15
	)
