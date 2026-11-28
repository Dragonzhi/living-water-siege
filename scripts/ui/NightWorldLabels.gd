class_name NightWorldLabels
extends Control
## 世界状态层：绘制在 HUD CanvasLayer 内、后处理与夜雾之上。
## 水门使用「嵌墙三节石刻水尺」；阀门与书院键位印嵌在实体中心。
## 第 1 关常显键位，第 2 关起悬停显现；按快捷键时印章柔和亮闪 0.6 秒。

const GAUGE_SHADER := preload("res://shaders/gate_gauge.gdshader")
const GAUGE_LENGTH: float = 58.0
const GAUGE_THICK: float = 10.5
const GAUGE_SEGMENT_1 := Color("#2D8A99")
const GAUGE_SEGMENT_2 := Color("#3EB5C4")
const GAUGE_SEGMENT_3 := Color("#F3F8F6")
const GAUGE_TIER3 := Color("#6FE3EE")
const GAUGE_DARK_CYAN := Color("#1E6B78")
const GAUGE_BORDER_DAY := Color("#1A2026")
const GAUGE_BORDER_NIGHT := Color("#101720")
const KEY_FLASH_TIME: float = 0.6
const KEYCAP_ATLAS_SIZE := Vector2i(1024, 256)
const KEYCAP_CELL := Vector2i(160, 80)

var _gauge_rects: Array[ColorRect] = []
var _gauge_materials: Array[ShaderMaterial] = []
var _keycaps: Array[Button] = []
var _keycap_styles: Array[StyleBoxFlat] = []
var _keycap_keys: Array[String] = []
var _keycap_atlas: ImageTexture = null
var _keycap_regions: Dictionary = {}
var _keycap_entries: Array[Dictionary] = []
var _keycap_baking: bool = false

var _network: WaterNetwork = null
var _watchtower: WatchtowerScout = null
var _active: bool = false
var _night_mode: bool = false
var _font_sans: Font
var _font_serif: Font
var _time: float = 0.0
var _gate_hover: Dictionary = {}
var _valve_hover: Dictionary = {}
var _academy_hover: float = 0.0


class KeycapAtlasArt extends Node2D:
	var labels_view: NightWorldLabels = null

	func _draw() -> void:
		if labels_view != null:
			labels_view._draw_keycap_atlas(self)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	# 四座水门各一枚单 draw call 的 Shader 水尺；材质常驻、只改 uniform。
	for i in range(4):
		var gauge := ColorRect.new()
		gauge.name = "GateGauge%d" % i
		gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gauge.color = Color.WHITE
		gauge.visible = false
		gauge.z_index = 3
		var material := ShaderMaterial.new()
		material.shader = GAUGE_SHADER
		gauge.material = material
		add_child(gauge)
		_gauge_rects.append(gauge)
		_gauge_materials.append(material)
	# 键位印一次性烘成 6×3 图集，运行时每个键位只发 1 次带纹理的矩形绘制。
	_keycap_entries.clear()
	_keycap_regions.clear()
	_keycap_atlas = null



func set_context(network: WaterNetwork, watchtower: WatchtowerScout) -> void:
	_network = network
	_watchtower = watchtower
	_collect_keycap_entries()
	call_deferred("_start_keycap_atlas_bake")
	queue_redraw()


func set_active(value: bool) -> void:
	_active = value
	visible = value
	if not value:
		for gauge in _gauge_rects:
			gauge.visible = false
		for keycap in _keycaps:
			keycap.visible = false
	queue_redraw()


func set_night_mode(value: bool) -> void:
	_night_mode = value
	queue_redraw()


func _process(delta: float) -> void:
	if not _active or _network == null:
		return
	_time += delta
	# 悬停淡入淡出逐帧插值；水尺脉冲、键位闪光也逐帧更新。
	for gate_id in _network.gate_order:
		var gate := _network.get_gate(gate_id)
		if gate == null:
			continue
		var current: float = float(_gate_hover.get(gate_id, 0.0))
		_gate_hover[gate_id] = move_toward(current, 1.0 if gate.hovered else 0.0, delta * 7.5)
	for valve_id in _network.valve_order:
		var valve := _network.get_valve(valve_id)
		if valve == null:
			continue
		var current: float = float(_valve_hover.get(valve_id, 0.0))
		_valve_hover[valve_id] = move_toward(current, 1.0 if valve.hovered else 0.0, delta * 8.5)
	var academy_target: float = 1.0 if _network.academy != null and _network.academy.hovered else 0.0
	_academy_hover = move_toward(_academy_hover, academy_target, delta * 8.5)
	queue_redraw()


func _draw() -> void:
	if not _active or _network == null:
		return
	var canvas_transform := get_viewport().get_canvas_transform()
	var zoom: float = canvas_transform.get_scale().x
	var label_scale: float = clampf(zoom * 1.12, 0.92, 1.24)
	for gauge in _gauge_rects:
		gauge.visible = false
	for keycap in _keycaps:
		keycap.visible = false
	for gate_id in _network.gate_order:
		var gate := _network.get_gate(gate_id)
		if gate == null or not gate.enabled:
			continue
		_draw_gate_status(canvas_transform, gate, label_scale, _network.gate_order.find(gate_id))
	for valve_id in _network.valve_order:
		var valve := _network.get_valve(valve_id)
		if valve == null:
			continue
		_draw_valve_status(
			canvas_transform,
			valve,
			label_scale,
			4 + _network.valve_order.find(valve_id)
		)
	if _network.academy != null and _network.academy.enabled:
		_draw_academy_status(canvas_transform, _network.academy, label_scale)
	if _watchtower != null:
		_draw_watchtower_label(canvas_transform, _watchtower, label_scale)


func _always_show_keys() -> bool:
	var mode := str(GameState.settings.get("key_hint_mode", "auto"))
	if mode == "always":
		return true
	if mode == "hover":
		return false
	return _network != null and String(_network.level_id) == "level_01"


func _draw_gate_status(
	canvas_transform: Transform2D,
	gate: WaterNetwork.Gate,
	label_scale: float,
	gauge_index: int
) -> void:
	var s := label_scale
	var hover_alpha: float = float(_gate_hover.get(gate.id, 0.0))
	var flash: float = clampf(gate.shortcut_pulse / KEY_FLASH_TIME, 0.0, 1.0)
	var key_alpha: float = 1.0 if _always_show_keys() else maxf(hover_alpha, flash)
	var gauge_world: Vector2 = WaterGate.status_center_for(gate)
	# 南北门桥体横置，水尺水平；东西门桥体竖置，水尺竖直。
	var horizontal: bool = absf(gate.facing.y) > 0.5

	_update_gate_gauge(canvas_transform, gate, gauge_world, horizontal, s, gauge_index)
	_draw_gate_hp_line(canvas_transform, gate, gauge_world, horizontal, s)

	# 键位小方印嵌在桥心，常显或悬停时淡入。
	if key_alpha > 0.01:
		_update_keycap(
			gauge_index,
			canvas_transform * gate.position,
			gate.shortcut if gate.shortcut != "" else "闸",
			key_alpha,
			s,
			flash,
			gate.is_open,
			false
		)

	if hover_alpha > 0.01:
		var outward: Vector2 = gate.facing.normalized() * 56.0
		var name_center: Vector2 = canvas_transform * (gate.position + outward)
		var text := gate.full_name
		if gate.shortcut != "":
			text = "[%s] %s" % [gate.shortcut, gate.full_name]
		_draw_name_pill(name_center, text, hover_alpha, s, gate.is_open)


func _update_gate_gauge(
	canvas_transform: Transform2D,
	gate: WaterNetwork.Gate,
	gauge_world: Vector2,
	horizontal: bool,
	scale: float,
	gauge_index: int
) -> void:
	if gauge_index < 0 or gauge_index >= _gauge_rects.size():
		return
	var gauge := _gauge_rects[gauge_index]
	var material := _gauge_materials[gauge_index]
	var size := Vector2(72.0, 22.0) * scale if horizontal else Vector2(22.0, 72.0) * scale
	var center := canvas_transform * gauge_world
	gauge.position = center - size * 0.5
	gauge.size = size
	gauge.visible = true
	var pressure := gate.pressure
	var pulse: float = 0.5 + 0.5 * sin(_time * 7.0)
	material.set_shader_parameter("rect_px", size)
	material.set_shader_parameter("gauge_scale", scale)
	material.set_shader_parameter("vertical", 0.0 if horizontal else 1.0)
	material.set_shader_parameter("fill_ratio", _gauge_fill_ratio(pressure))
	material.set_shader_parameter("tier_color", _gauge_fill_color(pressure))
	material.set_shader_parameter(
		"border_color",
		GAUGE_BORDER_NIGHT if _night_mode else GAUGE_BORDER_DAY
	)
	material.set_shader_parameter(
		"inset_color",
		Color("#0E1620") if _night_mode else Color("#252E35")
	)
	material.set_shader_parameter("night", 1.0 if _night_mode else 0.0)
	material.set_shader_parameter("glow", (0.55 + 0.45 * pulse) if pressure >= 80.0 else 0.0)
	material.set_shader_parameter("time_s", _time)


func _draw_gate_hp_line(
	canvas_transform: Transform2D,
	gate: WaterNetwork.Gate,
	gauge_world: Vector2,
	horizontal: bool,
	scale: float
) -> void:
	## 耐久线仍走一条 draw_line，只在受损时出现，避免污染 Shader 水尺。
	var hp_ratio: float = clampf(gate.durability / maxf(0.01, gate.max_durability), 0.0, 1.0)
	if hp_ratio >= 0.999:
		return
	var center := canvas_transform * gauge_world
	var axis := Vector2.RIGHT if horizontal else Vector2.DOWN
	var half_len: float = GAUGE_LENGTH * 0.5 * scale
	var outside := -gate.facing.normalized() * (GAUGE_THICK * 0.5 + 2.2) * scale
	var start := center - axis * half_len + outside
	var end := center + axis * half_len + outside
	var hp_color := ThemePalette.CRIMSON_LIGHT if _night_mode else ThemePalette.CRIMSON
	if hp_ratio <= 0.35:
		hp_color = ThemePalette.with_alpha(
			ThemePalette.CRIMSON_LIGHT,
			0.62 + 0.38 * (0.5 + 0.5 * sin(_time * 11.0))
		)
	draw_line(start, end, ThemePalette.with_alpha(hp_color, 0.16), 3.0 * scale, true)
	draw_line(start, start.lerp(end, hp_ratio), hp_color, 3.0 * scale, true)


func _gauge_fill_ratio(pressure: float) -> float:
	## 三段门槛线性映射到视觉三等分：30/55/80 → 1/3、2/3、1.0。
	if pressure <= 30.0:
		return clampf(pressure / 30.0, 0.0, 1.0) / 3.0
	if pressure <= 55.0:
		return (1.0 + (pressure - 30.0) / 25.0) / 3.0
	if pressure <= 80.0:
		return (2.0 + (pressure - 55.0) / 25.0) / 3.0
	return 1.0


func _gauge_fill_color(pressure: float) -> Color:
	## 填充色在档位门槛前后 3% 内平滑过渡，避免整条水柱突然跳色。
	var color := GAUGE_DARK_CYAN
	color = color.lerp(GAUGE_SEGMENT_1, smoothstep(27.0, 30.0, pressure))
	color = color.lerp(GAUGE_SEGMENT_2, smoothstep(52.0, 55.0, pressure))
	color = color.lerp(GAUGE_TIER3, smoothstep(77.0, 80.0, pressure))
	return color


func _collect_keycap_entries() -> void:
	_keycap_entries.clear()
	if _network == null:
		return
	for i in range(_network.gate_order.size()):
		var gate := _network.get_gate(_network.gate_order[i])
		if gate == null or not gate.enabled:
			continue
		_keycap_entries.append({
			"slot": i,
			"label": gate.shortcut if gate.shortcut != "" else "闸",
			"wide": false,
		})
	for i in range(_network.valve_order.size()):
		var valve := _network.get_valve(_network.valve_order[i])
		if valve == null:
			continue
		_keycap_entries.append({
			"slot": 4 + i,
			"label": valve.shortcut if valve.shortcut != "" else "阀",
			"wide": false,
		})
	if _network.academy != null and _network.academy.enabled:
		_keycap_entries.append({"slot": 8, "label": "Space", "wide": true})


func _start_keycap_atlas_bake() -> void:
	if _keycap_baking or _keycap_entries.is_empty() or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	_keycap_baking = true
	var viewport := SubViewport.new()
	viewport.name = "KeycapAtlasViewport"
	viewport.size = KEYCAP_ATLAS_SIZE
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := KeycapAtlasArt.new()
	art.name = "KeycapAtlasArt"
	art.labels_view = self
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(_on_keycap_atlas_done.bind(viewport), CONNECT_ONE_SHOT)


func _on_keycap_atlas_done(viewport: SubViewport) -> void:
	_keycap_baking = false
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		_keycap_atlas = ImageTexture.create_from_image(image)
		_keycap_regions.clear()
		for entry in _keycap_entries:
			var slot: int = int(entry.get("slot", 0))
			var wide: bool = bool(entry.get("wide", false))
			for state in range(2):
				var cell_index: int = slot * 2 + state
				var col: int = cell_index % 6
				var row: int = cell_index / 6
				var key_size := Vector2(72.0, 34.0) if wide else Vector2(38.0, 34.0)
				var center := Vector2(col * KEYCAP_CELL.x + KEYCAP_CELL.x * 0.5, row * KEYCAP_CELL.y + KEYCAP_CELL.y * 0.5)
				var region := Rect2(center - key_size * 0.5, key_size)
				var atlas := AtlasTexture.new()
				atlas.atlas = _keycap_atlas
				atlas.region = region
				_keycap_regions[slot * 2 + state] = atlas
	viewport.queue_free()
	queue_redraw()


func _draw_keycap_atlas(canvas: CanvasItem) -> void:
	for entry in _keycap_entries:
		var slot: int = int(entry.get("slot", 0))
		var label := str(entry.get("label", ""))
		var wide: bool = bool(entry.get("wide", false))
		for state in range(2):
			var cell_index: int = slot * 2 + state
			var col: int = cell_index % 6
			var row: int = cell_index / 6
			var center := Vector2(col * KEYCAP_CELL.x + KEYCAP_CELL.x * 0.5, row * KEYCAP_CELL.y + KEYCAP_CELL.y * 0.5)
			_draw_keycap_static(canvas, center, label, state == 1, wide, 2.0)


func _draw_keycap_static(
	canvas: CanvasItem,
	center: Vector2,
	label: String,
	active: bool,
	wide: bool,
	scale: float
) -> void:
	var size := Vector2(36.0, 17.0) * scale if wide else Vector2(19.0, 17.0) * scale
	var rect := Rect2(center - size * 0.5, size)
	var fill := ThemePalette.PAPER_LIGHT if not _night_mode else Color("#152030")
	var border := ThemePalette.INK if not _night_mode else ThemePalette.AMBER_LIGHT
	if active:
		border = Color("#8FD8E5")
	DrawKit.fill(canvas, rect, fill, 3.0 * scale, border, 1.2 * scale)
	var font := _font_sans if wide else ThemePalette.mono_font()
	var font_size: int = maxi(7, int(round(8.0 * scale))) if wide else maxi(8, int(round(11.0 * scale)))
	var text_color := ThemePalette.INK if not _night_mode else Color("#F2EAD8")
	DrawKit.label_center(
		canvas,
		font,
		rect.get_center() + Vector2(0.0, 0.5 * scale),
		label,
		font_size,
		text_color,
		rect.size.x - 3.0 * scale
	)


func _update_keycap(
	index: int,
	center: Vector2,
	label: String,
	alpha: float,
	scale: float,
	flash: float,
	active: bool,
	wide: bool
) -> void:
	if alpha <= 0.01 or _keycap_atlas == null:
		return
	var atlas_value: Variant = _keycap_regions.get(index * 2 + (1 if active else 0))
	if not (atlas_value is AtlasTexture):
		return
	var atlas: AtlasTexture = atlas_value
	var size := Vector2(36.0, 17.0) * scale if wide else Vector2(19.0, 17.0) * scale
	var rect := Rect2(center - size * 0.5, size)
	if flash > 0.01:
		draw_rect(
			rect.grow(2.0 + 2.0 * flash),
			ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.18 * flash * alpha)
		)
	draw_texture_rect(atlas, rect, false, Color(1.0, 1.0, 1.0, alpha))


func _draw_name_pill(center: Vector2, text: String, alpha: float, scale: float, active: bool) -> void:
	var width: float = maxf(72.0, 17.0 + float(text.length()) * 9.3) * scale
	var size := Vector2(width, 21.0 * scale)
	var rect := Rect2(center - size * 0.5, size)
	var fill := ThemePalette.with_alpha(Color("#0A121C"), 0.92 * alpha)
	if not _night_mode:
		fill = ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.96 * alpha)
	var border := ThemePalette.with_alpha(ThemePalette.INK, 0.66 * alpha)
	if active:
		border = ThemePalette.with_alpha(Color("#8FD8E5"), 0.72 * alpha)
	elif _night_mode:
		border = ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.62 * alpha)
	var text_color := ThemePalette.with_alpha(ThemePalette.INK, alpha)
	if _night_mode:
		text_color = ThemePalette.with_alpha(Color("#F2EAD8"), alpha)
	DrawKit.fill(self, Rect2(rect.position + Vector2(1.5, 2.0) * scale, rect.size), Color(0.0, 0.0, 0.0, 0.26 * alpha), 4.0 * scale)
	DrawKit.fill(self, rect, fill, 4.0 * scale, border, 1.0 * scale)
	DrawKit.label_center(
		self,
		_font_serif,
		rect.get_center(),
		text,
		maxi(9, int(round(11.0 * scale))),
		text_color,
		rect.size.x - 6.0 * scale
	)


func _draw_valve_status(
	canvas_transform: Transform2D,
	valve: WaterNetwork.Valve,
	label_scale: float,
	keycap_index: int
) -> void:
	var s := label_scale
	var hover_alpha: float = float(_valve_hover.get(valve.id, 0.0))
	var flash: float = clampf(valve.shortcut_pulse / KEY_FLASH_TIME, 0.0, 1.0)
	var key_alpha: float = 1.0 if _always_show_keys() else maxf(hover_alpha, flash)
	if key_alpha > 0.01:
		_update_keycap(
			keycap_index,
			canvas_transform * valve.position,
			valve.shortcut if valve.shortcut != "" else "阀",
			key_alpha,
			s,
			flash,
			valve.is_open,
			false
		)

	if hover_alpha > 0.01:
		var field_dir := _valve_field_direction(valve)
		var offset := Vector2(0.0, 30.0)
		if field_dir != Vector2.ZERO:
			if absf(field_dir.y) > 0.55:
				offset = Vector2(46.0, 0.0)
			else:
				offset = -field_dir * 42.0
		var short_name := valve.display_name
		if short_name.ends_with("闸"):
			short_name = short_name.substr(0, short_name.length() - 1)
		var text := short_name
		if valve.shortcut != "":
			text = "[%s] %s" % [valve.shortcut, short_name]
		_draw_name_pill(canvas_transform * (valve.position + offset), text, hover_alpha, s, valve.is_open)


func _valve_field_direction(valve: WaterNetwork.Valve) -> Vector2:
	if _network == null:
		return Vector2.ZERO
	for field_id in _network.get_valve_fields(valve.id):
		var field := _network.get_field(field_id)
		if field == null:
			continue
		var delta := field.center() - valve.position
		if delta.length_squared() > 4.0:
			return delta.normalized()
	return Vector2.ZERO


func _draw_academy_status(canvas_transform: Transform2D, academy: WaterNetwork.Academy, label_scale: float) -> void:
	var s := label_scale
	var ready: bool = academy.charge >= 100.0
	var flash: float = clampf(academy.shortcut_pulse / KEY_FLASH_TIME, 0.0, 1.0)
	var key_alpha: float = 1.0 if _always_show_keys() else maxf(_academy_hover, flash)
	if key_alpha > 0.01:
		var hub: Vector2 = academy.position + Vector2(13.0, 8.0)
		_update_keycap(
			8,
			canvas_transform * hub,
			"Space",
			key_alpha,
			s,
			flash,
			ready,
			true
		)
	if _academy_hover > 0.01:
		var text := "[Space] 活水守望令" if ready else "[Space] 十三进士书院"
		_draw_name_pill(
			canvas_transform * (academy.position + Vector2(0.0, 68.0)),
			text,
			_academy_hover,
			s,
			ready
		)


func _draw_watchtower_label(canvas_transform: Transform2D, tower: WatchtowerScout, label_scale: float) -> void:
	var phase_id: StringName = tower.get_phase()
	if phase_id == WatchtowerScout.PHASE_COOLDOWN:
		# 望楼闲时只留塔身与旗，文字在号角/扫视时再出现，减少常驻文字绘制。
		return
	var center: Vector2 = canvas_transform * (tower.position + Vector2(0.0, 61.0))
	var label := "敌酋望楼"
	var color := ThemePalette.NIGHT_LANTERN if _night_mode else ThemePalette.CRIMSON_DEEP
	var phase := tower.get_phase()
	if phase == WatchtowerScout.PHASE_WARNING:
		label = "登高号角!"
		color = ThemePalette.CRIMSON_LIGHT if _night_mode else ThemePalette.CRIMSON
	elif phase == WatchtowerScout.PHASE_SWEEPING:
		label = "正在窥望!"
		color = ThemePalette.CRIMSON_LIGHT if _night_mode else ThemePalette.CRIMSON
	var outline := ThemePalette.with_alpha(ThemePalette.NIGHT_BG, 0.9) if _night_mode else ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.8)
	DrawKit.label_center(
		self,
		_font_serif,
		center,
		label,
		maxi(9, int(round(12.0 * label_scale))),
		color,
		128.0 * label_scale,
		outline,
		3
	)
