extends Node
## 开发期 Draw Calls 拆分探针（不参与导出）。
## 场景：1 艘快艇 + 1 道 1 级浪潮（12 粒水花），与验收口径一致。
## 用法：godot --path . res://tools/DrawProbe.tscn -- --level=level_06

var _game: Node = null
var _level_id: String = "level_06"


func _ready() -> void:
	print("DRAW probe start")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--level="):
			_level_id = arg.substr(8)
	var path := "res://data/levels/%s.json" % _level_id
	GameState.set_current_level(_level_id, path)
	_game = load("res://scenes/GamePlay.tscn").instantiate()
	add_child(_game)
	# 与验收口径一致：关闭自然波次，只留 1 船 1 浪。
	_game.wave_controller.waves_enabled = false
	_game.wave_controller.spawn_timer = 9999.0
	print("DRAW game added")
	await get_tree().create_timer(3.5).timeout
	print("DRAW timer 3.5 done")
	_spawn_probe_actors()
	await get_tree().create_timer(1.2).timeout
	_game.hud._clear_intro()
	# 彻底暂停整棵树：HUD 动画、粒子和缓动都定格，Draw Calls 采样才稳定。
	get_tree().paused = true
	await get_tree().create_timer(0.4).timeout
	await _report()
	get_tree().quit()


func _spawn_probe_actors() -> void:
	_game._on_spawn_requested(&"skiff", &"gate_east", false)
	var gate: WaterNetwork.Gate = _game.network.get_gate(&"gate_east")
	if gate == null:
		return
	var surge := WaterSurge.new()
	_game.level_loader.add_dynamic_actor(surge)
	surge.setup(gate, 100.0, 1)
	surge.position = gate.position + gate.facing * 120.0
	surge.speed = 0.0
	_game._surges.append(surge)


func _sample() -> int:
	await RenderingServer.frame_post_draw
	return int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))


func _report() -> void:
	var baseline: int = await _sample()
	print("DRAW level=", _level_id, " baseline=", baseline, " boats=", _game._boats.size(), " surges=", _game._surges.size(), " static_baked=", loader_static_baked())
	var canvas_items: int = _game.find_children("*", "CanvasItem", true, false).size()
	var labels: int = _game.find_children("*", "Label", true, false).size()
	var particles: int = _game.find_children("*", "CPUParticles2D", true, false).size()
	print("DRAW canvas_items=", canvas_items, " labels=", labels, " cpu_particles=", particles)

	var loader: LevelLoader = _game.level_loader
	await _measure("HUD", [_game.get_node("HUD/Root") as CanvasItem])
	await _measure("FX(BattleFX)", [_game.fx as CanvasItem])
	await _measure("WaterGate x4", _gate_nodes(loader))
	await _measure("RiceField x4", _field_nodes(loader))
	await _measure("IntakeValve x4", _valve_nodes(loader))
	await _measure("AcademyWheel", [loader.academy_view as CanvasItem])
	await _measure("Watchtower", [loader.watchtower_view as CanvasItem])
	await _measure("EnemyBoat x1", _boat_nodes())
	await _measure("WaterSurge x1", _surge_nodes())
	await _measure("WaterShaders", _water_nodes(loader))
	await _measure("StaticWorld", [
		loader._base_art as CanvasItem,
		loader._moat_art as CanvasItem,
		loader._canal_art as CanvasItem,
		loader._world_art as CanvasItem,
		loader._world_fx_art as CanvasItem,
		loader._reed_art as CanvasItem,
	])
	await _measure("  BaseArt", [loader._base_art as CanvasItem])
	await _measure("  MoatArt", [loader._moat_art as CanvasItem])
	await _measure("  CanalArt", [loader._canal_art as CanvasItem])
	await _measure("  WorldArt", [loader._world_art as CanvasItem])
	await _measure("  WorldFxArt", [loader._world_fx_art as CanvasItem])
	await _measure("  ReedArt", [loader._reed_art as CanvasItem])
	await _measure("PaperPost", [_game.paper_post as CanvasItem])
	var weather: WeatherFX = _game._weather
	if weather != null:
		var weather_nodes: Array[CanvasItem] = []
		if weather.sea_fog != null:
			weather_nodes.append(weather.sea_fog as CanvasItem)
		if weather.night_fog != null:
			weather_nodes.append(weather.night_fog as CanvasItem)
		if weather.light_bloom != null:
			weather_nodes.append(weather.light_bloom as CanvasItem)
		await _measure("WeatherFX", weather_nodes)
	print("DRAW done")


func loader_static_baked() -> bool:
	return _game.level_loader._static_world_texture != null


func _measure(label: String, nodes: Array[CanvasItem]) -> void:
	var valid: Array[CanvasItem] = []
	for node in nodes:
		if node != null and is_instance_valid(node) and node.visible:
			valid.append(node)
	if valid.is_empty():
		return
	var base: int = await _sample()
	for node in valid:
		node.visible = false
	await _sample()
	var hidden: int = await _sample()
	for node in valid:
		node.visible = true
	await _sample()
	print("DRAW %-16s %4d  (nodes=%d)" % [label, base - hidden, valid.size()])


func _gate_nodes(loader: LevelLoader) -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	for gate_id in _game.network.gate_order:
		var view = loader.get_gate_view(gate_id)
		if view != null:
			out.append(view as CanvasItem)
	return out


func _field_nodes(loader: LevelLoader) -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	for field_id in _game.network.field_order:
		var view = loader.get_field_view(field_id)
		if view != null:
			out.append(view as CanvasItem)
	return out


func _valve_nodes(loader: LevelLoader) -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	for valve_id in _game.network.valve_order:
		var view = loader.get_valve_view(valve_id)
		if view != null:
			out.append(view as CanvasItem)
	return out


func _boat_nodes() -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	for boat in _game._boats:
		if boat != null:
			out.append(boat as CanvasItem)
	return out


func _surge_nodes() -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	for surge in _game._surges:
		if surge != null:
			out.append(surge as CanvasItem)
	return out


func _water_nodes(loader: LevelLoader) -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	for layer in loader._water_layers:
		var node: CanvasItem = layer.get("rect")
		if node != null:
			out.append(node)
	return out
