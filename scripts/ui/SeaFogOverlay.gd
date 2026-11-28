class_name SeaFogOverlay
extends ColorRect
## 海雾天气层：独立 Shader 槽位，位于 PostFX 之上、HUD 与 LightFX 之下。
## 关卡 JSON 的 sea_fog 配置驱动密度与开关；光源数组与鼠标提灯用于在雾幕上挖洞。
## 替换 shaders/sea_fog.gdshader 即可换用自定义雾效，运行时接口保持稳定。

const SHADER := preload("res://shaders/sea_fog.gdshader")
const MAX_LIGHTS := 16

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
		set_city_rect_px(_city_rect)
