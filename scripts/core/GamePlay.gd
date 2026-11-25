extends Node2D
## 阶段 1 的游戏主控：
## 读取关卡 → 驱动 WaterNetwork → 分发朱砂方印播报 → 处理点击/快捷键。

const LEVEL_PATH := "res://data/levels/level_01.json"

@onready var level_loader: LevelLoader = $LevelLoader
@onready var camera: JuiceCamera = $Camera2D
@onready var hud: HudController = $HUD/Root

var network: WaterNetwork = null
var elapsed: float = 0.0
var paused: bool = false
var debug_visible: bool = false

var _culvert_toast_cooldown: float = 0.0


func _ready() -> void:
	Engine.time_scale = 1.0
	hud.pause_requested.connect(_toggle_pause)
	hud.restart_requested.connect(restart_level)
	if not level_loader.load_level(LEVEL_PATH):
		hud.show_toast("误", "关卡载入失败", "请查看调试面板或编辑器输出", true)
		return
	network = level_loader.network
	hud.set_level_info(network.chapter, network.level_name, network.objective)
	GameState.set_current_level(String(network.level_id))

	network.culvert_started.connect(_on_culvert_started)
	network.culvert_arrived.connect(_on_culvert_arrived)
	network.field_state_changed.connect(_on_field_state_changed)
	network.rice_milestone.connect(_on_rice_milestone)

	hud.show_toast("引", "引水入城", network.objective, false)


func _process(delta: float) -> void:
	if network != null and not paused:
		network.step(delta)
		elapsed += delta
	if _culvert_toast_cooldown > 0.0:
		_culvert_toast_cooldown = maxf(0.0, _culvert_toast_cooldown - delta)
	hud.update_runtime(network, elapsed)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if paused or network == null:
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			return
		var hit := level_loader.update_hover(get_global_mouse_position())
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if not hit.is_empty() else Input.CURSOR_ARROW)
		return

	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			if paused or network == null:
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

	if physical == KEY_P or physical == KEY_ESCAPE:
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if physical == KEY_R:
		restart_level()
		get_viewport().set_input_as_handled()
		return
	if physical == KEY_F3:
		_toggle_debug()
		get_viewport().set_input_as_handled()
		return
	if paused or network == null:
		return

	if physical == KEY_SPACE:
		_academy_stub()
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


func _activate_at(world_position: Vector2) -> void:
	var hit := level_loader.hit_test(world_position)
	if hit.is_empty():
		return
	var hit_type := str(hit.get("type", ""))
	var hit_id := StringName(str(hit.get("id", "")))
	match hit_type:
		"gate":
			_toggle_gate(hit_id)
		"valve":
			_toggle_valve(hit_id)
		"academy":
			_academy_stub()


func _toggle_gate(gate_id: StringName) -> void:
	if network == null:
		return
	var result := network.toggle_gate(gate_id)
	if result.is_empty():
		return
	var action := str(result.get("action", ""))
	if action == "sealed":
		hud.show_toast("封", "此门封存", "东西二门方为引水入城之本", true)
		return
	if action == "broken":
		hud.show_toast("破", "水门损毁", "需修复后方可开合", true)
		return

	var gate_name := str(result.get("gate_name", "水门"))
	if action == "open":
		if bool(result.get("surge", false)):
			var fury := bool(result.get("fury", false))
			camera.shake(15.0 if fury else 9.0, 0.34 if fury else 0.22)
			if fury:
				camera.hitstop(0.055)
			hud.show_toast(
				"澜" if fury else "流",
				"狂澜泄洪" if fury else "高压激流",
				"%s门开闸，积压水势倾泻而出" % gate_name,
				false
			)
		else:
			hud.show_toast("闸", "缓流开闸", "%s门水压尚浅，闭闸可继续蓄势" % gate_name, false)
	else:
		hud.show_toast("闸", "闭闸蓄压", "%s门水压渐涨，逾七成可借暗渠相济" % gate_name, false)


func _toggle_valve(valve_id: StringName) -> void:
	if network == null:
		return
	var result := network.toggle_valve(valve_id)
	if result.is_empty():
		return
	var valve_name := str(result.get("valve_name", "引水闸"))
	var action := str(result.get("action", ""))
	if action == "open":
		if int(result.get("extinguished", 0)) > 0:
			camera.shake(4.0, 0.16)
			hud.show_toast("灭", "活水灭火", "%s门引水成浪，田火尽熄" % valve_name, false)
		else:
			hud.show_toast("引", "引水润田", "%s门开启，活水入渠" % valve_name, false)
	else:
		hud.show_toast("闭", "闭阀防涝", "%s门闭合，水田自行排水" % valve_name, false)


func _academy_stub() -> void:
	if network == null or network.academy == null:
		return
	if network.academy.charge >= 100.0:
		hud.show_toast("令", "活水守望令", "四门满压与金盾护稻将在阶段二接入", false)
	else:
		hud.show_toast("书", "水车缓转", "稻田润泽可加快守望令蓄能", false)


func _toggle_pause() -> void:
	if network == null:
		return
	paused = not paused
	hud.set_paused(paused)
	if paused:
		level_loader.update_hover(Vector2(-10000.0, -10000.0))
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	else:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _toggle_debug() -> void:
	debug_visible = not debug_visible
	hud.set_debug_visible(debug_visible)


func restart_level() -> void:
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


func _on_culvert_started(_donor_id: StringName, _target_id: StringName, _path: PackedVector2Array) -> void:
	camera.shake(1.6, 0.1)


func _on_culvert_arrived(target_id: StringName, _amount: float, _path: PackedVector2Array) -> void:
	if _culvert_toast_cooldown > 0.0:
		return
	_culvert_toast_cooldown = 2.4
	var target_name := "低压水门"
	if network != null:
		var gate := network.get_gate(target_id)
		if gate != null:
			target_name = gate.display_name + "门"
	camera.shake(3.0, 0.14)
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
			hud.show_toast("旱", "%s干裂" % field_name, "开启对应引水闸，引活水润田", true)
		&"flood":
			hud.show_toast("涝", "%s涝淹" % field_name, "暂闭引水闸排水，谨防敌酋窥望露怯", true)
		&"fire":
			camera.shake(5.0, 0.2)
			hud.show_toast("火", "%s起火" % field_name, "立即开启引水闸，以活水灭火", true)
		&"healthy":
			if previous_state == &"dry" or previous_state == &"flood" or previous_state == &"fire":
				hud.show_toast("润", "%s转润" % field_name, "水田状态回稳，稻禾复生", false)


func _on_rice_milestone(tier: int) -> void:
	if tier >= 2:
		hud.show_toast("丰", "百亩稻浪金黄", "望田退敌之势渐成", false)
	else:
		hud.show_toast("穗", "稻浪拔节", "城内水田进入抽穗期", false)
