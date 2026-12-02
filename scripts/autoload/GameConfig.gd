extends Node
## 全局调参中心：统一接管构图、真实地形对齐与核心手感数值。
##
## 数据源：res://data/game_config.json
## 单关 JSON 中的显式字段（layout / terrain / water_network /
## field_and_academy / enemies / weather）会覆盖这里的全局值。
##
## 热重载：Backspace 重开关卡前会调用 reload()，编辑器内改完 JSON
## 直接按 Backspace 即可在实机画面里看到新构图与船速，无需重启项目。
## 导出包内 res:// 为只读，热重载仅在编辑器/开发构建中生效。

const CONFIG_PATH := "res://data/game_config.json"

## 与 data/game_config.json 保持一致的兜底值，文件缺失时游戏仍可运行。
const DEFAULT_DATA := {
	"layout": {
		"landscape_river_ew": 235.0,
		"landscape_river_ns": 155.0,
		"portrait_river_ew": 150.0,
		"portrait_river_ns": 230.0,
		"river_fade_length": 48.0,
		"camera_padding": 18.0,
	},
	"terrain": {
		"svg_scale": 1.0,
		"svg_offset_x": 0.0,
		"svg_offset_y": 0.0,
		"portrait_scale_mult": 1.0,
		"day_color": "#6E5E48",
		"day_alpha": 0.95,
		"night_color": "#587894",
		"night_alpha": 0.65,
	},
	"water_network": {
		"base_pressure_rate": 8.7,
		"canal_transfer_threshold": 72.0,
		"canal_transfer_amount": 14.0,
		"canal_donor_min": 58.0,
		"surge_thresholds": [30.0, 55.0, 80.0],
		"surge_range_ratios": [0.50, 0.75, 0.90],
		"surge_max_pierce": [1, 2, 4],
	},
	"field_and_academy": {
		"safe_water_min": 25.0,
		"safe_water_max": 78.0,
		"initial_water_level": 36.0,
		"initial_water_grace_sec": 2.0,
		"base_evap_rate": 3.6,
		"fog_evap_mult": 0.6,
		"blessing_pressure_bonus": 35.0,
		"blessing_duration_sec": 6.0,
		"blessing_repair_bonus": 12.0,
	},
	"enemies": {
		"travel_time_light_sec": 6.0,
		"travel_time_fire_sec": 6.8,
		"travel_time_ram_sec": 7.4,
		"travel_time_elite_sec": 8.8,
		"travel_time_raid_sec": 4.4,
	},
	"weather": {
		"tide_phase_sec": 15.0,
		"fog_cycle_sec": 22.0,
		"corridor_linger_sec": 1.35,
		"cursor_clear_radius": 128.0,
	},
}

var data: Dictionary = {}
var last_error: String = ""
var load_count: int = 0


func _ready() -> void:
	reload()


func reload() -> bool:
	var merged: Dictionary = DEFAULT_DATA.duplicate(true)
	last_error = ""
	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		last_error = "无法打开 %s" % CONFIG_PATH
		data = merged
		push_warning("[GameConfig] %s，使用内置默认值" % last_error)
		return false
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		last_error = "%s 解析失败" % CONFIG_PATH
		data = merged
		push_warning("[GameConfig] %s，使用内置默认值" % last_error)
		return false
	_merge_dict(merged, parsed)
	data = merged
	load_count += 1
	return true


func _merge_dict(base: Dictionary, override: Dictionary) -> void:
	for key in override.keys():
		var value: Variant = override[key]
		if value is Dictionary and base.get(key) is Dictionary:
			_merge_dict(base[key], value)
		else:
			base[key] = value


func section(section_name: String) -> Dictionary:
	var value: Variant = data.get(section_name, {})
	return value if value is Dictionary else {}


func value(section_name: String, key: String, fallback: Variant) -> Variant:
	var sec := section(section_name)
	return sec.get(key, fallback)


func float_value(section_name: String, key: String, fallback: float) -> float:
	return float(value(section_name, key, fallback))


func int_value(section_name: String, key: String, fallback: int) -> int:
	return int(value(section_name, key, fallback))


func color_value(section_name: String, key: String, fallback: Color) -> Color:
	var raw := str(value(section_name, key, ""))
	if raw.is_empty():
		return fallback
	return Color(raw)


func layout(key: String, fallback: float) -> float:
	return float_value("layout", key, fallback)


func terrain(key: String, fallback: Variant) -> Variant:
	return value("terrain", key, fallback)


func water(key: String, fallback: Variant) -> Variant:
	return value("water_network", key, fallback)


func field(key: String, fallback: Variant) -> Variant:
	return value("field_and_academy", key, fallback)


func weather(key: String, fallback: Variant) -> Variant:
	return value("weather", key, fallback)


func surge_thresholds() -> Array[float]:
	return _float_array(water("surge_thresholds", [30.0, 55.0, 80.0]), [30.0, 55.0, 80.0])


func surge_range_ratios() -> Array[float]:
	return _float_array(water("surge_range_ratios", [0.50, 0.75, 0.90]), [0.50, 0.75, 0.90])


func surge_max_pierce() -> Array[int]:
	var raw: Variant = water("surge_max_pierce", [1, 2, 4])
	var result: Array[int] = [1, 2, 4]
	if raw is Array:
		var source: Array = raw
		for i in range(mini(source.size(), result.size())):
			result[i] = maxi(1, int(source[i]))
	return result


func enemy_travel_time(
	enemy_type: StringName, is_raid: bool = false, override: Dictionary = {}
) -> float:
	var fallback := 6.0
	var key := "travel_time_light_sec"
	if is_raid:
		key = "travel_time_raid_sec"
		fallback = 4.4
	else:
		match enemy_type:
			&"fire":
				key = "travel_time_fire_sec"
				fallback = 6.8
			&"ram":
				key = "travel_time_ram_sec"
				fallback = 7.4
			&"heavy":
				key = "travel_time_elite_sec"
				fallback = 8.8
			&"raid":
				key = "travel_time_raid_sec"
				fallback = 4.4
			_:
				key = "travel_time_light_sec"
				fallback = 6.0
	return maxf(0.5, float(override.get(key, float_value("enemies", key, fallback))))


func _float_array(raw: Variant, fallback: Array[float]) -> Array[float]:
	var result: Array[float] = []
	result.assign(fallback)
	if raw is Array:
		var source: Array = raw
		for i in range(mini(source.size(), result.size())):
			result[i] = float(source[i])
	return result
