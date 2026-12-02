class_name UiDesign
extends RefCounted
## 宣纸雕版新中式：全界面共用视觉 Token 与构件工厂。
##
## 约束：
##   · 面板 2px 锐角、1px 细墨线、内缩 4px 古籍内版框；
##   · 昼为暖宣纸，夜为深靛墨；主/次/弱三级按钮语义固定；
##   · 不生成逐帧绘制节点，全部为静态 StyleBox / Control，Web 端零额外开销。

# 纸面与墨色
const SHEET_DAY := Color("#F4EFE6")
const SHEET_NIGHT := Color("#16202A")
const SHEET_SOFT_DAY := Color("#EBE4D6")
const SHEET_SOFT_NIGHT := Color("#1D2A36")
const INK_DAY := Color("#1F2428")
const INK_NIGHT := Color("#EFE8DA")
const INK_SOFT_DAY := Color("#434C54")
const INK_SOFT_NIGHT := Color("#C2CCD6")
const MUTED_DAY := Color("#6C747B")
const MUTED_NIGHT := Color("#8998A6")

# 强调色
const VERMILION_DAY := Color("#B83B2A")
const VERMILION_NIGHT := Color("#D65442")
const VERMILION_HOVER_DAY := Color("#9E2F20")
const VERMILION_HOVER_NIGHT := Color("#E36452")
const VERMILION_TEXT := Color("#FAF6EE")
const GOLD_DAY := Color("#B88B32")
const GOLD_NIGHT := Color("#D9AD5B")
const TEAL_DAY := Color("#276870")
const TEAL_NIGHT := Color("#4EA3AC")
const GREEN_SAFE_DAY := Color("#4A8558")
const GREEN_SAFE_NIGHT := Color("#5AA36C")
const DEFEAT_DAY := Color("#4F5861")
const DEFEAT_NIGHT := Color("#687684")


# ---------------------------------------------------------------------------
# 基础 Token
# ---------------------------------------------------------------------------
static func sheet(night: bool) -> Color:
	return SHEET_NIGHT if night else SHEET_DAY


static func sheet_soft(night: bool) -> Color:
	return SHEET_SOFT_NIGHT if night else SHEET_SOFT_DAY


static func ink(night: bool) -> Color:
	return INK_NIGHT if night else INK_DAY


static func ink_soft(night: bool) -> Color:
	return INK_SOFT_NIGHT if night else INK_SOFT_DAY


static func muted(night: bool) -> Color:
	return MUTED_NIGHT if night else MUTED_DAY


static func vermilion(night: bool) -> Color:
	return VERMILION_NIGHT if night else VERMILION_DAY


static func vermilion_hover(night: bool) -> Color:
	return VERMILION_HOVER_NIGHT if night else VERMILION_HOVER_DAY


static func gold(night: bool) -> Color:
	return GOLD_NIGHT if night else GOLD_DAY


static func teal(night: bool) -> Color:
	return TEAL_NIGHT if night else TEAL_DAY


static func green_safe(night: bool) -> Color:
	return GREEN_SAFE_NIGHT if night else GREEN_SAFE_DAY


static func defeat(night: bool) -> Color:
	return DEFEAT_NIGHT if night else DEFEAT_DAY


static func with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))


static func hairline(night: bool) -> Color:
	## 面板外框：昼间淡墨 22%，夜间暖银 20%。
	return with_alpha(Color("#E8DFD1") if night else Color("#1A2026"), 0.20 if night else 0.22)


static func hairline_strong(night: bool) -> Color:
	return with_alpha(Color("#E8DFD1") if night else Color("#1A2026"), 0.36 if night else 0.42)


static func hairline_inner(night: bool) -> Color:
	## 古籍内版框：极低透明度，不抢正文。
	return with_alpha(Color("#E8DFD1") if night else Color("#1A2026"), 0.10)


static func vermilion_soft(night: bool) -> Color:
	return with_alpha(vermilion(night), 0.16 if night else 0.09)


static func scrim(night: bool) -> Color:
	return Color(0.027, 0.043, 0.063, 0.64) if night else Color(0.094, 0.114, 0.133, 0.42)


static func shadow(night: bool) -> Color:
	return Color(0.0, 0.0, 0.0, 0.54) if night else Color(0.071, 0.090, 0.110, 0.22)


# ---------------------------------------------------------------------------
# 古籍版框
# ---------------------------------------------------------------------------
static func folio_style(night: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = sheet(night)
	style.border_color = hairline(night)
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.shadow_color = shadow(night)
	style.shadow_size = 20 if night else 16
	style.shadow_offset = Vector2(0.0, 8.0)
	# 4px 外框内容缩进，让内版框精确落在 4px 处。
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


static func inner_frame_style(night: bool, pad_h: float, pad_v: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.draw_center = false
	style.border_color = hairline_inner(night)
	style.set_border_width_all(1)
	style.set_corner_radius_all(1)
	style.content_margin_left = pad_h
	style.content_margin_right = pad_h
	style.content_margin_top = pad_v
	style.content_margin_bottom = pad_v
	return style


static func make_folio(night: bool, pad_h: float, pad_v: float) -> PanelContainer:
	## 返回外层 PanelContainer；正文容器挂在 meta("folio_body") 上。
	## 结构：外框（纸底 + 1px 墨边）→ 内缩 4px 内版框 → 正文 VBox。
	var outer := PanelContainer.new()
	outer.add_theme_stylebox_override("panel", folio_style(night))
	var inner := PanelContainer.new()
	inner.name = "FolioFrame"
	inner.add_theme_stylebox_override("panel", inner_frame_style(night, pad_h, pad_v))
	outer.add_child(inner)
	var body := VBoxContainer.new()
	body.name = "FolioBody"
	body.add_theme_constant_override("separation", 10)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(body)
	outer.set_meta("folio_body", body)
	return outer


static func rule(night: bool, vertical: bool = false) -> ColorRect:
	var line := ColorRect.new()
	line.color = hairline(night)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if vertical:
		line.custom_minimum_size = Vector2(1.0, 0.0)
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		line.custom_minimum_size = Vector2(0.0, 1.0)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return line


# ---------------------------------------------------------------------------
# 三级按钮
# ---------------------------------------------------------------------------
static func focus_style(night: bool, radius: float = 2.0, width: float = 2.0, expand: float = 1.0) -> StyleBoxFlat:
	return focus_style_color(vermilion(night), radius, width, expand)


static func focus_style_color(
	color: Color,
	radius: float = 2.0,
	width: float = 2.0,
	expand: float = 1.0
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.draw_center = false
	style.border_color = color
	style.set_border_width_all(int(maxf(1.0, round(width))))
	style.set_corner_radius_all(int(radius))
	style.expand_margin_left = expand
	style.expand_margin_right = expand
	style.expand_margin_top = expand
	style.expand_margin_bottom = expand
	return style


static func focus_bar_style(night: bool, width: float = 2.0) -> StyleBoxFlat:
	## 列表/书页格专用焦点：只在左侧亮一道朱砂竖标，不套大红框。
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.draw_center = false
	style.border_color = vermilion(night)
	style.set_border_width_all(0)
	style.border_width_left = int(maxf(1.0, round(width)))
	style.set_corner_radius_all(0)
	return style


static func tier_button_style(night: bool, tier: String, state: String) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(2)
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	var disabled := state == "disabled"
	match tier:
		"primary":
			var base := vermilion(night)
			style.bg_color = base
			if state == "hover":
				style.bg_color = vermilion_hover(night)
			elif state == "pressed":
				style.bg_color = base.darkened(0.14)
			elif disabled:
				style.bg_color = with_alpha(base, 0.34)
			style.border_color = style.bg_color
			style.set_border_width_all(1)
		"tertiary":
			style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
			style.border_color = Color(0.0, 0.0, 0.0, 0.0)
			style.set_border_width_all(0)
			if state == "hover":
				style.bg_color = with_alpha(ink(night), 0.04)
				style.border_color = hairline_strong(night)
				style.border_width_bottom = 1
			elif state == "pressed":
				style.bg_color = vermilion_soft(night)
		_:
			style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
			style.border_color = hairline_strong(night)
			style.set_border_width_all(1)
			if state == "hover":
				style.bg_color = sheet_soft(night)
				style.border_color = ink(night)
			elif state == "pressed":
				style.bg_color = vermilion_soft(night)
				style.border_color = vermilion(night)
			elif disabled:
				style.border_color = hairline(night)
	return style


static func style_tier_button(button: Button, night: bool, tier: String) -> void:
	if button == null:
		return
	button.set_meta("tier", tier)
	for state in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, tier_button_style(night, tier, state))
	# 主钮底色即朱砂，焦点改用暖宣白细环，键盘用户才看得见。
	var focus_color := VERMILION_TEXT if tier == "primary" else vermilion(night)
	button.add_theme_stylebox_override("focus", focus_style_color(focus_color, 2.0, 2.0, 1.0))
	var base: Color
	var hover: Color
	var pressed: Color
	var disabled_color: Color
	match tier:
		"primary":
			base = VERMILION_TEXT
			hover = Color("#FFF9F0")
			pressed = Color("#FFF1E6")
			disabled_color = with_alpha(VERMILION_TEXT, 0.58)
		"tertiary":
			base = ink_soft(night)
			hover = ink(night)
			pressed = vermilion(night)
			disabled_color = with_alpha(muted(night), 0.55)
		_:
			base = ink(night)
			hover = ink(night)
			pressed = vermilion(night)
			disabled_color = with_alpha(muted(night), 0.62)
	button.add_theme_color_override("font_color", base)
	button.add_theme_color_override("font_hover_color", hover)
	button.add_theme_color_override("font_pressed_color", pressed)
	button.add_theme_color_override("font_focus_color", base)
	button.add_theme_color_override("font_disabled_color", disabled_color)


static func make_tier_button(
	night: bool,
	text: String,
	tier: String,
	font_size: int = 13,
	min_height: float = 38.0
) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", ThemePalette.serif_font())
	button.add_theme_font_size_override("font_size", font_size)
	button.custom_minimum_size = Vector2(0.0, min_height)
	style_tier_button(button, night, tier)
	return button


# ---------------------------------------------------------------------------
# 三档分段开关
# ---------------------------------------------------------------------------
static func segment_group_style(night: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = hairline_strong(night)
	style.set_border_width_all(1)
	style.set_corner_radius_all(1)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


static func segment_option_style(night: bool, active: bool, last: bool, state: String) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = hairline(night)
	style.set_border_width_all(0)
	style.border_width_right = 0 if last else 1
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	if active:
		style.bg_color = vermilion(night)
		style.border_color = vermilion(night)
		if not last:
			style.border_width_right = 1
	elif state == "hover":
		style.bg_color = sheet_soft(night)
		style.border_color = hairline_strong(night)
	elif state == "pressed":
		style.bg_color = vermilion_soft(night)
		style.border_color = vermilion(night)
	return style


static func style_segment_button(button: Button, night: bool, active: bool, last: bool = false) -> void:
	if button == null:
		return
	button.set_meta("segment_active", active)
	button.set_meta("segment_last", last)
	for state in ["normal", "hover", "pressed"]:
		button.add_theme_stylebox_override(state, segment_option_style(night, active, last, state))
	var focus_color := VERMILION_TEXT if active else vermilion(night)
	button.add_theme_stylebox_override("focus", focus_style_color(focus_color, 1.0, 2.0, 1.0))
	var base := VERMILION_TEXT if active else ink_soft(night)
	var hover := VERMILION_TEXT if active else ink(night)
	button.add_theme_color_override("font_color", base)
	button.add_theme_color_override("font_hover_color", hover)
	button.add_theme_color_override("font_pressed_color", VERMILION_TEXT if active else vermilion(night))
	button.add_theme_color_override("font_focus_color", base)


static func make_segment_group(
	night: bool,
	options: Array,
	font_size: int = 12
) -> Dictionary:
	var root := PanelContainer.new()
	root.add_theme_stylebox_override("panel", segment_group_style(night))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)
	var buttons: Array[Button] = []
	for i in range(options.size()):
		var option: Dictionary = options[i]
		var button := Button.new()
		button.text = str(option.get("text", ""))
		button.focus_mode = Control.FOCUS_ALL
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_override("font", ThemePalette.serif_font())
		button.add_theme_font_size_override("font_size", font_size)
		button.custom_minimum_size = Vector2(0.0, maxf(30.0, float(font_size) * 2.4))
		button.set_meta("mode", str(option.get("mode", "")))
		style_segment_button(button, night, false, i == options.size() - 1)
		buttons.append(button)
		row.add_child(button)
	return {"root": root, "buttons": buttons}


# ---------------------------------------------------------------------------
# 键帽 / 滚动条 / 圆钮
# ---------------------------------------------------------------------------
static func keycap_style(night: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = with_alpha(ink(night), 0.06 if not night else 0.08)
	style.border_color = hairline_strong(night)
	style.set_border_width_all(1)
	style.set_corner_radius_all(1)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style


static func make_surge_grid(
	night: bool,
	pct_size: int = 15,
	name_size: int = 11,
	cell_height: float = 50.0
) -> PanelContainer:
	## 蓄压三档 30% / 55% / 80%：1px 细线表格，无灰底卡片。
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = hairline_strong(night)
	style.set_border_width_all(1)
	style.set_corner_radius_all(1)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	panel.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	panel.add_child(row)
	var tiers := [
		{"pct": "30%", "name": "涌流"},
		{"pct": "55%", "name": "急流"},
		{"pct": "80%", "name": "狂澜"},
	]
	for i in range(tiers.size()):
		var data: Dictionary = tiers[i]
		var cell := VBoxContainer.new()
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_theme_constant_override("separation", 1)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.custom_minimum_size = Vector2(0.0, cell_height)
		row.add_child(cell)
		var pct := Label.new()
		pct.text = str(data["pct"])
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pct.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pct.add_theme_font_override("font", ThemePalette.mono_font())
		pct.add_theme_font_size_override("font_size", pct_size)
		pct.add_theme_color_override("font_color", vermilion(night) if i == 2 else teal(night))
		cell.add_child(pct)
		var name_label := Label.new()
		name_label.text = str(data["name"])
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_label.add_theme_font_override("font", ThemePalette.serif_font())
		name_label.add_theme_font_size_override("font_size", name_size)
		name_label.add_theme_color_override("font_color", ink(night))
		cell.add_child(name_label)
		if i < tiers.size() - 1:
			row.add_child(rule(night, true))
	return panel


static func make_paddy_meter(night: bool, label_size: int = 11, mark_size: int = 9) -> VBoxContainer:
	## 稻田绿区 25%–78% 细轨；safe 段为唯一实色，其余留白。
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	var labels := HBoxContainer.new()
	box.add_child(labels)
	var left := Label.new()
	left.text = "稻田绿区"
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_font_override("font", ThemePalette.sans_font())
	left.add_theme_font_size_override("font_size", label_size)
	left.add_theme_color_override("font_color", ink_soft(night))
	labels.add_child(left)
	var safe_label := Label.new()
	safe_label.text = "25% – 78%"
	safe_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_label.add_theme_font_override("font", ThemePalette.mono_font())
	safe_label.add_theme_font_size_override("font_size", label_size)
	safe_label.add_theme_color_override("font_color", green_safe(night))
	labels.add_child(safe_label)
	var track := Control.new()
	track.custom_minimum_size = Vector2(0.0, 8.0)
	box.add_child(track)
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = with_alpha(ink(night), 0.10)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(bg)
	var safe := ColorRect.new()
	safe.anchor_left = 0.25
	safe.anchor_right = 0.78
	safe.anchor_top = 0.0
	safe.anchor_bottom = 1.0
	safe.offset_top = 1.0
	safe.offset_bottom = -1.0
	safe.color = with_alpha(green_safe(night), 0.72)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(safe)
	var frame := Panel.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	frame_style.border_color = hairline_strong(night)
	frame_style.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", frame_style)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(frame)
	var scale_row := HBoxContainer.new()
	box.add_child(scale_row)
	var marks := ["0% 干枯", "25%", "78%", "100% 涝毁"]
	for i in range(marks.size()):
		var mark := Label.new()
		mark.text = marks[i]
		mark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mark.horizontal_alignment = (
			HORIZONTAL_ALIGNMENT_LEFT if i == 0
			else (HORIZONTAL_ALIGNMENT_RIGHT if i == marks.size() - 1 else HORIZONTAL_ALIGNMENT_CENTER)
		)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.add_theme_font_override("font", ThemePalette.mono_font())
		mark.add_theme_font_size_override("font_size", mark_size)
		mark.add_theme_color_override("font_color", muted(night))
		scale_row.add_child(mark)
	return box


static func make_keycap(night: bool, text: String, font_size: int = 10) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", keycap_style(night))
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", ThemePalette.mono_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", ink(night))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(label)
	return panel


static func style_scrollbar(bar: ScrollBar, night: bool) -> void:
	if bar == null:
		return
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	track.content_margin_left = 2.0
	track.content_margin_right = 2.0
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = with_alpha(ink(night), 0.20)
	grabber.set_corner_radius_all(1)
	grabber.content_margin_left = 2.0
	grabber.content_margin_right = 2.0
	var hover := grabber.duplicate() as StyleBoxFlat
	hover.bg_color = with_alpha(ink(night), 0.34)
	var pressed := grabber.duplicate() as StyleBoxFlat
	pressed.bg_color = vermilion(night)
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("grabber", grabber)
	bar.add_theme_stylebox_override("grabber_highlight", hover)
	bar.add_theme_stylebox_override("grabber_pressed", pressed)
	bar.add_theme_constant_override("minimum_grab_length", 24)


static func round_button_style(night: bool, hover: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = with_alpha(sheet(night), 0.55 if not night else 0.60)
	style.border_color = ink(night) if hover else hairline_strong(night)
	style.set_border_width_all(1)
	style.set_corner_radius_all(999)
	style.content_margin_left = 3.0
	style.content_margin_right = 3.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style
