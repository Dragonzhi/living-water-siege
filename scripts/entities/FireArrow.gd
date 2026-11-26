class_name FireArrow
extends Node2D
## 火攻船抛射的火矢。纯表现节点，命中后发信号，由 GamePlay 负责点火与反馈。

signal impacted(field_id: StringName, world_position: Vector2)

var field_id: StringName = &""
var _from: Vector2 = Vector2.ZERO
var _to: Vector2 = Vector2.ZERO
var _duration: float = 0.92
var _elapsed: float = 0.0
var _arc: float = 130.0
var _done: bool = false
var _time: float = 0.0


func setup(from: Vector2, target: Vector2, p_field_id: StringName) -> void:
	_from = from
	_to = target
	field_id = p_field_id
	position = from
	_duration = clampf(from.distance_to(target) / 420.0, 0.65, 1.35)
	_arc = 90.0 + from.distance_to(target) * 0.09
	z_index = 52
	queue_redraw()


func step(delta: float) -> bool:
	if _done:
		return true
	_time += delta
	_elapsed += delta
	if _elapsed >= _duration:
		_done = true
		impacted.emit(field_id, _to)
	queue_redraw()
	return _done


func current_position() -> Vector2:
	if _done:
		return _to
	var t: float = clampf(_elapsed / _duration, 0.0, 1.0)
	return _from.lerp(_to, t) + Vector2(0.0, -sin(t * PI) * _arc)


func _draw() -> void:
	if _done:
		return
	var travel: Vector2 = _to - _from
	var t: float = clampf(_elapsed / _duration, 0.0, 1.0)
	var head: Vector2 = travel * t + Vector2(0.0, -sin(t * PI) * _arc)
	var direction: Vector2 = (travel + Vector2(0.0, -cos(t * PI) * PI * _arc)).normalized()
	if direction.length_squared() < 0.01:
		direction = Vector2.RIGHT

	# 烟尾
	for i in range(1, 7):
		var back_t: float = clampf(t - float(i) * 0.038, 0.0, 1.0)
		var tail: Vector2 = travel * back_t + Vector2(0.0, -sin(back_t * PI) * _arc)
		var fade: float = 1.0 - float(i) / 7.0
		draw_circle(tail, 2.6 * fade + 0.8, ThemePalette.with_alpha(ThemePalette.INK_SOFT, 0.22 * fade))
		draw_circle(tail, 1.5 * fade + 0.4, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.5 * fade))

	# 火箭杆
	var tail_pos := head - direction * 21.0
	draw_line(tail_pos, head, ThemePalette.WOOD_DARK, 2.2, true)
	draw_line(tail_pos, head, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.6), 0.9, true)

	# 箭头与火舌
	var perpendicular := Vector2(-direction.y, direction.x)
	var flame: float = 1.0 + 0.18 * sin(_time * 26.0)
	draw_circle(head, 7.5 * flame, ThemePalette.with_alpha(ThemePalette.AMBER, 0.22))
	draw_circle(head, 4.2 * flame, ThemePalette.with_alpha(ThemePalette.NIGHT_EMBER, 0.85))
	draw_colored_polygon(
		PackedVector2Array([
			head + direction * 7.0,
			head + perpendicular * 3.0 - direction * 2.0,
			head - perpendicular * 3.0 - direction * 2.0,
		]),
		ThemePalette.AMBER_LIGHT
	)
