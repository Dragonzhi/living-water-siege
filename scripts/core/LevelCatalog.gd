class_name LevelCatalog
extends RefCounted
## 关卡目录与自制关卡索引。
## res:// 内置关卡由 index.json 驱动；user:// 自制关卡由工坊保存后自动扫描。

const INDEX_PATH := "res://data/levels/index.json"
const CUSTOM_DIR := "user://custom_levels"
const FALLBACK_ENTRY := {
	"id": "level_01",
	"chapter": "第一章",
	"name": "引水入城",
	"path": "res://data/levels/level_01.json",
	"theme": "day",
	"blurb": "蓄压放浪，引水润田。",
	"endless": false,
}

static var _entries: Array[Dictionary] = []
static var _loaded: bool = false
static var _custom_entries: Array[Dictionary] = []
static var _custom_loaded: bool = false


static func all() -> Array[Dictionary]:
	_ensure_loaded()
	return _entries


static func story_levels() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in all():
		if not bool(entry.get("endless", false)):
			result.append(entry)
	return result


static func get_entry(level_id: String) -> Dictionary:
	for entry in all():
		if str(entry.get("id", "")) == level_id:
			return entry
	return {}


static func next_id(level_id: String) -> String:
	var entries := all()
	for i in range(entries.size()):
		if str(entries[i].get("id", "")) == level_id:
			if i + 1 < entries.size():
				return str(entries[i + 1].get("id", ""))
			return ""
	return ""


static func is_endless(level_id: String) -> bool:
	var entry := get_entry(level_id)
	return bool(entry.get("endless", false))


static func path_for(level_id: String) -> String:
	var entry := get_entry(level_id)
	if entry.is_empty():
		return str(FALLBACK_ENTRY.get("path", "res://data/levels/level_01.json"))
	return str(entry.get("path", ""))


static func theme_for(level_id: String) -> String:
	var entry := get_entry(level_id)
	return str(entry.get("theme", "day"))


static func custom_entries() -> Array[Dictionary]:
	_ensure_custom_loaded()
	return _custom_entries


static func reload_custom() -> void:
	_custom_loaded = false
	_custom_entries.clear()
	_ensure_custom_loaded()


static func save_custom(level_data: Dictionary, source_text: String) -> Dictionary:
	## 返回 {"ok": bool, "path": String, "id": String, "error": String}
	var level_id := _safe_custom_id(str(level_data.get("id", "custom_level")))
	if level_id == "":
		return {"ok": false, "path": "", "id": "", "error": "关卡 id 不可用于文件名"}
	var dir_error := DirAccess.make_dir_recursive_absolute(CUSTOM_DIR)
	if dir_error != OK and dir_error != ERR_ALREADY_EXISTS:
		return {"ok": false, "path": "", "id": level_id, "error": "无法创建自制关卡目录"}
	var path := "%s/%s.json" % [CUSTOM_DIR, level_id]
	# 内置关卡 id 或非法 id 统一改成 custom_ 前缀，避免覆盖内置进度与解锁链。
	var stored_text := source_text
	if str(level_data.get("id", "")) != level_id:
		var normalized: Dictionary = level_data.duplicate(true)
		normalized["id"] = level_id
		if str(normalized.get("chapter", "")) == "":
			normalized["chapter"] = "自制"
		stored_text = JSON.stringify(normalized, "\t")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "path": "", "id": level_id, "error": "无法写入 %s" % path}
	file.store_string(stored_text)
	file.close()
	reload_custom()
	return {"ok": true, "path": path, "id": level_id, "error": ""}


static func delete_custom(path: String) -> bool:
	if not path.begins_with("user://custom_levels/"):
		return false
	if not FileAccess.file_exists(path):
		return false
	var error := DirAccess.remove_absolute(path)
	reload_custom()
	return error == OK


static func read_level_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	return text


static func validate_level_text(text: String) -> Dictionary:
	## 返回 {"ok": bool, "error": String, "data": Dictionary}
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {"ok": false, "error": "JSON 解析失败：请检查括号、引号与逗号", "data": {}}
	var data: Dictionary = parsed
	var nodes_value: Variant = data.get("nodes", [])
	var edges_value: Variant = data.get("edges", [])
	if not (nodes_value is Array):
		return {"ok": false, "error": "缺少 nodes 数组", "data": data}
	if not (edges_value is Array):
		return {"ok": false, "error": "缺少 edges 数组", "data": data}
	var network := WaterNetwork.new()
	if not network.configure(data):
		return {"ok": false, "error": "水网校验失败：%s" % network.last_error, "data": data}
	if network.gate_order.is_empty():
		return {"ok": false, "error": "至少需要一座水门", "data": data}
	if network.field_order.is_empty():
		return {"ok": false, "error": "至少需要一片水田", "data": data}
	return {"ok": true, "error": "", "data": data}


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_entries.clear()
	if not FileAccess.file_exists(INDEX_PATH):
		_entries.append(FALLBACK_ENTRY.duplicate(true))
		return
	var file := FileAccess.open(INDEX_PATH, FileAccess.READ)
	if file == null:
		_entries.append(FALLBACK_ENTRY.duplicate(true))
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		_entries.append(FALLBACK_ENTRY.duplicate(true))
		return
	var list: Variant = (parsed as Dictionary).get("levels", [])
	if not (list is Array):
		_entries.append(FALLBACK_ENTRY.duplicate(true))
		return
	for value in list:
		if not (value is Dictionary):
			continue
		var entry: Dictionary = value
		if str(entry.get("id", "")) == "" or str(entry.get("path", "")) == "":
			continue
		var normalized := entry.duplicate(true)
		normalized["id"] = str(entry.get("id", ""))
		normalized["chapter"] = str(entry.get("chapter", ""))
		normalized["name"] = str(entry.get("name", "未命名关卡"))
		normalized["path"] = str(entry.get("path", ""))
		normalized["theme"] = str(entry.get("theme", "day"))
		normalized["blurb"] = str(entry.get("blurb", ""))
		normalized["endless"] = bool(entry.get("endless", false))
		_entries.append(normalized)
	if _entries.is_empty():
		_entries.append(FALLBACK_ENTRY.duplicate(true))


static func _ensure_custom_loaded() -> void:
	if _custom_loaded:
		return
	_custom_loaded = true
	_custom_entries.clear()
	if not DirAccess.dir_exists_absolute(CUSTOM_DIR):
		return
	var dir := DirAccess.open(CUSTOM_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var path := "%s/%s" % [CUSTOM_DIR, file_name]
			var text := read_level_text(path)
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				var data: Dictionary = parsed
				var id := str(data.get("id", file_name.get_basename()))
				_custom_entries.append({
					"id": id,
					"chapter": str(data.get("chapter", "自制")),
					"name": str(data.get("name", "自制关卡")),
					"path": path,
					"theme": str(data.get("theme_mode", "day")),
					"blurb": str(data.get("objective", "来自关卡工坊的自制水网。")),
					"endless": str(data.get("mode", "")) == "endless",
					"custom": true,
				})
		file_name = dir.get_next()
	dir.list_dir_end()
	_custom_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("name", "")) < str(b.get("name", ""))
	)


static func _safe_custom_id(raw: String) -> String:
	var result := ""
	for i in range(raw.length()):
		var c := raw.substr(i, 1)
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "_" or c == "-":
			result += c
		elif c == " ":
			result += "_"
	if result == "":
		result = "custom_level"
	if not result.begins_with("custom_"):
		result = "custom_" + result
	return result
