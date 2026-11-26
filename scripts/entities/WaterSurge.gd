class_name WaterSurge
extends Node2D
## 高压开闸后沿外水道冲出的激流浪墙。
## 位移与碰撞判定由 GamePlay 驱动，本节点负责绘制与命中记录。

var gate_id: StringName = &""
var direction: Vector2 = Vector2.RIGHT
var speed: float = 560.0
var width: float = 44.0
var damage: float = 80.0
var knockback: float = 220.0
var is_fury: bool = false
var max_distance: float = 410.0
var distance: float = 0.0
var finished: bool = false
var hit_ids: Dictionary = {}

var _time: float = 0.0


func setup(gate: WaterNetwork.Gate, power: float, fury: bool) -> void:
	gate_id = gate.id
	direction = gate.facing.normalized()
	position = gate.position + direction * 18.0
	speed = 740.0 if fury else 540.0 + power * 140.0
	width = 60.0 if fury else 44.0
	damage = 210.0 if fury else roundf(72.0 + power * 42.0)
	knockback = 340.0 if fury else 195.0 + power * 110.0
	is_fury = fury
	max_distance = 410.0 if absf(direction.x) > 0.5 else 250.0
	z_index = 26
	var glow := PulseGlow.new()
	glow.setup(
		Vector2(170.0, 120.0),
		ThemePalette.WATER_FOAM if is_fury else ThemePalette.WATER_HIGH,
		0.55 if is_fury else 0.40,
		Vector2.RIGHT,
		-1.0
	)
	glow.position = Vector2(-85.0, -60.0)
	glow.rotation = atan2(direction.y, direction.x)
	add_child(glow)
	queue_redraw()


func step(delta: float) -> void:
	if finished:
		return
	_time += delta
	var advance: float = speed * delta
	position += direction * advance
	distance += advance
	if distance >= max_distance:
		finished = true
	queue_redraw()


func can_hit(boat: EnemyBoat) -> bool:
	if boat == null or boat.dead or boat.retreating or boat.gate_id != gate_id:
		return false
	var id: int = int(boat.get_instance_id())
	if hit_ids.has(id):
		return false
	return boat.position.distance_to(position) <= width * 0.72 + boat.length * 0.5


func register_hit(boat: EnemyBoat) -> void:
	hit_ids[int(boat.get_instance_id())] = true


func _draw() -> void:
	var angle: float = atan2(direction.y, direction.x)
	draw_set_transform(Vector2.ZERO, angle, Vector2.ONE)
	var main_color := ThemePalette.WATER_FOAM if is_fury else ThemePalette.WATER_HIGH
	var back_len: float = 64.0 if is_fury else 52.0

	# 后方拖曳浪影
	for i in range(3):
		var t: float = float(i) / 3.0
		var alpha: float = (0.2 if is_fury else 0.15) * (1.0 - t)
		var spread: float = width * (0.38 + t * 0.2)
		var back: float = -back_len * (0.45 + t * 0.55)
		var ghost := PackedVector2Array([
			Vector2(16.0 - t * 8.0, 0.0),
			Vector2(-2.0, -spread),
			Vector2(back, -spread * 0.8),
			Vector2(back, spread * 0.8),
			Vector2(-2.0, spread),
		])
		draw_colored_polygon(ghost, ThemePalette.with_alpha(main_color, alpha))

	# 主浪墙
	var crest := PackedVector2Array([
		Vector2(20.0, 0.0),
		Vector2(7.0, -width * 0.55),
		Vector2(-back_len, -width * 0.42),
		Vector2(-back_len, width * 0.42),
		Vector2(7.0, width * 0.55),
	])
	draw_colored_polygon(crest, ThemePalette.with_alpha(main_color, 0.78 if is_fury else 0.62))
	crest.append(crest[0])
	draw_polyline(crest, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.9), 2.4, true)

	# 浪头白弧
	draw_arc(
		Vector2(-2.0, 0.0),
		width * 0.44,
		-1.2,
		1.2,
		24,
		ThemePalette.WATER_FOAM,
		3.2 if is_fury else 2.4,
		true
	)
	draw_arc(
		Vector2(-7.0, 0.0),
		width * 0.3,
		-1.15,
		1.15,
		20,
		ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.65),
		1.6,
		true
	)

	# 飞溅泡沫
	for i in range(5):
		var phase: float = fposmod(_time * 7.0 + float(i) / 5.0, 1.0)
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var local_x: float = 12.0 - phase * 34.0
		var local_y: float = side * (width * 0.32 + phase * 8.0)
		draw_circle(Vector2(local_x, local_y), 2.0 + (1.0 - phase) * 2.0, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.55 * (1.0 - phase)))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
