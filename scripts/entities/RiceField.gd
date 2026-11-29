class_name RiceField
extends Node2D
## 城内水田实体视图。
## 状态机在 WaterNetwork.Field：水位、成熟度、干裂/涝淹/起火。
## 视觉上以田埂厚度、稻穗颜色与摆动、水膜、龟裂纹直接表达，不依赖数字。
## UI 只保留底部木埂内侧一条水平水位安全尺：左干右涝，25%–78% 为翠绿安全区。

const RICE_SHADER := preload("res://shaders/rice_field.gdshader")
const FIELD_GAUGE_SHADER := preload("res://shaders/field_gauge.gdshader")
const BASE_BAKE_SCALE := 2.0

const TUBE_SAFE_MIN: float = 0.25
const TUBE_SAFE_MAX: float = 0.78
const TUBE_DRY_COLOR := Color("#B8844C")
const TUBE_FLOOD_COLOR := Color("#2980B9")
const TUBE_SAFE_COLOR := Color("#43B87E")
const GAUGE_SLOT_DAY := Color("#2C343C")
const GAUGE_SLOT_NIGHT := Color("#121B26")
const GAUGE_TICK := Color(0.96, 0.98, 0.94, 0.92)

var field: WaterNetwork.Field = null
var network: WaterNetwork = null

var _time: float = 0.0
var _stalks: Array[Stalk] = []
var _font_sans: Font
var _font_serif: Font
var _shader_overlay: ColorRect = null
var _shader_material: ShaderMaterial = null
var _motion_art: FieldMotionArt = null
var _base_sprite: Sprite2D = null
var _base_texture: ImageTexture = null
var _base_baking: bool = false
var _base_key: String = ""
var _gauge_rect: ColorRect = null
var _gauge_material: ShaderMaterial = null
var _night_mode: bool = false
var _gauge_allowed: bool = true
var _last_state: StringName = &""
var _last_burning: bool = false


class Stalk:
	var x: float = 0.0
	var y: float = 0.0
	var phase: float = 0.0
	var height: float = 12.0
	var lean: float = 0.0


class FieldMotionArt extends Node2D:
	## 稻浪、水膜、火苗与水位尺水柱逐帧更新；田块底色烘焙成一张 Sprite。
	var field_view: RiceField = null

	func _draw() -> void:
		if field_view != null:
			field_view._draw_motion(self)


class FieldBaseArt extends Node2D:
	var field_view: RiceField = null

	func _draw() -> void:
		if field_view != null:
			field_view._draw_base_baked(self)


func setup(p_field: WaterNetwork.Field, p_network: WaterNetwork) -> void:
	field = p_field
	network = p_network
	position = field.rect.position
	name = "Field_%s" % String(field.id)
	z_index = 10
	_night_mode = network != null and network.theme_mode == &"lantern_night"
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_build_stalks()
	_build_shader_overlay()
	_build_gauge()
	_base_sprite = Sprite2D.new()
	_base_sprite.name = "BaseSprite"
	_base_sprite.centered = false
	_base_sprite.position = Vector2.ZERO
	_base_sprite.scale = Vector2(1.0 / BASE_BAKE_SCALE, 1.0 / BASE_BAKE_SCALE)
	_base_sprite.z_index = -1
	_base_sprite.visible = false
	add_child(_base_sprite)
	_motion_art = FieldMotionArt.new()
	_motion_art.name = "FieldMotionArt"
	_motion_art.field_view = self
	_motion_art.z_index = 1
	add_child(_motion_art)
	call_deferred("_refresh_base_key", true)
	queue_redraw()


func _process(delta: float) -> void:
	if field == null:
		return
	_time += delta
	_update_shader_uniforms()
	if _motion_art != null:
		_motion_art.queue_redraw()
	var burning: bool = field.fire > 0.0
	if field.state != _last_state or burning != _last_burning:
		_last_state = field.state
		_last_burning = burning
		_refresh_base_key()


func set_night_mode(value: bool) -> void:
	## 主界面原地昼夜切换：只换水位尺与底纹调色，不重建田块。
	if _night_mode == value:
		return
	_night_mode = value
	if _gauge_material != null:
		_gauge_material.set_shader_parameter("night", 1.0 if _night_mode else 0.0)
	_refresh_base_key(true)


func set_gauge_visible(value: bool) -> void:
	## 主界面装饰沙盘隐藏稻田水位尺；局内默认保持可见。
	_gauge_allowed = value
	if _gauge_rect != null:
		_gauge_rect.visible = _gauge_allowed


func _refresh_base_key(force: bool = false) -> void:
	## 底色只随旱/涝/火等离散状态变化烘焙；湿度与熟度走动态叠色，不反复重建。
	var key := "%s|%s|%s" % [field.state, field.fire > 0.0, _night_mode]
	if not force and key == _base_key:
		return
	_base_key = key
	call_deferred("_start_base_bake")


func _start_base_bake() -> void:
	if _base_baking or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	_base_baking = true
	var bake_scale := BASE_BAKE_SCALE
	var view_size := Vector2i(
		int(ceil(field.rect.size.x * bake_scale)),
		int(ceil(field.rect.size.y * bake_scale))
	)
	var viewport := SubViewport.new()
	viewport.name = "FieldBaseBakeViewport"
	viewport.size = view_size
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := FieldBaseArt.new()
	art.name = "FieldBaseArt"
	art.field_view = self
	art.position = Vector2.ZERO
	art.scale = Vector2(bake_scale, bake_scale)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(_on_base_bake_done.bind(viewport), CONNECT_ONE_SHOT)


func _on_base_bake_done(viewport: SubViewport) -> void:
	_base_baking = false
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		_base_texture = ImageTexture.create_from_image(image)
		if _base_sprite != null:
			_base_sprite.texture = _base_texture
			_base_sprite.visible = true
	viewport.queue_free()
	queue_redraw()


func _build_shader_overlay() -> void:
	var size := field.rect.size
	var overlay_size := Vector2(maxf(8.0, size.x - 14.0), maxf(8.0, size.y - 48.0))
	_shader_overlay = ColorRect.new()
	_shader_overlay.position = Vector2(7.0, 30.0)
	_shader_overlay.size = overlay_size
	_shader_overlay.color = Color.WHITE
	_shader_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shader_overlay.z_index = 0
	_shader_material = ShaderMaterial.new()
	_shader_material.shader = RICE_SHADER
	_shader_overlay.material = _shader_material
	_shader_material.set_shader_parameter("rect_size", overlay_size)
	_shader_material.set_shader_parameter("gold_color", ThemePalette.RIPE)
	_shader_material.set_shader_parameter("sprout_color", ThemePalette.SPROUT)
	_shader_material.set_shader_parameter("flood_color", ThemePalette.FLOOD)
	_shader_material.set_shader_parameter("dry_color", ThemePalette.SOIL_DARK)
	_shader_material.set_shader_parameter("ember_color", ThemePalette.NIGHT_EMBER)
	add_child(_shader_overlay)


func _update_shader_uniforms() -> void:
	if _shader_material == null:
		return
	_shader_material.set_shader_parameter("moisture", clampf(field.moisture / 100.0, 0.0, 1.0))
	_shader_material.set_shader_parameter("growth", clampf(field.maturity / 100.0, 0.0, 1.0))
	_shader_material.set_shader_parameter("burn", clampf(field.fire / 100.0, 0.0, 1.0))
	var highlight: float = field.inspect_flash if field.inspect_pass else 0.0
	_shader_material.set_shader_parameter("highlight", clampf(highlight, 0.0, 1.0))
	if _gauge_material != null:
		_gauge_material.set_shader_parameter("moisture", clampf(field.moisture / 100.0, 0.0, 1.0))


func _build_gauge() -> void:
	## 单 draw call 的底埂水位尺：槽底、安全区、刻线、水柱、外框都在 Shader 内。
	var size := field.rect.size
	var bar_w: float = size.x - 16.0
	var bar_h := 9.0
	_gauge_rect = ColorRect.new()
	_gauge_rect.name = "WaterGauge"
	_gauge_rect.position = Vector2(6.0, size.y - 12.0)
	_gauge_rect.size = Vector2(bar_w + 4.0, bar_h + 4.0)
	_gauge_rect.color = Color.WHITE
	_gauge_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 田块本体 z=10，水位尺有效 z=30：仍在世界层内部，且高于田埂/阀门底座。
	_gauge_rect.z_index = 20
	_gauge_material = ShaderMaterial.new()
	_gauge_material.shader = FIELD_GAUGE_SHADER
	_gauge_rect.material = _gauge_material
	_gauge_material.set_shader_parameter("rect_px", _gauge_rect.size)
	_gauge_material.set_shader_parameter("moisture", clampf(field.moisture / 100.0, 0.0, 1.0))
	_gauge_material.set_shader_parameter("night", 1.0 if _night_mode else 0.0)
	_gauge_rect.visible = _gauge_allowed
	add_child(_gauge_rect)


func _build_stalks() -> void:
	_stalks.clear()
	var size := field.rect.size
	var rng := RandomNumberGenerator.new()
	rng.seed = int(String(field.id).hash()) + 9173
	var cols := 10
	var rows := 5
	var margin_x := 16.0
	var margin_y := 18.0
	for row in range(rows):
		for col in range(cols):
			var stalk := Stalk.new()
			var tx: float = float(col) / float(maxi(1, cols - 1))
			var ty: float = float(row) / float(maxi(1, rows - 1))
			stalk.x = margin_x + tx * (size.x - margin_x * 2.0) + rng.randf_range(-2.4, 2.4)
			stalk.y = margin_y + ty * (size.y - margin_y * 2.8) + rng.randf_range(-2.0, 2.0)
			stalk.phase = rng.randf_range(0.0, TAU)
			stalk.height = rng.randf_range(10.0, 15.5)
			stalk.lean = rng.randf_range(-1.0, 1.0)
			_stalks.append(stalk)


func _draw() -> void:
	if field == null:
		return
	# 底色贴图尚未烘好时走一次旧路径兜底，避免首帧空田。
	if _base_texture == null:
		_draw_base_baked(self, clampf(field.maturity / 100.0, 0.0, 1.0))


func _draw_base_baked(canvas: CanvasItem, maturity_override: float = 0.52) -> void:
	if field == null:
		return
	var size := field.rect.size
	var dry := field.moisture < WaterNetwork.FIELD_SAFE_MIN
	var flooded := field.moisture > WaterNetwork.FIELD_SAFE_MAX
	var maturity := maturity_override

	var bund_top := ThemePalette.SOIL_DARK
	var bund_side := ThemePalette.SOIL_DARK.darkened(0.3)
	if flooded:
		bund_top = ThemePalette.SOIL_DARK.lerp(ThemePalette.FLOOD, 0.4)
	elif dry:
		bund_top = ThemePalette.SOIL
	elif maturity > 0.55:
		bund_top = ThemePalette.SOIL_DARK.lerp(ThemePalette.RIPE, 0.18)

	DrawKit.slab(
		canvas,
		Rect2(0.0, 0.0, size.x, size.y),
		bund_top,
		bund_side,
		ThemePalette.INK,
		7.0,
		8.0,
		Vector2(7.0, 9.0)
	)

	var inner := Rect2(7.0, 7.0, size.x - 14.0, size.y - 14.0)
	var inner_color := ThemePalette.SOIL_DARK.lerp(ThemePalette.SPROUT, 0.22 + maturity * 0.22)
	if maturity > 0.6:
		inner_color = inner_color.lerp(ThemePalette.RIPE, (maturity - 0.6) * 0.45)
	if dry:
		inner_color = ThemePalette.SOIL.lerp(ThemePalette.SOIL_DARK, 0.35)
	if flooded:
		inner_color = inner_color.lerp(ThemePalette.FLOOD, 0.42)
	DrawKit.fill(canvas, inner, inner_color, 4.0)
	_draw_cracks(canvas, inner, dry)
	DrawKit.fill(canvas, inner, Color.TRANSPARENT, 4.0, ThemePalette.with_alpha(ThemePalette.INK, 0.28), 1.0)

	# 危险印章随状态烘进底色；单田成熟度只用稻穗与动态金色叠色表达。
	_draw_danger_stamp(canvas, size, dry, flooded, field.fire > 0.0)


func _draw_motion(canvas: CanvasItem) -> void:
	if field == null:
		return
	var size := field.rect.size
	var dry := field.moisture < WaterNetwork.FIELD_SAFE_MIN
	var flooded := field.moisture > WaterNetwork.FIELD_SAFE_MAX
	var burning := field.fire > 0.0
	var maturity := clampf(field.maturity / 100.0, 0.0, 1.0)
	var inner := Rect2(7.0, 7.0, size.x - 14.0, size.y - 14.0)

	_draw_mud_texture(canvas, inner, dry, flooded)
	_draw_flood_film(canvas, inner, flooded)
	# 熟度不再重烘底色，只用一层很淡的金色叠色推动稻田由绿转金。
	if maturity > 0.02 and not burning:
		DrawKit.fill(
			canvas,
			inner,
			ThemePalette.with_alpha(ThemePalette.RIPE, 0.12 * maturity),
			4.0
		)
	_draw_stalks(canvas, inner, dry, flooded, burning, maturity)
	if burning:
		_draw_fire(canvas, inner)

	if field.splash_glow > 0.0:
		DrawKit.fill(
			canvas,
			inner,
			ThemePalette.with_alpha(ThemePalette.WATER_HIGH, field.splash_glow * 0.26),
			4.0
		)
	if field.inspect_flash > 0.0:
		var flash_color := ThemePalette.RIPE if field.inspect_pass else ThemePalette.CRIMSON
		DrawKit.fill(
			canvas,
			inner,
			ThemePalette.with_alpha(flash_color, field.inspect_flash * 0.3),
			4.0
		)
	if network != null and network.rice_shield_timer > 0.0:
		var shield_pulse: float = 0.1 + 0.05 * sin(_time * 7.0)
		DrawKit.fill(
			canvas,
			inner,
			ThemePalette.with_alpha(ThemePalette.AMBER, shield_pulse),
			4.0,
			ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.62),
			1.5
		)

	# 丰收微光：金尘逐帧漂浮；成熟度不再有单独进度条。
	if maturity >= 0.8 and not burning:
		_draw_gold_motes(canvas, inner, maturity)
		# 满熟金框从底色挪到动态层，避免为熟度反复重烘整块田。
		var harvest_glow: float = 0.24
		for i in range(2):
			var rect := Rect2(0.0, 0.0, size.x, size.y).grow(-float(i) * 1.5)
			DrawKit.fill(
				canvas,
				rect,
				Color.TRANSPARENT,
				8.0,
				ThemePalette.with_alpha(ThemePalette.RIPE, harvest_glow * (1.0 - float(i) * 0.4)),
				1.6
			)
	# 水位尺已改为单 draw call 的 Shader 组件，不再逐帧画矩形与刻线。
	# 单条底埂水平水位尺由 WaterGauge 子节点独立绘制。


func _draw_mud_texture(canvas: CanvasItem, inner: Rect2, dry: bool, flooded: bool) -> void:
	if dry:
		return
	var alpha: float = 0.13 if not flooded else 0.08
	var lines := PackedVector2Array()
	for i in range(5):
		var y: float = inner.position.y + 12.0 + float(i) * (inner.size.y - 24.0) / 4.0
		var wobble: float = sin(_time * 1.4 + float(i) * 1.7) * 2.0
		lines.append(Vector2(inner.position.x + 8.0, y + wobble))
		lines.append(Vector2(inner.end.x - 8.0, y + wobble))
	canvas.draw_multiline(lines, ThemePalette.with_alpha(ThemePalette.PAPER, alpha), 1.0, false)


func _draw_cracks(canvas: CanvasItem, inner: Rect2, dry: bool) -> void:
	if not dry:
		return
	var crack_color := ThemePalette.with_alpha(ThemePalette.INK, 0.52)
	var base_x := inner.position.x
	var base_y := inner.position.y
	var w := inner.size.x
	var h := inner.size.y
	var cracks: Array[PackedVector2Array] = [
		PackedVector2Array([
			Vector2(base_x + w * 0.18, base_y + h * 0.2),
			Vector2(base_x + w * 0.3, base_y + h * 0.42),
			Vector2(base_x + w * 0.24, base_y + h * 0.68),
		]),
		PackedVector2Array([
			Vector2(base_x + w * 0.66, base_y + h * 0.22),
			Vector2(base_x + w * 0.78, base_y + h * 0.45),
			Vector2(base_x + w * 0.7, base_y + h * 0.74),
		]),
		PackedVector2Array([
			Vector2(base_x + w * 0.46, base_y + h * 0.78),
			Vector2(base_x + w * 0.37, base_y + h * 0.56),
			Vector2(base_x + w * 0.42, base_y + h * 0.34),
		]),
	]
	var segments := PackedVector2Array()
	for points in cracks:
		for i in range(points.size() - 1):
			segments.append(points[i])
			segments.append(points[i + 1])
	if not segments.is_empty():
		canvas.draw_multiline(segments, crack_color, 1.3, true)


func _draw_flood_film(canvas: CanvasItem, inner: Rect2, flooded: bool) -> void:
	if not flooded:
		return
	DrawKit.fill(canvas, inner, ThemePalette.with_alpha(ThemePalette.FLOOD, 0.32), 4.0)
	var waves := PackedVector2Array()
	for i in range(4):
		var y: float = inner.position.y + 14.0 + float(i) * (inner.size.y - 28.0) / 3.0
		var wave: float = sin(_time * 3.4 + float(i) * 1.3) * 3.5
		var points := PackedVector2Array([
			Vector2(inner.position.x + 8.0 + wave, y),
			Vector2(inner.get_center().x + wave * 0.4, y - 3.0),
			Vector2(inner.end.x - 8.0 + wave, y),
		])
		for j in range(points.size() - 1):
			waves.append(points[j])
			waves.append(points[j + 1])
	if not waves.is_empty():
		canvas.draw_multiline(waves, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.28), 1.4, true)


func _draw_stalks(canvas: CanvasItem, inner: Rect2, dry: bool, flooded: bool, burning: bool, maturity: float) -> void:
	var color := ThemePalette.rice_color(field.maturity, dry, flooded)
	if burning:
		color = color.lerp(ThemePalette.CRIMSON_DEEP, 0.55)
	var highlight := color.lightened(0.14)
	var wind_amp: float = 1.2
	if not dry and not flooded and not burning:
		wind_amp = 3.6 + maturity * 2.2
	elif flooded:
		wind_amp = 1.7
	var height_scale: float = 0.64 + maturity * 0.62
	if flooded:
		height_scale *= 0.44
	elif dry:
		height_scale *= 0.78

	var stalk_segments := PackedVector2Array()
	var head_segments := PackedVector2Array()
	var head_color := highlight if maturity < 0.85 else ThemePalette.RIPE_LIGHT
	for stalk in _stalks:
		var base := Vector2(inner.position.x + stalk.x - 7.0, inner.position.y + stalk.y - 7.0)
		var sway: float = sin(_time * 3.4 + stalk.phase + stalk.x * 0.024) * wind_amp + stalk.lean * 0.8
		var height: float = stalk.height * height_scale
		var mid := base + Vector2(sway * 0.45, -height * 0.55)
		var tip := base + Vector2(sway, -height)
		stalk_segments.append(base)
		stalk_segments.append(mid)
		stalk_segments.append(mid)
		stalk_segments.append(tip)
		if maturity > 0.48:
			var grain_dir := Vector2(sway * 0.12, -3.2 - maturity * 3.0)
			head_segments.append(tip)
			head_segments.append(tip + grain_dir)
	if not stalk_segments.is_empty():
		canvas.draw_multiline(stalk_segments, color, 1.7, true)
	if not head_segments.is_empty():
		canvas.draw_multiline(head_segments, head_color, 2.2, true)


func _draw_fire(canvas: CanvasItem, inner: Rect2) -> void:
	var pulse: float = 0.22 + 0.12 * sin(_time * 13.0)
	DrawKit.fill(canvas, inner, ThemePalette.with_alpha(ThemePalette.CRIMSON, pulse), 4.0)
	var intensity: float = clampf(field.fire / 100.0, 0.25, 1.0)
	for i in range(3):
		var fx: float = inner.position.x + inner.size.x * (0.24 + float(i) * 0.24)
		var fy: float = inner.get_center().y + 10.0 + float(i % 2) * 8.0
		var flame_h: float = 16.0 + intensity * 16.0 + sin(_time * 15.0 + float(i) * 2.2) * 3.5
		var flame := PackedVector2Array([
			Vector2(fx - 9.0, fy + 6.0),
			Vector2(fx - 4.0, fy - flame_h * 0.6),
			Vector2(fx, fy - flame_h),
			Vector2(fx + 5.0, fy - flame_h * 0.55),
			Vector2(fx + 9.0, fy + 6.0),
		])
		canvas.draw_colored_polygon(flame, ThemePalette.NIGHT_EMBER)
		var core := PackedVector2Array([
			Vector2(fx - 4.5, fy + 5.0),
			Vector2(fx, fy - flame_h * 0.5),
			Vector2(fx + 4.5, fy + 5.0),
		])
		canvas.draw_colored_polygon(core, ThemePalette.AMBER_LIGHT)


func _draw_gold_motes(canvas: CanvasItem, inner: Rect2, maturity: float) -> void:
	## 金尘合并为一条多段线，避免每粒一次 draw_circle。
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for i in range(5):
		var px: float = inner.position.x + inner.size.x * (0.16 + float(i) * 0.17)
		var py: float = inner.position.y + inner.size.y * 0.42 + sin(_time * 1.8 + float(i) * 1.9) * 7.0
		var alpha: float = 0.18 + 0.12 * sin(_time * 2.6 + float(i))
		var color := ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, alpha * maturity)
		points.append(Vector2(px - 1.1, py))
		points.append(Vector2(px + 1.1, py))
		colors.append(color)
		colors.append(color)
		points.append(Vector2(px, py - 1.1))
		points.append(Vector2(px, py + 1.1))
		colors.append(color)
		colors.append(color)
	canvas.draw_multiline_colors(points, colors, 2.0, true)


# ---------------------------------------------------------------------------
# 田埂一体化 UI：底部木埂水平水位安全尺（0% 左端干裂 → 100% 右端涝淹）
# ---------------------------------------------------------------------------
func _draw_danger_stamp(canvas: CanvasItem, size: Vector2, dry: bool, flooded: bool, burning: bool) -> void:
	if not dry and not flooded and not burning:
		return
	var glyph := "旱"
	var background := Color("#6A4524")
	if burning:
		glyph = "火"
		background = Color("#A8322A")
	elif flooded:
		glyph = "涝"
		background = Color("#1F5F86")
	var pulse: float = 0.92
	var center := Vector2(size.x * 0.5, size.y * 0.32)
	var rect := Rect2(center - Vector2(14.0, 14.0), Vector2(28.0, 28.0))
	canvas.draw_rect(rect, Color(background.r, background.g, background.b, background.a * pulse))
	canvas.draw_rect(rect, ThemePalette.INK, false, 1.6)
	DrawKit.label_center(canvas, _font_serif, center + Vector2(0.0, 0.5), glyph, 13, ThemePalette.PAPER_LIGHT, 26.0)
