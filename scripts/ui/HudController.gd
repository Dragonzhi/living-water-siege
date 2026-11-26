class_name HudController
extends Control
## 克制去数值化的 HUD。
## 常规只展示：关卡题名、守城时长、朱砂方印播报、底部操作提示与情境耳语。
## 具体水压/水位/熟度数值只在 F3 调试面板中出现。
## 中元夜守时切换为暗色漆木与暖灯纸的夜间配色。

signal pause_requested
signal restart_requested
signal next_level_requested
signal menu_requested

var _network: WaterNetwork = null
var _elapsed: float = 0.0
var _level_chapter: String = ""
var _level_name: String = ""
var _level_objective: String = ""
var _endless_mode: bool = false
var _night_mode: bool = false
var _built: bool = false
var _has_next: bool = false
var _next_label: String = ""

var _title_label: Label
var _chapter_label: Label
var _time_label: Label
var _time_caption: Label
var _whisper_panel: PanelContainer
var _whisper_label: Label
var _debug_panel: PanelContainer
var _debug_label: Label
var _pause_overlay: Control
var _hint_row: HBoxContainer

var _morale_bar: ProgressBar
var _morale_value: Label
var _morale_caption: Label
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
var _end_stat_captions: Array[Label] = []
var _end_next_button: Button

var _toast_panel: PanelContainer
var _toast_seal: Label
var _toast_seal_panel: PanelContainer
var _toast_title: Label
var _toast_subtitle: Label
var _toast_queue: Array[Dictionary] = []
var _toast_busy: bool = false
var _toast_tween: Tween = null
var _end_tween: Tween = null

var _hint_timer: float = 0.0
var _debug_timer: float = 0.0
var _debug_visible: bool = false
var _paused: bool = false
var _last_hint: String = ""

# 昼 / 夜两套 UI 色，构建时统一取用
var _c_panel: Color = ThemePalette.PAPER_LIGHT
var _c_panel_alt: Color = ThemePalette.PAPER_DEEP
var _c_panel_soft: Color = ThemePalette.PAPER_LIGHT
var _c_border: Color = ThemePalette.INK
var _c_text: Color = ThemePalette.INK
var _c_text_soft: Color = ThemePalette.INK_SOFT
var _c_text_mist: Color = ThemePalette.INK_MIST
var _c_accent: Color = ThemePalette.CRIMSON
var _c_accent_deep: Color = ThemePalette.CRIMSON_DEEP
var _c_rice: Color = ThemePalette.RIPE.darkened(0.28)
var _c_bar_bg: Color = ThemePalette.INK
var _c_button_bg: Color = ThemePalette.PAPER_LIGHT
var _c_button_text: Color = ThemePalette.INK
var _c_button_hover: Color = ThemePalette.INK
var _c_button_hover_text: Color = ThemePalette.PAPER_LIGHT
var _c_veil: Color = Color(0.06, 0.08, 0.1, 0.7)
var _c_tile_bg: Color = ThemePalette.PAPER_DEEP
var _c_shadow: Color = Color(0.094, 0.118, 0.141, 0.24)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_palette()
	_rebuild_ui()
	_built = true


func _exit_tree() -> void:
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()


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


func set_night_mode(enabled: bool) -> void:
	if _night_mode == enabled:
		return
	_night_mode = enabled
	_apply_palette()
	if _built:
		_rebuild_ui()


func set_level_info(chapter: String, level_name: String, objective: String, endless: bool = false) -> void:
	_level_chapter = chapter
	_level_name = level_name
	_level_objective = objective
	_endless_mode = endless
	var prefix := chapter
	if prefix == "":
		prefix = "永昌堡"
	if endless:
		_chapter_label.text = "无尽守望 · %s" % level_name
	else:
		_chapter_label.text = "%s · %s" % [prefix, level_name]
	_title_label.text = "活水围城"
	if _morale_caption != null:
		_morale_caption.text = "敌军士气 · 溃则潮急" if endless else "敌军士气 · 归零退敌"
	if objective != "":
		_chapter_label.tooltip_text = objective


func set_control_hints(network: WaterNetwork) -> void:
	_network = network
	if _network != null and _morale_bar != null:
		_morale_bar.max_value = _network.morale_max
	_rebuild_hints()


func configure_end_actions(has_next: bool, next_label: String) -> void:
	_has_next = has_next
	_next_label = next_label
	if _end_next_button != null:
		_end_next_button.text = next_label if next_label != "" else "下一关"
		_end_next_button.visible = has_next


func set_paused(paused: bool) -> void:
	_paused = paused
	_pause_overlay.visible = paused


func set_debug_visible(visible: bool) -> void:
	_debug_visible = visible
	_debug_panel.visible = visible
	if visible:
		_refresh_debug()


func update_runtime(network: WaterNetwork, elapsed: float, morale: float, wave_number: int) -> void:
	_network = network
	_elapsed = elapsed
	var max_morale: float = network.morale_max if network != null else 100.0
	var morale_int: int = int(round(clampf(morale, 0.0, max_morale)))
	if morale_int != _shown_morale:
		_shown_morale = morale_int
		if _morale_bar.max_value != max_morale:
			_morale_bar.max_value = max_morale
		_morale_bar.value = float(morale_int)
		_morale_value.text = "%d%%" % int(round(morale_int / maxf(1.0, max_morale) * 100.0))
	var rice: float = network.get_average_maturity() if network != null else 0.0
	var rice_int: int = int(round(clampf(rice, 0.0, 100.0)))
	if rice_int != _shown_rice:
		_shown_rice = rice_int
		_rice_bar.value = float(rice_int)
		_rice_value.text = "%d%%" % rice_int
	if wave_number != _shown_wave:
		_shown_wave = wave_number
		if _endless_mode:
			_time_caption.text = "无尽守望 · 第 %d 潮" % wave_number
		else:
			_time_caption.text = "第 %d 潮 · 守城时长" % wave_number


func update_tide(snapshot: Dictionary) -> void:
	var text := "潮信未起 · 暗渠自济"
	var color := _c_text_mist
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
				color = ThemePalette.AMBER.darkened(0.1) if not _night_mode else ThemePalette.NIGHT_LANTERN
			_:
				color = ThemePalette.JADE if not _night_mode else ThemePalette.JADE_LIGHT
	if text != _last_tide_text:
		_last_tide_text = text
		_tide_label.text = text
		_tide_label.add_theme_color_override("font_color", color)


func show_end(victory: bool, stats: Dictionary, reason: String) -> void:
	_pause_overlay.visible = false
	_paused = false
	_end_overlay.visible = true
	_end_overlay.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	_end_tween = create_tween()
	_end_tween.tween_property(_end_overlay, "modulate:a", 1.0, 0.28)

	var endless: bool = bool(stats.get("endless", false)) or _endless_mode
	var wave: int = int(stats.get("wave", _shown_wave))
	if endless:
		_end_seal_label.text = "守"
		_end_badge_label.text = "无尽守望 · 第 %d 潮" % wave
		_end_title_label.text = "守望止息"
		_end_desc_label.text = "水门告破，此夜守望止于第 %d 潮。击沉敌船 %d 艘，稻浪熟度 %d%%。" % [
			wave,
			int(stats.get("ships", 0)),
			int(stats.get("rice", 0)),
		]
		_set_end_captions(["稻浪熟度", "慑敌次数", "击沉敌船", "守城潮数"])
		_set_end_values([
			"%d%%" % int(stats.get("rice", 0)),
			"%d 次" % int(stats.get("deter", 0)),
			"%d" % int(stats.get("ships", 0)),
			"%d" % wave,
		])
	else:
		_end_seal_label.text = "退" if victory else "失"
		if victory:
			_end_badge_label.text = "明嘉靖史载 · 见堡内水田，遂退"
			_end_title_label.text = "望田退敌"
			_end_desc_label.text = "四门暗渠守望相助，城内百亩稻浪翻涌。敌酋登高望田心怯，士气瓦解、全军溃退！"
		else:
			_end_badge_label.text = "水门告破 · %s" % (reason if reason != "" else "城防失守")
			_end_title_label.text = "城门失守"
			_end_desc_label.text = "闭闸可蓄压，暗渠会自动驰援危门。45% 开闸成激流，75% 开闸掀狂澜；留意望楼号角，及时稳田。"
		_set_end_captions(["稻浪熟度", "慑敌次数", "击沉敌船", "暗渠相济"])
		_set_end_values([
			"%d%%" % int(stats.get("rice", 0)),
			"%d 次" % int(stats.get("deter", 0)),
			"%d" % int(stats.get("ships", 0)),
			"%d 次" % int(stats.get("culvert", 0)),
		])

	if _end_next_button != null:
		_end_next_button.visible = _has_next and victory
		_end_next_button.text = _next_label if _next_label != "" else "下一关"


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
# 主题与重建
# ---------------------------------------------------------------------------
func _apply_palette() -> void:
	if _night_mode:
		_c_panel = Color("#101B26")
		_c_panel_alt = Color("#1A2836")
		_c_panel_soft = Color("#0C151E")
		_c_border = Color("#A97735")
		_c_text = Color("#F3E3C4")
		_c_text_soft = Color("#C9B790")
		_c_text_mist = Color("#8FA0AA")
		_c_accent = Color("#D9543D")
		_c_accent_deep = Color("#B93B2C")
		_c_rice = ThemePalette.RIPE_LIGHT
		_c_bar_bg = Color("#060B10")
		_c_button_bg = Color("#1B2A37")
		_c_button_text = Color("#F3E3C4")
		_c_button_hover = Color("#C74A38")
		_c_button_hover_text = Color("#FFF3D8")
		_c_veil = Color(0.02, 0.035, 0.06, 0.74)
		_c_tile_bg = Color("#15222E")
		_c_shadow = Color(0.0, 0.0, 0.0, 0.42)
	else:
		_c_panel = ThemePalette.PAPER_LIGHT
		_c_panel_alt = ThemePalette.PAPER_DEEP
		_c_panel_soft = ThemePalette.PAPER_LIGHT
		_c_border = ThemePalette.INK
		_c_text = ThemePalette.INK
		_c_text_soft = ThemePalette.INK_SOFT
		_c_text_mist = ThemePalette.INK_MIST
		_c_accent = ThemePalette.CRIMSON
		_c_accent_deep = ThemePalette.CRIMSON_DEEP
		_c_rice = ThemePalette.RIPE.darkened(0.28)
		_c_bar_bg = ThemePalette.INK
		_c_button_bg = ThemePalette.PAPER_LIGHT
		_c_button_text = ThemePalette.INK
		_c_button_hover = ThemePalette.INK
		_c_button_hover_text = ThemePalette.PAPER_LIGHT
		_c_veil = Color(0.06, 0.08, 0.1, 0.7)
		_c_tile_bg = ThemePalette.PAPER_DEEP
		_c_shadow = Color(0.094, 0.118, 0.141, 0.24)


func _rebuild_ui() -> void:
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = null
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	_end_tween = null
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_end_stat_values.clear()
	_end_stat_captions.clear()
	_toast_queue.clear()
	_toast_busy = false
	_hint_row = null
	_end_next_button = null
	_shown_morale = -1
	_shown_rice = -1
	_shown_wave = -1
	_last_tide_text = ""
	_last_hint = ""
	_build_top_bar()
	_build_bottom_bar()
	_build_toast()
	_build_debug_panel()
	_build_pause_overlay()
	_build_end_overlay()
	_debug_panel.visible = _debug_visible
	_end_overlay.visible = false
	_pause_overlay.visible = false
	if _network != null:
		_rebuild_hints()
		if _morale_bar != null:
			_morale_bar.max_value = _network.morale_max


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
	title_panel.add_theme_stylebox_override("panel", _panel_style(_panel_color(0.95), _c_border, 2, 7, true))
	title_panel.custom_minimum_size = Vector2(372.0, 74.0)
	title_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(title_panel)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	title_panel.add_child(title_row)

	var seal_panel := PanelContainer.new()
	seal_panel.add_theme_stylebox_override("panel", _panel_style(_c_accent, _c_accent_deep, 2, 3, false))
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
	_title_label = _make_label("活水围城", 23, _c_text, true)
	title_line.add_child(_title_label)
	var sub := _make_label("望田退敌", 11, _c_accent, true)
	sub.size_flags_vertical = Control.SIZE_SHRINK_END
	title_line.add_child(sub)

	_chapter_label = _make_label("第一章 · 引水入城", 11, _c_text_soft, false)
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
	right_panel.add_theme_stylebox_override("panel", _panel_style(_panel_color(0.95), _c_border, 2, 7, true))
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
	_time_caption = _make_label("第 1 潮 · 守城时长", 10, _c_text_soft, false)
	_time_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_col.add_child(_time_caption)
	_time_label = _make_label("00:00", 20, _c_text, false, true)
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
	panel.add_theme_stylebox_override("panel", _panel_style(_panel_color(0.95), _c_border, 2, 7, true))
	panel.custom_minimum_size = Vector2(332.0, 74.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)

	# 敌军士气
	var morale_row := HBoxContainer.new()
	morale_row.add_theme_constant_override("separation", 6)
	col.add_child(morale_row)
	_morale_caption = _make_label("敌军士气 · 溃则潮急" if _endless_mode else "敌军士气 · 归零退敌", 9, _c_accent, false)
	_morale_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	morale_row.add_child(_morale_caption)
	_morale_value = _make_label("100%", 10, _c_accent, false, true)
	morale_row.add_child(_morale_value)
	_morale_bar = _make_status_bar(_c_accent)
	col.add_child(_morale_bar)

	# 城内稻浪
	var rice_row := HBoxContainer.new()
	rice_row.add_theme_constant_override("separation", 6)
	col.add_child(rice_row)
	var rice_caption := _make_label("城内稻浪熟度", 9, _c_rice, false)
	rice_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rice_row.add_child(rice_caption)
	_rice_value = _make_label("0%", 10, _c_rice, false, true)
	rice_row.add_child(_rice_value)
	_rice_bar = _make_status_bar(ThemePalette.RIPE)
	col.add_child(_rice_bar)

	_tide_label = _make_label("潮信未起 · 暗渠自济", 9, _c_text_mist, false)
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
	background.bg_color = ThemePalette.with_alpha(_c_bar_bg, 0.82)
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
	_whisper_panel.add_theme_stylebox_override("panel", _panel_style(_panel_color(0.9), ThemePalette.with_alpha(_c_border, 0.55), 1, 6, false))
	add_child(_whisper_panel)
	_whisper_label = _make_label("点击水门或按 W/A/S/D 蓄压泄洪", 12, _c_text, true)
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
	bar.add_theme_stylebox_override("panel", _panel_style(_panel_color(0.94), _c_border, 2, 7, true))
	add_child(bar)

	_hint_row = HBoxContainer.new()
	_hint_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint_row.add_theme_constant_override("separation", 10)
	_hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_hint_row)
	_rebuild_hints()


func _rebuild_hints() -> void:
	if _hint_row == null:
		return
	for child in _hint_row.get_children():
		_hint_row.remove_child(child)
		child.queue_free()
	var gate_keys := _shortcut_list(true)
	var valve_keys := _shortcut_list(false)
	if gate_keys != "":
		_add_key_hint(_hint_row, gate_keys, "水门开合")
		_add_separator(_hint_row)
	if valve_keys != "":
		_add_key_hint(_hint_row, valve_keys, "引水闸")
		_add_separator(_hint_row)
	_add_key_hint(_hint_row, "点击", "水门 · 引水闸 · 书院")
	_add_separator(_hint_row)
	_add_key_hint(_hint_row, "Space", "守望令")
	_add_separator(_hint_row)
	_add_key_hint(_hint_row, "F3/F4", "调试/潮汐")


func _shortcut_list(gates: bool) -> String:
	if _network == null:
		return "W/A/S/D" if gates else "Q/E"
	var keys: Array[String] = []
	var order: Array[StringName] = _network.gate_order if gates else _network.valve_order
	for node_id in order:
		var shortcut := ""
		if gates:
			var gate := _network.get_gate(node_id)
			if gate != null and gate.enabled:
				shortcut = gate.shortcut
		else:
			var valve := _network.get_valve(node_id)
			if valve != null:
				shortcut = valve.shortcut
		if shortcut != "" and not keys.has(shortcut):
			keys.append(shortcut)
	return "/".join(keys)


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
	_toast_panel.add_theme_stylebox_override("panel", _panel_style(_panel_color(0.97), _c_border, 2, 7, true))
	_toast_panel.visible = false
	add_child(_toast_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(row)

	_toast_seal_panel = PanelContainer.new()
	_toast_seal_panel.add_theme_stylebox_override("panel", _panel_style(_c_accent, _c_accent_deep, 2, 3, false))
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
	_toast_title = _make_label("暗渠相济", 17, _c_text, true)
	text_col.add_child(_toast_title)
	_toast_subtitle = _make_label("高压水脉驰援低压水门", 10, _c_text_soft, false)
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
	veil.color = _c_veil
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(400.0, 230.0)
	card.add_theme_stylebox_override("panel", _panel_style(_c_panel, _c_border, 2, 8, true))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 9)
	card.add_child(col)
	var title := _make_label("水枢暂歇", 28, _c_text, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var subtitle := _make_label("按 P / Esc 或点击下方按钮继续守望", 11, _c_text_soft, false)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(subtitle)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 10)
	col.add_child(buttons)
	var resume := _make_button("继续守城")
	resume.custom_minimum_size = Vector2(112.0, 34.0)
	resume.pressed.connect(func() -> void: pause_requested.emit())
	buttons.add_child(resume)
	var restart := _make_button("重新开局")
	restart.custom_minimum_size = Vector2(112.0, 34.0)
	restart.pressed.connect(func() -> void: restart_requested.emit())
	buttons.add_child(restart)
	var menu := _make_button("返回营地")
	menu.custom_minimum_size = Vector2(112.0, 34.0)
	menu.pressed.connect(func() -> void: menu_requested.emit())
	buttons.add_child(menu)


func _build_end_overlay() -> void:
	_end_overlay = Control.new()
	_end_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_end_overlay.visible = false
	add_child(_end_overlay)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = _c_veil
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(620.0, 410.0)
	card.add_theme_stylebox_override("panel", _panel_style(_c_panel, _c_border, 3, 9, true))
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
	seal_panel.add_theme_stylebox_override("panel", _panel_style(_c_accent, _c_accent_deep, 2, 4, false))
	seal_panel.custom_minimum_size = Vector2(54.0, 54.0)
	header.add_child(seal_panel)
	_end_seal_label = _make_label("退", 28, ThemePalette.PAPER_LIGHT, true)
	_end_seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_panel.add_child(_end_seal_label)

	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 0)
	header.add_child(title_col)
	_end_badge_label = _make_label("明嘉靖史载 · 见堡内水田，遂退", 9, _c_accent, false)
	title_col.add_child(_end_badge_label)
	_end_title_label = _make_label("望田退敌", 32, _c_text, true)
	title_col.add_child(_end_title_label)

	_end_desc_label = _make_label("", 11, _c_text_soft, false)
	_end_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_desc_label.custom_minimum_size = Vector2(540.0, 42.0)
	_end_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_end_desc_label)

	var stats_row := HBoxContainer.new()
	stats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stats_row.add_theme_constant_override("separation", 8)
	col.add_child(stats_row)
	var captions := ["稻浪熟度", "慑敌次数", "击沉敌船", "暗渠相济"]
	for caption in captions:
		var tile := PanelContainer.new()
		tile.custom_minimum_size = Vector2(126.0, 58.0)
		tile.add_theme_stylebox_override("panel", _panel_style(_c_tile_bg, ThemePalette.with_alpha(_c_border, 0.45), 1, 5, false))
		stats_row.add_child(tile)
		var tile_col := VBoxContainer.new()
		tile_col.alignment = BoxContainer.ALIGNMENT_CENTER
		tile_col.add_theme_constant_override("separation", 1)
		tile.add_child(tile_col)
		var caption_label := _make_label(caption, 9, _c_text_soft, false)
		caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile_col.add_child(caption_label)
		_end_stat_captions.append(caption_label)
		var value_label := _make_label("0", 17, _c_text, false, true)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile_col.add_child(value_label)
		_end_stat_values.append(value_label)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 10)
	col.add_child(actions)
	_end_next_button = _make_button("下一关")
	_end_next_button.custom_minimum_size = Vector2(150.0, 36.0)
	_end_next_button.visible = _has_next
	_end_next_button.pressed.connect(func() -> void: next_level_requested.emit())
	actions.add_child(_end_next_button)
	var restart := _make_button("再守一局")
	restart.custom_minimum_size = Vector2(150.0, 36.0)
	restart.pressed.connect(func() -> void: restart_requested.emit())
	actions.add_child(restart)
	var menu := _make_button("返回营地")
	menu.custom_minimum_size = Vector2(150.0, 36.0)
	menu.pressed.connect(func() -> void: menu_requested.emit())
	actions.add_child(menu)

	var hint := _make_label("按 R 亦可重开", 9, _c_text_mist, false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


func _set_end_captions(captions: Array[String]) -> void:
	for i in range(mini(captions.size(), _end_stat_captions.size())):
		_end_stat_captions[i].text = captions[i]


func _set_end_values(values: Array[String]) -> void:
	for i in range(mini(values.size(), _end_stat_values.size())):
		_end_stat_values[i].text = values[i]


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
		var repairing_gate := _find_repairing_gate()
		if repairing_gate != null:
			hint = "%s闭门蓄压修补中，稳住水压可续补门体" % repairing_gate.display_name
		elif ready_gate != null and ready_gate.is_open == false and ready_gate.pressure >= 75.0:
			hint = "%s水压如沸，开闸可掀狂澜" % ready_gate.display_name
		elif _network.academy != null and _network.academy.charge >= 100.0:
			hint = "十三进士「活水守望令」已就绪"
		elif mature != null:
			hint = "%s稻浪转金，守住水位静候望田退敌" % mature.display_name
		else:
			hint = "闭闸蓄压 · 开闸泄洪 · 暗渠自会相济"
			if _network.repair_enabled:
				hint += " · 闭门高压可修门"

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


func _find_repairing_gate() -> WaterNetwork.Gate:
	if _network == null or not _network.repair_enabled:
		return null
	for gate_id in _network.gate_order:
		var gate := _network.get_gate(gate_id)
		if gate != null and gate.enabled and gate.repairing and gate.durability < gate.max_durability - 0.5:
			return gate
	return null


func _refresh_debug() -> void:
	if _network == null:
		_debug_label.text = "无关卡数据"
		return
	var lines: Array[String] = []
	lines.append("F3 · 水网调试%s" % (" · 无尽" if _endless_mode else ""))
	lines.append("士气 %d/%d  稻浪 %d  第 %d 潮" % [_shown_morale, int(_network.morale_max), _shown_rice, _shown_wave])
	lines.append("──────────────")
	for gate_id in _network.gate_order:
		var gate := _network.get_gate(gate_id)
		if gate == null:
			continue
		var state := "开" if gate.is_open else "闭"
		var repair_tag := "修" if gate.repairing else "  "
		lines.append("%s %s%s 压%3d 耐%3d" % [gate.display_name, state, repair_tag, int(round(gate.pressure)), int(round(gate.durability))])
	lines.append("──────────────")
	for field_id in _network.field_order:
		var field := _network.get_field(field_id)
		if field == null:
			continue
		lines.append("%s 水%3d 熟%3d %s" % [field.display_name, int(round(field.moisture)), int(round(field.maturity)), _state_text(field.state)])
	lines.append("──────────────")
	lines.append("均压 %d  均熟 %d" % [int(round(_network.get_average_pressure())), int(round(_network.get_average_maturity()))])
	lines.append("暗渠 %d 次  渠道 %d 条" % [int(_network.stats.get(WaterNetwork.KEY_CULVERT_TRANSFERS, 0)), _network.get_canal_edges().size()])
	if _network.repair_enabled:
		lines.append("修门阈值 %.0f%% · %.1f/s" % [_network.repair_threshold, _network.repair_rate])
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
	if _toast_busy or _toast_queue.is_empty():
		return
	_toast_busy = true
	var data: Dictionary = _toast_queue.pop_front()
	_apply_toast(data)
	_toast_panel.visible = true
	_toast_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_panel, "modulate:a", 1.0, 0.16)
	_toast_tween.tween_interval(2.35)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.26)
	_toast_tween.tween_callback(_on_toast_finished)


func _apply_toast(data: Dictionary) -> void:
	var warn: bool = bool(data.get("warn", false))
	_toast_seal.text = str(data.get("seal", "渠"))
	_toast_title.text = str(data.get("title", ""))
	_toast_subtitle.text = str(data.get("subtitle", ""))
	var seal_color: Color = _c_accent_deep if warn else _c_accent
	_toast_seal_panel.add_theme_stylebox_override("panel", _panel_style(seal_color, _c_border, 2, 3, false))
	_toast_title.add_theme_color_override("font_color", _c_accent if warn else _c_text)


func _on_toast_finished() -> void:
	_toast_tween = null
	_toast_panel.visible = false
	_toast_busy = false
	if not _toast_queue.is_empty():
		_play_toast_queue()


# ---------------------------------------------------------------------------
# 构建辅助
# ---------------------------------------------------------------------------
func _panel_color(alpha: float) -> Color:
	return ThemePalette.with_alpha(_c_panel, alpha)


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
		style.shadow_color = _c_shadow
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
	button.add_theme_color_override("font_color", _c_button_text)
	button.add_theme_color_override("font_hover_color", _c_button_hover_text)
	button.add_theme_color_override("font_pressed_color", _c_button_hover_text)
	button.add_theme_stylebox_override("normal", _button_style(_c_button_bg, _c_border))
	button.add_theme_stylebox_override("hover", _button_style(_c_button_hover, _c_border))
	button.add_theme_stylebox_override("pressed", _button_style(_c_accent_deep, _c_border))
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
	key_panel.add_theme_stylebox_override("panel", _panel_style(_c_panel_alt, _c_border, 1, 4, false))
	key_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(key_panel)
	var key_label := _make_label(key, 10, _c_text, false, true)
	key_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	key_panel.add_child(key_label)
	var label := _make_label(text, 10, _c_text_soft, false)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)


func _add_separator(row: HBoxContainer) -> void:
	var separator := ColorRect.new()
	separator.color = ThemePalette.with_alpha(_c_text, 0.25)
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
