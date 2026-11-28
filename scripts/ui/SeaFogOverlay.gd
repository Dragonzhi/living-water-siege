class_name SeaFogOverlay
extends ColorRect
## 海雾天气层：独立 Shader 槽位，位于 PostFX 之上、HUD 与 LightFX 之下。
## 关卡 JSON 的 sea_fog 配置驱动密度与开关；光源数组与鼠标提灯用于在雾幕上挖洞。
## 替换 shaders/sea_fog.gdshader 即可换用自定义雾效，运行时接口保持稳定。

const SHADER := preload("res://shaders/sea_fog.gdshader")
const MAX_LIGHTS := 16
const NOISE_SIZE := 256
const NOISE_GEN_SIZE := 128

# 启动时烘焙一次可平铺 FBM：128 基础格上采样到 256×256，
# 既满足 256 纹理的柔边细节，也把 GDScript 生成耗时压到四分之一。
static var _noise_cache: ImageTexture = null

var _material: ShaderMaterial = null
var _density: float = 0.0
var _city_rect: Rect2 = Rect2()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color(1.0, 1.0, 1.0, 1.0)
	position = Vector2.ZERO
	size = get_viewport_rect().size
	z_index = 3
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material = _material
	_material.set_shader_parameter("fog_noise", _noise_texture())
	visible = false
	get_viewport().size_changed.connect(_sync_size)
	_sync_size()
	_apply()


func set_density(value: float) -> void:
	_density = clampf(value, 0.0, 1.6)
	_apply()


func set_city_rect_px(rect: Rect2) -> void:
	_city_rect = rect
	if _material != null:
		_material.set_shader_parameter(
			"city_rect",
			Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y)
		)


func set_light_sources(
	points: PackedVector2Array,
	radii: PackedFloat32Array,
	powers: PackedFloat32Array,
	count: int
) -> void:
	if _material == null:
		return
	var packed_points := PackedVector2Array()
	var packed_radii := PackedFloat32Array()
	var packed_powers := PackedFloat32Array()
	packed_points.resize(MAX_LIGHTS)
	packed_radii.resize(MAX_LIGHTS)
	packed_powers.resize(MAX_LIGHTS)
	var limit: int = mini(count, MAX_LIGHTS)
	for i in range(limit):
		packed_points[i] = points[i] if i < points.size() else Vector2(-99999.0, -99999.0)
		packed_radii[i] = maxf(1.0, radii[i]) if i < radii.size() else 1.0
		packed_powers[i] = clampf(powers[i], 0.0, 1.0) if i < powers.size() else 0.0
	_material.set_shader_parameter("light_count", limit)
	_material.set_shader_parameter("light_px", packed_points)
	_material.set_shader_parameter("light_radius", packed_radii)
	_material.set_shader_parameter("light_power", packed_powers)


func set_cursor(pos_px: Vector2, radius_px: float, strength: float) -> void:
	if _material == null:
		return
	# Shader 保留 cursor_uv 槽位；这里把屏幕像素换算成 UV，便于替换自定义雾效。
	var viewport_size: Vector2 = get_viewport_rect().size
	var uv := Vector2(pos_px.x / maxf(1.0, viewport_size.x), pos_px.y / maxf(1.0, viewport_size.y))
	_material.set_shader_parameter("cursor_uv", uv)
	_material.set_shader_parameter("cursor_radius", maxf(1.0, radius_px))
	_material.set_shader_parameter("cursor_strength", clampf(strength, 0.0, 1.0))


func is_active() -> bool:
	return _density > 0.001


func _apply() -> void:
	if _material != null:
		_material.set_shader_parameter("fog_density", _density)
	visible = _density > 0.001


func _sync_size() -> void:
	var viewport_size := get_viewport_rect().size
	size = viewport_size
	if _material != null:
		_material.set_shader_parameter("rect_size", viewport_size)
		_material.set_shader_parameter("aspect", viewport_size.x / maxf(1.0, viewport_size.y))
		set_city_rect_px(_city_rect)


# ---------------------------------------------------------------------------
# 预烘焙 256×256 可平铺 FBM：用硬件纹理采样替代全屏 shader 里的 4 层噪声循环。
# ---------------------------------------------------------------------------
func _noise_texture() -> ImageTexture:
	if _noise_cache != null:
		return _noise_cache
	var data := PackedByteArray()
	data.resize(NOISE_GEN_SIZE * NOISE_GEN_SIZE * 4)
	var periods := [8, 16, 32, 64]
	var offset := 0
	for y in range(NOISE_GEN_SIZE):
		var v := float(y) / float(NOISE_GEN_SIZE)
		for x in range(NOISE_GEN_SIZE):
			var u := float(x) / float(NOISE_GEN_SIZE)
			var value := 0.0
			var amplitude := 0.5
			var total := 0.0
			for octave in range(periods.size()):
				var period: int = periods[octave]
				value += _tile_value(u, v, period, octave * 97 + 13) * amplitude
				total += amplitude
				amplitude *= 0.5
			var n: int = clampi(int(value / maxf(0.001, total) * 255.0), 0, 255)
			data[offset] = n
			data[offset + 1] = n
			data[offset + 2] = n
			data[offset + 3] = 255
			offset += 4
	var image := Image.create_from_data(NOISE_GEN_SIZE, NOISE_GEN_SIZE, false, Image.FORMAT_RGBA8, data)
	image.resize(NOISE_SIZE, NOISE_SIZE, Image.INTERPOLATE_CUBIC)
	_noise_cache = ImageTexture.create_from_image(image)
	return _noise_cache


func _tile_value(u: float, v: float, period: int, seed: int) -> float:
	var x := u * float(period)
	var y := v * float(period)
	var xi := floori(x)
	var yi := floori(y)
	var fx := x - float(xi)
	var fy := y - float(yi)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := _lattice(xi, yi, period, seed)
	var b := _lattice(xi + 1, yi, period, seed)
	var c := _lattice(xi, yi + 1, period, seed)
	var d := _lattice(xi + 1, yi + 1, period, seed)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


func _lattice(ix: int, iy: int, period: int, seed: int) -> float:
	var x := posmod(ix, period)
	var y := posmod(iy, period)
	var n: int = (x * 374761393 + y * 668265263 + seed * 144269 + 1013904223) & 0x7FFFFFFF
	n = (n ^ (n >> 13)) & 0x7FFFFFFF
	n = (n * 1274126177) & 0x7FFFFFFF
	n = (n ^ (n >> 16)) & 0x7FFFFFFF
	return float(n & 0xFFFFFF) / 16777215.0
