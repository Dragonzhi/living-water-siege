extends Node
## 开发期截图/验收辅助：不参与导出（tools/* 已在 export exclude_filter）。
## 用法：godot --path . res://tools/CaptureRunner.tscn -- --mode=game --level=level_03 --out=...png

var _mode: String = "menu"
var _level_id: String = "level_03"
var _out: String = "C:/Users/32485/AppData/Local/Temp/lws_capture.png"
var _action: String = "none"
var _frames_left: int = 90
var _delay_frames: int = 90
var _width: int = 1280
var _height: int = 720
var _theme: String = ""
var _game: Node = null
var _menu: Node = null
var _done: bool = false
var _perf_start_usec: int = 0
var _perf_start_frames: int = 0
var _test_boat: EnemyBoat = null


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
		elif arg.begins_with("--delay="):
			_delay_frames = maxi(2, int(arg.substr(8)))
		elif arg.begins_with("--size="):
			var parts := arg.substr(7).split("x")
			if parts.size() == 2:
				_width = int(parts[0])
				_height = int(parts[1])
		elif arg.begins_with("--theme="):
			_theme = arg.substr(8)
	DisplayServer.window_set_size(Vector2i(_width, _height))
	if _mode == "game":
		GameState.set_current_level(_level_id, "res://data/levels/%s.json" % _level_id)
		_game = load("res://scenes/GamePlay.tscn").instantiate()
		add_child(_game)
		print("CAPTURE game=", _level_id, " frames=", _frames_left)
	else:
		_menu = load("res://scenes/MainMenu.tscn").instantiate()
		add_child(_menu)
		if _theme == "night":
			_menu._on_theme_pressed(true)
		elif _theme == "day":
			_menu._on_theme_pressed(false)
		print("CAPTURE menu frames=", _frames_left, " theme=", _theme)


func _process(_delta: float) -> void:
	if _done:
		return
	if _action == "cycle_running" or _action == "focus_running":
		return
	_frames_left -= 1
	if _action != "none" and _action != "done" and _frames_left <= 0:
		print("ACTION begin")
		_apply_action()
		print("ACTION end")
		if _action == "cycle_running" or _action == "focus_running":
			return
		_action = "done"
		_frames_left = _delay_frames
		_perf_start_usec = Time.get_ticks_usec()
		_perf_start_frames = Engine.get_frames_drawn()
		if _menu != null:
			print("MENU_SIZE vp=", get_viewport().size, " menu=", _menu.size, " portrait=", _menu._portrait)
			print("MENU_STATE night=", _menu._night_mode,
				" post=", _menu.paper_post.get_night_mix(),
				" sandbox=", _menu._sandbox.get_night_mix(),
				" theme=", _menu._sandbox._loader.network.theme_mode,
				" baked=", _menu._sandbox._loader._static_world_texture != null,
				" fields=", _menu._sandbox._loader.field_views.size(),
				" valves=", _menu._sandbox._loader.valve_views.size(),
				" gates=", _menu._sandbox._loader.gate_views.size(),
				" nightfx=", _menu._sandbox._loader.get_night_layer() != null,
				" focus=", get_viewport().gui_get_focus_owner().name if get_viewport().gui_get_focus_owner() != null else "<none>")
		return
	if _frames_left > 0:
		return
	_done = true
	if DisplayServer.get_name() == "headless":
		print("HEADLESS report")
		_report()
		get_tree().quit()
		return
	if _menu != null:
		print("MENU_SIZE vp=", get_viewport().size, " menu=", _menu.size, " portrait=", _menu._portrait)
		var loader: LevelLoader = _menu._sandbox._loader
		var sample := Color(-1.0, -1.0, -1.0, -1.0)
		if loader._static_world_texture != null:
			var tex_image := loader._static_world_texture.get_image()
			if tex_image != null and not tex_image.is_empty():
				sample = tex_image.get_pixel(
					clampi(int(640.0 * 1.5), 0, tex_image.get_width() - 1),
					clampi(int(300.0 * 1.5), 0, tex_image.get_height() - 1)
				)
		var grad: TextureRect = _menu._gradient_rect
		print("MENU_GRADIENT rect=", grad.size if grad != null else Vector2.ZERO,
			" pos=", grad.position if grad != null else Vector2.ZERO,
			" vis=", grad.visible if grad != null else false,
			" tex=", grad.texture.get_size() if grad != null and grad.texture != null else Vector2.ZERO,
			" ui_root=", _menu._ui_root.size,
			" stage=", _menu._stage.size if _menu._stage != null else Vector2.ZERO,
			" safe=", [_menu._safe_margin.get_theme_constant("margin_left"),
				_menu._safe_margin.get_theme_constant("margin_top"),
				_menu._safe_margin.get_theme_constant("margin_right"),
				_menu._safe_margin.get_theme_constant("margin_bottom")] if _menu._safe_margin != null else [])
		print("MENU_FINAL night=", _menu._night_mode,
			" post=", _menu.paper_post.get_night_mix(),
			" theme=", loader.network.theme_mode,
			" baking=", loader._static_world_baking,
			" baked=", loader._static_world_texture != null,
			" sample=", sample,
			" nightfx=", loader.get_night_layer() != null,
			" screen_stack=", _menu._screen_stack.size(),
			" focus=", get_viewport().gui_get_focus_owner().name if get_viewport().gui_get_focus_owner() != null else "<none>",
			" gauges_vis=", loader.field_views.values().map(func(v): return v._gauge_rect.visible if v._gauge_rect != null else false))
	if _game != null:
		if _game.network != null:
			print("SURGE_TEST boats=", _game._boats.size(), " sunk=", _game.network.stats.get("ships_sunk", 0))
			var report_boat: EnemyBoat = _test_boat if _test_boat != null and is_instance_valid(_test_boat) else (_game._boats.back() if not _game._boats.is_empty() else null)
			if report_boat != null:
				var report_dist: float = (report_boat.position - report_boat.gate.position).dot(report_boat.gate.facing) if report_boat.gate != null else -1.0
				print("BOAT_ENTRY alpha=", snappedf(report_boat.entry_alpha, 0.001),
					" dist=", snappedf(report_dist, 0.1),
					" edge=", snappedf(report_boat.entry_edge_distance, 0.1),
					" fade=", snappedf(report_boat.entry_fade_distance, 0.1),
					" lane=", snappedf(report_boat.lane, 0.1),
					" speed=", snappedf(report_boat.speed, 0.1),
					" target_s=", snappedf(report_boat.target_travel_time, 0.01),
					" eta=", snappedf(report_dist / maxf(1.0, report_boat.speed), 0.01))
		print("CURSOR world=", _game._cursor_world, " touch=", _game._cursor_touch_mode,
			" alpha=", _game._cursor_alpha, " strength=", _game._weather.get_cursor_strength() if _game._weather != null else -1.0,
			" glow=", _game._weather.get_cursor_glow_alpha() if _game._weather != null else -1.0,
			" mouse=", get_viewport().get_mouse_position())
		if _game._weather != null and _game._weather.sea_fog != null:
			var sf: SeaFogOverlay = _game._weather.sea_fog
			print("SHOTFOG density=", sf._density,
				" size=", sf.size, " pos=", sf.position,
				" center=", sf._material.get_shader_parameter("clear_center_px"),
				" half=", sf._material.get_shader_parameter("clear_half_size_px"),
				" vp=", sf._material.get_shader_parameter("viewport_size"),
				" cursor=", sf._material.get_shader_parameter("cursor_px"),
				" cursor_a=", sf._material.get_shader_parameter("cursor_active"),
				" clearers=", sf._material.get_shader_parameter("clearer_count"),
				" corridors=", sf._material.get_shader_parameter("corridor_count"),
				" corridor_r=", sf._material.get_shader_parameter("corridor_radius"))
	var perf_frames: int = Engine.get_frames_drawn() - _perf_start_frames
	var perf_usec: int = Time.get_ticks_usec() - _perf_start_usec
	var avg_fps: float = float(perf_frames) * 1000000.0 / maxf(1.0, float(perf_usec))
	print("PERF avg_fps=", snappedf(avg_fps, 0.1), " frames=", perf_frames, " ms_per_frame=", snappedf(float(perf_usec) / 1000.0 / maxf(1.0, float(perf_frames)), 0.01))
	print("CAPTURE await frame_post_draw")
	await RenderingServer.frame_post_draw
	print("CAPTURE resumed")
	var image: Image = get_viewport().get_texture().get_image()
	var error: int = image.save_png(_out)
	print("SHOT ", _out, " error=", error, " draw=", int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		" fps=", snappedf(avg_fps, 0.1))
	_report()
	get_tree().quit()


func _apply_action() -> void:
	if _menu != null:
		match _action:
			"night":
				_menu._on_theme_pressed(true)
			"day":
				_menu._on_theme_pressed(false)
			"chapters":
				_menu._on_chapter_pressed()
			"endless":
				_menu._on_endless_pressed()
			"endless_rules":
				_menu._on_endless_preview_pressed()
			"workshop":
				_menu._on_workshop_pressed()
			"keys":
				_menu._on_keys_pressed()
			"lore":
				_menu._on_lore_pressed()
			"cycle":
				# 连续昼夜切换压力测试：检查单沙盘节点数量、夜灯层与烘焙是否每轮复位。
				_action = "cycle_running"
				_run_theme_cycle()
				return
			"focus_audit":
				_action = "focus_running"
				_run_focus_audit()
				return
			"hover_entry":
				if _menu._entry_buttons.size() > 2:
					_menu._on_entry_hover(_menu._entry_buttons[2], true)
			"focus_entry":
				if _menu._entry_buttons.size() > 2:
					_menu._entry_buttons[2].grab_focus()
			"focus_theme":
				_menu._focus_by_id("theme_toggle")
			"quit_game":
				if _menu._quit_button != null:
					_menu._quit_button.pressed.emit()
		return
	if _game == null:
		return
	match _action:
		"end":
			_game.hud.show_end(true, {"rice": 88, "deter": 5, "ships": 9, "culvert": 3, "wave": 4, "endless": false}, "")
		"pause":
			_game.hud.set_paused(true)
		"help":
			_game.hud._set_help_visible(true)
		"f3":
			_game._toggle_debug()
		"freeze":
			_game.paused = true
			_game.hud._clear_intro()
		"swap_orientation":
			# 验收：运行中横竖屏互换，检查河长、相机边界与既有敌船回流。
			_game._on_spawn_requested(&"skiff", &"gate_east", false)
			var vp_size: Vector2 = get_viewport().get_visible_rect().size
			if vp_size.y > vp_size.x:
				DisplayServer.window_set_size(Vector2i(1280, 720))
			else:
				DisplayServer.window_set_size(Vector2i(720, 1280))
			_game.hud._clear_intro()
		"freeze_f3":
			_game.paused = true
			_game.hud._clear_intro()
			_game._toggle_debug()
		"ready":
			_game.network.academy.charge = 100.0
		"academy_hover":
			_game.network.academy.charge = 68.0
			_game.level_loader.update_hover(_game.network.academy.position)
			_game.hud._clear_intro()
		"academy_ready":
			_game.network.academy.charge = 100.0
			_game.level_loader.update_hover(_game.network.academy.position)
			_game.hud._clear_intro()
		"fog":
			# 验收用：强制拉满海雾，便于截图检查 Shader 挖洞与敌船显隐。
			if _game._weather != null:
				_game._weather._sea_active = true
				_game._weather._sea_visual = 1.0
				_game._weather._sea_timer = 22.0
				_game.network.set_sea_fog(true, 0.6)
				if _game._weather.sea_fog != null:
					_game._weather.sea_fog.set_density(_game._weather._sea_density)
					var sf: SeaFogOverlay = _game._weather.sea_fog
					print("SEAFOG density=", sf._density,
						" sea=", _game._weather._sea_density,
						" visual=", _game._weather._sea_visual,
						" clear=", sf._clear_rect,
						" mat_density=", sf._material.get_shader_parameter("fog_density"),
						" center=", sf._material.get_shader_parameter("clear_center_px"),
						" half=", sf._material.get_shader_parameter("clear_half_size_px"),
						" vp=", sf._material.get_shader_parameter("viewport_size"))
			_game._cursor_touch_mode = true
			_game._cursor_linger = 99.0
			_game._cursor_world = Vector2(300.0, 360.0)
			_game._cursor_target = _game._cursor_world
			_game._cursor_alpha = 1.0
			_game._cursor_initialized = true
			_game.hud._clear_intro()
		"fog_surge":
			# 验收用：海雾中从东门放一道三级狂澜，检查破雾通道。
			_force_sea_fog()
			if _game._weather != null:
				_game._weather._cursor_strength = 0.0
			_game._cursor_touch_mode = false
			_game._cursor_alpha = 0.0
			_game._on_surge_requested(&"gate_east", 1.0, 3, 100.0)
			_game.hud._clear_intro()
		"fog_warning":
			# 验收用：海雾中强制望楼进入号角预警，检查朱砂倒计时穿雾。
			_force_sea_fog()
			if _game.watchtower != null:
				_game.watchtower.phase = WatchtowerScout.PHASE_WARNING
				_game.watchtower.timer = 2.5
				_game.watchtower._time = 0.0
				_game.watchtower.queue_redraw()
			_game.hud._clear_intro()
		"fog_night":
			# 验收用：白天场景强制 night_mix=1，检查三层纸雕的深靛青灰夜阶。
			_force_sea_fog()
			if _game._weather != null and _game._weather.sea_fog != null:
				_game._weather.sea_fog.set_night_mix(1.0)
			_game.hud._clear_intro()
		"cursor":
			# 验收用：把触屏提灯定格在书院西侧河道，检查雾幕挖洞。
			_game._cursor_touch_mode = true
			_game._cursor_linger = 99.0
			_game._cursor_world = Vector2(300.0, 360.0)
			_game._cursor_target = _game._cursor_world
			_game._cursor_alpha = 1.0
			_game._cursor_initialized = true
			_game.hud._clear_intro()
		"fog_boat":
			# 验收用：海雾中放两艘静止敌船，一艘在提灯外、一艘在提灯内。
			if _game._weather != null:
				_game._weather._sea_active = true
				_game._weather._sea_visual = 1.0
				_game.network.set_sea_fog(true, 0.6)
				if _game._weather.sea_fog != null:
					_game._weather.sea_fog.set_density(_game._weather._sea_density)
			_game._cursor_touch_mode = true
			_game._cursor_linger = 99.0
			_game._cursor_world = Vector2(300.0, 340.0)
			_game._cursor_target = _game._cursor_world
			_game._cursor_alpha = 1.0
			_game._cursor_initialized = true
			_game._on_spawn_requested(&"skiff", &"gate_east", false)
			var dark_boat: EnemyBoat = _game._boats.back()
			dark_boat.position = Vector2(1250.0, 350.0)
			dark_boat.speed = 0.0
			dark_boat.entry_edge_distance = 0.0
			dark_boat.entry_alpha = 1.0
			_game._on_spawn_requested(&"ram", &"gate_west", false)
			var lit_boat: EnemyBoat = _game._boats.back()
			lit_boat.position = Vector2(250.0, 340.0)
			lit_boat.speed = 0.0
			lit_boat.entry_edge_distance = 0.0
			lit_boat.entry_alpha = 1.0
			_game.hud._clear_intro()
		"surge_limit":
			# 验收：东河五艘静止快艇排成一线，三级狂澜最多穿破 4 艘。
			_game.hud._clear_intro()
			var limit_gate = _game.network.get_gate(&"gate_east")
			for i in range(5):
				_game._on_spawn_requested(&"skiff", &"gate_east", false)
				var b: EnemyBoat = _game._boats.back()
				b.speed = 0.0
				b.entry_edge_distance = 0.0
				b.entry_alpha = 1.0
				b.position = limit_gate.position + limit_gate.facing * (90.0 + float(i) * 32.0)
			_game._on_surge_requested(&"gate_east", 1.0, 3, 100.0)
		"river_entry_all":
			# 验收：四门各放一艘快艇，停在各自固定河道淡出区中点，检查不出河。
			_game.hud._clear_intro()
			for gate_id in [&"gate_north", &"gate_east", &"gate_south", &"gate_west"]:
				var g = _game.network.get_gate(gate_id)
				if g == null or not g.enabled:
					continue
				_game._on_spawn_requested(&"skiff", gate_id, false)
				var b: EnemyBoat = _game._boats.back()
				var spawn: float = _game.level_loader.get_river_end_distance(g)
				var edge: float = _game.level_loader.get_river_fade_start_distance(g)
				var perp := Vector2(-g.facing.y, g.facing.x)
				b.speed = 0.0
				b.position = g.position + g.facing * (edge + (spawn - edge) * 0.5) + perp * b.lane
				var lateral: float = absf((b.position - g.position).dot(perp))
				print("RIVERALL ", gate_id, " lane=", snappedf(lateral, 0.1),
					" limit=", snappedf(LevelLoader.RIVER_HALF_WIDTH - b.width * 0.5 - 3.0, 0.1),
					" dist=", snappedf((b.position - g.position).dot(g.facing), 0.1))
		"river_entry":
			# 验收：固定河道淡出区中点放一艘快艇，检查渐显与河道内位置。
			_game.hud._clear_intro()
			_game._on_spawn_requested(&"skiff", &"gate_east", false)
			var entry_gate = _game.network.get_gate(&"gate_east")
			var entry_boat: EnemyBoat = _game._boats.back()
			var spawn_d: float = _game.level_loader.get_river_end_distance(entry_gate)
			var edge_d: float = _game.level_loader.get_river_fade_start_distance(entry_gate)
			var lateral := Vector2(-entry_gate.facing.y, entry_gate.facing.x)
			entry_boat.speed = 0.0
			entry_boat.position = entry_gate.position + entry_gate.facing * (edge_d + (spawn_d - edge_d) * 0.5) + lateral * entry_boat.lane
			_test_boat = entry_boat
			print("RIVERENTRY gate=", entry_boat.gate_id, " spawn=", spawn_d, " edge=", edge_d,
				" lane=", entry_boat.lane, " pos=", entry_boat.position,
				" alpha=", entry_boat.entry_alpha, " visible=", entry_boat.visible)
		"travel_report":
			# 验收：同一河道下四种船型的基准抵门时间与运行时像素速度。
			_game.hud._clear_intro()
			var travel_gate = _game.network.get_gate(&"gate_east")
			for type in [&"skiff", &"ram", &"heavy", &"fire"]:
				_game._on_spawn_requested(type, &"gate_east", false)
				var tb: EnemyBoat = _game._boats.back()
				var tdist: float = (tb.position - travel_gate.position).dot(travel_gate.facing)
				print("TRAVEL ", type, " base=", snappedf(GameConfig.enemy_travel_time(type, false), 0.01),
					" target=", snappedf(tb.target_travel_time, 0.01),
					" speed=", snappedf(tb.speed, 0.1),
					" dist=", snappedf(tdist, 0.1),
					" eta=", snappedf(tdist / maxf(1.0, tb.speed), 0.01))
			_game._on_spawn_requested(&"skiff", &"gate_east", true)
			var rb: EnemyBoat = _game._boats.back()
			var rdist: float = (rb.position - travel_gate.position).dot(travel_gate.facing)
			print("TRAVEL raid base=", snappedf(GameConfig.enemy_travel_time(&"skiff", true), 0.01),
				" target=", snappedf(rb.target_travel_time, 0.01),
				" speed=", snappedf(rb.speed, 0.1),
				" dist=", snappedf(rdist, 0.1),
				" eta=", snappedf(rdist / maxf(1.0, rb.speed), 0.01))
		"terrain_cache":
			# 验收：定版写意地形已替换程序烘焙，只剩一张静态纹理与 1 个 Sprite2D。
			var loader: LevelLoader = _game.level_loader
			var tex: Texture2D = loader._terrain_sprite.texture if loader._terrain_sprite != null else null
			var size := tex.get_size() if tex != null else Vector2.ZERO
			print("TERRAIN_SVG ready=", loader.terrain_ready,
				" tex=", size,
				" scale=", snappedf(loader._terrain_scale, 0.001),
				" offset=", loader._terrain_offset,
				" modulate=", loader._terrain_sprite.modulate if loader._terrain_sprite != null else Color.TRANSPARENT)
			_game.hud._clear_intro()
		"night_boat":
			# 验收用：中元夜雾中放两艘静止敌船，一艘在提灯内、一艘在灯外。
			_game._cursor_touch_mode = true
			_game._cursor_linger = 99.0
			_game._cursor_world = Vector2(300.0, 340.0)
			_game._cursor_target = _game._cursor_world
			_game._cursor_alpha = 1.0
			_game._cursor_initialized = true
			_game._on_spawn_requested(&"skiff", &"gate_east", false)
			var dark_boat: EnemyBoat = _game._boats.back()
			dark_boat.position = Vector2(1250.0, 350.0)
			dark_boat.speed = 0.0
			dark_boat.entry_edge_distance = 0.0
			dark_boat.entry_alpha = 1.0
			_game._on_spawn_requested(&"ram", &"gate_west", false)
			var lit_boat: EnemyBoat = _game._boats.back()
			lit_boat.position = Vector2(250.0, 340.0)
			lit_boat.speed = 0.0
			lit_boat.entry_edge_distance = 0.0
			lit_boat.entry_alpha = 1.0
			_game.hud._clear_intro()
		"help":
			_game.hud._set_help_visible(true)
		"gate":
			_game.hud.show_end(false, {"rice": 12, "deter": 1, "ships": 2, "culvert": 0, "wave": 3, "endless": false}, "北门水压过载")


func _run_theme_cycle() -> void:
	var loader: LevelLoader = _menu._sandbox._loader
	for i in range(3):
		_menu._on_theme_pressed(true)
		await get_tree().create_timer(0.55).timeout
		print("CYCLE night", i, " fields=", loader.field_views.size(),
			" valves=", loader.valve_views.size(),
			" gates=", loader.gate_views.size(),
			" nightfx=", loader.get_night_layer() != null,
			" baked=", loader._static_world_texture != null)
		_menu._on_theme_pressed(false)
		await get_tree().create_timer(0.55).timeout
		print("CYCLE day", i, " fields=", loader.field_views.size(),
			" valves=", loader.valve_views.size(),
			" gates=", loader.gate_views.size(),
			" nightfx=", loader.get_night_layer() != null,
			" baked=", loader._static_world_texture != null)
	print("CYCLE done")
	_action = "done"
	_frames_left = _delay_frames


func _run_focus_audit() -> void:
	var viewport := get_viewport()
	var fails: Array[String] = []
	_menu._focus_by_id("entry_0")
	await get_tree().process_frame
	await get_tree().process_frame
	for i in range(6):
		_check_focus(viewport.gui_get_focus_owner(), _menu._stage, "main-down-%d" % i, fails)
		await _press_action(&"ui_down")
	for i in range(2):
		await _press_action(&"ui_up")
		_check_focus(viewport.gui_get_focus_owner(), _menu._stage, "main-up-%d" % i, fails)
	# 第一入口向上应进入右上工具区，向下应回到第一入口。
	_menu._focus_by_id("entry_0")
	await get_tree().process_frame
	await _press_action(&"ui_up")
	var top_owner := viewport.gui_get_focus_owner()
	if top_owner == null or not String(top_owner.get_meta("focus_id", "")).begins_with("theme_"):
		fails.append("entry_0 up did not reach theme toggle: %s" % (top_owner.name if top_owner != null else "<none>"))
	await _press_action(&"ui_down")
	var back_owner := viewport.gui_get_focus_owner()
	if back_owner == null or String(back_owner.get_meta("focus_id", "")) != "entry_0":
		fails.append("theme down did not return to entry_0: %s" % (back_owner.name if back_owner != null else "<none>"))
	# 圆形主题键：Enter 应翻转昼夜、更新提示与图标，并把焦点留在自身。
	var before_night: bool = bool(_menu._night_mode)
	_menu._focus_by_id("theme_toggle")
	await get_tree().process_frame
	await _press_action(&"ui_accept")
	await get_tree().process_frame
	await get_tree().process_frame
	if _menu._night_mode == before_night:
		fails.append("theme_toggle: Enter did not flip day/night")
	var theme_owner := viewport.gui_get_focus_owner()
	if theme_owner == null or String(theme_owner.get_meta("focus_id", "")) != "theme_toggle":
		fails.append("theme_toggle: focus lost after switch")
	var expected_tip := "切换：昼 · 宣纸" if _menu._night_mode else "切换：夜 · 中元"
	if _menu._theme_button == null:
		fails.append("theme_toggle: button null after switch")
	elif String(_menu._theme_button.tooltip_text) != expected_tip:
		fails.append("theme_toggle: tooltip %s != %s" % [_menu._theme_button.tooltip_text, expected_tip])
	# 恢复原主题，避免影响后续弹窗检查的配色基线。
	_menu._on_theme_pressed(before_night)
	await get_tree().process_frame
	await get_tree().process_frame
	# 主题键与音量键左右闭环。
	_menu._focus_by_id("theme_toggle")
	await get_tree().process_frame
	await _press_action(&"ui_right")
	var mute_owner := viewport.gui_get_focus_owner()
	if mute_owner == null or String(mute_owner.get_meta("focus_id", "")) != "mute":
		fails.append("theme_toggle: right did not reach mute")
	await _press_action(&"ui_left")
	var theme_back := viewport.gui_get_focus_owner()
	if theme_back == null or String(theme_back.get_meta("focus_id", "")) != "theme_toggle":
		fails.append("theme_toggle: left did not return from mute")
	# 末项向下进入工具链接，工具链接左右闭环并可回到末项。
	_menu._focus_by_id("entry_2")
	await get_tree().process_frame
	await _press_action(&"ui_down")
	var util_owner := viewport.gui_get_focus_owner()
	if util_owner == null or not String(util_owner.get_meta("focus_id", "")).begins_with("util_"):
		fails.append("entry_2 down did not reach utility row: %s" % (util_owner.name if util_owner != null else "<none>"))
	for i in range(4):
		await _press_action(&"ui_right")
		_check_focus(viewport.gui_get_focus_owner(), _menu._stage, "utility-right-%d" % i, fails)
	await _press_action(&"ui_up")
	var util_up := viewport.gui_get_focus_owner()
	if util_up == null or String(util_up.get_meta("focus_id", "")) != "entry_2":
		fails.append("utility up did not return to entry_2: %s" % (util_up.name if util_up != null else "<none>"))
	for key in ["chapters", "endless", "workshop", "keys", "lore"]:
		_menu._open_modal(key)
		await get_tree().process_frame
		await get_tree().process_frame
		var backdrop := _menu._modals[key]["backdrop"] as Control
		_check_focus(viewport.gui_get_focus_owner(), backdrop, "%s-open" % key, fails)
		if _menu._stage.focus_behavior_recursive != Control.FOCUS_BEHAVIOR_DISABLED:
			fails.append("%s: stage focus behavior not disabled" % key)
		if _menu._stage.mouse_behavior_recursive != Control.MOUSE_BEHAVIOR_DISABLED:
			fails.append("%s: stage mouse behavior not disabled" % key)
		for i in range(4):
			await _press_action(&"ui_down")
			_check_focus(viewport.gui_get_focus_owner(), backdrop, "%s-down-%d" % [key, i], fails)
		for button in _collect_buttons(backdrop):
			if button.visible and button.focus_mode == Control.FOCUS_NONE:
				fails.append("%s: button %s has FOCUS_NONE" % [key, button.name])
			if button.visible and button.get_theme_stylebox("focus") == null:
				fails.append("%s: button %s has no focus stylebox" % [key, button.name])
		await _press_action(&"ui_cancel")
		await get_tree().process_frame
		await get_tree().process_frame
		if _menu._screen_stack.size() != 1:
			fails.append("%s: screen stack size %d after Esc" % [key, _menu._screen_stack.size()])
		var after := viewport.gui_get_focus_owner()
		if after == null:
			fails.append("%s: no focus after close" % key)
		elif not _is_descendant(after, _menu._stage):
			fails.append("%s: focus did not return to stage" % key)
	_menu._focus_by_id("util_keys")
	await get_tree().process_frame
	await _press_action(&"ui_accept")
	await get_tree().process_frame
	await get_tree().process_frame
	var keys_opened := false
	for modal_key in _menu._modals.keys():
		var modal_backdrop := _menu._modals[modal_key]["backdrop"] as Control
		if modal_backdrop.visible:
			keys_opened = modal_key == "keys"
	if not keys_opened:
		fails.append("util_keys: Enter did not open keys modal")
	await _press_action(&"ui_cancel")
	await get_tree().process_frame
	await get_tree().process_frame
	if _menu._screen_stack.size() != 1:
		fails.append("util_keys: Esc did not close modal")
	# 桌面端正常退出入口：存在且可聚焦；不在审计中真正触发 quit。
	if _menu._quit_button == null:
		fails.append("quit_game: desktop quit button missing")
	else:
		_menu._focus_by_id("quit_game")
		await get_tree().process_frame
		var quit_owner := viewport.gui_get_focus_owner()
		if quit_owner == null or String(quit_owner.get_meta("focus_id", "")) != "quit_game":
			fails.append("quit_game: button not focusable")
	print("FOCUS_AUDIT result=", "PASS" if fails.is_empty() else "FAIL",
		" fails=", fails.size(), " details=", fails)
	_action = "done"
	_frames_left = _delay_frames


func _check_focus(owner: Control, root: Control, label: String, fails: Array[String]) -> void:
	if owner == null:
		fails.append("%s: focus owner is null" % label)
		return
	if root != null and not _is_descendant(owner, root):
		fails.append("%s: focus escaped to %s" % [label, owner.name])


func _is_descendant(node: Node, ancestor: Node) -> bool:
	var current := node
	while current != null:
		if current == ancestor:
			return true
		current = current.get_parent()
	return false


func _collect_buttons(root: Node) -> Array[Button]:
	var result: Array[Button] = []
	if root is Button:
		result.append(root as Button)
	for child in root.get_children():
		result.append_array(_collect_buttons(child))
	return result


func _press_action(action: StringName) -> void:
	var press := InputEventAction.new()
	press.action = action
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	await get_tree().process_frame
	var release := InputEventAction.new()
	release.action = action
	release.pressed = false
	Input.parse_input_event(release)
	await get_tree().process_frame


func _report() -> void:
	if _game == null:
		return
	print("BAKE static=", _game.level_loader._static_world_texture != null,
		" terrain=", _game.level_loader.terrain_ready,
		" terrain_tex=", _game.level_loader._terrain_sprite.texture.get_size() if _game.level_loader._terrain_sprite != null and _game.level_loader._terrain_sprite.texture != null else Vector2.ZERO,
		" terrain_scale=", snappedf(_game.level_loader._terrain_scale, 0.001),
		" academy=", _game.level_loader.academy_view._static_texture != null if _game.level_loader.academy_view != null else false,
		" fields=", _game.level_loader.field_views.size(),
		" valves=", _game.level_loader.valve_views.size())
	if _game._weather != null and _game._weather.night != null:
		for light in _game._weather.night.get_light_sources():
			print("LIGHT ", light.get("pos"), " r=", light.get("radius"))
	if _game._weather != null and _game._weather.light_bloom != null:
		print("BLOOM lights=", _game._weather.light_bloom._lights.size(),
			" cursor=", _game._weather.light_bloom._lights.back() if not _game._weather.light_bloom._lights.is_empty() else {})
	var labels := _game.get_node_or_null("HUD/Root/NightWorldLabels")
	var modal := _game.get_node_or_null("Modals")
	var debug := _game.get_node_or_null("Debug/DebugOverlay")
	print("LAYERS ambient=", _game.get_node("AmbientFX").layer,
		" post=", _game.get_node("PostFX").layer,
		" hud=", _game.get_node("HUD").layer,
		" modal=", (modal as CanvasLayer).layer if modal is CanvasLayer else -1,
		" debug=", _game.get_node("Debug").layer)
	print("NODES labels=", labels != null, " modal_root=", _game.get_node_or_null("Modals/ModalRoot") != null, " debug=", debug != null)
	if _game.network != null:
		print("TUNING fill_rate=", snappedf(_game.network.pressure_fill_rate, 0.1),
			" tier3_hits=", GameConfig.surge_max_pierce()[2])
		for gate_id in _game.network.gate_order:
			var edge_gate = _game.network.get_gate(gate_id)
			if edge_gate != null and edge_gate.enabled:
				var edge_px: float = _game._visible_edge_distance_for_gate(edge_gate)
				print("EDGE ", gate_id, " fade_start=", snappedf(edge_px, 0.1),
					" spawn=", snappedf(_game.level_loader.get_river_end_distance(edge_gate), 0.1),
					" river_len=", snappedf(_game.level_loader.get_river_length_for_direction(edge_gate.facing), 0.1),
					" portrait=", _game.level_loader.is_portrait_layout(),
					" zoom=", snappedf(_game.camera.zoom.x, 0.001), " cam=", _game.camera.position,
					" vp=", _game.get_viewport().get_visible_rect().size,
					" bounds=", _game.level_loader.get_playfield_bounds())
				print("SURGE_RANGE ", gate_id,
					" t1=", snappedf(_game.level_loader.get_river_surge_distance(edge_gate, 1), 0.1),
					" t2=", snappedf(_game.level_loader.get_river_surge_distance(edge_gate, 2), 0.1),
					" t3=", snappedf(_game.level_loader.get_river_surge_distance(edge_gate, 3), 0.1))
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


func _force_sea_fog() -> void:
	if _game == null or _game._weather == null:
		return
	_game._weather._sea_active = true
	_game._weather._sea_visual = 1.0
	_game._weather._sea_timer = 22.0
	_game.network.set_sea_fog(true, 0.6)
	if _game._weather.sea_fog != null:
		_game._weather.sea_fog.set_density(_game._weather._sea_density)
