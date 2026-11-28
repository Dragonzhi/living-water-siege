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
	## 兼容旧调用；真正的扇面方向由 update_beam() 写入。
	update_beam(alpha, 0.0, Vector2.ZERO)


func update_beam(alpha: float, beam_angle: float, tower_world: Vector2) -> void:
	## 每帧写入扇面角度/塔位；WebGL2 下仅更新 uniform，开销远低于重绘。
	if _material == null:
		return
	var viewport_size := get_viewport_rect().size
	var tower_uv := Vector2(0.82, 0.18)
	if viewport_size.x > 1.0 and viewport_size.y > 1.0 and tower_world != Vector2.ZERO:
		var screen := get_viewport().get_canvas_transform() * tower_world
		tower_uv = Vector2(screen.x / viewport_size.x, screen.y / viewport_size.y)
	_material.set_shader_parameter("rect_size", viewport_size)
	_material.set_shader_parameter("active_alpha", clampf(alpha, 0.0, 1.0))
	_material.set_shader_parameter("beam_angle", beam_angle)
	_material.set_shader_parameter("beam_strength", clampf(alpha, 0.0, 1.0))
	_material.set_shader_parameter("tower_uv", tower_uv)
	visible = alpha > 0.001


func clear_beam() -> void:
	if _material != null:
		_material.set_shader_parameter("active_alpha", 0.0)
		_material.set_shader_parameter("beam_strength", 0.0)
	visible = false


func _sync_size() -> void:
	if _material != null:
		_material.set_shader_parameter("rect_size", get_viewport_rect().size)
