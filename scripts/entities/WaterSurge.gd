class_name WaterSurge
extends Node2D
## 开闸后沿外水道冲出的三级浪潮。
## 位移与碰撞判定由 GamePlay 驱动；本节点负责木刻卷浪外观、溅射水花与命中记录。
## 1 级涌流 / 2 级急流 / 3 级狂澜的破船规则在 EnemyBoat.resolve_surge() 中硬分化。

const TRAIL_LIFETIME := 0.48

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
static var _spray_texture: ImageTexture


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
	if _spray_texture == null:
		_spray_texture = _make_soft_dot()
	for side in [-1.0, 1.0]:
		_spawn_spray(side)
	if is_fury:
		_spawn_gate_burst(14)
	queue_redraw()


func _make_soft_dot() -> ImageTexture:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y in range(8):
		for x in range(8):
			var distance_to_center: float = Vector2(float(x) - 3.5, float(y) - 3.5).length() / 4.0
			var alpha: float = clampf(1.0 - distance_to_center, 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, smoothstep(0.0, 0.72, alpha)))
	return ImageTexture.create_from_image(image)


func _spawn_spray(side: float) -> void:
	var spray := CPUParticles2D.new()
	spray.amount = 8 + tier * 6
	spray.lifetime = TRAIL_LIFETIME
	spray.emitting = false
	spray.randomness = 0.55
	# 留在水面上，浪头离开后再随水阻散开。
	spray.local_coords = false
	spray.texture = _spray_texture
	spray.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	spray.emission_sphere_radius = 3.5
	spray.position = Vector2(-width * 0.24, side * width * 0.35).rotated(direction.angle())
	spray.direction = Vector2(0.5, side * 0.65).normalized().rotated(direction.angle())
	spray.spread = 43.0
	spray.gravity = Vector2.ZERO
	spray.initial_velocity_min = 12.0
	spray.initial_velocity_max = 44.0
	spray.damping_min = 22.0
	spray.damping_max = 36.0
	spray.scale_amount_min = 0.50
	spray.scale_amount_max = 0.90 + tier * 0.11
	spray.scale_amount_curve = _shrink_curve()
	spray.color_ramp = _fade_ramp(ThemePalette.WATER_FOAM.lerp(ThemePalette.WATER_HIGH, 0.15))
	spray.z_index = -1
	add_child(spray)
	spray.reset_physics_interpolation()
	spray.emitting = true


func _spawn_gate_burst(amount: int) -> void:
	var burst := CPUParticles2D.new()
	burst.amount = amount
	burst.lifetime = TRAIL_LIFETIME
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
	burst.scale_amount_min = 0.75
	burst.scale_amount_max = 1.9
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
	self_modulate.a = 1.0 - smoothstep(0.84, 1.0, ratio)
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


func finish_visuals() -> void:
	queue_redraw()
	for child in get_children():
		var spray := child as CPUParticles2D
		spray.emitting = false
	get_tree().create_timer(TRAIL_LIFETIME, false).timeout.connect(queue_free)


func _draw() -> void:
	if finished:
		return
	draw_set_transform(Vector2.ZERO, direction.angle(), Vector2.ONE)

	var water := ThemePalette.WATER_HIGH
	var foam := ThemePalette.WATER_FOAM
	var tail_length := 30.0 + tier * 15.0

	# 青水从浪脊到尾端退成透明，尖尾融进河面。
	var body := PackedVector2Array([Vector2(-tail_length, 0.0), Vector2(-tail_length * 0.35, -width * 0.28)])
	var colors := PackedColorArray([ThemePalette.with_alpha(water, 0.0), ThemePalette.with_alpha(water, 0.32)])
	for i in range(21):
		var angle := lerpf(-1.13, 1.13, float(i) / 20.0)
		body.append(Vector2(-width * 0.12, 0.0) + Vector2.from_angle(angle) * width * 0.54)
		colors.append(ThemePalette.with_alpha(water.lerp(foam, cos(angle) * 0.24), 0.63))
	body.append(Vector2(-tail_length * 0.35, width * 0.28))
	colors.append(ThemePalette.with_alpha(water, 0.32))
	draw_polygon(body, colors)

	# 弯月各层向两端收尖，保留墨边和泡沫纸白。
	for layer in range(tier - 1, -1, -1):
		var front := layer == 0
		var center := Vector2(-width * 0.12 - layer * (width * 0.16), 0.0)
		var radius := width * (0.54 - layer * 0.045)
		var thickness := width * (0.13 if front else 0.08)
		var crest := PackedVector2Array()
		var crescent := PackedVector2Array()
		for i in range(21):
			var t := float(i) / 20.0
			var angle := lerpf(-1.13, 1.13, t)
			var axis := Vector2.from_angle(angle)
			crest.append(center + axis * radius)
			var taper := 0.14 + 0.86 * sin(t * PI)
			crescent.append(center + axis * (radius - thickness * taper))
		crescent.reverse()
		var fill := crest.duplicate()
		fill.append_array(crescent)
		var crest_color := foam if front else water.lerp(foam, 0.53)
		draw_colored_polygon(fill, ThemePalette.with_alpha(crest_color, 0.94 if front else 0.62))
		var ink := ThemePalette.WATER_LOW.lerp(ThemePalette.INK, 0.35)
		draw_polyline(crest, ThemePalette.with_alpha(ink, 0.76 if front else 0.40), 1.6 if front else 1.0, true)
		if front:
			var glint := ThemePalette.AMBER_LIGHT if is_fury else foam
			draw_arc(center, radius - thickness * 1.24, -0.75, 0.71, 16, ThemePalette.with_alpha(glint, 0.82), 1.3, true)

	# 两条逐渐淡出的泡沫线沿水体延伸，和尾迹水珠错开。
	for side in [-1.0, 1.0]:
		var ribbon := PackedVector2Array()
		for i in range(9):
			var t := float(i) / 8.0
			var y: float = side * width * lerpf(0.27, 0.11, t)
			y += sin(t * 5.0 - _time * 11.0 + side) * 1.7
			ribbon.append(Vector2(-width * 0.21 - tail_length * t * 0.66, y))
		for i in range(1, ribbon.size()):
			var fade := 1.0 - float(i) / float(ribbon.size())
			draw_line(ribbon[i - 1], ribbon[i], ThemePalette.with_alpha(foam, fade * 0.56), 1.3, true)
