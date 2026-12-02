class_name WaterNetwork
extends RefCounted
## 数据驱动的永昌堡水网拓扑。
## 节点：gate / valve / field / academy
## 边：culvert（暗渠）/ feeder（门→闸供水）/ canal（闸→田水渠）
## 模拟与表现分离：本类只负责数值与事件，实体脚本只负责把状态画成沙盘。

signal gate_toggled(gate_id: StringName, is_open: bool, pressure: float)
signal valve_toggled(valve_id: StringName, is_open: bool)
signal surge_requested(gate_id: StringName, power: float, tier: int, pressure: float)
signal culvert_started(donor_id: StringName, target_id: StringName, path: PackedVector2Array)
signal culvert_arrived(target_id: StringName, amount: float, path: PackedVector2Array)
signal field_state_changed(field_id: StringName, previous_state: StringName, new_state: StringName)
signal field_extinguished(field_id: StringName)
signal field_ignited(field_id: StringName, amount: float)
signal rice_milestone(tier: int)
signal gate_damaged(gate_id: StringName, amount: float, durability: float)
signal gate_destroyed(gate_id: StringName)
signal guardian_order_cast
signal academy_charge_pulse(origin: Vector2, amount: float, kind: StringName)

const CULVERT_CHECK_INTERVAL: float = 1.15
const CULVERT_TRANSFER_DURATION: float = 0.72
## 单次放浪的开闸→回闭视觉脉冲；水门平时始终闭闸蓄压，不再保留常开态。
const GATE_PULSE_DURATION: float = 0.36

## 以下手感数值由 GameConfig 统一注入；单关 JSON 的 "water_network" /
## "field_and_academy" 显式字段可覆盖全局。
var culvert_trigger: float = 72.0
var culvert_transfer_amount: float = 14.0
var culvert_min_donor: float = 58.0
var pressure_fill_rate: float = 8.7
var surge_thresholds: Array[float] = [30.0, 55.0, 80.0]

var field_evap_rate: float = 3.6
var field_initial_water: float = 36.0
var field_initial_grace: float = 2.0
const FIELD_GRACE_EVAP_MULT: float = 0.35
const FIELD_POUR_BASE: float = 4.2
const FIELD_POUR_PRESSURE: float = 0.135
var field_safe_min: float = 25.0
var field_safe_max: float = 78.0
const FIELD_GROW_RATE: float = 1.55
const FIELD_FLOOD_DECAY: float = 0.75
const FIELD_DRY_DECAY: float = 0.85
const FIELD_FIRE_DECAY: float = 2.6
var guardian_shield_duration: float = 6.0
var guardian_pressure_bonus: float = 35.0
var guardian_repair_ratio: float = 0.12
const SHIELD_GROWTH_MULT: float = 1.6
var fog_evap_mult: float = 0.6

const ACADEMY_PULSE_INTERVAL: float = 1.2
const ACADEMY_PULSE_PER_FIELD: float = 2.0
const ACADEMY_SINK_CHARGE: float = 7.0

const KEY_CULVERT_TRANSFERS := "culvert_transfers"
const KEY_GATE_TOGGLES := "gate_toggles"


class Gate:
	var id: StringName = &""
	var display_name: String = ""
	var full_name: String = ""
	var shortcut: String = ""
	var position: Vector2 = Vector2.ZERO
	var facing: Vector2 = Vector2.RIGHT
	var enabled: bool = true
	var is_open: bool = false
	var pressure: float = 50.0
	var durability: float = 100.0
	var max_durability: float = 100.0
	var threat: float = 0.0
	var open_anim: float = 0.0
	var hit_flash: float = 0.0
	var surge_anim: float = 0.0
	var culvert_glow: float = 0.0
	var repairing: bool = false
	var hovered: bool = false
	## 按下 W/A/S/D 后 0.6 秒的键位印确认闪光。
	var shortcut_pulse: float = 0.0
	## 单次放浪的开闸视觉脉冲；归零后门体自动回闭。
	var surge_pulse: float = 0.0
	## 水压不足时的一次轻颤。
	var deny_pulse: float = 0.0


class Valve:
	var id: StringName = &""
	var display_name: String = ""
	var shortcut: String = ""
	var position: Vector2 = Vector2.ZERO
	var is_open: bool = true
	var open_anim: float = 1.0
	var glow: float = 0.0
	var hovered: bool = false
	var shortcut_pulse: float = 0.0


class Field:
	var id: StringName = &""
	var display_name: String = ""
	var rect: Rect2 = Rect2()
	var moisture: float = 50.0
	var maturity: float = 16.0
	var fire: float = 0.0
	var state: StringName = &"healthy"
	var valve_ids: Array[StringName] = []
	var splash_glow: float = 0.0
	var inspect_flash: float = 0.0
	var inspect_pass: bool = true

	func center() -> Vector2:
		return rect.get_center()


class Academy:
	var id: StringName = &"academy"
	var display_name: String = "十三进士书院"
	var position: Vector2 = Vector2.ZERO
	var charge: float = 36.0
	var enabled: bool = true
	var hovered: bool = false
	var shortcut_pulse: float = 0.0


class Edge:
	var type: StringName = &"canal"
	var from_id: StringName = &""
	var to_id: StringName = &""
	var weight: float = 1.0
	var bidirectional: bool = false


class Transfer:
	var donor_id: StringName = &""
	var target_id: StringName = &""
	var path: PackedVector2Array = PackedVector2Array()
	var progress: float = 0.0
	var duration: float = 0.72
	var amount: float = 14.0


# ---------------------------------------------------------------------------
# 关卡元信息
# ---------------------------------------------------------------------------
var level_id: StringName = &""
var level_name: String = ""
var chapter: String = ""
var theme_mode: StringName = &"day"
var objective: String = ""
var quote: String = ""
var world_size: Vector2 = Vector2(1280.0, 720.0)
var fort_center: Vector2 = Vector2(640.0, 372.0)
var fort_half: Vector2 = Vector2(300.0, 250.0)
var wall_thickness: float = 22.0
var mode: StringName = &"story"
var morale_max: float = 100.0
var repair_enabled: bool = false
var repair_threshold: float = 55.0
var repair_rate: float = 2.0

# ---------------------------------------------------------------------------
# 拓扑与模拟状态
# ---------------------------------------------------------------------------
var gates: Dictionary = {}
var gate_order: Array[StringName] = []
var valves: Dictionary = {}
var valve_order: Array[StringName] = []
var fields: Dictionary = {}
var field_order: Array[StringName] = []
var academy: Academy = null

var tide_pressure_mult: float = 1.0
var tide_pour_mult: float = 1.0
var tide_evap_mult: float = 1.0
var sea_fog_active: bool = false
var sea_fog_evap_mult: float = 0.6
var sea_fog_fire_decay: float = 45.0
var rice_shield_timer: float = 0.0

var stats: Dictionary = {
	KEY_CULVERT_TRANSFERS: 0,
	KEY_GATE_TOGGLES: 0,
	"ships_sunk": 0,
	"deter_count": 0,
}

var last_error: String = ""

var _edges: Array[Edge] = []
var _transfers: Array[Transfer] = []
var _valve_fields: Dictionary = {}
var _ring_rect: Rect2 = Rect2()
var _gate_ring_t: Dictionary = {}
var _time: float = 0.0
var _culvert_timer: float = 0.6
var _academy_pulse_timer: float = 0.6
var _field_grace_timer: float = 0.0
var _rice_tier: int = 0
var _healthy_count: int = 0


func _init() -> void:
	_ring_rect = Rect2(
		fort_center - fort_half + Vector2(30.0, 30.0),
		fort_half * 2.0 - Vector2(60.0, 60.0)
	)


# ---------------------------------------------------------------------------
# 配置与解析
# ---------------------------------------------------------------------------
func configure(data: Dictionary) -> bool:
	reset_state()
	if data.is_empty():
		last_error = "关卡 JSON 为空"
		return false
	_apply_config(data)
	_field_grace_timer = field_initial_grace

	level_id = StringName(str(data.get("id", "level_01")))
	level_name = str(data.get("name", "未命名关卡"))
	chapter = str(data.get("chapter", ""))
	theme_mode = StringName(str(data.get("theme_mode", "day")))
	objective = str(data.get("objective", ""))
	quote = str(data.get("quote", ""))
	mode = StringName(str(data.get("mode", "story")))
	morale_max = maxf(1.0, float(data.get("morale_max", 100.0)))

	var repair: Dictionary = _as_dict(data.get("repair", {}))
	repair_enabled = bool(repair.get("enabled", false))
	repair_threshold = clampf(float(repair.get("pressure_threshold", 55.0)), 0.0, 100.0)
	repair_rate = maxf(0.0, float(repair.get("rate", 2.0)))

	var world: Dictionary = _as_dict(data.get("world", {}))
	if not world.is_empty():
		world_size = Vector2(
			float(world.get("width", world_size.x)),
			float(world.get("height", world_size.y))
		)

	var fort: Dictionary = _as_dict(data.get("fort", {}))
	if not fort.is_empty():
		fort_center = _vec2(fort.get("center", [640.0, 372.0]), fort_center)
		fort_half = _vec2(fort.get("half_size", [300.0, 250.0]), fort_half)
		wall_thickness = float(fort.get("wall_thickness", wall_thickness))

	_ring_rect = Rect2(
		fort_center - fort_half + Vector2(30.0, 30.0),
		fort_half * 2.0 - Vector2(60.0, 60.0)
	)

	for node_value in _as_array(data.get("nodes", [])):
		if not (node_value is Dictionary):
			continue
		var entry: Dictionary = node_value
		var node_type := StringName(str(entry.get("type", "")))
		match node_type:
			&"gate":
				_parse_gate(entry)
			&"valve":
				_parse_valve(entry)
			&"field":
				_parse_field(entry)
			&"academy":
				_parse_academy(entry)

	if gates.is_empty():
		last_error = "关卡没有可用水门节点"
		return false
	if fields.is_empty():
		last_error = "关卡没有水田节点"
		return false

	for edge_value in _as_array(data.get("edges", [])):
		if not (edge_value is Dictionary):
			continue
		var edge_entry: Dictionary = edge_value
		var edge := _parse_edge(edge_entry)
		if edge == null:
			continue
		_edges.append(edge)
		if edge.type == &"canal":
			var field := get_field(edge.to_id)
			if field != null:
				if not field.valve_ids.has(edge.from_id):
					field.valve_ids.append(edge.from_id)

	for field_id in field_order:
		var field := get_field(field_id)
		if field != null:
			field.state = _compute_field_state(field)

	_rebuild_ring_positions()
	last_error = ""
	return true


func _apply_config(data: Dictionary) -> void:
	## 全局默认值来自 GameConfig；本关 JSON 的显式字段优先。
	var water: Dictionary = _as_dict(data.get("water_network", {}))
	culvert_trigger = clampf(
		float(water.get("canal_transfer_threshold", GameConfig.water("canal_transfer_threshold", 72.0))),
		0.0, 100.0
	)
	culvert_transfer_amount = maxf(
		0.0, float(water.get("canal_transfer_amount", GameConfig.water("canal_transfer_amount", 14.0)))
	)
	culvert_min_donor = clampf(
		float(water.get("canal_donor_min", GameConfig.water("canal_donor_min", 58.0))),
		0.0, 100.0
	)
	pressure_fill_rate = maxf(
		0.0, float(water.get("base_pressure_rate", GameConfig.water("base_pressure_rate", 8.7)))
	)
	_read_thresholds(water.get("surge_thresholds", GameConfig.water("surge_thresholds", [30.0, 55.0, 80.0])))

	var field_cfg: Dictionary = _as_dict(data.get("field_and_academy", {}))
	field_safe_min = clampf(
		float(field_cfg.get("safe_water_min", GameConfig.field("safe_water_min", 25.0))), 0.0, 100.0
	)
	field_safe_max = clampf(
		float(field_cfg.get("safe_water_max", GameConfig.field("safe_water_max", 78.0))), 0.0, 100.0
	)
	if field_safe_max <= field_safe_min:
		field_safe_max = minf(100.0, field_safe_min + 1.0)
	field_initial_water = clampf(
		float(field_cfg.get("initial_water_level", GameConfig.field("initial_water_level", 36.0))),
		0.0, 100.0
	)
	field_initial_grace = maxf(
		0.0, float(field_cfg.get("initial_water_grace_sec", GameConfig.field("initial_water_grace_sec", 2.0)))
	)
	field_evap_rate = maxf(
		0.0, float(field_cfg.get("base_evap_rate", GameConfig.field("base_evap_rate", 3.6)))
	)
	fog_evap_mult = clampf(
		float(field_cfg.get("fog_evap_mult", GameConfig.field("fog_evap_mult", 0.6))), 0.1, 1.0
	)
	guardian_pressure_bonus = maxf(
		0.0, float(field_cfg.get("blessing_pressure_bonus", GameConfig.field("blessing_pressure_bonus", 35.0)))
	)
	guardian_shield_duration = maxf(
		0.1, float(field_cfg.get("blessing_duration_sec", GameConfig.field("blessing_duration_sec", 6.0)))
	)
	guardian_repair_ratio = maxf(
		0.0,
		float(field_cfg.get("blessing_repair_bonus", GameConfig.field("blessing_repair_bonus", 12.0))) / 100.0
	)


func _read_thresholds(raw: Variant) -> void:
	var fallback: Array[float] = [30.0, 55.0, 80.0]
	if raw is Array:
		var source: Array = raw
		for i in range(mini(source.size(), surge_thresholds.size())):
			surge_thresholds[i] = clampf(float(source[i]), 0.0, 100.0)
	else:
		surge_thresholds.assign(fallback)


func reset_state() -> void:
	gates.clear()
	gate_order.clear()
	valves.clear()
	valve_order.clear()
	fields.clear()
	field_order.clear()
	_valve_fields.clear()
	_edges.clear()
	_transfers.clear()
	_gate_ring_t.clear()
	academy = null
	level_id = &""
	level_name = ""
	chapter = ""
	theme_mode = &"day"
	objective = ""
	quote = ""
	mode = &"story"
	morale_max = 100.0
	repair_enabled = false
	repair_threshold = 55.0
	repair_rate = 2.0
	tide_pressure_mult = 1.0
	tide_pour_mult = 1.0
	tide_evap_mult = 1.0
	sea_fog_active = false
	sea_fog_evap_mult = 0.6
	sea_fog_fire_decay = 45.0
	rice_shield_timer = 0.0
	_time = 0.0
	_culvert_timer = 0.6
	_academy_pulse_timer = 0.6
	_field_grace_timer = 0.0
	_rice_tier = 0
	_healthy_count = 0
	last_error = ""
	stats = {
		KEY_CULVERT_TRANSFERS: 0,
		KEY_GATE_TOGGLES: 0,
		"ships_sunk": 0,
		"deter_count": 0,
	}


func _parse_gate(entry: Dictionary) -> void:
	var id := StringName(str(entry.get("id", "")))
	if id == &"":
		return
	var gate := Gate.new()
	gate.id = id
	gate.display_name = str(entry.get("name", str(id)))
	gate.full_name = str(entry.get("full_name", gate.display_name + "门"))
	gate.shortcut = str(entry.get("shortcut", "")).to_upper()
	gate.position = _node_position(entry)
	gate.facing = _vec2(entry.get("facing", [0.0, -1.0]), Vector2.UP).normalized()
	gate.enabled = bool(entry.get("enabled", true))
	## 四门平时始终闭闸蓄压；"open" 仅保留为旧数据兼容字段，不再生效。
	gate.is_open = false
	gate.pressure = clampf(float(entry.get("pressure", 50.0)), 0.0, 100.0)
	gate.max_durability = maxf(1.0, float(entry.get("max_durability", 100.0)))
	gate.durability = clampf(float(entry.get("durability", gate.max_durability)), 0.0, gate.max_durability)
	gate.open_anim = 1.0 if gate.is_open else 0.0
	gates[id] = gate
	gate_order.append(id)


func _parse_valve(entry: Dictionary) -> void:
	var id := StringName(str(entry.get("id", "")))
	if id == &"":
		return
	var valve := Valve.new()
	valve.id = id
	valve.display_name = str(entry.get("name", str(id)))
	valve.shortcut = str(entry.get("shortcut", "")).to_upper()
	valve.position = _node_position(entry)
	## 全关卡开局默认闭阀：先由玩家主动开闸引水，避免开局稻田自动满水。
	valve.is_open = bool(entry.get("open", false))
	valve.open_anim = 1.0 if valve.is_open else 0.0
	valves[id] = valve
	valve_order.append(id)


func _parse_field(entry: Dictionary) -> void:
	var id := StringName(str(entry.get("id", "")))
	if id == &"":
		return
	var field := Field.new()
	field.id = id
	field.display_name = str(entry.get("name", str(id)))
	field.rect = _rect_from(entry)
	field.moisture = clampf(float(entry.get("moisture", field_initial_water)), 0.0, 100.0)
	field.maturity = clampf(float(entry.get("maturity", 16.0)), 0.0, 100.0)
	field.fire = clampf(float(entry.get("fire", 0.0)), 0.0, 100.0)
	fields[id] = field
	field_order.append(id)


func _parse_academy(entry: Dictionary) -> void:
	var node := Academy.new()
	node.id = StringName(str(entry.get("id", "academy")))
	node.display_name = str(entry.get("name", "十三进士书院"))
	node.position = _node_position(entry)
	node.charge = clampf(float(entry.get("charge", 36.0)), 0.0, 100.0)
	node.enabled = bool(entry.get("enabled", true))
	academy = node


func _parse_edge(entry: Dictionary) -> Edge:
	var edge := Edge.new()
	edge.type = StringName(str(entry.get("type", "")))
	edge.from_id = StringName(str(entry.get("from", "")))
	edge.to_id = StringName(str(entry.get("to", "")))
	edge.weight = maxf(0.001, float(entry.get("weight", 1.0)))
	edge.bidirectional = bool(entry.get("bidirectional", false))

	match edge.type:
		&"culvert":
			if not gates.has(edge.from_id) or not gates.has(edge.to_id):
				push_warning("忽略引用了不存在水门的暗渠边：%s" % str(entry))
				return null
		&"feeder":
			if not gates.has(edge.from_id) or not valves.has(edge.to_id):
				push_warning("忽略无效供水边：%s" % str(entry))
				return null
		&"canal":
			if not (valves.has(edge.from_id) or gates.has(edge.from_id)):
				push_warning("忽略无效水渠边来源：%s" % str(entry))
				return null
			if not fields.has(edge.to_id):
				push_warning("忽略无效水渠边目标：%s" % str(entry))
				return null
			if not _valve_fields.has(edge.from_id):
				_valve_fields[edge.from_id] = []
			_valve_fields[edge.from_id].append(edge.to_id)
		_:
			push_warning("忽略未知边类型：%s" % str(edge.type))
			return null
	return edge


func _rebuild_ring_positions() -> void:
	_gate_ring_t.clear()
	for gate_id in gate_order:
		var gate := get_gate(gate_id)
		if gate == null:
			continue
		var inner_anchor: Vector2 = gate.position - gate.facing * (wall_thickness + 6.0)
		_gate_ring_t[gate_id] = _perimeter_t_for(inner_anchor)


# ---------------------------------------------------------------------------
# 每帧模拟
# ---------------------------------------------------------------------------
func step(delta: float) -> void:
	if delta <= 0.0:
		return
	_time += delta
	if rice_shield_timer > 0.0:
		rice_shield_timer = maxf(0.0, rice_shield_timer - delta)
	_step_gates(delta)
	_step_culvert(delta)
	_step_transfers(delta)
	_step_fields(delta)
	_step_academy(delta)
	_decay_glow(delta)


func _step_gates(delta: float) -> void:
	for gate_id in gate_order:
		var gate := get_gate(gate_id)
		if gate == null or not gate.enabled:
			continue
		# 水门无手动常开态：平时一律闭闸蓄压，只有 0.36s 放浪脉冲改变外观。
		gate.is_open = false
		if gate.surge_pulse > 0.0:
			gate.repairing = false
			continue
		gate.pressure = minf(
			100.0,
			gate.pressure + pressure_fill_rate * tide_pressure_mult * delta
		)
		gate.repairing = false
		if repair_enabled and gate.pressure >= repair_threshold and gate.durability < gate.max_durability:
			gate.durability = minf(gate.max_durability, gate.durability + repair_rate * delta)
			gate.repairing = true


func _step_culvert(delta: float) -> void:
	_culvert_timer -= delta
	if _culvert_timer > 0.0:
		return
	_culvert_timer = CULVERT_CHECK_INTERVAL

	for donor_id in gate_order:
		var donor := get_gate(donor_id)
		if donor == null or not donor.enabled or donor.is_open:
			continue
		if donor.pressure <= culvert_trigger:
			continue

		var best_id: StringName = &""
		var best_score: float = -99999.0
		for edge in _edges:
			if edge.type != &"culvert":
				continue
			var neighbor_id: StringName = &""
			if edge.from_id == donor_id:
				neighbor_id = edge.to_id
			elif edge.bidirectional and edge.to_id == donor_id:
				neighbor_id = edge.from_id
			else:
				continue
			var candidate := get_gate(neighbor_id)
			if candidate == null or not candidate.enabled:
				continue
			if candidate.pressure >= donor.pressure - 12.0 or candidate.pressure >= 88.0:
				continue
			var score: float = (100.0 - candidate.pressure) + candidate.threat
			if score > best_score:
				best_score = score
				best_id = neighbor_id

		if best_id != &"":
			var path := build_culvert_path(donor_id, best_id)
			if path.is_empty():
				continue
			donor.pressure = maxf(culvert_min_donor, donor.pressure - culvert_transfer_amount * 0.72)
			donor.culvert_glow = 0.9
			var transfer := Transfer.new()
			transfer.donor_id = donor_id
			transfer.target_id = best_id
			transfer.path = path
			transfer.amount = culvert_transfer_amount
			transfer.duration = CULVERT_TRANSFER_DURATION
			_transfers.append(transfer)
			culvert_started.emit(donor_id, best_id, path)


func _step_transfers(delta: float) -> void:
	for i in range(_transfers.size() - 1, -1, -1):
		var transfer: Transfer = _transfers[i]
		transfer.progress = minf(1.0, transfer.progress + delta / maxf(0.05, transfer.duration))
		if transfer.progress < 1.0:
			continue
		var target := get_gate(transfer.target_id)
		if target != null:
			target.pressure = minf(100.0, target.pressure + transfer.amount)
			target.culvert_glow = 1.0
			stats[KEY_CULVERT_TRANSFERS] = int(stats.get(KEY_CULVERT_TRANSFERS, 0)) + 1
			culvert_arrived.emit(transfer.target_id, transfer.amount, transfer.path)
		_transfers.remove_at(i)


func _step_fields(delta: float) -> void:
	_healthy_count = 0
	# 开局短暂缓冲：让 36% 初始水位自然缓降至干旱预警，而不是一两秒内见底。
	var grace_mult: float = 1.0
	if _field_grace_timer > 0.0:
		_field_grace_timer = maxf(0.0, _field_grace_timer - delta)
		grace_mult = FIELD_GRACE_EVAP_MULT
	for field_id in field_order:
		var field := get_field(field_id)
		if field == null:
			continue
		if field.splash_glow > 0.0:
			field.splash_glow = maxf(0.0, field.splash_glow - delta * 2.2)
		if field.inspect_flash > 0.0:
			field.inspect_flash = maxf(0.0, field.inspect_flash - delta * 1.4)

		var was_burning := field.fire > 0.0
		if rice_shield_timer > 0.0:
			field.fire = 0.0
			# 风调雨顺：水位锁在安全区间内，免疫干裂与涝淹的继续恶化。
			field.moisture = clampf(
				field.moisture,
				field_safe_min + 2.0,
				field_safe_max - 2.0
			)
			field.splash_glow = maxf(field.splash_glow, 0.28)
		else:
			var supply := get_field_supply(field_id)
			var fog_evap: float = sea_fog_evap_mult if sea_fog_active else 1.0
			var evaporation: float = field_evap_rate * tide_evap_mult * fog_evap * grace_mult * (1.0 + field.fire / 100.0 * 1.6)
			var moisture_delta: float = -evaporation
			if supply > 0.0:
				moisture_delta += (FIELD_POUR_BASE + supply * FIELD_POUR_PRESSURE) * tide_pour_mult
			field.moisture = clampf(field.moisture + moisture_delta * delta, 0.0, 100.0)

			if field.fire > 0.0 and supply >= 26.0:
				field.fire = maxf(0.0, field.fire - (46.0 + supply * 0.48) * delta)
				field.splash_glow = maxf(field.splash_glow, 0.55)

		if field.fire > 0.0:
			if sea_fog_active:
				# 湿雾抑火：明火不再蔓延，且在数秒内被水汽压灭。
				field.fire = maxf(0.0, field.fire - sea_fog_fire_decay * delta)
			else:
				field.fire = minf(100.0, field.fire + (7.0 if field.moisture < field_safe_min else 2.5) * delta)
			field.maturity = maxf(0.0, field.maturity - FIELD_FIRE_DECAY * delta)
		elif field.moisture >= field_safe_min and field.moisture <= field_safe_max:
			var growth_mult: float = SHIELD_GROWTH_MULT if rice_shield_timer > 0.0 else 1.0
			field.maturity = minf(100.0, field.maturity + FIELD_GROW_RATE * growth_mult * delta)
		elif field.moisture > field_safe_max:
			field.maturity = maxf(0.0, field.maturity - FIELD_FLOOD_DECAY * delta)
		else:
			field.maturity = maxf(0.0, field.maturity - FIELD_DRY_DECAY * delta)

		if was_burning and field.fire <= 0.0:
			field_extinguished.emit(field_id)

		var new_state := _compute_field_state(field)
		if new_state != field.state:
			var previous: StringName = field.state
			field.state = new_state
			field_state_changed.emit(field_id, previous, new_state)

		if field.state == &"healthy":
			_healthy_count += 1

	var tier := 0
	var average := get_average_maturity()
	if average >= 80.0:
		tier = 2
	elif average >= 50.0:
		tier = 1
	if tier > _rice_tier:
		_rice_tier = tier
		rice_milestone.emit(tier)


func _step_academy(delta: float) -> void:
	if academy == null or not academy.enabled:
		return
	# 取消纯时间白嫖：每 1.2 秒由每片健康水田沿内渠送来一颗水脉光点。
	_academy_pulse_timer -= delta
	if _academy_pulse_timer > 0.0:
		return
	_academy_pulse_timer = ACADEMY_PULSE_INTERVAL
	for field_id in field_order:
		if academy.charge >= 100.0:
			break
		var field := get_field(field_id)
		if field == null or field.state != &"healthy" or field.fire > 0.0:
			continue
		add_academy_charge(ACADEMY_PULSE_PER_FIELD)
		academy_charge_pulse.emit(field.center(), ACADEMY_PULSE_PER_FIELD, &"field")


func add_academy_charge(amount: float) -> void:
	if academy == null or not academy.enabled:
		return
	academy.charge = clampf(academy.charge + maxf(0.0, amount), 0.0, 100.0)


func cast_living_water_order() -> bool:
	if academy == null or not academy.enabled or academy.charge < 100.0:
		return false
	academy.charge = 0.0
	academy.shortcut_pulse = 0.6
	rice_shield_timer = guardian_shield_duration
	for gate_id in gate_order:
		var gate := get_gate(gate_id)
		if gate == null or not gate.enabled:
			continue
		# 不再一键满压/满耐久：补 35% 水压，门体只做 12% 微修。
		gate.pressure = minf(100.0, gate.pressure + guardian_pressure_bonus)
		gate.durability = minf(gate.max_durability, gate.durability + gate.max_durability * guardian_repair_ratio)
		gate.culvert_glow = 1.0
		gate.hit_flash = 0.0
	for field_id in field_order:
		var field := get_field(field_id)
		if field == null:
			continue
		field.fire = 0.0
		field.moisture = clampf(field.moisture, 36.0, 68.0)
		field.splash_glow = 1.0
		field.inspect_flash = 0.0
	guardian_order_cast.emit()
	return true


func ignite_field(field_id: StringName, amount: float) -> bool:
	## 火矢 / 火攻点燃稻田。风调雨顺期间免疫；海雾生效时火箭被水汽熄灭。
	var field := get_field(field_id)
	if field == null or amount <= 0.0:
		return false
	if rice_shield_timer > 0.0 or sea_fog_active:
		return false
	var was_burning := field.fire > 0.0
	field.fire = clampf(maxf(field.fire, 8.0) + amount, 0.0, 100.0)
	field.splash_glow = 0.8
	if not was_burning:
		field_ignited.emit(field_id, amount)
	return true


func is_endless() -> bool:
	return mode == &"endless"


func damage_gate(gate_id: StringName, amount: float) -> float:
	var gate := get_gate(gate_id)
	if gate == null or not gate.enabled or amount <= 0.0 or gate.durability <= 0.0:
		return 0.0
	var previous := gate.durability
	gate.durability = clampf(previous - amount, 0.0, gate.max_durability)
	gate.hit_flash = 1.0
	var dealt := previous - gate.durability
	if dealt > 0.0:
		gate_damaged.emit(gate_id, dealt, gate.durability)
	if gate.durability <= 0.0:
		gate_destroyed.emit(gate_id)
	return dealt


func register_ship_sunk() -> void:
	stats["ships_sunk"] = int(stats.get("ships_sunk", 0)) + 1


func register_surge_sink(gate_id: StringName) -> void:
	## 激流/狂澜冲沉敌船：从该门回送一颗青光珠给书院。
	register_ship_sunk()
	if academy == null or not academy.enabled or academy.charge >= 100.0:
		return
	add_academy_charge(ACADEMY_SINK_CHARGE)
	var gate := get_gate(gate_id)
	var origin: Vector2 = gate.position if gate != null else fort_center
	academy_charge_pulse.emit(origin, ACADEMY_SINK_CHARGE, &"sink")


func register_deter() -> void:
	stats["deter_count"] = int(stats.get("deter_count", 0)) + 1


func _decay_glow(delta: float) -> void:
	for gate_id in gate_order:
		var gate := get_gate(gate_id)
		if gate == null:
			continue
		gate.culvert_glow = maxf(0.0, gate.culvert_glow - delta * 1.8)
		gate.hit_flash = maxf(0.0, gate.hit_flash - delta * 3.0)
		gate.surge_anim = maxf(0.0, gate.surge_anim - delta * 2.2)
		gate.surge_pulse = maxf(0.0, gate.surge_pulse - delta)
		gate.deny_pulse = maxf(0.0, gate.deny_pulse - delta * 3.8)
		gate.shortcut_pulse = maxf(0.0, gate.shortcut_pulse - delta)
	for valve_id in valve_order:
		var valve := get_valve(valve_id)
		if valve != null:
			valve.glow = maxf(0.0, valve.glow - delta * 2.0)
			valve.shortcut_pulse = maxf(0.0, valve.shortcut_pulse - delta)
	if academy != null:
		academy.shortcut_pulse = maxf(0.0, academy.shortcut_pulse - delta)


# ---------------------------------------------------------------------------
# 操作
# ---------------------------------------------------------------------------
func trigger_gate(gate_id: StringName) -> Dictionary:
	## 单次放浪：水压 ≥ 30% 时立即发射对应档位水波并扣除水压，
	## 门体只做一次 0.36s 的开闸→回闭脉冲；不足 30% 仅轻颤与闷响。
	var gate := get_gate(gate_id)
	if gate == null:
		return {}
	if not gate.enabled:
		return {"action": "sealed", "gate_name": gate.display_name}
	if gate.durability <= 0.0:
		return {"action": "broken", "gate_name": gate.display_name}

	var before := gate.pressure
	gate.shortcut_pulse = 0.6
	gate.is_open = false

	if before < surge_thresholds[0]:
		gate.deny_pulse = 1.0
		return {
			"action": "weak",
			"gate_name": gate.display_name,
			"pressure_before": before,
			"pressure_after": before,
			"surge": false,
			"fury": false,
			"tier": 0,
			"power": 0.0,
		}

	var tier: int = 3 if before >= surge_thresholds[2] else (2 if before >= surge_thresholds[1] else 1)
	var is_fury: bool = tier == 3
	var power: float = clampf((before - 24.0) / 76.0, 0.0, 1.0)
	var drain: float = 0.0
	if tier == 3:
		drain = before * 0.78
	elif tier == 2:
		drain = minf(before, 30.0 + power * 20.0)
	else:
		drain = minf(before, 14.0 + power * 14.0)
	gate.pressure = maxf(4.0, before - drain)
	gate.surge_anim = 1.0
	gate.surge_pulse = GATE_PULSE_DURATION
	stats[KEY_GATE_TOGGLES] = int(stats.get(KEY_GATE_TOGGLES, 0)) + 1
	surge_requested.emit(gate_id, power, tier, before)
	gate_toggled.emit(gate_id, true, gate.pressure)

	return {
		"action": "surge",
		"gate_name": gate.display_name,
		"pressure_before": before,
		"pressure_after": gate.pressure,
		"surge": true,
		"fury": is_fury,
		"tier": tier,
		"power": power,
	}


func toggle_valve(valve_id: StringName) -> Dictionary:
	var valve := get_valve(valve_id)
	if valve == null:
		return {}
	valve.is_open = not valve.is_open
	valve.shortcut_pulse = 0.6
	var supply := get_valve_supply(valve_id)
	var extinguished: Array[StringName] = []

	if valve.is_open and supply >= 30.0:
		for field_id in get_valve_fields(valve_id):
			var field := get_field(field_id)
			if field != null and field.fire > 0.0:
				field.fire = 0.0
				field.splash_glow = 1.0
				extinguished.append(field_id)
				field_extinguished.emit(field_id)
		if not extinguished.is_empty():
			_consume_source_pressure(valve_id, 7.0)

	valve_toggled.emit(valve_id, valve.is_open)
	return {
		"action": "open" if valve.is_open else "close",
		"valve_name": valve.display_name,
		"supply": supply,
		"extinguished": extinguished.size(),
	}


func _consume_source_pressure(valve_id: StringName, amount: float) -> void:
	for edge in _edges:
		if edge.type != &"feeder" or edge.to_id != valve_id:
			continue
		var gate := get_gate(edge.from_id)
		if gate != null:
			gate.pressure = maxf(10.0, gate.pressure - amount)


# ---------------------------------------------------------------------------
# 查询
# ---------------------------------------------------------------------------
func get_gate(gate_id: StringName) -> Gate:
	var value: Variant = gates.get(gate_id)
	if value == null:
		return null
	return value as Gate


func get_valve(valve_id: StringName) -> Valve:
	var value: Variant = valves.get(valve_id)
	if value == null:
		return null
	return value as Valve


func get_field(field_id: StringName) -> Field:
	var value: Variant = fields.get(field_id)
	if value == null:
		return null
	return value as Field


func get_valve_fields(valve_id: StringName) -> Array:
	if _valve_fields.has(valve_id):
		return _valve_fields[valve_id]
	return []


func get_valve_supply(valve_id: StringName) -> float:
	var total := 0.0
	var weights := 0.0
	for edge in _edges:
		if edge.type != &"feeder" or edge.to_id != valve_id:
			continue
		var gate := get_gate(edge.from_id)
		if gate == null:
			continue
		total += gate.pressure * edge.weight
		weights += edge.weight
	if weights <= 0.0:
		return 0.0
	return total / weights


func get_field_supply(field_id: StringName) -> float:
	var best := 0.0
	for edge in _edges:
		if edge.type != &"canal" or edge.to_id != field_id:
			continue
		var valve := get_valve(edge.from_id)
		if valve != null:
			if valve.is_open:
				best = maxf(best, get_valve_supply(edge.from_id) * edge.weight)
			continue
		var gate := get_gate(edge.from_id)
		if gate != null and gate.enabled:
			best = maxf(best, gate.pressure * edge.weight)
	return best


func get_average_pressure() -> float:
	var total := 0.0
	var count := 0
	for gate_id in gate_order:
		var gate := get_gate(gate_id)
		if gate == null or not gate.enabled:
			continue
		total += gate.pressure
		count += 1
	if count == 0:
		return 0.0
	return total / float(count)


func get_average_maturity() -> float:
	if field_order.is_empty():
		return 0.0
	var total := 0.0
	for field_id in field_order:
		var field := get_field(field_id)
		if field != null:
			total += field.maturity
	return total / float(field_order.size())


func get_healthy_field_count() -> int:
	return _healthy_count


func get_time() -> float:
	return _time


func get_transfers() -> Array:
	return _transfers


func get_edges() -> Array:
	return _edges


func set_tide(pressure_mult: float, pour_mult: float, evap_mult: float) -> void:
	tide_pressure_mult = maxf(0.0, pressure_mult)
	tide_pour_mult = maxf(0.0, pour_mult)
	tide_evap_mult = maxf(0.0, evap_mult)


func set_sea_fog(active: bool, evap_mult: float = 0.6) -> void:
	## 海雾天气：水田自然蒸发降为 0.6x，明火被湿雾迅速压灭。
	## 潮汐的 evap_mult 仍独立生效，两者相乘形成“雾天涨潮更易涝”的张力。
	sea_fog_active = active
	sea_fog_evap_mult = clampf(evap_mult, 0.1, 1.0)


func get_canal_edges() -> Array:
	var result: Array = []
	for edge in _edges:
		if edge.type == &"canal":
			result.append(edge)
	return result


func get_feeder_edges() -> Array:
	var result: Array = []
	for edge in _edges:
		if edge.type == &"feeder":
			result.append(edge)
	return result


func get_culvert_edges() -> Array:
	var result: Array = []
	for edge in _edges:
		if edge.type == &"culvert":
			result.append(edge)
	return result


func _compute_field_state(field: Field) -> StringName:
	if field.fire > 0.0:
		return &"fire"
	if field.moisture < field_safe_min:
		return &"dry"
	if field.moisture > field_safe_max:
		return &"flood"
	return &"healthy"


# ---------------------------------------------------------------------------
# 暗渠路径（沿城墙内侧的矩形环路）
# ---------------------------------------------------------------------------
func build_culvert_path(from_id: StringName, to_id: StringName) -> PackedVector2Array:
	var from_gate := get_gate(from_id)
	var to_gate := get_gate(to_id)
	if from_gate == null or to_gate == null:
		return PackedVector2Array()

	var start_anchor: Vector2 = from_gate.position - from_gate.facing * (wall_thickness + 6.0)
	var end_anchor: Vector2 = to_gate.position - to_gate.facing * (wall_thickness + 6.0)
	var t_start: float = float(_gate_ring_t.get(from_id, _perimeter_t_for(start_anchor)))
	var t_end: float = float(_gate_ring_t.get(to_id, _perimeter_t_for(end_anchor)))
	var perimeter: float = _ring_rect.size.x * 2.0 + _ring_rect.size.y * 2.0
	if perimeter <= 1.0:
		return PackedVector2Array([start_anchor, end_anchor])

	var delta: float = fposmod(t_end - t_start, perimeter)
	var travel: float = delta
	if delta > perimeter * 0.5:
		travel = delta - perimeter

	var segments: int = maxi(2, int(ceil(absf(travel) / 14.0)))
	var points := PackedVector2Array()
	points.append(start_anchor)
	for i in range(1, segments):
		var t: float = t_start + travel * (float(i) / float(segments))
		points.append(_perimeter_point(t))
	points.append(end_anchor)
	return points


func get_culvert_ring_path() -> PackedVector2Array:
	var perimeter: float = _ring_rect.size.x * 2.0 + _ring_rect.size.y * 2.0
	var points := PackedVector2Array()
	if perimeter <= 1.0:
		return points
	var count: int = maxi(8, int(ceil(perimeter / 18.0)))
	for i in range(count + 1):
		points.append(_perimeter_point(perimeter * float(i) / float(count)))
	return points


func _perimeter_point(t: float) -> Vector2:
	var width: float = _ring_rect.size.x
	var height: float = _ring_rect.size.y
	var perimeter: float = width * 2.0 + height * 2.0
	var v: float = fposmod(t, perimeter)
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


func _perimeter_t_for(point: Vector2) -> float:
	var width: float = _ring_rect.size.x
	var height: float = _ring_rect.size.y
	var best_distance := INF
	var best_t := 0.0

	var px := clampf(point.x, _ring_rect.position.x, _ring_rect.end.x)
	var candidate := Vector2(px, _ring_rect.position.y)
	var distance := point.distance_squared_to(candidate)
	if distance < best_distance:
		best_distance = distance
		best_t = px - _ring_rect.position.x

	var py := clampf(point.y, _ring_rect.position.y, _ring_rect.end.y)
	candidate = Vector2(_ring_rect.end.x, py)
	distance = point.distance_squared_to(candidate)
	if distance < best_distance:
		best_distance = distance
		best_t = width + (py - _ring_rect.position.y)

	px = clampf(point.x, _ring_rect.position.x, _ring_rect.end.x)
	candidate = Vector2(px, _ring_rect.end.y)
	distance = point.distance_squared_to(candidate)
	if distance < best_distance:
		best_distance = distance
		best_t = width + height + (_ring_rect.end.x - px)

	py = clampf(point.y, _ring_rect.position.y, _ring_rect.end.y)
	candidate = Vector2(_ring_rect.position.x, py)
	distance = point.distance_squared_to(candidate)
	if distance < best_distance:
		best_t = width * 2.0 + height + (_ring_rect.end.y - py)

	return best_t


# ---------------------------------------------------------------------------
# 解析辅助
# ---------------------------------------------------------------------------
static func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value
	return {}


static func _as_array(value: Variant) -> Array:
	if value is Array:
		return value
	return []


static func _vec2(value: Variant, fallback: Vector2) -> Vector2:
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return fallback


static func _node_position(entry: Dictionary) -> Vector2:
	if entry.has("position"):
		return _vec2(entry.get("position"), Vector2.ZERO)
	return Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))


static func _rect_from(entry: Dictionary) -> Rect2:
	if entry.has("rect"):
		var value: Variant = entry.get("rect")
		if value is Array and value.size() >= 4:
			return Rect2(float(value[0]), float(value[1]), float(value[2]), float(value[3]))
	return Rect2(
		float(entry.get("x", 0.0)),
		float(entry.get("y", 0.0)),
		float(entry.get("w", 176.0)),
		float(entry.get("h", 112.0))
	)
