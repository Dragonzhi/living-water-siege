class_name RiceField
extends Node2D
## 城内水田实体视图。
## 状态机在 WaterNetwork.Field：水位、成熟度、干裂/涝淹/起火。
## 视觉上以田埂厚度、稻穗颜色与摆动、水膜、龟裂纹直接表达，不依赖数字。

const RICE_SHADER := preload("res://shaders/rice_field.gdshader")

var field: WaterNetwork.Field = null
var network: WaterNetwork = null

var _time: float = 0.0
var _stalks: Array[Stalk] = []
var _font_sans: Font
var _font_serif: Font
var _shader_overlay: ColorRect = null
var _shader_material: ShaderMaterial = null


class Stalk:
	var x: float = 0.0
	var y: float = 0.0
	var phase: float = 0.0
	var height: float = 12.0
	var lean: float = 0.0


func setup(p_field: WaterNetwork.Field, p_network: WaterNetwork) -> void:
	field = p_field
	network = p_network
	position = field.rect.position
	name = "Field_%s" % String(field.id)
	z_index = 10
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_build_stalks()
	_build_shader_overlay()
	queue_redraw()


func _process(delta: float) -> void:
	if field == null:
		return
	_time += delta
	_update_shader_uniforms()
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
	var size := field.rect.size
	var dry := field.moisture < WaterNetwork.FIELD_SAFE_MIN
	var flooded := field.moisture > WaterNetwork.FIELD_SAFE_MAX
	var burning := field.fire > 0.0
	var maturity := clampf(field.maturity / 100.0, 0.0, 1.0)

	var bund_top := ThemePalette.SOIL_DARK
	var bund_side := ThemePalette.SOIL_DARK.darkened(0.3)
	if flooded:
		bund_top = ThemePalette.SOIL_DARK.lerp(ThemePalette.FLOOD, 0.4)
	elif dry:
		bund_top = ThemePalette.SOIL
	elif maturity > 0.55:
		bund_top = ThemePalette.SOIL_DARK.lerp(ThemePalette.RIPE, 0.18)

	DrawKit.slab(
		self,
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
	DrawKit.fill(self, inner, inner_color, 4.0)

	_draw_mud_texture(inner, dry, flooded)
	_draw_cracks(inner, dry)
	_draw_flood_film(inner, flooded)
	_draw_stalks(inner, dry, flooded, burning, maturity)

	if burning:
		_draw_fire(inner)

	if field.splash_glow > 0.0:
		DrawKit.fill(
			self,
			inner,
			ThemePalette.with_alpha(ThemePalette.WATER_HIGH, field.splash_glow * 0.26),
			4.0
		)
	if field.inspect_flash > 0.0:
		var flash_color := ThemePalette.RIPE if field.inspect_pass else ThemePalette.CRIMSON
		DrawKit.fill(
			self,
			inner,
			ThemePalette.with_alpha(flash_color, field.inspect_flash * 0.3),
			4.0
		)
	if network != null and network.rice_shield_timer > 0.0:
		var shield_pulse: float = 0.1 + 0.05 * sin(_time * 7.0)
		DrawKit.fill(
			self,
			inner,
			ThemePalette.with_alpha(ThemePalette.AMBER, shield_pulse),
			4.0,
			ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.62),
			1.5
		)

	# 丰收金边与护田微光
	if maturity >= 0.8 and not burning:
		var glow: float = 0.2 + 0.08 * sin(_time * 2.4)
		for i in range(2):
			var r := Rect2(0.0, 0.0, size.x, size.y).grow(-float(i) * 1.5)
			DrawKit.fill(self, r, Color.TRANSPARENT, 8.0, ThemePalette.with_alpha(ThemePalette.RIPE, glow * (1.0 - float(i) * 0.4)), 1.6)
		_draw_gold_motes(inner, maturity)
	else:
		DrawKit.fill(self, inner, Color.TRANSPARENT, 4.0, ThemePalette.with_alpha(ThemePalette.INK, 0.28), 1.0)

	_draw_tags(size, dry, flooded, burning, maturity)
	_draw_water_gauge(size)


func _draw_mud_texture(inner: Rect2, dry: bool, flooded: bool) -> void:
	if dry:
		return
	var alpha: float = 0.13 if not flooded else 0.08
	for i in range(5):
		var y: float = inner.position.y + 12.0 + float(i) * (inner.size.y - 24.0) / 4.0
		var wobble: float = sin(_time * 1.4 + float(i) * 1.7) * 2.0
		draw_line(
			Vector2(inner.position.x + 8.0, y + wobble),
			Vector2(inner.end.x - 8.0, y + wobble),
			ThemePalette.with_alpha(ThemePalette.PAPER, alpha),
			1.0,
			true
		)


func _draw_cracks(inner: Rect2, dry: bool) -> void:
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
	for points in cracks:
		draw_polyline(points, crack_color, 1.3, true)


func _draw_flood_film(inner: Rect2, flooded: bool) -> void:
	if not flooded:
		return
	DrawKit.fill(self, inner, ThemePalette.with_alpha(ThemePalette.FLOOD, 0.32), 4.0)
	for i in range(4):
		var y: float = inner.position.y + 14.0 + float(i) * (inner.size.y - 28.0) / 3.0
		var wave: float = sin(_time * 3.4 + float(i) * 1.3) * 3.5
		var points := PackedVector2Array([
			Vector2(inner.position.x + 8.0 + wave, y),
			Vector2(inner.get_center().x + wave * 0.4, y - 3.0),
			Vector2(inner.end.x - 8.0 + wave, y),
		])
		draw_polyline(points, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.28), 1.4, true)


func _draw_stalks(inner: Rect2, dry: bool, flooded: bool, burning: bool, maturity: float) -> void:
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

	for stalk in _stalks:
		var base := Vector2(inner.position.x + stalk.x - 7.0, inner.position.y + stalk.y - 7.0)
		var sway: float = sin(_time * 3.4 + stalk.phase + stalk.x * 0.024) * wind_amp + stalk.lean * 0.8
		var height: float = stalk.height * height_scale
		var mid := base + Vector2(sway * 0.45, -height * 0.55)
		var tip := base + Vector2(sway, -height)
		var pts := PackedVector2Array([base, mid, tip])
		draw_polyline(pts, color, 1.7, true)
		if maturity > 0.48:
			var head_color := highlight if maturity < 0.85 else ThemePalette.RIPE_LIGHT
			var grain_dir := Vector2(sway * 0.12, -3.2 - maturity * 3.0)
			draw_line(tip, tip + grain_dir, head_color, 2.2, true)


func _draw_fire(inner: Rect2) -> void:
	var pulse: float = 0.22 + 0.12 * sin(_time * 13.0)
	DrawKit.fill(self, inner, ThemePalette.with_alpha(ThemePalette.CRIMSON, pulse), 4.0)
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
		draw_colored_polygon(flame, ThemePalette.NIGHT_EMBER)
		var core := PackedVector2Array([
			Vector2(fx - 4.5, fy + 5.0),
			Vector2(fx, fy - flame_h * 0.5),
			Vector2(fx + 4.5, fy + 5.0),
		])
		draw_colored_polygon(core, ThemePalette.AMBER_LIGHT)


func _draw_gold_motes(inner: Rect2, maturity: float) -> void:
	for i in range(5):
		var px: float = inner.position.x + inner.size.x * (0.16 + float(i) * 0.17)
		var py: float = inner.position.y + inner.size.y * 0.42 + sin(_time * 1.8 + float(i) * 1.9) * 7.0
		var alpha: float = 0.18 + 0.12 * sin(_time * 2.6 + float(i))
		draw_circle(Vector2(px, py), 1.8, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, alpha * maturity))


func _draw_tags(size: Vector2, dry: bool, flooded: bool, burning: bool, maturity: float) -> void:
	var shielded: bool = network != null and network.rice_shield_timer > 0.0
	var tag := "金盾" if shielded else _tag_text(dry, flooded, burning, maturity)
	var tag_color := ThemePalette.AMBER.darkened(0.2) if shielded else _tag_color(dry, flooded, burning, maturity)
	var tag_rect := Rect2(9.0, 9.0, 48.0, 19.0)
	DrawKit.fill(self, Rect2(tag_rect.position + Vector2(2.0, 3.0), tag_rect.size), ThemePalette.with_alpha(ThemePalette.INK, 0.18), 4.0)
	DrawKit.fill(self, tag_rect, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.94), 4.0, ThemePalette.with_alpha(ThemePalette.INK, 0.6), 1.0)
	DrawKit.label_center(self, _font_sans, tag_rect.get_center(), tag, 10, tag_color, 44.0)

	DrawKit.label_right(
		self,
		_font_serif,
		Vector2(size.x - 10.0, 23.0),
		field.display_name,
		10,
		ThemePalette.with_alpha(ThemePalette.INK, 0.48),
		80.0
	)


func _tag_text(dry: bool, flooded: bool, burning: bool, maturity: float) -> String:
	if burning:
		return "火起"
	if dry:
		return "干裂"
	if flooded:
		return "涝淹"
	if maturity >= 0.75:
		return "金黄"
	if maturity >= 0.5:
		return "抽穗"
	return "润田"


func _tag_color(dry: bool, flooded: bool, burning: bool, maturity: float) -> Color:
	if burning:
		return ThemePalette.CRIMSON
	if dry:
		return ThemePalette.SOIL_DARK
	if flooded:
		return ThemePalette.FLOOD
	if maturity >= 0.75:
		return ThemePalette.RIPE.darkened(0.18)
	return ThemePalette.SPROUT.darkened(0.12)


func _draw_water_gauge(size: Vector2) -> void:
	var bar := Rect2(10.0, size.y - 14.0, size.x - 20.0, 5.0)
	draw_rect(bar, ThemePalette.with_alpha(ThemePalette.INK, 0.85))
	var safe := Rect2(bar.position.x + bar.size.x * 0.25, bar.position.y, bar.size.x * 0.53, bar.size.y)
	draw_rect(safe, ThemePalette.with_alpha(ThemePalette.SPROUT, 0.42))
	var fill_width: float = bar.size.x * clampf(field.moisture / 100.0, 0.0, 1.0)
	var fill_color := ThemePalette.SPROUT
	if field.moisture < WaterNetwork.FIELD_SAFE_MIN:
		fill_color = ThemePalette.AMBER
	elif field.moisture > WaterNetwork.FIELD_SAFE_MAX:
		fill_color = ThemePalette.WATER_HIGH
	draw_rect(Rect2(bar.position, Vector2(fill_width, bar.size.y)), fill_color)
	draw_rect(bar, ThemePalette.INK, false, 1.0)
