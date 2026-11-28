extends Control
## 独立国风卷轴主界面：
## 左侧竖排「活水围城」+ 朱砂望田印 + 四入口；右侧/下方为实时宋画水图沙盘。
## 背景直接复用 LevelLoader（无 HUD、无敌船），昼/夜两套关卡交叉淡化。

const GAMEPLAY_SCENE := "res://scenes/GamePlay.tscn"
const DAY_LEVEL := "res://data/levels/level_02.json"
const NIGHT_LEVEL := "res://data/levels/level_05.json"

@onready var paper_post: XuanPaperPost = $PostFX/PaperPost

var _entries: Array[Dictionary] = []
var _selected: Dictionary = {}
var _cards: Dictionary = {}
var _time: float = 0.0
var _fibers: Array[Vector4] = []
var _birth: float = 0.0

var _night_mode: bool = false
var _night_t: float = 0.0
var _portrait: bool = false

var _sandbox: TitleSandbox = null
var _night_tint_layer: CanvasLayer = null
var _night_tint_rect: ColorRect = null
var _ui_layer: CanvasLayer = null
var _ui_root: Control = null
var _modal_layer: CanvasLayer = null
var _modal_root: Control = null
var _modals: Dictionary = {}

var _feather_day: TextureRect = null
var _feather_night: TextureRect = null
var _night_veil: ColorRect = null
var _edge_fade: ColorRect = null
var _edge_material: ShaderMaterial = null
var _left_column: VBoxContainer = null
var _title_labels: Array[Label] = []
var _entry_buttons: Array[Button] = []
var _entry_contents: Array[Control] = []
var _status_label: Label = null

var _chapter_grid: GridContainer = null
var _workshop_text: TextEdit = null
var _workshop_status: Label = null
var _workshop_source: String = ""
var _modal_tween: Tween = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameState.ensure_unlocks()
	_entries = LevelCatalog.story_levels()
	_portrait = size.y > size.x * 1.05
	_night_mode = bool(GameState.settings.get("title_night", false))
	_night_t = 1.0 if _night_mode else 0.0
	_selected = _next_level_entry()
	if _selected.is_empty() and not _entries.is_empty():
		_selected = _entries[0].duplicate(true)
	_build_paper()
	_build_sandbox()
	_build_layers()
	_build_ui()
	_build_modals()
	_apply_layout()
	paper_post.set_night_mix(_night_t)
	resized.connect(_on_resized)
	call_deferred("_apply_layout")
	call_deferred("_sandbox_layout")


func _process(delta: float) -> void:
	_time += delta
	var target: float = 1.0 if _night_mode else 0.0
	if absf(_night_t - target) > 0.001:
		_night_t = move_toward(_night_t, target, delta * 2.2)
		paper_post.set_night_mix(_night_t)
		_update_feather_alpha()
		queue_redraw()
	if _night_veil != null:
		_night_veil.color.a = 0.10 * _night_t
	if _night_tint_rect != null:
		_night_tint_rect.color.a = 0.66 * _night_t


# ---------------------------------------------------------------------------
# 背景宣纸
# ---------------------------------------------------------------------------
func _draw() -> void:
	var world := Rect2(Vector2.ZERO, size)
	var paper := ThemePalette.PAPER.lerp(Color("#101A28"), _night_t)
	draw_rect(world, paper)
	var ink := Color("#F2EAD8")
	for fiber in _fibers:
		var start := Vector2(fiber.x, fiber.y)
		var direction := Vector2(cos(fiber.w), sin(fiber.w))
		var fiber_color := Color(ink.r, ink.g, ink.b, 0.035 * _night_t)
		fiber_color.a += 0.04 * (1.0 - _night_t)
		draw_line(start, start + direction * fiber.z, fiber_color, 1.0, true)
	_draw_ink_wash()
	_draw_contours()


func _draw_ink_wash() -> void:
	var color := Color("#F2EAD8") if _night_mode else ThemePalette.INK
	color.a = 0.022 if _night_mode else 0.017
	draw_circle(Vector2(1040.0, 640.0), 300.0, color)
	draw_circle(Vector2(160.0, 96.0), 260.0, color)
	draw_circle(Vector2(1120.0, 120.0), 210.0, color)


func _draw_contours() -> void:
	var groups := [
		{"center": Vector2(92.0, 620.0), "rx": 168.0, "ry": 100.0, "rot": -0.2},
		{"center": Vector2(1200.0, 610.0), "rx": 150.0, "ry": 92.0, "rot": 0.18},
		{"center": Vector2(1180.0, 90.0), "rx": 186.0, "ry": 106.0, "rot": -0.16},
	]
	var base := Color("#F2EAD8") if _night_mode else ThemePalette.INK
	base.a = 0.05 if not _night_mode else 0.045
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
			draw_polyline(points, base, 1.2, true)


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


# ---------------------------------------------------------------------------
# 层级与实时沙盘
# ---------------------------------------------------------------------------
func _build_sandbox() -> void:
	_sandbox = TitleSandbox.new()
	_sandbox.name = "TitleSandbox"
	add_child(_sandbox)
	_sandbox.set_night(_night_mode)


func _build_layers() -> void:
	# 层 4 的夜靛罩只压世界层，低于 PostFX(5) 与 NightFX(6)，不会盖住河灯。
	_night_tint_layer = CanvasLayer.new()
	_night_tint_layer.name = "NightTint"
	_night_tint_layer.layer = 4
	add_child(_night_tint_layer)
	_night_tint_rect = ColorRect.new()
	_night_tint_rect.color = Color(0.031, 0.059, 0.102, 0.0)
	_night_tint_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_night_tint_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_night_tint_layer.add_child(_night_tint_rect)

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

	_modal_layer = CanvasLayer.new()
	_modal_layer.name = "ModalLayer"
	_modal_layer.layer = 50
	add_child(_modal_layer)
	_modal_root = Control.new()
	_modal_root.name = "ModalRoot"
	_modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_root.theme = theme
	_modal_layer.add_child(_modal_root)


func _sandbox_layout() -> void:
	if _sandbox != null and is_instance_valid(_sandbox):
		_sandbox.apply_layout(size)


# ---------------------------------------------------------------------------
# 主 UI
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	_portrait = size.y > size.x * 1.05
	_clear_ui()
	_build_feathers()
	_build_night_veil()
	_build_edge_fade()
	_build_top_right()
	_build_left_column()
	_update_feather_alpha()
	_apply_layout()


func _clear_ui() -> void:
	_feather_day = null
	_feather_night = null
	_night_veil = null
	_edge_fade = null
	_edge_material = null
	_left_column = null
	_title_labels.clear()
	_entry_buttons.clear()
	_entry_contents.clear()
	_status_label = null
	if _ui_root == null:
		return
	for child in _ui_root.get_children():
		_ui_root.remove_child(child)
		child.queue_free()


func _build_feathers() -> void:
	_feather_day = _make_feather(false)
	_feather_night = _make_feather(true)
	_ui_root.add_child(_feather_day)
	_ui_root.add_child(_feather_night)


func _make_feather(night: bool) -> TextureRect:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.46, 1.0])
	if night:
		gradient.colors = PackedColorArray([
			Color(0.039, 0.067, 0.106, 0.98),
			Color(0.039, 0.067, 0.106, 0.84),
			Color(0.039, 0.067, 0.106, 0.0),
		])
	else:
		gradient.colors = PackedColorArray([
			Color(0.929, 0.902, 0.839, 0.98),
			Color(0.929, 0.902, 0.839, 0.82),
			Color(0.929, 0.902, 0.839, 0.0),
		])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 256
	texture.height = 2
	texture.fill_from = Vector2(0.0, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate.a = 1.0 if not night else 0.0
	return rect


func _build_night_veil() -> void:
	_night_veil = ColorRect.new()
	_night_veil.color = Color(0.025, 0.045, 0.075, 0.0)
	_night_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_night_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_night_veil)


func _build_edge_fade() -> void:
	_edge_fade = ColorRect.new()
	_edge_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_edge_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge_material = ShaderMaterial.new()
	_edge_material.shader = preload("res://shaders/title_edge_fade.gdshader")
	_edge_fade.material = _edge_material
	_ui_root.add_child(_edge_fade)


func _build_top_right() -> void:
	var row := HBoxContainer.new()
	row.name = "TopRight"
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.anchor_left = 1.0
	row.anchor_right = 1.0
	row.offset_left = -480.0 if _portrait else -330.0
	row.offset_right = -18.0 if _portrait else -24.0
	row.offset_top = 18.0
	row.offset_bottom = 76.0 if _portrait else 60.0
	_ui_root.add_child(row)

	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", _pill_style())
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pill)
	var pill_row := HBoxContainer.new()
	pill_row.add_theme_constant_override("separation", 2)
	pill.add_child(pill_row)
	var day_button := _theme_button("昼 · 宣纸", not _night_mode)
	day_button.pressed.connect(_on_theme_pressed.bind(false))
	pill_row.add_child(day_button)
	var night_button := _theme_button("夜 · 中元", _night_mode)
	night_button.pressed.connect(_on_theme_pressed.bind(true))
	pill_row.add_child(night_button)

	var mute := _small_round_button("静" if AudioManager.is_muted() else "音")
	mute.tooltip_text = "开关环境音"
	mute.pressed.connect(_on_toggle_mute)
	row.add_child(mute)


func _build_left_column() -> void:
	_left_column = VBoxContainer.new()
	_left_column.name = "LeftScroll"
	_left_column.anchor_left = 0.0
	_left_column.anchor_right = 0.0
	_left_column.anchor_top = 0.0
	_left_column.anchor_bottom = 1.0
	_left_column.offset_left = 48.0
	_left_column.offset_right = 408.0
	_left_column.offset_top = 42.0
	_left_column.offset_bottom = -30.0
	_left_column.add_theme_constant_override("separation", 8)
	_left_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_left_column)

	_left_column.add_child(_build_title_lockup())
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL if not _portrait else Control.SIZE_SHRINK_BEGIN
	spacer.custom_minimum_size = Vector2(0.0, 10.0)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(spacer)

	var entries := VBoxContainer.new()
	entries.add_theme_constant_override("separation", 5)
	entries.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(entries)
	entries.add_child(_make_entry_button("开始守望", _on_start_pressed))
	entries.add_child(_make_entry_button("选择章节", _on_chapter_pressed))
	entries.add_child(_make_entry_button("无尽守望", _on_endless_pressed))
	entries.add_child(_make_entry_button("水网共创", _on_workshop_pressed))

	var spacer_bottom := Control.new()
	spacer_bottom.custom_minimum_size = Vector2(0.0, 14.0)
	spacer_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(spacer_bottom)

	var utility := HBoxContainer.new()
	utility.add_theme_constant_override("separation", 18)
	utility.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(utility)
	utility.add_child(_make_text_button("键位与规则", _on_keys_pressed))
	utility.add_child(_make_text_button("无尽规则", _on_endless_preview_pressed))
	utility.add_child(_make_text_button("风物志", _on_lore_pressed))

	_status_label = _label("", 10, _c_crimson(), false)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.visible = false
	_left_column.add_child(_status_label)

	var footer := _label("温州永昌堡 · 水网守望策略　|　WEB / WINDOWS · GODOT 4.7", 13 if _portrait else 9, _c_muted(), false, true)
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_left_column.add_child(footer)


func _build_title_lockup() -> Control:
	var group := HBoxContainer.new()
	group.add_theme_constant_override("separation", 14)
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _portrait:
		group.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var title := VBoxContainer.new()
	title.add_theme_constant_override("separation", -10 if _portrait else -7)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group.add_child(title)
	for char in ["活", "水", "围", "城"]:
		var label := _label(char, 66 if _portrait else 54, _c_ink(), true)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.add_theme_color_override("font_shadow_color", Color(0.05, 0.08, 0.10, 0.16 if not _night_mode else 0.0))
		label.add_theme_constant_override("shadow_offset_x", 2)
		label.add_theme_constant_override("shadow_offset_y", 3)
		_title_labels.append(label)
		title.add_child(label)

	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 10)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	group.add_child(side)
	side.add_child(_build_seal())
	var subtitle := VBoxContainer.new()
	subtitle.add_theme_constant_override("separation", -2)
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.add_child(subtitle)
	for char in "温州永昌堡 · 水网守望策略":
		if char == " ":
			continue
		var line := _label(char, 14 if _portrait else 10, _c_muted(), false)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		subtitle.add_child(line)
	return group


func _build_seal() -> Control:
	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(64.0, 64.0) if _portrait else Vector2(48.0, 48.0)
	seal.pivot_offset = seal.custom_minimum_size * 0.5
	seal.rotation = -0.035
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = ThemePalette.CRIMSON if not _night_mode else ThemePalette.CRIMSON_DEEP
	style.border_color = ThemePalette.CRIMSON_DEEP if not _night_mode else ThemePalette.CRIMSON
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 3.0
	style.content_margin_right = 3.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	seal.add_theme_stylebox_override("panel", style)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 1)
	grid.add_theme_constant_override("v_separation", -1)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.add_child(grid)
	for char in ["望", "田", "退", "敌"]:
		var label := _label(char, 14 if _portrait else 12, ThemePalette.PAPER_LIGHT, true)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		grid.add_child(label)
	return seal


func _make_entry_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(0.0, 74.0 if _portrait else 50.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _entry_style(false))
	button.add_theme_stylebox_override("hover", _entry_style(true))
	button.add_theme_stylebox_override("pressed", _entry_style(true))
	button.pressed.connect(callback)
	button.mouse_entered.connect(_on_entry_hover.bind(button, true))
	button.mouse_exited.connect(_on_entry_hover.bind(button, false))

	var content := HBoxContainer.new()
	content.anchor_right = 1.0
	content.anchor_bottom = 1.0
	content.offset_left = 18.0
	content.offset_right = -14.0
	content.offset_top = 0.0
	content.offset_bottom = 0.0
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.set_meta("base_left", 18.0)
	button.add_child(content)
	_entry_contents.append(content)

	var accent := ColorRect.new()
	accent.anchor_top = 0.5
	accent.anchor_bottom = 0.5
	accent.offset_left = 0.0
	accent.offset_right = 3.0
	accent.offset_top = -14.0
	accent.offset_bottom = 14.0
	accent.color = ThemePalette.CRIMSON if not _night_mode else ThemePalette.NIGHT_LANTERN
	accent.modulate.a = 0.0
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(accent)
	button.set_meta("accent", accent)

	var label := _label(text, 30 if _portrait else 20, _c_ink(), true)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(label)
	var index := _label("%02d" % (_entry_buttons.size() + 1), 12 if _portrait else 9, _c_muted(), false, true)
	index.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	content.add_child(index)
	_entry_buttons.append(button)
	return button


func _on_entry_hover(button: Button, entered: bool) -> void:
	if button == null or not is_instance_valid(button):
		return
	var content: Control = null
	for child in button.get_children():
		if child is HBoxContainer:
			content = child as Control
			break
	if content == null:
		return
	var accent := button.get_meta("accent", null) as ColorRect
	var base_left: float = float(content.get_meta("base_left", 18.0))
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.tween_property(content, "offset_left", base_left + (6.0 if entered else 0.0), 0.16)
	if accent != null:
		tween.parallel().tween_property(accent, "modulate:a", 1.0 if entered else 0.0, 0.16)


func _make_text_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", ThemePalette.serif_font())
	button.add_theme_font_size_override("font_size", 20 if _portrait else 12)
	button.add_theme_color_override("font_color", _c_muted())
	button.add_theme_color_override("font_hover_color", _c_crimson())
	button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	button.pressed.connect(callback)
	return button


func _theme_button(text: String, active: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", ThemePalette.sans_font())
	button.add_theme_font_size_override("font_size", 18 if _portrait else 11)
	button.custom_minimum_size = Vector2(112.0, 40.0) if _portrait else Vector2(86.0, 28.0)
	var active_color := ThemePalette.INK if not _night_mode else ThemePalette.NIGHT_LANTERN
	var active_text := ThemePalette.PAPER_LIGHT if not _night_mode else Color("#111B29")
	button.add_theme_color_override("font_color", active_text if active else _c_muted())
	button.add_theme_color_override("font_hover_color", active_text if active else _c_ink())
	button.add_theme_color_override("font_pressed_color", active_text)
	var normal := StyleBoxFlat.new()
	normal.bg_color = active_color if active else Color(0, 0, 0, 0)
	normal.set_corner_radius_all(999)
	normal.content_margin_left = 10.0
	normal.content_margin_right = 10.0
	normal.content_margin_top = 4.0
	normal.content_margin_bottom = 4.0
	var hover := normal.duplicate() as StyleBoxFlat
	if not active:
		hover.bg_color = Color(ThemePalette.INK.r, ThemePalette.INK.g, ThemePalette.INK.b, 0.08 if not _night_mode else 0.22)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", normal)
	return button


func _small_round_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(42.0, 42.0) if _portrait else Vector2(34.0, 34.0)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", ThemePalette.serif_font())
	button.add_theme_font_size_override("font_size", 18 if _portrait else 13)
	button.add_theme_color_override("font_color", _c_ink())
	button.add_theme_color_override("font_hover_color", _c_crimson())
	var normal := StyleBoxFlat.new()
	normal.bg_color = _c_surface()
	normal.border_color = _c_border()
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(17)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", _pill_style())
	button.add_theme_stylebox_override("pressed", _pill_style())
	return button


# ---------------------------------------------------------------------------
# 交互
# ---------------------------------------------------------------------------
func _on_theme_pressed(night: bool) -> void:
	if _night_mode == night:
		return
	_night_mode = night
	GameState.settings["title_night"] = night
	GameState.save_profile()
	if _sandbox != null:
		_sandbox.set_night(night)
	AudioManager.unlock()
	AudioManager.play_chime(true)
	call_deferred("_rebuild_theme_ui")


func _rebuild_theme_ui() -> void:
	if _ui_root == null:
		return
	_build_ui()
	_build_modals()
	call_deferred("_apply_layout")


func _on_toggle_mute() -> void:
	AudioManager.unlock()
	AudioManager.set_muted(not AudioManager.is_muted())
	if _ui_root != null:
		call_deferred("_rebuild_theme_ui")


func _on_resized() -> void:
	var portrait := size.y > size.x * 1.05
	if portrait != _portrait:
		_portrait = portrait
		_build_ui()
		_build_modals()
	_apply_layout()
	_sandbox_layout()


func _apply_layout() -> void:
	if _ui_root == null or _left_column == null or _feather_day == null:
		return
	var portrait := size.y > size.x * 1.05
	_portrait = portrait
	var day_feather := 0.0 if portrait else minf(size.x * 0.72, 940.0)
	var night_feather := 0.0 if portrait else minf(size.x * 0.48, 620.0)
	if _feather_day != null:
		_feather_day.position = Vector2.ZERO
		_feather_day.size = Vector2(day_feather, size.y)
	if _feather_night != null:
		_feather_night.position = Vector2.ZERO
		_feather_night.size = Vector2(night_feather, size.y)
	if portrait:
		_left_column.offset_left = 22.0
		_left_column.offset_right = size.x - 22.0
		_left_column.offset_top = 24.0
		_left_column.offset_bottom = -22.0
	else:
		_left_column.offset_left = clampf(size.x * 0.038, 34.0, 68.0)
		_left_column.offset_right = _left_column.offset_left + clampf(size.x * 0.25, 300.0, 360.0)
		_left_column.offset_top = clampf(size.y * 0.055, 30.0, 52.0)
		_left_column.offset_bottom = -clampf(size.y * 0.042, 22.0, 38.0)
	var font_size: int = 66 if portrait else 54
	for label in _title_labels:
		label.add_theme_font_size_override("font_size", font_size)
	for button in _entry_buttons:
		button.custom_minimum_size.y = 74.0 if portrait else 50.0
	if _chapter_grid != null:
		_chapter_grid.columns = 1 if portrait else 2
	_sandbox_layout()
	_update_edge_fade()


func _update_edge_fade() -> void:
	if _edge_material == null or _sandbox == null:
		return
	var map_rect := _sandbox.get_screen_rect()
	_edge_material.set_shader_parameter("rect_size", size)
	_edge_material.set_shader_parameter(
		"map_rect",
		Vector4(map_rect.position.x, map_rect.position.y, map_rect.size.x, map_rect.size.y)
	)
	var paper := ThemePalette.PAPER if not _night_mode else Color("#101A28")
	_edge_material.set_shader_parameter("paper_color", paper)
	_edge_material.set_shader_parameter("edge_feather", 42.0)
	_edge_material.set_shader_parameter("left_feather", 60.0 if _portrait else 170.0)


func _update_feather_alpha() -> void:
	if _feather_day != null:
		_feather_day.modulate.a = 1.0 - _night_t
	if _feather_night != null:
		_feather_night.modulate.a = _night_t


# ---------------------------------------------------------------------------
# 弹窗
# ---------------------------------------------------------------------------
func _build_modals() -> void:
	for child in _modal_root.get_children():
		_modal_root.remove_child(child)
		child.queue_free()
	_modals.clear()
	_modal_tween = null
	var width := minf(size.x - 36.0, 900.0)
	var compact := size.y > size.x * 1.05
	if compact:
		width = minf(size.x - 30.0, 1180.0)
	_build_chapter_modal(width, minf(size.y - 60.0, 1250.0 if compact else 610.0))
	_build_endless_modal(width, minf(size.y - 60.0, 760.0 if compact else 430.0))
	_build_workshop_modal(width, minf(size.y - 60.0, 1180.0 if compact else 590.0))
	_build_keys_modal(width, minf(size.y - 60.0, 1180.0 if compact else 620.0))
	_build_lore_modal(minf(width, 720.0 if not compact else 1120.0), minf(size.y - 60.0, 980.0 if compact else 560.0))


func _create_modal(key: String, title: String, seal: String, width: float, height: float) -> VBoxContainer:
	var backdrop := Control.new()
	backdrop.name = key
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false
	backdrop.gui_input.connect(_on_modal_backdrop_input.bind(key))
	_modal_root.add_child(backdrop)

	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.035, 0.06, 0.52 if not _night_mode else 0.68)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, height)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _modal_style())
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", int(_s(22.0)))
	margin.add_theme_constant_override("margin_right", int(_s(22.0)))
	margin.add_theme_constant_override("margin_top", int(_s(18.0)))
	margin.add_theme_constant_override("margin_bottom", int(_s(18.0)))
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)
	column.add_child(_build_modal_header(title, seal, key))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, maxf(_s(140.0), height - _s(92.0)))
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(body)
	_modals[key] = {"backdrop": backdrop, "panel": panel, "body": body, "scroll": scroll}
	return body


func _build_modal_header(title: String, seal_text: String, key: String) -> Control:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(_s(34.0), _s(34.0))
	seal.add_theme_stylebox_override("panel", _seal_style())
	var seal_label := _label(seal_text, _fs(16), ThemePalette.PAPER_LIGHT, true)
	seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal.add_child(seal_label)
	header.add_child(seal)
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 1)
	title_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title_col)
	title_col.add_child(_label(title, _fs(22), _c_ink(), true))
	var subtitle := _label(_modal_subtitle(key), _fs(9), _c_muted(), false)
	title_col.add_child(subtitle)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(spacer)
	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(_s(34.0), _s(34.0))
	close.focus_mode = Control.FOCUS_NONE
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close.add_theme_font_size_override("font_size", _fs(22))
	close.add_theme_color_override("font_color", _c_muted())
	close.add_theme_color_override("font_hover_color", _c_crimson())
	close.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	close.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	close.pressed.connect(_close_modal)
	header.add_child(close)
	return header


func _modal_subtitle(key: String) -> String:
	match key:
		"chapters":
			return "全六章开放直选 · 点击即刻启程"
		"endless":
			return "全机制轮转试炼 · 看你能守住几潮风雨"
		"workshop":
			return "开源数据驱动拓扑 · JSON 导入与导出"
		"keys":
			return "单手左手快捷操控 · 右手从容提灯点闸"
		"lore":
			return "永昌堡与龙湾汤和信俗 · 水网里的守望"
		_:
			return ""


func _build_chapter_modal(width: float, height: float) -> void:
	var body := _create_modal("chapters", "选择章节", "章", width, height)
	var grid := GridContainer.new()
	grid.columns = 1 if _portrait else 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(grid)
	_chapter_grid = grid
	var story := LevelCatalog.story_levels()
	for entry in story:
		grid.add_child(_make_chapter_card(entry))
	var hint := _label("第一章标「推荐启程」；已通关章节盖朱砂「已守」小印。", 9, _c_muted(), false)
	body.add_child(hint)


func _make_chapter_card(entry: Dictionary) -> Button:
	var level_id := str(entry.get("id", ""))
	var button := Button.new()
	button.custom_minimum_size = Vector2(0.0, _s(108.0))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _chapter_style(false))
	button.add_theme_stylebox_override("hover", _chapter_style(true))
	button.add_theme_stylebox_override("pressed", _chapter_style(true))
	button.pressed.connect(_start_entry.bind(entry))

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", int(_s(12.0)))
	margin.add_theme_constant_override("margin_right", int(_s(12.0)))
	margin.add_theme_constant_override("margin_top", int(_s(9.0)))
	margin.add_theme_constant_override("margin_bottom", int(_s(9.0)))
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var chapter := _label("%s · %s" % [str(entry.get("chapter", "")), _theme_text(entry)], _fs(9), _c_muted(), false, true)
	chapter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(chapter)
	if level_id == "level_01":
		top.add_child(_tag("推荐启程", _c_crimson()))
	if GameState.is_completed(level_id):
		top.add_child(_seal_tag("已守"))
	var name_label := _label(str(entry.get("name", "未命名")), _fs(18), _c_ink(), true)
	col.add_child(name_label)
	var desc := _label(str(entry.get("blurb", "")), _fs(10), _c_soft(), false)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(0.0, _s(38.0))
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(desc)
	return button


func _build_endless_modal(width: float, height: float) -> void:
	var body := _create_modal("endless", "无尽守望", "潮", width, minf(height, 420.0))
	body.add_child(_body_text("四门全开、暗渠互通。每当敌军士气溃散，下一潮便来得更凶；海雾、夜守与涨落潮随机轮转。", 11))
	var list := _label(
		"· 波次无限，敌军强度与速度逐潮攀升\n· 第 6 潮起，海雾与晴空交替；雾中火箭难燃\n· 记录守城波次、击沉数与稻浪熟度，写入无尽榜",
		_fs(10),
		_c_soft(),
		false
	)
	list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(list)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(spacer)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	body.add_child(actions)
	var cancel := _modal_button("暂缓", false)
	cancel.pressed.connect(_close_modal)
	actions.add_child(cancel)
	var go := _modal_button("即刻迎潮", true)
	go.pressed.connect(_on_endless_confirm)
	actions.add_child(go)


func _build_workshop_modal(width: float, height: float) -> void:
	var body := _create_modal("workshop", "水网共创", "构", width, minf(height, 580.0))
	body.add_child(_body_text("粘贴或导入关卡 JSON，校验水网拓扑后即可试玩；导出配置可分享给其他守望者。", 10))
	_workshop_text = TextEdit.new()
	_workshop_text.custom_minimum_size = Vector2(0.0, _s(286.0))
	_workshop_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_workshop_text.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_workshop_text.add_theme_font_override("font", ThemePalette.mono_font())
	_workshop_text.add_theme_font_size_override("font_size", _fs(10))
	_workshop_text.add_theme_color_override("font_color", _c_ink())
	_workshop_text.add_theme_color_override("caret_color", _c_crimson())
	_workshop_text.add_theme_color_override("selection_color", Color(0.82, 0.30, 0.23, 0.25))
	_workshop_text.add_theme_stylebox_override("normal", _code_style())
	_workshop_text.add_theme_stylebox_override("focus", _code_style())
	_workshop_text.text = _workshop_source if _workshop_source != "" else _workshop_example()
	_workshop_text.text_changed.connect(_on_workshop_text_changed)
	body.add_child(_workshop_text)
	_workshop_status = _label("", _fs(9), _c_muted(), false)
	_workshop_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_workshop_status)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	actions.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(actions)
	var reset := _modal_button("重置示例", false)
	reset.pressed.connect(_on_workshop_reset)
	actions.add_child(reset)
	var paste := _modal_button("从剪贴板导入", false)
	paste.pressed.connect(_on_workshop_paste)
	actions.add_child(paste)
	var copy := _modal_button("复制配置", false)
	copy.pressed.connect(_on_workshop_copy)
	actions.add_child(copy)
	var play := _modal_button("校验并试玩", true)
	play.pressed.connect(_on_workshop_play)
	actions.add_child(play)


func _build_keys_modal(width: float, height: float) -> void:
	var body := _create_modal("keys", "键位与规则", "令", width, minf(height, 610.0))
	var grid := GridContainer.new()
	grid.columns = 1 if _portrait else 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(grid)
	var rows := [
		{"title": "四座外水门（上桥下闸）", "desc": "镇山(北) · 迎川(西) · 通市(南) · 环海(东)", "keys": ["W", "A", "S", "D"]},
		{"title": "左右引水阀（西 / 东）", "desc": "开阀引活水润田灭火，闭阀防涨潮涝淹", "keys": ["Q", "E"]},
		{"title": "上下引水阀（北 / 南）", "desc": "四田关卡拓展键位，左手顺手不误触", "keys": ["R", "F"]},
		{"title": "十三进士 · 活水守望令", "desc": "满能释放：灭火、补压与短时风调雨顺", "keys": ["Space"]},
		{"title": "重开当前关卡", "desc": "移至退格键，彻底杜绝操作阀门时误触", "keys": ["Backspace"]},
		{"title": "暂停 / 菜单与鼠标交互", "desc": "支持全鼠标点按水闸与夜雾光标提灯", "keys": ["P", "Esc"]},
	]
	for row in rows:
		grid.add_child(_key_item(row))
	var rule := PanelContainer.new()
	rule.add_theme_stylebox_override("panel", _note_style())
	body.add_child(rule)
	var rule_text := _label(
		"一水多用核心循环：闭闸截停敌舟并蓄满三节石刻水尺（一级涌流 / 二级急流破甲 / 三级狂澜碎重船）。满压暗渠会自动跨城驰援危急水门；同时维持城内水田处于绿色安全水位区间。当敌酋登高窥望见堡内稻浪连片，便会士气崩溃、不战而退。",
		_fs(10),
		_c_soft(),
		false
	)
	rule_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule.add_child(rule_text)


func _build_lore_modal(width: float, height: float) -> void:
	var body := _create_modal("lore", "龙湾风物志", "志", width, minf(height, 540.0))
	var items := [
		{
			"badge": "望田退敌",
			"title": "亦堡亦乡的明代永昌堡",
			"text": "明嘉靖三十七年（1558年），温州龙湾王氏族人兴建永昌堡抗倭。堡内引上下两河开垦百亩水田，史载倭寇登高窥视，「见堡内水田，遂退」——以丰足自给破久困之策，正是本作核心胜利机制的灵感源头。",
		},
		{
			"badge": "水城脉络",
			"title": "上桥下闸与四门守望",
			"text": "永昌堡四座陆门（环海、迎川、镇山、通市）与四座「上桥下闸」水门环护城垣，护城河与城内水渠浑然一体；而堡内走出「十三进士」的耕读传家精神，亦化作中央书院水车与活水守望令。",
		},
		{
			"badge": "汤和信俗",
			"title": "中元河灯与七百年守望",
			"text": "温州龙湾沿海感念明初筑城御倭名将汤和，每逢中元节沿村路祭迎神、放流河灯。第五章「中元夜守」将活水与河灯相融，让先辈筑堡守疆与当代灯火回望跨越七百年同频共振。",
		},
	]
	for item in items:
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", _note_style())
		body.add_child(panel)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 4)
		panel.add_child(col)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		col.add_child(head)
		head.add_child(_tag(str(item["badge"]), _c_crimson()))
		head.add_child(_label(str(item["title"]), _fs(14), _c_ink(), true))
		var text := _label(str(item["text"]), _fs(10), _c_soft(), false)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(text)


func _key_item(row: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _note_style())
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	panel.add_child(line)
	var desc := VBoxContainer.new()
	desc.add_theme_constant_override("separation", 1)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(desc)
	desc.add_child(_label(str(row["title"]), _fs(11), _c_ink(), true))
	var detail := _label(str(row["desc"]), _fs(9), _c_muted(), false)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_child(detail)
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 4)
	keys.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(keys)
	for key in row["keys"]:
		keys.add_child(_keycap(str(key)))
	return panel


func _keycap(text: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.13, 0.16, 0.10) if not _night_mode else Color(0.90, 0.86, 0.76, 0.10)
	style.border_color = _c_border()
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	panel.add_theme_stylebox_override("panel", style)
	var label := _label(text, _fs(10), _c_ink(), false, true)
	panel.add_child(label)
	return panel


# ---------------------------------------------------------------------------
# 弹窗开合
# ---------------------------------------------------------------------------
func _open_modal(key: String) -> void:
	for modal_key in _modals.keys():
		var modal: Dictionary = _modals[modal_key]
		var backdrop: Control = modal["backdrop"]
		backdrop.visible = modal_key == key
		if modal_key == key:
			backdrop.modulate.a = 0.0
			if _modal_tween != null and _modal_tween.is_valid():
				_modal_tween.kill()
			_modal_tween = create_tween()
			_modal_tween.tween_property(backdrop, "modulate:a", 1.0, 0.18)
	AudioManager.unlock()
	AudioManager.play_chime(true)


func _close_modal() -> void:
	for modal in _modals.values():
		(modal["backdrop"] as Control).visible = false


func _on_modal_backdrop_input(event: InputEvent, _key: String) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			_close_modal()


func _on_start_pressed() -> void:
	var entry := _next_level_entry()
	if entry.is_empty():
		_status_label.text = "未找到可用关卡。"
		_status_label.visible = true
		return
	_start_entry(entry)


func _on_chapter_pressed() -> void:
	_open_modal("chapters")


func _on_endless_pressed() -> void:
	# 入口按需求直入无尽；规则预览保留在角落文字入口。
	_on_endless_confirm()


func _on_endless_preview_pressed() -> void:
	_open_modal("endless")


func _on_workshop_pressed() -> void:
	_open_modal("workshop")


func _on_keys_pressed() -> void:
	_open_modal("keys")


func _on_lore_pressed() -> void:
	_open_modal("lore")


func _on_endless_confirm() -> void:
	var entry := LevelCatalog.get_entry("endless")
	if entry.is_empty():
		return
	_start_entry(entry)


# ---------------------------------------------------------------------------
# 关卡启动
# ---------------------------------------------------------------------------
func _next_level_entry() -> Dictionary:
	var current := GameState.current_level_id
	if current != "" and not GameState.is_completed(current):
		var entry := LevelCatalog.get_entry(current)
		if not entry.is_empty() and not bool(entry.get("endless", false)):
			return entry
	var next := LevelCatalog.next_id(current)
	while next != "":
		var entry := LevelCatalog.get_entry(next)
		if not entry.is_empty() and not bool(entry.get("endless", false)):
			return entry
		next = LevelCatalog.next_id(next)
	for entry in _entries:
		if not GameState.is_completed(str(entry.get("id", ""))):
			return entry
	if not _entries.is_empty():
		return _entries[0]
	return {}


func _start_entry(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	_start_path(
		str(entry.get("path", "")),
		str(entry.get("id", "")),
		bool(entry.get("endless", false))
	)


func _start_path(path: String, level_id: String, endless: bool) -> void:
	if path == "" or not FileAccess.file_exists(path):
		if _status_label != null:
			_status_label.text = "关卡文件不存在：%s" % path
			_status_label.visible = true
		return
	GameState.queue_level(path, level_id, endless)
	AudioManager.unlock()
	AudioManager.play_skill()
	get_tree().change_scene_to_file(GAMEPLAY_SCENE)


# ---------------------------------------------------------------------------
# 水网共创
# ---------------------------------------------------------------------------
func _workshop_example() -> String:
	var path := str(_selected.get("path", ""))
	if path == "" or not FileAccess.file_exists(path):
		path = LevelCatalog.path_for("level_01")
	return LevelCatalog.read_level_text(path)


func _on_workshop_text_changed() -> void:
	if _workshop_text != null:
		_workshop_source = _workshop_text.text


func _on_workshop_reset() -> void:
	_workshop_source = _workshop_example()
	if _workshop_text != null:
		_workshop_text.text = _workshop_source
	if _workshop_status != null:
		_workshop_status.text = "已恢复第一章示例配置。"


func _on_workshop_copy() -> void:
	if _workshop_text == null:
		return
	DisplayServer.clipboard_set(_workshop_text.text)
	if _workshop_status != null:
		_workshop_status.text = "配置已复制到剪贴板。"


func _on_workshop_paste() -> void:
	var text := DisplayServer.clipboard_get()
	if text.strip_edges() == "":
		if _workshop_status != null:
			_workshop_status.text = "剪贴板为空，或浏览器未授权读取。"
		return
	_workshop_source = text
	if _workshop_text != null:
		_workshop_text.text = text
	if _workshop_status != null:
		_workshop_status.text = "已从剪贴板导入，请点「校验并试玩」。"


func _on_workshop_play() -> void:
	if _workshop_text == null:
		return
	var text := _workshop_text.text
	var result := LevelCatalog.validate_level_text(text)
	if not bool(result.get("ok", false)):
		if _workshop_status != null:
			_workshop_status.text = "校验失败：%s" % str(result.get("error", "未知错误"))
		return
	var data: Dictionary = result["data"]
	var saved := LevelCatalog.save_custom(data, text)
	if not bool(saved.get("ok", false)):
		if _workshop_status != null:
			_workshop_status.text = "保存失败：%s" % str(saved.get("error", ""))
		return
	_start_path(str(saved.get("path", "")), str(saved.get("id", "")), false)


# ---------------------------------------------------------------------------
# 样式与工具
# ---------------------------------------------------------------------------
func _c_ink() -> Color:
	return Color("#F2EAD8") if _night_mode else ThemePalette.INK


func _c_soft() -> Color:
	return Color("#C5D2DF") if _night_mode else ThemePalette.INK_SOFT


func _c_muted() -> Color:
	return Color("#8FA3B8") if _night_mode else ThemePalette.INK_MIST


func _c_crimson() -> Color:
	return ThemePalette.NIGHT_LANTERN if _night_mode else ThemePalette.CRIMSON_DEEP


func _c_surface() -> Color:
	return Color(0.071, 0.110, 0.165, 0.82) if _night_mode else Color(0.969, 0.945, 0.894, 0.72)


func _c_border() -> Color:
	return Color(1.0, 0.72, 0.30, 0.32) if _night_mode else Color(0.10, 0.125, 0.15, 0.24)


func _s(value: float) -> float:
	return value * (1.55 if _portrait else 1.0)


func _fs(value: int) -> int:
	return int(round(float(value) * (1.55 if _portrait else 1.0)))


func _entry_style(hover: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	if hover:
		style.bg_color = Color(1.0, 0.97, 0.91, 0.46) if not _night_mode else Color(0.16, 0.24, 0.34, 0.62)
	style.border_color = _c_border()
	style.set_border_width_all(0)
	style.set_corner_radius_all(4)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _pill_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.973, 0.953, 0.910, 0.94) if not _night_mode else Color(0.071, 0.110, 0.165, 0.92)
	style.border_color = _c_border()
	style.set_border_width_all(1)
	style.set_corner_radius_all(999)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style


func _modal_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.961, 0.933, 0.871, 0.98) if not _night_mode else Color(0.063, 0.094, 0.145, 0.98)
	style.border_color = Color(0.10, 0.125, 0.15, 0.58) if not _night_mode else Color(1.0, 0.72, 0.30, 0.40)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.shadow_color = Color(0.02, 0.03, 0.04, 0.30)
	style.shadow_size = 12
	style.shadow_offset = Vector2(2.0, 6.0)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _chapter_style(hover: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.973, 0.953, 0.914, 0.72) if not _night_mode else Color(0.086, 0.130, 0.192, 0.72)
	if hover:
		style.bg_color = Color(1.0, 0.98, 0.94, 0.94) if not _night_mode else Color(0.118, 0.176, 0.250, 0.94)
	style.border_color = Color(0.10, 0.125, 0.15, 0.30) if not _night_mode else Color(1.0, 0.72, 0.30, 0.26)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _note_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.945, 0.925, 0.875, 0.54) if not _night_mode else Color(0.086, 0.130, 0.192, 0.60)
	style.border_color = _c_border()
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 7.0
	style.content_margin_bottom = 7.0
	return style


func _seal_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = ThemePalette.CRIMSON_DEEP if not _night_mode else ThemePalette.CRIMSON
	style.border_color = ThemePalette.CRIMSON if not _night_mode else ThemePalette.NIGHT_LANTERN
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	return style


func _code_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.965, 0.945, 0.910, 0.70) if not _night_mode else Color(0.039, 0.067, 0.106, 0.80)
	style.border_color = _c_border()
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


func _tag(text: String, color: Color) -> Label:
	var label := _label(text, _fs(9), color, false, true)
	label.add_theme_color_override("font_outline_color", _c_surface())
	label.add_theme_constant_override("outline_size", 2)
	return label


func _seal_tag(text: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = ThemePalette.CRIMSON_DEEP
	style.border_color = ThemePalette.CRIMSON_LIGHT
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	panel.add_theme_stylebox_override("panel", style)
	panel.add_child(_label(text, _fs(8), ThemePalette.PAPER_LIGHT, true))
	return panel


func _body_text(text: String, size: int) -> Label:
	var label := _label(text, _fs(size), _c_soft(), false)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _modal_button(text: String, accent: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(0.0, _s(32.0))
	button.add_theme_font_override("font", ThemePalette.sans_font())
	button.add_theme_font_size_override("font_size", 18 if _portrait else 11)
	var bg := (ThemePalette.CRIMSON_DEEP if not _night_mode else ThemePalette.NIGHT_LANTERN) if accent else _c_surface()
	var fg := ThemePalette.PAPER_LIGHT if accent else _c_ink()
	button.add_theme_color_override("font_color", fg)
	button.add_theme_color_override("font_hover_color", fg)
	button.add_theme_color_override("font_pressed_color", fg)
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = _c_border()
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = _s(14.0)
	style.content_margin_right = _s(14.0)
	style.content_margin_top = _s(5.0)
	style.content_margin_bottom = _s(5.0)
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", style)
	button.add_theme_stylebox_override("pressed", style)
	return button


func _theme_text(entry: Dictionary) -> String:
	match str(entry.get("theme", "day")):
		"lantern_night":
			return "夜 · 中元"
		"dusk":
			return "暮 · 火矢"
		_:
			return "昼 · 宣纸"


func _label(
	text: String,
	size: int,
	color: Color,
	serif: bool = false,
	mono: bool = false
) -> Label:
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
