class_name PulseGlow
extends ColorRect
## pulse_glow.gdshader 的轻量挂载节点。
## 用于暗渠水脉光球、激流尾部光带与书院护稻金光；叠加混合。

const SHADER := preload("res://shaders/pulse_glow.gdshader")

var _material: ShaderMaterial = null
var _base_intensity: float = 1.0
var _lifetime: float = -1.0
var _age: float = 0.0
var _seed: float = 0.0


func setup(
	pixel_size: Vector2,
	color: Color,
	intensity: float = 1.0,
	trail: Vector2 = Vector2.RIGHT,
	lifetime: float = -1.0
) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color(1.0, 1.0, 1.0, 1.0)
	size = pixel_size
	pivot_offset = pixel_size * 0.5
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material = _material
	_seed = randf_range(0.0, TAU)
	_material.set_shader_parameter("rect_size", pixel_size)
	_material.set_shader_parameter("glow_color", color)
	_material.set_shader_parameter("intensity", intensity)
	_material.set_shader_parameter("trail_dir", trail)
	_material.set_shader_parameter("seed", _seed)
	_material.set_shader_parameter("pulse_speed", 4.2)
	_base_intensity = intensity
	_lifetime = lifetime
	_age = 0.0
	set_process(lifetime > 0.0)


func set_intensity(value: float) -> void:
	_base_intensity = value
	if _material != null:
		_material.set_shader_parameter("intensity", value)


func set_glow_color(value: Color) -> void:
	if _material != null:
		_material.set_shader_parameter("glow_color", value)


func set_trail_dir(value: Vector2) -> void:
	if _material != null:
		_material.set_shader_parameter("trail_dir", value)


func _process(delta: float) -> void:
	if _lifetime <= 0.0:
		return
	_age += delta
	var t: float = clampf(_age / _lifetime, 0.0, 1.0)
	if _material != null:
		var fade: float = 1.0 - t
		_material.set_shader_parameter("intensity", _base_intensity * fade)
	if t >= 1.0:
		queue_free()
