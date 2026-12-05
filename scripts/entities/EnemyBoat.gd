class_name EnemyBoat
extends Node2D
## 敌船实体：快艇 / 撞船 / 楼船 / 火攻船。
## 行为、受损、撞门、火矢与溃退都在这里；生成与波次由 WaveController 统一调度。

signal gate_attacked(gate_id: StringName, damage: float, world_position: Vector2)
signal breach_occurred(gate_id: StringName, damage: float, world_position: Vector2)
signal fire_arrow_requested(from: Vector2, target: Vector2, field_id: StringName)
signal entry_warning(gate_id: StringName, world_position: Vector2)

const SPAWN_DISTANCE: float = 260.0
const ENTRY_WARNING_TIME: float = 1.2
const ENTRY_FADE_DISTANCE: float = 48.0
## 尾迹最远伸到船尾外约 12px；撤退回收时给船尾与尾迹留出余量。
const RIVER_MASK_REAR_MARGIN: float = 14.0

## 基准抵门耗时不再写死：GamePlay 从 GameConfig.enemies 读取后注入 setup()，
## 再按“河道末端 -> 水门”的实际距离换算速度，换河长时航行时间保持一致。

const SPECS := {
	&"skiff": {
		"name": "快艇", "hp": 52.0, "speed": 86.0, "dps": 6.0,
		"length": 30.0, "width": 13.0, "stop": 28.0, "armor": 0,
	},
	&"ram": {
		"name": "撞船", "hp": 145.0, "speed": 50.0, "dps": 13.0,
		"length": 43.0, "width": 19.0, "stop": 32.0, "armor": 1,
	},
	&"heavy": {
		"name": "楼船", "hp": 240.0, "speed": 37.0, "dps": 18.0,
		"length": 56.0, "width": 24.0, "stop": 40.0, "armor": 2,
	},
	&"fire": {
		"name": "火攻船", "hp": 68.0, "speed": 63.0, "dps": 4.0,
		"length": 35.0, "width": 15.0, "stop": 146.0, "armor": 0,
	},
}

var type: StringName = &"skiff"
var display_name: String = "快艇"
var gate: WaterNetwork.Gate = null
var network: WaterNetwork = null
var gate_id: StringName = &""
var is_raid: bool = false

var hp: float = 52.0
var max_hp: float = 52.0
var speed: float = 62.0
var target_travel_time: float = 0.0
var dps: float = 6.0
var length: float = 30.0
var width: float = 13.0
var stop_distance: float = 28.0

var lane: float = 0.0
var knockback: float = 0.0
var retreating: bool = false
var dead: bool = false
var hit_flash: float = 0.0
var wake_phase: float = 0.0
var speed_multiplier: float = 1.0
var fire_timer: float = 3.2
var fire_repeat_min: float = 5.4
var fire_repeat_max: float = 6.8
var entry_edge_distance: float = 0.0
var entry_warning_distance: float = 0.0
var entry_fade_distance: float = ENTRY_FADE_DISTANCE
var entry_alpha: float = 1.0
var entry_warning_sent: bool = false
var fog_visibility: float = 1.0
var fog_culled: bool = false
var armor_layers: int = 0
var surge_slow_timer: float = 0.0
var surge_slow_factor: float = 1.0

var _time: float = 0.0
var _ram_timer: float = 0.45


func setup(
	p_type: StringName,
	p_gate: WaterNetwork.Gate,
	p_network: WaterNetwork,
	p_is_raid: bool = false,
	p_lane: float = 0.0,
	p_spawn_distance: float = SPAWN_DISTANCE,
	p_travel_time: float = -1.0
) -> void:
	type = p_type
	gate = p_gate
	network = p_network
	gate_id = p_gate.id
	is_raid = p_is_raid
	lane = p_lane

	var spec_value: Variant = SPECS.get(type, SPECS[&"skiff"])
	var spec: Dictionary = spec_value
	display_name = str(spec.get("name", "快艇"))
	max_hp = float(spec.get("hp", 52.0))
	speed = float(spec.get("speed", 62.0))
	dps = float(spec.get("dps", 6.0))
	length = float(spec.get("length", 30.0))
	width = float(spec.get("width", 13.0))
	stop_distance = float(spec.get("stop", 28.0))
	armor_layers = int(spec.get("armor", 0))
	if is_raid:
		armor_layers = 0
		display_name = "突袭艇"
		speed = 116.0
		max_hp *= 0.86
	hp = max_hp
	fire_timer = randf_range(2.4, 4.2) if type == &"fire" else 0.0
	speed_multiplier = 1.0

	var perpendicular := Vector2(-gate.facing.y, gate.facing.x)
	var maybe_lane_limit: float = maxf(0.0, LevelLoader.RIVER_HALF_WIDTH - width * 0.5 - 3.0)
	lane = clampf(lane, -maybe_lane_limit, maybe_lane_limit)
	var spawn_distance: float = p_spawn_distance if p_spawn_distance > 0.0 else SPAWN_DISTANCE
	target_travel_time = p_travel_time
	if target_travel_time > 0.0:
		# 真实速度 = 河道末端到水门的距离 / 目标抵门秒数。
		speed = maxf(8.0, spawn_distance / target_travel_time)
	position = gate.position + gate.facing * spawn_distance + perpendicular * lane
	z_index = 28
	entry_edge_distance = 0.0
	entry_warning_distance = 0.0
	entry_alpha = 1.0
	surge_slow_timer = 0.0
	surge_slow_factor = 1.0
	_ram_timer = 0.45
	queue_redraw()


func rebase_speed(spawn_distance: float) -> void:
	## 横竖屏切换导致河长变化时，重算速度以保持同一抵门秒数。
	if target_travel_time <= 0.0:
		return
	speed = maxf(8.0, spawn_distance / target_travel_time)


func configure_entry(
	edge_distance: float,
	fade_distance: float = ENTRY_FADE_DISTANCE,
	warning_distance: float = -1.0
) -> void:
	entry_edge_distance = maxf(0.0, edge_distance)
	entry_warning_distance = entry_edge_distance if warning_distance < 0.0 else maxf(0.0, warning_distance)
	entry_fade_distance = maxf(0.4, fade_distance)
	entry_warning_sent = false
	entry_alpha = 0.0 if entry_edge_distance > 0.0 else 1.0
	_refresh_visibility()


func configure_fire_timing(options: Dictionary) -> void:
	if options.has("first_shot_min") or options.has("first_shot_max"):
		var first_min := maxf(0.1, float(options.get("first_shot_min", 2.4)))
		var first_max := maxf(first_min, float(options.get("first_shot_max", 4.2)))
		fire_timer = randf_range(first_min, first_max)
	fire_repeat_min = maxf(0.1, float(options.get("repeat_min", 5.4)))
	fire_repeat_max = maxf(fire_repeat_min, float(options.get("repeat_max", 6.8)))


func get_time_to_visible_edge() -> float:
	if gate == null or entry_edge_distance <= 0.0:
		return 0.0
	var distance_out: float = (position - gate.position).dot(gate.facing)
	var remain: float = maxf(0.0, distance_out - entry_edge_distance)
	var current_speed: float = maxf(1.0, speed * speed_multiplier * _slow_multiplier())
	return remain / current_speed


func step(delta: float) -> void:
	if dead or gate == null:
		return
	_time += delta
	wake_phase += delta * 8.5
	hit_flash = maxf(0.0, hit_flash - delta)
	surge_slow_timer = maxf(0.0, surge_slow_timer - delta)

	if retreating:
		# 不强行把 entry_alpha 拉回 1：刚在河口露头就遭遇胜利的船保持原可见度，
		# 避免只露出半截船尾又突然整船显形；已在河内的船本来就是 1.0。
		_refresh_visibility()
		position += gate.facing * 195.0 * delta
		return

	if knockback > 5.0:
		entry_alpha = 1.0
		_refresh_visibility()
		position += gate.facing * knockback * delta
		knockback *= pow(0.02, delta)
		return

	var distance_out: float = (position - gate.position).dot(gate.facing)
	var current_speed := speed * speed_multiplier * _slow_multiplier()
	if gate.is_open and gate.pressure > 18.0:
		var slowdown: float = 0.35 if type == &"ram" else 0.6
		current_speed *= maxf(0.28, 1.0 - (gate.pressure / 100.0) * slowdown)
	_update_entry_visual(distance_out, current_speed)
	_refresh_visibility()

	if type == &"fire" and distance_out <= stop_distance:
		# 火攻船在射程外停船抛射火矢
		fire_timer -= delta
		if fire_timer <= 0.0:
			fire_timer = randf_range(fire_repeat_min, fire_repeat_max)
			var target_field := _pick_fire_target()
			if target_field != null:
				fire_arrow_requested.emit(position, target_field.center(), target_field.id)
		return

	if distance_out > stop_distance:
		position -= gate.facing * current_speed * delta
		return

	if gate.is_open:
		var breach_damage: float = 16.0
		if type == &"ram":
			breach_damage = 28.0
		elif type == &"heavy":
			breach_damage = 38.0
		network.damage_gate(gate_id, breach_damage)
		breach_occurred.emit(gate_id, breach_damage, position)
		dead = true
	else:
		_ram_timer -= delta
		if _ram_timer <= 0.0:
			_ram_timer = 1.15
			network.damage_gate(gate_id, dps)
			gate_attacked.emit(gate_id, dps, position)


func _update_entry_visual(distance_out: float, current_speed: float) -> void:
	if entry_edge_distance <= 0.0:
		entry_alpha = 1.0
		return
	var remain: float = distance_out - entry_edge_distance
	if remain <= 0.0:
		entry_alpha = 1.0
		return
	var speed_now: float = maxf(4.0, current_speed)
	var time_to_edge: float = remain / speed_now
	# 全程按世界距离渐显：在 river_fade_length 内从 0 平滑到 1，
	# 与水面末端的入纸淡出同相位，不受航速/帧率影响。
	var raw: float = clampf(1.0 - remain / maxf(0.4, entry_fade_distance), 0.0, 1.0)
	entry_alpha = raw * raw * (3.0 - 2.0 * raw)
	if not entry_warning_sent and time_to_edge <= ENTRY_WARNING_TIME:
		entry_warning_sent = true
		var perpendicular := Vector2(-gate.facing.y, gate.facing.x)
		var edge_position := gate.position + gate.facing * entry_warning_distance + perpendicular * lane * 0.35
		entry_warning.emit(gate_id, edge_position)


func _pick_fire_target() -> WaterNetwork.Field:
	if network == null:
		return null
	var best: WaterNetwork.Field = null
	var best_score := INF
	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field == null:
			continue
		var distance := position.distance_to(field.center())
		var dryness: float = 100.0 - field.moisture
		var score: float = distance - dryness * 0.85 + field.fire * 14.0
		if score < best_score:
			best_score = score
			best = field
	return best


func set_fog_visibility(value: float) -> void:
	fog_visibility = clampf(value, 0.0, 1.0)
	_refresh_visibility()


func set_fog_culled(value: bool) -> void:
	## 仅用于“完全没入第三层厚雾”时的绘制剔除；不参与 alpha 计算。
	## 光标 / 泄洪浪 / 河灯接近时由 WeatherFX 立即置回 false，避免拨雾后船还隐身。
	fog_culled = value
	_refresh_visibility()


func _refresh_visibility() -> void:
	var alpha: float = clampf(entry_alpha * fog_visibility, 0.0, 1.0)
	modulate.a = alpha
	# 入场淡出 / 夜雾低可见度时直接停绘，省掉整艘船的 20+ draw；
	# 阈值压到 0.04，让河道末端的 alpha 0→1 渐显真正连续，不出现“突然冒出”。
	# 海雾不再压 alpha，只由 fog_culled 在完全被厚雾盖住时剔除，拨雾即恢复。
	visible = alpha > 0.04 and not fog_culled


func _slow_multiplier() -> float:
	return surge_slow_factor if surge_slow_timer > 0.0 else 1.0


func resolve_surge(tier: int, knockback_force: float) -> Dictionary:
	## 三级浪潮的硬分化都收在这里：
	## 1 级：轻舟轻伤，重甲只减速不破甲；
	## 2 级：秒沉轻舟，重甲破一层甲并大击退；
	## 3 级：无视护甲，直接冲沉沿途一切敌舟。
	var result := {
		"sunk": false,
		"armor_broken": false,
		"blocked": false,
		"slowed": false,
		"damage": 0.0,
	}
	if dead:
		return result

	if tier >= 3:
		result["damage"] = hp
		result["armor_broken"] = armor_layers > 0
		armor_layers = 0
		hp = 0.0
		dead = true
		result["sunk"] = true
		hit_flash = 0.4
		return result

	if tier <= 1:
		if armor_layers > 0:
			# 重甲船被浅浪拍中：只短暂减速，弹出“浪弱难破甲”反馈。
			surge_slow_timer = 2.6
			surge_slow_factor = 0.70 if type == &"heavy" else 0.76
			result["blocked"] = true
			result["slowed"] = true
			hit_flash = 0.10
			return result
		var light_damage := 24.0
		hp -= light_damage
		result["damage"] = light_damage
		hit_flash = 0.22
		knockback = maxf(knockback, knockback_force * 0.82)
		if hp <= 0.0:
			hp = 0.0
			dead = true
			result["sunk"] = true
		return result

	# 2 级急流
	if armor_layers > 0:
		armor_layers -= 1
		result["armor_broken"] = true
		var armored_damage := minf(hp, 55.0)
		hp -= armored_damage
		result["damage"] = armored_damage
		hit_flash = 0.3
		knockback = maxf(knockback, knockback_force * 0.92)
	else:
		var heavy_damage := 130.0
		hp -= heavy_damage
		result["damage"] = heavy_damage
		hit_flash = 0.3
		knockback = maxf(knockback, knockback_force)
	if hp <= 0.0:
		hp = 0.0
		dead = true
		result["sunk"] = true
	return result


func set_retreating(value: bool) -> void:
	retreating = value
	if value:
		knockback = 0.0


func set_river_mask_material(value: ShaderMaterial) -> void:
	## 共享河道末端羽化材质：船体、尾迹与血条按世界坐标一起逐像素淡出。
	material = value


func get_body_radius() -> float:
	return maxf(length, width) * 0.5


func _draw() -> void:
	if dead or gate == null:
		return

	var outward: Vector2 = gate.facing if retreating else -gate.facing
	var angle: float = atan2(outward.y, outward.x)
	draw_set_transform(Vector2.ZERO, angle, Vector2(1.12, 1.12))
	_draw_hull()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_health_bar()


func _draw_hull() -> void:
	var half_len: float = length * 0.5
	var half_w: float = width * 0.5
	var hull := PackedVector2Array([
		Vector2(half_len, 0.0),
		Vector2(half_len * 0.28, -half_w),
		Vector2(-half_len * 0.7, -half_w * 0.92),
		Vector2(-half_len, -half_w * 0.42),
		Vector2(-half_len, half_w * 0.42),
		Vector2(-half_len * 0.7, half_w * 0.92),
		Vector2(half_len * 0.28, half_w),
	])

	# 尾迹：两条同色水线合并为一次 draw_multiline。
	var wake_alpha: float = (0.3 if not retreating else 0.45) * (0.3 + entry_alpha * 0.7)
	var wake_lines := PackedVector2Array()
	for i in range(2):
		var y: float = -half_w * 0.42 + float(i) * half_w * 0.84
		var stretch: float = 7.0 + sin(wake_phase + float(i) * 1.7) * 3.0
		wake_lines.append(Vector2(-half_len - 2.0, y))
		wake_lines.append(Vector2(-half_len - stretch, y + sin(wake_phase * 1.3 + float(i)) * 1.5))
	draw_multiline(wake_lines, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, wake_alpha), 1.2, true)

	# 破雾入场：船头分水纹随可见度渐强
	var bow_alpha: float = 0.08 + entry_alpha * 0.34
	for i in range(2):
		var bow_radius: float = half_w * (0.8 + float(i) * 0.38)
		draw_arc(
			Vector2(half_len * 0.62, 0.0),
			bow_radius,
			-0.72,
			0.72,
			12,
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, bow_alpha * (1.0 - float(i) * 0.38)),
			1.1,
			true
		)

	# 硬投影 + 船舷厚度 + 甲板
	var shadow := PackedVector2Array()
	for p in hull:
		shadow.append(p + Vector2(3.5, 5.0))
	draw_colored_polygon(shadow, ThemePalette.SHADOW)

	var side := PackedVector2Array()
	for p in hull:
		side.append(p + Vector2(0.0, 3.0))
	draw_colored_polygon(side, ThemePalette.WOOD_DARK)
	side.append(side[0])
	draw_polyline(side, ThemePalette.INK, 1.4, true)

	var deck_color := ThemePalette.WOOD_LIGHT
	if type == &"ram":
		deck_color = ThemePalette.WALL_TOP
	elif type == &"heavy":
		deck_color = ThemePalette.WOOD
	elif type == &"fire":
		deck_color = ThemePalette.WOOD
	draw_colored_polygon(hull, deck_color)
	hull.append(hull[0])
	draw_polyline(hull, ThemePalette.INK, 1.8, true)

	# 甲板木纹：三道同色板缝合并为一次 draw_multiline。
	var plank_lines := PackedVector2Array()
	for i in range(3):
		var x: float = -half_len * 0.5 + float(i) * half_len * 0.45
		plank_lines.append(Vector2(x, -half_w * 0.58))
		plank_lines.append(Vector2(x, half_w * 0.58))
	draw_multiline(plank_lines, ThemePalette.with_alpha(ThemePalette.WOOD_DARK, 0.38), 1.0, true)

	# 重甲船的暗铁护甲片：层数正是 2 级急流可击碎的对象。
	for i in range(armor_layers):
		var plate_x: float = half_len * 0.46 - float(i) * 8.0
		var plate := Rect2(plate_x, -half_w * 0.68, 5.0, half_w * 1.36)
		draw_rect(plate, Color("#2E383F"))
		draw_rect(plate, Color("#0B1115"), false, 0.8)
		draw_line(
			Vector2(plate.position.x + 1.2, plate.position.y + 2.0),
			Vector2(plate.position.x + 1.2, plate.end.y - 2.0),
			Color(0.38, 0.45, 0.49, 0.72),
			0.7,
			true
		)
		draw_circle(Vector2(plate.get_center().x, plate.position.y + 2.2), 0.9, Color("#9AA4A8"))
		draw_circle(Vector2(plate.get_center().x, plate.end.y - 2.2), 0.9, Color("#9AA4A8"))

	# 撞角
	if type == &"ram":
		var ram := PackedVector2Array([
			Vector2(half_len + 6.0, 0.0),
			Vector2(half_len - 2.0, -half_w * 0.52),
			Vector2(half_len - 2.0, half_w * 0.52),
		])
		draw_colored_polygon(ram, ThemePalette.INK)
		ram.append(ram[0])
		draw_polyline(ram, ThemePalette.CRIMSON_DEEP, 1.2, true)

	# 楼船二层女墙
	if type == &"heavy":
		var castle := Rect2(-half_len * 0.28, -half_w * 0.78, half_len * 0.56, half_w * 1.56)
		DrawKit.slab(
			self,
			castle,
			ThemePalette.WALL_TOP,
			ThemePalette.WALL_SIDE,
			ThemePalette.INK,
			4.0,
			2.0,
			Vector2(3.0, 4.0)
		)
		for i in range(4):
			var notch_x: float = castle.position.x + 4.0 + float(i) * (castle.size.x - 10.0) / 3.0
			draw_rect(Rect2(notch_x, castle.position.y + 2.0, 5.0, 3.0), ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.7))
		draw_rect(Rect2(castle.position.x + 5.0, castle.position.y + 7.0, 7.0, 7.0), ThemePalette.with_alpha(ThemePalette.NIGHT_EMBER, 0.55))

	# 桅杆与敌旗
	var mast := Vector2(-1.0, 0.0)
	draw_circle(mast, 2.2, ThemePalette.WOOD_DARK)
	var flutter: float = sin(_time * 8.0 + wake_phase) * 1.6
	var flag := PackedVector2Array([
		Vector2(-2.0, -1.0),
		Vector2(-11.0, -3.8 + flutter),
		Vector2(-8.0, 0.0),
		Vector2(-12.0, 3.0 + flutter),
		Vector2(-2.0, 1.8),
	])
	# 敌船统一暗黑 / 枯灰破帆，旗帜只用惨白浪刃点缀，不与朱砂印泥撞色。
	var flag_color := Color("#232E35")
	if type == &"heavy":
		flag_color = Color("#1A242A")
	elif type == &"fire":
		flag_color = Color("#2E2D27")
	elif is_raid:
		flag_color = Color("#303336")
	draw_colored_polygon(flag, flag_color)
	flag.append(flag[0])
	draw_polyline(flag, Color("#0B1115"), 0.9, true)
	var emblem := Color(0.82, 0.80, 0.72, 0.70)
	draw_line(Vector2(-4.8, -1.6), Vector2(-8.4, -0.4), emblem, 0.7, true)
	draw_line(Vector2(-4.6, 1.2), Vector2(-7.6, 1.8), Color(emblem.r, emblem.g, emblem.b, 0.42), 0.6, true)
	if is_raid:
		draw_circle(Vector2(-6.0, 0.0), 1.1, Color(0.86, 0.84, 0.76, 0.85))

	if type == &"fire":
		var brazier := Vector2(4.0, 0.0)
		draw_circle(brazier, 3.2, ThemePalette.with_alpha(ThemePalette.AMBER, 0.28))
		draw_circle(brazier, 1.8, ThemePalette.AMBER_LIGHT)

	if hit_flash > 0.0:
		var flash_alpha: float = clampf(hit_flash / 0.28, 0.0, 1.0) * 0.55
		var flash := PackedVector2Array()
		for p in hull:
			flash.append(p)
		draw_colored_polygon(flash, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, flash_alpha))


func _draw_health_bar() -> void:
	if retreating or entry_alpha < 0.55:
		return
	# 满血时不画 4 段血条：大波次下可省 40+ draw，受伤后血条立刻出现。
	if hp >= max_hp - 0.05 and hit_flash <= 0.0:
		return
	var rect := Rect2(-16.0, -24.0, 32.0, 4.0)
	draw_rect(Rect2(rect.position + Vector2(1.0, 2.0), rect.size), ThemePalette.with_alpha(ThemePalette.INK, 0.28))
	draw_rect(rect, ThemePalette.with_alpha(ThemePalette.INK, 0.82))
	var ratio: float = clampf(hp / maxf(0.01, max_hp), 0.0, 1.0)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * ratio, rect.size.y)), ThemePalette.CRIMSON)
	draw_rect(rect, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.5), false, 1.0)
