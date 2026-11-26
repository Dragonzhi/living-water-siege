class_name ScoutBeamOverlay
extends ColorRect
## scout_beam.gdshader 的全屏挂载层。
## 放在 map 与 HUD 之间的 CanvasLayer，只负责接收窥望光束参数。

const SHADER := preload("res://shaders/scout_beam.gdshader")

var _material: ShaderMaterial = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color(1.0, 1.0, 1.0, 1.0)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material = _material
	visible = false
	get_viewport().size_changed.connect(_sync_size)
	_sync_size()


func update_beam(origin_pixel: Vector2, target_pixel: Vector2, width_radians: float, alpha: float) -> void:
	if _material == null:
		return
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	_material.set_shader_parameter("rect_size", viewport_size)
	_material.set_shader_parameter("origin_uv", origin_pixel / viewport_size)
	_material.set_shader_parameter("target_uv", target_pixel / viewport_size)
	_material.set_shader_parameter("beam_width", width_radians)
	_material.set_shader_parameter("active_alpha", alpha)
	visible = alpha > 0.001


func clear_beam() -> void:
	if _material != null:
		_material.set_shader_parameter("active_alpha", 0.0)
	visible = false


func _sync_size() -> void:
	if _material != null:
		_material.set_shader_parameter("rect_size", get_viewport_rect().size)
