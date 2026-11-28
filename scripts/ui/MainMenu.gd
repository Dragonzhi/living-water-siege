extends Control
## 永昌堡营地：关卡选择、进度解锁、自制关卡与 Web/桌面设置入口。

const GAMEPLAY_SCENE := "res://scenes/GamePlay.tscn"

var _entries: Array[Dictionary] = []
var _selected: Dictionary = {}
var _cards: Dictionary = {}
var _custom_buttons: Array[Button] = []
var _time: float = 0.0
var _fibers: Array[Vector4] = []

var _start_button: Button
var _forge_button: Button
var _endless_button: Button
var _mute_button: Button
var _fullscreen_button: Button
var _progress_label: Label
var _status_label: Label
var _selected_title: Label
var _selected_meta: Label
var _selected_blurb: Label
var _selected_best: Label
var _custom_row: HBoxContainer
var _custom_hint: Label
var _forge: LevelForge
var _menu_margin: MarginContainer
var _menu_body: HBoxContainer
var _menu_side: VBoxContainer
var _menu_grid: GridContainer
var _menu_portrait: bool = false
var _ui_layer: CanvasLayer
var _ui_root: Control
var _forge_layer: CanvasLayer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameState.ensure_unlocks()
	_entries = LevelCatalog.story_levels()
	_build_ui_layer()
	_build_paper()
	_build_ui()
	var default_id := GameState.current_level_id
	if GameState.is_completed(default_id):
		var next_id := LevelCatalog.next_id(default_id)
		if next_id != "" and not LevelCatalog.is_endless(next_id):
			default_id = next_id
	if LevelCatalog.get_entry(default_id).is_empty() or not GameState.is_unlocked(default_id):
		default_id = "level_01"
	for entry in _entries:
		if str(entry.get("id", "")) == default_id:
			_selected = entry.duplicate(true)
			break
	if _selected.is_empty() and not _entries.is_empty():
		_selected = _entries[0].duplicate(true)
	_refresh_all()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var world := Rect2(Vector2.ZERO, size)
	draw_rect(world, ThemePalette.PAPER)
	for fiber in _fibers:
		var start := Vector2(fiber.x, fiber.y)
		var direction := Vector2(cos(fiber.w), sin(fiber.w))
		draw_line(start, start + direction * fiber.z, ThemePalette.ink_alpha(0.04), 1.0, true)
	_draw_ink_wash()
	_draw_contours()
	_draw_water_bands()
	_draw_scene_stamp()


func _draw_ink_wash() -> void:
	draw_circle(Vector2(1040.0, 640.0), 300.0, ThemePalette.ink_alpha(0.018))
	draw_circle(Vector2(160.0, 96.0), 260.0, ThemePalette.ink_alpha(0.016))
	draw_circle(Vector2(1120.0, 120.0), 210.0, ThemePalette.ink_alpha(0.014))


func _draw_contours() -> void:
	var groups := [
		{"center": Vector2(92.0, 620.0), "rx": 168.0, "ry": 100.0, "rot": -0.2},
		{"center": Vector2(1200.0, 610.0), "rx": 150.0, "ry": 92.0, "rot": 0.18},
		{"center": Vector2(1180.0, 90.0), "rx": 186.0, "ry": 106.0, "rot": -0.16},
	]
	for group in groups:
		for k in range(1, 4):
			var factor: float = 0.42 + float(k) * 0.22
			var points := DrawKit.ellipse_points(
				group["center"],
				float(group["rx"]) * factor,
				float(group["ry"]) * factor,
				float(group["rot"]),
				52
			)
			draw_polyline(points, ThemePalette.ink_alpha(0.05), 1.2, true)


func _draw_water_bands() -> void:
	var shift: float = fposmod(_time * 12.0, 64.0)
	for i in range(9):
		var y := 660.0 + float(i) * 6.0
		var x := 40.0 + shift + float(i) * 26.0
		while x < 1240.0:
			draw_line(
				Vector2(x, y),
				Vector2(x + 18.0, y),
				ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.10 - float(i) * 0.008),
				1.2,
				true
			)
			x += 88.0


func _draw_scene_stamp() -> void:
	DrawKit.seal(self, ThemePalette.serif_font(), Rect2(1156.0, 642.0, 42.0, 42.0), "永", ThemePalette.CRIMSON, 20)
	DrawKit.vertical_text(
		self,
		ThemePalette.serif_font(),
		Vector2(1216.0, 634.0),
		"永昌堡",
		13,
		ThemePalette.ink_alpha(0.48),
		1.0
	)


# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------
func _build_ui_layer() -> void:
	## 背景 _draw 留在默认世界画布(0)，宣纸后处理在 5，全部菜单 UI 在 10。
	## 这样纸纹只作用于背景，不再把标题/按钮文字一起洗糊。
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "MenuUI"
	_ui_layer.layer = 10
	add_child(_ui_layer)
	_ui_root = Control.new()
	_ui_root.name = "MenuUIRoot"
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.theme = theme
	_ui_layer.add_child(_ui_root)
	# 关卡工坊与 JSON 弹窗属全屏弹窗层。
	_forge_layer = CanvasLayer.new()
	_forge_layer.name = "ForgeLayer"
	_forge_layer.layer = 50
	add_child(_forge_layer)


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.offset_left = 40.0
	margin.offset_right = -40.0
	margin.offset_top = 20.0
	margin.offset_bottom = -18.0
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_margin = margin
	_ui_root.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(root)

	root.add_child(_build_header())

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_body = body
	root.add_child(body)

	_menu_side = _build_side_panel()
	body.add_child(_menu_side)
	var grid_panel := _build_level_grid()
	body.add_child(grid_panel)
	for child in grid_panel.get_children():
		if child is GridContainer:
			_menu_grid = child

	root.add_child(_build_footer())

	_forge = LevelForge.new()
	_forge.visible = false
	_forge.play_requested.connect(_on_forge_play)
	_forge.saved.connect(_on_forge_saved)
	_forge_layer.add_child(_forge)
	resized.connect(_apply_menu_layout)
	call_deferred("_apply_menu_layout")


func _apply_menu_layout() -> void:
	if _menu_margin == null or _menu_side == null or _menu_grid == null:
		return
	var portrait: bool = size.y > size.x * 1.05
	if portrait == _menu_portrait and _menu_grid.columns > 0:
		return
	_menu_portrait = portrait
	if portrait:
		_menu_margin.offset_left = 14.0
		_menu_margin.offset_right = -14.0
		_menu_margin.offset_top = 12.0
		_menu_margin.offset_bottom = -12.0
		_menu_side.custom_minimum_size = Vector2(196.0, 0.0)
		_menu_grid.columns = 1
		_menu_grid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		for card in _cards.values():
			var button: Button = card
			button.custom_minimum_size = Vector2(0.0, 112.0)
	else:
		_menu_margin.offset_left = 40.0
		_menu_margin.offset_right = -40.0
		_menu_margin.offset_top = 20.0
		_menu_margin.offset_bottom = -18.0
		_menu_side.custom_minimum_size = Vector2(318.0, 0.0)
		_menu_grid.columns = 2
		_menu_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		for card in _cards.values():
			var button: Button = card
			button.custom_minimum_size = Vector2(0.0, 142.0)


func _build_header() -> Control:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	header.custom_minimum_size = Vector2(0.0, 88.0)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var seal_panel := PanelContainer.new()
	seal_panel.add_theme_stylebox_override("panel", _panel_style(ThemePalette.CRIMSON, ThemePalette.CRIMSON_DEEP, 2, 4, false))
	seal_panel.custom_minimum_size = Vector2(64.0, 64.0)
	seal_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(seal_panel)
	var seal := _label("望", 32, ThemePalette.PAPER_LIGHT, true)
	seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_panel.add_child(seal)

	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 0)
	title_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title_col)
	var title_line := HBoxContainer.new()
	title_line.add_theme_constant_override("separation", 14)
	title_col.add_child(title_line)
	title_line.add_child(_label("活水围城", 44, ThemePalette.INK, true))
	var sub := _label("望田退敌", 14, ThemePalette.CRIMSON_DEEP, true)
	sub.size_flags_vertical = Control.SIZE_SHRINK_END
	title_line.add_child(sub)
	title_col.add_child(_label("LIVING WATER SIEGE · 永昌堡水网守望", 10, ThemePalette.INK_MIST, false, true))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(spacer)

	var settings := VBoxContainer.new()
	settings.add_theme_constant_override("separation", 5)
	settings.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(settings)
	_progress_label = _label("已通关 0 / 6", 10, ThemePalette.INK_SOFT)
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	settings.add_child(_progress_label)
	var toggles := HBoxContainer.new()
	toggles.add_theme_constant_override("separation", 8)
	toggles.alignment = BoxContainer.ALIGNMENT_END
	settings.add_child(toggles)
	_mute_button = _button("音效 开")
	_mute_button.pressed.connect(_on_toggle_mute)
	toggles.add_child(_mute_button)
	_fullscreen_button = _button("全屏 关")
	_fullscreen_button.pressed.connect(_on_toggle_fullscreen)
	toggles.add_child(_fullscreen_button)

	return header


func _build_side_panel() -> Control:
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(318.0, 0.0)
	side.add_theme_constant_override("separation", 10)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _panel_style(ThemePalette.PAPER_LIGHT, ThemePalette.INK, 2, 8, true))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.add_child(card)
	var card_col := VBoxContainer.new()
	card_col.add_theme_constant_override("separation", 5)
	card.add_child(card_col)
	_selected_meta = _label("第一章 · 日间", 10, ThemePalette.CRIMSON_DEEP, true)
	card_col.add_child(_selected_meta)
	_selected_title = _label("引水入城", 26, ThemePalette.INK, true)
	card_col.add_child(_selected_title)
	_selected_blurb = _label("闭闸蓄压，引水润田，学会以激流退敌。", 11, ThemePalette.INK_SOFT)
	_selected_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_selected_blurb.custom_minimum_size = Vector2(0.0, 74.0)
	card_col.add_child(_selected_blurb)
	_selected_best = _label("尚无记录", 10, ThemePalette.INK_MIST, false, true)
	card_col.add_child(_selected_best)

	_start_button = _button("开始守望")
	_start_button.custom_minimum_size = Vector2(0.0, 48.0)
	_start_button.add_theme_font_size_override("font_size", 16)
	_start_button.add_theme_stylebox_override("normal", _button_style(ThemePalette.CRIMSON, ThemePalette.CRIMSON_DEEP, 2))
	_start_button.add_theme_stylebox_override("hover", _button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.INK, 2))
	_start_button.add_theme_stylebox_override("pressed", _button_style(ThemePalette.INK, ThemePalette.INK, 2))
	_start_button.add_theme_color_override("font_color", ThemePalette.PAPER_LIGHT)
	_start_button.add_theme_color_override("font_hover_color", ThemePalette.PAPER_LIGHT)
	_start_button.pressed.connect(_on_start_pressed)
	side.add_child(_start_button)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	side.add_child(row)
	_forge_button = _button("关卡工坊")
	_forge_button.custom_minimum_size = Vector2(0.0, 34.0)
	_forge_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_forge_button.pressed.connect(_on_forge_pressed)
	row.add_child(_forge_button)
	_endless_button = _button("无尽守望")
	_endless_button.custom_minimum_size = Vector2(0.0, 34.0)
	_endless_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_endless_button.pressed.connect(_on_endless_pressed)
	row.add_child(_endless_button)

	var hint := _label(
		"闭闸蓄压，开闸泄洪。\n30% 涌流、55% 急流、80% 狂澜；\n暗渠会自动把高压水送往危门。\n\n水门 W/A/S/D · 引水闸按关卡标注\nSpace 守望令 · P 暂歇 · R 重开",
		10,
		ThemePalette.INK_MIST
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(0.0, 86.0)
	side.add_child(hint)

	_status_label = _label("", 10, ThemePalette.CRIMSON_DEEP)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_status_label)
	return side


func _build_level_grid() -> Control:
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(grid)

	for entry in _entries:
		var card := _make_level_card(entry)
		grid.add_child(card)
		_cards[str(entry.get("id", ""))] = card

	_custom_hint = _label("自制关卡：暂无。打开「关卡工坊」粘贴或导入 JSON。", 9, ThemePalette.INK_MIST)
	right.add_child(_custom_hint)
	_custom_row = HBoxContainer.new()
	_custom_row.add_theme_constant_override("separation", 8)
	right.add_child(_custom_row)
	return right


func _build_footer() -> Control:
	var footer := HBoxContainer.new()
	footer.custom_minimum_size = Vector2(0.0, 20.0)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(_label("点击关卡卡片查看详情 · 双击可直接进入 · 通关解锁下一章", 9, ThemePalette.INK_MIST))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(spacer)
	footer.add_child(_label("WEB / WINDOWS · GODOT 4.7 COMPATIBILITY", 9, ThemePalette.INK_MIST, false, true))
	return footer


func _make_level_card(entry: Dictionary) -> Button:
	var level_id := str(entry.get("id", ""))
	var button := Button.new()
	button.custom_minimum_size = Vector2(0.0, 142.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.text = ""
	button.pressed.connect(_on_card_pressed.bind(level_id))
	button.gui_input.connect(_on_card_gui_input.bind(level_id))

	var inset := MarginContainer.new()
	inset.set_anchors_preset(Control.PRESET_FULL_RECT)
	inset.offset_left = 14.0
	inset.offset_right = -14.0
	inset.offset_top = 9.0
	inset.offset_bottom = -9.0
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(inset)

	var watermark := _label(_card_glyph(str(entry.get("id", ""))), 84, _watermark_color(entry), true)
	watermark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	watermark.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	watermark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(watermark)
	watermark.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	watermark.offset_left = -124.0
	watermark.offset_top = -104.0
	watermark.offset_right = -14.0
	watermark.offset_bottom = -4.0

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var chapter := _label(str(entry.get("chapter", "")), 9, ThemePalette.INK_MIST, false, true)
	chapter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(chapter)
	if level_id == "level_01":
		var recommend := _label("推荐启程", 9, ThemePalette.CRIMSON_DEEP, false, true)
		top.add_child(recommend)
	var theme_badge := _label(_theme_badge(entry), 9, _theme_color(entry), false, true)
	top.add_child(theme_badge)
	if GameState.is_completed(level_id):
		# 右上角朱砂「已守」小印，记录该关已实际通关。
		var seal_panel := PanelContainer.new()
		seal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var seal_style := StyleBoxFlat.new()
		seal_style.bg_color = ThemePalette.CRIMSON_DEEP
		seal_style.border_color = ThemePalette.CRIMSON_LIGHT
		seal_style.set_border_width_all(1)
		seal_style.set_corner_radius_all(3)
		seal_style.content_margin_left = 5.0
		seal_style.content_margin_right = 5.0
		seal_style.content_margin_top = 0.0
		seal_style.content_margin_bottom = 0.0
		seal_panel.add_theme_stylebox_override("panel", seal_style)
		var seal := _label("已守", 9, ThemePalette.PAPER_LIGHT, true)
		seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seal_panel.add_child(seal)
		top.add_child(seal_panel)

	var name_label := _label(str(entry.get("name", "未命名")), 22, ThemePalette.INK, true)
	col.add_child(name_label)
	var blurb := _label(str(entry.get("blurb", "")), 9, ThemePalette.INK_SOFT)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(0.0, 42.0)
	blurb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(blurb)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 6)
	status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(status_row)
	var status := ""
	var status_color := ThemePalette.INK_MIST
	if GameState.is_completed(level_id):
		status = "已通关"
		status_color = ThemePalette.JADE
	elif GameState.is_unlocked(level_id):
		status = "可进入"
		status_color = ThemePalette.CRIMSON_DEEP
	else:
		status = "未解锁 · 先通前章"
		status_color = ThemePalette.INK_MIST
	status_row.add_child(_label(status, 9, status_color, false, true))
	return button


# ---------------------------------------------------------------------------
# 刷新
# ---------------------------------------------------------------------------
func _refresh_all() -> void:
	_refresh_selection()
	_refresh_cards()
	_refresh_progress()
	_refresh_custom()
	_refresh_settings()


func _refresh_selection() -> void:
	if _selected.is_empty():
		return
	var level_id := str(_selected.get("id", ""))
	var chapter := str(_selected.get("chapter", ""))
	var theme_text := "中元夜守" if str(_selected.get("theme", "day")) == "lantern_night" else ("暮色" if str(_selected.get("theme", "day")) == "dusk" else "日间")
	_selected_meta.text = "%s · %s" % [chapter, theme_text]
	_selected_title.text = str(_selected.get("name", "未命名"))
	_selected_blurb.text = str(_selected.get("blurb", ""))
	if _selected.get("custom", false):
		_selected_best.text = "自制关卡 · %s" % str(_selected.get("path", ""))
	else:
		var best := GameState.get_best(level_id)
		if best.is_empty():
			_selected_best.text = "尚无记录"
		else:
			_selected_best.text = "最佳稻浪 %d%% · 守城 %s · 击沉 %d" % [
				int(best.get("rice", 0)),
				_format_time(float(best.get("time", 0))),
				int(best.get("ships", 0)),
			]
	if _selected.get("custom", false):
		_start_button.disabled = false
		_start_button.text = "进入自制关卡"
	elif GameState.is_unlocked(level_id):
		_start_button.disabled = false
		_start_button.text = "进入%s" % chapter
	else:
		_start_button.disabled = true
		_start_button.text = "尚未解锁"


func _refresh_cards() -> void:
	for entry in _entries:
		var level_id := str(entry.get("id", ""))
		var button: Button = _cards.get(level_id)
		if button == null:
			continue
		var unlocked := GameState.is_unlocked(level_id)
		var selected := str(_selected.get("id", "")) == level_id and not bool(_selected.get("custom", false))
		var normal_color := ThemePalette.PAPER_LIGHT if unlocked else ThemePalette.PAPER_DEEP
		var border_color := ThemePalette.AMBER if selected else ThemePalette.INK
		var border_width := 2 if selected else 1
		button.add_theme_stylebox_override("normal", _panel_style(normal_color, border_color, border_width, 7, selected))
		button.add_theme_stylebox_override("hover", _panel_style(normal_color.lightened(0.03), ThemePalette.CRIMSON, 2, 7, true))
		button.add_theme_stylebox_override("pressed", _panel_style(ThemePalette.PAPER_SHADE, ThemePalette.CRIMSON_DEEP, 2, 7, false))
		button.modulate = Color(1.0, 1.0, 1.0, 1.0) if unlocked else Color(0.72, 0.70, 0.66, 0.9)


func _refresh_progress() -> void:
	var completed := 0
	var best_rice := 0
	for entry in _entries:
		var level_id := str(entry.get("id", ""))
		if GameState.is_completed(level_id):
			completed += 1
		var best := GameState.get_best(level_id)
		best_rice = maxi(best_rice, int(best.get("rice", 0)))
	_progress_label.text = "已通关 %d / %d · 最佳稻浪 %d%%" % [completed, _entries.size(), best_rice]
	_endless_button.text = "无尽守望" if GameState.is_unlocked("endless") else "无尽 未解锁"
	_endless_button.disabled = not GameState.is_unlocked("endless")


func _refresh_custom() -> void:
	for button in _custom_buttons:
		if is_instance_valid(button):
			button.queue_free()
	_custom_buttons.clear()
	if _custom_row == null:
		return
	var customs := LevelCatalog.custom_entries()
	if customs.is_empty():
		_custom_hint.text = "自制关卡：暂无。打开「关卡工坊」粘贴或导入 JSON。"
		return
	_custom_hint.text = "自制关卡（%d）：" % customs.size()
	for i in range(mini(customs.size(), 4)):
		var entry := customs[i]
		var button := _button("自制 · %s" % str(entry.get("name", "未命名")))
		button.custom_minimum_size = Vector2(0.0, 28.0)
		button.add_theme_font_size_override("font_size", 10)
		button.pressed.connect(_on_custom_pressed.bind(entry))
		_custom_row.add_child(button)
		_custom_buttons.append(button)


func _refresh_settings() -> void:
	if _mute_button != null:
		_mute_button.text = "音效 关" if AudioManager.is_muted() else "音效 开"
	if _fullscreen_button != null:
		var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		_fullscreen_button.text = "全屏 开" if fullscreen else "全屏 关"


# ---------------------------------------------------------------------------
# 交互
# ---------------------------------------------------------------------------
func _on_card_pressed(level_id: String) -> void:
	for entry in _entries:
		if str(entry.get("id", "")) == level_id:
			_selected = entry.duplicate(true)
			break
	_refresh_selection()
	_refresh_cards()
	AudioManager.unlock()
	AudioManager.play_chime(true)


func _on_card_gui_input(event: InputEvent, level_id: String) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.double_click:
			_on_card_pressed(level_id)
			_start_selected()


func _on_custom_pressed(entry: Dictionary) -> void:
	_selected = entry.duplicate(true)
	_refresh_selection()
	_refresh_cards()
	AudioManager.play_chime(true)


func _on_start_pressed() -> void:
	_start_selected()


func _start_selected() -> void:
	if _selected.is_empty():
		return
	var level_id := str(_selected.get("id", ""))
	var custom := bool(_selected.get("custom", false))
	if not custom and not GameState.is_unlocked(level_id):
		_status_label.text = "此关尚未解锁，请先通关前一章。"
		return
	_start_path(
		str(_selected.get("path", "")),
		level_id,
		bool(_selected.get("endless", false))
	)


func _start_path(path: String, level_id: String, endless: bool) -> void:
	if path == "" or not FileAccess.file_exists(path):
		_status_label.text = "关卡文件不存在：%s" % path
		return
	GameState.queue_level(path, level_id, endless)
	AudioManager.play_skill()
	get_tree().change_scene_to_file(GAMEPLAY_SCENE)


func _on_forge_pressed() -> void:
	var entry := _selected
	if entry.is_empty():
		entry = LevelCatalog.get_entry("level_01")
	_forge.open(entry)


func _on_forge_play(path: String, level_id: String, endless: bool) -> void:
	_start_path(path, level_id, endless)


func _on_forge_saved() -> void:
	_refresh_custom()
	_status_label.text = "自制关卡库已刷新。"


func _on_endless_pressed() -> void:
	if not GameState.is_unlocked("endless"):
		_status_label.text = "无尽守望在通关第六章后解锁。"
		return
	var entry := LevelCatalog.get_entry("endless")
	if entry.is_empty():
		return
	_start_path(str(entry.get("path", "")), "endless", true)


func _on_toggle_mute() -> void:
	AudioManager.unlock()
	AudioManager.set_muted(not AudioManager.is_muted())
	_refresh_settings()
	AudioManager.play_chime(true)


func _on_toggle_fullscreen() -> void:
	var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN)
	GameState.settings["fullscreen"] = not fullscreen
	GameState.save_profile()
	_refresh_settings()


# ---------------------------------------------------------------------------
# 工具
# ---------------------------------------------------------------------------
func _build_paper() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 19490731
	_fibers.clear()
	for i in range(150):
		_fibers.append(Vector4(
			rng.randf_range(0.0, 1280.0),
			rng.randf_range(0.0, 720.0),
			rng.randf_range(6.0, 26.0),
			rng.randf_range(-0.35, 0.35)
		))


func _card_glyph(level_id: String) -> String:
	match level_id:
		"level_01":
			return "引"
		"level_02":
			return "撞"
		"level_03":
			return "潮"
		"level_04":
			return "火"
		"level_05":
			return "灯"
		"level_06":
			return "终"
		_:
			return "水"


func _watermark_color(entry: Dictionary) -> Color:
	match str(entry.get("theme", "day")):
		"lantern_night":
			return ThemePalette.with_alpha(ThemePalette.NIGHT_LANTERN, 0.20)
		"dusk":
			return ThemePalette.with_alpha(ThemePalette.CRIMSON, 0.10)
		_:
			return ThemePalette.ink_alpha(0.065)


func _theme_badge(entry: Dictionary) -> String:	match str(entry.get("theme", "day")):
		"lantern_night":
			return "夜 · 河灯"
		"dusk":
			return "暮 · 火矢"
		_:
			return "昼 · 潮信"


func _theme_color(entry: Dictionary) -> Color:
	match str(entry.get("theme", "day")):
		"lantern_night":
			return ThemePalette.NIGHT_LANTERN.darkened(0.25)
		"dusk":
			return ThemePalette.CRIMSON_DEEP
		_:
			return ThemePalette.JADE


func _format_time(seconds: float) -> String:
	var total := int(maxf(0.0, seconds))
	return "%02d:%02d" % [total / 60, total % 60]


func _panel_style(background: Color, border: Color, width: int, radius: int, shadow: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	if shadow:
		style.shadow_color = ThemePalette.with_alpha(ThemePalette.INK, 0.26)
		style.shadow_size = 6
		style.shadow_offset = Vector2(2.0, 4.0)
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
	button.add_theme_stylebox_override("normal", _button_style(ThemePalette.PAPER_LIGHT, ThemePalette.INK, 1))
	button.add_theme_stylebox_override("hover", _button_style(ThemePalette.INK, ThemePalette.INK, 1))
	button.add_theme_stylebox_override("pressed", _button_style(ThemePalette.CRIMSON_DEEP, ThemePalette.INK, 1))
	return button


func _button_style(background: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(4)
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style
