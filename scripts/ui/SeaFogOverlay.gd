class_name SeaFogOverlay
extends ColorRect
## 海雾天气层：独立 Shader 槽位，位于 PostFX 之上、HUD 与 LightFX 之下。
## 「墨岚纸雕 · 三层剪影」：清晰守望区由 WeatherFX 按相机变换逐帧传入，
## 泄洪浪 / 河灯 / 鼠标提灯以 SDF 平滑布尔推开三层纸雕轮廓。
## 替换 shaders/sea_fog.gdshader 即可换用自定义雾效，运行时接口保持稳定。

const SHADER := preload("res://shaders/sea_fog.gdshader")
const MAX_CLEARERS := 8
const MAX_CORRIDORS := 4
const NOISE_SIZE := 256
const NOISE_GEN_SIZE := 128
const CLEAR_CORNER := 42.0

# 启动时烘焙一次可平铺 FBM：128 基础格上采样到 256×256，
# 既满足 256 纹理的柔边细节，也把 GDScript 生成耗时压到四分之一。
static var _noise_cache: ImageTexture = null

var _material: ShaderMaterial = null
var _density: float = 0.0
var _clear_rect: Rect2 = Rect2()
var _night_mix: float = 0.0
var _beacon_pos := Vector2(-99999.0, -99999.0)
var _beacon_radius: float = 70.0
var _beacon_strength: float = 0.0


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
	_density = clampf(value, 0.0, 1.2)
	_apply()


func set_clear_rect_px(rect: Rect2) -> void:
	_clear_rect = rect
	if _material != null:
		_material.set_shader_parameter("clear_center_px", rect.get_center())
		_material.set_shader_parameter("clear_half_size_px", rect.size * 0.5)
		_material.set_shader_parameter("clear_corner", CLEAR_CORNER)


func set_clearers(
	points: PackedVector2Array,
	radii: PackedFloat32Array,
	strengths: PackedFloat32Array,
	count: int
) -> void:
	if _material == null:
		return
	var packed_points := PackedVector2Array()
	var packed_radii := PackedFloat32Array()
	var packed_strengths := PackedFloat32Array()
	packed_points.resize(MAX_CLEARERS)
	packed_radii.resize(MAX_CLEARERS)
	packed_strengths.resize(MAX_CLEARERS)
	var limit: int = mini(count, MAX_CLEARERS)
	for i in range(MAX_CLEARERS):
		packed_points[i] = points[i] if i < limit and i < points.size() else Vector2(-99999.0, -99999.0)
		packed_radii[i] = maxf(1.0, radii[i]) if i < limit and i < radii.size() else 1.0
		packed_strengths[i] = clampf(strengths[i], 0.0, 1.0) if i < limit and i < strengths.size() else 0.0
	_material.set_shader_parameter("clearer_count", limit)
	_material.set_shader_parameter("clearer_px", packed_points)
	_material.set_shader_parameter("clearer_radius", packed_radii)
	_material.set_shader_parameter("clearer_strength", packed_strengths)


func set_corridors(
	starts: PackedVector2Array,
	ends: PackedVector2Array,
	radii: PackedFloat32Array,
	strengths: PackedFloat32Array,
	count: int
) -> void:
	if _material == null:
		return
	var packed_starts := PackedVector2Array()
	var packed_ends := PackedVector2Array()
	var packed_radii := PackedFloat32Array()
	var packed_strengths := PackedFloat32Array()
	packed_starts.resize(MAX_CORRIDORS)
	packed_ends.resize(MAX_CORRIDORS)
	packed_radii.resize(MAX_CORRIDORS)
	packed_strengths.resize(MAX_CORRIDORS)
	var limit: int = mini(count, MAX_CORRIDORS)
	for i in range(MAX_CORRIDORS):
		var active: bool = i < limit and i < starts.size() and i < ends.size()
		packed_starts[i] = starts[i] if active else Vector2(-99999.0, -99999.0)
		packed_ends[i] = ends[i] if active else Vector2(-99999.0, -99999.0)
		packed_radii[i] = maxf(1.0, radii[i]) if active and i < radii.size() else 1.0
		packed_strengths[i] = clampf(strengths[i], 0.0, 1.0) if active and i < strengths.size() else 0.0
	_material.set_shader_parameter("corridor_count", limit)
	_material.set_shader_parameter("corridor_start_px", packed_starts)
	_material.set_shader_parameter("corridor_end_px", packed_ends)
	_material.set_shader_parameter("corridor_radius", packed_radii)
	_material.set_shader_parameter("corridor_strength", packed_strengths)


func set_beacon(pos_px: Vector2, radius_px: float, strength: float) -> void:
	_beacon_pos = pos_px
	_beacon_radius = maxf(8.0, radius_px)
	_beacon_strength = clampf(strength, 0.0, 1.0)
	if _material == null:
		return
	_material.set_shader_parameter("beacon_px", _beacon_pos)
	_material.set_shader_parameter("beacon_radius", _beacon_radius)
	_material.set_shader_parameter("beacon_strength", _beacon_strength)


func set_night_mix(value: float) -> void:
	_night_mix = clampf(value, 0.0, 1.0)
	if _material != null:
		_material.set_shader_parameter("night_mix", _night_mix)


func set_cursor(pos_px: Vector2, radius_px: float, strength: float) -> void:
	if _material == null:
		return
	# 直接传屏幕像素：Shader 内用 SDF 推开纸雕轮廓，不做 UV 换算。
	_material.set_shader_parameter("cursor_px", pos_px)
	_material.set_shader_parameter("cursor_radius", maxf(8.0, radius_px))
	_material.set_shader_parameter("cursor_active", clampf(strength, 0.0, 1.0))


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
		_material.set_shader_parameter("viewport_size", viewport_size)
		set_clear_rect_px(_clear_rect)
		set_beacon(_beacon_pos, _beacon_radius, _beacon_strength)
		set_night_mix(_night_mix)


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
