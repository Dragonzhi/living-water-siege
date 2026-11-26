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
var _time_caption: Label
var _whisper_panel: PanelContainer
var _whisper_label: Label
var _debug_panel: PanelContainer
var _debug_label: Label
var _pause_overlay: Control

var _morale_bar: ProgressBar
var _morale_value: Label
var _rice_bar: ProgressBar
var _rice_value: Label
var _tide_label: Label
var _shown_morale: int = -1
var _shown_rice: int = -1
var _shown_wave: int = -1
var _last_tide_text: String = ""

var _end_overlay: Control
var _end_seal_label: Label
var _end_badge_label: Label
var _end_title_label: Label
var _end_desc_label: Label
var _end_stat_values: Array[Label] = []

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
	_build_end_overlay()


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


func update_runtime(network: WaterNetwork, elapsed: float, morale: float, wave_number: int) -> void:
	_network = network
	_elapsed = elapsed
	var morale_int: int = int(round(clampf(morale, 0.0, 100.0)))
	if morale_int != _shown_morale:
		_shown_morale = morale_int
		_morale_bar.value = float(morale_int)
		_morale_value.text = "%d%%" % morale_int
	var rice: float = network.get_average_maturity() if network != null else 0.0
	var rice_int: int = int(round(clampf(rice, 0.0, 100.0)))
	if rice_int != _shown_rice:
		_shown_rice = rice_int
		_rice_bar.value = float(rice_int)
		_rice_value.text = "%d%%" % rice_int
	if wave_number != _shown_wave:
		_shown_wave = wave_number
		_time_caption.text = "第 %d 潮 · 守城时长" % wave_number


func update_tide(snapshot: Dictionary) -> void:
	var text := "潮信未起 · 暗渠自济"
	var color := ThemePalette.INK_MIST
	if bool(snapshot.get("enabled", false)):
		var phase_name := str(snapshot.get("name", "平潮"))
		var seconds: int = int(ceil(float(snapshot.get("seconds_left", 0.0))))
		var tag := str(snapshot.get("tag", ""))
		var debug_prefix := "演练 · " if bool(snapshot.get("debug", false)) else ""
		text = "%s潮信 · %s %ds · %s" % [debug_prefix, phase_name, seconds, tag]
		var phase_id := StringName(str(snapshot.get("id", "normal")))
		match phase_id:
			&"high":
				color = ThemePalette.WATER_HIGH
			&"low":
				color = ThemePalette.AMBER.darkened(0.1)
			_:
				color = ThemePalette.JADE
	if text != _last_tide_text:
		_last_tide_text = text
		_tide_label.text = text
		_tide_label.add_theme_color_override("font_color", color)


func show_end(victory: bool, stats: Dictionary, reason: String) -> void:
	_pause_overlay.visible = false
	_paused = false
	_end_overlay.visible = true
	_end_overlay.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var tween := create_tween()
	tween.tween_property(_end_overlay, "modulate:a", 1.0, 0.28)
	_end_seal_label.text = "退" if victory else "失"
	if victory:
		_end_badge_label.text = "明嘉靖史载 · 见堡内水田，遂退"
		_end_title_label.text = "望田退敌"
		_end_desc_label.text = "四门暗渠守望相助，城内百亩稻浪翻涌。敌酋登高望田心怯，士气瓦解、全军溃退！"
	else:
		_end_badge_label.text = "水门告破 · %s" % (reason if reason != "" else "城防失守")
		_end_title_label.text = "城门失守"
		_end_desc_label.text = "闭闸可蓄压，暗渠会自动驰援危门。45% 开闸成激流，75% 开闸掀狂澜；留意望楼号角，及时稳田。"
	var values := [
		"%d%%" % int(stats.get("rice", 0)),
		"%d 次" % int(stats.get("deter", 0)),
		"%d" % int(stats.get("ships", 0)),
		"%d 次" % int(stats.get("culvert", 0)),
	]
	for i in range(mini(values.size(), _end_stat_values.size())):
		_end_stat_values[i].text = values[i]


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

	# 中间：敌军士气 / 城内稻浪 / 潮汐
	var status_panel := _build_status_panel()
	row.add_child(status_panel)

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
	_time_caption = _make_label("第 1 潮 · 守城时长", 10, ThemePalette.INK_SOFT, false)
	_time_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_col.add_child(_time_caption)
	_time_label = _make_label("00:00", 20, ThemePalette.INK, false, true)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_col.add_child(_time_label)

	var pause_button := _make_button("暂歇 P")
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	right_row.add_child(pause_button)
	var restart_button := _make_button("重开 R")
	restart_button.pressed.connect(func() -> void: restart_requested.emit())
	right_row.add_child(restart_button)


func _build_status_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.95), ThemePalette.INK, 2, 7, true))
	panel.custom_minimum_size = Vector2(332.0, 74.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)

	# 敌军士气
	var morale_row := HBoxContainer.new()
	morale_row.add_theme_constant_override("separation", 6)
	col.add_child(morale_row)
	var morale_caption := _make_label("敌军士气 · 归零退敌", 9, ThemePalette.CRIMSON_DEEP, false)
	morale_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	morale_row.add_child(morale_caption)
	_morale_value = _make_label("100%", 10, ThemePalette.CRIMSON_DEEP, false, true)
	morale_row.add_child(_morale_value)
	_morale_bar = _make_status_bar(ThemePalette.CRIMSON)
	col.add_child(_morale_bar)

	# 城内稻浪
	var rice_row := HBoxContainer.new()
	rice_row.add_theme_constant_override("separation", 6)
	col.add_child(rice_row)
	var rice_caption := _make_label("城内稻浪熟度", 9, ThemePalette.RIPE.darkened(0.28), false)
	rice_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rice_row.add_child(rice_caption)
	_rice_value = _make_label("0%", 10, ThemePalette.RIPE.darkened(0.28), false, true)
	rice_row.add_child(_rice_value)
	_rice_bar = _make_status_bar(ThemePalette.RIPE)
	col.add_child(_rice_bar)

	_tide_label = _make_label("潮信未起 · 暗渠自济", 9, ThemePalette.INK_MIST, false)
	_tide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_tide_label)
	return panel


func _make_status_bar(fill_color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 7.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = ThemePalette.with_alpha(ThemePalette.INK, 0.82)
	background.set_corner_radius_all(3)
	background.content_margin_top = 0.0
	background.content_margin_bottom = 0.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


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
	_add_key_hint(row, "F3/F4", "调试/潮汐")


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


func _build_end_overlay() -> void:
	_end_overlay = Control.new()
	_end_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_end_overlay.visible = false
	add_child(_end_overlay)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.06, 0.08, 0.1, 0.7)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(600.0, 390.0)
	card.add_theme_stylebox_override("panel", _panel_style(ThemePalette.PAPER_LIGHT, ThemePalette.INK, 3, 9, true))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 7)
	card.add_child(col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(header)

	var seal_panel := PanelContainer.new()
	seal_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.CRIMSON, ThemePalette.CRIMSON_DEEP, 2, 4, false))
	seal_panel.custom_minimum_size = Vector2(54.0, 54.0)
	header.add_child(seal_panel)
	_end_seal_label = _make_label("退", 28, ThemePalette.PAPER_LIGHT, true)
	_end_seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_panel.add_child(_end_seal_label)

	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 0)
	header.add_child(title_col)
	_end_badge_label = _make_label("明嘉靖史载 · 见堡内水田，遂退", 9, ThemePalette.CRIMSON_DEEP, false)
	title_col.add_child(_end_badge_label)
	_end_title_label = _make_label("望田退敌", 32, ThemePalette.INK, true)
	title_col.add_child(_end_title_label)

	_end_desc_label = _make_label("", 11, ThemePalette.INK_SOFT, false)
	_end_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_desc_label.custom_minimum_size = Vector2(520.0, 40.0)
	_end_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_end_desc_label)

	var stats_row := HBoxContainer.new()
	stats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stats_row.add_theme_constant_override("separation", 8)
	col.add_child(stats_row)
	var captions := ["稻浪熟度", "慑敌次数", "击沉敌船", "暗渠相济"]
	for caption in captions:
		var tile := PanelContainer.new()
		tile.custom_minimum_size = Vector2(118.0, 58.0)
		tile.add_theme_stylebox_override("panel", _panel_style(ThemePalette.PAPER_DEEP, ThemePalette.with_alpha(ThemePalette.INK, 0.45), 1, 5, false))
		stats_row.add_child(tile)
		var tile_col := VBoxContainer.new()
		tile_col.alignment = BoxContainer.ALIGNMENT_CENTER
		tile_col.add_theme_constant_override("separation", 1)
		tile.add_child(tile_col)
		var caption_label := _make_label(caption, 9, ThemePalette.INK_SOFT, false)
		caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile_col.add_child(caption_label)
		var value_label := _make_label("0", 17, ThemePalette.INK, false, true)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile_col.add_child(value_label)
		_end_stat_values.append(value_label)

	var restart := _make_button("再守一局")
	restart.custom_minimum_size = Vector2(170.0, 36.0)
	restart.pressed.connect(func() -> void: restart_requested.emit())
	var restart_center := CenterContainer.new()
	restart_center.add_child(restart)
	col.add_child(restart_center)
	var hint := _make_label("按 R 亦可重开", 9, ThemePalette.INK_MIST, false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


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
	lines.append("士气 %d  稻浪 %d  第 %d 潮" % [_shown_morale, _shown_rice, _shown_wave])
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
	lines.append("暗渠 %d 次  渠道 %d 条" % [int(_network.stats.get(WaterNetwork.KEY_CULVERT_TRANSFERS, 0)), _network.get_canal_edges().size()])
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
