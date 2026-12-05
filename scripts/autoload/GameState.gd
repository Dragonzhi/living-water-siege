extends Node
## 全局进度、关卡选择与设置。存档为 user:// JSON，Web 端写入 IndexedDB。

const SAVE_PATH := "user://living_water_save.json"
const SAVE_VERSION := 2

var current_level_id: String = "level_01"
var current_level_path: String = "res://data/levels/level_01.json"
var unlocked_levels: Array[String] = ["level_01"]
var completed_levels: Array[String] = []
var introduced_boat_types: Array = []
var best_stats: Dictionary = {}
var settings: Dictionary = {
	"muted": false,
	"reduced_motion": false,
	"fullscreen": false,
	"key_hint_mode": "hover",
}
var last_error: String = ""

# 主菜单 → 游戏场景的一次性交接；GamePlay 读取后清空。
var pending_level_path: String = ""
var pending_level_id: String = ""
var pending_endless: bool = false


func _ready() -> void:
	load_profile()
	ensure_unlocks()


func load_profile() -> bool:
	last_error = ""
	if not FileAccess.file_exists(SAVE_PATH):
		return true
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		last_error = "存档不可读"
		return false
	var text := file.get_as_text()
	var parsed: Variant = JSON.parse_string(text)
	file.close()
	if not (parsed is Dictionary):
		last_error = "存档格式损坏"
		return false
	var data: Dictionary = parsed
	current_level_id = str(data.get("current_level_id", current_level_id))
	current_level_path = str(data.get("current_level_path", current_level_path))
	var unlocked: Variant = data.get("unlocked_levels", [])
	if unlocked is Array:
		unlocked_levels.clear()
		for entry in unlocked:
			unlocked_levels.append(str(entry))
	var completed: Variant = data.get("completed_levels", [])
	if completed is Array:
		completed_levels.clear()
		for entry in completed:
			completed_levels.append(str(entry))
	var stored_boat_types: Variant = data.get("introduced_boat_types", [])
	introduced_boat_types = stored_boat_types if stored_boat_types is Array else []
	var stored_stats: Variant = data.get("best_stats", {})
	if stored_stats is Dictionary:
		best_stats = stored_stats
	var stored_settings: Variant = data.get("settings", {})
	if stored_settings is Dictionary:
		for key in stored_settings.keys():
			settings[key] = stored_settings[key]
	if not unlocked_levels.has("level_01"):
		unlocked_levels.push_front("level_01")
	if str(settings.get("key_hint_mode", "hover")) == "auto":
		# 三态开关上线：旧档的「跟随关卡」归并为「悬停显示」。
		settings["key_hint_mode"] = "hover"
	return true


func save_profile() -> bool:
	last_error = ""
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		last_error = "存档不可写"
		return false
	var data := {
		"version": SAVE_VERSION,
		"current_level_id": current_level_id,
		"current_level_path": current_level_path,
		"unlocked_levels": unlocked_levels,
		"completed_levels": completed_levels,
		"introduced_boat_types": introduced_boat_types,
		"best_stats": best_stats,
		"settings": settings,
	}
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true


func mark_level_completed(level_id: String, stats: Dictionary = {}) -> void:
	if level_id == "":
		return
	if not completed_levels.has(level_id):
		completed_levels.append(level_id)
	var previous: Dictionary = get_best(level_id)
	if stats.is_empty():
		best_stats[level_id] = previous
	elif previous.is_empty():
		best_stats[level_id] = stats.duplicate(true)
	else:
		var better := false
		if bool(stats.get("endless", false)):
			var new_score := int(stats.get("wave", 0)) * 1000 + int(stats.get("ships", 0)) * 10 + int(stats.get("deter", 0))
			var old_score := int(previous.get("wave", 0)) * 1000 + int(previous.get("ships", 0)) * 10 + int(previous.get("deter", 0))
			better = new_score >= old_score
		else:
			var new_rice := int(stats.get("rice", 0))
			var old_rice := int(previous.get("rice", 0))
			better = new_rice > old_rice or (new_rice == old_rice and int(stats.get("time", 99999)) <= int(previous.get("time", 99999)))
		if better:
			best_stats[level_id] = stats.duplicate(true)
	unlock_level(next_level_id(level_id))
	save_profile()


func unlock_level(level_id: String) -> void:
	if level_id == "":
		return
	if not unlocked_levels.has(level_id):
		unlocked_levels.append(level_id)
		save_profile()


func is_unlocked(level_id: String) -> bool:
	return unlocked_levels.has(level_id) or completed_levels.has(level_id)


func is_completed(level_id: String) -> bool:
	return completed_levels.has(level_id)


func next_level_id(level_id: String) -> String:
	return LevelCatalog.next_id(level_id)


func ensure_unlocks() -> void:
	## 评委友好：主菜单默认开放全部 6 关与无尽守望，通关记录只用于盖「已守」印。
	var changed := false
	if not unlocked_levels.has("level_01"):
		unlocked_levels.push_front("level_01")
		changed = true
	for entry in LevelCatalog.story_levels():
		var level_id := str(entry.get("id", ""))
		if level_id != "" and not unlocked_levels.has(level_id):
			unlocked_levels.append(level_id)
			changed = true
	if not unlocked_levels.has("endless"):
		unlocked_levels.append("endless")
		changed = true
	for completed in completed_levels.duplicate():
		var next_id := LevelCatalog.next_id(str(completed))
		if next_id != "" and not unlocked_levels.has(next_id):
			unlocked_levels.append(next_id)
			changed = true
	# 当前档若还指向已不存在的老关卡，回到第一关。
	if LevelCatalog.get_entry(current_level_id).is_empty():
		current_level_id = "level_01"
		changed = true
	if changed:
		save_profile()


func set_current_level(level_id: String, path: String = "") -> void:
	current_level_id = level_id
	if path != "":
		current_level_path = path
	save_profile()


func queue_level(path: String, level_id: String, endless: bool = false) -> void:
	pending_level_path = path
	pending_level_id = level_id
	pending_endless = endless
	current_level_id = level_id
	current_level_path = path
	save_profile()


func take_pending_level() -> Dictionary:
	var result := {
		"path": pending_level_path,
		"id": pending_level_id,
		"endless": pending_endless,
	}
	pending_level_path = ""
	pending_level_id = ""
	pending_endless = false
	return result


func clear_pending_level() -> void:
	pending_level_path = ""
	pending_level_id = ""
	pending_endless = false


func get_best(level_id: String) -> Dictionary:
	var value: Variant = best_stats.get(level_id, {})
	if value is Dictionary:
		return value
	return {}


func key_hint_mode_for(level_id: StringName) -> String:
	if level_id == &"level_01":
		return "always"
	return str(settings.get("key_hint_mode", "hover"))
