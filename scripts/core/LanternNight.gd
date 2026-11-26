class_name LanternNight
extends Node2D
## 中元夜守的环境层：夜雾、漂流河灯与田头香火。
## 河灯灯火所照之处会迟滞敌船；香火依附近稻田的康健状态为书院积攒愿力。

signal blessing_triggered(shrine_name: String, field_name: String, charge: float)

var fog_density: float = 0.6
var lantern_radius: float = 106.0
var lantern_slow: float = 0.58
var incense_interval: float = 11.0
var incense_charge: float = 7.0
var incense_radius: float = 170.0

var _network: WaterNetwork = null
var _ring_rect: Rect2 = Rect2()
var _perimeter: float = 1.0
var _time: float = 0.0
var _lanterns: Array[Dictionary] = []
var _shrines: Array[Dictionary] = []
var _fog_blobs: Array[Dictionary] = []
var _lantern_world: Array[Vector2] = []


func setup(p_network: WaterNetwork, night_config: Dictionary, p_fort_rect: Rect2) -> void:
	_network = p_network
	fog_density = clampf(float(night_config.get("fog_density", 0.62)), 0.0, 1.4)
	lantern_radius = maxf(24.0, float(night_config.get("lantern_radius", 106.0)))
	lantern_slow = clampf(float(night_config.get("lantern_slow", 0.58)), 0.2, 1.0)
	incense_interval = maxf(2.0, float(night_config.get("incense_interval", 11.0)))
	incense_charge = maxf(0.0, float(night_config.get("incense_charge", 7.0)))
	incense_radius = maxf(30.0, float(night_config.get("incense_radius", 170.0)))

	_ring_rect = p_fort_rect.grow(34.0)
	_perimeter = _ring_rect.size.x * 2.0 + _ring_rect.size.y * 2.0
	_lanterns.clear()
	_lantern_world.clear()
	var lantern_count: int = maxi(1, int(night_config.get("lantern_count", 10)))
	for i in range(lantern_count):
		_lanterns.append({
			"t": _perimeter * (float(i) + randf_range(0.15, 0.85)) / float(lantern_count),
			"speed": randf_range(0.62, 1.05),
			"radius": randf_range(0.84, 1.16),
			"bob": randf_range(0.0, TAU),
		})
		_lantern_world.append(Vector2.ZERO)

	_shrines.clear()
	var shrines_value: Variant = night_config.get("incense", [])
	if shrines_value is Array:
		var index := 0
		for value in shrines_value:
			if not (value is Dictionary):
				continue
			var entry: Dictionary = value
			var pos := Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))
			var field := _nearest_field(pos, incense_radius)
			_shrines.append({
				"pos": pos,
				"name": str(entry.get("name", "香火")),
				"field_id": field.id if field != null else &"",
				"field_name": field.display_name if field != null else "",
				"timer": incense_interval * (0.35 + 0.25 * float(index)),
				"phase": randf_range(0.0, TAU),
			})
			index += 1

	_fog_blobs.clear()
	for i in range(34):
		_fog_blobs.append({
			"base": Vector2(randf_range(-80.0, 1360.0), randf_range(40.0, 690.0)),
			"radius": randf_range(70.0, 168.0),
			"phase": randf_range(0.0, TAU),
			"speed": randf_range(4.0, 13.0),
			"alpha": randf_range(0.5, 1.0),
		})

	z_index = 36
	queue_redraw()


func step(delta: float, boats: Array[EnemyBoat]) -> void:
	_time += delta
	for i in range(_lanterns.size()):
		var lantern: Dictionary = _lanterns[i]
		lantern["t"] = fposmod(float(lantern["t"]) + float(lantern["speed"]) * 7.5 * delta, _perimeter)
		var point := _perimeter_point(float(lantern["t"]))
		point.y += sin(_time * 1.7 + float(lantern["bob"])) * 1.4
		_lantern_world[i] = point

	# 河灯灯火形成缓流带：灯光范围内敌船减速
	for boat in boats:
		if boat == null or boat.dead:
			continue
		boat.speed_multiplier = 1.0
		for i in range(_lantern_world.size()):
			var lantern: Dictionary = _lanterns[i]
			var radius: float = lantern_radius * float(lantern["radius"])
			if boat.position.distance_squared_to(_lantern_world[i]) <= radius * radius:
				boat.speed_multiplier = minf(boat.speed_multiplier, lantern_slow)
				break

	# 香火：附近稻田康健时降下愿力
	for shrine in _shrines:
		shrine["timer"] = float(shrine["timer"]) - delta
		if float(shrine["timer"]) > 0.0:
			continue
		shrine["timer"] = incense_interval
		var field_id: StringName = shrine.get("field_id", &"")
		if _network == null or field_id == &"":
			continue
		var field := _network.get_field(field_id)
		if field == null or field.state != &"healthy" or field.fire > 0.0:
			continue
		_network.add_academy_charge(incense_charge)
		field.moisture = clampf(field.moisture + 1.5, 0.0, 100.0)
		field.splash_glow = maxf(field.splash_glow, 0.35)
		blessing_triggered.emit(str(shrine.get("name", "香火")), field.display_name, incense_charge)
	queue_redraw()


func get_lantern_positions() -> Array[Vector2]:
	return _lantern_world.duplicate()


func _nearest_field(point: Vector2, max_distance: float) -> WaterNetwork.Field:
	if _network == null:
		return null
	var best: WaterNetwork.Field = null
	var best_distance := max_distance
	for field_id in _network.field_order:
		var field := _network.get_field(field_id)
		if field == null:
			continue
		var distance := point.distance_to(field.center())
		if distance < best_distance:
			best_distance = distance
			best = field
	return best


func _perimeter_point(t: float) -> Vector2:
	var width: float = _ring_rect.size.x
	var height: float = _ring_rect.size.y
	var v: float = fposmod(t, _perimeter)
	if v <= width:
		return Vector2(_ring_rect.position.x + v, _ring_rect.position.y)
	v -= width
	if v <= height:
		return Vector2(_ring_rect.end.x, _ring_rect.position.y + v)
	v -= height
	if v <= width:
		return Vector2(_ring_rect.end.x - v, _ring_rect.end.y)
	v -= width
	return Vector2(_ring_rect.position.x, _ring_rect.end.y - v)


func _draw() -> void:
	if _lanterns.is_empty():
		return
	_draw_fog()
	_draw_lanterns()
	_draw_shrines()


func _draw_fog() -> void:
	if fog_density <= 0.01:
		return
	var center := Vector2(640.0, 372.0)
	for blob in _fog_blobs:
		var base: Vector2 = blob["base"]
		var drift: float = float(blob["speed"])
		var x: float = fposmod(base.x + _time * drift + sin(_time * 0.23 + float(blob["phase"])) * 22.0, 1440.0) - 80.0
		var y: float = base.y + sin(_time * 0.31 + float(blob["phase"])) * 10.0
		var position_now := Vector2(x, y)
		var edge_factor: float = clampf(position_now.distance_to(center) / 620.0, 0.15, 1.0)
		var alpha: float = 0.105 * fog_density * float(blob["alpha"]) * edge_factor
		var radius: float = float(blob["radius"])
		draw_circle(position_now, radius, Color(0.58, 0.70, 0.78, alpha))
		draw_circle(position_now + Vector2(radius * 0.34, 4.0), radius * 0.62, Color(0.66, 0.76, 0.82, alpha * 0.7))

	# 护城河上缓慢漂移的低雾带
	var mist_alpha: float = 0.030 * fog_density
	var mist_color := Color(0.68, 0.78, 0.84, mist_alpha)
	for i in range(14):
		var tx: float = fposmod(_time * 7.0 + float(i) * 92.0, 1460.0) - 90.0
		draw_circle(Vector2(tx, 154.0 + sin(_time * 0.6 + float(i)) * 7.0), 58.0 + float(i % 3) * 14.0, mist_color)
		draw_circle(Vector2(1460.0 - tx, 590.0 + sin(_time * 0.54 + float(i) * 1.7) * 8.0), 60.0 + float(i % 4) * 12.0, mist_color)
		draw_circle(Vector2(344.0 + sin(_time * 0.5 + float(i) * 2.1) * 6.0, fposmod(_time * 5.4 + float(i) * 78.0, 760.0) - 20.0), 52.0 + float(i % 3) * 13.0, mist_color)
		draw_circle(Vector2(936.0 + sin(_time * 0.46 + float(i) * 1.3) * 7.0, 740.0 - fposmod(_time * 5.8 + float(i) * 84.0, 760.0)), 54.0 + float(i % 3) * 12.0, mist_color)


func _draw_lanterns() -> void:
	for i in range(_lantern_world.size()):
		var point := _lantern_world[i]
		if point == Vector2.ZERO:
			continue
		var lantern: Dictionary = _lanterns[i]
		var radius: float = lantern_radius * float(lantern["radius"])
		var pulse: float = 0.88 + 0.12 * sin(_time * 2.3 + float(lantern["bob"]))
		# 缓流带只留一圈极淡的光晕，灯光本体保持小而清楚
		draw_arc(point, radius, 0.0, TAU, 40, ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.055 * fog_density), 1.0, true)
		DrawKit.glow_circle(
			self,
			point,
			radius * 0.52,
			ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.16 * fog_density * pulse),
			6
		)
		# 荷灯纸瓣：八瓣莲灯
		var petals := PackedVector2Array()
		for petal_index in range(16):
			var angle: float = TAU * float(petal_index) / 16.0 - PI * 0.5
			var petal_radius: float = 9.5 if petal_index % 2 == 0 else 4.6
			petals.append(point + Vector2(cos(angle), sin(angle) * 0.72) * petal_radius)
		draw_colored_polygon(petals, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.88))
		petals.append(petals[0])
		draw_polyline(petals, ThemePalette.with_alpha(ThemePalette.INK, 0.55), 1.0, true)
		draw_circle(point, 3.4, ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.5))
		draw_circle(point, 1.8, ThemePalette.AMBER_LIGHT)
		# 水面倒影
		draw_line(
			point + Vector2(0.0, 9.0),
			point + Vector2(sin(_time * 2.8 + float(lantern["bob"])) * 3.0, 21.0),
			ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.30),
			1.3,
			true
		)


func _draw_shrines() -> void:
	for shrine in _shrines:
		var pos: Vector2 = shrine["pos"]
		var timer: float = float(shrine["timer"])
		var fresh: float = clampf(1.0 - timer / incense_interval, 0.0, 1.0)
		# 香炉
		draw_circle(pos + Vector2(0.0, 5.0), 9.0, ThemePalette.with_alpha(ThemePalette.INK, 0.3))
		draw_rect(Rect2(pos.x - 7.0, pos.y, 14.0, 9.0), ThemePalette.with_alpha(ThemePalette.WOOD_DARK, 0.9))
		draw_rect(Rect2(pos.x - 7.0, pos.y, 14.0, 9.0), ThemePalette.with_alpha(ThemePalette.INK, 0.8), false, 1.0)
		draw_line(pos + Vector2(-4.0, 0.0), pos + Vector2(-4.0, -7.0), ThemePalette.with_alpha(ThemePalette.NIGHT_EMBER, 0.85), 1.4, true)
		draw_line(pos + Vector2(0.0, 0.0), pos + Vector2(0.0, -8.0), ThemePalette.with_alpha(ThemePalette.NIGHT_EMBER, 0.9), 1.4, true)
		draw_line(pos + Vector2(4.0, 0.0), pos + Vector2(4.0, -7.0), ThemePalette.with_alpha(ThemePalette.NIGHT_EMBER, 0.85), 1.4, true)
		# 香烟
		for i in range(4):
			var t: float = fposmod(_time * 0.24 + float(i) * 0.25 + float(shrine["phase"]), 1.0)
			var smoke_pos := pos + Vector2(sin(t * 5.0 + float(i)) * 7.0, -10.0 - t * 28.0)
			draw_circle(smoke_pos, 2.2 + t * 4.0, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.1 * (1.0 - t)))
		# 愿力将满时炉口泛金
		draw_circle(pos + Vector2(0.0, -1.0), 1.8, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.45 + fresh * 0.5))
