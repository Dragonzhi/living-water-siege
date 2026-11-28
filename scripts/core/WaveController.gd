class_name WaveController
extends Node
## 敌船波次与东海潮汐节律控制器。
## 只负责计时、选型与发信号，真正的实体生成由 GamePlay 完成。

signal spawn_requested(enemy_type: StringName, gate_id: StringName, is_raid: bool)
signal tide_changed(phase: Dictionary)
signal tide_warning(next_phase: Dictionary, seconds_left: float)
signal wave_changed(wave_number: int)

const TIDE_DURATION_MIN: float = 14.0
const TIDE_DURATION_MAX: float = 16.0
const TIDE_WARNING_TIME: float = 3.0

const DEFAULT_TIDE_PHASES := [
	{
		"id": "normal", "name": "平潮", "tag": "水势均衡", "duration": 15.0,
		"pressure_mult": 1.0, "pour_mult": 1.0, "evap_mult": 1.0, "moat_offset": 0.0,
	},
	{
		"id": "high", "name": "涨潮", "tag": "蓄压×1.6 · 防涝", "duration": 14.0,
		"pressure_mult": 1.6, "pour_mult": 1.55, "evap_mult": 0.72, "moat_offset": 7.0,
	},
	{
		"id": "low", "name": "落潮", "tag": "蓄压慢 · 易干", "duration": 15.0,
		"pressure_mult": 0.68, "pour_mult": 0.72, "evap_mult": 1.48, "moat_offset": -6.0,
	},
]

var network: WaterNetwork = null

var waves_enabled: bool = false
var endless: bool = false
var endless_escalation: int = 0
var play_time: float = 0.0
var wave_number: int = 1
var alive_count: int = 0

var base_interval: float = 3.2
var min_interval: float = 1.7
var interval_decay: float = 0.012
var max_ships: int = 5
var spawn_timer: float = 0.0

var opening_pending: bool = true
var opening_delay: float = 0.9
var opening_gate: StringName = &""
var opening_type: StringName = &"skiff"
var composition: Array = []

var tide_enabled: bool = false
var tide_debug: bool = false
var tide_phases: Array = []
var tide_index: int = 0
var tide_timer: float = 0.0
var current_phase: Dictionary = {}
var _next_phase: Dictionary = {}
var _tide_warned: bool = false

var _rng := RandomNumberGenerator.new()


func setup(p_network: WaterNetwork, level_data: Dictionary) -> void:
	network = p_network
	_rng.randomize()
	play_time = 0.0
	wave_number = 1
	alive_count = 0
	endless_escalation = 0

	var waves: Dictionary = _as_dict(level_data.get("waves", {}))
	waves_enabled = bool(waves.get("enabled", false))
	endless = bool(waves.get("endless", false)) or (p_network != null and p_network.is_endless())
	base_interval = float(waves.get("base_interval", 3.2))
	min_interval = float(waves.get("min_interval", 1.7))
	interval_decay = float(waves.get("interval_decay", 0.012))
	max_ships = int(waves.get("max_ships", 5))
	opening_delay = float(waves.get("opening_delay", 0.9))
	opening_gate = StringName(str(waves.get("opening_gate", "")))
	opening_type = StringName(str(waves.get("opening_type", "skiff")))
	opening_pending = waves_enabled
	spawn_timer = opening_delay
	composition = _as_array(waves.get("composition", []))

	var tide: Dictionary = _as_dict(level_data.get("tide", {}))
	tide_enabled = bool(tide.get("enabled", false))
	tide_debug = false
	tide_phases = _as_array(tide.get("phases", []))
	if tide_phases.is_empty():
		tide_phases = DEFAULT_TIDE_PHASES.duplicate(true)
	tide_index = 0
	_tide_warned = false
	current_phase = _parse_phase(tide_phases[0])
	_next_phase = _parse_phase(tide_phases[1 % maxi(1, tide_phases.size())]) if tide_phases.size() > 1 else current_phase.duplicate(true)
	tide_timer = float(current_phase.get("duration", 15.0))
	if tide_enabled and network != null:
		network.set_tide(
			float(current_phase.get("pressure_mult", 1.0)),
			float(current_phase.get("pour_mult", 1.0)),
			float(current_phase.get("evap_mult", 1.0))
		)


func step(delta: float) -> void:
	play_time += delta
	var next_wave: int = 1 + int(play_time / 28.0)
	if next_wave != wave_number:
		wave_number = next_wave
		wave_changed.emit(wave_number)

	_step_tide(delta)

	if not waves_enabled:
		return
	if opening_pending:
		spawn_timer -= delta
		if spawn_timer <= 0.0:
			opening_pending = false
			var gate_id := opening_gate
			if network != null and (gate_id == &"" or network.get_gate(gate_id) == null or not network.get_gate(gate_id).enabled):
				gate_id = _random_gate()
			if gate_id != &"":
				spawn_requested.emit(opening_type, gate_id, false)
			spawn_timer = base_interval
		return

	spawn_timer -= delta
	if spawn_timer > 0.0:
		return
	if alive_count < effective_max_ships():
		var gate_id := _random_gate()
		if gate_id != &"":
			spawn_requested.emit(_choose_type(), gate_id, false)
	var interval: float = maxf(min_interval, base_interval - play_time * interval_decay)
	if endless:
		interval *= pow(0.92, float(endless_escalation))
	spawn_timer = interval * _rng.randf_range(0.8, 1.2)


func effective_max_ships() -> int:
	return mini(9, max_ships + endless_escalation)


func escalate_endless() -> void:
	## 无尽模式：敌军士气溃散后，下一潮更凶。
	if not endless:
		return
	endless_escalation = mini(8, endless_escalation + 1)
	min_interval = maxf(0.85, min_interval * 0.95)
	base_interval = maxf(min_interval, base_interval * 0.93)


func _step_tide(delta: float) -> void:
	if not tide_enabled and not tide_debug:
		return
	tide_timer -= delta
	if tide_timer <= TIDE_WARNING_TIME and not _tide_warned:
		_tide_warned = true
		tide_warning.emit(_peek_next_phase(), maxf(0.0, tide_timer))
	if tide_timer > 0.0:
		return
	tide_index = (tide_index + 1) % maxi(1, tide_phases.size())
	_tide_warned = false
	_apply_current_phase()
	tide_changed.emit(current_phase)


func _apply_current_phase() -> void:
	if tide_phases.is_empty():
		return
	current_phase = _parse_phase(tide_phases[tide_index])
	var next_index: int = (tide_index + 1) % tide_phases.size()
	_next_phase = _parse_phase(tide_phases[next_index]) if tide_phases.size() > 1 else current_phase.duplicate(true)
	tide_timer = float(current_phase.get("duration", 15.0))
	if network != null:
		network.set_tide(
			float(current_phase.get("pressure_mult", 1.0)),
			float(current_phase.get("pour_mult", 1.0)),
			float(current_phase.get("evap_mult", 1.0))
		)


func _peek_next_phase() -> Dictionary:
	if not _next_phase.is_empty():
		return _next_phase
	if tide_phases.is_empty():
		return DEFAULT_TIDE_PHASES[1].duplicate(true)
	var next_index: int = (tide_index + 1) % tide_phases.size()
	return _parse_phase(tide_phases[next_index])


func request_raid(gate_id: StringName) -> void:
	if network == null:
		return
	var gate := network.get_gate(gate_id)
	if gate == null or not gate.enabled:
		gate_id = _random_gate()
	if gate_id != &"":
		spawn_requested.emit(&"skiff", gate_id, true)
		alive_count += 1


func set_alive_count(value: int) -> void:
	alive_count = maxi(0, value)


func get_wave_number() -> int:
	return wave_number


func get_tide_snapshot() -> Dictionary:
	var enabled := tide_enabled or tide_debug
	var duration: float = maxf(0.1, float(current_phase.get("duration", 15.0)))
	var next_phase := _peek_next_phase()
	return {
		"enabled": enabled,
		"debug": tide_debug,
		"id": StringName(str(current_phase.get("id", "normal"))),
		"name": str(current_phase.get("name", "平潮")),
		"tag": str(current_phase.get("tag", "水势均衡")),
		"seconds_left": tide_timer if enabled else 0.0,
		"duration": duration,
		"ratio": clampf(tide_timer / duration, 0.0, 1.0) if enabled else 0.0,
		"moat_offset": float(current_phase.get("moat_offset", 0.0)) if enabled else 0.0,
		"warning": enabled and tide_timer <= TIDE_WARNING_TIME,
		"next_id": StringName(str(next_phase.get("id", "high"))),
		"next_name": str(next_phase.get("name", "涨潮")),
		"next_tag": str(next_phase.get("tag", "")),
	}


func debug_advance_tide() -> Dictionary:
	tide_debug = true
	tide_index = (tide_index + 1) % maxi(1, tide_phases.size())
	_tide_warned = false
	_apply_current_phase()
	tide_changed.emit(current_phase)
	return get_tide_snapshot()


func _choose_type() -> StringName:
	var total: float = 0.0
	var options: Array[Dictionary] = []
	for entry_value in composition:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		if float(entry.get("unlock_at", 0.0)) > play_time:
			continue
		var weight: float = maxf(0.0, float(entry.get("weight", 1.0)))
		if weight <= 0.0:
			continue
		options.append({"type": StringName(str(entry.get("type", "skiff"))), "weight": weight})
		total += weight
	if options.is_empty() or total <= 0.0:
		return &"skiff"
	var roll: float = _rng.randf_range(0.0, total)
	var accumulated: float = 0.0
	for option in options:
		accumulated += float(option.get("weight", 0.0))
		if roll <= accumulated:
			return StringName(str(option.get("type", "skiff")))
	return StringName(str(options[options.size() - 1].get("type", "skiff")))


func _random_gate() -> StringName:
	if network == null:
		return &""
	var candidates: Array[StringName] = []
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate != null and gate.enabled:
			candidates.append(gate_id)
	if candidates.is_empty():
		return &""
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


func _parse_phase(value: Variant) -> Dictionary:
	var entry: Dictionary = _as_dict(value)
	if entry.is_empty():
		return DEFAULT_TIDE_PHASES[0].duplicate(true)
	return {
		"id": str(entry.get("id", "normal")),
		"name": str(entry.get("name", "平潮")),
		"tag": str(entry.get("tag", "水势均衡")),
		"duration": clampf(float(entry.get("duration", 15.0)), TIDE_DURATION_MIN, TIDE_DURATION_MAX),
		"pressure_mult": float(entry.get("pressure_mult", 1.0)),
		"pour_mult": float(entry.get("pour_mult", 1.0)),
		"evap_mult": float(entry.get("evap_mult", 1.0)),
		"moat_offset": float(entry.get("moat_offset", 0.0)),
	}


static func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value
	return {}


static func _as_array(value: Variant) -> Array:
	if value is Array:
		return value
	return []
