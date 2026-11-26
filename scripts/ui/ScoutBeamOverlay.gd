class_name ScoutBeamOverlay
extends ColorRect
## scout_beam.gdshader 的外缘暗角挂载层。
## 窥望扇面与准星已经移入世界层 z=14 绘制，这里只负责 ≤0.08 的屏幕边缘墨晕。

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


func update_vignette(alpha: float) -> void:
	if _material == null:
		return
	_material.set_shader_parameter("rect_size", get_viewport_rect().size)
	_material.set_shader_parameter("active_alpha", clampf(alpha, 0.0, 1.0))
	visible = alpha > 0.001


func clear_beam() -> void:
	if _material != null:
		_material.set_shader_parameter("active_alpha", 0.0)
	visible = false


func _sync_size() -> void:
	if _material != null:
		_material.set_shader_parameter("rect_size", get_viewport_rect().size)
