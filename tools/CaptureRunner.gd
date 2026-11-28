extends Node
## 开发期截图/验收辅助：不参与导出（tools/* 已在 export exclude_filter）。
## 用法：godot --path . res://tools/CaptureRunner.tscn -- --mode=game --level=level_03 --out=...png

var _mode: String = "menu"
var _level_id: String = "level_03"
var _out: String = "C:/Users/32485/AppData/Local/Temp/lws_capture.png"
var _action: String = "none"
var _frames_left: int = 90
var _width: int = 1280
var _height: int = 720
var _game: Node = null
var _menu: Node = null
var _done: bool = false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.substr(7)
		elif arg.begins_with("--level="):
			_level_id = arg.substr(8)
		elif arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg.begins_with("--action="):
			_action = arg.substr(9)
		elif arg.begins_with("--frames="):
			_frames_left = maxi(2, int(arg.substr(9)))
		elif arg.begins_with("--size="):
			var parts := arg.substr(7).split("x")
			if parts.size() == 2:
				_width = int(parts[0])
				_height = int(parts[1])
	DisplayServer.window_set_size(Vector2i(_width, _height))
	if _mode == "game":
		GameState.set_current_level(_level_id, "res://data/levels/%s.json" % _level_id)
		_game = load("res://scenes/GamePlay.tscn").instantiate()
		add_child(_game)
		print("CAPTURE game=", _level_id, " frames=", _frames_left)
	else:
		_menu = load("res://scenes/MainMenu.tscn").instantiate()
		add_child(_menu)
		print("CAPTURE menu frames=", _frames_left)


func _process(_delta: float) -> void:
	if _done:
		return
	_frames_left -= 1
	if _action != "none" and _action != "done" and _frames_left <= 0:
		print("ACTION begin")
		_apply_action()
		print("ACTION end")
		_action = "done"
		_frames_left = 90
		return
	if _frames_left > 0:
		return
	_done = true
	if DisplayServer.get_name() == "headless":
		print("HEADLESS report")
		_report()
		get_tree().quit()
		return
	print("CAPTURE await frame_post_draw")
	await RenderingServer.frame_post_draw
	print("CAPTURE resumed")
	var image: Image = get_viewport().get_texture().get_image()
	var error: int = image.save_png(_out)
	print("SHOT ", _out, " error=", error, " draw=", int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_report()
	get_tree().quit()


func _apply_action() -> void:
	if _menu != null and _action == "forge":
		_menu._forge.open({"path": "res://data/levels/level_01.json", "name": "引水入城"})
		return
	if _game == null:
		return
	match _action:
		"end":
			_game.hud.show_end(true, {"rice": 88, "deter": 5, "ships": 9, "culvert": 3, "wave": 4, "endless": false}, "")
		"pause":
			_game.hud.set_paused(true)
		"f3":
			_game._toggle_debug()
		"freeze":
			_game.paused = true
			_game.hud._clear_intro()
		"freeze_f3":
			_game.paused = true
			_game.hud._clear_intro()
			_game._toggle_debug()
		"ready":
			_game.network.academy.charge = 100.0
		"help":
			_game.hud._set_help_visible(true)
		"gate":
			_game.hud.show_end(false, {"rice": 12, "deter": 1, "ships": 2, "culvert": 0, "wave": 3, "endless": false}, "北门水压过载")


func _report() -> void:
	if _game == null:
		return
	print("BAKE static=", _game.level_loader._static_world_texture != null,
		" academy=", _game.level_loader.academy_view._static_texture != null if _game.level_loader.academy_view != null else false,
		" fields=", _game.level_loader.field_views.size(),
		" valves=", _game.level_loader.valve_views.size())
	var labels := _game.get_node_or_null("HUD/Root/NightWorldLabels")
	var modal := _game.get_node_or_null("Modals")
	var debug := _game.get_node_or_null("Debug/DebugOverlay")
	print("LAYERS ambient=", _game.get_node("AmbientFX").layer,
		" post=", _game.get_node("PostFX").layer,
		" hud=", _game.get_node("HUD").layer,
		" modal=", (modal as CanvasLayer).layer if modal is CanvasLayer else -1,
		" debug=", _game.get_node("Debug").layer)
	print("NODES labels=", labels != null, " modal_root=", _game.get_node_or_null("Modals/ModalRoot") != null, " debug=", debug != null)
	for gate_id in _game.network.gate_order:
		var gate_view = _game.level_loader.get_gate_view(gate_id)
		if gate_view != null:
			var gauge := gate_view.get_node_or_null("GateGauge") as CanvasItem
			print("GATE ", gate_id, " z=", gate_view.z_index, " gauge_z=", gauge.z_index if gauge != null else -1,
				" gauge_vis=", gauge.visible if gauge != null else false)
	if _game.network.academy != null:
		for valve_id in _game.network.valve_order:
			var valve = _game.network.get_valve(valve_id)
			if valve != null:
				print("DIST ", valve_id, " = ", "%.1f" % valve.position.distance_to(_game.network.academy.position))
