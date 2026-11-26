class_name LevelForge
extends Control
## 关卡工坊：在游戏内导入 / 导出 / 校验 / 试玩关卡 JSON。
## 不依赖原生文件对话框，桌面与 Web 端行为一致；导出通过剪贴板完成。

signal play_requested(path: String, level_id: String, endless: bool)
signal saved
signal closed

var _entry: Dictionary = {}
var _text_edit: TextEdit
var _status_label: Label
var _title_label: Label
var _path_label: Label
var _delete_button: Button
var _delete_armed: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open(entry: Dictionary) -> void:
	_entry = entry.duplicate(true)
	visible = true
	_delete_armed = false
	_delete_button.text = "删除当前自制关卡"
	var path := str(entry.get("path", "res://data/levels/level_01.json"))
	if path == "":
		path = "res://data/levels/level_01.json"
	_title_label.text = "关卡工坊 · %s" % str(entry.get("name", "未命名"))
	_path_label.text = path
	var text := LevelCatalog.read_level_text(path)
	if text == "":
		text = LevelCatalog.read_level_text("res://data/levels/level_01.json")
	_text_edit.text = text
	_set_status("已载入 JSON。修改后可校验、保存为自制关卡，或直接试玩。", true)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			_close()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# 构建
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.05, 0.065, 0.08, 0.72)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(1000.0, 620.0)
	card.add_theme_stylebox_override("panel", _panel_style(ThemePalette.PAPER_LIGHT, ThemePalette.INK, 3, 9, true))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	col.add_child(header)
	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_col)
	_title_label = _label("关卡工坊", 25, ThemePalette.INK, true)
	title_col.add_child(_title_label)
	var subtitle := _label("粘贴 / 编辑关卡 JSON · 校验水网拓扑 · 存入自制关卡库", 10, ThemePalette.INK_SOFT)
	title_col.add_child(subtitle)
	var close_button := _button("关闭 Esc")
	close_button.pressed.connect(_close)
	header.add_child(close_button)

	_status_label = _label("", 10, ThemePalette.INK_SOFT)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(0.0, 30.0)
	col.add_child(_status_label)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)

	_text_edit = TextEdit.new()
	_text_edit.custom_minimum_size = Vector2(660.0, 430.0)
	_text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_text_edit.add_theme_font_override("font", ThemePalette.mono_font())
	_text_edit.add_theme_font_size_override("font_size", 11)
	_text_edit.add_theme_color_override("font_color", ThemePalette.INK)
	_text_edit.add_theme_color_override("caret_color", ThemePalette.CRIMSON)
	_text_edit.add_theme_stylebox_override("normal", _panel_style(ThemePalette.PAPER_DEEP, ThemePalette.with_alpha(ThemePalette.INK, 0.55), 1, 4, false))
	_text_edit.add_theme_stylebox_override("focus", _panel_style(ThemePalette.PAPER_DEEP, ThemePalette.CRIMSON, 1, 4, false))
	body.add_child(_text_edit)

	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(270.0, 430.0)
	side.add_theme_constant_override("separation", 8)
	body.add_child(side)

	var actions := [
		["读取当前关卡", _on_reload],
		["从剪贴板粘贴", _on_paste],
		["复制 JSON 到剪贴板", _on_copy],
		["校验 JSON", _on_validate],
		["保存为自制关卡", _on_save],
		["保存并试玩", _on_play],
	]
	for action in actions:
		var button := _button(str(action[0]))
		button.custom_minimum_size = Vector2(0.0, 34.0)
		button.pressed.connect(action[1])
		side.add_child(button)

	_delete_button = _button("删除当前自制关卡")
	_delete_button.custom_minimum_size = Vector2(0.0, 30.0)
	_delete_button.pressed.connect(_on_delete)
	side.add_child(_delete_button)

	var tip := _label(
		"提示：\n· 至少需要一座 gate 与一片 field\n· 边类型支持 culvert / feeder / canal\n"
		+ "· 单向暗渠把 bidirectional 设为 false\n· 自制关卡存于 user://custom_levels\n"
		+ "· Web 端剪贴板需浏览器授权，失败时可直接在文本框粘贴",
		9,
		ThemePalette.INK_MIST
	)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(tip)

	_path_label = _label("", 9, ThemePalette.INK_MIST, false, true)
	_path_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	col.add_child(_path_label)


# ---------------------------------------------------------------------------
# 操作
# ---------------------------------------------------------------------------
func _on_reload() -> void:
	var path := str(_entry.get("path", "res://data/levels/level_01.json"))
	var text := LevelCatalog.read_level_text(path)
	if text == "":
		_set_status("无法读取 %s" % path, false)
		return
	_text_edit.text = text
	_path_label.text = path
	_set_status("已重新读取 %s" % path, true)


func _on_paste() -> void:
	var text := DisplayServer.clipboard_get()
	if text.strip_edges() == "":
		_set_status("剪贴板为空，或浏览器未授权读取；请直接在文本框中粘贴。", false)
		return
	_text_edit.text = text
	_set_status("已从剪贴板载入 %d 字节 JSON。" % text.length(), true)


func _on_copy() -> void:
	DisplayServer.clipboard_set(_text_edit.text)
	_set_status("已复制 %d 字节 JSON 到剪贴板。" % _text_edit.text.length(), true)


func _on_validate() -> void:
	var result := LevelCatalog.validate_level_text(_text_edit.text)
	if not bool(result.get("ok", false)):
		_set_status("校验失败：%s" % str(result.get("error", "未知错误")), false)
		return
	var data: Dictionary = result.get("data", {})
	_set_status(
		"校验通过：%s · %s · %d 节点 · %d 边。" % [
			str(data.get("id", "?")),
			str(data.get("name", "未命名")),
			(data.get("nodes", []) as Array).size(),
			(data.get("edges", []) as Array).size(),
		],
		true
	)


func _on_save() -> bool:
	var result := LevelCatalog.validate_level_text(_text_edit.text)
	if not bool(result.get("ok", false)):
		_set_status("保存失败：%s" % str(result.get("error", "校验未通过")), false)
		return false
	var data: Dictionary = result.get("data", {})
	var save_result := LevelCatalog.save_custom(data, _text_edit.text)
	if not bool(save_result.get("ok", false)):
		_set_status("保存失败：%s" % str(save_result.get("error", "未知错误")), false)
		return false
	var path := str(save_result.get("path", ""))
	var level_id := str(save_result.get("id", ""))
	_entry = {
		"id": level_id,
		"name": str(data.get("name", "自制关卡")),
		"path": path,
		"chapter": str(data.get("chapter", "自制")),
		"theme": str(data.get("theme_mode", "day")),
		"blurb": str(data.get("objective", "")),
		"endless": str(data.get("mode", "")) == "endless",
		"custom": true,
	}
	_title_label.text = "关卡工坊 · %s" % str(_entry.get("name", "自制关卡"))
	_path_label.text = path
	_set_status("已保存为自制关卡：%s（原始 id 会自动加 custom_ 前缀避免覆盖内置关卡）" % path, true)
	saved.emit()
	return true


func _on_play() -> void:
	if not _on_save():
		return
	var text := _text_edit.text
	var data: Dictionary = JSON.parse_string(text)
	var path := str(_entry.get("path", ""))
	var level_id := str(_entry.get("id", ""))
	if path == "" or level_id == "":
		_set_status("试玩失败：自制关卡路径无效。", false)
		return
	play_requested.emit(path, level_id, str(data.get("mode", "")) == "endless")


func _on_delete() -> void:
	var path := str(_entry.get("path", ""))
	if not path.begins_with("user://custom_levels/"):
		_set_status("只能删除 user://custom_levels 下的自制关卡。", false)
		return
	if not _delete_armed:
		_delete_armed = true
		_delete_button.text = "再点一次确认删除"
		_set_status("再次点击将永久删除 %s" % path, false)
		return
	if LevelCatalog.delete_custom(path):
		_delete_armed = false
		_delete_button.text = "删除当前自制关卡"
		_set_status("已删除 %s" % path, true)
		_text_edit.text = ""
		_entry = {}
		saved.emit()
	else:
		_set_status("删除失败：文件不可写或已不存在。", false)


func _close() -> void:
	visible = false
	closed.emit()


func _set_status(text: String, good: bool) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", ThemePalette.INK_SOFT if good else ThemePalette.CRIMSON_DEEP)


# ---------------------------------------------------------------------------
# 样式
# ---------------------------------------------------------------------------
func _panel_style(background: Color, border: Color, width: int, radius: int, shadow: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 11.0
	style.content_margin_bottom = 11.0
	if shadow:
		style.shadow_color = ThemePalette.with_alpha(ThemePalette.INK, 0.28)
		style.shadow_size = 8
		style.shadow_offset = Vector2(3.0, 5.0)
	return style


func _label(text: String, size: int, color: Color, serif: bool = false, mono: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	if serif:
		label.add_theme_font_override("font", ThemePalette.serif_font())
	elif mono:
		label.add_theme_font_override("font", ThemePalette.mono_font())
	else:
		label.add_theme_font_override("font", ThemePalette.sans_font())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 11)
	button.add_theme_font_override("font", ThemePalette.sans_font())
	button.add_theme_color_override("font_color", ThemePalette.INK)
	button.add_theme_color_override("font_hover_color", ThemePalette.PAPER_LIGHT)
	button.add_theme_color_override("font_pressed_color", ThemePalette.PAPER_LIGHT)
	button.add_theme_stylebox_override("normal", _button_style(ThemePalette.PAPER_DEEP, ThemePalette.INK))
	button.add_theme_stylebox_override("hover", _button_style(ThemePalette.INK, ThemePalette.INK))
	button.add_theme_stylebox_override("pressed", _button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.INK))
	return button


func _button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style
