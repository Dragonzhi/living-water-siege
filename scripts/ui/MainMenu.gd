extends Control
## 独立国风卷轴主界面。
##
## 架构（对齐 game-ui-ux 规范）：
##   · SafeAreaMargin + 锚点/容器驱动，无绝对屏幕坐标；
##   · 主界面与 5 个弹窗用 screen_stack 管理，弹窗打开时下层焦点/鼠标递归禁用；
##   · 所有按钮可键盘/方向键导航，Focus 使用 2px 主题色描边，与 Hover 底衬区分；
##   · 昼/夜只由单一 theme_mode_changed 信号驱动，不重建沙盘、不做半程混色。

signal theme_mode_changed(night: bool)

const GAMEPLAY_SCENE := "res://scenes/GamePlay.tscn"

# 昼夜视觉 Token（对比度 >= 4.5:1）
const PAPER_DAY := Color("#EDE6D6")
const PAPER_NIGHT := Color("#101A28")
const INK_DAY := Color("#1A2026")
const INK_NIGHT := Color("#F4ECE0")
const SOFT_DAY := Color("#4B5560")
const SOFT_NIGHT := Color("#B8C6D6")
const ACCENT_DAY := Color("#8E241B")
const ACCENT_NIGHT := Color("#FFB84D")
const DIVIDER_DAY := Color(0.102, 0.125, 0.149, 0.14)
const DIVIDER_NIGHT := Color(0.957, 0.925, 0.878, 0.16)
const SURFACE_DAY := Color(0.957, 0.933, 0.882, 0.94)
const SURFACE_NIGHT := Color(0.071, 0.110, 0.165, 0.94)

const COLUMN_WIDTH := 332.0
const ENTRY_WIDTH := 264.0
const ENTRY_HEIGHT := 50.0
const TITLE_FONT := 54
const ENTRY_FONT := 17
const META_FONT := 12
const UTILITY_FONT := 12
const SUBTITLE_FONT := 13
## 竖屏逻辑画布固定 1280 宽，物理宽约 390px；1 物理像素 ≈ 3.282 逻辑像素。
const PORTRAIT_SCALE := 1280.0 / 390.0

const VOLUME_ON := preload("res://assets/icons/volume_on.svg")
const VOLUME_OFF := preload("res://assets/icons/volume_off.svg")
const THEME_DAY := preload("res://assets/icons/theme_day.svg")
const THEME_NIGHT := preload("res://assets/icons/theme_night.svg")

@onready var paper_post: XuanPaperPost = $PostFX/PaperPost

var _entries: Array[Dictionary] = []
var _selected: Dictionary = {}
var _fibers: Array[Vector4] = []

var _night_mode: bool = false
var _portrait: bool = false

var _sandbox: TitleSandbox = null
var _ui_layer: CanvasLayer = null
var _ui_root: Control = null
var _modal_layer: CanvasLayer = null
var _modal_root: Control = null

var _safe_margin: MarginContainer = null
var _stage: Control = null
var _gradient_rect: TextureRect = null
var _gradient_texture: GradientTexture2D = null

var _left_column: VBoxContainer = null
var _title_lockup: HBoxContainer = null
var _title_labels: Array[Label] = []
var _subtitle_labels: Array[Label] = []
var _entry_list: VBoxContainer = null
var _entry_buttons: Array[Button] = []
var _utility_row: HBoxContainer = null
var _quit_button: Button = null
var _footer_label: Label = null
var _status_label: Label = null

## 竖屏「方案 B · 居中题额」专属结构。
var _portrait_header: VBoxContainer = null
var _portrait_actions: VBoxContainer = null
var _portrait_secondary_row: HBoxContainer = null
var _portrait_seal: Control = null

var _top_row: HBoxContainer = null
var _theme_button: Button = null
var _mute_button: Button = null

var _modals: Dictionary = {}
var _screen_stack: Array[Control] = []
var _return_focus: Control = null
var _modal_tween: Tween = null
var _modal_opened_msec: int = 0
var _focus_widgets: Dictionary = {}
var _pending_focus_id: String = "entry_0"

var _chapter_grid: GridContainer = null
var _workshop_text: TextEdit = null
var _workshop_status: Label = null
var _workshop_source: String = ""
var _key_hint_buttons: Array[Button] = []
var _lore_tabs: Array[Button] = []
var _lore_badge: Label = null
var _lore_era: Label = null
var _lore_title: Label = null
var _lore_text: Label = null
var _lore_items: Array[Dictionary] = []
var _lore_index: int = 0


# ---------------------------------------------------------------------------
# 生命周期
# ---------------------------------------------------------------------------
func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	AudioManager.set_music_mood(&"menu")
	AudioManager.set_muffled(false)
	GameState.ensure_unlocks()
	_entries = LevelCatalog.story_levels()
	_portrait = size.y > size.x * 1.05
	_night_mode = bool(GameState.settings.get("title_night", false))
	_selected = _next_level_entry()
	if _selected.is_empty() and not _entries.is_empty():
		_selected = _entries[0].duplicate(true)
	_build_paper()
	_build_sandbox()
	_build_layers()
	_build_ui()
	_build_modals()
	_apply_layout()
	_apply_safe_area()
	paper_post.set_night_mix(1.0 if _night_mode else 0.0)
	theme_mode_changed.connect(_on_theme_mode_changed)
	resized.connect(_on_resized)
	get_viewport().size_changed.connect(_apply_safe_area)
	call_deferred("_apply_layout")
	call_deferred("_sandbox_layout")
	call_deferred("_focus_by_id", "entry_0")


func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	# Web 首次手势即解锁音频：不要求玩家必须先点到某个按钮，
	# 空白处轻触也应让 BGM / 流水环境音从可听状态淡入。
	if not AudioManager.is_unlocked():
		if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
			AudioManager.unlock()
		elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			AudioManager.unlock()
		elif event is InputEventKey and (event as InputEventKey).pressed:
			AudioManager.unlock()
	if event.is_action_pressed("ui_cancel"):
		if _screen_stack.size() > 1:
			_close_modal()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# 主题 Token
# ---------------------------------------------------------------------------
func _paper_color() -> Color:
	return PAPER_NIGHT if _night_mode else PAPER_DAY


func _ink_color() -> Color:
	return INK_NIGHT if _night_mode else INK_DAY


func _soft_color() -> Color:
	return SOFT_NIGHT if _night_mode else SOFT_DAY


func _accent_color() -> Color:
	return ACCENT_NIGHT if _night_mode else ACCENT_DAY


func _divider_color() -> Color:
	return DIVIDER_NIGHT if _night_mode else DIVIDER_DAY


func _surface_color() -> Color:
	return SURFACE_NIGHT if _night_mode else SURFACE_DAY


func _cinnabar() -> Color:
	return ThemePalette.CRIMSON if not _night_mode else Color("#DF4B3B")


func _cinnabar_deep() -> Color:
	return ThemePalette.CRIMSON_DEEP if not _night_mode else Color("#B63325")


# ---------------------------------------------------------------------------
# 背景宣纸
# ---------------------------------------------------------------------------
func _draw() -> void:
	var world := Rect2(Vector2.ZERO, size)
	draw_rect(world, _paper_color())
	var fiber_base := _ink_color()
	for fiber in _fibers:
		var start := Vector2(fiber.x, fiber.y)
		var direction := Vector2(cos(fiber.w), sin(fiber.w))
		var fiber_color := Color(fiber_base.r, fiber_base.g, fiber_base.b, 0.030 if _night_mode else 0.040)
		draw_line(start, start + direction * fiber.z, fiber_color, 1.0, true)
	_draw_ink_wash()


func _draw_ink_wash() -> void:
	var color := ThemePalette.INK if not _night_mode else Color("#B8C6D6")
	color.a = 0.018 if not _night_mode else 0.020
	draw_circle(Vector2(1040.0, 640.0), 300.0, color)
	draw_circle(Vector2(160.0, 96.0), 260.0, color)
	draw_circle(Vector2(1120.0, 120.0), 210.0, color)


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
	var sandbox := TitleSandbox.new()
	sandbox.name = "TitleSandbox"
	sandbox.initial_night = _night_mode
	add_child(sandbox)
	_sandbox = sandbox
	_sandbox.set_night(_night_mode)


func _build_layers() -> void:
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
# 主 UI：SafeAreaMargin → Stage → 左栏 / 右上工具区
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	if _screen_stack.size() > 1:
		_close_modal()
	_clear_ui()
	if not _portrait:
		_build_left_mask()
	_safe_margin = MarginContainer.new()
	_safe_margin.name = "SafeAreaMargin"
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_safe_margin)
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_margin.add_child(_stage)
	_build_top_right()
	_build_left_column()
	_screen_stack.clear()
	_screen_stack.append(_stage)
	_wire_focus_neighbors()


func _clear_ui() -> void:
	_left_column = null
	_title_lockup = null
	_title_labels.clear()
	_subtitle_labels.clear()
	_entry_list = null
	_entry_buttons.clear()
	_utility_row = null
	_quit_button = null
	_footer_label = null
	_status_label = null
	_top_row = null
	_theme_button = null
	_mute_button = null
	_portrait_header = null
	_portrait_actions = null
	_portrait_secondary_row = null
	_portrait_seal = null
	_focus_widgets.clear()
	_safe_margin = null
	_stage = null
	_gradient_rect = null
	_gradient_texture = null
	_screen_stack.clear()
	if _ui_root == null:
		return
	for child in _ui_root.get_children():
		_ui_root.remove_child(child)
		child.queue_free()


func _build_left_mask() -> void:
	## 全高单向渐变：左 0% 为主题纸色，34% 处完全透明。
	## 让西侧河道与宋画水纹自然隐入留白，而不是在屏幕中间被硬截断。
	_gradient_texture = GradientTexture2D.new()
	_gradient_texture.width = 512
	_gradient_texture.height = 8
	_gradient_texture.fill = GradientTexture2D.FILL_LINEAR
	_gradient_texture.fill_from = Vector2(0.0, 0.5)
	_gradient_texture.fill_to = Vector2(1.0, 0.5)
	var gradient := Gradient.new()
	gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	var base := _paper_color()
	# 0–75% 保持近乎纯纸色，保证竖排标题与三个入口始终落在干净留白上；
	# 75–100% 平滑归于透明，让西河在 34% 屏宽处完全隐入纸面。
	gradient.colors = PackedColorArray([
		base,
		Color(base.r, base.g, base.b, 0.92),
		Color(base.r, base.g, base.b, 0.0),
	])
	gradient.offsets = PackedFloat32Array([0.0, 0.75, 1.0])
	_gradient_texture.gradient = gradient
	_gradient_rect = TextureRect.new()
	_gradient_rect.name = "LeftPaperMask"
	_gradient_rect.texture = _gradient_texture
	_gradient_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_gradient_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_gradient_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gradient_rect.anchor_left = 0.0
	# 横屏 0–34% 遮住西河；竖屏地图居中，遮罩收窄到 22%，避免盖住城体左岸。
	_gradient_rect.anchor_right = 0.34 if not _portrait else 0.22
	_gradient_rect.anchor_top = 0.0
	_gradient_rect.anchor_bottom = 1.0
	_gradient_rect.offset_left = 0.0
	_gradient_rect.offset_right = 0.0
	_gradient_rect.offset_top = 0.0
	_gradient_rect.offset_bottom = 0.0
	_ui_root.add_child(_gradient_rect)


func _build_top_right() -> void:
	_top_row = HBoxContainer.new()
	_top_row.name = "TopRight"
	_top_row.alignment = BoxContainer.ALIGNMENT_END
	_top_row.add_theme_constant_override("separation", 10)
	_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_row.anchor_left = 1.0
	_top_row.anchor_right = 1.0
	_top_row.anchor_top = 0.0
	_top_row.anchor_bottom = 0.0
	_top_row.offset_left = -330.0 if not _portrait else -470.0
	_top_row.offset_right = -4.0
	_top_row.offset_top = 4.0
	_top_row.offset_bottom = 48.0 if not _portrait else 72.0
	_stage.add_child(_top_row)

	_theme_button = Button.new()
	_theme_button.name = "ThemeToggle"
	_theme_button.focus_mode = Control.FOCUS_ALL
	_theme_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_theme_button.custom_minimum_size = Vector2(38.0, 38.0) if not _portrait else Vector2(56.0, 56.0)
	_theme_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_theme_button.expand_icon = true
	_theme_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_theme_button.add_theme_constant_override("icon_max_width", 19 if not _portrait else 30)
	_theme_button.add_theme_stylebox_override("normal", _theme_toggle_style(false))
	_theme_button.add_theme_stylebox_override("hover", _theme_toggle_style(true))
	_theme_button.add_theme_stylebox_override("pressed", _theme_toggle_style(true))
	_theme_button.add_theme_stylebox_override(
		"focus",
		_focus_style(999.0, 2.0, _ink_color() if _night_mode else _accent_color())
	)
	_theme_button.set_meta("focus_id", "theme_toggle")
	_theme_button.pressed.connect(_on_theme_toggle_pressed)
	_top_row.add_child(_theme_button)
	_focus_widgets["theme_toggle"] = _theme_button
	_refresh_theme_button()

	_mute_button = Button.new()
	_mute_button.name = "MuteButton"
	_mute_button.focus_mode = Control.FOCUS_ALL
	_mute_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_mute_button.custom_minimum_size = Vector2(38.0, 38.0) if not _portrait else Vector2(56.0, 56.0)
	_mute_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mute_button.expand_icon = true
	_mute_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mute_button.add_theme_constant_override("icon_max_width", 19 if not _portrait else 30)
	_mute_button.tooltip_text = "开关声音"
	_mute_button.add_theme_stylebox_override("normal", _round_style(false))
	_mute_button.add_theme_stylebox_override("hover", _round_style(true))
	_mute_button.add_theme_stylebox_override("pressed", _round_style(true))
	_mute_button.add_theme_stylebox_override("focus", _focus_style(999.0, 2.0))
	_mute_button.set_meta("focus_id", "mute")
	_mute_button.pressed.connect(_on_toggle_mute)
	_top_row.add_child(_mute_button)
	_focus_widgets["mute"] = _mute_button
	_refresh_mute_button()


func _build_portrait_column() -> void:
	## 方案 B：上部居中题额，中部留给沙盘，下部拇指选单；不再保留左栏与渐隐遮罩。
	_left_column = VBoxContainer.new()
	_left_column.name = "PortraitColumn"
	_left_column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_left_column.add_theme_constant_override("separation", 0)
	_left_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_left_column)

	_portrait_header = VBoxContainer.new()
	_portrait_header.name = "PortraitHeader"
	_portrait_header.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait_header.add_theme_constant_override("separation", int(round(_s(7.0))))
	_portrait_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(_portrait_header)

	var title_row := HBoxContainer.new()
	title_row.name = "PortraitTitleRow"
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", int(round(_s(10.0))))
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_header.add_child(title_row)

	var title_group := HBoxContainer.new()
	title_group.alignment = BoxContainer.ALIGNMENT_CENTER
	title_group.add_theme_constant_override("separation", int(round(_s(13.0))))
	title_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_group)
	for char in ["活", "水", "围", "城"]:
		var glyph := _label(char, int(round(_s(32.0))), _ink_color(), true)
		glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if not _night_mode:
			glyph.add_theme_color_override("font_shadow_color", Color(0.06, 0.09, 0.12, 0.12))
			glyph.add_theme_constant_override("shadow_offset_x", 2)
			glyph.add_theme_constant_override("shadow_offset_y", 3)
		_title_labels.append(glyph)
		title_group.add_child(glyph)

	_portrait_seal = _build_seal()
	title_row.add_child(_portrait_seal)

	var subtitle := _label("温州永昌堡 · 水网守望策略", int(round(_s(11.5))), _soft_color(), false)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle_labels.append(subtitle)
	_portrait_header.add_child(subtitle)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(spacer)

	var actions_center := CenterContainer.new()
	actions_center.name = "PortraitActionsCenter"
	actions_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(actions_center)

	_portrait_actions = VBoxContainer.new()
	_portrait_actions.name = "PortraitActions"
	_portrait_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait_actions.add_theme_constant_override("separation", int(round(_s(10.0))))
	_portrait_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions_center.add_child(_portrait_actions)

	var primary := _make_portrait_action("开始守望", true, _on_start_pressed, 0)
	_portrait_actions.add_child(primary)

	_portrait_secondary_row = HBoxContainer.new()
	_portrait_secondary_row.name = "PortraitSecondary"
	_portrait_secondary_row.add_theme_constant_override("separation", int(round(_s(10.0))))
	_portrait_secondary_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_actions.add_child(_portrait_secondary_row)
	var chapters := _make_portrait_action("选择章节", false, _on_chapter_pressed, 1)
	chapters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_secondary_row.add_child(chapters)
	var endless := _make_portrait_action("无尽守望", false, _on_endless_pressed, 2)
	endless.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_secondary_row.add_child(endless)

	var quiet_spacer := Control.new()
	quiet_spacer.custom_minimum_size = Vector2(0.0, _s(4.0))
	quiet_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_actions.add_child(quiet_spacer)
	_utility_row = HBoxContainer.new()
	_utility_row.name = "PortraitQuietLinks"
	_utility_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_utility_row.add_theme_constant_override("separation", int(round(_s(4.0))))
	_utility_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_actions.add_child(_utility_row)
	_add_utility_button("键位与规则", _on_keys_pressed, "util_keys")
	_add_portrait_quiet_dot()
	_add_utility_button("无尽规则", _on_endless_preview_pressed, "util_endless")
	_add_portrait_quiet_dot()
	_add_utility_button("风物志", _on_lore_pressed, "util_lore")

	_footer_label = _label(_game_version_caption(), int(round(_s(10.0))), _soft_color(), false)
	_footer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer_label.modulate = Color(1.0, 1.0, 1.0, 0.72)
	_footer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_actions.add_child(_footer_label)

	_status_label = _label("", int(round(_s(10.0))), _accent_color(), false)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.visible = false
	_portrait_actions.add_child(_status_label)


func _make_portrait_action(
	text: String,
	primary: bool,
	callback: Callable,
	index: int
) -> Button:
	var button := Button.new()
	button.name = "PortraitAction%d" % index
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", ThemePalette.serif_font())
	button.add_theme_font_size_override("font_size", int(round(_s(16.5 if primary else 14.0))))
	button.add_theme_color_override("font_color", ThemePalette.PAPER_LIGHT if primary else _ink_color())
	button.add_theme_color_override("font_hover_color", Color("#FFF4D8") if primary else _accent_color())
	button.add_theme_color_override("font_pressed_color", ThemePalette.PAPER_LIGHT if primary else _accent_color())
	button.add_theme_color_override("font_focus_color", ThemePalette.PAPER_LIGHT if primary else _accent_color())
	button.add_theme_stylebox_override("normal", _portrait_action_style(primary, false, false))
	button.add_theme_stylebox_override("hover", _portrait_action_style(primary, true, false))
	button.add_theme_stylebox_override("pressed", _portrait_action_style(primary, true, true))
	button.add_theme_stylebox_override(
		"focus",
		_focus_style(2.0, 2.0, ThemePalette.PAPER_LIGHT if primary else _accent_color())
	)
	button.custom_minimum_size = Vector2(0.0, _s(48.0))
	button.pressed.connect(callback)
	button.set_meta("focus_id", "entry_%d" % index)
	button.set_meta("portrait_primary", primary)
	if primary:
		# 朱砂实心主钮内嵌 1px 暖白细框，与横屏三级按钮语义保持一致。
		var inner := Panel.new()
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = _s(3.0)
		inner.offset_top = _s(3.0)
		inner.offset_right = -_s(3.0)
		inner.offset_bottom = -_s(3.0)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var inner_style := StyleBoxFlat.new()
		inner_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		inner_style.border_color = Color(0.98, 0.96, 0.92, 0.40)
		inner_style.set_border_width_all(1)
		inner.add_theme_stylebox_override("panel", inner_style)
		button.add_child(inner)
	_entry_buttons.append(button)
	_focus_widgets["entry_%d" % index] = button
	return button


func _portrait_action_style(primary: bool, hover: bool, pressed: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	if primary:
		style.bg_color = _cinnabar_deep() if not hover else _cinnabar()
		if pressed:
			style.bg_color = _cinnabar_deep().darkened(0.12)
		style.border_color = _cinnabar()
	else:
		style.bg_color = _surface_color() if not hover else UiDesign.vermilion_soft(_night_mode)
		style.border_color = UiDesign.hairline_strong(_night_mode) if not hover else _cinnabar()
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _add_portrait_quiet_dot() -> void:
	var dot := _label("·", int(round(_s(11.5))), UiDesign.muted(_night_mode), false)
	dot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dot.modulate = Color(1.0, 1.0, 1.0, 0.55)
	_utility_row.add_child(dot)


func _build_left_column() -> void:
	if _portrait:
		_build_portrait_column()
		return
	_left_column = VBoxContainer.new()
	_left_column.name = "LeftScroll"
	_left_column.anchor_left = 0.0
	_left_column.anchor_right = 0.0
	_left_column.anchor_top = 0.0
	_left_column.anchor_bottom = 1.0
	_left_column.offset_left = 48.0
	_left_column.offset_right = 48.0 + COLUMN_WIDTH
	_left_column.offset_top = 38.0
	_left_column.offset_bottom = -30.0
	_left_column.add_theme_constant_override("separation", 0)
	_left_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_left_column)

	_title_lockup = _build_title_lockup()
	_left_column.add_child(_title_lockup)
	_left_column.add_child(_spacer(26.0 if not _portrait else 40.0))

	_entry_list = VBoxContainer.new()
	_entry_list.name = "EntryList"
	_entry_list.add_theme_constant_override("separation", 0)
	_entry_list.custom_minimum_size = Vector2(ENTRY_WIDTH, 0.0)
	_entry_list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_entry_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(_entry_list)

	var texts: Array[String] = ["开始守望", "选择章节", "无尽守望"]
	var sub_texts: Array[String] = ["启程", "六章", "潮汐"]
	var callbacks: Array[Callable] = [
		_on_start_pressed,
		_on_chapter_pressed,
		_on_endless_pressed,
	]
	for i in range(texts.size()):
		var divider := ColorRect.new()
		divider.name = "EntryDivider%d" % i
		divider.color = UiDesign.hairline(_night_mode)
		divider.custom_minimum_size = Vector2(0.0, 1.0)
		divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_entry_list.add_child(divider)
		var button := _make_entry_button(i, texts[i], sub_texts[i], callbacks[i])
		_entry_list.add_child(button)
	var tail_rule := ColorRect.new()
	tail_rule.name = "EntryDividerTail"
	tail_rule.color = UiDesign.hairline(_night_mode)
	tail_rule.custom_minimum_size = Vector2(0.0, 1.0)
	tail_rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tail_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_entry_list.add_child(tail_rule)

	var spacer := _spacer(0.0)
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_column.add_child(spacer)

	_utility_row = HBoxContainer.new()
	_utility_row.name = "UtilityRow"
	_utility_row.add_theme_constant_override("separation", 8)
	_utility_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_column.add_child(_utility_row)
	_add_utility_button("键位与规则", _on_keys_pressed, "util_keys")
	_add_utility_separator()
	_add_utility_button("无尽规则", _on_endless_preview_pressed, "util_endless")
	_add_utility_separator()
	_add_utility_button("风物志", _on_lore_pressed, "util_lore")

	# 赛事合规：桌面端把退出入口并入同一条底栏；Web 端不创建该按钮。
	if not OS.has_feature("web"):
		_add_utility_separator()
		_quit_button = _make_utility_button("退出游戏", _on_quit_pressed, "quit_game")
		_quit_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_quit_button.tooltip_text = "保存进度并退出到桌面"
		_utility_row.add_child(_quit_button)
		_focus_widgets["quit_game"] = _quit_button

	_status_label = _label("", META_FONT, _accent_color(), false)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.visible = false
	_left_column.add_child(_status_label)

	_left_column.add_child(_spacer(7.0))
	_footer_label = _label(
		_game_version_caption(),
		META_FONT if not _portrait else 28,
		_soft_color(),
		false
	)
	_footer_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer_label.modulate = Color(1.0, 1.0, 1.0, 0.72)
	_left_column.add_child(_footer_label)


func _game_version_caption() -> String:
	## 版本号单一源：project.godot 的 application/config/version。
	## 1.0.0-rc.1 -> v1.0.0 RC-1；正式版 1.0.0 -> v1.0.0。
	var raw := str(ProjectSettings.get_setting(
		"application/config/version", "0.0.0-dev"
	)).strip_edges()
	if raw.is_empty():
		raw = "0.0.0-dev"
	return "v%s" % raw.replace("-rc.", " RC-")


func _build_title_lockup() -> HBoxContainer:
	var group := HBoxContainer.new()
	group.name = "TitleLockup"
	group.add_theme_constant_override("separation", 16.0 if not _portrait else 28.0)
	group.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var title := VBoxContainer.new()
	title.add_theme_constant_override("separation", -8 if not _portrait else -18)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	group.add_child(title)
	for char in ["活", "水", "围", "城"]:
		var label := _label(char, TITLE_FONT, _ink_color(), true)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		if not _night_mode:
			label.add_theme_color_override("font_shadow_color", Color(0.06, 0.09, 0.12, 0.12))
			label.add_theme_constant_override("shadow_offset_x", 2)
			label.add_theme_constant_override("shadow_offset_y", 3)
		_title_labels.append(label)
		title.add_child(label)

	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 12.0 if not _portrait else 20.0)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	side.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	group.add_child(side)
	side.add_child(_build_seal())

	var subtitle_line := HBoxContainer.new()
	subtitle_line.add_theme_constant_override("separation", 8.0 if not _portrait else 14.0)
	subtitle_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_line.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	side.add_child(subtitle_line)
	var rule := ColorRect.new()
	rule.color = _divider_color()
	rule.custom_minimum_size = Vector2(1.0, 0.0)
	rule.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_line.add_child(rule)
	var subtitle := VBoxContainer.new()
	subtitle.add_theme_constant_override("separation", 0)
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_line.add_child(subtitle)
	for char in "温州永昌堡 · 水网守望策略":
		if char == " ":
			continue
		var line := _label(char, SUBTITLE_FONT if not _portrait else 28, _soft_color(), false)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_subtitle_labels.append(line)
		subtitle.add_child(line)
	return group


func _build_seal() -> Control:
	## 严格正方形朱砂印：CenterContainer 包住 2×2 等宽字格，
	## 每个字格自身也是正方形，因此双行四字在任意主题下都绝对居中。
	var seal_size := 52.0 if not _portrait else _s(32.0)
	var seal := PanelContainer.new()
	seal.name = "CinnabarSeal"
	seal.custom_minimum_size = Vector2(seal_size, seal_size)
	seal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	seal.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if not _portrait else Control.SIZE_SHRINK_CENTER
	seal.pivot_offset = Vector2(seal_size, seal_size) * 0.5
	seal.rotation = -0.035
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	# 深朱砂底 + 暖宣白字：印章文字也保持 4.5:1 以上对比。
	style.bg_color = _cinnabar_deep()
	style.border_color = _cinnabar()
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.content_margin_left = 3.0
	style.content_margin_right = 3.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	seal.add_theme_stylebox_override("panel", style)

	var frame_margin := MarginContainer.new()
	frame_margin.add_theme_constant_override("margin_left", 4)
	frame_margin.add_theme_constant_override("margin_right", 4)
	frame_margin.add_theme_constant_override("margin_top", 4)
	frame_margin.add_theme_constant_override("margin_bottom", 4)
	frame_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.add_child(frame_margin)
	var frame := Panel.new()
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	frame_style.border_color = Color(1.0, 0.976, 0.953, 0.38)
	frame_style.set_border_width_all(1)
	frame_style.set_corner_radius_all(0)
	frame.add_theme_stylebox_override("panel", frame_style)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame_margin.add_child(frame)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.add_child(center)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 0)
	grid.add_theme_constant_override("v_separation", 0)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(grid)
	var cell := (seal_size - 6.0) * 0.5
	for char in ["望", "田", "退", "敌"]:
		var label := _label(char, 14 if not _portrait else int(round(_s(12.0))), ThemePalette.PAPER_LIGHT, true)
		label.custom_minimum_size = Vector2(cell, cell)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_constant_override("line_spacing", 0)
		grid.add_child(label)
	return seal


func _make_entry_button(index: int, text: String, sub_text: String, callback: Callable) -> Button:
	var primary := index == 0
	var button := Button.new()
	button.name = "Entry%d" % index
	button.custom_minimum_size = Vector2(ENTRY_WIDTH, ENTRY_HEIGHT if not _portrait else 88.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _entry_style(false, primary))
	button.add_theme_stylebox_override("hover", _entry_style(true, primary))
	button.add_theme_stylebox_override("pressed", _entry_style(true, primary))
	# 键盘焦点由左侧朱砂竖标与淡底晕表达，不再额外套矩形红框。
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.pressed.connect(callback)
	button.mouse_entered.connect(_on_entry_hover.bind(button, true))
	button.mouse_exited.connect(_on_entry_hover.bind(button, false))
	button.focus_entered.connect(_on_entry_focus.bind(button, true))
	button.focus_exited.connect(_on_entry_focus.bind(button, false))
	button.set_meta("primary", primary)
	button.set_meta("hover", false)
	button.set_meta("focus", false)
	button.set_meta("focus_id", "entry_%d" % index)

	var content := HBoxContainer.new()
	content.anchor_right = 1.0
	content.anchor_bottom = 1.0
	content.offset_left = 16.0 if not _portrait else 24.0
	content.offset_right = -12.0
	content.offset_top = 0.0
	content.offset_bottom = 0.0
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.set_meta("base_left", 16.0 if not _portrait else 24.0)
	button.add_child(content)

	var accent := ColorRect.new()
	accent.name = "AccentBar"
	accent.anchor_top = 0.5
	accent.anchor_bottom = 0.5
	accent.offset_left = 0.0
	accent.offset_right = 2.0
	accent.offset_top = -12.0
	accent.offset_bottom = 12.0
	accent.color = _cinnabar()
	accent.modulate.a = 0.34 if primary else 0.0
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(accent)
	button.set_meta("accent", accent)

	var label := _label(text, ENTRY_FONT if not _portrait else 34, _ink_color(), true)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	content.add_child(label)
	button.set_meta("entry_label", label)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(14.0, 0.0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(gap)
	var number := _label("%02d" % (index + 1), META_FONT if not _portrait else 26, _soft_color(), false, true)
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	content.add_child(number)
	button.set_meta("entry_index_label", number)
	var tail := Control.new()
	tail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(tail)
	var sub_label := _label(sub_text, 11 if not _portrait else 20, _soft_color(), false)
	sub_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	content.add_child(sub_label)
	button.set_meta("entry_sub_label", sub_label)

	_entry_buttons.append(button)
	_focus_widgets["entry_%d" % index] = button
	return button


func _on_entry_hover(button: Button, entered: bool) -> void:
	if button == null or not is_instance_valid(button):
		return
	button.set_meta("hover", entered)
	_set_entry_active(button, entered or bool(button.get_meta("focus", false)))


func _on_entry_focus(button: Button, entered: bool) -> void:
	if button == null or not is_instance_valid(button):
		return
	button.set_meta("focus", entered)
	_set_entry_active(button, entered or bool(button.get_meta("hover", false)))


func _set_entry_active(button: Button, active: bool) -> void:
	var content: Control = null
	for child in button.get_children():
		if child is HBoxContainer:
			content = child as Control
			break
	if content == null:
		return
	var accent := button.get_meta("accent", null) as ColorRect
	var index_label := button.get_meta("entry_index_label", null) as Label
	var base_left: float = float(content.get_meta("base_left", 16.0))
	var primary: bool = bool(button.get_meta("primary", false))
	var tween := button.create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.tween_property(content, "offset_left", base_left + (6.0 if active else 0.0), 0.16)
	if accent != null:
		var target := 1.0 if active else (0.34 if primary else 0.0)
		tween.parallel().tween_property(accent, "modulate:a", target, 0.16)
	var sub_label := button.get_meta("entry_sub_label", null) as Label
	if index_label != null:
		index_label.add_theme_color_override("font_color", _accent_color() if active else _soft_color())
	if sub_label != null:
		sub_label.add_theme_color_override("font_color", _accent_color() if active else _soft_color())


func _make_utility_button(text: String, callback: Callable, focus_id: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", ThemePalette.serif_font())
	button.add_theme_font_size_override("font_size", UTILITY_FONT if not _portrait else int(round(_s(11.5))))
	button.add_theme_color_override("font_color", _soft_color())
	button.add_theme_color_override("font_hover_color", _accent_color())
	button.add_theme_color_override("font_focus_color", _accent_color())
	button.add_theme_stylebox_override("normal", _flat_button_style(false))
	button.add_theme_stylebox_override("hover", _flat_button_style(true))
	button.add_theme_stylebox_override("pressed", _flat_button_style(true))
	button.add_theme_stylebox_override("focus", _focus_style(4.0, 1.5))
	button.pressed.connect(callback)
	button.set_meta("focus_id", focus_id)
	return button


func _add_utility_button(text: String, callback: Callable, focus_id: String) -> void:
	var button := _make_utility_button(text, callback, focus_id)
	_utility_row.add_child(button)
	_focus_widgets[focus_id] = button


func _on_quit_pressed() -> void:
	GameState.save_profile()
	get_tree().quit()


func _add_utility_separator() -> void:
	var dot := _label("·", UTILITY_FONT, _soft_color(), false)
	dot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dot.modulate = Color(1.0, 1.0, 1.0, 0.54)
	_utility_row.add_child(dot)


func _refresh_theme_button() -> void:
	if _theme_button == null:
		return
	_theme_button.icon = THEME_NIGHT if _night_mode else THEME_DAY
	_theme_button.tooltip_text = "切换：昼 · 宣纸" if _night_mode else "切换：夜 · 中元"
	# 昼为深墨太阳，夜为琉璃暖金弯月；悬停只强化描边，不改变图标语义色。
	var icon_color := ACCENT_NIGHT if _night_mode else _ink_color()
	_theme_button.add_theme_color_override("icon_normal_color", icon_color)
	_theme_button.add_theme_color_override("icon_hover_color", icon_color)
	_theme_button.add_theme_color_override("icon_pressed_color", icon_color)
	_theme_button.add_theme_color_override("icon_focus_color", icon_color)


func _theme_toggle_style(hover: bool) -> StyleBoxFlat:
	return UiDesign.round_button_style(_night_mode, hover)


func _on_theme_toggle_pressed() -> void:
	_on_theme_pressed(not _night_mode)


func _refresh_mute_button() -> void:
	if _mute_button == null:
		return
	var muted := AudioManager.is_muted()
	_mute_button.icon = VOLUME_OFF if muted else VOLUME_ON
	_mute_button.modulate = Color(1.0, 1.0, 1.0, 0.62 if muted else 1.0)
	_mute_button.add_theme_color_override("icon_normal_color", _soft_color() if muted else _ink_color())
	_mute_button.add_theme_color_override("icon_hover_color", _accent_color())
	_mute_button.add_theme_color_override("icon_pressed_color", _accent_color())
	_mute_button.add_theme_color_override("icon_focus_color", _accent_color())
	_mute_button.tooltip_text = "恢复声音" if muted else "关闭声音"


func _wire_portrait_focus() -> void:
	if _entry_buttons.size() < 3:
		return
	var primary := _entry_buttons[0]
	var chapters := _entry_buttons[1]
	var endless := _entry_buttons[2]
	primary.focus_neighbor_bottom = chapters.get_path()
	chapters.focus_neighbor_top = primary.get_path()
	chapters.focus_neighbor_bottom = endless.get_path()
	endless.focus_neighbor_top = primary.get_path()
	chapters.focus_neighbor_left = endless.get_path()
	chapters.focus_neighbor_right = endless.get_path()
	endless.focus_neighbor_left = chapters.get_path()
	endless.focus_neighbor_right = chapters.get_path()
	var utils: Array[Button] = []
	if _utility_row != null:
		for child in _utility_row.get_children():
			if child is Button:
				utils.append(child as Button)
	for i in range(utils.size()):
		utils[i].focus_neighbor_left = utils[(i - 1 + utils.size()) % utils.size()].get_path()
		utils[i].focus_neighbor_right = utils[(i + 1) % utils.size()].get_path()
		utils[i].focus_neighbor_top = endless.get_path()
		utils[i].focus_neighbor_bottom = primary.get_path()
	if not utils.is_empty():
		chapters.focus_neighbor_bottom = utils[0].get_path()
		endless.focus_neighbor_bottom = utils[0].get_path()
	if _theme_button != null:
		primary.focus_neighbor_top = _theme_button.get_path()
		_theme_button.focus_neighbor_bottom = primary.get_path()
		_theme_button.focus_neighbor_left = _mute_button.get_path() if _mute_button != null else NodePath()
		_theme_button.focus_neighbor_right = _mute_button.get_path() if _mute_button != null else NodePath()
	if _mute_button != null:
		_mute_button.focus_neighbor_bottom = primary.get_path()
		_mute_button.focus_neighbor_left = _theme_button.get_path() if _theme_button != null else NodePath()
		_mute_button.focus_neighbor_right = _theme_button.get_path() if _theme_button != null else NodePath()


func _wire_focus_neighbors() -> void:
	if _portrait:
		_wire_portrait_focus()
		return
	var count := _entry_buttons.size()
	for i in range(count):
		var button := _entry_buttons[i]
		if i > 0:
			button.focus_neighbor_top = _entry_buttons[i - 1].get_path()
		if i < count - 1:
			button.focus_neighbor_bottom = _entry_buttons[i + 1].get_path()
	if not _entry_buttons.is_empty():
		var first_entry := _entry_buttons[0]
		var last_entry := _entry_buttons[count - 1]
		if _theme_button != null:
			# 第一项向上进入右上工具区，避免键盘用户被困在三个入口内。
			first_entry.focus_neighbor_top = _theme_button.get_path()
		if _utility_row != null:
			var first_util := _utility_row.get_child(0) as Control
			if first_util != null:
				last_entry.focus_neighbor_bottom = first_util.get_path()
	if _utility_row != null:
		var utils: Array[Control] = []
		for child in _utility_row.get_children():
			if child is Button:
				utils.append(child as Control)
		for i in range(utils.size()):
			utils[i].focus_neighbor_left = utils[(i - 1 + utils.size()) % utils.size()].get_path()
			utils[i].focus_neighbor_right = utils[(i + 1) % utils.size()].get_path()
			if not _entry_buttons.is_empty():
				utils[i].focus_neighbor_top = _entry_buttons[_entry_buttons.size() - 1].get_path()
				utils[i].focus_neighbor_bottom = _entry_buttons[0].get_path()
	if _theme_button != null and _mute_button != null:
		# 右上两键左右闭环，向下回到第一入口。
		_theme_button.focus_neighbor_left = _mute_button.get_path()
		_theme_button.focus_neighbor_right = _mute_button.get_path()
		_mute_button.focus_neighbor_left = _theme_button.get_path()
		_mute_button.focus_neighbor_right = _theme_button.get_path()
		if not _entry_buttons.is_empty():
			var first_entry := _entry_buttons[0]
			_theme_button.focus_neighbor_bottom = first_entry.get_path()
			_mute_button.focus_neighbor_bottom = first_entry.get_path()


# ---------------------------------------------------------------------------
# 主题切换
# ---------------------------------------------------------------------------
func _on_theme_pressed(night: bool) -> void:
	if _night_mode == night:
		return
	_night_mode = night
	GameState.settings["title_night"] = night
	GameState.save_profile()
	AudioManager.unlock()
	AudioManager.play_chime(true)
	# 唯一驱动：所有节点、后处理与沙盘都在这个信号里同步切换。
	theme_mode_changed.emit(night)


func _on_theme_mode_changed(night: bool) -> void:
	paper_post.set_night_mix(1.0 if night else 0.0)
	if _sandbox != null:
		_sandbox.set_night(night)
	if _screen_stack.size() > 1:
		_close_modal()
	_pending_focus_id = _focused_id()
	_build_ui()
	_build_modals()
	_apply_layout()
	_apply_safe_area()
	_focus_by_id(_pending_focus_id)
	queue_redraw()


func _focused_id() -> String:
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null and owner.has_meta("focus_id"):
		return String(owner.get_meta("focus_id"))
	return "entry_0"


func _focus_by_id(focus_id: String) -> void:
	var target := _focus_widgets.get(focus_id) as Control
	if target == null or not is_instance_valid(target):
		target = _focus_widgets.get("entry_0") as Control
	if target != null and target.is_visible_in_tree():
		target.grab_focus()


func _on_toggle_mute() -> void:
	AudioManager.unlock()
	AudioManager.set_muted(not AudioManager.is_muted())
	_refresh_mute_button()


# ---------------------------------------------------------------------------
# 安全区与布局
# ---------------------------------------------------------------------------
func _apply_safe_area() -> void:
	if _safe_margin == null:
		return
	var left := 0
	var top := 0
	var right := 0
	var bottom := 0
	var safe := Rect2i(DisplayServer.get_display_safe_area())
	var window := Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
	if safe.size.x > 0 and safe.size.y > 0 and window.size.x > 0 and window.size.y > 0:
		var inner := safe.intersection(window)
		var viewport_size := get_viewport_rect().size
		var to_ui := Vector2(
			viewport_size.x / maxf(1.0, float(window.size.x)),
			viewport_size.y / maxf(1.0, float(window.size.y))
		)
		left = int(maxf(0.0, float(inner.position.x - window.position.x) * to_ui.x))
		top = int(maxf(0.0, float(inner.position.y - window.position.y) * to_ui.y))
		right = int(maxf(0.0, float(window.end.x - inner.end.x) * to_ui.x))
		bottom = int(maxf(0.0, float(window.end.y - inner.end.y) * to_ui.y))
	var limit := 160
	_safe_margin.add_theme_constant_override("margin_left", mini(left, limit))
	_safe_margin.add_theme_constant_override("margin_top", mini(top, limit))
	_safe_margin.add_theme_constant_override("margin_right", mini(right, limit))
	_safe_margin.add_theme_constant_override("margin_bottom", mini(bottom, limit))


func _on_resized() -> void:
	var portrait := size.y > size.x * 1.05
	if portrait != _portrait:
		_portrait = portrait
		_pending_focus_id = _focused_id()
		_build_ui()
		_build_modals()
		_apply_layout()
		_apply_safe_area()
		_focus_by_id(_pending_focus_id)
	else:
		_apply_layout()
		_apply_safe_area()
	_sandbox_layout()


func _apply_layout() -> void:
	if _ui_root == null or _left_column == null:
		return
	var viewport_size := size
	var portrait := viewport_size.y > viewport_size.x * 1.05
	_portrait = portrait
	if portrait and _portrait_actions != null:
		_apply_portrait_layout(viewport_size)
		_sandbox_layout()
		return
	var pad_left := 30.0 if portrait else clampf(viewport_size.x * 0.038, 32.0, 68.0)
	var pad_top := 28.0 if portrait else clampf(viewport_size.y * 0.055, 30.0, 52.0)
	var pad_bottom := 26.0 if portrait else clampf(viewport_size.y * 0.042, 22.0, 38.0)
	var column_width := COLUMN_WIDTH if not portrait else minf(viewport_size.x - pad_left * 2.0, 1220.0)
	_left_column.offset_left = pad_left
	_left_column.offset_right = pad_left + column_width
	_left_column.offset_top = pad_top
	_left_column.offset_bottom = -pad_bottom
	if _entry_list != null:
		_entry_list.custom_minimum_size.x = ENTRY_WIDTH if not portrait else minf(column_width, 500.0)
	var title_font := TITLE_FONT if not portrait else 96
	for label in _title_labels:
		label.add_theme_font_size_override("font_size", title_font)
	for label in _subtitle_labels:
		label.add_theme_font_size_override("font_size", SUBTITLE_FONT if not portrait else 28)
	for button in _entry_buttons:
		button.custom_minimum_size.y = ENTRY_HEIGHT if not portrait else 88.0
		button.add_theme_font_size_override("font_size", ENTRY_FONT if not portrait else 34)
		var entry_label := button.get_meta("entry_label", null) as Label
		if entry_label != null:
			entry_label.add_theme_font_size_override("font_size", ENTRY_FONT if not portrait else 34)
		var content: HBoxContainer = null
		for child in button.get_children():
			if child is HBoxContainer:
				content = child as HBoxContainer
				break
		if content != null:
			var base_left := 16.0 if not portrait else 24.0
			content.offset_left = base_left
			content.set_meta("base_left", base_left)
		var index_label := button.get_meta("entry_index_label", null) as Label
		if index_label != null:
			index_label.add_theme_font_size_override("font_size", META_FONT if not portrait else 26)
		var sub_label := button.get_meta("entry_sub_label", null) as Label
		if sub_label != null:
			sub_label.add_theme_font_size_override("font_size", 11 if not portrait else 20)
	if _utility_row != null:
		for child in _utility_row.get_children():
			if child is Button:
				(child as Button).add_theme_font_size_override("font_size", UTILITY_FONT if not portrait else 30)
	if _quit_button != null:
		_quit_button.add_theme_font_size_override("font_size", UTILITY_FONT if not portrait else 30)
	if _footer_label != null:
		_footer_label.add_theme_font_size_override("font_size", META_FONT if not portrait else 28)
	if _top_row != null:
		_top_row.offset_left = -330.0 if not portrait else -470.0
		_top_row.offset_bottom = 48.0 if not portrait else 72.0
	_sandbox_layout()


func _apply_portrait_layout(viewport_size: Vector2) -> void:
	## 题额距画布顶 52px（画布本身已在 HTML 安全区之下），
	## 底栏距画布底 60px，合计屏幕底部 94px，拇指自然落点。
	_left_column.offset_left = 0.0
	_left_column.offset_right = 0.0
	_left_column.offset_top = _s(52.0)
	_left_column.offset_bottom = -_s(60.0)
	_portrait_header.add_theme_constant_override("separation", int(round(_s(7.0))))
	if _portrait_actions != null:
		_portrait_actions.custom_minimum_size = Vector2(
			minf(viewport_size.x * 0.82, _s(340.0)),
			0.0
		)
		_portrait_actions.add_theme_constant_override("separation", int(round(_s(10.0))))
	for label in _title_labels:
		label.add_theme_font_size_override("font_size", int(round(_s(32.0))))
	for label in _subtitle_labels:
		label.add_theme_font_size_override("font_size", int(round(_s(11.5))))
	for button in _entry_buttons:
		var primary := bool(button.get_meta("portrait_primary", false))
		button.custom_minimum_size.y = _s(48.0)
		button.add_theme_font_size_override(
			"font_size",
			int(round(_s(16.5 if primary else 14.0)))
		)
	if _utility_row != null:
		for child in _utility_row.get_children():
			if child is Button:
				var utility := child as Button
				utility.add_theme_font_size_override("font_size", int(round(_s(11.5))))
				utility.custom_minimum_size.y = _s(44.0)
	if _footer_label != null:
		_footer_label.add_theme_font_size_override("font_size", int(round(_s(10.0))))
	if _top_row != null:
		_top_row.offset_left = -(_s(44.0) * 2.0 + _s(8.0) + _s(14.0))
		_top_row.offset_right = -_s(14.0)
		_top_row.offset_top = _s(8.0)
		_top_row.offset_bottom = _s(52.0)
	for button in [_theme_button, _mute_button]:
		if button != null:
			button.custom_minimum_size = Vector2(_s(44.0), _s(44.0))
			button.add_theme_constant_override("icon_max_width", int(round(_s(19.0))))


func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, height)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


# ---------------------------------------------------------------------------
# 屏幕栈 / 焦点陷阱
# ---------------------------------------------------------------------------
func _set_screen_interactive(screen: Control, enabled: bool) -> void:
	if screen == null or not is_instance_valid(screen):
		return
	screen.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if enabled else Control.FOCUS_BEHAVIOR_DISABLED
	screen.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED if enabled else Control.MOUSE_BEHAVIOR_DISABLED


func _open_modal(key: String) -> void:
	if not _modals.has(key):
		return
	if _screen_stack.size() > 1:
		return
	var modal: Dictionary = _modals[key]
	var backdrop := modal["backdrop"] as Control
	_return_focus = get_viewport().gui_get_focus_owner()
	for modal_key in _modals.keys():
		var other := _modals[modal_key]["backdrop"] as Control
		other.visible = modal_key == key
		if modal_key != key:
			_set_screen_interactive(other, false)
	_set_screen_interactive(_stage, false)
	_set_screen_interactive(backdrop, true)
	backdrop.visible = true
	backdrop.modulate.a = 0.0
	_modal_opened_msec = Time.get_ticks_msec()
	if _modal_tween != null and _modal_tween.is_valid():
		_modal_tween.kill()
	_modal_tween = create_tween()
	_modal_tween.tween_property(backdrop, "modulate:a", 1.0, 0.16)
	_screen_stack.append(backdrop)
	var first := modal.get("first") as Control
	if first != null and is_instance_valid(first):
		first.grab_focus()
	AudioManager.unlock()
	AudioManager.play_ui_click()


func _close_modal() -> void:
	if _screen_stack.size() <= 1:
		return
	AudioManager.play_ui_paper()
	var top: Control = _screen_stack.pop_back() as Control
	if _modal_tween != null and _modal_tween.is_valid():
		_modal_tween.kill()
	_set_screen_interactive(top, false)
	top.visible = false
	_set_screen_interactive(_stage, true)
	if _return_focus != null and is_instance_valid(_return_focus):
		_return_focus.grab_focus()
	elif not _entry_buttons.is_empty():
		_entry_buttons[0].grab_focus()
	_return_focus = null


func _on_modal_backdrop_input(event: InputEvent, _key: String) -> void:
	if Time.get_ticks_msec() - _modal_opened_msec < 300:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_close_modal()
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			_close_modal()


# ---------------------------------------------------------------------------
# 弹窗
# ---------------------------------------------------------------------------
func _build_modals() -> void:
	for child in _modal_root.get_children():
		_modal_root.remove_child(child)
		child.queue_free()
	_modals.clear()
	_key_hint_buttons.clear()
	_lore_tabs.clear()
	_lore_items.clear()
	_lore_badge = null
	_lore_era = null
	_lore_title = null
	_lore_text = null
	_modal_tween = null
	var width := minf(size.x - 36.0, 900.0)
	var compact := size.y > size.x * 1.05
	if compact:
		# 竖屏统一约束在 91% 屏宽，上下留出顶 44px / 底 86px 安全区。
		width = minf(size.x * 0.91, 1180.0)
	var chapter_h := minf(size.y * 0.72, 1840.0) if compact else minf(size.y - 60.0, 380.0)
	var keys_h := minf(size.y * 0.78, 2020.0) if compact else minf(size.y - 60.0, 370.0)
	var lore_h := minf(size.y * 0.47, 1320.0) if compact else minf(size.y - 60.0, 300.0)
	var endless_h := minf(size.y * 0.42, 1120.0) if compact else minf(size.y - 60.0, 300.0)
	var workshop_h := minf(size.y * 0.70, 1720.0) if compact else minf(size.y - 60.0, 530.0)
	_build_chapter_modal(width, chapter_h)
	_build_endless_modal(width, endless_h)
	_build_workshop_modal(width, workshop_h)
	_build_keys_modal(width, keys_h)
	_build_lore_modal(width if compact else minf(width, 760.0), lore_h)


func _create_modal(key: String, title: String, width: float, height: float) -> VBoxContainer:
	var backdrop := Control.new()
	backdrop.name = key
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	backdrop.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	backdrop.visible = false
	backdrop.gui_input.connect(_on_modal_backdrop_input.bind(key))
	_modal_root.add_child(backdrop)

	var shade := ColorRect.new()
	shade.color = UiDesign.scrim(_night_mode)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _portrait:
		# 画布顶已在系统安全区下；底部再留 52px，合计距屏幕底 86px。
		center.offset_top = _s(8.0)
		center.offset_bottom = -_s(52.0)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	# 古籍雕版画页：2px 锐角 + 1px 淡墨外框 + 内缩 4px 内版框。
	var panel := UiDesign.make_folio(_night_mode, _s(20.0), _s(18.0))
	panel.custom_minimum_size = Vector2(width, height)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var column: VBoxContainer = panel.get_meta("folio_body") as VBoxContainer
	column.add_theme_constant_override("separation", int(_s(10.0)))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, maxf(_s(140.0), height - _s(112.0)))
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_NONE
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	UiDesign.style_scrollbar(scroll.get_v_scroll_bar(), _night_mode)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", int(_s(12.0)))
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 先登记弹窗字典，_build_modal_header 才能把「关闭」按钮登记为首个焦点。
	_modals[key] = {
		"backdrop": backdrop,
		"panel": panel,
		"body": body,
		"scroll": scroll,
		"first": null,
		"close": null,
	}
	column.add_child(_build_modal_header(title, key))
	column.add_child(scroll)
	scroll.add_child(body)
	return body


func _build_modal_header(title: String, key: String) -> Control:
	var wrapper := VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", int(_s(12.0)))
	wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", int(_s(12.0)))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrapper.add_child(header)
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 2)
	title_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title_col)
	var eyebrow := _label(_modal_subtitle(key), _fs(10), _accent_color(), false)
	title_col.add_child(eyebrow)
	title_col.add_child(_label(title, _fs(21), _ink_color(), true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(spacer)
	var close := Button.new()
	close.name = "CloseButton"
	close.text = "×"
	close.custom_minimum_size = Vector2(_s(44.0), _s(44.0)) if _portrait else Vector2(34.0, 34.0)
	close.focus_mode = Control.FOCUS_ALL
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close.add_theme_font_size_override("font_size", _fs(20))
	close.add_theme_color_override("font_color", _ink_color())
	close.add_theme_color_override("font_hover_color", _accent_color())
	close.add_theme_color_override("font_focus_color", _ink_color())
	close.add_theme_stylebox_override("normal", UiDesign.round_button_style(_night_mode, false))
	close.add_theme_stylebox_override("hover", UiDesign.round_button_style(_night_mode, true))
	close.add_theme_stylebox_override("pressed", UiDesign.round_button_style(_night_mode, true))
	close.add_theme_stylebox_override("focus", UiDesign.focus_style(_night_mode, 999.0, 1.0, 0.0))
	close.set_meta("focus_id", "modal_close")
	close.pressed.connect(_close_modal)
	header.add_child(close)
	wrapper.add_child(UiDesign.rule(_night_mode))
	if _modals.has(key):
		_modals[key]["first"] = close
		_modals[key]["close"] = close
	return wrapper


func _modal_subtitle(key: String) -> String:
	match key:
		"chapters":
			return "永昌堡抗倭纪事 · 六章直选"
		"endless":
			return "潮汐轮转 · 看你能守住几潮风雨"
		"workshop":
			return "开源数据驱动拓扑 · JSON 导入与导出"
		"keys":
			return "军情摘要 · 键位与水网要诀"
		"lore":
			return "浙南抗倭水城考 · 三则风物"
		_:
			return ""


func _build_chapter_modal(width: float, height: float) -> void:
	width = minf(width, 760.0) if not _portrait else width
	var body := _create_modal("chapters", "选择章节", width, height)
	# 3×2 书页格：1px 细线由底衬透出，格内不再套灰底卡片。
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _chapter_frame_style())
	body.add_child(frame)
	var grid := GridContainer.new()
	grid.columns = 2 if _portrait else 3
	grid.add_theme_constant_override("h_separation", 1)
	grid.add_theme_constant_override("v_separation", 1)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(grid)
	_chapter_grid = grid
	var story := LevelCatalog.story_levels()
	var first_card: Control = null
	for index in range(story.size()):
		var card := _make_chapter_card(story[index], index)
		grid.add_child(card)
		if first_card == null:
			first_card = card
	if first_card != null and _modals.has("chapters"):
		_modals["chapters"]["first"] = first_card
	var hint := _label("点击章节即刻启程 · 「已守」为通关印记 · 当前进度以朱砂左标标示", _fs(10), _soft_color(), false)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)


func _make_chapter_card(entry: Dictionary, index: int) -> Button:
	var level_id := str(entry.get("id", ""))
	var unlocked := GameState.is_unlocked(level_id)
	var completed := GameState.is_completed(level_id)
	var current := GameState.current_level_id == level_id and not completed
	var button := Button.new()
	button.custom_minimum_size = Vector2(0.0, _s(100.0) if _portrait else 112.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL if unlocked else Control.FOCUS_NONE
	button.disabled = not unlocked
	button.mouse_default_cursor_shape = (
		Control.CURSOR_POINTING_HAND if unlocked else Control.CURSOR_ARROW
	)
	button.add_theme_stylebox_override("normal", _chapter_cell_style(false, false))
	button.add_theme_stylebox_override("hover", _chapter_cell_style(true, false))
	button.add_theme_stylebox_override("pressed", _chapter_cell_style(false, true))
	button.add_theme_stylebox_override("disabled", _chapter_cell_style(false, false))
	button.add_theme_stylebox_override("focus", UiDesign.focus_bar_style(_night_mode, 2.0))
	if unlocked:
		button.pressed.connect(_start_entry.bind(entry))
	else:
		button.tooltip_text = "尚未解锁"
	if current:
		var current_bar := ColorRect.new()
		current_bar.name = "CurrentBar"
		current_bar.anchor_top = 0.0
		current_bar.anchor_bottom = 1.0
		current_bar.offset_left = 0.0
		current_bar.offset_right = _s(2.0)
		current_bar.color = _cinnabar()
		current_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(current_bar)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", int(_s(12.0)))
	margin.add_theme_constant_override("margin_right", int(_s(12.0)))
	margin.add_theme_constant_override("margin_top", int(_s(10.0)))
	margin.add_theme_constant_override("margin_bottom", int(_s(10.0)))
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", int(_s(3.0)))
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var chapter := _label(
		"CH %02d · %s" % [index + 1, str(entry.get("chapter", ""))],
		_fs(9),
		UiDesign.muted(_night_mode),
		false,
		true
	)
	chapter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(chapter)
	if completed:
		top.add_child(_seal_tag("已守"))
	elif current:
		top.add_child(_tag("当前", UiDesign.teal(_night_mode)))
	elif not unlocked:
		top.add_child(_tag("未解锁", UiDesign.muted(_night_mode)))
	var title_color := _ink_color() if unlocked else UiDesign.muted(_night_mode)
	var name_label := _label(str(entry.get("name", "未命名")), _fs(17), title_color, true)
	col.add_child(name_label)
	var desc := _label(
		str(entry.get("blurb", "")),
		_fs(11),
		_soft_color() if unlocked else UiDesign.muted(_night_mode),
		false
	)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(0.0, _s(34.0))
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(desc)
	return button


func _build_endless_modal(width: float, height: float) -> void:
	width = minf(width, 680.0) if not _portrait else width
	var body := _create_modal("endless", "无尽守望", width, height)
	body.add_child(_body_text("四门全开、暗渠互通。每当敌军士气溃散，下一潮便来得更凶；海雾、夜守与涨落潮随机轮转。", 12))
	var list := _label(
		"· 波次无限，敌军强度与速度逐潮攀升\n· 第 6 潮起，海雾与晴空交替；雾中火箭难燃\n· 记录守城波次、击沉数与稻浪熟度，写入无尽榜",
		_fs(12),
		_soft_color(),
		false
	)
	list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_theme_constant_override("line_spacing", int(_s(4.0)))
	body.add_child(list)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(spacer)
	body.add_child(UiDesign.rule(_night_mode))
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", int(_s(10.0)))
	body.add_child(actions)
	var cancel := UiDesign.make_tier_button(_night_mode, "暂缓", "secondary", _fs(12), _s(34.0))
	cancel.pressed.connect(_close_modal)
	actions.add_child(cancel)
	var go := UiDesign.make_tier_button(_night_mode, "即刻迎潮", "primary", _fs(12), _s(34.0))
	go.pressed.connect(_on_endless_confirm)
	actions.add_child(go)
	if _modals.has("endless"):
		_modals["endless"]["first"] = go


func _build_workshop_modal(width: float, height: float) -> void:
	var body := _create_modal("workshop", "水网共创", width, height)
	body.add_child(_body_text("粘贴或导入关卡 JSON，校验水网拓扑后即可试玩；导出配置可分享给其他守望者。", 12))
	_workshop_text = TextEdit.new()
	_workshop_text.custom_minimum_size = Vector2(0.0, _s(286.0))
	_workshop_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_workshop_text.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_workshop_text.focus_mode = Control.FOCUS_ALL
	_workshop_text.add_theme_font_override("font", ThemePalette.mono_font())
	_workshop_text.add_theme_font_size_override("font_size", _fs(11))
	_workshop_text.add_theme_color_override("font_color", _ink_color())
	_workshop_text.add_theme_color_override("caret_color", _accent_color())
	_workshop_text.add_theme_color_override("selection_color", Color(0.82, 0.30, 0.23, 0.25))
	_workshop_text.add_theme_stylebox_override("normal", _code_style(false))
	_workshop_text.add_theme_stylebox_override("focus", _code_style(true))
	_workshop_text.text = _workshop_source if _workshop_source != "" else _workshop_example()
	_workshop_text.text_changed.connect(_on_workshop_text_changed)
	UiDesign.style_scrollbar(_workshop_text.get_v_scroll_bar(), _night_mode)
	body.add_child(_workshop_text)
	_workshop_status = _label("", _fs(11), _soft_color(), false)
	_workshop_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_workshop_status)
	body.add_child(UiDesign.rule(_night_mode))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", int(_s(8.0)))
	actions.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(actions)
	var reset := UiDesign.make_tier_button(_night_mode, "重置示例", "tertiary", _fs(11), _s(32.0))
	reset.pressed.connect(_on_workshop_reset)
	actions.add_child(reset)
	var paste := UiDesign.make_tier_button(_night_mode, "从剪贴板导入", "secondary", _fs(11), _s(32.0))
	paste.pressed.connect(_on_workshop_paste)
	actions.add_child(paste)
	var copy := UiDesign.make_tier_button(_night_mode, "复制配置", "secondary", _fs(11), _s(32.0))
	copy.pressed.connect(_on_workshop_copy)
	actions.add_child(copy)
	var play := UiDesign.make_tier_button(_night_mode, "校验并试玩", "primary", _fs(11), _s(32.0))
	play.pressed.connect(_on_workshop_play)
	actions.add_child(play)
	if _modals.has("workshop"):
		_modals["workshop"]["first"] = play


func _build_keys_modal(width: float, height: float) -> void:
	width = minf(width, 680.0) if not _portrait else width
	var body := _create_modal("keys", "军情 · 操作", width, height)
	body.add_child(_callout(
		"水门自行蓄压，点击或按 W/A/S/D 开闸放浪；暗渠按各关水路自动相济。田水在绿区且无火，窥望就会降低敌军士气；稻越熟，降得越多。"
	))
	var cols: BoxContainer
	if _portrait:
		var stack := VBoxContainer.new()
		stack.add_theme_constant_override("separation", int(round(_s(10.0))))
		cols = stack
	else:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		cols = row
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(cols)

	var left_pad := MarginContainer.new()
	if not _portrait:
		left_pad.add_theme_constant_override("margin_right", int(_s(18.0)))
	left_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left_pad)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", int(_s(2.0)))
	left_pad.add_child(left)
	left.add_child(_column_heading("键位操作"))
	left.add_child(_keys_row("开闸放浪", ["W", "A", "S", "D"]))
	left.add_child(_keys_row("引水闸", ["Q", "E", "R", "F"]))
	left.add_child(_keys_row("活水守望令", ["Space"]))
	left.add_child(_keys_row("暂歇", ["P", "Esc"]))
	left.add_child(_keys_row("重开本关", ["Backspace"], true))
	var hint_text := "亦支持直接点按水门、引水闸与中央书院。"
	if _portrait:
		hint_text = "亦支持直接点按水门、引水闸与中央书院，或使用竖屏底部操控盘。"
	var touch_hint := _label(hint_text, _fs(10), UiDesign.muted(_night_mode), false)
	touch_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(touch_hint)

	if _portrait:
		cols.add_child(UiDesign.rule(_night_mode))
	else:
		cols.add_child(UiDesign.rule(_night_mode, true))

	var right_pad := MarginContainer.new()
	if not _portrait:
		right_pad.add_theme_constant_override("margin_left", int(_s(18.0)))
	right_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right_pad)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", int(_s(8.0)))
	right_pad.add_child(right)
	right.add_child(_column_heading("水网要诀"))
	right.add_child(_surge_grid())
	right.add_child(_paddy_meter())
	var right_hint := _label("底部金槽满额即稻浪成熟，稳守可挫敌锐气。", _fs(10), UiDesign.muted(_night_mode), false)
	right_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(right_hint)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(spacer)
	body.add_child(UiDesign.rule(_night_mode))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", int(_s(10.0)))
	body.add_child(foot)
	var seg_label := _label("键位提示", _fs(12), _ink_color(), true)
	seg_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(seg_label)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	var group := UiDesign.make_segment_group(
		_night_mode,
		[
			{"mode": "hover", "text": "悬停显示"},
			{"mode": "always", "text": "常驻显示"},
			{"mode": "off", "text": "关闭"},
		],
		_fs(11)
	)
	foot.add_child(group["root"])
	_key_hint_buttons.clear()
	for button in group["buttons"]:
		var mode_button := button as Button
		mode_button.pressed.connect(_set_key_hint_mode.bind(str(mode_button.get_meta("mode", ""))))
		_key_hint_buttons.append(mode_button)
	_refresh_key_hint_buttons()


func _callout(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(_s(10.0)))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := ColorRect.new()
	bar.color = _cinnabar()
	bar.custom_minimum_size = Vector2(2.0, 0.0)
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var label := _label(text, _fs(12), UiDesign.ink_soft(_night_mode), false)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_constant_override("line_spacing", int(_s(3.0)))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _column_heading(text: String) -> Label:
	var label := _label(text, _fs(11), UiDesign.muted(_night_mode), false)
	label.add_theme_color_override("font_color", UiDesign.muted(_night_mode))
	return label


func _keys_row(title: String, keys: Array, last: bool = false) -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", int(_s(4.0)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(_s(6.0)))
	wrap.add_child(row)
	var label := _label(title, _fs(12), _ink_color(), false)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var caps := HBoxContainer.new()
	caps.add_theme_constant_override("separation", 4)
	caps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(caps)
	for key in keys:
		caps.add_child(UiDesign.make_keycap(_night_mode, str(key), _fs(9)))
	if not last:
		wrap.add_child(UiDesign.rule(_night_mode))
	return wrap


func _surge_grid() -> Control:
	return UiDesign.make_surge_grid(_night_mode, _fs(15), _fs(11), _s(50.0))


func _paddy_meter() -> Control:
	return UiDesign.make_paddy_meter(_night_mode, _fs(11), _fs(9))


func _key_hint_mode() -> String:
	var mode := str(GameState.settings.get("key_hint_mode", "hover"))
	if mode == "always" or mode == "off":
		return mode
	return "hover"


func _set_key_hint_mode(mode: String) -> void:
	if mode != "hover" and mode != "always" and mode != "off":
		return
	AudioManager.play_ui_paper()
	GameState.settings["key_hint_mode"] = mode
	GameState.save_profile()
	_refresh_key_hint_buttons()


func _refresh_key_hint_buttons() -> void:
	var current := _key_hint_mode()
	for button in _key_hint_buttons:
		if button == null or not is_instance_valid(button):
			continue
		var active := str(button.get_meta("mode", "")) == current
		UiDesign.style_segment_button(
			button,
			_night_mode,
			active,
			bool(button.get_meta("segment_last", false))
		)


func _build_lore_modal(width: float, height: float) -> void:
	width = minf(width, 760.0) if not _portrait else width
	var body := _create_modal("lore", "风物志", width, height)
	_lore_items = [
		{
			"tab": "永昌堡",
			"badge": "望田退敌",
			"era": "明嘉靖三十七年 · 温州龙湾",
			"title": "亦堡亦乡的明代永昌堡",
			"text": "明嘉靖三十七年（1558年），温州龙湾王氏族人兴建永昌堡抗倭。堡内引上下两河开垦百亩水田，史载倭寇登高窥视，「见堡内水田，遂退」——以丰足自给破久困之策，正是本作核心胜利机制的灵感源头。",
		},
		{
			"tab": "活水暗渠",
			"badge": "水城脉络",
			"era": "上桥下闸 · 四门守望",
			"title": "上桥下闸与四门守望",
			"text": "永昌堡四座陆门（环海、迎川、镇山、通市）与四座「上桥下闸」水门环护城垣，护城河与城内水渠浑然一体；而堡内走出「十三进士」的耕读传家精神，亦化作中央书院水车与活水守望令。",
		},
		{
			"tab": "中元河灯",
			"badge": "汤和信俗",
			"era": "七百年灯火 · 中元夜守",
			"title": "中元河灯与七百年守望",
			"text": "温州龙湾沿海感念明初筑城御倭名将汤和，每逢中元节沿村路祭迎神、放流河灯。第五章「中元夜守」将活水与河灯相融，让先辈筑堡守疆与当代灯火回望跨越七百年同频共振。",
		},
	]

	if _portrait:
		var tabs_row := HBoxContainer.new()
		tabs_row.add_theme_constant_override("separation", 1)
		tabs_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(tabs_row)
		for i in range(_lore_items.size()):
			var tab := _make_lore_tab(str(_lore_items[i]["tab"]))
			tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tab.alignment = HORIZONTAL_ALIGNMENT_CENTER
			tab.custom_minimum_size = Vector2(0.0, _s(38.0))
			tab.pressed.connect(func() -> void:
				AudioManager.play_ui_paper()
				_select_lore_item(i)
			)
			_lore_tabs.append(tab)
			tabs_row.add_child(tab)
		body.add_child(UiDesign.rule(_night_mode))
		var pane_pad := MarginContainer.new()
		pane_pad.add_theme_constant_override("margin_top", int(round(_s(10.0))))
		pane_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_child(pane_pad)
		var pane_body := VBoxContainer.new()
		pane_body.add_theme_constant_override("separation", int(round(_s(7.0))))
		pane_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pane_pad.add_child(pane_body)
		_lore_badge = _tag("望田退敌", _accent_color())
		_lore_badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		pane_body.add_child(_lore_badge)
		_lore_era = _label("", _fs(10), _accent_color(), false)
		pane_body.add_child(_lore_era)
		_lore_title = _label("", _fs(20), _ink_color(), true)
		_lore_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pane_body.add_child(_lore_title)
		pane_body.add_child(UiDesign.rule(_night_mode))
		_lore_text = _label("", _fs(12), UiDesign.ink_soft(_night_mode), false)
		_lore_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lore_text.add_theme_constant_override("line_spacing", int(round(_s(6.0))))
		pane_body.add_child(_lore_text)
		_select_lore_item(0)
		return

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 0)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(cols)
	var index_col := VBoxContainer.new()
	index_col.custom_minimum_size = Vector2(_s(158.0), 0.0)
	index_col.add_theme_constant_override("separation", 1)
	cols.add_child(index_col)
	for i in range(_lore_items.size()):
		var tab := _make_lore_tab(str(_lore_items[i]["tab"]))
		tab.pressed.connect(func() -> void:
			AudioManager.play_ui_paper()
			_select_lore_item(i)
		)
		_lore_tabs.append(tab)
		index_col.add_child(tab)
	cols.add_child(UiDesign.rule(_night_mode, true))

	var pane := VBoxContainer.new()
	pane.add_theme_constant_override("separation", int(_s(8.0)))
	pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(pane)
	var pane_pad := MarginContainer.new()
	pane_pad.add_theme_constant_override("margin_left", int(_s(20.0)))
	pane_pad.add_theme_constant_override("margin_right", int(_s(4.0)))
	pane_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pane.add_child(pane_pad)
	var pane_body := VBoxContainer.new()
	pane_body.add_theme_constant_override("separation", int(_s(7.0)))
	pane_pad.add_child(pane_body)

	_lore_badge = _tag("望田退敌", _accent_color())
	_lore_badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pane_body.add_child(_lore_badge)
	_lore_era = _label("", _fs(10), _accent_color(), false)
	pane_body.add_child(_lore_era)
	_lore_title = _label("", _fs(20), _ink_color(), true)
	_lore_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pane_body.add_child(_lore_title)
	pane_body.add_child(UiDesign.rule(_night_mode))
	_lore_text = _label("", _fs(12), UiDesign.ink_soft(_night_mode), false)
	_lore_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lore_text.add_theme_constant_override("line_spacing", int(_s(6.0)))
	pane_body.add_child(_lore_text)
	_select_lore_item(0)


func _make_lore_tab(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", ThemePalette.serif_font())
	button.add_theme_font_size_override("font_size", _fs(13))
	button.custom_minimum_size = Vector2(0.0, _s(38.0))
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_stylebox_override("pressed", _lore_tab_style(false, true))
	button.add_theme_stylebox_override("focus", UiDesign.focus_style(_night_mode, 1.0, 1.0, 0.0))
	var bar := ColorRect.new()
	bar.name = "ActiveBar"
	if _portrait:
		bar.anchor_top = 1.0
		bar.anchor_bottom = 1.0
		bar.offset_left = _s(8.0)
		bar.offset_right = -_s(8.0)
		bar.offset_top = -_s(2.0)
		bar.offset_bottom = 0.0
	else:
		bar.anchor_top = 0.0
		bar.anchor_bottom = 1.0
		bar.offset_left = 0.0
		bar.offset_right = 2.0
		bar.offset_top = 8.0
		bar.offset_bottom = -8.0
	bar.color = _cinnabar()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(bar)
	button.set_meta("bar", bar)
	_apply_lore_tab_state(button, false)
	return button


func _lore_tab_style(active: bool, hover: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	if active:
		style.bg_color = UiDesign.vermilion_soft(_night_mode)
	elif hover:
		style.bg_color = UiDesign.sheet_soft(_night_mode)
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 16.0
	style.content_margin_right = 10.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


func _apply_lore_tab_state(button: Button, active: bool) -> void:
	button.add_theme_stylebox_override("normal", _lore_tab_style(active, false))
	button.add_theme_stylebox_override("hover", _lore_tab_style(active, true))
	var bar := button.get_meta("bar", null) as ColorRect
	if bar != null:
		bar.visible = active
	button.add_theme_color_override("font_color", _ink_color() if active else UiDesign.ink_soft(_night_mode))
	button.add_theme_color_override("font_hover_color", _ink_color())
	button.add_theme_color_override("font_focus_color", _ink_color())
	button.add_theme_color_override("font_pressed_color", _accent_color())


func _select_lore_item(index: int) -> void:
	if index < 0 or index >= _lore_items.size():
		return
	_lore_index = index
	var item: Dictionary = _lore_items[index]
	if _lore_badge != null:
		_lore_badge.text = str(item.get("badge", ""))
	if _lore_era != null:
		_lore_era.text = str(item.get("era", ""))
	if _lore_title != null:
		_lore_title.text = str(item.get("title", ""))
	if _lore_text != null:
		_lore_text.text = str(item.get("text", ""))
	for i in range(_lore_tabs.size()):
		_apply_lore_tab_state(_lore_tabs[i], i == index)


# ---------------------------------------------------------------------------
# 交互
# ---------------------------------------------------------------------------
func _on_start_pressed() -> void:
	var entry := _next_level_entry()
	if entry.is_empty():
		if _status_label != null:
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
	AudioManager.play_ui_click()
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
# 样式
# ---------------------------------------------------------------------------
func _s(value: float) -> float:
	return value * (PORTRAIT_SCALE if _portrait else 1.0)


func _fs(value: int) -> int:
	return int(round(float(value) * (PORTRAIT_SCALE if _portrait else 1.0)))


func _focus_style(radius: float, width: float, border_color: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.draw_center = false
	style.border_color = _accent_color() if border_color.a <= 0.001 else border_color
	style.set_border_width_all(int(maxf(1.0, round(width))))
	style.set_corner_radius_all(int(radius))
	style.expand_margin_left = 2.0
	style.expand_margin_right = 2.0
	style.expand_margin_top = 2.0
	style.expand_margin_bottom = 2.0
	return style


func _entry_style(hover: bool, primary: bool) -> StyleBoxFlat:
	## 极简无框列表：不再给「开始守望」套大红框，只保留 1px 分隔线与悬停淡朱砂底晕。
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	if hover:
		style.bg_color = UiDesign.vermilion_soft(_night_mode)
	elif primary:
		style.bg_color = UiDesign.with_alpha(UiDesign.vermilion(_night_mode), 0.035)
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _flat_button_style(hover: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	if hover:
		style.bg_color = Color(_ink_color().r, _ink_color().g, _ink_color().b, 0.06)
	style.set_corner_radius_all(4)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style


func _round_style(hover: bool) -> StyleBoxFlat:
	return UiDesign.round_button_style(_night_mode, hover)


func _chapter_frame_style() -> StyleBoxFlat:
	## 书页格底衬：格与格之间留 1px，让底衬墨线透出，形成真正的细线表格。
	var style := StyleBoxFlat.new()
	style.bg_color = UiDesign.hairline(_night_mode)
	style.border_color = UiDesign.hairline(_night_mode)
	style.set_border_width_all(0)
	style.set_corner_radius_all(2)
	style.content_margin_left = 1.0
	style.content_margin_right = 1.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style


func _chapter_cell_style(hover: bool, pressed: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = UiDesign.sheet(_night_mode)
	if hover:
		style.bg_color = UiDesign.sheet_soft(_night_mode)
	if pressed:
		style.bg_color = UiDesign.vermilion_soft(_night_mode)
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _code_style(focused: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = UiDesign.sheet_soft(_night_mode)
	style.border_color = UiDesign.vermilion(_night_mode) if focused else UiDesign.hairline_strong(_night_mode)
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


func _tag(text: String, color: Color) -> Label:
	var label := _label(text, _fs(10), color, false, true)
	label.add_theme_color_override("font_outline_color", _surface_color())
	label.add_theme_constant_override("outline_size", 2)
	return label


func _seal_tag(text: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = UiDesign.vermilion_soft(_night_mode)
	style.border_color = UiDesign.with_alpha(_cinnabar(), 0.58)
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	panel.add_theme_stylebox_override("panel", style)
	panel.add_child(_label(text, _fs(9), _cinnabar(), true))
	return panel


func _body_text(text: String, size: int) -> Label:
	var label := _label(text, _fs(size), _soft_color(), false)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _label(
	text: String,
	size_value: int,
	color: Color,
	serif: bool = false,
	mono: bool = false
) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size_value)
	label.add_theme_color_override("font_color", color)
	if serif:
		label.add_theme_font_override("font", ThemePalette.serif_font())
	elif mono:
		label.add_theme_font_override("font", ThemePalette.mono_font())
	else:
		label.add_theme_font_override("font", ThemePalette.sans_font())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
