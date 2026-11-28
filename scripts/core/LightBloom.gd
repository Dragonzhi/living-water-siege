class_name LightBloom
extends Node2D
## 独立加色辉光层：位于夜雾/海雾之上、HUD 之下（CanvasLayer 7）。
## 以 CanvasItemMaterial.BLEND_MODE_ADD 绘制暖琥珀径向光晕，
## 河灯、香案、泄洪浪与鼠标提灯的真正亮度来自这里；
## 雾幕挖洞则由 NightFogOverlay / SeaFogOverlay 的 Shader 完成。

var _glow_texture: ImageTexture = null
var _lights: Array[Dictionary] = []
var _time: float = 0.0


func _ready() -> void:
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	self.material = material
	z_index = 0
	visible = false
	_build_glow_texture()


func set_lights(lights: Array[Dictionary]) -> void:
	_lights = lights
	visible = not _lights.is_empty()
	queue_redraw()


func clear_lights() -> void:
	_lights.clear()
	visible = false
	queue_redraw()


func _process(delta: float) -> void:
	if _lights.is_empty():
		return
	_time += delta
	queue_redraw()


func _build_glow_texture() -> void:
	if _glow_texture != null:
		return
	var size := 96
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in range(size):
		for x in range(size):
			var uv := Vector2(
				(float(x) + 0.5) / float(size) * 2.0 - 1.0,
				(float(y) + 0.5) / float(size) * 2.0 - 1.0
			)
			var distance := clampf(uv.length(), 0.0, 1.0)
			# 外圈柔边 + 中心略亮的双层衰减，避免纯高斯出现“塑料圆盘”。
			var alpha: float = pow(1.0 - distance, 2.15) * 0.82 + pow(1.0 - distance, 5.0) * 0.18
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_glow_texture = ImageTexture.create_from_image(image)


func _draw() -> void:
	if _glow_texture == null:
		return
	for light in _lights:
		var pos: Vector2 = light.get("pos", Vector2.ZERO)
		var radius: float = maxf(4.0, float(light.get("radius", 48.0)))
		var color: Color = light.get("color", ThemePalette.NIGHT_LANTERN)
		var power: float = clampf(float(light.get("power", 1.0)), 0.0, 1.5)
		var phase: float = float(light.get("phase", 0.0))
		var breathing: float = 0.92 + 0.08 * sin(_time * 2.1 + phase)
		var rect := Rect2(pos - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
		var tint := Color(color.r, color.g, color.b, color.a * power * breathing)
		draw_texture_rect(_glow_texture, rect, false, tint)
