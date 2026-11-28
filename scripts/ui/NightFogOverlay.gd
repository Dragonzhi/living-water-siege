class_name NightFogOverlay
extends ColorRect
## 第 5 关夜雾层：单层 FBM 连续墨雾，位于 PaperPost 之上、河灯与 HUD 之下。

const SHADER := preload("res://shaders/night_fog.gdshader")

var _material: ShaderMaterial = null
var _strength: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color(1.0, 1.0, 1.0, 1.0)
	position = Vector2.ZERO
	size = get_viewport_rect().size
	z_index = 1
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


func _apply() -> void:
	if _material != null:
		_material.set_shader_parameter("strength", _strength)
	visible = _strength > 0.001


func _sync_size() -> void:
	var viewport_size := get_viewport_rect().size
	size = viewport_size
	if _material != null:
		_material.set_shader_parameter("rect_size", viewport_size)
