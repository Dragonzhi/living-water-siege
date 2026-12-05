extends Node2D
## 游戏主控：
## 关卡载入 + 水网模拟 + 敌船波次 + 望楼窥望 + 潮汐 + 火矢 + 夜守环境 + 胜负结算。

const MENU_SCENE := "res://scenes/MainMenu.tscn"
const GAMEPLAY_SCENE := "res://scenes/GamePlay.tscn"

enum RunMode { PLAYING, VICTORY_CINEMATIC, VICTORY, DEFEAT }

## 关卡难度速度系数：1.0 为基准，数值越大敌船越快。
## 只做温和递进，后期压力主要来自火船、夜雾与海雾机制组合。
const LEVEL_BOAT_SPEED_FACTOR := {
	&"level_01": 0.96,
	&"level_02": 0.98,
	&"level_03": 1.0,
	&"level_04": 1.0,
	&"level_05": 1.0,
	&"level_06": 1.02,
	&"endless": 1.0,
}

@onready var level_loader: LevelLoader = $LevelLoader
@onready var camera: JuiceCamera = $Camera2D
@onready var hud: HudController = $HUD/Root
@onready var debug_overlay: DebugOverlay = $Debug/DebugOverlay
@onready var fx: BattleFX = $FX
@onready var wave_controller: WaveController = $WaveController
@onready var scout_beam: ScoutBeamOverlay = $AmbientFX/ScoutBeam
@onready var paper_post: XuanPaperPost = $PostFX/PaperPost

var network: WaterNetwork = null
var watchtower: WatchtowerScout = null
var mode: RunMode = RunMode.PLAYING
var elapsed: float = 0.0
var paused: bool = false
var morale: float = 100.0
var wave_number: int = 1
var endless: bool = false
var level_path: String = ""
var is_portrait: bool = false

var _boats: Array[EnemyBoat] = []
var _surges: Array[WaterSurge] = []
var _arrows: Array[FireArrow] = []
var _lantern_night: LanternNight = null
var _boat_warning: BoatWarningOverlay = null
var _weather: WeatherFX = null
var _culvert_toast_cooldown: float = 0.0
var _fog_toast_cooldown: float = 0.0
var _cursor_world: Vector2 = Vector2.ZERO
var _cursor_target: Vector2 = Vector2.ZERO
var _cursor_alpha: float = 0.0
var _cursor_linger: float = 0.0
var _cursor_touch_mode: bool = false
var _cursor_initialized: bool = false
var _victory_timer: float = 0.0
var _tide_moat_offset: float = 0.0
var _first_spawn_seen: bool = false
var _heavy_warned: bool = false
var _skill_ready_notified: bool = false
var _introduced_boat_types: Dictionary = {}
var _low_gate_warned: Dictionary = {}
var _audio_unlocked: bool = false
var _sea_fog_active: bool = false
var _blessing_toast_cooldown: float = 0.0
var _morale_break_cooldown: float = 0.0
var _next_level_id: String = ""
var _next_level_path: String = ""
var _next_level_label: String = ""
var _scene_change_pending: bool = false
var _help_pause: bool = false


func _ready() -> void:
	Engine.time_scale = 1.0
	hud.pause_requested.connect(_toggle_pause)
	hud.restart_requested.connect(restart_level)
	hud.next_level_requested.connect(_on_next_level_requested)
	hud.menu_requested.connect(_on_menu_requested)
	hud.skill_requested.connect(_cast_academy_order)
	hud.help_toggled.connect(_on_help_toggled)
	hud.gate_requested.connect(_on_touch_gate_requested)
	hud.valve_requested.connect(_on_touch_valve_requested)

	var selection := GameState.take_pending_level()
	level_path = str(selection.get("path", ""))
	if level_path == "" or not FileAccess.file_exists(level_path):
		level_path = GameState.current_level_path
	if level_path == "" or not FileAccess.file_exists(level_path):
		level_path = LevelCatalog.path_for(GameState.current_level_id)

	if not level_loader.load_level(level_path):
		hud.show_toast("误", "关卡载入失败", "请查看调试面板或编辑器输出", true)
		return
	network = level_loader.network
	watchtower = level_loader.watchtower_view
	_lantern_night = level_loader.get_night_layer()
	endless = network.is_endless() or bool(selection.get("endless", false))
	morale = network.morale_max
	debug_overlay.bind(self, network)

	camera.configure_bounds(level_loader.get_playfield_bounds(), 58.0, 28.0, 10.0, 0.0)
	_update_layout_mode(true)
	get_viewport().size_changed.connect(_update_layout_mode)
	_boat_warning = BoatWarningOverlay.new()
	_boat_warning.name = "BoatWarnings"
	add_child(_boat_warning)
	_boat_warning.setup(level_loader.get_playfield_bounds(), network.fort_center)

	hud.set_night_mode(network.theme_mode == &"lantern_night")
	AudioManager.set_music_mood(_base_music_mood())
	hud.set_level_info(network.chapter, network.level_name, network.objective, endless)
	hud.set_control_hints(network)
	hud.set_watchtower(watchtower)
	GameState.set_current_level(String(network.level_id), level_path)

	var next_id := "" if endless else GameState.next_level_id(String(network.level_id))
	if next_id != "":
		_next_level_id = next_id
		_next_level_path = LevelCatalog.path_for(next_id)
		_next_level_label = "进入无尽守望" if LevelCatalog.is_endless(next_id) else "下一关"
	hud.configure_end_actions(_next_level_path != "", _next_level_label)

	network.culvert_started.connect(_on_culvert_started)
	network.culvert_arrived.connect(_on_culvert_arrived)
	network.field_state_changed.connect(_on_field_state_changed)
	network.field_ignited.connect(_on_field_ignited)
	network.rice_milestone.connect(_on_rice_milestone)
	network.surge_requested.connect(_on_surge_requested)
	network.gate_destroyed.connect(_on_gate_destroyed)
	network.academy_charge_pulse.connect(_on_academy_charge_pulse)

	if watchtower != null:
		watchtower.warning_started.connect(_on_watch_warning)
		watchtower.sweep_started.connect(_on_watch_sweep_started)
		watchtower.field_inspected.connect(_on_field_inspected)
		watchtower.sweep_finished.connect(_on_sweep_finished)
		watchtower.set_enemy_morale(morale)
		watchtower.bind_beam_overlay(scout_beam)
	if _lantern_night != null:
		_lantern_night.blessing_triggered.connect(_on_lantern_blessing)
	paper_post.set_night_mix(_night_mix_for_theme(network.theme_mode))
	_build_weather()

	wave_controller.setup(network, level_loader.level_data)
	wave_controller.spawn_requested.connect(_on_spawn_requested)
	wave_controller.tide_changed.connect(_on_tide_changed)
	wave_controller.tide_warning.connect(_on_tide_warning)
	wave_controller.wave_changed.connect(_on_wave_changed)

	var initial_tide := wave_controller.get_tide_snapshot()
	_tide_moat_offset = float(initial_tide.get("moat_offset", 0.0))
	hud.update_tide(initial_tide)
	level_loader.set_tide_visual(
		_tide_moat_offset,
		StringName(str(initial_tide.get("id", ""))),
		bool(initial_tide.get("enabled", false))
	)

	hud.update_runtime(network, elapsed, morale, wave_number)
	if not hud.is_tutorial_reading():
		hud.show_intro_title(network.chapter, network.level_name, endless)


func _update_layout_mode(force: bool = false) -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	if viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		return
	var portrait: bool = viewport_size.y > viewport_size.x * 1.05
	if not force and portrait == is_portrait:
		return
	is_portrait = portrait
	if hud != null:
		hud.set_portrait(portrait)
	if camera != null:
		camera.set_portrait(portrait)
	var layout_changed: bool = false
	if level_loader != null:
		layout_changed = level_loader.set_orientation(portrait)
		var hit_scale: float = 1.7 if (portrait or DisplayServer.is_touchscreen_available()) else 1.6
		level_loader.set_touch_hit_scale(hit_scale)
	if layout_changed:
		if camera != null:
			camera.configure_bounds(level_loader.get_playfield_bounds(), 58.0, 28.0, 10.0, 0.0)
		if _boat_warning != null:
			_boat_warning.setup(level_loader.get_playfield_bounds(), network.fort_center if network != null else Vector2.ZERO)
		_reflow_boats_for_river_change()
	if camera != null and level_loader != null:
		# 竖屏取景只认城池中心与「堡体 + 两翼有效河道」，不再被东北望楼撑大包围盒。
		camera.configure_portrait_focus(
			level_loader.get_fort_center(),
			level_loader.get_portrait_camera_span()
		)


func _process(delta: float) -> void:
	if network == null or _scene_change_pending or hud.is_tutorial_reading():
		return

	if mode == RunMode.PLAYING and not paused:
		network.step(delta)
		if hud.is_tutorial_step_pending("valve"):
			for field_id in network.field_order:
				var field := network.get_field(field_id)
				if field.state == &"healthy" and network.get_field_supply(field_id) > 0.0:
					hud.mark_tutorial_step("valve")
					break
		elapsed += delta
		if network.academy != null:
			if network.academy.charge >= 100.0 and not _skill_ready_notified:
				_skill_ready_notified = true
				AudioManager.play_chime(true)
				hud.show_tutorial_event("order_ready", "十三进士书院",
					"守望令已就绪。按 Space 或点书院，可补充水压、修门、灭火，让田水短时保持稳定。",
					network.academy.position)
				hud.show_toast("令", "活水守望令已就绪", "按 Space 或点击书院：四门 +35% 水压 · 灭火 · 风调雨顺 6 秒", false)
			elif network.academy.charge < 99.0:
				_skill_ready_notified = false
		if watchtower != null:
			watchtower.step(delta)
			watchtower.set_enemy_morale(morale)
		wave_controller.step(delta)
		if _lantern_night != null:
			_lantern_night.step(delta, _boats)
		_step_boats(delta)
		_step_arrows(delta)
		_cleanup_boats()
		_step_boat_warnings()
		wave_controller.set_alive_count(_boats.size())
		if mode == RunMode.PLAYING:
			_step_surges(delta)
			if not endless and network.get_average_maturity() >= 99.99:
				_begin_victory()
	elif mode == RunMode.VICTORY_CINEMATIC:
		_victory_timer -= delta
		_step_retreating_boats(delta)
		if _boat_warning != null:
			_boat_warning.set_directions([])
		if _victory_timer <= 0.0:
			_finish_victory()

	if _culvert_toast_cooldown > 0.0:
		_culvert_toast_cooldown = maxf(0.0, _culvert_toast_cooldown - delta)
	if _fog_toast_cooldown > 0.0:
		_fog_toast_cooldown = maxf(0.0, _fog_toast_cooldown - delta)
	if _blessing_toast_cooldown > 0.0:
		_blessing_toast_cooldown = maxf(0.0, _blessing_toast_cooldown - delta)
	if _morale_break_cooldown > 0.0:
		_morale_break_cooldown = maxf(0.0, _morale_break_cooldown - delta)

	_update_cursor_state(delta)
	if _weather != null:
		var sim_delta: float = delta if (mode == RunMode.PLAYING and not paused) else 0.0
		_weather.step(
			sim_delta,
			_boats,
			_surges,
			_cursor_world,
			_cursor_alpha,
			_cursor_alpha > 0.01
		)
	if mode == RunMode.PLAYING and not paused and not hud.is_tutorial_reading():
		_teach_visible_enemy()

	var wave_num: int = wave_controller.get_wave_number()
	if wave_num != wave_number:
		wave_number = wave_num
	hud.update_runtime(network, elapsed, morale, wave_number)

	var tide_snapshot := wave_controller.get_tide_snapshot()
	var tide_target: float = float(tide_snapshot.get("moat_offset", 0.0))
	_tide_moat_offset = lerpf(_tide_moat_offset, tide_target, minf(1.0, delta * 2.6))
	hud.update_tide(tide_snapshot)
	level_loader.set_tide_visual(
		_tide_moat_offset,
		StringName(str(tide_snapshot.get("id", ""))),
		bool(tide_snapshot.get("enabled", false))
	)


# ---------------------------------------------------------------------------
# 输入
# ---------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if not touch.pressed:
			return
		# 首次触摸可能在音频解锁分支直接返回，因此提灯位置要在这里先记录。
		_set_touch_cursor(touch.position)
		if not _audio_unlocked:
			_audio_unlocked = true
			AudioManager.unlock()
			return
	elif event is InputEventScreenDrag:
		_set_touch_cursor((event as InputEventScreenDrag).position)
		return
	if _audio_unlocked:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_audio_unlocked = true
		AudioManager.unlock()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		_audio_unlocked = true
		AudioManager.unlock()


func _unhandled_input(event: InputEvent) -> void:
	if _scene_change_pending or hud.is_tutorial_reading():
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		_set_touch_cursor(touch.position)
		if not touch.pressed:
			return
		if paused or network == null or mode != RunMode.PLAYING:
			return
		var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * touch.position
		_activate_at(world, true)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_set_touch_cursor(drag.position)
		return

	if event is InputEventMouseMotion:
		# 触屏会额外模拟鼠标事件；不要让它把触屏提灯的 2.5 秒停留逻辑关掉。
		var motion := event as InputEventMouseMotion
		if motion.device != -1 or not _cursor_touch_mode:
			_cursor_touch_mode = false
			_cursor_target = get_global_mouse_position()
			_cursor_initialized = true
		if paused or network == null or mode != RunMode.PLAYING:
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			return
		var hit := level_loader.update_hover(get_global_mouse_position())
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if not hit.is_empty() else Input.CURSOR_ARROW)
		return

	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			if mouse.device != -1 or not _cursor_touch_mode:
				_cursor_touch_mode = false
				_cursor_target = get_global_mouse_position()
				_cursor_initialized = true
			if paused or network == null or mode != RunMode.PLAYING:
				return
			_activate_at(get_global_mouse_position())
			get_viewport().set_input_as_handled()
		return

	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	var physical := key_event.physical_keycode

	if physical == KEY_BACKSPACE:
		restart_level()
		get_viewport().set_input_as_handled()
		return
	# F3 / F4 只在编辑器调试构建可用；正式导出包不注册开发期快捷键。
	if OS.is_debug_build() and physical == KEY_F3:
		_toggle_debug()
		get_viewport().set_input_as_handled()
		return
	if OS.is_debug_build() and physical == KEY_F4:
		_debug_tide()
		get_viewport().set_input_as_handled()
		return
	if physical == KEY_P or physical == KEY_ESCAPE:
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused or network == null or mode != RunMode.PLAYING:
		return

	if physical == KEY_SPACE:
		_cast_academy_order()
		get_viewport().set_input_as_handled()
		return

	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null or gate.shortcut == "":
			continue
		if key_event.keycode == OS.find_keycode_from_string(gate.shortcut):
			_toggle_gate(gate_id)
			get_viewport().set_input_as_handled()
			return

	for valve_id in network.valve_order:
		var valve := network.get_valve(valve_id)
		if valve == null or valve.shortcut == "":
			continue
		if key_event.keycode == OS.find_keycode_from_string(valve.shortcut):
			_toggle_valve(valve_id)
			get_viewport().set_input_as_handled()
			return


func _activate_at(world_position: Vector2, from_touch: bool = false) -> void:
	var hit := level_loader.hit_test(world_position)
	if hit.is_empty():
		return
	var hit_type := str(hit.get("type", ""))
	var hit_id := StringName(str(hit.get("id", "")))
	# 点击/触摸统一在实体中心回一圈青墨或朱砂细环，确认落点而不遮挡画面。
	var center: Vector2 = hit.get("center", world_position)
	var ripple_color := Color("#2F6B73")
	match hit_type:
		"valve":
			ripple_color = Color("#3E8FA0")
		"academy":
			ripple_color = ThemePalette.CRIMSON
	fx.spawn_ripple(
		center,
		ThemePalette.with_alpha(ripple_color, 0.58),
		52.0 if from_touch else 44.0,
		0.50,
		1.7
	)
	match hit_type:
		"gate":
			_toggle_gate(hit_id)
		"valve":
			_toggle_valve(hit_id)
		"academy":
			_cast_academy_order()


# ---------------------------------------------------------------------------
# 水门 / 引水闸 / 书院
# ---------------------------------------------------------------------------
func _toggle_gate(gate_id: StringName) -> void:
	if network == null:
		return
	var result := network.trigger_gate(gate_id)
	if result.is_empty():
		return
	var action := str(result.get("action", ""))
	if action == "sealed":
		hud.show_toast("封", "此门封存", "东西二门方为引水入城之本", true)
		return
	if action == "broken":
		hud.show_toast("破", "水门损毁", "需修复后方能放浪", true)
		return
	if action == "weak":
		# 水压不足：不发射、不切状态，只给门体一次轻颤与闷响。
		AudioManager.play_gate_thud()
		if hud.is_tutorial_step_pending("gate"):
			hud.show_toast("闸", "水压不足", "蓄到 30% 再放浪，等船靠近", false)
		return

	var gate_name := str(result.get("gate_name", "水门"))
	var tier := int(result.get("tier", 1))
	AudioManager.play_surge(tier)
	if tier >= 3:
		camera.request_shake(&"fury", 0.95, 0.16)
		camera.hitstop(0.045)
	elif tier == 2:
		camera.request_shake(&"fury", 0.38, 0.11)
	var seal := "澜" if tier == 3 else ("流" if tier == 2 else "涌")
	var title := "狂澜放浪" if tier == 3 else ("急流放浪" if tier == 2 else "涌流放浪")
	var subtitle := "%s门开闸放浪，积压水势倾泻而出" % gate_name
	if tier == 1:
		subtitle = "%s门开闸放浪，浅浪轻推可伤轻舟；重甲难破" % gate_name
	elif tier == 2:
		subtitle = "%s门开闸放浪，双层澄浪可碎重甲并大幅击退" % gate_name
	hud.show_toast(seal, title, subtitle, false)


func _toggle_valve(valve_id: StringName) -> void:
	if network == null:
		return
	var result := network.toggle_valve(valve_id)
	if result.is_empty():
		return
	var valve_name := str(result.get("valve_name", "引水闸"))
	var action := str(result.get("action", ""))
	AudioManager.play_gate_toggle(action == "open")
	if action == "open":
		hud.show_toast("引", "引水润田", "%s门开启，活水入渠" % valve_name, false)
	else:
		hud.show_toast("闭", "闭阀防涝", "%s门闭合，水田自行排水" % valve_name, false)


func _cast_academy_order() -> void:
	if hud.is_tutorial_reading():
		return
	if network == null or network.academy == null:
		return
	# 无论是否蓄满，按下 Space 都让书院键位印亮闪一次。
	network.academy.shortcut_pulse = 0.6
	if network.academy.charge < 100.0:
		hud.show_toast("书", "水车缓转", "润田与冲沉敌船可为守望令蓄能", false)
		return
	if not network.cast_living_water_order():
		return
	_skill_ready_notified = false
	_low_gate_warned.clear()
	AudioManager.play_skill()
	camera.request_shake(&"skill", 0.72, 0.20)
	hud.show_toast("令", "活水守望令", "四门 +35% 水压 · 火患尽灭 · 风调雨顺 6 秒 · 门体微修", false)
	var academy_position := network.academy.position
	level_loader.spawn_pulse_glow(academy_position, Vector2(200.0, 200.0), ThemePalette.AMBER, 1.25, 0.32)
	fx.spawn_gold_motes(academy_position)
	fx.spawn_ripple(academy_position, ThemePalette.WATER_HIGH, 340.0, 0.9, 3.8)
	fx.spawn_ripple(academy_position, ThemePalette.AMBER, 260.0, 0.76, 3.0)
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate != null and gate.enabled:
			fx.spawn_ripple(gate.position, ThemePalette.WATER_HIGH, 75.0, 0.58, 2.4)
	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field != null:
			fx.spawn_ripple(field.center(), ThemePalette.AMBER_LIGHT, 95.0, 0.7, 2.4)


# ---------------------------------------------------------------------------
# 敌船与激流
# ---------------------------------------------------------------------------
func _on_spawn_requested(enemy_type: StringName, gate_id: StringName, is_raid: bool) -> void:
	if network == null or mode != RunMode.PLAYING:
		return
	var gate := network.get_gate(gate_id)
	if gate == null or not gate.enabled:
		return
	var boat := EnemyBoat.new()
	boat.set_river_mask_material(level_loader.get_river_mask_material())
	level_loader.add_dynamic_actor(boat)
	# 生成点严格绑定固定河道末端；淡出区起点由 LevelLoader 统一给出。
	var spawn_distance: float = level_loader.get_river_end_distance(gate)
	var entry_edge: float = level_loader.get_river_fade_start_distance(gate)
	var spec_value: Variant = EnemyBoat.SPECS.get(enemy_type, EnemyBoat.SPECS[&"skiff"])
	var spec: Dictionary = spec_value
	var boat_half_width: float = maxf(8.0, float(spec.get("width", 13.0)) * 0.5)
	var lane_limit: float = maxf(0.0, LevelLoader.RIVER_HALF_WIDTH - boat_half_width - 3.0)
	var enemy_override: Dictionary = {}
	if level_loader != null:
		# 统一安全读取：缺键时 get() 返回空字典，不能再用 [] 二次索引。
		var enemy_value: Variant = level_loader.level_data.get("enemies", {})
		if enemy_value is Dictionary:
			enemy_override = enemy_value
	var base_time: float = GameConfig.enemy_travel_time(enemy_type, is_raid, enemy_override)
	var travel_time: float = base_time / _boat_speed_factor()
	boat.setup(
		enemy_type,
		gate,
		network,
		is_raid,
		randf_range(-lane_limit, lane_limit),
		spawn_distance,
		travel_time
	)
	if enemy_type == &"fire":
		var fire_settings: Variant = enemy_override.get("fire", {})
		if fire_settings is Dictionary:
			boat.configure_fire_timing(fire_settings)
	boat.configure_entry(entry_edge, level_loader.river_fade_length, entry_edge)
	boat.gate_attacked.connect(_on_boat_gate_attacked)
	boat.breach_occurred.connect(_on_boat_breach)
	boat.fire_arrow_requested.connect(_on_fire_arrow_requested)
	boat.entry_warning.connect(_on_boat_entry_warning)
	_boats.append(boat)
	if is_raid:
		hud.show_toast("袭", "突袭艇来袭", "%s门外浪头急响，速闭水门御敌" % gate.display_name, true)
	elif enemy_type == &"heavy" and not _heavy_warned:
		_heavy_warned = true
		hud.show_toast("楼", "楼船压境", "楼船重甲，需 80% 狂澜一击冲沉；55% 急流可破撞船护甲", true)
	elif not _first_spawn_seen:
		_first_spawn_seen = true
		hud.show_toast("敌", "敌船来袭", "%s门外有敌船逼近，蓄压开闸可冲沉敌船" % gate.display_name, true)


func _boat_speed_factor() -> float:
	var level_id: StringName = network.level_id if network != null else &""
	var factor: float = float(LEVEL_BOAT_SPEED_FACTOR.get(level_id, 1.0))
	if endless and wave_controller != null:
		factor += float(wave_controller.endless_escalation) * 0.01
	return clampf(factor, 0.80, 1.30)


func _step_arrows(delta: float) -> void:
	for i in range(_arrows.size() - 1, -1, -1):
		var arrow: FireArrow = _arrows[i]
		if arrow.step(delta):
			_arrows.remove_at(i)
			arrow.queue_free()


func _on_boat_entry_warning(gate_id: StringName, world_position: Vector2) -> void:
	if network == null or mode != RunMode.PLAYING:
		return
	var gate := network.get_gate(gate_id)
	if gate == null:
		return
	var inward := -gate.facing
	var ripple_center := world_position + inward * 28.0
	fx.spawn_ripple(ripple_center + inward * 10.0, ThemePalette.with_alpha(ThemePalette.CRIMSON_LIGHT, 0.52), 24.0, 1.45, 1.5)
	fx.spawn_ripple(ripple_center, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.28), 38.0, 1.75, 1.0)
	fx.spawn_ripple(ripple_center - inward * 8.0, ThemePalette.with_alpha(ThemePalette.CRIMSON_LIGHT, 0.34), 14.0, 1.15, 1.2)
	AudioManager.play_oar_warning()


func _on_fire_arrow_requested(from: Vector2, target: Vector2, field_id: StringName) -> void:
	if mode != RunMode.PLAYING or network == null:
		return
	var arrow := FireArrow.new()
	level_loader.add_dynamic_actor(arrow)
	arrow.setup(from, target, field_id)
	arrow.impacted.connect(_on_fire_arrow_impacted)
	_arrows.append(arrow)
	AudioManager.play_fire_arrow()
	fx.spawn_sparks(from, ThemePalette.AMBER_LIGHT)


func _on_fire_arrow_impacted(field_id: StringName, world_position: Vector2) -> void:
	if network == null or mode != RunMode.PLAYING:
		return
	fx.spawn_sparks(world_position, ThemePalette.NIGHT_EMBER)
	# 海雾生效：火箭入田即被湿雾熄灭，只冒一团白色水汽。
	if _weather != null and _weather.is_sea_fog_active():
		fx.spawn_steam(world_position)
		fx.spawn_ripple(
			world_position,
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.34),
			26.0,
			0.72,
			1.4
		)
		fx.spawn_text(world_position + Vector2(0.0, -18.0), "海雾润田", ThemePalette.WATER_FOAM, 12)
		if _fog_toast_cooldown <= 0.0:
			_fog_toast_cooldown = 5.5
			hud.show_toast("雾", "海雾润田，火箭难燃", "湿雾锁江，火矢入田即熄", false)
		return
	var ignited := network.ignite_field(field_id, 18.0)
	if not ignited:
		var field := network.get_field(field_id)
		if field != null:
			fx.spawn_gold_motes(field.center())
			var protection := "积水难燃" if field.moisture > network.field_safe_max else "风调雨顺"
			fx.spawn_text(field.center() + Vector2(0.0, -18.0), protection, ThemePalette.RIPE_LIGHT, 12)


func _step_boats(delta: float) -> void:
	for boat in _boats:
		if not boat.dead:
			boat.step(delta)


func _teach_visible_enemy() -> void:
	if network.level_id == &"level_01":
		return
	var viewport := get_viewport()
	var canvas := viewport.get_canvas_transform()
	var view := viewport.get_visible_rect().grow(-16.0)
	for boat in _boats:
		if boat.dead or not boat.visible or boat.modulate.a < 0.30 or not view.has_point(canvas * boat.global_position):
			continue
		var kind: StringName = &"raid" if boat.is_raid else boat.type
		if kind == &"skiff" or _introduced_boat_types.has(kind):
			continue
		_introduced_boat_types[kind] = true
		var text: String
		match kind:
			&"ram":
				text = "撞船会重创水门。看准它靠近的时机，等水压足够再放浪。"
			&"heavy":
				text = "楼船甲厚，浅浪很难冲沉。水压蓄到 80% 后放出狂澜。"
			&"fire":
				text = "火攻船会停在远处射火矢。田着火后要持续引水，等火灭了再关闸。"
			&"raid":
				text = "突袭艇比快艇更快。看清它往东南西北何处来，提前留好水压。"
			_:
				continue
		hud.show_tutorial_event("boat_" + String(kind), boat.display_name, text, boat.global_position, false)
		break


func _reflow_boats_for_river_change() -> void:
	## 横竖屏换河长后，旧船可能落在新河道末端之外；只把它们收回水面内，
	## 并按新河长重算速度，避免瞬移或难度突变。
	if level_loader == null:
		return
	for boat in _boats:
		if boat.dead or boat.retreating or boat.gate == null:
			continue
		var gate := boat.gate
		var distance_out: float = (boat.position - gate.position).dot(gate.facing)
		var end_distance: float = level_loader.get_river_end_distance(gate)
		var edge_distance: float = level_loader.get_river_fade_start_distance(gate)
		if distance_out > edge_distance:
			var perpendicular := Vector2(-gate.facing.y, gate.facing.x)
			boat.position = gate.position + gate.facing * edge_distance + perpendicular * boat.lane
		boat.rebase_speed(end_distance)
		boat.configure_entry(edge_distance, level_loader.river_fade_length, edge_distance)


func _step_boat_warnings() -> void:
	if _boat_warning == null or level_loader == null:
		return
	if mode != RunMode.PLAYING or paused:
		_boat_warning.set_directions([])
		return
	var directions: Array[StringName] = []
	for boat in _boats:
		if boat.dead or boat.retreating or boat.gate == null:
			continue
		var direction := _gate_warning_direction(boat.gate)
		if direction == &"" or directions.has(direction):
			continue
		var edge_distance := _visible_edge_distance_for_gate(boat.gate)
		var distance_out: float = (boat.position - boat.gate.position).dot(boat.gate.facing)
		var remain: float = distance_out - edge_distance
		if remain <= 0.0:
			continue
		var speed: float = maxf(4.0, boat.speed * boat.speed_multiplier)
		if remain <= speed * 1.5:
			directions.append(direction)
	_boat_warning.set_directions(directions)


func _gate_warning_direction(gate: WaterNetwork.Gate) -> StringName:
	if absf(gate.facing.x) >= absf(gate.facing.y):
		return &"east" if gate.facing.x >= 0.0 else &"west"
	return &"south" if gate.facing.y >= 0.0 else &"north"


func _visible_edge_distance_for_gate(gate: WaterNetwork.Gate) -> float:
	## 预警与显形距离不再读取视口；固定河道的淡出区起点就是唯一判定线。
	if level_loader == null:
		return 1.0
	return level_loader.get_river_fade_start_distance(gate)


func _on_academy_charge_pulse(origin: Vector2, _amount: float, kind: StringName) -> void:
	if network == null or network.academy == null or mode != RunMode.PLAYING:
		return
	var academy_position := network.academy.position
	var points := PackedVector2Array()
	if kind == &"field":
		# 沿内渠先汇入城内横渠，再入中央水车。
		points.append(origin)
		points.append(Vector2(origin.x, network.fort_center.y))
		points.append(academy_position)
	else:
		points.append(origin)
		points.append(academy_position)
	var color := ThemePalette.WATER_HIGH
	var duration := 0.78
	var size := 4.6
	if kind == &"field":
		color = ThemePalette.JADE_LIGHT.lerp(ThemePalette.AMBER_LIGHT, 0.35)
		duration = 0.62
		size = 3.2
	fx.spawn_charge_orb(points, color, duration, size)


func _step_retreating_boats(delta: float) -> void:
	## 溃退船驶出河道末端后立即回收。回收线取 fade_outer + 船体半径 + 尾迹余量，
	## 保证船尾与尾迹也完全落入 alpha=0 后才移除，不发生凭空跳没。
	for i in range(_boats.size() - 1, -1, -1):
		var boat: EnemyBoat = _boats[i]
		if boat.dead or boat.gate == null:
			_boats.remove_at(i)
			boat.queue_free()
			continue
		boat.step(delta)
		if not boat.retreating:
			continue
		var end_distance: float = level_loader.get_river_end_distance(boat.gate)
		var distance_out: float = (boat.position - boat.gate.position).dot(boat.gate.facing)
		if distance_out >= end_distance + boat.get_body_radius() + EnemyBoat.RIVER_MASK_REAR_MARGIN:
			_boats.remove_at(i)
			boat.queue_free()


func _cleanup_boats() -> void:
	for i in range(_boats.size() - 1, -1, -1):
		var boat: EnemyBoat = _boats[i]
		if boat.dead:
			_boats.remove_at(i)
			boat.queue_free()


func _on_boat_gate_attacked(gate_id: StringName, damage: float, world_position: Vector2) -> void:
	if damage >= 16.0:
		camera.request_shake(&"ram", 0.45, 0.10)
	AudioManager.play_gate_ram()
	fx.spawn_wood_chips(world_position)
	fx.spawn_sparks(world_position, ThemePalette.AMBER)
	if network == null or _low_gate_warned.has(gate_id):
		return
	var gate := network.get_gate(gate_id)
	if gate != null:
		hud.show_tutorial_event("gate_attack", "敌船撞门",
			"撞击会降低门体耐久。看门旁的耐久标记，等水压足了再放浪，把门前的敌船冲开。",
			gate.position)
	if gate != null and gate.durability < 40.0:
		_low_gate_warned[gate_id] = true
		hud.show_toast("危", "%s门危殆" % gate.display_name, "耐久不足四成，水门自行蓄压，速以激流清船", true)


func _on_boat_breach(gate_id: StringName, damage: float, world_position: Vector2) -> void:
	if damage >= 30.0:
		camera.request_shake(&"ram", 0.55, 0.10)
	AudioManager.play_gate_ram()
	AudioManager.play_ship_sink()
	fx.spawn_wood_chips(world_position)
	fx.spawn_water_splash(world_position)
	fx.spawn_sparks(world_position, ThemePalette.CRIMSON_LIGHT)
	fx.spawn_text(world_position + Vector2(0.0, -28.0), "水门未闭 -%d" % int(round(damage)), ThemePalette.CRIMSON_LIGHT, 14)
	var gate_name := "水门"
	if network != null:
		var gate := network.get_gate(gate_id)
		if gate != null:
			gate_name = gate.display_name + "门"
	hud.show_toast("破", "敌船突入", "%s未闭，敌船撞入城防" % gate_name, true)


func _on_surge_requested(gate_id: StringName, power: float, tier: int, _pressure: float) -> void:
	if network == null:
		return
	var gate := network.get_gate(gate_id)
	if gate == null:
		return
	var surge := WaterSurge.new()
	level_loader.add_dynamic_actor(surge)
	surge.setup(gate, power, tier, level_loader.get_river_surge_distance(gate, tier))
	_surges.append(surge)


func _step_surges(delta: float) -> void:
	for i in range(_surges.size() - 1, -1, -1):
		var surge: WaterSurge = _surges[i]
		surge.step(delta)
		for boat in _boats:
			if boat.dead or boat.retreating:
				continue
			if not surge.can_hit(boat):
				continue
			surge.register_hit(boat)
			var result := boat.resolve_surge(surge.tier, surge.knockback)
			hud.mark_tutorial_step("gate")
			if surge.tier >= 3 and surge.hit_count >= surge.tier3_hit_limit:
				surge.finished = true
			fx.spawn_water_splash(boat.position, surge.tier >= 3)
			if result.sunk:
				fx.spawn_wood_chips(boat.position)
				if surge.tier >= 3:
					fx.spawn_burst(boat.position, ThemePalette.WOOD_LIGHT, 20, 260.0, 4.2)
					fx.spawn_burst(boat.position, ThemePalette.WATER_FOAM, 14, 200.0, 3.0)
				network.register_surge_sink(surge.gate_id)
				AudioManager.play_ship_sink()
				if surge.tier >= 2:
					camera.request_shake(&"sink", 0.5, 0.10)
				fx.spawn_ripple(boat.position, ThemePalette.WATER_HIGH, 58.0, 0.6, 2.4)
				var sink_text := "冲沉%s" % boat.display_name
				if surge.tier >= 3:
					sink_text = "狂澜碎%s" % boat.display_name
				elif surge.tier == 1:
					sink_text = "涌流覆%s" % boat.display_name
				fx.spawn_text(boat.position + Vector2(0.0, -26.0), sink_text, ThemePalette.WATER_FOAM, 14)
			elif bool(result.blocked):
				# 1 级浅浪拍在重甲上：闷响 + “浪弱难破甲”，不产生木屑与破甲。
				AudioManager.play_surge_weak()
				fx.spawn_ripple(boat.position, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.42), 24.0, 0.45, 1.5)
				fx.spawn_text(boat.position + Vector2(0.0, -24.0), "浪弱难破甲", ThemePalette.AMBER_LIGHT, 11)
			elif bool(result.armor_broken):
				AudioManager.play_gate_ram()
				fx.spawn_wood_chips(boat.position)
				fx.spawn_sparks(boat.position, ThemePalette.PAPER_LIGHT)
				fx.spawn_text(boat.position + Vector2(0.0, -25.0), "重甲碎裂 -%d" % int(round(float(result.damage))), ThemePalette.AMBER_LIGHT, 12)
			else:
				var hurt_text := "涌流轻伤 -%d" if surge.tier == 1 else "急流重创 -%d"
				fx.spawn_text(boat.position + Vector2(0.0, -24.0), hurt_text % int(round(float(result.damage))), ThemePalette.AMBER_LIGHT, 12)
		if surge.finished:
			_surges.remove_at(i)
			surge.queue_free()


# ---------------------------------------------------------------------------
# 望楼窥望
# ---------------------------------------------------------------------------
func _on_watch_warning() -> void:
	AudioManager.play_horn()
	# 高压窥望时古琴压低音域、收紧间隔，号角之后氛围立即转紧。
	AudioManager.set_music_mood(&"tense")
	hud.show_toast("望", "敌酋登高窥望！", "速稳水田，灭明火、防干防涝，勿使敌酋窥见虚实", true)
	if watchtower != null:
		hud.show_tutorial_event("scout_warning", "望楼 · 敌军窥望",
			"号角响起后，敌酋会扫视水田。田水在绿区且无火，就能降低敌军士气；稻田越熟，敌军士气降得越多。",
			watchtower.global_position)
		fx.spawn_ripple(watchtower.position, ThemePalette.AMBER, 120.0, 0.62, 2.4)


func _on_watch_sweep_started() -> void:
	if watchtower != null:
		fx.spawn_ripple(watchtower.position, ThemePalette.CRIMSON_LIGHT, 88.0, 0.5, 2.0)


func _on_field_inspected(
	field_id: StringName,
	passed: bool,
	morale_delta: float,
	reason: String,
	raid_gate_id: StringName
) -> void:
	if network == null or mode != RunMode.PLAYING:
		return
	var field := network.get_field(field_id)
	if field == null or watchtower == null:
		return
	AudioManager.play_chime(passed)
	var field_center := field.center()
	fx.spawn_stamp(field_center + Vector2(0.0, -8.0), reason, passed)
	# 士气数值不瞬间跳变：等「田→望楼→士气条」两段流光走完再结算。
	_queue_scout_feedback(field_center, passed, morale_delta)
	if passed:
		network.add_academy_charge(6.5)
		network.register_deter()
		fx.spawn_emerald_motes(field_center)
	else:
		fx.spawn_sparks(field_center, ThemePalette.CRIMSON_LIGHT)
		hud.show_toast("怯", "%s露怯" % field.display_name, "敌酋窥见%s，敌军士气回升" % reason.replace("·露怯", ""), true)
		if raid_gate_id != &"":
			wave_controller.request_raid(raid_gate_id)
			# 露怯后敌军气焰复振：下一艘常备敌船也提前出港。
			wave_controller.spawn_timer = minf(wave_controller.spawn_timer, 0.9)


func _queue_scout_feedback(field_center: Vector2, passed: bool, morale_delta: float) -> void:
	if watchtower == null:
		_apply_morale_hit(morale_delta)
		return
	fx.spawn_scout_streak(field_center, watchtower.position, passed)
	if passed:
		fx.spawn_ripple(
			field_center,
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.55),
			58.0,
			0.52,
			2.0
		)
	else:
		fx.spawn_dry_smoke(field_center)
	var tween := create_tween()
	tween.tween_interval(0.25)
	tween.tween_callback(_on_scout_streak_arrived.bind(passed, morale_delta))
	tween.tween_interval(0.40)
	tween.tween_callback(_apply_morale_hit.bind(morale_delta))


func _on_scout_streak_arrived(passed: bool, morale_delta: float) -> void:
	if mode != RunMode.PLAYING or watchtower == null:
		return
	watchtower.pulse_shake(0.65)
	var color: Color = Color("#8FD8E5") if passed else Color("#C08A52")
	fx.spawn_ripple(
		watchtower.position,
		ThemePalette.with_alpha(color, 0.55),
		64.0,
		0.42,
		1.8
	)
	fx.spawn_text(watchtower.position + Vector2(0.0, -78.0), "盛" if passed else "怯", color, 16)
	# 第二段从望楼当前屏幕坐标出发，终点取士气条右端；HUD 负责换算与弧线。
	hud.play_morale_link(watchtower.position, morale_delta)


func _apply_morale_hit(delta: float) -> void:
	if mode != RunMode.PLAYING or network == null:
		return
	var max_morale: float = network.morale_max
	var old_value: float = morale
	var new_value: float = clampf(morale + delta, 0.0, max_morale)
	if absf(new_value - old_value) > 0.001:
		morale = new_value
		hud.play_morale_impact(old_value, new_value, max_morale, delta)
		if new_value < old_value:
			hud.mark_tutorial_step("scout")
	_check_victory()


func _queue_sweep_bonus(bonus_damage: float) -> void:
	if bonus_damage <= 0.0:
		return
	if watchtower == null:
		_apply_morale_hit(-bonus_damage)
		return
	var tween := create_tween()
	tween.tween_interval(0.30)
	tween.tween_callback(func() -> void:
		if mode != RunMode.PLAYING or watchtower == null:
			return
		watchtower.pulse_shake(0.45)
		hud.play_morale_link(watchtower.position, -bonus_damage)
	)
	tween.tween_interval(0.40)
	tween.tween_callback(_apply_morale_hit.bind(-bonus_damage))


func _on_sweep_finished(pass_count: int, fail_count: int, all_passed: bool, bonus_damage: float) -> void:
	if mode != RunMode.PLAYING:
		return
	if fail_count > 0 and hud.is_tutorial_step_pending("scout"):
		hud.show_toast("田", "先稳住田水", "将田水调回绿区，等下一次窥望", false)
	if all_passed:
		_queue_sweep_bonus(bonus_damage)
		AudioManager.play_chime(true)
		if network != null:
			network.add_academy_charge(16.0)
			network.register_deter()
		camera.request_shake(&"deter", 0.75, 0.20)
		hud.show_toast(
			"丰",
			"满畴皆丰 · 望田心怯",
			"全城水田丰茂无瑕，敌军士气大挫 -%d%%！" % int(round(bonus_damage)),
			false
		)
		if watchtower != null:
			fx.spawn_ripple(watchtower.position, ThemePalette.AMBER_LIGHT, 160.0, 0.8, 3.4)
			fx.spawn_gold_motes(watchtower.position)
	elif fail_count >= 2:
		hud.show_toast("怯", "稻田露怯", "敌酋窥见荒芜，围城敌军气焰复振", true)
	AudioManager.set_music_mood(_base_music_mood())


func _check_victory() -> void:
	if mode != RunMode.PLAYING or morale > 0.0:
		return
	if endless:
		if _morale_break_cooldown > 0.0:
			morale = maxf(morale, 5.0)
			return
		_endless_morale_break()
	else:
		_begin_victory()


func _endless_morale_break() -> void:
	if network == null or mode != RunMode.PLAYING:
		return
	morale = network.morale_max * 0.65
	_morale_break_cooldown = 8.0
	wave_controller.escalate_endless()
	network.register_deter()
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate != null and gate.enabled:
			gate.durability = minf(gate.max_durability, gate.durability + 12.0)
			gate.culvert_glow = 1.0
	network.add_academy_charge(15.0)
	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field != null:
			fx.spawn_ripple(field.center(), ThemePalette.AMBER_LIGHT, 80.0, 0.6, 2.2)
	AudioManager.play_skill()
	camera.request_shake(&"deter", 0.8, 0.20)
	if watchtower != null:
		fx.spawn_ripple(watchtower.position, ThemePalette.AMBER_LIGHT, 150.0, 0.9, 3.2)
	fx.spawn_gold_motes(network.fort_center)
	hud.show_toast(
		"振",
		"敌军气夺 · 潮涌更急",
		"士气溃散！四门修补，水车积愿；下一潮敌势更凶",
		false
	)


# ---------------------------------------------------------------------------
# 潮汐
# ---------------------------------------------------------------------------
func _on_tide_changed(phase: Dictionary) -> void:
	var snapshot := wave_controller.get_tide_snapshot()
	hud.update_tide(snapshot)
	var phase_id := StringName(str(phase.get("id", "normal")))
	AudioManager.play_tide(phase_id == &"high")
	if phase_id == &"high" or phase_id == &"low":
		hud.show_tutorial_event("tide", "东海潮汐",
			"涨潮时蓄压和引水更快，留心水涝。落潮时水势转弱，田干了就及时引水。",
			network.fort_center, false)
	if phase_id == &"high":
		hud.show_tide_banner("东海涨潮", "蓄压倍增，谨防淹田", ThemePalette.TIDE_HIGH_NIGHT)
	elif phase_id == &"low":
		hud.show_tide_banner("东海落潮", "水脉趋缓，及时引水", ThemePalette.TIDE_LOW_NIGHT)


func _on_tide_warning(next_phase: Dictionary, seconds_left: float) -> void:
	# 印章本身在最后 3 秒脉动；这里仅用轻提示音强化节奏，不抢占画面。
	if network == null or mode != RunMode.PLAYING:
		return
	var next_id := StringName(str(next_phase.get("id", "high")))
	if seconds_left <= 3.05:
		AudioManager.play_tide(next_id == &"high")


func _on_wave_changed(wave_number_value: int) -> void:
	wave_number = wave_number_value


func _debug_tide() -> void:
	if network == null:
		return
	var snapshot := wave_controller.debug_advance_tide()
	hud.update_tide(snapshot)


# ---------------------------------------------------------------------------
# 停战 / 胜负
# ---------------------------------------------------------------------------
func _begin_victory() -> void:
	if mode != RunMode.PLAYING:
		return
	mode = RunMode.VICTORY_CINEMATIC
	_victory_timer = 2.7
	morale = 0.0
	if _boat_warning != null:
		_boat_warning.set_directions([])
	if watchtower != null:
		watchtower.stop_scouting()
	for boat in _boats:
		boat.set_retreating(true)
	for surge in _surges:
		surge.queue_free()
	_surges.clear()
	for arrow in _arrows:
		arrow.queue_free()
	_arrows.clear()
	if network != null:
		for field_id in network.field_order:
			var field := network.get_field(field_id)
			if field != null:
				field.fire = 0.0
				field.moisture = clampf(field.moisture, 38.0, 66.0)
				field.inspect_flash = 1.0
				field.inspect_pass = true
				fx.spawn_ripple(field.center(), ThemePalette.AMBER_LIGHT, 120.0, 0.8, 3.0)
				fx.spawn_gold_motes(field.center())
		fx.spawn_ripple(network.fort_center, ThemePalette.AMBER, 380.0, 1.0, 4.0)
		level_loader.spawn_pulse_glow(network.fort_center, Vector2(420.0, 420.0), ThemePalette.AMBER_LIGHT, 1.6, 0.55)
	AudioManager.play_victory()
	camera.request_shake(&"deter", 0.75, 0.20)
	hud.show_toast("退", "望田退敌", "敌酋登高望田心怯，士气瓦解，全军溃退！", false)
	if network != null:
		GameState.mark_level_completed(String(network.level_id), _build_stats())


func _finish_victory() -> void:
	mode = RunMode.VICTORY
	hud.show_end(true, _build_stats(), "")


func _trigger_defeat(gate_id: StringName) -> void:
	if mode != RunMode.PLAYING:
		return
	mode = RunMode.DEFEAT
	if _boat_warning != null:
		_boat_warning.set_directions([])
	if watchtower != null:
		watchtower.stop_scouting()
	for arrow in _arrows:
		arrow.queue_free()
	_arrows.clear()
	for surge in _surges:
		surge.queue_free()
	_surges.clear()
	var gate_name := "水门"
	if network != null:
		var gate := network.get_gate(gate_id)
		if gate != null:
			gate_name = gate.full_name
	AudioManager.play_defeat()
	if network != null:
		var broken_gate := network.get_gate(gate_id)
		if broken_gate != null:
			fx.spawn_burst(broken_gate.position, ThemePalette.CRIMSON, 26, 260.0, 4.0)
			fx.spawn_ripple(broken_gate.position, ThemePalette.CRIMSON, 110.0, 0.8, 3.4)
	hud.show_toast("破", "水门告破", "%s失守，永昌堡水枢断绝" % gate_name, true)
	hud.show_end(false, _build_stats(), gate_name)


func _on_gate_destroyed(gate_id: StringName) -> void:
	_trigger_defeat(gate_id)


func _build_stats() -> Dictionary:
	var stats := {
		"rice": 0,
		"deter": 0,
		"ships": 0,
		"culvert": 0,
		"time": int(elapsed),
		"wave": wave_number,
		"endless": endless,
		"level_id": String(network.level_id) if network != null else "",
	}
	if network != null:
		stats["rice"] = int(round(network.get_average_maturity()))
		stats["deter"] = int(network.stats.get("deter_count", 0))
		stats["ships"] = int(network.stats.get("ships_sunk", 0))
		stats["culvert"] = int(network.stats.get(WaterNetwork.KEY_CULVERT_TRANSFERS, 0))
	return stats


# ---------------------------------------------------------------------------
# 其他
# ---------------------------------------------------------------------------
func _toggle_pause() -> void:
	if hud.is_tutorial_reading():
		return
	if network == null or mode != RunMode.PLAYING:
		return
	paused = not paused
	AudioManager.play_ui_paper()
	_sync_audio_muffle()
	hud.set_paused(paused)
	fx.set_paused(paused)
	if paused:
		level_loader.update_hover(Vector2(-10000.0, -10000.0))
		if _boat_warning != null:
			_boat_warning.set_directions([])
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _on_help_toggled(open: bool) -> void:
	## 军情弹窗是模态：打开时暂停模拟，关闭时只回退由它触发的暂停。
	if mode != RunMode.PLAYING:
		return
	AudioManager.play_ui_paper()
	if open:
		if not paused:
			_help_pause = true
			paused = true
			fx.set_paused(true)
			level_loader.update_hover(Vector2(-10000.0, -10000.0))
			if _boat_warning != null:
				_boat_warning.set_directions([])
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	elif _help_pause:
		_help_pause = false
		paused = false
		fx.set_paused(false)
	_sync_audio_muffle()


func _on_touch_gate_requested(gate_id: StringName) -> void:
	if hud.is_tutorial_reading():
		return
	if paused or network == null or mode != RunMode.PLAYING:
		return
	_toggle_gate(gate_id)


func _on_touch_valve_requested(valve_id: StringName) -> void:
	if hud.is_tutorial_reading():
		return
	if paused or network == null or mode != RunMode.PLAYING:
		return
	_toggle_valve(valve_id)


func _sync_audio_muffle() -> void:
	## 暂停或浓海雾任一成立就压低 BGM/环境音；两者都解除才恢复通透。
	AudioManager.set_muffled(paused or _sea_fog_active)


func _base_music_mood() -> StringName:
	if network == null:
		return &"day"
	if network.theme_mode == &"lantern_night":
		return &"night"
	if endless or network.level_id == &"level_06" or _sea_fog_active:
		return &"tense"
	return &"day"


func _toggle_debug() -> void:
	if debug_overlay != null:
		debug_overlay.toggle()


func get_debug_counts() -> Dictionary:
	return {
		"boats": _boats.size(),
		"surges": _surges.size(),
		"arrows": _arrows.size(),
	}


func restart_level() -> void:
	## Backspace 与 HUD 按钮共用此入口：先热重载 data/game_config.json，
	## 再重开场景，让构图/地形/船速等全局参数立即生效。
	GameConfig.reload()
	## 旧实现从 _unhandled_input / Button.pressed 同步 reload_current_scene，
	## 会在信号分发过程中释放当前场景，随后同一帧内的 HUD、输入和 await 协程
	## 仍访问旧节点，触发 "previously freed" / "Invalid call"。
	## 现在统一复位运行时状态，并把场景切换延后到消息队列空闲时执行。
	if _scene_change_pending:
		return
	_scene_change_pending = true
	_reset_runtime_before_scene_change()
	get_tree().call_deferred(&"reload_current_scene")


func _reset_runtime_before_scene_change() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	paused = false
	_help_pause = false
	if camera != null and is_instance_valid(camera):
		camera.cancel_hitstop()
	if hud != null and is_instance_valid(hud):
		hud.prepare_scene_exit()
	if level_loader != null and is_instance_valid(level_loader):
		level_loader.update_hover(Vector2(-10000.0, -10000.0))
	if _boat_warning != null and is_instance_valid(_boat_warning):
		_boat_warning.set_directions([])
	if fx != null and is_instance_valid(fx):
		fx.clear_all()
	for boat in _boats:
		if is_instance_valid(boat):
			boat.queue_free()
	_boats.clear()
	for surge in _surges:
		if is_instance_valid(surge):
			surge.queue_free()
	_surges.clear()
	for arrow in _arrows:
		if is_instance_valid(arrow):
			arrow.queue_free()
	_arrows.clear()


func _on_menu_requested() -> void:
	if _scene_change_pending:
		return
	_scene_change_pending = true
	_reset_runtime_before_scene_change()
	GameState.clear_pending_level()
	get_tree().call_deferred(&"change_scene_to_file", MENU_SCENE)


func _on_next_level_requested() -> void:
	if _scene_change_pending:
		return
	if _next_level_path == "" or not FileAccess.file_exists(_next_level_path):
		return
	_scene_change_pending = true
	_reset_runtime_before_scene_change()
	GameState.queue_level(_next_level_path, _next_level_id, LevelCatalog.is_endless(_next_level_id))
	get_tree().call_deferred(&"change_scene_to_file", GAMEPLAY_SCENE)


func _night_mix_for_theme(theme_mode: StringName) -> float:
	if theme_mode == &"lantern_night":
		return 1.0
	if theme_mode == &"dusk":
		return 0.30
	return 0.0


func _build_weather() -> void:
	_weather = WeatherFX.new()
	_weather.name = "WeatherFX"
	add_child(_weather)
	_weather.fog_changed.connect(_on_sea_fog_changed)
	_weather.setup(
		network,
		level_loader.level_data,
		paper_post.get_parent(),
		_lantern_night,
		level_loader.fort_rect,
		watchtower
	)
	_sea_fog_active = _weather.is_sea_fog_active()
	if network.theme_mode == &"lantern_night":
		hud.show_tutorial_event("night", "中元夜守",
			"移动鼠标或拖动手指提灯，照出夜雾中的敌船。河灯照亮水道，也能让船慢下来。",
			network.fort_center, false)
	if _sea_fog_active:
		_show_sea_fog_tutorial()
		hud.show_toast("雾", "海雾弥江", "火箭难燃，敌船隐于雾中；移动鼠标提灯照敌", true)
	# 重开/切关后无条件回正，避免上一局的海雾或暂停低通残留。
	_sync_audio_muffle()


func _set_touch_cursor(screen_position: Vector2) -> void:
	_cursor_touch_mode = true
	_cursor_linger = 2.5
	var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * screen_position
	_cursor_target = world
	if not _cursor_initialized:
		_cursor_world = world
		_cursor_initialized = true


func _update_cursor_state(delta: float) -> void:
	var allowed: bool = (
		_weather != null
		and _weather.is_cursor_enabled()
		and network != null
		and mode == RunMode.PLAYING
		and not paused
		and not _scene_change_pending
	)
	if not allowed:
		_cursor_alpha = move_toward(_cursor_alpha, 0.0, delta * 2.8)
		return
	if _cursor_touch_mode:
		# 触屏：最后一次触碰位置停留 2.5 秒，随后约 1.2 秒缓缓淡出。
		_cursor_linger = maxf(0.0, _cursor_linger - delta)
		var target: float = 1.0 if _cursor_linger > 0.0 else 0.0
		_cursor_alpha = move_toward(_cursor_alpha, target, delta * (7.0 if target > 0.0 else 0.85))
	else:
		# 零延迟：每帧直接读取当前鼠标世界坐标，不做低速插值拖尾。
		_cursor_target = get_global_mouse_position()
		_cursor_initialized = true
		_cursor_alpha = move_toward(_cursor_alpha, 1.0, delta * 12.0)
	if _cursor_alpha <= 0.001:
		return
	_cursor_world = _cursor_target


func _on_sea_fog_changed(active: bool) -> void:
	if network == null or mode != RunMode.PLAYING:
		return
	_sea_fog_active = active
	AudioManager.play_fog_shift()
	_sync_audio_muffle()
	if active:
		_show_sea_fog_tutorial()
		hud.show_toast("雾", "海雾弥江", "火箭难燃，水田蒸发减缓；提灯照出雾中敌船", true)
	else:
		hud.show_toast("晴", "海雾渐散", "火矢复燃，水田蒸发加快，谨防焚田", false)


func _show_sea_fog_tutorial() -> void:
	hud.show_tutorial_event("sea_fog", "海雾弥江",
		"海雾会藏起敌船，也能让火矢难燃。移动鼠标或拖动手指提灯，照出雾里的船。",
		network.fort_center, false)


func _on_culvert_started(_donor_id: StringName, _target_id: StringName, _path: PackedVector2Array) -> void:
	pass


func _on_culvert_arrived(target_id: StringName, _amount: float, _path: PackedVector2Array) -> void:
	if _culvert_toast_cooldown > 0.0:
		return
	_culvert_toast_cooldown = 2.4
	var target_name := "低压水门"
	if network != null:
		var gate := network.get_gate(target_id)
		if gate != null:
			target_name = gate.display_name + "门"
	AudioManager.play_culvert()
	if network != null:
		var target_gate := network.get_gate(target_id)
		if target_gate != null:
			fx.spawn_water_splash(target_gate.position)
	hud.show_toast("渠", "暗渠相济", "高压水脉沿城墙暗渠驰援%s" % target_name, false)


func _on_field_state_changed(field_id: StringName, previous_state: StringName, new_state: StringName) -> void:
	if network == null:
		return
	var field := network.get_field(field_id)
	if field == null:
		return
	var field_name := field.display_name
	match new_state:
		&"dry":
			if mode == RunMode.PLAYING:
				AudioManager.play_field_warn()
			hud.show_toast("旱", "%s干裂" % field_name, "开启对应引水闸，引活水润田", true)
		&"flood":
			if mode == RunMode.PLAYING:
				AudioManager.play_field_warn()
				hud.show_tutorial_event("flood", "稻田涝淹",
					"水位超过绿区，稻田就会涝淹。关掉通向这块田的引水闸，等水位回到绿区。",
					field.center())
			hud.show_toast("涝", "%s涝淹" % field_name, "暂闭引水闸排水，谨防敌酋窥望露怯", true)
		&"fire":
			# 点燃时的镜头、音效与播报统一由 field_ignited 处理，避免重复。
			pass
		&"healthy":
			if previous_state == &"dry" or previous_state == &"flood" or previous_state == &"fire":
				AudioManager.play_steam()
				fx.spawn_steam(field.center())
				hud.show_toast("润", "%s转润" % field_name, "水田状态回稳，稻禾复生", false)


func _on_field_ignited(field_id: StringName, _amount: float) -> void:
	if network == null:
		return
	var field := network.get_field(field_id)
	if field == null:
		return
	AudioManager.play_fire()
	fx.spawn_sparks(field.center(), ThemePalette.NIGHT_EMBER)
	fx.spawn_text(field.center() + Vector2(0.0, -18.0), "火矢引燃", ThemePalette.AMBER_LIGHT, 13)
	hud.show_toast("火", "%s起火" % field.display_name, "立即开启对应引水闸，以活水灭火", true)


func _on_lantern_blessing(shrine_name: String, field_name: String, charge: float) -> void:
	if network == null or mode != RunMode.PLAYING:
		return
	var field := _find_field_by_name(field_name)
	if field != null:
		fx.spawn_emerald_motes(field.center())
		fx.spawn_text(field.center() + Vector2(0.0, -14.0), "香火愿力 +%d" % int(round(charge)), ThemePalette.AMBER_LIGHT, 12)
	AudioManager.play_chime(true)
	if _blessing_toast_cooldown > 0.0:
		return
	_blessing_toast_cooldown = 6.5
	hud.show_toast("香", "%s香火愿力" % shrine_name, "%s康健，水车得愿力 +%d" % [field_name, int(round(charge))], false)


func _find_field_by_name(field_name: String) -> WaterNetwork.Field:
	if network == null:
		return null
	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field != null and field.display_name == field_name:
			return field
	return null


func _on_rice_milestone(tier: int) -> void:
	if tier >= 2:
		hud.show_toast("丰", "百亩稻浪金黄", "望田退敌之势渐成", false)
	else:
		hud.show_toast("穗", "稻浪拔节", "城内水田进入抽穗期", false)
