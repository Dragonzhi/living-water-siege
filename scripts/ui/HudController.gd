class_name HudController
extends Control
## 四角极简 HUD：把中轴线完整让给南北河道。
## 左上：敌军士气 / 稻浪熟度 / 潮汐小印；右上：时长与暂停、重开、帮助；
## 左下：单行淡入事件播报；开局只留 2 秒竖排印章标题。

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

var _status_panel: PanelContainer
var _control_panel: PanelContainer
var _time_label: Label
var _wave_label: Label
var _morale_bar: ProgressBar
var _morale_value: Label
var _rice_bar: ProgressBar
var _rice_value: Label
var _tide_panel: PanelContainer
var _tide_glyph: Label
var _tide_time: Label

var _help_button: Button
var _help_panel: PanelContainer
var _help_body: Label
var _help_visible: bool = false

var _debug_panel: PanelContainer
var _debug_label: Label
var _debug_visible: bool = false
var _debug_timer: float = 0.0

var _pause_overlay: Control
var _pause_level_label: Label
var _pause_controls_label: Label

var _end_overlay: Control
var _end_seal_label: Label
var _end_badge_label: Label
var _end_title_label: Label
var _end_desc_label: Label
var _end_stat_values: Array[Label] = []
var _end_stat_captions: Array[Label] = []
var _end_next_button: Button

var _toast_row: HBoxContainer
var _toast_seal_panel: PanelContainer
var _toast_seal: Label
var _toast_text: Label
var _toast_queue: Array[Dictionary] = []
var _toast_busy: bool = false
var _toast_tween: Tween = null
var _end_tween: Tween = null

var _intro_node: Control = null
var _intro_tween: Tween = null

var _shown_morale: int = -1
var _shown_rice: int = -1
var _shown_wave: int = -1
var _last_tide_key: String = ""
var _paused: bool = false

# 昼 / 夜两套 UI 色，构建时统一取用
var _c_panel: Color = ThemePalette.PAPER_LIGHT
var _c_panel_alt: Color = ThemePalette.PAPER_DEEP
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
var _c_shadow: Color = Color(0.094, 0.118, 0.141, 0.2)
var _c_toast_outline: Color = ThemePalette.PAPER_LIGHT


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_palette()
	_rebuild_ui()
	_built = true
	resized.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")


func _exit_tree() -> void:
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()


func _process(delta: float) -> void:
	if _time_label != null:
		_time_label.text = _format_time(_elapsed)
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
	_refresh_level_texts()


func set_control_hints(network: WaterNetwork) -> void:
	_network = network
	if _network != null and _morale_bar != null:
		_morale_bar.max_value = _network.morale_max
	_refresh_level_texts()


func configure_end_actions(has_next: bool, next_label: String) -> void:
	_has_next = has_next
	_next_label = next_label
	if _end_next_button != null:
		_end_next_button.text = next_label if next_label != "" else "下一关"
		_end_next_button.visible = has_next


func set_paused(paused: bool) -> void:
	_paused = paused
	if _pause_overlay != null:
		_pause_overlay.visible = paused
	if paused:
		_set_help_visible(false)


func set_debug_visible(visible: bool) -> void:
	_debug_visible = visible
	if _debug_panel != null:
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
			_wave_label.text = "无尽 · 第 %d 潮" % wave_number
		else:
			_wave_label.text = "第 %d 潮" % wave_number


func update_tide(snapshot: Dictionary) -> void:
	var glyph := "潮"
	var time_text := "暗渠"
	var color := _c_text_mist
	var full_text := "潮信未起 · 暗渠自济"
	if bool(snapshot.get("enabled", false)):
		var phase_id := StringName(str(snapshot.get("id", "normal")))
		var phase_name := str(snapshot.get("name", "平潮"))
		var seconds: int = int(ceil(float(snapshot.get("seconds_left", 0.0))))
		var tag := str(snapshot.get("tag", ""))
		glyph = phase_name.substr(0, 1)
		time_text = "%ds" % seconds
		full_text = "%s潮信 · %s · %s" % [phase_name, tag, time_text]
		match phase_id:
			&"high":
				color = ThemePalette.WATER_HIGH
			&"low":
				color = ThemePalette.AMBER.darkened(0.08) if not _night_mode else ThemePalette.NIGHT_LANTERN
			_:
				color = ThemePalette.JADE if not _night_mode else ThemePalette.JADE_LIGHT
	var key := "%s|%s|%s" % [glyph, time_text, color.to_html()]
	if key == _last_tide_key:
		return
	_last_tide_key = key
	_tide_glyph.text = glyph
	_tide_time.text = time_text
	_tide_glyph.add_theme_color_override("font_color", color)
	_tide_time.add_theme_color_override("font_color", ThemePalette.with_alpha(color, 0.78))
	if _tide_panel != null:
		_tide_panel.add_theme_stylebox_override(
			"panel",
			_panel_style(_c_tile_bg, ThemePalette.with_alpha(color, 0.72), 1, 4, false, 2, 2)
		)
		_tide_panel.tooltip_text = full_text


func show_end(victory: bool, stats: Dictionary, reason: String) -> void:
	_set_help_visible(false)
	_clear_intro()
	_toast_queue.clear()
	_toast_busy = false
	if _toast_row != null:
		_toast_row.visible = false
	if _pause_overlay != null:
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
	if not is_inside_tree() or _toast_row == null:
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
	while _toast_queue.size() > 2:
		_toast_queue.pop_front()
	if not _toast_busy:
		_play_toast_queue()


func show_intro_title(chapter: String, level_name: String, endless: bool = false) -> void:
	if not is_inside_tree():
		return
	_clear_intro()
	var intro := VBoxContainer.new()
	intro.name = "IntroTitle"
	intro.position = Vector2(24.0, 146.0)
	intro.add_theme_constant_override("separation", 0)
	intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(intro)

	var seal_panel := PanelContainer.new()
	seal_panel.custom_minimum_size = Vector2(24.0, 24.0)
	seal_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	seal_panel.add_theme_stylebox_override("panel", _panel_style(_c_accent, _c_accent_deep, 1, 3, false, 2, 1))
	intro.add_child(seal_panel)
	var seal_label := _make_label("望", 12, ThemePalette.PAPER_LIGHT, true)
	seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_panel.add_child(seal_label)

	for character in ["活", "水", "围", "城"]:
		var label := _make_label(character, 26, ThemePalette.with_alpha(_c_text, 0.84), true)
		label.custom_minimum_size = Vector2(36.0, 29.0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		intro.add_child(label)

	var caption := ""
	if endless:
		caption = "无尽守望 · %s" % level_name
	else:
		caption = "%s · %s" % [chapter, level_name]
	var subtitle := _make_label(caption, 9, ThemePalette.with_alpha(_c_text, 0.68), false)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	intro.add_child(subtitle)

	intro.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_intro_node = intro
	_intro_tween = create_tween()
	_intro_tween.tween_property(intro, "modulate:a", 1.0, 0.28)
	_intro_tween.tween_interval(1.38)
	_intro_tween.tween_property(intro, "modulate:a", 0.0, 0.34)
	_intro_tween.tween_callback(_finish_intro)


# ---------------------------------------------------------------------------
# 主题与重建
# ---------------------------------------------------------------------------
func _apply_palette() -> void:
	if _night_mode:
		_c_panel = Color("#101B26")
		_c_panel_alt = Color("#1A2836")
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
		_c_shadow = Color(0.0, 0.0, 0.0, 0.38)
		_c_toast_outline = Color(0.02, 0.035, 0.06, 0.88)
	else:
		_c_panel = ThemePalette.PAPER_LIGHT
		_c_panel_alt = ThemePalette.PAPER_DEEP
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
		_c_shadow = Color(0.094, 0.118, 0.141, 0.2)
		_c_toast_outline = ThemePalette.PAPER_LIGHT


func _rebuild_ui() -> void:
	_clear_intro()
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
	_shown_morale = -1
	_shown_rice = -1
	_shown_wave = -1
	_last_tide_key = ""
	_help_visible = false
	_build_status_strip()
	_build_top_right()
	_build_toast()
	_build_help_panel()
	_build_debug_panel()
	_build_pause_overlay()
	_build_end_overlay()
	_help_panel.visible = false
	_debug_panel.visible = _debug_visible
	_end_overlay.visible = false
	_pause_overlay.visible = false
	_refresh_level_texts()
	if _network != null:
		if _morale_bar != null:
			_morale_bar.max_value = _network.morale_max
	call_deferred("_apply_responsive_layout")


# ---------------------------------------------------------------------------
# 构建 UI
# ---------------------------------------------------------------------------
func _build_status_strip() -> void:
	_status_panel = PanelContainer.new()
	_status_panel.anchor_left = 0.0
	_status_panel.anchor_right = 0.0
	_status_panel.anchor_top = 0.0
	_status_panel.anchor_bottom = 0.0
	_status_panel.offset_left = 16.0
	_status_panel.offset_right = 400.0
	_status_panel.offset_top = 8.0
	_status_panel.offset_bottom = 56.0
	_status_panel.custom_minimum_size = Vector2(240.0, 46.0)
	_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(_panel_color(0.84), ThemePalette.with_alpha(_c_border, 0.42), 1, 5, false, 8, 4)
	)
	add_child(_status_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_panel.add_child(row)

	var bars := VBoxContainer.new()
	bars.add_theme_constant_override("separation", 2)
	bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bars)

	var morale_row := HBoxContainer.new()
	morale_row.add_theme_constant_override("separation", 4)
	morale_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars.add_child(morale_row)
	var morale_caption := _make_label("敌军士气", 9, _c_accent, false)
	morale_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	morale_row.add_child(morale_caption)
	_morale_value = _make_label("100%", 9, _c_accent, false, true)
	morale_row.add_child(_morale_value)
	_morale_bar = _make_status_bar(_c_accent, 5.0)
	bars.add_child(_morale_bar)

	var rice_row := HBoxContainer.new()
	rice_row.add_theme_constant_override("separation", 4)
	rice_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars.add_child(rice_row)
	var rice_caption := _make_label("稻浪熟度", 9, _c_rice, false)
	rice_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rice_row.add_child(rice_caption)
	_rice_value = _make_label("0%", 9, _c_rice, false, true)
	rice_row.add_child(_rice_value)
	_rice_bar = _make_status_bar(ThemePalette.RIPE, 5.0)
	bars.add_child(_rice_bar)

	_tide_panel = PanelContainer.new()
	_tide_panel.custom_minimum_size = Vector2(44.0, 38.0)
	_tide_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tide_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_tide_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(_c_tile_bg, ThemePalette.with_alpha(_c_text_mist, 0.6), 1, 4, false, 2, 2)
	)
	row.add_child(_tide_panel)
	var tide_col := VBoxContainer.new()
	tide_col.add_theme_constant_override("separation", -2)
	tide_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tide_panel.add_child(tide_col)
	_tide_glyph = _make_label("潮", 15, _c_text_mist, true)
	_tide_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tide_col.add_child(_tide_glyph)
	_tide_time = _make_label("暗渠", 8, _c_text_mist, false, true)
	_tide_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tide_col.add_child(_tide_time)


func _build_top_right() -> void:
	_control_panel = PanelContainer.new()
	_control_panel.anchor_left = 1.0
	_control_panel.anchor_right = 1.0
	_control_panel.anchor_top = 0.0
	_control_panel.anchor_bottom = 0.0
	_control_panel.offset_left = -312.0
	_control_panel.offset_right = -16.0
	_control_panel.offset_top = 8.0
	_control_panel.offset_bottom = 56.0
	_control_panel.custom_minimum_size = Vector2(250.0, 46.0)
	_control_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_control_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(_panel_color(0.84), ThemePalette.with_alpha(_c_border, 0.42), 1, 5, false, 8, 4)
	)
	add_child(_control_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.alignment = BoxContainer.ALIGNMENT_END
	_control_panel.add_child(row)

	var time_col := VBoxContainer.new()
	time_col.add_theme_constant_override("separation", -2)
	time_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(time_col)
	_wave_label = _make_label("第 1 潮", 8, _c_text_mist, false, true)
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_col.add_child(_wave_label)
	_time_label = _make_label("00:00", 16, _c_text, false, true)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_col.add_child(_time_label)

	var separator := ColorRect.new()
	separator.color = ThemePalette.with_alpha(_c_text, 0.22)
	separator.custom_minimum_size = Vector2(1.0, 24.0)
	separator.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	separator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(separator)

	var pause_button := _make_button("暂停 P")
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	row.add_child(pause_button)
	var restart_button := _make_button("重开 R")
	restart_button.pressed.connect(func() -> void: restart_requested.emit())
	row.add_child(restart_button)
	_help_button = _make_button("?")
	_help_button.custom_minimum_size = Vector2(26.0, 26.0)
	_help_button.pressed.connect(_toggle_help)
	row.add_child(_help_button)


func _build_toast() -> void:
	_toast_row = HBoxContainer.new()
	_toast_row.anchor_left = 0.0
	_toast_row.anchor_right = 0.0
	_toast_row.anchor_top = 1.0
	_toast_row.anchor_bottom = 1.0
	_toast_row.offset_left = 16.0
	_toast_row.offset_right = 560.0
	_toast_row.offset_top = -46.0
	_toast_row.offset_bottom = -16.0
	_toast_row.add_theme_constant_override("separation", 7)
	_toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_row.visible = false
	add_child(_toast_row)

	_toast_seal_panel = PanelContainer.new()
	_toast_seal_panel.custom_minimum_size = Vector2(22.0, 22.0)
	_toast_seal_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toast_seal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_row.add_child(_toast_seal_panel)
	_toast_seal = _make_label("渠", 11, ThemePalette.PAPER_LIGHT, true)
	_toast_seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_seal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_seal_panel.add_child(_toast_seal)

	_toast_text = _make_label("暗渠相济", 11, _c_text, false)
	_toast_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toast_text.clip_text = true
	_toast_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_toast_text.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_text.add_theme_constant_override("outline_size", 4)
	_toast_row.add_child(_toast_text)


func _build_help_panel() -> void:
	_help_panel = PanelContainer.new()
	_help_panel.anchor_left = 1.0
	_help_panel.anchor_right = 1.0
	_help_panel.anchor_top = 1.0
	_help_panel.anchor_bottom = 1.0
	_help_panel.offset_left = -332.0
	_help_panel.offset_right = -16.0
	_help_panel.offset_top = -254.0
	_help_panel.offset_bottom = -16.0
	_help_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(_panel_color(0.94), _c_border, 1, 6, true, 12, 8)
	)
	_help_panel.visible = false
	add_child(_help_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	_help_panel.add_child(col)
	var title := _make_label("军情 · 操作", 15, _c_text, true)
	col.add_child(title)
	var divider := ColorRect.new()
	divider.color = ThemePalette.with_alpha(_c_border, 0.28)
	divider.custom_minimum_size = Vector2(0.0, 1.0)
	col.add_child(divider)
	_help_body = _make_label("", 10, _c_text_soft, false)
	_help_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_body.custom_minimum_size = Vector2(292.0, 190.0)
	_help_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	col.add_child(_help_body)


func _build_debug_panel() -> void:
	_debug_panel = PanelContainer.new()
	_debug_panel.anchor_left = 1.0
	_debug_panel.anchor_right = 1.0
	_debug_panel.anchor_top = 0.0
	_debug_panel.anchor_bottom = 0.0
	_debug_panel.offset_left = -304.0
	_debug_panel.offset_right = -16.0
	_debug_panel.offset_top = 62.0
	_debug_panel.offset_bottom = 366.0
	_debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(ThemePalette.with_alpha(ThemePalette.INK, 0.9), ThemePalette.AMBER, 1, 5, false, 10, 7)
	)
	_debug_panel.visible = false
	add_child(_debug_panel)
	_debug_label = _make_label("", 10, ThemePalette.PAPER_LIGHT, false, true)
	_debug_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	card.custom_minimum_size = Vector2(460.0, 300.0)
	card.add_theme_stylebox_override("panel", _panel_style(_c_panel, _c_border, 2, 8, true, 18, 14))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 7)
	card.add_child(col)
	var title := _make_label("水枢暂歇", 28, _c_text, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_pause_level_label = _make_label("", 11, _c_accent, true)
	_pause_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_pause_level_label)
	_pause_controls_label = _make_label("", 10, _c_text_soft, false)
	_pause_controls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_controls_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_controls_label.custom_minimum_size = Vector2(400.0, 74.0)
	col.add_child(_pause_controls_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 10)
	col.add_child(buttons)
	var resume := _make_button("继续守城")
	resume.custom_minimum_size = Vector2(116.0, 34.0)
	resume.pressed.connect(func() -> void: pause_requested.emit())
	buttons.add_child(resume)
	var restart := _make_button("重新开局")
	restart.custom_minimum_size = Vector2(116.0, 34.0)
	restart.pressed.connect(func() -> void: restart_requested.emit())
	buttons.add_child(restart)
	var menu := _make_button("返回营地")
	menu.custom_minimum_size = Vector2(116.0, 34.0)
	menu.pressed.connect(func() -> void: menu_requested.emit())
	buttons.add_child(menu)

	var hint := _make_label("P / Esc 继续 · 调试：F3 水网 · F4 潮汐", 9, _c_text_mist, false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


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
	card.add_theme_stylebox_override("panel", _panel_style(_c_panel, _c_border, 3, 9, true, 18, 14))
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
	seal_panel.add_theme_stylebox_override("panel", _panel_style(_c_accent, _c_accent_deep, 2, 4, false, 10, 8))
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
		tile.add_theme_stylebox_override("panel", _panel_style(_c_tile_bg, ThemePalette.with_alpha(_c_border, 0.45), 1, 5, false, 10, 6))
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
func _refresh_level_texts() -> void:
	if _pause_level_label != null:
		var prefix := _level_chapter
		if prefix == "":
			prefix = "永昌堡"
		if _endless_mode:
			_pause_level_label.text = "无尽守望 · %s" % _level_name
		else:
			_pause_level_label.text = "%s · %s" % [prefix, _level_name]
	if _pause_controls_label != null:
		_pause_controls_label.text = _line_controls()
	if _help_body != null:
		_help_body.text = _help_body_text()


func _help_body_text() -> String:
	var lines: Array[String] = []
	if _level_objective != "":
		lines.append("军情：%s" % _level_objective)
		lines.append("")
	var gate_keys := _shortcut_list(true)
	var valve_keys := _shortcut_list(false)
	if gate_keys != "":
		lines.append("水门开合：%s" % gate_keys)
	if valve_keys != "":
		lines.append("引水闸：%s" % valve_keys)
	lines.append("活水守望令：Space")
	lines.append("暂歇：P / Esc　重开：R")
	lines.append("点击水门、引水闸、书院亦可操作。")
	lines.append("闭闸蓄压；45% 开闸成激流，75% 掀狂澜。")
	lines.append("")
	lines.append("调试：F3 水网 · F4 潮汐")
	return "\n".join(lines)


func _line_controls() -> String:
	var gate_keys := _shortcut_list(true)
	var valve_keys := _shortcut_list(false)
	var lines: Array[String] = []
	if gate_keys != "" and valve_keys != "":
		lines.append("水门 %s　引水闸 %s" % [gate_keys, valve_keys])
	elif gate_keys != "":
		lines.append("水门 %s" % gate_keys)
	elif valve_keys != "":
		lines.append("引水闸 %s" % valve_keys)
	else:
		lines.append("点击水门、引水闸、书院操作")
	lines.append("Space 守望令　P / Esc 暂歇　R 重开")
	return "\n".join(lines)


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
	lines.append("均压 %d  均熟 %d  健田 %d" % [
		int(round(_network.get_average_pressure())),
		int(round(_network.get_average_maturity())),
		_network.get_healthy_field_count(),
	])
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


# ---------------------------------------------------------------------------
# 播报
# ---------------------------------------------------------------------------
func _play_toast_queue() -> void:
	if _toast_busy or _toast_queue.is_empty():
		return
	_toast_busy = true
	var data: Dictionary = _toast_queue.pop_front()
	_apply_toast(data)
	_toast_row.visible = true
	_toast_row.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_row, "modulate:a", 1.0, 0.14)
	_toast_tween.tween_interval(1.55)
	_toast_tween.tween_property(_toast_row, "modulate:a", 0.0, 0.26)
	_toast_tween.tween_callback(_on_toast_finished)


func _apply_toast(data: Dictionary) -> void:
	var warn: bool = bool(data.get("warn", false))
	_toast_seal.text = str(data.get("seal", "渠"))
	var title := str(data.get("title", ""))
	var subtitle := str(data.get("subtitle", ""))
	if subtitle == "":
		_toast_text.text = title
	else:
		_toast_text.text = "%s · %s" % [title, subtitle]
	var seal_color: Color = _c_accent_deep if warn else _c_accent
	_toast_seal_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(seal_color, ThemePalette.with_alpha(_c_border, 0.8), 1, 3, false, 2, 1)
	)
	_toast_text.add_theme_color_override("font_color", _c_accent if warn else _c_text)
	_toast_text.add_theme_color_override("font_outline_color", _c_toast_outline)


func _on_toast_finished() -> void:
	_toast_tween = null
	_toast_row.visible = false
	_toast_busy = false
	if not _toast_queue.is_empty():
		_play_toast_queue()


# ---------------------------------------------------------------------------
# 响应式与辅助
# ---------------------------------------------------------------------------
func _apply_responsive_layout() -> void:
	if _status_panel == null or _control_panel == null:
		return
	var width: float = maxf(320.0, size.x)
	var max_side: float = maxf(190.0, width * 0.5 - 58.0)
	var status_width: float = minf(384.0, max_side)
	var control_width: float = minf(296.0, max_side)
	_status_panel.offset_right = 16.0 + status_width
	_control_panel.offset_left = -16.0 - control_width
	_control_panel.offset_right = -16.0
	if _toast_row != null:
		_toast_row.offset_right = 16.0 + minf(544.0, max_side)
	if _help_panel != null:
		_help_panel.offset_left = -16.0 - minf(316.0, maxf(220.0, width * 0.46))


func _toggle_help() -> void:
	_set_help_visible(not _help_visible)


func _set_help_visible(value: bool) -> void:
	_help_visible = value
	if _help_panel != null:
		_help_panel.visible = value
	if _help_button != null:
		_help_button.text = "×" if value else "?"


func _finish_intro() -> void:
	_intro_tween = null
	if _intro_node != null and is_instance_valid(_intro_node):
		_intro_node.queue_free()
	_intro_node = null


func _clear_intro() -> void:
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	_intro_tween = null
	if _intro_node != null and is_instance_valid(_intro_node):
		_intro_node.queue_free()
	_intro_node = null


func _panel_color(alpha: float) -> Color:
	return ThemePalette.with_alpha(_c_panel, alpha)


func _panel_style(
	background: Color,
	border: Color,
	border_width: int = 1,
	radius: int = 5,
	with_shadow: bool = false,
	margin_h: float = 8.0,
	margin_v: float = 5.0
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_h
	style.content_margin_right = margin_h
	style.content_margin_top = margin_v
	style.content_margin_bottom = margin_v
	if with_shadow:
		style.shadow_color = _c_shadow
		style.shadow_size = 5
		style.shadow_offset = Vector2(2.0, 3.0)
	return style


func _make_status_bar(fill_color: Color, height: float = 6.0) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, height)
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
	button.add_theme_font_size_override("font_size", 10)
	button.add_theme_font_override("font", ThemePalette.sans_font())
	button.add_theme_color_override("font_color", _c_button_text)
	button.add_theme_color_override("font_hover_color", _c_button_hover_text)
	button.add_theme_color_override("font_pressed_color", _c_button_hover_text)
	button.add_theme_stylebox_override("normal", _button_style(_c_button_bg, ThemePalette.with_alpha(_c_border, 0.72)))
	button.add_theme_stylebox_override("hover", _button_style(_c_button_hover, _c_border))
	button.add_theme_stylebox_override("pressed", _button_style(_c_accent_deep, _c_border))
	button.custom_minimum_size = Vector2(52.0, 26.0)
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


func _format_time(seconds: float) -> String:
	var total := int(maxf(0.0, seconds))
	var minutes := total / 60
	var secs := total % 60
	return "%02d:%02d" % [minutes, secs]
