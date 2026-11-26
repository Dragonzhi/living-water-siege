class_name XuanPaperPost
extends ColorRect
## 最顶层唯一全屏宣纸后处理。
## 后续中元夜守只需把 night_mix 平滑推到 1.0。

const SHADER := preload("res://shaders/xuan_paper_post.gdshader")

var _material: ShaderMaterial = null
var _night_mix: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color(1.0, 1.0, 1.0, 1.0)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material = _material
	get_viewport().size_changed.connect(_sync_size)
	_sync_size()
	_apply_night()


func set_night_mix(value: float) -> void:
	_night_mix = clampf(value, 0.0, 1.0)
	_apply_night()


func get_night_mix() -> float:
	return _night_mix


func _apply_night() -> void:
	if _material != null:
		_material.set_shader_parameter("night_mix", _night_mix)


func _sync_size() -> void:
	if _material != null:
		_material.set_shader_parameter("rect_size", get_viewport_rect().size)
