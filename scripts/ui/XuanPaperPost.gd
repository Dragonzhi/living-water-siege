class_name XuanPaperPost
extends ColorRect
## 最顶层唯一全屏宣纸后处理。
## 后续中元夜守只需把 night_mix 平滑推到 1.0。

const SHADER := preload("res://shaders/xuan_paper_post.gdshader")
const PAPER_TEXTURE_SIZE: int = 256

var _material: ShaderMaterial = null
var _paper_texture: ImageTexture = null
var _night_mix: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color(1.0, 1.0, 1.0, 1.0)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_paper_texture()
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material = _material
	if _paper_texture != null:
		_material.set_shader_parameter("paper_tex", _paper_texture)
	get_viewport().size_changed.connect(_sync_size)
	_sync_size()
	_apply_night()


func _build_paper_texture() -> void:
	## WebGL2 全屏后处理的大头是逐像素程序化噪声。
	## 这里在启动时一次性烘 256x256 可无缝平铺的宣纸纤维，
	## Shader 每帧只做一次纹理采样 + 暗角，低端核显也能稳帧。
	var image := Image.create(PAPER_TEXTURE_SIZE, PAPER_TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.5, 0.5, 0.5, 1.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127
	var tex_size := PAPER_TEXTURE_SIZE

	# 低频纸浆斑驳：随机点铺底，线性过滤后自然融成柔和纸色。
	for i in range(1500):
		var x := rng.randi_range(0, tex_size - 1)
		var y := rng.randi_range(0, tex_size - 1)
		var tone := rng.randf_range(0.455, 0.545)
		image.set_pixel(x, y, Color(tone, tone, tone, 1.0))

	# 横向长纤维（x 方向环绕，保证接缝无缝）。
	for i in range(210):
		var y := rng.randi_range(0, tex_size - 1)
		var start_x := rng.randi_range(0, tex_size - 1)
		var length := rng.randi_range(12, 58)
		var tone := rng.randf_range(0.40, 0.58)
		for j in range(length):
			image.set_pixel((start_x + j) % tex_size, y, Color(tone, tone, tone, 1.0))
			if rng.randf() < 0.24:
				image.set_pixel((start_x + j) % tex_size, (y + 1) % tex_size, Color(tone * 0.98, tone * 0.98, tone * 0.98, 1.0))

	# 纵向短纤维，让纸纹不是单向条纹。
	for i in range(90):
		var x := rng.randi_range(0, tex_size - 1)
		var start_y := rng.randi_range(0, tex_size - 1)
		var length := rng.randi_range(6, 24)
		var tone := rng.randf_range(0.44, 0.57)
		for j in range(length):
			image.set_pixel(x, (start_y + j) % tex_size, Color(tone, tone, tone, 1.0))

	# 稀疏墨点与纸屑，替代 Shader 内逐像素 hash。
	for i in range(360):
		var x := rng.randi_range(0, tex_size - 1)
		var y := rng.randi_range(0, tex_size - 1)
		var shade := rng.randf_range(0.30, 0.42)
		image.set_pixel(x, y, Color(shade, shade, shade, 1.0))

	_paper_texture = ImageTexture.create_from_image(image)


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
