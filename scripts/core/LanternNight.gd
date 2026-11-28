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
var _lantern_world: Array[Vector2] = []
var _glow_texture: ImageTexture = null
var _lantern_texture: ImageTexture = null
var _lantern_baking: bool = false


class LanternArt extends Node2D:
	var night: LanternNight = null

	func _draw() -> void:
		if night != null:
			night._draw_lantern_static(self)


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

	_build_glow_texture()
	call_deferred("_start_lantern_bake")
	z_index = 36
	queue_redraw()


func _start_lantern_bake() -> void:
	if _lantern_texture != null or _lantern_baking or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	_lantern_baking = true
	var viewport := SubViewport.new()
	viewport.name = "LanternBakeViewport"
	viewport.size = Vector2i(256, 256)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := LanternArt.new()
	art.name = "LanternArt"
	art.night = self
	art.position = Vector2(128.0, 128.0)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(_on_lantern_bake_done.bind(viewport), CONNECT_ONE_SHOT)


func _on_lantern_bake_done(viewport: SubViewport) -> void:
	_lantern_baking = false
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		_lantern_texture = ImageTexture.create_from_image(image)
	viewport.queue_free()
	queue_redraw()


func _draw_lantern_static(canvas: CanvasItem) -> void:
	var glow_color := ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.58)
	_draw_soft_glow_canvas(canvas, Vector2.ZERO, 112.0, glow_color)
	var petals := PackedVector2Array()
	for petal_index in range(16):
		var angle: float = TAU * float(petal_index) / 16.0 - PI * 0.5
		var petal_radius: float = 9.5 if petal_index % 2 == 0 else 4.6
		petals.append(Vector2(cos(angle), sin(angle) * 0.72) * petal_radius)
	canvas.draw_colored_polygon(petals, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.9))
	canvas.draw_circle(Vector2.ZERO, 2.6, ThemePalette.AMBER_LIGHT)
	canvas.draw_colored_polygon(
		DrawKit.ellipse_points(Vector2(0.0, 15.0), 12.0, 5.0, 0.0, 20),
		ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.16)
	)
	var gold_lines := PackedVector2Array()
	for line_index in range(3):
		var line_y: float = 12.0 + float(line_index) * 4.6
		gold_lines.append(Vector2(-9.0, line_y))
		gold_lines.append(Vector2(9.0, line_y))
	canvas.draw_multiline(gold_lines, ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.26), 1.3, false)


func _build_glow_texture() -> void:
	if _glow_texture != null:
		return
	## 一张 64x64 软光斑，替代 glow_circle 的多层同心圆：
	## 每盏河灯/香案从十余次 draw_circle 降到 1 次贴图绘制。
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var uv := Vector2((float(x) + 0.5) / 64.0 * 2.0 - 1.0, (float(y) + 0.5) / 64.0 * 2.0 - 1.0)
			var distance := clampf(uv.length(), 0.0, 1.0)
			var alpha := pow(1.0 - distance, 1.6)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_glow_texture = ImageTexture.create_from_image(image)


func _draw_soft_glow(center: Vector2, radius: float, color: Color) -> void:
	_draw_soft_glow_canvas(self, center, radius, color)


func _draw_soft_glow_canvas(canvas: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	if _glow_texture == null or color.a <= 0.001:
		return
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	canvas.draw_texture_rect(_glow_texture, rect, false, color)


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
	# 河灯逐帧漂移与灯火脉动：贴图已预烘，每帧只需十余次贴图绘制。
	queue_redraw()


func get_lantern_positions() -> Array[Vector2]:
	return _lantern_world.duplicate()


func get_light_sources() -> Array[Dictionary]:
	## 供 WeatherFX 统一喂给夜雾 Shader（挖洞）与 LightBloom（加色辉光）。
	## 河灯按各自半径呼吸；香案是固定暖灯，愿力越满炉口越亮。
	var sources: Array[Dictionary] = []
	for i in range(_lantern_world.size()):
		var point := _lantern_world[i]
		if point == Vector2.ZERO:
			continue
		var lantern: Dictionary = _lanterns[i]
		var scale_factor: float = float(lantern["radius"])
		sources.append({
			"pos": point,
			"radius": lantern_radius * scale_factor * 1.12,
			"power": 0.95,
			"color": ThemePalette.NIGHT_LANTERN,
			"glow_radius": 96.0 * scale_factor,
			"glow_alpha": 0.42,
			"phase": float(lantern["bob"]),
		})
	for shrine in _shrines:
		var pos: Vector2 = shrine["pos"]
		var timer: float = float(shrine["timer"])
		var fresh: float = clampf(1.0 - timer / maxf(0.01, incense_interval), 0.0, 1.0)
		sources.append({
			"pos": pos + Vector2(0.0, -3.0),
			"radius": 88.0,
			"power": 0.82 + fresh * 0.12,
			"color": Color("#FF8833"),
			"glow_radius": 68.0 + fresh * 8.0,
			"glow_alpha": 0.36 + fresh * 0.08,
			"phase": float(shrine["phase"]),
		})
	return sources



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
	_draw_lanterns()
	_draw_shrines()


func _draw_lanterns() -> void:
	for i in range(_lantern_world.size()):
		var point := _lantern_world[i]
		if point == Vector2.ZERO:
			continue
		var lantern: Dictionary = _lanterns[i]
		var radius: float = lantern_radius * float(lantern["radius"])
		var pulse: float = 0.88 + 0.12 * sin(_time * 2.3 + float(lantern["bob"]))
		if _lantern_texture != null:
			# 整盏河灯（光晕 + 莲瓣 + 倒影）预烘为一张贴图，每盏 1 次 draw call。
			var scale_factor: float = (lantern_radius / 108.0) * float(lantern["radius"])
			var span: float = 256.0 * scale_factor
			var tint_alpha: float = clampf(0.66 + 0.34 * fog_density, 0.0, 1.0) * pulse
			draw_texture_rect(
				_lantern_texture,
				Rect2(point - Vector2(span, span) * 0.5, Vector2(span, span)),
				false,
				Color(1.0, 1.0, 1.0, tint_alpha)
			)
			continue
		# 河灯在夜雾上挖出一圈暖琥珀光晕，灯光本体保持小而清楚
		_draw_soft_glow(point, radius * 1.04, ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.96 * fog_density * pulse))
		# 荷灯纸瓣：八瓣莲灯
		var petals := PackedVector2Array()
		for petal_index in range(16):
			var angle: float = TAU * float(petal_index) / 16.0 - PI * 0.5
			var petal_radius: float = 9.5 if petal_index % 2 == 0 else 4.6
			petals.append(point + Vector2(cos(angle), sin(angle) * 0.72) * petal_radius)
		draw_colored_polygon(petals, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.88))
		draw_circle(point, 2.6, ThemePalette.AMBER_LIGHT)
		# 水面倒影：柔和椭圆光池 + 三笔摇曳金线
		draw_colored_polygon(
			DrawKit.ellipse_points(point + Vector2(0.0, 15.0), 12.0, 5.0, 0.0, 20),
			ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.14 * pulse)
		)
		var gold_lines := PackedVector2Array()
		for line_index in range(3):
			var drift: float = sin(_time * 2.5 + float(lantern["bob"]) + float(line_index) * 0.9) * 4.0
			var line_y: float = point.y + 12.0 + float(line_index) * 4.6
			gold_lines.append(Vector2(point.x - 9.0 + drift, line_y))
			gold_lines.append(Vector2(point.x + 9.0 + drift, line_y))
		draw_multiline(gold_lines, ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.27), 1.3, false)


func _draw_shrines() -> void:
	for shrine in _shrines:
		var pos: Vector2 = shrine["pos"]
		var timer: float = float(shrine["timer"])
		var fresh: float = clampf(1.0 - timer / incense_interval, 0.0, 1.0)
		var pulse: float = 0.75 + 0.25 * sin(_time * 2.2 + float(shrine["phase"]))
		# 路祭香案在雾中透出暖金光池
		_draw_soft_glow(pos + Vector2(0.0, -3.0), 62.0, ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.76 * fog_density * pulse))
		draw_colored_polygon(
			DrawKit.ellipse_points(pos + Vector2(0.0, 7.0), 18.0, 6.8, 0.0, 20),
			ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.10 * pulse)
		)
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
