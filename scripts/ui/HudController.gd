class_name HudController
extends Control
## 克制去数值化的 HUD。
## 常规只展示：关卡题名、守城时长、朱砂方印播报、底部操作提示与情境耳语。
## 具体水压/水位/熟度数值只在 F3 调试面板中出现。

signal pause_requested
signal restart_requested

var _network: WaterNetwork = null
var _elapsed: float = 0.0
var _level_chapter: String = ""
var _level_name: String = ""
var _level_objective: String = ""

var _title_label: Label
var _chapter_label: Label
var _time_label: Label
var _whisper_panel: PanelContainer
var _whisper_label: Label
var _debug_panel: PanelContainer
var _debug_label: Label
var _pause_overlay: Control

var _toast_panel: PanelContainer
var _toast_seal: Label
var _toast_seal_panel: PanelContainer
var _toast_title: Label
var _toast_subtitle: Label
var _toast_queue: Array[Dictionary] = []
var _toast_busy: bool = false

var _hint_timer: float = 0.0
var _debug_timer: float = 0.0
var _debug_visible: bool = false
var _paused: bool = false
var _last_hint: String = ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top_bar()
	_build_bottom_bar()
	_build_toast()
	_build_debug_panel()
	_build_pause_overlay()


func _process(delta: float) -> void:
	_time_label.text = _format_time(_elapsed)
	_hint_timer -= delta
	if _hint_timer <= 0.0:
		_hint_timer = 0.25
		_refresh_whisper()
	_debug_timer -= delta
	if _debug_visible and _debug_timer <= 0.0:
		_debug_timer = 0.12
		_refresh_debug()


func update_runtime(network: WaterNetwork, elapsed: float) -> void:
	_network = network
	_elapsed = elapsed


func set_level_info(chapter: String, level_name: String, objective: String) -> void:
	_level_chapter = chapter
	_level_name = level_name
	_level_objective = objective
	var prefix := chapter
	if prefix == "":
		prefix = "永昌堡"
	_chapter_label.text = "%s · %s" % [prefix, level_name]
	_title_label.text = "活水围城"
	if objective != "":
		_chapter_label.tooltip_text = objective


func set_paused(paused: bool) -> void:
	_paused = paused
	_pause_overlay.visible = paused


func set_debug_visible(visible: bool) -> void:
	_debug_visible = visible
	_debug_panel.visible = visible
	if visible:
		_refresh_debug()


func show_toast(seal_text: String, title: String, subtitle: String, warn: bool = false) -> void:
	if not is_inside_tree():
		return
	if not _toast_queue.is_empty():
		var last: Dictionary = _toast_queue[_toast_queue.size() - 1]
		if str(last.get("title", "")) == title and str(last.get("subtitle", "")) == subtitle:
			return
	_toast_queue.append({
		"seal": seal_text,
		"title": title,
		"subtitle": subtitle,
		"warn": warn,
	})
	while _toast_queue.size() > 3:
		_toast_queue.pop_front()
	if not _toast_busy:
		_play_toast_queue()


# ---------------------------------------------------------------------------
# 构建 UI
# ---------------------------------------------------------------------------
func _build_top_bar() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	margin.offset_left = 18.0
	margin.offset_right = -18.0
	margin.offset_top = 14.0
	margin.offset_bottom = 88.0
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	# 左侧题名与关卡
	var title_panel := PanelContainer.new()
	title_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.95), ThemePalette.INK, 2, 7, true))
	title_panel.custom_minimum_size = Vector2(372.0, 74.0)
	title_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(title_panel)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	title_panel.add_child(title_row)

	var seal_panel := PanelContainer.new()
	seal_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.CRIMSON, ThemePalette.CRIMSON_DEEP, 2, 3, false))
	seal_panel.custom_minimum_size = Vector2(42.0, 42.0)
	seal_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(seal_panel)
	var seal_label := _make_label("水", 22, ThemePalette.PAPER_LIGHT, true)
	seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_panel.add_child(seal_label)

	var text_col := VBoxContainer.new()
	text_col.add_theme_constant_override("separation", 0)
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(text_col)

	var title_line := HBoxContainer.new()
	title_line.add_theme_constant_override("separation", 8)
	text_col.add_child(title_line)
	_title_label = _make_label("活水围城", 23, ThemePalette.INK, true)
	title_line.add_child(_title_label)
	var sub := _make_label("望田退敌", 11, ThemePalette.CRIMSON_DEEP, true)
	sub.size_flags_vertical = Control.SIZE_SHRINK_END
	title_line.add_child(sub)

	_chapter_label = _make_label("第一章 · 引水入城", 11, ThemePalette.INK_SOFT, false)
	text_col.add_child(_chapter_label)

	# 右侧：守城时长 + 按钮
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	var right_panel := PanelContainer.new()
	right_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.95), ThemePalette.INK, 2, 7, true))
	right_panel.custom_minimum_size = Vector2(262.0, 74.0)
	right_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(right_panel)

	var right_row := HBoxContainer.new()
	right_row.add_theme_constant_override("separation", 12)
	right_row.alignment = BoxContainer.ALIGNMENT_END
	right_panel.add_child(right_row)

	var time_col := VBoxContainer.new()
	time_col.add_theme_constant_override("separation", 0)
	time_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_row.add_child(time_col)
	var time_caption := _make_label("守城时长", 10, ThemePalette.INK_SOFT, false)
	time_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_col.add_child(time_caption)
	_time_label = _make_label("00:00", 20, ThemePalette.INK, false, true)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_col.add_child(_time_label)

	var pause_button := _make_button("暂歇 P")
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	right_row.add_child(pause_button)
	var restart_button := _make_button("重开 R")
	restart_button.pressed.connect(func() -> void: restart_requested.emit())
	right_row.add_child(restart_button)


func _build_bottom_bar() -> void:
	_whisper_panel = PanelContainer.new()
	_whisper_panel.anchor_left = 0.5
	_whisper_panel.anchor_right = 0.5
	_whisper_panel.anchor_top = 1.0
	_whisper_panel.anchor_bottom = 1.0
	_whisper_panel.offset_left = -350.0
	_whisper_panel.offset_right = 350.0
	_whisper_panel.offset_top = -98.0
	_whisper_panel.offset_bottom = -64.0
	_whisper_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_whisper_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.9), ThemePalette.with_alpha(ThemePalette.INK, 0.55), 1, 6, false))
	add_child(_whisper_panel)
	_whisper_label = _make_label("点击水门或按 W/A/S/D 蓄压泄洪", 12, ThemePalette.INK, true)
	_whisper_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_whisper_panel.add_child(_whisper_label)

	var bar := PanelContainer.new()
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_left = -450.0
	bar.offset_right = 450.0
	bar.offset_top = -56.0
	bar.offset_bottom = -12.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("panel", _panel_style(ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.94), ThemePalette.INK, 2, 7, true))
	add_child(bar)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(row)

	_add_key_hint(row, "W/A/S/D", "水门开合")
	_add_separator(row)
	_add_key_hint(row, "Q/E", "东西引水")
	_add_separator(row)
	_add_key_hint(row, "点击", "水门 · 引水闸 · 书院")
	_add_separator(row)
	_add_key_hint(row, "F3", "调试")


func _build_toast() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -238.0
	_toast_panel.offset_right = 238.0
	_toast_panel.offset_top = 98.0
	_toast_panel.offset_bottom = 162.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.97), ThemePalette.INK, 2, 7, true))
	_toast_panel.visible = false
	add_child(_toast_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(row)

	_toast_seal_panel = PanelContainer.new()
	_toast_seal_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.CRIMSON, ThemePalette.CRIMSON_DEEP, 2, 3, false))
	_toast_seal_panel.custom_minimum_size = Vector2(42.0, 42.0)
	_toast_seal_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_toast_seal_panel)
	_toast_seal = _make_label("渠", 20, ThemePalette.PAPER_LIGHT, true)
	_toast_seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_seal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_seal_panel.add_child(_toast_seal)

	var text_col := VBoxContainer.new()
	text_col.add_theme_constant_override("separation", 1)
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(text_col)
	_toast_title = _make_label("暗渠相济", 17, ThemePalette.INK, true)
	text_col.add_child(_toast_title)
	_toast_subtitle = _make_label("高压水脉驰援低压水门", 10, ThemePalette.INK_SOFT, false)
	_toast_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(_toast_subtitle)


func _build_debug_panel() -> void:
	_debug_panel = PanelContainer.new()
	_debug_panel.anchor_left = 1.0
	_debug_panel.anchor_right = 1.0
	_debug_panel.anchor_top = 0.0
	_debug_panel.anchor_bottom = 0.0
	_debug_panel.offset_left = -304.0
	_debug_panel.offset_right = -16.0
	_debug_panel.offset_top = 98.0
	_debug_panel.offset_bottom = 402.0
	_debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.with_alpha(ThemePalette.INK, 0.9), ThemePalette.AMBER, 1, 5, false))
	_debug_panel.visible = false
	add_child(_debug_panel)
	_debug_label = _make_label("", 10, ThemePalette.PAPER_LIGHT, false, true)
	_debug_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_debug_input_filter(_debug_label)
	_debug_panel.add_child(_debug_label)


func _build_pause_overlay() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	add_child(_pause_overlay)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.06, 0.08, 0.1, 0.62)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(380.0, 190.0)
	card.add_theme_stylebox_override("panel", _panel_style(ThemePalette.PAPER_LIGHT, ThemePalette.INK, 2, 8, true))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)
	var title := _make_label("水枢暂歇", 28, ThemePalette.INK, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var subtitle := _make_label("按 P / Esc 或点击下方按钮继续守望", 11, ThemePalette.INK_SOFT, false)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(subtitle)
	var button := _make_button("继续守城")
	button.custom_minimum_size = Vector2(150.0, 34.0)
	button.pressed.connect(func() -> void: pause_requested.emit())
	var button_center := CenterContainer.new()
	button_center.add_child(button)
	col.add_child(button_center)


# ---------------------------------------------------------------------------
# 运行态刷新
# ---------------------------------------------------------------------------
func _refresh_whisper() -> void:
	if _network == null:
		return
	var hint := ""
	var burning: WaterNetwork.Field = null
	var dry: WaterNetwork.Field = null
	var flooded: WaterNetwork.Field = null
	var mature: WaterNetwork.Field = null
	for field_id in _network.field_order:
		var field := _network.get_field(field_id)
		if field == null:
			continue
		if field.fire > 0.0 and burning == null:
			burning = field
		elif field.moisture < WaterNetwork.FIELD_SAFE_MIN and dry == null:
			dry = field
		elif field.moisture > WaterNetwork.FIELD_SAFE_MAX and flooded == null:
			flooded = field
		elif field.maturity >= 75.0 and mature == null:
			mature = field

	if burning != null:
		hint = "%s火起！开启对应引水闸，以活水灭火" % burning.display_name
	elif flooded != null:
		hint = "%s涝淹，暂闭引水闸排水，谨防窥望露怯" % flooded.display_name
	elif dry != null:
		hint = "%s干裂，开启引水闸引活水润田" % dry.display_name
	else:
		var ready_gate := _find_ready_gate()
		if ready_gate != null and ready_gate.is_open == false and ready_gate.pressure >= 75.0:
			hint = "%s水压如沸，开闸可掀狂澜" % ready_gate.display_name
		elif _network.academy != null and _network.academy.charge >= 100.0:
			hint = "十三进士「活水守望令」已就绪"
		elif mature != null:
			hint = "%s稻浪转金，守住水位静候望田退敌" % mature.display_name
		else:
			hint = "闭闸蓄压 · 开闸泄洪 · 暗渠自会相济"

	if hint != _last_hint:
		_last_hint = hint
		_whisper_label.text = hint
		_whisper_panel.modulate = Color(1.0, 1.0, 1.0, 1.0)


func _find_ready_gate() -> WaterNetwork.Gate:
	if _network == null:
		return null
	for gate_id in _network.gate_order:
		var gate := _network.get_gate(gate_id)
		if gate != null and gate.enabled and gate.pressure >= 75.0:
			return gate
	return null


func _refresh_debug() -> void:
	if _network == null:
		_debug_label.text = "无关卡数据"
		return
	var lines: Array[String] = []
	lines.append("F3 · 水网调试")
	lines.append("──────────────")
	for gate_id in _network.gate_order:
		var gate := _network.get_gate(gate_id)
		if gate == null:
			continue
		var state := "开" if gate.is_open else "闭"
		lines.append("%s %s 压%3d 耐%3d" % [gate.display_name, state, int(round(gate.pressure)), int(round(gate.durability))])
	lines.append("──────────────")
	for field_id in _network.field_order:
		var field := _network.get_field(field_id)
		if field == null:
			continue
		lines.append("%s 水%3d 熟%3d %s" % [field.display_name, int(round(field.moisture)), int(round(field.maturity)), _state_text(field.state)])
	lines.append("──────────────")
	lines.append("均压 %d  均熟 %d" % [int(round(_network.get_average_pressure())), int(round(_network.get_average_maturity()))])
	lines.append("暗渠 %d 次  引水闸 %d" % [int(_network.stats.get(WaterNetwork.KEY_CULVERT_TRANSFERS, 0)), _network.valves.size()])
	_debug_label.text = "\n".join(lines)


func _state_text(state: StringName) -> String:
	match state:
		&"fire":
			return "火"
		&"dry":
			return "旱"
		&"flood":
			return "涝"
		_:
			return "润"


func _play_toast_queue() -> void:
	if _toast_busy:
		return
	_toast_busy = true
	while not _toast_queue.is_empty() and is_inside_tree():
		var data: Dictionary = _toast_queue.pop_front()
		var warn: bool = bool(data.get("warn", false))
		_toast_seal.text = str(data.get("seal", "渠"))
		_toast_title.text = str(data.get("title", ""))
		_toast_subtitle.text = str(data.get("subtitle", ""))
		var seal_color: Color = ThemePalette.CRIMSON_DEEP if warn else ThemePalette.CRIMSON
		_toast_seal_panel.add_theme_stylebox_override("panel", _panel_style(seal_color, ThemePalette.INK, 2, 3, false))
		_toast_title.add_theme_color_override("font_color", ThemePalette.CRIMSON_DEEP if warn else ThemePalette.INK)
		_toast_panel.visible = true
		_toast_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
		var tween_in := create_tween()
		tween_in.tween_property(_toast_panel, "modulate:a", 1.0, 0.16)
		await get_tree().create_timer(2.35).timeout
		if not is_inside_tree():
			break
		var tween_out := create_tween()
		tween_out.tween_property(_toast_panel, "modulate:a", 0.0, 0.26)
		await tween_out.finished
		_toast_panel.visible = false
		await get_tree().create_timer(0.08).timeout
	_toast_busy = false


# ---------------------------------------------------------------------------
# 构建辅助
# ---------------------------------------------------------------------------
func _panel_style(
	background: Color,
	border: Color,
	border_width: int = 2,
	radius: int = 7,
	with_shadow: bool = true
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	if with_shadow:
		style.shadow_color = ThemePalette.with_alpha(ThemePalette.INK, 0.24)
		style.shadow_size = 6
		style.shadow_offset = Vector2(2.0, 4.0)
	return style


func _make_label(text: String, size: int, color: Color, serif: bool = false, mono: bool = false) -> Label:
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


func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 11)
	button.add_theme_font_override("font", ThemePalette.sans_font())
	button.add_theme_color_override("font_color", ThemePalette.INK)
	button.add_theme_color_override("font_hover_color", ThemePalette.PAPER_LIGHT)
	button.add_theme_color_override("font_pressed_color", ThemePalette.PAPER_LIGHT)
	button.add_theme_stylebox_override("normal", _button_style(ThemePalette.PAPER_LIGHT, ThemePalette.INK))
	button.add_theme_stylebox_override("hover", _button_style(ThemePalette.INK, ThemePalette.INK))
	button.add_theme_stylebox_override("pressed", _button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.INK))
	button.custom_minimum_size = Vector2(58.0, 28.0)
	return button


func _button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 7.0
	style.content_margin_right = 7.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style


func _add_key_hint(row: HBoxContainer, key: String, text: String) -> void:
	var key_panel := PanelContainer.new()
	key_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.PAPER_DEEP, ThemePalette.INK, 1, 4, false))
	key_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(key_panel)
	var key_label := _make_label(key, 10, ThemePalette.INK, false, true)
	key_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	key_panel.add_child(key_label)
	var label := _make_label(text, 10, ThemePalette.INK_SOFT, false)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)


func _add_separator(row: HBoxContainer) -> void:
	var separator := ColorRect.new()
	separator.color = ThemePalette.with_alpha(ThemePalette.INK, 0.25)
	separator.custom_minimum_size = Vector2(1.0, 16.0)
	separator.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	separator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(separator)


func _format_time(seconds: float) -> String:
	var total := int(maxf(0.0, seconds))
	var minutes := total / 60
	var secs := total % 60
	return "%02d:%02d" % [minutes, secs]


func _debug_input_filter(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
