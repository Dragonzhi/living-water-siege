extends Node
## 开发期机制探针：不参与导出。
## 用法：godot --headless --path . res://tools/MechanicsProbe.tscn

func _ready() -> void:
	var file := FileAccess.open("res://data/levels/level_06.json", FileAccess.READ)
	var data: Dictionary = JSON.parse_string(file.get_as_text())
	file.close()
	var net := WaterNetwork.new()
	if not net.configure(data):
		print("PROBE configure failed: ", net.last_error)
		get_tree().quit(1)
		return

	# 1) 海雾抑火：点火免疫；已燃火在 2 秒内压灭。
	var field := net.get_field(net.field_order[0])
	var before_ignite := field.fire
	net.set_sea_fog(false, 0.6)
	var normal_ignite := net.ignite_field(field.id, 20.0)
	field.fire = 0.0
	field.moisture = 45.0
	net.set_sea_fog(true, 0.6)
	var fog_ignite := net.ignite_field(field.id, 20.0)
	field.fire = 80.0
	for i in range(20):
		net._step_fields(0.1)
	print("PROBE fog_ignite normal=", normal_ignite, " fog=", fog_ignite, " fire_after_2s=", field.fire)

	# 2) 蒸发减缓：同样 3 秒，无供水时雾天失水应约为晴天的 0.6 倍。
	for valve_id in net.valve_order:
		net.get_valve(valve_id).is_open = false
	var dry_field := net.get_field(net.field_order[1])
	dry_field.moisture = 60.0
	dry_field.fire = 0.0
	net.set_sea_fog(false, 0.6)
	for i in range(30):
		net._step_fields(0.1)
	var sunny_loss: float = 60.0 - dry_field.moisture
	dry_field.moisture = 60.0
	dry_field.fire = 0.0
	net.set_sea_fog(true, 0.6)
	for i in range(30):
		net._step_fields(0.1)
	var foggy_loss: float = 60.0 - dry_field.moisture
	print("PROBE evap sunny=", snappedf(sunny_loss, 0.01), " foggy=", snappedf(foggy_loss, 0.01), " ratio=", snappedf(foggy_loss / maxf(0.001, sunny_loss), 0.001))

	# 3) 动态海雾：1 秒相位可来回切换。
	var weather := WeatherFX.new()
	weather.network = net
	weather._sea_enabled = true
	weather._sea_mode = "dynamic"
	weather._sea_cycle = 1.0
	weather._sea_active = false
	weather._sea_timer = 1.0
	weather._step_sea(1.1)
	var fog_on := weather.is_sea_fog_active()
	weather._step_sea(1.1)
	var fog_off := not weather.is_sea_fog_active()
	print("PROBE dynamic on=", fog_on, " off=", fog_off)

	# 4) 双/三门错峰夹击：强制命中后应排入 1–2 艘异门敌船。
	var wave := WaveController.new()
	wave.setup(net, data)
	wave.play_time = 10.0
	wave.alive_count = 0
	wave.pincer_chance = 1.0
	wave.pincer_max_targets = 2
	wave._maybe_schedule_pincer(&"gate_east")
	print("PROBE pincer_pending=", wave._pending_spawns.size())
	for entry in wave._pending_spawns:
		print("PROBE pincer gate=", entry.get("gate"), " type=", entry.get("type"), " delay=", snappedf(float(entry.get("time", 0.0)), 0.01))

	# 5) 航速与蓄压核心数值。
	print("PROBE pressure_fill=", WaterNetwork.PRESSURE_FILL_RATE,
		" skiff=", EnemyBoat.SPECS[&"skiff"]["speed"],
		" ram=", EnemyBoat.SPECS[&"ram"]["speed"],
		" heavy=", EnemyBoat.SPECS[&"heavy"]["speed"],
		" fire=", EnemyBoat.SPECS[&"fire"]["speed"])
	get_tree().quit()
