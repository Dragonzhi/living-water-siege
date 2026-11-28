class_name HudController
extends Control
## 四角极简 HUD：把中轴线完整让给南北河道。
## 左上：敌军士气 / 稻浪熟度 / 潮汐小印；右上：时长与暂停、重开、帮助；
## 左下：单行淡入事件播报；开局只留 2 秒竖排印章标题。

signal pause_requested
signal restart_requested
signal next_level_requested
signal menu_requested
signal skill_requested


class TideArrow extends Control:
	## 潮汐方向小箭头：涨潮向上脉动，落潮向下，平潮为一道静水波。
	var phase_id: StringName = &"normal"
	var arrow_color: Color = Color("#5B7C8A")
	var _time: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(11.0, 13.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_state(p_phase: StringName, p_color: Color) -> void:
		phase_id = p_phase
		arrow_color = p_color
		queue_redraw()

	func _process(delta: float) -> void:
		_time += delta
		if phase_id == &"high":
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var pulse: float = 0.78 + 0.22 * sin(_time * 8.0) if phase_id == &"high" else 0.9
		var color := Color(arrow_color.r, arrow_color.g, arrow_color.b, arrow_color.a * pulse)
		if phase_id == &"high":
			draw_line(c + Vector2(0.0, 4.5), c + Vector2(0.0, -4.5), color, 1.7, true)
			draw_polyline(PackedVector2Array([
				c + Vector2(-3.2, -1.4),
				c + Vector2(0.0, -4.6),
				c + Vector2(3.2, -1.4),
			]), color, 1.7, true)
		elif phase_id == &"low":
			draw_line(c + Vector2(0.0, -4.5), c + Vector2(0.0, 4.5), color, 1.7, true)
			draw_polyline(PackedVector2Array([
				c + Vector2(-3.2, 1.4),
				c + Vector2(0.0, 4.6),
				c + Vector2(3.2, 1.4),
			]), color, 1.7, true)
		else:
			var wave := PackedVector2Array()
			for i in range(7):
				var t: float = float(i) / 6.0
				wave.append(c + Vector2(-4.5 + t * 9.0, sin(t * TAU) * 1.6))
			draw_polyline(wave, color, 1.4, true)


var _network: WaterNetwork = null
var _watchtower: WatchtowerScout = null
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
var _night_labels: NightWorldLabels
var _modal_root: Control
var _time_label: Label
var _wave_label: Label
var _morale_bar: ProgressBar
var _morale_value: Label
var _rice_bar: ProgressBar
var _rice_value: Label
var _tide_panel: PanelContainer
var _tide_glyph: Label
var _tide_time: Label
var _tide_bar: ProgressBar
var _tide_arrow: Control
var _morale_caption: Label
var _rice_caption: Label
var _pause_button: Button
var _restart_button: Button
var _skill_button: Button
var _skill_bar: ProgressBar
var _skill_ready_visual: bool = false
var _is_portrait: bool = false
var _tide_warning: bool = false
var _tide_warning_color: Color = Color("#8FB7C2")
var _tide_pulse: float = 0.0
var _tide_banner_root: PanelContainer
var _tide_banner_title: Label
var _tide_banner_sub: Label
var _tide_banner_tween: Tween = null

var _help_button: Button
var _help_panel: PanelContainer
var _help_body: Label
var _help_visible: bool = false
var _key_hint_buttons: Array[Button] = []

var _pause_overlay: Control
var _pause_level_label: Label
var _pause_controls_label: Label

var _tutorial_root: Control
var _tutorial_label: Label
var _tutorial_steps: Array[Dictionary] = []
var _tutorial_index: int = -1
var _tutorial_active: bool = false
var _tutorial_tween: Tween = null

var _end_overlay: Control
var _end_seal_label: Label
var _end_badge_label: Label
var _end_title_label: Label
var _end_desc_label: Label
var _end_stat_values: Array[Label] = []
var _end_stat_captions: Array[Label] = []
var _end_next_button: Button

var _toast_root: PanelContainer
var _toast_row: HBoxContainer
var _toast_seal_panel: PanelContainer
var _toast_seal: Label
var _toast_title: Label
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
	_bind_modal_layer()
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
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()
	if _tutorial_tween != null and _tutorial_tween.is_valid():
		_tutorial_tween.kill()


func prepare_scene_exit() -> void:
	## 场景重载前主动收束 HUD 上的 Tween 与临时节点，避免旧 UI 在释放后回写。
	_toast_queue.clear()
	_toast_busy = false
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = null
	if _end_tween != null and _end_tween.is_valid():
		_end_tween.kill()
	_end_tween = null
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()
	_tide_banner_tween = null
	if _tutorial_tween != null and _tutorial_tween.is_valid():
		_tutorial_tween.kill()
	_tutorial_tween = null
	_tutorial_active = false
	if _tutorial_root != null and is_instance_valid(_tutorial_root):
		_tutorial_root.visible = false
	_clear_intro()
	_set_help_visible(false)
	if _toast_root != null and is_instance_valid(_toast_root):
		_toast_root.visible = false
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		_pause_overlay.visible = false
	if _end_overlay != null and is_instance_valid(_end_overlay):
		_end_overlay.visible = false
	if _tide_banner_root != null and is_instance_valid(_tide_banner_root):
		_tide_banner_root.visible = false
	_paused = false


func _process(delta: float) -> void:
	if _time_label != null:
		var time_text := _format_time(_elapsed)
		if _time_label.text != time_text:
			_time_label.text = time_text
	if _tide_panel != null:
		if _tide_warning:
			_tide_pulse += delta
			var pulse: float = 0.72 + 0.28 * (0.5 + 0.5 * sin(_tide_pulse * 9.5))
			_tide_panel.modulate = Color(1.0, 1.0, 1.0, pulse)
		else:
			_tide_panel.modulate = Color.WHITE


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
	if _night_labels != null:
		_night_labels.set_context(_network, _watchtower)
	_setup_tutorial()
	_refresh_level_texts()


func set_watchtower(tower: WatchtowerScout) -> void:
	_watchtower = tower
	if _night_labels != null:
		_night_labels.set_context(_network, _watchtower)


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
	if _tutorial_root != null and is_instance_valid(_tutorial_root):
		_tutorial_root.visible = (not paused) and _tutorial_active
	if paused:
		_set_help_visible(false)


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
	_update_skill_state(network)


func _update_skill_state(network: WaterNetwork) -> void:
	if _skill_button == null or _skill_bar == null:
		return
	if network == null or network.academy == null:
		_skill_button.visible = false
		return
	var charge: float = clampf(network.academy.charge, 0.0, 100.0)
	_skill_bar.value = charge
	var ready: bool = charge >= 99.9
	_skill_button.disabled = not ready
	_skill_button.text = "活水守望令 · 就绪" if ready else "活水守望令 %d%%" % int(charge)
	if ready != _skill_ready_visual:
		_skill_ready_visual = ready
		if ready:
			# 满能：整枚印章转亮金，一眼可点。
			_skill_button.add_theme_stylebox_override(
				"normal",
				_button_style(ThemePalette.AMBER_LIGHT, ThemePalette.CRIMSON_DEEP)
			)
			_skill_button.add_theme_stylebox_override(
				"hover",
				_button_style(ThemePalette.AMBER, ThemePalette.CRIMSON_DEEP)
			)
			_skill_button.add_theme_stylebox_override(
				"pressed",
				_button_style(ThemePalette.AMBER_LIGHT.darkened(0.08), ThemePalette.CRIMSON_DEEP)
			)
			_skill_button.add_theme_color_override("font_color", ThemePalette.INK)
			_skill_button.add_theme_color_override("font_hover_color", ThemePalette.CRIMSON_DEEP)
			_skill_button.add_theme_color_override("font_pressed_color", ThemePalette.INK)
		else:
			_skill_button.add_theme_stylebox_override(
				"normal",
				_button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.AMBER_LIGHT)
			)
			_skill_button.add_theme_stylebox_override(
				"hover",
				_button_style(ThemePalette.CRIMSON, ThemePalette.AMBER_LIGHT)
			)
			_skill_button.add_theme_stylebox_override(
				"pressed",
				_button_style(ThemePalette.CRIMSON_DEEP.darkened(0.15), ThemePalette.AMBER_LIGHT)
			)
			_skill_button.add_theme_color_override("font_color", ThemePalette.PAPER_LIGHT)
			_skill_button.add_theme_color_override("font_hover_color", Color("#FFF4D8"))
			_skill_button.add_theme_color_override("font_pressed_color", ThemePalette.PAPER_LIGHT)


func update_tide(snapshot: Dictionary) -> void:
	if _tide_panel != null:
		# 无潮关卡不显示潮汐印，避免空占顶栏与多余绘制。
		_tide_panel.visible = bool(snapshot.get("enabled", false))
	var glyph := "潮"
	var time_text := "暗渠"
	var color := _c_text_mist
	var phase_id := &"normal"
	var enabled := bool(snapshot.get("enabled", false))
	var warning := bool(snapshot.get("warning", false))
	var full_text := "潮信未起 · 暗渠自济"
	var next_name := str(snapshot.get("next_name", "涨潮"))
	if enabled:
		phase_id = StringName(str(snapshot.get("id", "normal")))
		var phase_name := str(snapshot.get("name", "平潮"))
		var seconds: int = int(ceil(float(snapshot.get("seconds_left", 0.0))))
		var tag := str(snapshot.get("tag", ""))
		time_text = "%ds" % seconds
		full_text = "%s潮信 · %s · %s" % [phase_name, tag, time_text]
		match phase_id:
			&"high":
				glyph = "涨"
				color = ThemePalette.TIDE_HIGH_NIGHT if _night_mode else ThemePalette.TIDE_HIGH
			&"low":
				glyph = "落"
				color = ThemePalette.TIDE_LOW_NIGHT if _night_mode else ThemePalette.TIDE_LOW
			_:
				glyph = "平"
				color = ThemePalette.TIDE_NORMAL_NIGHT if _night_mode else ThemePalette.TIDE_NORMAL
		if warning:
			time_text = "%ds!" % seconds
			full_text += " · 三秒后转%s" % next_name
	_tide_warning = enabled and warning
	_tide_warning_color = color
	if _tide_arrow is TideArrow:
		(_tide_arrow as TideArrow).set_state(phase_id if enabled else &"normal", color)
	if _tide_bar != null:
		var ratio: float = clampf(float(snapshot.get("ratio", 0.0)), 0.0, 1.0)
		_tide_bar.value = ratio * 100.0

	var key := "%s|%s|%s|%s|%s" % [glyph, time_text, color.to_html(), str(warning), str(enabled)]
	if key == _last_tide_key:
		return
	_last_tide_key = key
	if _tide_bar != null:
		var fill := StyleBoxFlat.new()
		fill.bg_color = ThemePalette.with_alpha(color, 0.88 if enabled else 0.30)
		fill.set_corner_radius_all(2)
		_tide_bar.add_theme_stylebox_override("fill", fill)
	_tide_glyph.text = glyph
	_tide_time.text = time_text
	_tide_glyph.add_theme_color_override("font_color", color)
	_tide_time.add_theme_color_override("font_color", ThemePalette.with_alpha(color, 0.86 if warning else 0.78))
	if _tide_panel != null:
		var panel_bg: Color = _c_tile_bg.lerp(color, 0.16 if enabled else 0.0)
		_tide_panel.add_theme_stylebox_override(
			"panel",
			_panel_style(panel_bg, ThemePalette.with_alpha(color, 0.90 if warning else 0.68), 1, 4, false, 3, 1)
		)
		_tide_panel.tooltip_text = full_text


func show_end(victory: bool, stats: Dictionary, reason: String) -> void:
	_set_help_visible(false)
	_clear_intro()
	_hide_tutorial()
	_toast_queue.clear()
	_toast_busy = false
	if _toast_root != null:
		_toast_root.visible = false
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
			var finale: bool = _network != null and String(_network.level_id) == "level_06"
			if finale:
				_end_badge_label.text = "六关终局 · 千亩稻浪尽归守望"
				_end_title_label.text = "守望功成"
				_end_desc_label.text = "四门水枢、暗渠稻浪皆已守成。敌酋远遁，永昌堡自此活水长流；愿再入无尽潮头，续守此城。"
			else:
				_end_badge_label.text = "明嘉靖史载 · 见堡内水田，遂退"
				_end_title_label.text = "望田退敌"
				_end_desc_label.text = "四门暗渠守望相助，城内百亩稻浪翻涌。敌酋登高望田心怯，士气瓦解、全军溃退！"
		else:
			_end_badge_label.text = "水门告破 · %s" % (reason if reason != "" else "城防失守")
			_end_title_label.text = "城门失守"
			_end_desc_label.text = "闭闸可蓄压，暗渠会自动驰援危门。30% 涌流、55% 急流、80% 狂澜三段分化；留意望楼号角，及时稳田。"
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
	if not is_inside_tree() or _toast_root == null:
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
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()
	_tide_banner_tween = null
	_tide_warning = false
	_tide_pulse = 0.0
	_clear_modal_root()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_end_stat_values.clear()
	_end_stat_captions.clear()
	_key_hint_buttons.clear()
	_toast_queue.clear()
	_toast_busy = false
	_shown_morale = -1
	_shown_rice = -1
	_shown_wave = -1
	_last_tide_key = ""
	_help_visible = false
	_build_night_labels()
	_build_status_strip()
	_build_top_right()
	_build_skill_button()
	_build_toast()
	_build_tide_banner()
	_build_tutorial()
	_build_help_panel()
	_build_pause_overlay()
	_build_end_overlay()
	_help_panel.visible = false
	_end_overlay.visible = false
	_pause_overlay.visible = false
	_refresh_level_texts()
	if _network != null:
		if _morale_bar != null:
			_morale_bar.max_value = _network.morale_max
	_refresh_key_hint_buttons()
	if _tutorial_active and _tutorial_index >= 0:
		_show_tutorial_step()
	call_deferred("_apply_responsive_layout")


# ---------------------------------------------------------------------------
# 构建 UI
# ---------------------------------------------------------------------------
func _bind_modal_layer() -> void:
	## 全屏弹窗由 GamePlay 场景的独立 CanvasLayer 50 承载，
	## 与 HUD 的 z_index 完全解耦：世界水尺无论 z 多高都排在弹窗之下。
	var host: Node = get_parent()
	if host != null:
		host = host.get_parent()
	if host != null:
		_modal_root = host.get_node_or_null("Modals/ModalRoot") as Control
	if _modal_root == null:
		push_error("HudController: 未找到 Modals/ModalRoot，全屏弹窗将不可用")


func _clear_modal_root() -> void:
	if _modal_root == null:
		return
	for child in _modal_root.get_children():
		_modal_root.remove_child(child)
		child.queue_free()


func _build_night_labels() -> void:
	# 世界状态层昼夜共用：极简水门组件必须盖在后处理之上，避免白框与压暗。
	_night_labels = NightWorldLabels.new()
	_night_labels.name = "NightWorldLabels"
	add_child(_night_labels)
	_night_labels.set_night_mode(_night_mode)
	_night_labels.set_active(true)
	_night_labels.set_context(_network, _watchtower)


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
	_status_panel.add_theme_stylebox_override("panel", _spacing_style())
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
	_morale_caption = _make_label("敌军士气", 9, _c_accent, false)
	_morale_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	morale_row.add_child(_morale_caption)
	_morale_value = _make_label("100%", 9, _c_accent, false, true)
	morale_row.add_child(_morale_value)
	_morale_bar = _make_status_bar(_c_accent, 5.0)
	bars.add_child(_morale_bar)

	var rice_row := HBoxContainer.new()
	rice_row.add_theme_constant_override("separation", 4)
	rice_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars.add_child(rice_row)
	_rice_caption = _make_label("稻浪熟度", 9, _c_rice, false)
	_rice_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rice_row.add_child(_rice_caption)
	_rice_value = _make_label("0%", 9, _c_rice, false, true)
	rice_row.add_child(_rice_value)
	_rice_bar = _make_status_bar(ThemePalette.RIPE, 5.0)
	bars.add_child(_rice_bar)

	_tide_panel = PanelContainer.new()
	_tide_panel.custom_minimum_size = Vector2(56.0, 40.0)
	_tide_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tide_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_tide_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(_c_tile_bg, ThemePalette.with_alpha(_c_text_mist, 0.6), 1, 4, false, 3, 1)
	)
	row.add_child(_tide_panel)
	var tide_col := VBoxContainer.new()
	tide_col.add_theme_constant_override("separation", -3)
	tide_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tide_panel.add_child(tide_col)
	var tide_top := HBoxContainer.new()
	tide_top.add_theme_constant_override("separation", 0)
	tide_top.alignment = BoxContainer.ALIGNMENT_CENTER
	tide_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tide_col.add_child(tide_top)
	_tide_glyph = _make_label("潮", 15, _c_text_mist, true)
	_tide_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tide_glyph.custom_minimum_size = Vector2(19.0, 17.0)
	tide_top.add_child(_tide_glyph)
	_tide_arrow = TideArrow.new()
	tide_top.add_child(_tide_arrow)
	_tide_time = _make_label("暗渠", 8, _c_text_mist, false, true)
	_tide_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tide_col.add_child(_tide_time)
	_tide_bar = _make_status_bar(_c_text_mist, 2.5)
	_tide_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tide_bar.custom_minimum_size = Vector2(0.0, 2.5)
	tide_col.add_child(_tide_bar)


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
	_control_panel.add_theme_stylebox_override("panel", _spacing_style())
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
	separator.visible = false
	row.add_child(separator)

	_pause_button = _make_button("暂停 P")
	_pause_button.pressed.connect(func() -> void: pause_requested.emit())
	row.add_child(_pause_button)
	_restart_button = _make_button("重开")
	_restart_button.tooltip_text = "Backspace 也可重开"
	_restart_button.pressed.connect(func() -> void: restart_requested.emit())
	row.add_child(_restart_button)
	_help_button = _make_button("?")
	_help_button.custom_minimum_size = Vector2(26.0, 26.0)
	_help_button.pressed.connect(_toggle_help)
	row.add_child(_help_button)


func _build_skill_button() -> void:
	## 竖屏拇指区大印章施法钮：替代键盘 Space，带横条充能。
	_skill_button = Button.new()
	_skill_button.name = "SkillButton"
	_skill_button.anchor_left = 0.5
	_skill_button.anchor_right = 0.5
	_skill_button.anchor_top = 1.0
	_skill_button.anchor_bottom = 1.0
	_skill_button.offset_left = -120.0
	_skill_button.offset_right = 120.0
	_skill_button.offset_top = -114.0
	_skill_button.offset_bottom = -30.0
	_skill_button.focus_mode = Control.FOCUS_NONE
	_skill_button.add_theme_font_override("font", ThemePalette.serif_font())
	_skill_button.add_theme_font_size_override("font_size", 22)
	_skill_button.add_theme_color_override("font_color", ThemePalette.PAPER_LIGHT)
	_skill_button.add_theme_color_override("font_hover_color", Color("#FFF4D8"))
	_skill_button.add_theme_color_override("font_pressed_color", ThemePalette.PAPER_LIGHT)
	_skill_button.add_theme_color_override("font_disabled_color", ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.88))
	_skill_button.add_theme_stylebox_override(
		"normal",
		_button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.AMBER_LIGHT)
	)
	_skill_button.add_theme_stylebox_override(
		"hover",
		_button_style(ThemePalette.CRIMSON, ThemePalette.AMBER_LIGHT)
	)
	_skill_button.add_theme_stylebox_override(
		"pressed",
		_button_style(ThemePalette.CRIMSON_DEEP.darkened(0.15), ThemePalette.AMBER_LIGHT)
	)
	var disabled_style := _button_style(
		ThemePalette.CRIMSON_DEEP.lerp(ThemePalette.INK, 0.42),
		ThemePalette.with_alpha(ThemePalette.AMBER, 0.62)
	)
	_skill_button.add_theme_stylebox_override("disabled", disabled_style)
	_skill_button.pressed.connect(func() -> void:
		if _skill_button.disabled:
			return
		skill_requested.emit()
	)
	_skill_button.visible = false
	add_child(_skill_button)

	_skill_bar = ProgressBar.new()
	_skill_bar.name = "SkillChargeBar"
	_skill_bar.anchor_left = 0.0
	_skill_bar.anchor_right = 1.0
	_skill_bar.anchor_top = 1.0
	_skill_bar.anchor_bottom = 1.0
	_skill_bar.offset_left = 14.0
	_skill_bar.offset_right = -14.0
	_skill_bar.offset_top = -16.0
	_skill_bar.offset_bottom = -7.0
	_skill_bar.show_percentage = false
	_skill_bar.max_value = 100.0
	_skill_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = ThemePalette.with_alpha(ThemePalette.NIGHT_BG, 0.78)
	bar_bg.set_corner_radius_all(2)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = ThemePalette.AMBER_LIGHT
	bar_fill.set_corner_radius_all(2)
	_skill_bar.add_theme_stylebox_override("background", bar_bg)
	_skill_bar.add_theme_stylebox_override("fill", bar_fill)
	_skill_button.add_child(_skill_bar)


func _build_toast() -> void:
	_toast_root = PanelContainer.new()
	_toast_root.anchor_left = 0.0
	_toast_root.anchor_right = 0.0
	_toast_root.anchor_top = 1.0
	_toast_root.anchor_bottom = 1.0
	_toast_root.offset_left = 16.0
	_toast_root.offset_right = 560.0
	_toast_root.offset_top = -46.0
	_toast_root.offset_bottom = -16.0
	_toast_root.add_theme_stylebox_override("panel", _toast_style())
	_toast_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_root.visible = false
	add_child(_toast_root)

	_toast_row = HBoxContainer.new()
	_toast_row.add_theme_constant_override("separation", 7)
	_toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_root.add_child(_toast_row)

	_toast_seal_panel = PanelContainer.new()
	_toast_seal_panel.custom_minimum_size = Vector2(22.0, 22.0)
	_toast_seal_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toast_seal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_row.add_child(_toast_seal_panel)
	_toast_seal = _make_label("渠", 11, ThemePalette.PAPER_LIGHT, true)
	_toast_seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_seal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_seal_panel.add_child(_toast_seal)

	_toast_title = _make_label("暗渠相济", 11, _c_text, false)
	_toast_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_title.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_title.add_theme_constant_override("outline_size", 4)
	_toast_row.add_child(_toast_title)

	_toast_text = _make_label("", 11, _c_text, false)
	_toast_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toast_text.clip_text = true
	_toast_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_toast_text.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_text.add_theme_constant_override("outline_size", 4)
	_toast_row.add_child(_toast_text)


func _build_tide_banner() -> void:
	_tide_banner_root = PanelContainer.new()
	_tide_banner_root.anchor_left = 0.5
	_tide_banner_root.anchor_right = 0.5
	_tide_banner_root.anchor_top = 0.0
	_tide_banner_root.anchor_bottom = 0.0
	_tide_banner_root.offset_left = -190.0
	_tide_banner_root.offset_right = 190.0
	_tide_banner_root.offset_top = 7.0
	_tide_banner_root.offset_bottom = 41.0
	_tide_banner_root.custom_minimum_size = Vector2(320.0, 32.0)
	_tide_banner_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tide_banner_root.add_theme_stylebox_override(
		"panel",
		_panel_style(Color(0.043, 0.070, 0.094, 0.88), ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.72), 1, 3, false, 10, 4)
	)
	_tide_banner_root.visible = false
	add_child(_tide_banner_root)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tide_banner_root.add_child(row)
	_tide_banner_title = _make_label("东海涨潮", 13, ThemePalette.WATER_FOAM, true)
	_tide_banner_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_tide_banner_title)
	var divider := ColorRect.new()
	divider.color = ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.55)
	divider.custom_minimum_size = Vector2(1.0, 14.0)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(divider)
	_tide_banner_sub = _make_label("蓄压倍增，谨防淹田", 10, Color("#E6D8BE"), false)
	_tide_banner_sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_tide_banner_sub)


func show_tide_banner(title: String, subtitle: String, accent: Color) -> void:
	if _tide_banner_root == null or not is_inside_tree():
		return
	if _tide_banner_tween != null and _tide_banner_tween.is_valid():
		_tide_banner_tween.kill()
	_tide_banner_title.text = title
	_tide_banner_sub.text = subtitle
	_tide_banner_title.add_theme_color_override("font_color", accent)
	_tide_banner_root.add_theme_stylebox_override(
		"panel",
		_panel_style(Color(0.043, 0.070, 0.094, 0.90), ThemePalette.with_alpha(accent, 0.78), 1, 3, false, 10, 4)
	)
	_tide_banner_root.visible = true
	_tide_banner_root.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_tide_banner_tween = create_tween()
	_tide_banner_tween.tween_property(_tide_banner_root, "modulate:a", 1.0, 0.22)
	_tide_banner_tween.tween_interval(1.0)
	_tide_banner_tween.tween_property(_tide_banner_root, "modulate:a", 0.0, 0.38)
	_tide_banner_tween.tween_callback(func() -> void:
		if _tide_banner_root != null and is_instance_valid(_tide_banner_root):
			_tide_banner_root.visible = false
	)


func _build_tutorial() -> void:
	## 第 1 关的极轻量上下文引导：一行纸色小字，完成对应操作后淡出。
	_tutorial_root = Control.new()
	_tutorial_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tutorial_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_root.visible = false
	add_child(_tutorial_root)
	_tutorial_label = _make_label("", 13, _c_text, true)
	_tutorial_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tutorial_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tutorial_label.anchor_left = 0.5
	_tutorial_label.anchor_right = 0.5
	_tutorial_label.anchor_top = 1.0
	_tutorial_label.anchor_bottom = 1.0
	_tutorial_label.offset_left = -240.0
	_tutorial_label.offset_right = 240.0
	_tutorial_label.offset_top = -50.0
	_tutorial_label.offset_bottom = -26.0
	_tutorial_label.add_theme_color_override("font_outline_color", _c_panel)
	_tutorial_label.add_theme_constant_override("outline_size", 3)
	_tutorial_root.add_child(_tutorial_label)


func _setup_tutorial() -> void:
	_tutorial_steps.clear()
	_tutorial_index = -1
	_tutorial_active = false
	if _tutorial_tween != null and _tutorial_tween.is_valid():
		_tutorial_tween.kill()
	_tutorial_tween = null
	if _tutorial_root != null:
		_tutorial_root.visible = false
	if _network == null or String(_network.level_id) != "level_01":
		return
	_tutorial_active = true
	_tutorial_steps = [
		{"id": "gate", "text": "闭闸蓄压 → 开闸泄洪", "done": false},
		{"id": "valve", "text": "引水入田，保持绿区水位", "done": false},
		{"id": "scout", "text": "待敌酋窥望稻丰即可慑敌", "done": false},
	]
	_tutorial_index = 0
	_show_tutorial_step()


func _show_tutorial_step() -> void:
	if not _tutorial_active or _tutorial_root == null or _tutorial_label == null:
		return
	var index: int = _tutorial_index
	if index < 0 or index >= _tutorial_steps.size():
		_hide_tutorial()
		return
	_tutorial_label.text = str(_tutorial_steps[index].get("text", ""))
	_tutorial_root.visible = true
	_tutorial_root.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _tutorial_tween != null and _tutorial_tween.is_valid():
		_tutorial_tween.kill()
	_tutorial_tween = create_tween()
	_tutorial_tween.tween_property(_tutorial_root, "modulate:a", 0.92, 0.35)


func _advance_tutorial() -> void:
	if not _tutorial_active or _tutorial_root == null:
		return
	if _tutorial_tween != null and _tutorial_tween.is_valid():
		_tutorial_tween.kill()
	_tutorial_tween = create_tween()
	_tutorial_tween.tween_property(_tutorial_root, "modulate:a", 0.0, 0.26)
	_tutorial_tween.tween_callback(func() -> void:
		if not _tutorial_active:
			return
		var next_index: int = _tutorial_index + 1
		while next_index < _tutorial_steps.size() and bool(_tutorial_steps[next_index].get("done", false)):
			next_index += 1
		_tutorial_index = next_index
		if _tutorial_index >= _tutorial_steps.size():
			_hide_tutorial()
		else:
			_show_tutorial_step()
	)


func _hide_tutorial() -> void:
	_tutorial_active = false
	if _tutorial_tween != null and _tutorial_tween.is_valid():
		_tutorial_tween.kill()
	_tutorial_tween = null
	if _tutorial_root != null and is_instance_valid(_tutorial_root):
		_tutorial_root.visible = false


func mark_tutorial_step(step_id: String) -> void:
	if not _tutorial_active:
		return
	var current_done := false
	for step in _tutorial_steps:
		if str(step.get("id", "")) == step_id:
			step["done"] = true
			current_done = true
	if not current_done:
		return
	var all_done := true
	for step in _tutorial_steps:
		if not bool(step.get("done", false)):
			all_done = false
			break
	if all_done:
		_hide_tutorial()
		return
	if _tutorial_index >= 0 and _tutorial_index < _tutorial_steps.size():
		if str(_tutorial_steps[_tutorial_index].get("id", "")) == step_id:
			_advance_tutorial()


func _build_help_panel() -> void:
	_help_panel = PanelContainer.new()
	_help_panel.anchor_left = 1.0
	_help_panel.anchor_right = 1.0
	_help_panel.anchor_top = 1.0
	_help_panel.anchor_bottom = 1.0
	_help_panel.offset_left = -332.0
	_help_panel.offset_right = -16.0
	_help_panel.offset_top = -292.0
	_help_panel.offset_bottom = -16.0
	_help_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(_panel_color(0.94), _c_border, 1, 6, true, 12, 8)
	)
	_help_panel.visible = false
	_modal_root.add_child(_help_panel)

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
	_help_body.custom_minimum_size = Vector2(292.0, 188.0)
	_help_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	col.add_child(_help_body)
	var key_hint_button := _make_button("键位提示：跟随关卡")
	key_hint_button.custom_minimum_size = Vector2(232.0, 26.0)
	key_hint_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	key_hint_button.pressed.connect(_cycle_key_hint_mode)
	col.add_child(key_hint_button)
	_key_hint_buttons.append(key_hint_button)


func _build_pause_overlay() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	_modal_root.add_child(_pause_overlay)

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
	card.custom_minimum_size = Vector2(460.0, 342.0)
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

	var key_hint_button := _make_button("键位提示：跟随关卡")
	key_hint_button.custom_minimum_size = Vector2(232.0, 28.0)
	key_hint_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	key_hint_button.pressed.connect(_cycle_key_hint_mode)
	col.add_child(key_hint_button)
	_key_hint_buttons.append(key_hint_button)

	var hint := _make_label("P / Esc 继续", 9, _c_text_mist, false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


func _build_end_overlay() -> void:
	_end_overlay = Control.new()
	_end_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_end_overlay.visible = false
	_modal_root.add_child(_end_overlay)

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

	var hint := _make_label("按 Backspace 亦可重开", 9, _c_text_mist, false)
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
	lines.append("暂歇：P / Esc　重开：Backspace")
	lines.append("点击水门、引水闸、书院亦可操作。")
	lines.append("闭闸蓄压；30% 涌流、55% 急流、80% 狂澜。")
	lines.append("稻田绿区 25%–78%，底部金槽示成熟。")
	lines.append(_key_hint_mode_description())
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
	lines.append("Space 守望令　P / Esc 暂歇　Backspace 重开")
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


func _key_hint_mode() -> String:
	var mode := str(GameState.settings.get("key_hint_mode", "auto"))
	if mode != "always" and mode != "hover":
		return "auto"
	return mode


func _key_hint_mode_text() -> String:
	match _key_hint_mode():
		"always":
			return "键位提示：始终显示"
		"hover":
			return "键位提示：悬停显示"
		_:
			return "键位提示：跟随关卡"


func _key_hint_mode_description() -> String:
	match _key_hint_mode():
		"always":
			return "键位提示：始终显示。"
		"hover":
			return "键位提示：悬停显示（首关亦同）。"
		_:
			return "键位提示：跟随关卡（首关始终显示，其后悬停显示）。"


func _refresh_key_hint_buttons() -> void:
	var text := _key_hint_mode_text()
	for button in _key_hint_buttons:
		if button != null and is_instance_valid(button):
			button.text = text


func _cycle_key_hint_mode() -> void:
	var order: Array[String] = ["auto", "always", "hover"]
	var current := _key_hint_mode()
	var index: int = order.find(current)
	if index < 0:
		index = 0
	GameState.settings["key_hint_mode"] = order[(index + 1) % order.size()]
	GameState.save_profile()
	_refresh_key_hint_buttons()
	_refresh_level_texts()
	if _night_labels != null:
		_night_labels.queue_redraw()


# ---------------------------------------------------------------------------
# 播报
# ---------------------------------------------------------------------------
func _play_toast_queue() -> void:
	if _toast_busy or _toast_queue.is_empty():
		return
	_toast_busy = true
	var data: Dictionary = _toast_queue.pop_front()
	_apply_toast(data)
	_toast_root.visible = true
	_toast_root.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_root, "modulate:a", 1.0, 0.14)
	_toast_tween.tween_interval(1.55)
	_toast_tween.tween_property(_toast_root, "modulate:a", 0.0, 0.26)
	_toast_tween.tween_callback(_on_toast_finished)


func _apply_toast(data: Dictionary) -> void:
	var warn: bool = bool(data.get("warn", false))
	var night := _night_mode
	_toast_seal.text = str(data.get("seal", "渠"))
	var title := str(data.get("title", ""))
	var subtitle := str(data.get("subtitle", ""))
	_toast_title.text = title + (" · " if subtitle != "" else "")
	_toast_text.text = subtitle
	_toast_text.visible = subtitle != ""
	var seal_color: Color = _c_accent_deep if warn else _c_accent
	if night:
		seal_color = ThemePalette.CRIMSON if warn else ThemePalette.AMBER
	_toast_seal_panel.add_theme_stylebox_override(
		"panel",
		_panel_style(
			seal_color,
			ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.45) if night else ThemePalette.with_alpha(_c_border, 0.8),
			1,
			3,
			false,
			2,
			1
		)
	)
	var title_color: Color = _c_accent if warn else _c_text
	var subtitle_color: Color = title_color
	if night:
		title_color = ThemePalette.CRIMSON_LIGHT if warn else ThemePalette.NIGHT_LANTERN
		subtitle_color = Color("#F2EAD8")
	_toast_title.add_theme_color_override("font_color", title_color)
	_toast_title.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_text.add_theme_color_override("font_color", subtitle_color)
	_toast_text.add_theme_color_override("font_outline_color", _c_toast_outline)
	_toast_root.add_theme_stylebox_override("panel", _toast_style())


func _on_toast_finished() -> void:
	_toast_tween = null
	_toast_root.visible = false
	_toast_busy = false
	if not _toast_queue.is_empty():
		_play_toast_queue()


# ---------------------------------------------------------------------------
# 响应式与辅助
# ---------------------------------------------------------------------------
func set_portrait(value: bool) -> void:
	if _is_portrait == value:
		_apply_responsive_layout()
		return
	_is_portrait = value
	_apply_responsive_layout()


func _apply_responsive_layout() -> void:
	if _status_panel == null or _control_panel == null:
		return
	var width: float = maxf(320.0, size.x)
	if _is_portrait:
		# 顶部双行紧凑栏：士气/稻熟 + 潮汐一行，时长/暂停/重开/帮助一行。
		_status_panel.anchor_left = 0.0
		_status_panel.anchor_right = 1.0
		_status_panel.anchor_top = 0.0
		_status_panel.anchor_bottom = 0.0
		_status_panel.offset_left = 8.0
		_status_panel.offset_right = -8.0
		_status_panel.offset_top = 8.0
		_status_panel.offset_bottom = 88.0
		_control_panel.anchor_left = 0.0
		_control_panel.anchor_right = 1.0
		_control_panel.anchor_top = 0.0
		_control_panel.anchor_bottom = 0.0
		_control_panel.offset_left = 8.0
		_control_panel.offset_right = -8.0
		_control_panel.offset_top = 94.0
		_control_panel.offset_bottom = 150.0
		if _toast_root != null:
			_toast_root.anchor_left = 0.0
			_toast_root.anchor_right = 1.0
			_toast_root.offset_left = 16.0
			_toast_root.offset_right = -16.0
			_toast_root.offset_top = -200.0
			_toast_root.offset_bottom = -158.0
		if _tutorial_label != null:
			_tutorial_label.offset_top = -168.0
			_tutorial_label.offset_bottom = -142.0
		if _skill_button != null:
			_skill_button.visible = true
			_skill_button.offset_left = -120.0
			_skill_button.offset_right = 120.0
			_skill_button.offset_top = -114.0
			_skill_button.offset_bottom = -30.0
		_set_portrait_fonts(true)
	else:
		_status_panel.anchor_left = 0.0
		_status_panel.anchor_right = 0.0
		_status_panel.offset_left = 16.0
		_status_panel.offset_right = 400.0
		_status_panel.offset_top = 8.0
		_status_panel.offset_bottom = 56.0
		_control_panel.anchor_left = 1.0
		_control_panel.anchor_right = 1.0
		_control_panel.offset_left = -312.0
		_control_panel.offset_right = -16.0
		_control_panel.offset_top = 8.0
		_control_panel.offset_bottom = 56.0
		var max_side: float = maxf(190.0, width * 0.5 - 58.0)
		var status_width: float = minf(384.0, max_side)
		var control_width: float = minf(296.0, max_side)
		_status_panel.offset_right = 16.0 + status_width
		_control_panel.offset_left = -16.0 - control_width
		_control_panel.offset_right = -16.0
		if _toast_root != null:
			_toast_root.anchor_left = 0.0
			_toast_root.anchor_right = 0.0
			_toast_root.offset_left = 16.0
			_toast_root.offset_right = 16.0 + minf(544.0, max_side)
			_toast_root.offset_top = -46.0
			_toast_root.offset_bottom = -16.0
		if _tutorial_label != null:
			_tutorial_label.offset_top = -50.0
			_tutorial_label.offset_bottom = -26.0
		if _skill_button != null:
			_skill_button.visible = false
		_set_portrait_fonts(false)
	if _help_panel != null:
		_help_panel.offset_left = -16.0 - minf(316.0, maxf(220.0, width * 0.46))


func _set_portrait_fonts(portrait: bool) -> void:
	var caption_size: int = 13 if portrait else 9
	if _morale_caption != null:
		_morale_caption.add_theme_font_size_override("font_size", caption_size)
	if _rice_caption != null:
		_rice_caption.add_theme_font_size_override("font_size", caption_size)
	if _morale_value != null:
		_morale_value.add_theme_font_size_override("font_size", caption_size)
	if _rice_value != null:
		_rice_value.add_theme_font_size_override("font_size", caption_size)
	if _morale_bar != null:
		_morale_bar.custom_minimum_size.y = 8.0 if portrait else 5.0
	if _rice_bar != null:
		_rice_bar.custom_minimum_size.y = 8.0 if portrait else 5.0
	if _tide_glyph != null:
		_tide_glyph.add_theme_font_size_override("font_size", 20 if portrait else 15)
	if _tide_time != null:
		_tide_time.add_theme_font_size_override("font_size", 10 if portrait else 8)
	if _wave_label != null:
		_wave_label.add_theme_font_size_override("font_size", 10 if portrait else 8)
	if _time_label != null:
		_time_label.add_theme_font_size_override("font_size", 22 if portrait else 16)
	if _pause_button != null:
		_pause_button.add_theme_font_size_override("font_size", 13 if portrait else 11)
	if _restart_button != null:
		_restart_button.add_theme_font_size_override("font_size", 13 if portrait else 11)
	if _help_button != null:
		_help_button.add_theme_font_size_override("font_size", 17 if portrait else 11)
		_help_button.custom_minimum_size = Vector2(34.0, 34.0) if portrait else Vector2(26.0, 26.0)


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


func _toast_style() -> StyleBox:
	if _night_mode:
		return _panel_style(
			ThemePalette.with_alpha(Color("#0A121C"), 0.55),
			ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.20),
			1,
			4,
			false,
			8.0,
			2.0
		)
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = 0.0
	empty.content_margin_right = 0.0
	empty.content_margin_top = 0.0
	empty.content_margin_bottom = 0.0
	return empty


func _spacing_style() -> StyleBoxFlat:
	## 顶栏直接用宣纸留白，不再铺两块白卡；只保留内容边距，减少面板自身绘制。
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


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
