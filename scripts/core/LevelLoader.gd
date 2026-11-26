class_name LevelLoader
extends Node2D
## 关卡装载器与沙盘地图渲染器。
## 只读取 JSON、实例化实体视图、绘制城墙/水道/暗渠/宣纸地形。
## 水网数值全部在 WaterNetwork 中，视图不反向写模拟。

const WATER_SHADER := preload("res://shaders/water_flow.gdshader")

var network: WaterNetwork = null
var level_data: Dictionary = {}
var fort_rect: Rect2 = Rect2()
var playfield_bounds: Rect2 = Rect2()

var gate_views: Dictionary = {}
var valve_views: Dictionary = {}
var field_views: Dictionary = {}
var academy_view: AcademyWheel = null
var watchtower_view: WatchtowerScout = null
var lantern_night: LanternNight = null
var _night_canvas: CanvasLayer = null

var _actors: Node2D = null
var _time: float = 0.0
var _tide_moat_offset: float = 0.0
var _tide_phase: StringName = &""
var _tide_enabled: bool = false
var _water_layers: Array[Dictionary] = []
var _water_edges: Array[Line2D] = []
var _transfer_glows: Array[PulseGlow] = []
var _hover_key: String = ""
var _hovered: Dictionary = {}
var _fibers: Array[Vector4] = []
var _speckles: Array[Vector3] = []
var _font_sans: Font
var _font_serif: Font


func _ready() -> void:
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_build_paper_texture()


func _process(delta: float) -> void:
	_time += delta
	_update_water_surfaces()
	_update_transfer_glows()
	queue_redraw()


func load_level(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("关卡文件无法打开：%s" % path)
		return false
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("关卡 JSON 解析失败：%s" % path)
		return false
	level_data = parsed
	network = WaterNetwork.new()
	if not network.configure(level_data):
		push_error("水网拓扑校验失败：%s" % network.last_error)
		return false

	fort_rect = Rect2(network.fort_center - network.fort_half, network.fort_half * 2.0)
	_rebuild_playfield_bounds()
	_clear_actors()
	_hover_key = ""
	_hovered = {}
	_build_views()
	_build_water_surfaces()
	_build_night_ambience()
	queue_redraw()
	return true


func _clear_actors() -> void:
	gate_views.clear()
	valve_views.clear()
	field_views.clear()
	academy_view = null
	watchtower_view = null
	_clear_night_ambience()
	_clear_water_surfaces()
	if _actors != null and is_instance_valid(_actors):
		remove_child(_actors)
		_actors.queue_free()
	_actors = null


func _build_views() -> void:
	_actors = Node2D.new()
	_actors.name = "Actors"
	add_child(_actors)

	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field == null:
			continue
		var view := RiceField.new()
		_actors.add_child(view)
		view.setup(field, network)
		field_views[field_id] = view

	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		var view := WaterGate.new()
		_actors.add_child(view)
		view.setup(gate, network)
		gate_views[gate_id] = view

	for valve_id in network.valve_order:
		var valve := network.get_valve(valve_id)
		if valve == null:
			continue
		var view := IntakeValve.new()
		_actors.add_child(view)
		view.setup(valve, network)
		valve_views[valve_id] = view

	if network.academy != null:
		var view := AcademyWheel.new()
		_actors.add_child(view)
		view.setup(network.academy, network)
		academy_view = view

	var tower_value: Variant = level_data.get("watchtower", {})
	if tower_value is Dictionary:
		var tower_config: Dictionary = tower_value
		if bool(tower_config.get("enabled", false)):
			var tower := WatchtowerScout.new()
			_actors.add_child(tower)
			tower.setup(network, tower_config)
			watchtower_view = tower


func get_playfield_bounds() -> Rect2:
	return playfield_bounds


func _rebuild_playfield_bounds() -> void:
	## 城体、望楼与四向来船河道都要完整入镜；四向至少留 228px 预判空间。
	var bounds := fort_rect.grow(228.0)
	var tower_value: Variant = level_data.get("watchtower", {})
	if tower_value is Dictionary:
		var tower_config: Dictionary = tower_value
		if bool(tower_config.get("enabled", false)):
			var tower_position := Vector2(
				float(tower_config.get("x", 1048.0)),
				float(tower_config.get("y", 142.0))
			)
			bounds = bounds.merge(Rect2(tower_position - Vector2(76.0, 82.0), Vector2(152.0, 164.0)))
	playfield_bounds = bounds


func get_night_layer() -> LanternNight:
	return lantern_night


func _build_night_ambience() -> void:
	_clear_night_ambience()
	if network == null:
		return
	var night_value: Variant = level_data.get("night", {})
	var night_config: Dictionary = night_value if night_value is Dictionary else {}
	var is_night: bool = network.theme_mode == &"lantern_night" or bool(level_data.get("night_fog", false))
	if not is_night and not bool(night_config.get("enabled", false)):
		return
	var night := LanternNight.new()
	_night_canvas = CanvasLayer.new()
	_night_canvas.name = "NightFX"
	_night_canvas.layer = 19
	_night_canvas.follow_viewport_enabled = true
	add_child(_night_canvas)
	_night_canvas.add_child(night)
	night.setup(network, night_config, fort_rect)
	lantern_night = night


func _clear_night_ambience() -> void:
	if _night_canvas != null and is_instance_valid(_night_canvas):
		remove_child(_night_canvas)
		_night_canvas.queue_free()
		_night_canvas = null
		lantern_night = null
	elif lantern_night != null and is_instance_valid(lantern_night):
		lantern_night.queue_free()
		lantern_night = null


func add_dynamic_actor(node: Node2D) -> void:
	if node == null:
		return
	if _actors != null and is_instance_valid(_actors):
		_actors.add_child(node)
	else:
		add_child(node)


func spawn_pulse_glow(
	world_position: Vector2,
	pixel_size: Vector2,
	color: Color,
	lifetime: float,
	intensity: float = 1.0
) -> PulseGlow:
	var glow := PulseGlow.new()
	glow.setup(pixel_size, color, intensity, Vector2.RIGHT, lifetime)
	glow.z_index = 45
	add_child(glow)
	glow.position = world_position - pixel_size * 0.5
	return glow


func _build_water_surfaces() -> void:
	_clear_water_surfaces()
	if network == null:
		return

	var west := _find_horizontal_gate(-1.0)
	var east := _find_horizontal_gate(1.0)
	var center := network.fort_center
	var world := network.world_size
	var north_edge: float = minf(0.0, playfield_bounds.position.y)
	var south_edge: float = maxf(world.y, playfield_bounds.end.y)
	var gap := 64.0
	var half_wall: float = network.wall_thickness * 0.5
	var band: float = gap - half_wall

	if west != null and east != null:
		_add_water_surface(
			Rect2(west.position.x, center.y - 19.0, east.position.x - west.position.x, 38.0),
			Vector2.RIGHT,
			&"canal"
		)
		_add_water_edge(Vector2(west.position.x, center.y - 19.0), Vector2(east.position.x, center.y - 19.0))
		_add_water_edge(Vector2(west.position.x, center.y + 19.0), Vector2(east.position.x, center.y + 19.0))

	_add_water_surface(
		Rect2(fort_rect.position.x + 22.0, fort_rect.position.y - gap, fort_rect.size.x - 44.0, band),
		Vector2.RIGHT,
		&"moat"
	)
	_add_water_surface(
		Rect2(fort_rect.position.x + 22.0, fort_rect.end.y + half_wall, fort_rect.size.x - 44.0, band),
		Vector2.RIGHT,
		&"moat"
	)
	_add_water_surface(
		Rect2(fort_rect.position.x - gap, fort_rect.position.y + 22.0, band, fort_rect.size.y - 44.0),
		Vector2.DOWN,
		&"moat"
	)
	_add_water_surface(
		Rect2(fort_rect.end.x + half_wall, fort_rect.position.y + 22.0, band, fort_rect.size.y - 44.0),
		Vector2.DOWN,
		&"moat"
	)

	_add_water_edge(
		Vector2(fort_rect.position.x + 22.0, fort_rect.position.y - gap),
		Vector2(fort_rect.end.x - 22.0, fort_rect.position.y - gap)
	)
	_add_water_edge(
		Vector2(fort_rect.position.x + 22.0, fort_rect.position.y - half_wall),
		Vector2(fort_rect.end.x - 22.0, fort_rect.position.y - half_wall)
	)
	_add_water_edge(
		Vector2(fort_rect.position.x + 22.0, fort_rect.end.y + half_wall),
		Vector2(fort_rect.end.x - 22.0, fort_rect.end.y + half_wall)
	)
	_add_water_edge(
		Vector2(fort_rect.position.x + 22.0, fort_rect.end.y + gap),
		Vector2(fort_rect.end.x - 22.0, fort_rect.end.y + gap)
	)
	_add_water_edge(
		Vector2(fort_rect.position.x - gap, fort_rect.position.y + 22.0),
		Vector2(fort_rect.position.x - gap, fort_rect.end.y - 22.0)
	)
	_add_water_edge(
		Vector2(fort_rect.position.x - half_wall, fort_rect.position.y + 22.0),
		Vector2(fort_rect.position.x - half_wall, fort_rect.end.y - 22.0)
	)
	_add_water_edge(
		Vector2(fort_rect.end.x + half_wall, fort_rect.position.y + 22.0),
		Vector2(fort_rect.end.x + half_wall, fort_rect.end.y - 22.0)
	)
	_add_water_edge(
		Vector2(fort_rect.end.x + gap, fort_rect.position.y + 22.0),
		Vector2(fort_rect.end.x + gap, fort_rect.end.y - 22.0)
	)

	_add_water_surface(
		Rect2(0.0, center.y - 34.0, fort_rect.position.x - gap, 68.0),
		Vector2.RIGHT,
		&"approach"
	)
	_add_water_surface(
		Rect2(fort_rect.end.x + gap, center.y - 34.0, world.x - (fort_rect.end.x + gap), 68.0),
		Vector2.RIGHT,
		&"approach"
	)
	_add_water_surface(
		Rect2(center.x - 34.0, north_edge, 68.0, fort_rect.position.y - gap - north_edge),
		Vector2.DOWN,
		&"approach"
	)
	_add_water_surface(
		Rect2(center.x - 34.0, fort_rect.end.y + gap, 68.0, south_edge - (fort_rect.end.y + gap)),
		Vector2.DOWN,
		&"approach"
	)
	_add_water_edge(Vector2(0.0, center.y - 34.0), Vector2(fort_rect.position.x - gap, center.y - 34.0))
	_add_water_edge(Vector2(0.0, center.y + 34.0), Vector2(fort_rect.position.x - gap, center.y + 34.0))
	_add_water_edge(Vector2(fort_rect.end.x + gap, center.y - 34.0), Vector2(world.x, center.y - 34.0))
	_add_water_edge(Vector2(fort_rect.end.x + gap, center.y + 34.0), Vector2(world.x, center.y + 34.0))
	_add_water_edge(Vector2(center.x - 34.0, north_edge), Vector2(center.x - 34.0, fort_rect.position.y - gap))
	_add_water_edge(Vector2(center.x + 34.0, north_edge), Vector2(center.x + 34.0, fort_rect.position.y - gap))
	_add_water_edge(Vector2(center.x - 34.0, fort_rect.end.y + gap), Vector2(center.x - 34.0, south_edge))
	_add_water_edge(Vector2(center.x + 34.0, fort_rect.end.y + gap), Vector2(center.x + 34.0, south_edge))


func _add_water_surface(rect: Rect2, flow_dir: Vector2, kind: StringName) -> void:
	if rect.size.x <= 3.0 or rect.size.y <= 3.0:
		return
	var node := ColorRect.new()
	node.position = rect.position
	node.size = rect.size
	node.color = Color.WHITE
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.z_index = 5
	var shader_material := ShaderMaterial.new()
	shader_material.shader = WATER_SHADER
	shader_material.set_shader_parameter("rect_size", rect.size)
	shader_material.set_shader_parameter("flow_dir", flow_dir)
	shader_material.set_shader_parameter("low_color", ThemePalette.WATER_LOW)
	shader_material.set_shader_parameter("high_color", ThemePalette.WATER_HIGH)
	shader_material.set_shader_parameter("foam_color", ThemePalette.WATER_FOAM)
	node.material = shader_material
	add_child(node)
	_water_layers.append({
		"rect": node,
		"material": shader_material,
		"kind": kind,
	})


func _add_water_edge(from_point: Vector2, to_point: Vector2) -> void:
	var line := Line2D.new()
	line.points = PackedVector2Array([from_point, to_point])
	line.width = 1.8
	line.default_color = ThemePalette.INK
	line.antialiased = true
	line.z_index = 6
	add_child(line)
	_water_edges.append(line)


func _clear_water_surfaces() -> void:
	for layer in _water_layers:
		var node: ColorRect = layer.get("rect")
		if node != null and is_instance_valid(node):
			node.queue_free()
	_water_layers.clear()
	for edge in _water_edges:
		if edge != null and is_instance_valid(edge):
			edge.queue_free()
	_water_edges.clear()
	for glow in _transfer_glows:
		if glow != null and is_instance_valid(glow):
			glow.queue_free()
	_transfer_glows.clear()


func _update_water_surfaces() -> void:
	if network == null:
		return
	var average_pressure: float = clampf(network.get_average_pressure() / 100.0, 0.0, 1.0)
	var tide_speed: float = 0.0
	if _tide_enabled:
		if _tide_phase == &"high":
			tide_speed = 0.35
		elif _tide_phase == &"low":
			tide_speed = -0.16
	for layer in _water_layers:
		var shader_material: ShaderMaterial = layer.get("material")
		var kind: StringName = layer.get("kind", &"moat")
		var pressure := average_pressure
		var speed := 0.55 + average_pressure * 1.4
		if kind != &"canal":
			pressure = clampf(0.20 + tide_speed * 0.32, 0.0, 1.0)
			speed = 0.26 + maxf(tide_speed, 0.0) * 0.7
		if shader_material != null:
			shader_material.set_shader_parameter("pressure", pressure)
			shader_material.set_shader_parameter("flow_speed", speed)
			shader_material.set_shader_parameter("tide_lift", tide_speed)


func _update_transfer_glows() -> void:
	var transfers: Array = network.get_transfers() if network != null else []
	for i in range(transfers.size()):
		var glow: PulseGlow
		if i < _transfer_glows.size():
			glow = _transfer_glows[i]
		else:
			glow = PulseGlow.new()
			glow.setup(Vector2(64.0, 64.0), ThemePalette.WATER_HIGH, 0.5, Vector2.RIGHT, -1.0)
			glow.z_index = 45
			add_child(glow)
			_transfer_glows.append(glow)
		var transfer: WaterNetwork.Transfer = transfers[i]
		var point := DrawKit.sample_polyline(transfer.path, transfer.progress)
		var ahead := DrawKit.sample_polyline(transfer.path, minf(1.0, transfer.progress + 0.08))
		var direction := (ahead - point).normalized()
		if direction.length_squared() < 0.001:
			direction = Vector2.RIGHT
		glow.visible = true
		glow.position = point - Vector2(32.0, 32.0)
		glow.rotation = atan2(direction.y, direction.x)
		glow.set_trail_dir(Vector2.RIGHT)
		glow.set_intensity(0.42 + 0.12 * sin(_time * 9.0 + float(i)))
	for i in range(transfers.size(), _transfer_glows.size()):
		_transfer_glows[i].visible = false


func set_tide_visual(moat_offset: float, phase_id: StringName, enabled: bool) -> void:
	_tide_moat_offset = moat_offset
	_tide_phase = phase_id
	_tide_enabled = enabled
	queue_redraw()


# ---------------------------------------------------------------------------
# 交互查询
# ---------------------------------------------------------------------------
func hit_test(world_position: Vector2) -> Dictionary:
	if network == null:
		return {}
	for valve_id in network.valve_order:
		var valve_view := get_valve_view(valve_id)
		if valve_view != null and world_position.distance_to(valve_view.position) <= valve_view.get_hit_radius():
			return {"type": "valve", "id": valve_id}
	if academy_view != null and network.academy != null:
		if world_position.distance_to(academy_view.position) <= academy_view.get_hit_radius():
			return {"type": "academy", "id": network.academy.id}
	for gate_id in network.gate_order:
		var gate_view := get_gate_view(gate_id)
		if gate_view == null or gate_view.gate == null or not gate_view.gate.enabled:
			continue
		var local := world_position - gate_view.position
		if local.length() <= gate_view.get_hit_radius() or gate_view.get_nameplate_rect().grow(4.0).has_point(local):
			return {"type": "gate", "id": gate_id}
	return {}


func update_hover(world_position: Vector2) -> Dictionary:
	var hit := hit_test(world_position)
	var key := "%s:%s" % [str(hit.get("type", "")), str(hit.get("id", ""))]
	if key == _hover_key:
		return hit
	_hover_key = key
	_hovered = hit
	for valve_id in valve_views.keys():
		var valve_view := get_valve_view(valve_id)
		if valve_view != null:
			valve_view.set_hovered(false)
	for gate_id in gate_views.keys():
		var gate_view := get_gate_view(gate_id)
		if gate_view != null:
			gate_view.set_hovered(false)
	if academy_view != null:
		academy_view.set_hovered(false)

	var hit_type := str(hit.get("type", ""))
	var hit_id := StringName(str(hit.get("id", "")))
	if hit_type == "gate":
		var view := get_gate_view(hit_id)
		if view != null:
			view.set_hovered(true)
	elif hit_type == "valve":
		var view := get_valve_view(hit_id)
		if view != null:
			view.set_hovered(true)
	elif hit_type == "academy" and academy_view != null:
		academy_view.set_hovered(true)
	return hit


func get_gate_view(gate_id: StringName) -> WaterGate:
	var value: Variant = gate_views.get(gate_id)
	if value == null:
		return null
	return value as WaterGate


func get_valve_view(valve_id: StringName) -> IntakeValve:
	var value: Variant = valve_views.get(valve_id)
	if value == null:
		return null
	return value as IntakeValve


func get_field_view(field_id: StringName) -> RiceField:
	var value: Variant = field_views.get(field_id)
	if value == null:
		return null
	return value as RiceField


# ---------------------------------------------------------------------------
# 沙盘渲染
# ---------------------------------------------------------------------------
func _draw() -> void:
	if network == null:
		return
	var world := Rect2(Vector2.ZERO, network.world_size)
	draw_rect(world, ThemePalette.PAPER)
	_draw_paper_fibers(world)
	_draw_ink_wash()
	_draw_contours()
	_draw_moat_and_waves()
	_draw_fort_ground()
	_draw_canals()
	_draw_culvert_ring()
	_draw_walls()
	_draw_towers()
	_draw_transfers()
	_draw_reeds()
	_draw_scene_stamp()


func _build_paper_texture() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 19490731
	_fibers.clear()
	_speckles.clear()
	for i in range(170):
		_fibers.append(Vector4(
			rng.randf_range(0.0, 1280.0),
			rng.randf_range(0.0, 720.0),
			rng.randf_range(6.0, 28.0),
			rng.randf_range(-0.35, 0.35)
		))
	for i in range(110):
		_speckles.append(Vector3(
			rng.randf_range(0.0, 1280.0),
			rng.randf_range(0.0, 720.0),
			rng.randf_range(0.5, 1.3)
		))


func _draw_paper_fibers(world: Rect2) -> void:
	for f in _fibers:
		var start := Vector2(f.x, f.y)
		var dir := Vector2(cos(f.w), sin(f.w))
		draw_line(start, start + dir * f.z, ThemePalette.ink_alpha(0.035), 1.0, true)
	for s in _speckles:
		draw_circle(Vector2(s.x, s.y), s.z, ThemePalette.ink_alpha(0.05))


func _draw_ink_wash() -> void:
	var wash_color := ThemePalette.ink_alpha(0.017)
	draw_circle(Vector2(90.0, 90.0), 240.0, wash_color)
	draw_circle(Vector2(1210.0, 120.0), 220.0, wash_color)
	draw_circle(Vector2(80.0, 650.0), 260.0, wash_color)
	draw_circle(Vector2(1190.0, 650.0), 250.0, wash_color)


func _draw_contours() -> void:
	var groups := [
		{"center": Vector2(92.0, 602.0), "rx": 156.0, "ry": 96.0, "rot": -0.18},
		{"center": Vector2(1194.0, 626.0), "rx": 150.0, "ry": 90.0, "rot": 0.2},
		{"center": Vector2(116.0, 112.0), "rx": 138.0, "ry": 82.0, "rot": 0.14},
		{"center": Vector2(1150.0, 96.0), "rx": 168.0, "ry": 102.0, "rot": -0.15},
	]
	for group in groups:
		var center: Vector2 = group["center"]
		var rx: float = group["rx"]
		var ry: float = group["ry"]
		var rot: float = group["rot"]
		for k in range(1, 4):
			var factor: float = 0.46 + float(k) * 0.23
			var points := DrawKit.ellipse_points(center, rx * factor, ry * factor, rot, 48)
			draw_polyline(points, ThemePalette.ink_alpha(0.052), 1.2, true)

	# 远山塔影：仅作宣纸留白里的景深，不参与玩法
	var pagoda := Vector2(1078.0, 156.0)
	var tower_color := ThemePalette.ink_alpha(0.085)
	draw_rect(Rect2(pagoda.x - 11.0, pagoda.y, 22.0, 3.0), tower_color)
	draw_line(Vector2(pagoda.x, pagoda.y - 22.0), Vector2(pagoda.x, pagoda.y), tower_color, 1.4, true)
	for i in range(3):
		var y: float = pagoda.y - 4.0 - float(i) * 6.0
		var half: float = 10.0 - float(i) * 2.2
		var roof := PackedVector2Array([
			Vector2(pagoda.x - half, y),
			Vector2(pagoda.x, y - 6.0),
			Vector2(pagoda.x + half, y),
			Vector2(pagoda.x, y + 1.5),
		])
		draw_colored_polygon(roof, tower_color)
	draw_line(Vector2(pagoda.x, pagoda.y - 29.0), Vector2(pagoda.x, pagoda.y - 23.0), tower_color, 1.2, true)


func _draw_moat_and_waves() -> void:
	var center := network.fort_center
	var channel_width := 68.0
	var north_edge: float = minf(0.0, playfield_bounds.position.y)
	var south_edge: float = maxf(network.world_size.y, playfield_bounds.end.y)
	var h_channel := Rect2(0.0, center.y - channel_width * 0.5, network.world_size.x, channel_width)
	var v_channel := Rect2(center.x - channel_width * 0.5, north_edge, channel_width, south_edge - north_edge)
	var moat_pad: float = 64.0 + _tide_moat_offset
	var moat := Rect2(
		fort_rect.position - Vector2(moat_pad, moat_pad),
		fort_rect.size + Vector2(moat_pad * 2.0, moat_pad * 2.0)
	)
	var bank := moat.grow(9.0)

	var moat_color := ThemePalette.WATER_DEEP
	var wave_speed := 18.0
	var wave_gain := 1.0
	if _tide_enabled:
		if _tide_phase == &"high":
			moat_color = ThemePalette.WATER_DEEP.lerp(ThemePalette.WATER_LOW, 0.6)
			wave_speed = 32.0
			wave_gain = 1.45
		elif _tide_phase == &"low":
			moat_color = ThemePalette.WATER_DEEP.darkened(0.26)
			wave_speed = 11.0
			wave_gain = 0.68

	DrawKit.fill(self, bank, ThemePalette.PAPER_SHADE, 26.0, ThemePalette.ink_alpha(0.22), 1.4)
	draw_rect(h_channel, moat_color)
	draw_rect(v_channel, moat_color)
	DrawKit.fill(self, moat, moat_color, 24.0, ThemePalette.INK, 2.0)

	# 护城河内侧石岸
	DrawKit.fill(self, fort_rect.grow(4.0), Color.TRANSPARENT, 10.0, ThemePalette.with_alpha(ThemePalette.WALL_SIDE, 0.65), 2.0)

	# 水面波光：上下左右四条护城河带
	var shift: float = fposmod(_time * wave_speed, 62.0)
	var color := ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.15 * wave_gain)
	var color_soft := ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.07 * wave_gain)
	var band_top: float = moat.position.y + 18.0
	var band_bottom: float = moat.end.y - 18.0
	var x := moat.position.x + 28.0
	while x < moat.end.x - 28.0:
		var wobble: float = sin(_time * 1.5 + x * 0.03) * 2.0
		draw_line(Vector2(x + shift * 0.4, band_top + wobble), Vector2(x + shift * 0.4 + 16.0, band_top + wobble), color, 1.3, true)
		draw_line(Vector2(x - shift * 0.25, band_bottom - wobble), Vector2(x - shift * 0.25 + 13.0, band_bottom - wobble), color_soft, 1.1, true)
		x += 56.0
	var y := moat.position.y + 30.0
	while y < moat.end.y - 30.0:
		var wobble2: float = sin(_time * 1.4 + y * 0.035) * 1.6
		draw_line(Vector2(moat.position.x + 18.0, y + shift * 0.3 + wobble2), Vector2(moat.position.x + 18.0, y + shift * 0.3 + 13.0), color_soft, 1.1, true)
		draw_line(Vector2(moat.end.x - 18.0, y - shift * 0.22 - wobble2), Vector2(moat.end.x - 18.0, y - shift * 0.22 + 12.0), color, 1.3, true)
		y += 52.0

	# 四条外水道边缘淡淡的潮痕
	var edge_color := ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.1)
	draw_line(Vector2(0.0, h_channel.position.y), Vector2(moat.position.x, h_channel.position.y), edge_color, 1.0, true)
	draw_line(Vector2(0.0, h_channel.end.y), Vector2(moat.position.x, h_channel.end.y), edge_color, 1.0, true)
	draw_line(Vector2(moat.end.x, h_channel.position.y), Vector2(network.world_size.x, h_channel.position.y), edge_color, 1.0, true)
	draw_line(Vector2(moat.end.x, h_channel.end.y), Vector2(network.world_size.x, h_channel.end.y), edge_color, 1.0, true)
	draw_line(Vector2(v_channel.position.x, north_edge), Vector2(v_channel.position.x, moat.position.y), edge_color, 1.0, true)
	draw_line(Vector2(v_channel.end.x, north_edge), Vector2(v_channel.end.x, moat.position.y), edge_color, 1.0, true)
	draw_line(Vector2(v_channel.position.x, moat.end.y), Vector2(v_channel.position.x, south_edge), edge_color, 1.0, true)
	draw_line(Vector2(v_channel.end.x, moat.end.y), Vector2(v_channel.end.x, south_edge), edge_color, 1.0, true)


func _draw_fort_ground() -> void:
	DrawKit.fill(
		self,
		Rect2(fort_rect.position + Vector2(13.0, 17.0), fort_rect.size),
		ThemePalette.SHADOW,
		10.0
	)
	DrawKit.slab(
		self,
		fort_rect,
		ThemePalette.PAPER_DEEP,
		ThemePalette.PAPER_SHADE,
		ThemePalette.INK,
		9.0,
		9.0,
		Vector2.ZERO,
		Color(0.0, 0.0, 0.0, 0.0)
	)
	DrawKit.fill(self, fort_rect, Color.TRANSPARENT, 9.0, ThemePalette.INK, 2.0)
	DrawKit.fill(self, fort_rect.grow(-17.0), Color.TRANSPARENT, 6.0, ThemePalette.with_alpha(ThemePalette.PAPER_SHADE, 0.8), 1.4)

	# 青石板缝
	var grid_color := ThemePalette.ink_alpha(0.045)
	for gx in range(int(fort_rect.position.x + 44.0), int(fort_rect.end.x), 44):
		draw_line(Vector2(float(gx), fort_rect.position.y + 8.0), Vector2(float(gx), fort_rect.end.y - 8.0), grid_color, 1.0)
	for gy in range(int(fort_rect.position.y + 44.0), int(fort_rect.end.y), 44):
		draw_line(Vector2(fort_rect.position.x + 8.0, float(gy)), Vector2(fort_rect.end.x - 8.0, float(gy)), grid_color, 1.0)

	# 旧石渍
	for i in range(6):
		var px: float = fort_rect.position.x + 70.0 + float((i * 97) % 420)
		var py: float = fort_rect.position.y + 56.0 + float((i * 61) % 250)
		draw_circle(Vector2(px, py), 12.0 + float(i % 3) * 7.0, ThemePalette.with_alpha(ThemePalette.PAPER_SHADE, 0.12))


func _draw_canals() -> void:
	var west_gate := _find_horizontal_gate(-1.0)
	var east_gate := _find_horizontal_gate(1.0)
	var avg_pressure := network.get_average_pressure()

	if west_gate != null and east_gate != null:
		var x0: float = west_gate.position.x + 2.0
		var x1: float = east_gate.position.x - 2.0
		var canal_y: float = network.fort_center.y
		var width := 38.0
		var segments := 14
		for i in range(segments):
			var t0: float = float(i) / float(segments)
			var t1: float = float(i + 1) / float(segments)
			var pressure: float = lerpf(west_gate.pressure, east_gate.pressure, (t0 + t1) * 0.5)
			var seg_x0: float = lerpf(x0, x1, t0)
			var seg_x1: float = lerpf(x0, x1, t1)
			draw_rect(
				Rect2(seg_x0, canal_y - width * 0.5, seg_x1 - seg_x0 + 0.6, width),
				ThemePalette.water_color(pressure)
			)
		draw_line(
			Vector2(x0, canal_y - width * 0.5),
			Vector2(x1, canal_y - width * 0.5),
			ThemePalette.INK,
			1.8,
			true
		)
		draw_line(
			Vector2(x0, canal_y + width * 0.5),
			Vector2(x1, canal_y + width * 0.5),
			ThemePalette.INK,
			1.8,
			true
		)
		draw_line(
			Vector2(x0, canal_y - width * 0.5 + 3.0),
			Vector2(x1, canal_y - width * 0.5 + 3.0),
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.18),
			1.0,
			true
		)
		_draw_canal_flow(x0, x1, canal_y, avg_pressure)

	# 引水支渠：从引水闸斜/直连到水田
	for edge in network.get_canal_edges():
		var valve := network.get_valve(edge.from_id)
		var field := network.get_field(edge.to_id)
		if valve == null or field == null:
			continue
		var supply: float = network.get_valve_supply(valve.id) if valve.is_open else 0.0
		var water: Color = ThemePalette.water_color(supply) if valve.is_open else ThemePalette.WATER_LOW.darkened(0.58)
		var start: Vector2 = valve.position
		var target: Vector2 = field.center()
		draw_line(start, target, ThemePalette.INK, 23.0, true)
		draw_line(start, target, water, 19.0, true)
		if valve.is_open:
			draw_line(start, target, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.18), 1.6, true)
			var direction := (target - start).normalized()
			for i in range(3):
				var t: float = fposmod(_time * (0.35 + supply / 140.0) + float(i) / 3.0, 1.0)
				var pos := start.lerp(target, t)
				draw_circle(pos, 1.6, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.55))


func _draw_canal_flow(x0: float, x1: float, canal_y: float, avg_pressure: float) -> void:
	var center_x: float = network.fort_center.x
	var speed: float = 0.12 + avg_pressure / 100.0 * 0.4
	var alpha: float = 0.22 + avg_pressure / 100.0 * 0.26
	for i in range(6):
		var t: float = fposmod(_time * speed + float(i) / 6.0, 1.0)
		var fade: float = sin(t * PI)
		var west_x: float = lerpf(x0 + 12.0, center_x - 40.0, t)
		var east_x: float = lerpf(x1 - 12.0, center_x + 40.0, t)
		var row: float = canal_y + (-7.0 if i % 2 == 0 else 7.0)
		draw_line(
			Vector2(west_x, row),
			Vector2(west_x + 11.0, row),
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha * fade),
			1.5,
			true
		)
		draw_line(
			Vector2(east_x, row),
			Vector2(east_x - 11.0, row),
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha * fade),
			1.5,
			true
		)


func _draw_culvert_ring() -> void:
	var path := network.get_culvert_ring_path()
	if path.size() < 2:
		return
	draw_polyline(path, ThemePalette.ink_alpha(0.09), 7.0, true)
	var active := network.get_transfers().size() > 0
	var color := ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.62) if active else ThemePalette.ink_alpha(0.3)
	DrawKit.dashed_polyline(self, path, color, 2.0 if active else 1.5, 9.0 if active else 7.0, 6.0, -_time * (42.0 if active else 16.0))
	_draw_one_way_arrows(active)


func _draw_one_way_arrows(active: bool) -> void:
	for edge in network.get_culvert_edges():
		if edge.bidirectional:
			continue
		var path := network.build_culvert_path(edge.from_id, edge.to_id)
		if path.size() < 2:
			continue
		var arrow_color := ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.78) if active else ThemePalette.with_alpha(ThemePalette.INK, 0.4)
		for fraction in [0.24, 0.5, 0.76]:
			var point := DrawKit.sample_polyline(path, float(fraction))
			var ahead := DrawKit.sample_polyline(path, minf(1.0, float(fraction) + 0.035))
			var direction := (ahead - point).normalized()
			if direction.length_squared() < 0.01:
				continue
			var perpendicular := Vector2(-direction.y, direction.x)
			var arrow := PackedVector2Array([
				point + direction * 6.5,
				point - direction * 4.0 + perpendicular * 4.2,
				point - direction * 4.0 - perpendicular * 4.2,
			])
			draw_colored_polygon(arrow, arrow_color)


func _draw_walls() -> void:
	var thickness: float = network.wall_thickness
	var top_y: float = fort_rect.position.y
	var bottom_y: float = fort_rect.end.y
	var left_x: float = fort_rect.position.x
	var right_x: float = fort_rect.end.x

	# 南北墙（横）
	for interval in _horizontal_wall_intervals(top_y):
		_draw_wall_segment(
			Rect2(interval.x, top_y - thickness * 0.5, interval.y - interval.x, thickness),
			true
		)
	for interval in _horizontal_wall_intervals(bottom_y):
		_draw_wall_segment(
			Rect2(interval.x, bottom_y - thickness * 0.5, interval.y - interval.x, thickness),
			true
		)

	# 东西墙（竖）
	for interval in _vertical_wall_intervals(left_x):
		_draw_wall_segment(
			Rect2(left_x - thickness * 0.5, interval.x, thickness, interval.y - interval.x),
			false
		)
	for interval in _vertical_wall_intervals(right_x):
		_draw_wall_segment(
			Rect2(right_x - thickness * 0.5, interval.x, thickness, interval.y - interval.x),
			false
		)


func _draw_wall_segment(rect: Rect2, horizontal: bool) -> void:
	DrawKit.slab(
		self,
		rect,
		ThemePalette.WALL_TOP,
		ThemePalette.WALL_SIDE,
		ThemePalette.INK,
		9.0,
		2.0,
		Vector2(7.0, 9.0)
	)

	# 垛口：沿外缘的浅色小砖块
	for x in range(int(rect.position.x + 5.0), int(rect.end.x) - 10, 26):
		var crenel := Rect2(float(x), rect.position.y + 2.5, 12.0, 4.5)
		draw_rect(crenel, ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.62))
		draw_rect(crenel, ThemePalette.with_alpha(ThemePalette.INK, 0.4), false, 0.8)
	for y in range(int(rect.position.y + 5.0), int(rect.end.y) - 10, 26):
		var crenel_v := Rect2(rect.position.x + 2.5, float(y), 4.5, 12.0)
		draw_rect(crenel_v, ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.62))
		draw_rect(crenel_v, ThemePalette.with_alpha(ThemePalette.INK, 0.4), false, 0.8)

	# 砖缝
	if horizontal:
		for x in range(int(rect.position.x + 12.0), int(rect.end.x), 34):
			draw_line(Vector2(float(x), rect.position.y + 3.0), Vector2(float(x), rect.end.y - 3.0), ThemePalette.ink_alpha(0.13), 1.0)
	else:
		for y in range(int(rect.position.y + 12.0), int(rect.end.y), 34):
			draw_line(Vector2(rect.position.x + 3.0, float(y)), Vector2(rect.end.x - 3.0, float(y)), ThemePalette.ink_alpha(0.13), 1.0)

	# 内缘阴影
	var inner_color := ThemePalette.with_alpha(ThemePalette.INK, 0.28)
	if horizontal:
		draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y), inner_color, 2.0, true)
	else:
		draw_line(Vector2(rect.position.x, rect.position.y), Vector2(rect.position.x, rect.end.y), inner_color, 2.0, true)


func _horizontal_wall_intervals(side_y: float) -> Array[Vector2]:
	var cuts: Array[Vector2] = []
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		if absf(gate.position.y - side_y) > 42.0:
			continue
		cuts.append(Vector2(gate.position.x - 48.0, gate.position.x + 48.0))
	cuts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var intervals: Array[Vector2] = []
	var cursor: float = fort_rect.position.x
	for cut in cuts:
		if cut.x > cursor + 2.0:
			intervals.append(Vector2(cursor, cut.x))
		cursor = maxf(cursor, cut.y)
	if cursor < fort_rect.end.x - 2.0:
		intervals.append(Vector2(cursor, fort_rect.end.x))
	return intervals


func _vertical_wall_intervals(side_x: float) -> Array[Vector2]:
	var cuts: Array[Vector2] = []
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		if absf(gate.position.x - side_x) > 42.0:
			continue
		cuts.append(Vector2(gate.position.y - 48.0, gate.position.y + 48.0))
	cuts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var intervals: Array[Vector2] = []
	var cursor: float = fort_rect.position.y
	for cut in cuts:
		if cut.x > cursor + 2.0:
			intervals.append(Vector2(cursor, cut.x))
		cursor = maxf(cursor, cut.y)
	if cursor < fort_rect.end.y - 2.0:
		intervals.append(Vector2(cursor, fort_rect.end.y))
	return intervals


func _draw_towers() -> void:
	var corners: Array[Vector2] = [
		fort_rect.position,
		Vector2(fort_rect.end.x, fort_rect.position.y),
		fort_rect.end,
		Vector2(fort_rect.position.x, fort_rect.end.y),
	]
	for corner in corners:
		var rect := Rect2(corner - Vector2(19.0, 19.0), Vector2(38.0, 38.0))
		DrawKit.slab(
			self,
			rect,
			ThemePalette.WALL_TOP.lightened(0.08),
			ThemePalette.WALL_SIDE,
			ThemePalette.INK,
			8.0,
			2.0,
			Vector2(6.0, 8.0)
		)
		var inner := rect.grow(-8.0)
		draw_rect(inner, ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.25))
		draw_rect(inner, ThemePalette.ink_alpha(0.4), false, 1.0)
		draw_line(inner.position, inner.end, ThemePalette.ink_alpha(0.3), 1.0)
		draw_line(Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), ThemePalette.ink_alpha(0.3), 1.0)
		var lamp := corner + Vector2(0.0, -6.0)
		draw_circle(lamp, 5.0, ThemePalette.with_alpha(ThemePalette.AMBER, 0.2))
		draw_circle(lamp, 2.0, ThemePalette.AMBER)


func _draw_transfers() -> void:
	var transfers := network.get_transfers()
	for transfer_value in transfers:
		var transfer: WaterNetwork.Transfer = transfer_value
		var point := DrawKit.sample_polyline(transfer.path, transfer.progress)
		for i in range(1, 5):
			var trail_p: float = transfer.progress - float(i) * 0.035
			if trail_p < 0.0:
				break
			var trail_point := DrawKit.sample_polyline(transfer.path, trail_p)
			draw_circle(
				trail_point,
				5.5 - float(i) * 0.9,
				ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.26 - float(i) * 0.045)
			)
		DrawKit.glow_circle(self, point, 22.0, ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.46), 4)
		draw_circle(point, 4.6, ThemePalette.WATER_FOAM)
		draw_circle(point, 2.2, Color.WHITE)
		draw_arc(point, 10.0 + sin(_time * 18.0) * 1.5, 0.0, TAU, 20, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.7), 1.4, true)


func _draw_reeds() -> void:
	var clusters: Array[Vector2] = [
		Vector2(292.0, 640.0),
		Vector2(1006.0, 646.0),
		Vector2(282.0, 92.0),
	]
	for cluster in clusters:
		for i in range(4):
			var base := cluster + Vector2(float(i) * 5.0 - 7.0, 0.0)
			var sway: float = sin(_time * 2.2 + float(i) * 1.7) * 2.2
			draw_line(base, base + Vector2(sway, -14.0 - float(i % 2) * 5.0), ThemePalette.with_alpha(ThemePalette.JADE, 0.4), 1.2, true)


func _draw_scene_stamp() -> void:
	var seal_rect := Rect2(1104.0, 620.0, 40.0, 40.0)
	DrawKit.seal(self, _font_serif, seal_rect, "永", ThemePalette.CRIMSON, 20)
	DrawKit.vertical_text(
		self,
		_font_serif,
		Vector2(1164.0, 612.0),
		"永昌堡",
		14,
		ThemePalette.ink_alpha(0.55),
		1.0
	)


func _find_horizontal_gate(direction: float) -> WaterNetwork.Gate:
	var fallback: WaterNetwork.Gate = null
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		if direction < 0.0 and gate.facing.x < -0.5:
			if gate.enabled:
				return gate
			fallback = gate
		elif direction > 0.0 and gate.facing.x > 0.5:
			if gate.enabled:
				return gate
			fallback = gate
	return fallback
