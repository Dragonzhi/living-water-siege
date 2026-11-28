class_name NightFogOverlay
extends ColorRect
## 夜雾压暗层：位于 PostFX 之上、HUD 之下。
## 除 FBM 墨雾外，接收最多 16 个屏幕空间光源（河灯 / 香案 / 泄洪浪 / 鼠标提灯），
## 在雾幕上挖洞并暖化雾色；真正被照亮的水体与敌船仍由世界层绘制。
## 灯光本体与加色辉光由 LightBloom（CanvasLayer 7）另行叠加。

const SHADER := preload("res://shaders/night_fog.gdshader")
const MAX_LIGHTS := 16

var _material: ShaderMaterial = null
var _strength: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color(1.0, 1.0, 1.0, 1.0)
	position = Vector2.ZERO
	size = get_viewport_rect().size
	z_index = 2
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material = _material
	visible = false
	get_viewport().size_changed.connect(_sync_size)
	_sync_size()
	_apply()


func set_strength(value: float) -> void:
	_strength = clampf(value, 0.0, 1.6)
	_apply()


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
	_material.set_shader_parameter("cursor_px", pos_px)
	_material.set_shader_parameter("cursor_radius", maxf(1.0, radius_px))
	_material.set_shader_parameter("cursor_strength", clampf(strength, 0.0, 1.0))


func _apply() -> void:
	if _material != null:
		_material.set_shader_parameter("strength", _strength)
	visible = _strength > 0.001


func _sync_size() -> void:
	var viewport_size := get_viewport_rect().size
	size = viewport_size
	if _material != null:
		_material.set_shader_parameter("rect_size", viewport_size)
