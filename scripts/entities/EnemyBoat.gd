class_name EnemyBoat
extends Node2D
## 敌船实体：快艇 / 撞船 / 楼船 / 火攻船。
## 行为、受损、撞门、火矢与溃退都在这里；生成与波次由 WaveController 统一调度。

signal gate_attacked(gate_id: StringName, damage: float, world_position: Vector2)
signal breach_occurred(gate_id: StringName, damage: float, world_position: Vector2)
signal fire_arrow_requested(from: Vector2, target: Vector2, field_id: StringName)

const SPECS := {
	&"skiff": {
		"name": "快艇", "hp": 52.0, "speed": 62.0, "dps": 6.0,
		"length": 30.0, "width": 13.0, "stop": 28.0,
	},
	&"ram": {
		"name": "撞船", "hp": 145.0, "speed": 36.0, "dps": 13.0,
		"length": 43.0, "width": 19.0, "stop": 32.0,
	},
	&"heavy": {
		"name": "楼船", "hp": 240.0, "speed": 27.0, "dps": 18.0,
		"length": 56.0, "width": 24.0, "stop": 40.0,
	},
	&"fire": {
		"name": "火攻船", "hp": 68.0, "speed": 46.0, "dps": 4.0,
		"length": 35.0, "width": 15.0, "stop": 146.0,
	},
}

var type: StringName = &"skiff"
var display_name: String = "快艇"
var gate: WaterNetwork.Gate = null
var network: WaterNetwork = null
var gate_id: StringName = &""
var is_raid: bool = false

var hp: float = 52.0
var max_hp: float = 52.0
var speed: float = 62.0
var dps: float = 6.0
var length: float = 30.0
var width: float = 13.0
var stop_distance: float = 28.0

var lane: float = 0.0
var knockback: float = 0.0
var retreating: bool = false
var dead: bool = false
var hit_flash: float = 0.0
var wake_phase: float = 0.0
var speed_multiplier: float = 1.0
var fire_timer: float = 3.2

var _time: float = 0.0
var _ram_timer: float = 0.45


func setup(
	p_type: StringName,
	p_gate: WaterNetwork.Gate,
	p_network: WaterNetwork,
	p_is_raid: bool = false,
	p_lane: float = 0.0
) -> void:
	type = p_type
	gate = p_gate
	network = p_network
	gate_id = p_gate.id
	is_raid = p_is_raid
	lane = p_lane

	var spec_value: Variant = SPECS.get(type, SPECS[&"skiff"])
	var spec: Dictionary = spec_value
	display_name = str(spec.get("name", "快艇"))
	max_hp = float(spec.get("hp", 52.0))
	speed = float(spec.get("speed", 62.0))
	dps = float(spec.get("dps", 6.0))
	length = float(spec.get("length", 30.0))
	width = float(spec.get("width", 13.0))
	stop_distance = float(spec.get("stop", 28.0))
	if is_raid:
		display_name = "突袭艇"
		speed = 84.0
		max_hp *= 0.86
	hp = max_hp
	fire_timer = randf_range(2.4, 4.2) if type == &"fire" else 0.0
	speed_multiplier = 1.0

	var perpendicular := Vector2(-gate.facing.y, gate.facing.x)
	position = gate.position + gate.facing * 350.0 + perpendicular * lane
	z_index = 28
	_ram_timer = 0.45
	queue_redraw()


func step(delta: float) -> void:
	if dead or gate == null:
		return
	_time += delta
	wake_phase += delta * 8.5
	hit_flash = maxf(0.0, hit_flash - delta)

	if retreating:
		position += gate.facing * 195.0 * delta
		return

	if knockback > 5.0:
		position += gate.facing * knockback * delta
		knockback *= pow(0.02, delta)
		return

	var distance_out: float = (position - gate.position).dot(gate.facing)
	var current_speed := speed * speed_multiplier
	if gate.is_open and gate.pressure > 18.0:
		var slowdown: float = 0.35 if type == &"ram" else 0.6
		current_speed *= maxf(0.28, 1.0 - (gate.pressure / 100.0) * slowdown)

	if type == &"fire" and distance_out <= stop_distance:
		# 火攻船在射程外停船抛射火矢
		fire_timer -= delta
		if fire_timer <= 0.0:
			fire_timer = randf_range(5.4, 6.8)
			var target_field := _pick_fire_target()
			if target_field != null:
				fire_arrow_requested.emit(position, target_field.center(), target_field.id)
		return

	if distance_out > stop_distance:
		position -= gate.facing * current_speed * delta
		return

	if gate.is_open:
		var breach_damage: float = 16.0
		if type == &"ram":
			breach_damage = 28.0
		elif type == &"heavy":
			breach_damage = 38.0
		network.damage_gate(gate_id, breach_damage)
		breach_occurred.emit(gate_id, breach_damage, position)
		dead = true
	else:
		_ram_timer -= delta
		if _ram_timer <= 0.0:
			_ram_timer = 1.15
			network.damage_gate(gate_id, dps)
			gate_attacked.emit(gate_id, dps, position)


func _pick_fire_target() -> WaterNetwork.Field:
	if network == null:
		return null
	var best: WaterNetwork.Field = null
	var best_score := INF
	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field == null:
			continue
		var distance := position.distance_to(field.center())
		var dryness: float = 100.0 - field.moisture
		var score: float = distance - dryness * 0.85 + field.fire * 14.0
		if score < best_score:
			best_score = score
			best = field
	return best


func apply_surge(damage: float, knockback_force: float) -> bool:
	if dead:
		return false
	hp -= damage
	hit_flash = 0.28
	knockback = maxf(knockback, knockback_force)
	if hp <= 0.0:
		hp = 0.0
		dead = true
		return true
	return false


func set_retreating(value: bool) -> void:
	retreating = value
	if value:
		knockback = 0.0


func get_body_radius() -> float:
	return maxf(length, width) * 0.5


func _draw() -> void:
	if dead or gate == null:
		return

	var outward: Vector2 = gate.facing if retreating else -gate.facing
	var angle: float = atan2(outward.y, outward.x)
	draw_set_transform(Vector2.ZERO, angle, Vector2(1.12, 1.12))
	_draw_hull()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_health_bar()


func _draw_hull() -> void:
	var half_len: float = length * 0.5
	var half_w: float = width * 0.5
	var hull := PackedVector2Array([
		Vector2(half_len, 0.0),
		Vector2(half_len * 0.28, -half_w),
		Vector2(-half_len * 0.7, -half_w * 0.92),
		Vector2(-half_len, -half_w * 0.42),
		Vector2(-half_len, half_w * 0.42),
		Vector2(-half_len * 0.7, half_w * 0.92),
		Vector2(half_len * 0.28, half_w),
	])

	# 尾迹
	var wake_alpha: float = 0.3 if not retreating else 0.45
	for i in range(2):
		var y: float = -half_w * 0.42 + float(i) * half_w * 0.84
		var stretch: float = 7.0 + sin(wake_phase + float(i) * 1.7) * 3.0
		draw_line(
			Vector2(-half_len - 2.0, y),
			Vector2(-half_len - stretch, y + sin(wake_phase * 1.3 + float(i)) * 1.5),
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, wake_alpha),
			1.2,
			true
		)

	# 硬投影 + 船舷厚度 + 甲板
	var shadow := PackedVector2Array()
	for p in hull:
		shadow.append(p + Vector2(3.5, 5.0))
	draw_colored_polygon(shadow, ThemePalette.SHADOW)

	var side := PackedVector2Array()
	for p in hull:
		side.append(p + Vector2(0.0, 3.0))
	draw_colored_polygon(side, ThemePalette.WOOD_DARK)
	side.append(side[0])
	draw_polyline(side, ThemePalette.INK, 1.4, true)

	var deck_color := ThemePalette.WOOD_LIGHT
	var trim_color := ThemePalette.CRIMSON
	if type == &"ram":
		deck_color = ThemePalette.WALL_TOP
		trim_color = ThemePalette.CRIMSON_DEEP
	elif type == &"heavy":
		deck_color = ThemePalette.WOOD
		trim_color = ThemePalette.CRIMSON_DEEP
	elif type == &"fire":
		deck_color = ThemePalette.WOOD
		trim_color = ThemePalette.AMBER
	if is_raid:
		trim_color = ThemePalette.AMBER
	draw_colored_polygon(hull, deck_color)
	hull.append(hull[0])
	draw_polyline(hull, ThemePalette.INK, 1.8, true)

	# 甲板木纹
	for i in range(3):
		var x: float = -half_len * 0.5 + float(i) * half_len * 0.45
		draw_line(
			Vector2(x, -half_w * 0.58),
			Vector2(x, half_w * 0.58),
			ThemePalette.with_alpha(ThemePalette.WOOD_DARK, 0.38),
			1.0,
			true
		)

	# 撞角
	if type == &"ram":
		var ram := PackedVector2Array([
			Vector2(half_len + 6.0, 0.0),
			Vector2(half_len - 2.0, -half_w * 0.52),
			Vector2(half_len - 2.0, half_w * 0.52),
		])
		draw_colored_polygon(ram, ThemePalette.INK)
		ram.append(ram[0])
		draw_polyline(ram, ThemePalette.CRIMSON_DEEP, 1.2, true)

	# 楼船二层女墙
	if type == &"heavy":
		var castle := Rect2(-half_len * 0.28, -half_w * 0.78, half_len * 0.56, half_w * 1.56)
		DrawKit.slab(
			self,
			castle,
			ThemePalette.WALL_TOP,
			ThemePalette.WALL_SIDE,
			ThemePalette.INK,
			4.0,
			2.0,
			Vector2(3.0, 4.0)
		)
		for i in range(4):
			var notch_x: float = castle.position.x + 4.0 + float(i) * (castle.size.x - 10.0) / 3.0
			draw_rect(Rect2(notch_x, castle.position.y + 2.0, 5.0, 3.0), ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.7))
		draw_rect(Rect2(castle.position.x + 5.0, castle.position.y + 7.0, 7.0, 7.0), ThemePalette.with_alpha(ThemePalette.NIGHT_EMBER, 0.55))

	# 桅杆与敌旗
	var mast := Vector2(-1.0, 0.0)
	draw_circle(mast, 2.2, ThemePalette.WOOD_DARK)
	var flutter: float = sin(_time * 8.0 + wake_phase) * 1.6
	var flag := PackedVector2Array([
		Vector2(-2.0, -1.0),
		Vector2(-11.0, -3.8 + flutter),
		Vector2(-8.0, 0.0),
		Vector2(-12.0, 3.0 + flutter),
		Vector2(-2.0, 1.8),
	])
	draw_colored_polygon(flag, trim_color)
	flag.append(flag[0])
	draw_polyline(flag, ThemePalette.INK, 0.9, true)
	if is_raid:
		draw_circle(Vector2(-6.0, 0.0), 1.2, ThemePalette.AMBER_LIGHT)

	if type == &"fire":
		var brazier := Vector2(4.0, 0.0)
		draw_circle(brazier, 3.2, ThemePalette.with_alpha(ThemePalette.AMBER, 0.28))
		draw_circle(brazier, 1.8, ThemePalette.AMBER_LIGHT)

	if hit_flash > 0.0:
		var flash_alpha: float = clampf(hit_flash / 0.28, 0.0, 1.0) * 0.55
		var flash := PackedVector2Array()
		for p in hull:
			flash.append(p)
		draw_colored_polygon(flash, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, flash_alpha))


func _draw_health_bar() -> void:
	if retreating:
		return
	var rect := Rect2(-16.0, -24.0, 32.0, 4.0)
	draw_rect(Rect2(rect.position + Vector2(1.0, 2.0), rect.size), ThemePalette.with_alpha(ThemePalette.INK, 0.28))
	draw_rect(rect, ThemePalette.with_alpha(ThemePalette.INK, 0.82))
	var ratio: float = clampf(hp / maxf(0.01, max_hp), 0.0, 1.0)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * ratio, rect.size.y)), ThemePalette.CRIMSON)
	draw_rect(rect, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.5), false, 1.0)
