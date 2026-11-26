class_name BoatWarningOverlay
extends Node2D
## 河道外沿的轻量来船预警。
## 由 GamePlay 按敌船实际航速计算「距进入可视河道还剩 ≤1.5 秒」，
## 在对应方向的河道尽头画一枚朱砂船头与脉动红点。

var bounds: Rect2 = Rect2()
var river_center: Vector2 = Vector2(640.0, 372.0)

var _directions: Array[StringName] = []
var _time: float = 0.0


func setup(p_bounds: Rect2, p_river_center: Vector2) -> void:
	bounds = p_bounds
	river_center = p_river_center
	z_index = 50
	queue_redraw()


func set_directions(value: Array[StringName]) -> void:
	_directions.clear()
	for direction in value:
		_directions.append(direction)
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	if not _directions.is_empty():
		queue_redraw()


func _draw() -> void:
	for direction in _directions:
		_draw_warning(_edge_point(direction), _inward(direction))


func _edge_point(direction: StringName) -> Vector2:
	match direction:
		&"north":
			return Vector2(river_center.x, bounds.position.y + 17.0)
		&"south":
			return Vector2(river_center.x, bounds.end.y - 17.0)
		&"west":
			return Vector2(bounds.position.x + 17.0, river_center.y)
		&"east":
			return Vector2(bounds.end.x - 17.0, river_center.y)
		_:
			return river_center


func _inward(direction: StringName) -> Vector2:
	match direction:
		&"north":
			return Vector2.DOWN
		&"south":
			return Vector2.UP
		&"west":
			return Vector2.RIGHT
		&"east":
			return Vector2.LEFT
		_:
			return Vector2.ZERO


func _draw_warning(point: Vector2, inward: Vector2) -> void:
	var pulse: float = 0.62 + 0.38 * sin(_time * 8.5)
	var warning_color := ThemePalette.with_alpha(ThemePalette.CRIMSON, 0.88)
	var light_color := ThemePalette.with_alpha(ThemePalette.CRIMSON_LIGHT, 0.75)
	DrawKit.glow_circle(self, point, 18.0, ThemePalette.with_alpha(ThemePalette.CRIMSON, 0.16 * pulse), 4)

	# 两道向外扩散的水弧
	for i in range(2):
		var phase: float = fposmod(_time * 1.8 + float(i) * 0.5, 1.0)
		var arc_angle: float = atan2(inward.y, inward.x)
		draw_arc(
			point,
			12.0 + phase * 12.0,
			arc_angle - 0.9,
			arc_angle + 0.9,
			14,
			ThemePalette.with_alpha(ThemePalette.CRIMSON, (1.0 - phase) * 0.34 * pulse),
			1.2,
			true
		)

	# 朱砂小船头：尖端指向城内
	var side := Vector2(-inward.y, inward.x)
	var bow := PackedVector2Array([
		point + inward * 9.0,
		point - inward * 5.0 + side * 5.0,
		point - inward * 2.0,
		point - inward * 5.0 - side * 5.0,
	])
	draw_colored_polygon(bow, warning_color)
	bow.append(bow[0])
	draw_polyline(bow, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.72), 1.0, true)
	draw_circle(point + inward * 1.0, 2.0 + pulse * 1.2, light_color)
