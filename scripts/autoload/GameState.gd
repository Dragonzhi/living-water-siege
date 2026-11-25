extends Node
## 全局进度与设置。阶段 1 只负责最小可用的存档读写与关卡记录。

const SAVE_PATH := "user://living_water_save.json"
const SAVE_VERSION := 1

var current_level_id: String = "level_01"
var unlocked_levels: Array[String] = ["level_01"]
var completed_levels: Array[String] = []
var best_stats: Dictionary = {}
var settings: Dictionary = {
	"muted": false,
	"reduced_motion": false,
	"fullscreen": false,
}
var last_error: String = ""


func _ready() -> void:
	load_profile()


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
	var stored_stats: Variant = data.get("best_stats", {})
	if stored_stats is Dictionary:
		best_stats = stored_stats
	var stored_settings: Variant = data.get("settings", {})
	if stored_settings is Dictionary:
		for key in stored_settings.keys():
			settings[key] = stored_settings[key]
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
		"unlocked_levels": unlocked_levels,
		"completed_levels": completed_levels,
		"best_stats": best_stats,
		"settings": settings,
	}
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true


func mark_level_completed(level_id: String, stats: Dictionary = {}) -> void:
	if not completed_levels.has(level_id):
		completed_levels.append(level_id)
	if stats.is_empty():
		best_stats[level_id] = best_stats.get(level_id, {})
	else:
		best_stats[level_id] = stats.duplicate(true)
	save_profile()


func set_current_level(level_id: String) -> void:
	current_level_id = level_id
	save_profile()
