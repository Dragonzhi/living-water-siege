class_name WaterSurge
extends Node2D
## 开闸后沿外水道冲出的三级浪潮。
## 位移与碰撞判定由 GamePlay 驱动；本节点负责木刻卷浪外观、溅射水花与命中记录。
## 1 级涌流 / 2 级急流 / 3 级狂澜的破船规则在 EnemyBoat.resolve_surge() 中硬分化。

## 三级狂澜最多击穿的船数；由 GameConfig.water_network.surge_max_pierce[2] 注入。
var tier3_hit_limit: int = 4

var gate_id: StringName = &""
var direction: Vector2 = Vector2.RIGHT
var speed: float = 560.0
var width: float = 44.0
var damage: float = 0.0
var knockback: float = 220.0
var tier: int = 1
var is_fury: bool = false
var max_distance: float = 410.0
var distance: float = 0.0
var finished: bool = false
var hit_ids: Dictionary = {}
var hit_count: int = 0

var _time: float = 0.0
var _spray_texture: ImageTexture = null


func setup(gate: WaterNetwork.Gate, power: float, p_tier: int, p_max_distance: float = -1.0) -> void:
	gate_id = gate.id
	direction = gate.facing.normalized()
	tier = clampi(p_tier, 1, 3)
	is_fury = tier == 3
	position = gate.position + direction * 18.0

	match tier:
		1:
			speed = 500.0 + power * 70.0
			width = 34.0
			damage = 24.0
			knockback = 155.0 + power * 30.0
			max_distance = 252.0 if absf(direction.x) > 0.5 else 168.0
		2:
			speed = 610.0 + power * 70.0
			width = 52.0
			damage = 130.0
			knockback = 275.0 + power * 35.0
			max_distance = 430.0 if absf(direction.x) > 0.5 else 286.0
		_:
			speed = 760.0
			width = 72.0
			damage = 9999.0
			knockback = 430.0
			max_distance = 1180.0 if absf(direction.x) > 0.5 else 760.0

	if p_max_distance > 0.0:
		max_distance = p_max_distance
	hit_count = 0
	tier3_hit_limit = clampi(int(GameConfig.surge_max_pierce()[2]), 1, 99)
	z_index = 26
	if tier >= 2:
		var glow := PulseGlow.new()
		glow.setup(
			Vector2(width * 2.2, width * 1.35),
			ThemePalette.WATER_FOAM if is_fury else ThemePalette.WATER_HIGH,
			0.30 if is_fury else 0.20,
			Vector2.RIGHT,
			-1.0
		)
		glow.position = Vector2(-width * 1.1, -width * 0.675)
		glow.rotation = atan2(direction.y, direction.x)
		add_child(glow)

	_build_spray()
	queue_redraw()


func _build_spray() -> void:
	_spray_texture = _make_soft_dot()
	var foam := ThemePalette.WATER_FOAM
	var cyan := ThemePalette.WATER_HIGH
	var gold := ThemePalette.AMBER_LIGHT

	# 随浪推进的两侧飞溅：1 级 12 粒、2 级 26 粒、3 级 44 粒。
	match tier:
		1:
			for side in [-1.0, 1.0]:
				_spawn_spray(side, 6, foam, 20.0, 48.0, 0.7, 1.8, 0.42, -1)
		2:
			for side in [-1.0, 1.0]:
				_spawn_spray(side, 7, foam, 28.0, 78.0, 0.8, 2.3, 0.50, -1)
				_spawn_spray(side, 6, cyan, 30.0, 84.0, 0.7, 2.1, 0.48, -1)
			# 急流的明显拖尾水雾
			_spawn_mist(8, ThemePalette.with_alpha(foam, 0.30), 0.55)
		_:
			for side in [-1.0, 1.0]:
				_spawn_spray(side, 12, foam, 36.0, 112.0, 1.0, 3.2, 0.58, -1)
				_spawn_spray(side, 10, gold if side > 0.0 else cyan, 34.0, 104.0, 0.9, 2.8, 0.55, -1)
			# 狂澜拖尾泡沫带
			_spawn_mist(12, ThemePalette.with_alpha(foam, 0.22), 0.62)
			# 开闸瞬间闸口扇形白沫爆发（一次发射，留在原地）
			_spawn_gate_burst(18)


func _make_soft_dot() -> ImageTexture:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y in range(8):
		for x in range(8):
			var distance_to_center: float = Vector2(float(x) - 3.5, float(y) - 3.5).length() / 4.0
			var alpha: float = clampf(1.0 - distance_to_center, 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha * alpha))
	return ImageTexture.create_from_image(image)


func _spawn_spray(
	side: float,
	amount: int,
	color: Color,
	speed_min: float,
	speed_max: float,
	scale_min: float,
	scale_max: float,
	lifetime: float,
	layer: int
) -> void:
	var spray := CPUParticles2D.new()
	spray.amount = amount
	spray.lifetime = lifetime
	spray.one_shot = false
	spray.emitting = false
	spray.explosiveness = 0.06
	spray.randomness = 0.58
	spray.local_coords = true
	spray.texture = _spray_texture
	spray.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	spray.emission_sphere_radius = 3.5
	spray.position = Vector2(width * 0.24, side * width * 0.36)
	spray.direction = Vector2(-0.35, side).normalized()
	spray.spread = 38.0
	# 水花不落回地面：以 damping 模拟水阻减速，尺寸随生命周期缩小淡出。
	spray.gravity = Vector2.ZERO
	spray.initial_velocity_min = speed_min
	spray.initial_velocity_max = speed_max
	spray.damping_min = 9.0
	spray.damping_max = 20.0
	spray.scale_amount_min = scale_min
	spray.scale_amount_max = scale_max
	spray.angle_min = 0.0
	spray.angle_max = 360.0
	spray.scale_amount_curve = _shrink_curve()
	spray.color_ramp = _fade_ramp(color)
	spray.color = Color.WHITE
	spray.z_index = layer
	add_child(spray)
	spray.reset_physics_interpolation()
	spray.emitting = true


func _spawn_mist(amount: int, color: Color, lifetime: float) -> void:
	var mist := CPUParticles2D.new()
	mist.amount = amount
	mist.lifetime = lifetime
	mist.one_shot = false
	mist.emitting = false
	mist.explosiveness = 0.04
	mist.randomness = 0.62
	mist.local_coords = false
	mist.texture = _spray_texture
	mist.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	mist.emission_sphere_radius = 6.0
	mist.position = Vector2(-width * 0.55, 0.0)
	mist.direction = Vector2.LEFT
	mist.spread = 46.0
	mist.gravity = Vector2.ZERO
	mist.initial_velocity_min = 10.0
	mist.initial_velocity_max = 38.0
	mist.damping_min = 6.0
	mist.damping_max = 13.0
	mist.scale_amount_min = 1.8
	mist.scale_amount_max = 4.8
	mist.scale_amount_curve = _shrink_curve()
	mist.color_ramp = _fade_ramp(color)
	mist.color = Color.WHITE
	mist.z_index = -2
	add_child(mist)
	mist.reset_physics_interpolation()
	mist.emitting = true


func _spawn_gate_burst(amount: int) -> void:
	var burst := CPUParticles2D.new()
	burst.amount = amount
	burst.lifetime = 0.55
	burst.one_shot = true
	burst.emitting = false
	burst.explosiveness = 1.0
	burst.randomness = 0.35
	burst.local_coords = false
	burst.texture = _spray_texture
	burst.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 7.0
	burst.position = -direction * 18.0
	burst.direction = direction
	burst.spread = 58.0
	burst.gravity = Vector2.ZERO
	burst.initial_velocity_min = 90.0
	burst.initial_velocity_max = 210.0
	burst.damping_min = 8.0
	burst.damping_max = 18.0
	burst.scale_amount_min = 1.2
	burst.scale_amount_max = 3.8
	burst.scale_amount_curve = _shrink_curve()
	burst.color_ramp = _fade_ramp(ThemePalette.WATER_FOAM)
	burst.color = Color.WHITE
	burst.z_index = -1
	add_child(burst)
	burst.reset_physics_interpolation()
	burst.emitting = true


func _shrink_curve() -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(0.55, 0.62))
	curve.add_point(Vector2(1.0, 0.12))
	return curve


func _fade_ramp(color: Color) -> Gradient:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	gradient.colors = PackedColorArray([
		Color(color.r, color.g, color.b, color.a),
		Color(color.r, color.g, color.b, color.a * 0.58),
		Color(color.r, color.g, color.b, 0.0),
	])
	return gradient


func step(delta: float) -> void:
	if finished:
		return
	_time += delta
	var advance: float = speed * delta
	position += direction * advance
	distance += advance
	if distance >= max_distance:
		finished = true
	var ratio: float = clampf(distance / maxf(1.0, max_distance), 0.0, 1.0)
	modulate.a = 1.0 - smoothstep(0.84, 1.0, ratio)
	queue_redraw()


func can_hit(boat: EnemyBoat) -> bool:
	if boat == null or boat.dead or boat.retreating or boat.gate_id != gate_id:
		return false
	# 仍在河道末端淡出区渐显的船不参与碰撞：狂澜不会把“刚露头”的船直接清屏。
	if boat.entry_alpha < 0.98:
		return false
	if tier >= 3 and hit_count >= tier3_hit_limit:
		return false
	var id: int = int(boat.get_instance_id())
	if hit_ids.has(id):
		return false
	return boat.position.distance_to(position) <= width * 0.72 + boat.length * 0.5


func register_hit(boat: EnemyBoat) -> void:
	hit_ids[int(boat.get_instance_id())] = true
	hit_count += 1
	if tier >= 3 and hit_count >= tier3_hit_limit:
		finished = true


func _crescent_points(
	center_x: float,
	radius: float,
	half_angle: float,
	thickness: float,
	segments: int = 20
) -> PackedVector2Array:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in range(segments + 1):
		var angle: float = -half_angle + 2.0 * half_angle * float(i) / float(segments)
		outer.append(Vector2(center_x + cos(angle) * radius, sin(angle) * radius))
		inner.append(Vector2(center_x + cos(angle) * (radius - thickness), sin(angle) * (radius - thickness)))
	var polygon := outer
	for i in range(inner.size() - 1, -1, -1):
		polygon.append(inner[i])
	return polygon


func _draw() -> void:
	if finished:
		return
	var angle: float = atan2(direction.y, direction.x)
	draw_set_transform(Vector2.ZERO, angle, Vector2.ONE)

	var body_color := ThemePalette.WATER_HIGH
	var foam_color := ThemePalette.WATER_FOAM
	var glint_color := ThemePalette.AMBER_LIGHT if is_fury else ThemePalette.PAPER_LIGHT
	var back_len: float = 80.0 if is_fury else (62.0 if tier == 2 else 44.0)

	# 半透明水体拖尾：从浪头向后铺开，避免“孤立白条”。
	var body := PackedVector2Array()
	for i in range(17):
		var a: float = -1.12 + 2.24 * float(i) / 16.0
		body.append(Vector2(-width * 0.10 + cos(a) * width * 0.58, sin(a) * width * 0.58))
	body.append(Vector2(-back_len, width * 0.22))
	body.append(Vector2(-back_len, -width * 0.22))
	var body_alpha := 0.34 if tier == 1 else (0.44 if tier == 2 else 0.52)
	draw_colored_polygon(body, ThemePalette.with_alpha(body_color, body_alpha))
	if tier >= 3:
		# 狂澜尾部的金色滚沫，让满河道怒涛有重量。
		draw_colored_polygon(body, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.10))

	# 多层弧形弯月浪头：由后至前叠三层，第三级最厚最亮。
	var layers: Array[float] = [0.0]
	if tier >= 2:
		layers = [-10.0, 0.0]
	if tier >= 3:
		layers = [-22.0, -10.0, 0.0]
	for layer_index in range(layers.size()):
		var offset: float = layers[layer_index]
		var front: bool = layer_index == layers.size() - 1
		var radius: float = width * (0.54 if front else 0.46)
		var thickness: float = (13.0 if is_fury else 9.0) * (1.0 if front else 0.68)
		var polygon := _crescent_points(-width * 0.12 + offset, radius, 1.10, thickness, 22)
		var fill_alpha: float = (0.78 if is_fury else 0.64) if front else (0.34 if tier == 2 else 0.22)
		draw_colored_polygon(polygon, ThemePalette.with_alpha(foam_color, fill_alpha))
		# 墨线勾边浪尖
		var outer := PackedVector2Array()
		for i in range(23):
			var a: float = -1.10 + 2.20 * float(i) / 22.0
			outer.append(Vector2(-width * 0.12 + offset + cos(a) * radius, sin(a) * radius))
		draw_polyline(outer, ThemePalette.with_alpha(ThemePalette.INK, 0.66 if front else 0.34), 1.6 if front else 1.0, true)
		if front:
			# 金色 / 月白高光沿浪脊走一道。
			var ridge := PackedVector2Array()
			for i in range(19):
				var a: float = -0.96 + 1.92 * float(i) / 18.0
				ridge.append(Vector2(-width * 0.12 + offset + cos(a) * (radius - thickness * 0.55), sin(a) * (radius - thickness * 0.55)))
			draw_polyline(ridge, ThemePalette.with_alpha(glint_color, 0.72), 1.4, true)

	# 拖尾月白泡沫丝带：三条弯曲长线，随浪头轻轻摆动。
	var ribbon_count := 1 if tier == 1 else (2 if tier == 2 else 3)
	for i in range(ribbon_count):
		var side: float = -1.0 + 2.0 * float(i) / maxf(1.0, float(ribbon_count - 1))
		var y_base: float = side * width * 0.34
		var ribbon := PackedVector2Array()
		for j in range(8):
			var t: float = float(j) / 7.0
			var x: float = -6.0 - t * back_len
			var y: float = y_base * (1.0 - t * 0.34) + sin(_time * 5.8 + t * 6.2 + float(i) * 1.7) * (1.6 + t * 2.2)
			ribbon.append(Vector2(x, y))
		draw_polyline(ribbon, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.42 - float(i) * 0.06), 2.4 if tier == 3 else 2.0, true)

	# 手工补几粒浪花，与 CPUParticles2D 共同形成两侧溅射。
	var spray_count := 2 if tier == 1 else (4 if tier == 2 else 6)
	for i in range(spray_count):
		var phase: float = fposmod(_time * 6.5 + float(i) / float(spray_count), 1.0)
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var local_x: float = 12.0 - phase * (back_len * 0.55)
		var local_y: float = side * (width * 0.40 + phase * 8.0)
		draw_circle(
			Vector2(local_x, local_y),
			1.4 + (1.0 - phase) * 2.2,
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, (0.58 if is_fury else 0.44) * (1.0 - phase))
		)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
