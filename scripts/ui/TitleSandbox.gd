class_name TitleSandbox
extends Node2D
## 主界面实时沙盘：直接复用 LevelLoader 的静态城体、水席与夜景河灯，
## 但不接 HUD、不生成敌船、不跑波次。昼/夜两套关卡叠放，靠 crossfade 切换。

const DAY_LEVEL := "res://data/levels/level_02.json"
const NIGHT_LEVEL := "res://data/levels/level_05.json"
const WORLD_SIZE := Vector2(1280.0, 720.0)

var _day_root: Node2D = null
var _night_root: Node2D = null
var _day_loader: LevelLoader = null
var _night_loader: LevelLoader = null
var _night_canvas: CanvasLayer = null
var _night_layer: LanternNight = null
var _light_layer: CanvasLayer = null
var _bloom: LightBloom = null
var _night_mix: float = 0.0
var _target_mix: float = 0.0
var _sandbox_scale: float = 0.74
var _sandbox_offset: Vector2 = Vector2.ZERO
var _ready_done: bool = false


func _ready() -> void:
	z_index = 1
	_build_loader(true)
	_build_loader(false)
	_light_layer = CanvasLayer.new()
	_light_layer.name = "TitleLightFX"
	_light_layer.layer = 7
	add_child(_light_layer)
	_bloom = LightBloom.new()
	_bloom.name = "TitleLightBloom"
	_light_layer.add_child(_bloom)
	_apply_visibility(false)
	_ready_done = true


func _build_loader(day: bool) -> void:
	var root := Node2D.new()
	root.name = "DaySandbox" if day else "NightSandbox"
	add_child(root)
	# LevelLoader 的外河会画到世界边界之外用于入纸淡出；主界面需要裁回 1280×720，
	# 否则竖向河道会穿过左侧卷轴区。
	var clip := Control.new()
	clip.name = "WorldClip"
	clip.position = Vector2.ZERO
	clip.size = WORLD_SIZE
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(clip)
	var loader := LevelLoader.new()
	loader.name = "LevelLoader"
	clip.add_child(loader)
	loader.load_level(DAY_LEVEL if day else NIGHT_LEVEL)
	if day:
		_day_root = root
		_day_loader = loader
	else:
		_night_root = root
		_night_loader = loader
		_night_canvas = loader.get_node_or_null("NightFX") as CanvasLayer
		_night_layer = loader.get_night_layer()
		if _night_canvas != null:
			_night_canvas.layer = 6


func _process(delta: float) -> void:
	if not _ready_done:
		return
	if absf(_night_mix - _target_mix) > 0.0005:
		_night_mix = move_toward(_night_mix, _target_mix, delta * 2.4)
		_apply_visibility(false)
	elif _night_mix != _target_mix:
		_night_mix = _target_mix
		_apply_visibility(false)
	if _night_mix > 0.01 and _night_layer != null:
		# 主界面不跑敌船，但仍要推进河灯环流与香火计时。
		var no_boats: Array[EnemyBoat] = []
		_night_layer.step(delta, no_boats)
	_update_bloom()


func set_night(active: bool) -> void:
	_target_mix = 1.0 if active else 0.0
	if not _ready_done:
		_night_mix = _target_mix
		_apply_visibility(true)


func is_night() -> bool:
	return _target_mix > 0.5


func get_night_mix() -> float:
	return _night_mix


func get_screen_rect() -> Rect2:
	return Rect2(_sandbox_offset, WORLD_SIZE * _sandbox_scale)


func apply_layout(viewport_size: Vector2) -> void:
	if viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		return
	var portrait := viewport_size.y > viewport_size.x * 1.05
	var scale_value := 1.0
	var offset := Vector2.ZERO
	if portrait:
		scale_value = clampf(
			minf(viewport_size.x * 0.98 / WORLD_SIZE.x, viewport_size.y * 0.50 / WORLD_SIZE.y),
			0.38,
			1.0
		)
		offset.x = (viewport_size.x - WORLD_SIZE.x * scale_value) * 0.5
		offset.y = viewport_size.y * 0.40
	else:
		# 左侧至少留 20% 宣纸给卷轴标题；地图余下宽度铺满，左缘由羽化层吃掉。
		var left_zone := viewport_size.x * 0.20
		var available_width := maxf(360.0, viewport_size.x - left_zone - 20.0)
		scale_value = clampf(
			minf(viewport_size.y * 0.88 / WORLD_SIZE.y, available_width / WORLD_SIZE.x),
			0.50,
			1.15
		)
		offset.x = viewport_size.x - WORLD_SIZE.x * scale_value - 20.0
		offset.y = (viewport_size.y - WORLD_SIZE.y * scale_value) * 0.5
	_sandbox_scale = scale_value
	_sandbox_offset = offset
	scale = Vector2(scale_value, scale_value)
	position = offset
	if _night_canvas != null:
		_night_canvas.scale = Vector2(scale_value, scale_value)
		_night_canvas.offset = offset
	if _light_layer != null:
		_light_layer.scale = Vector2(scale_value, scale_value)
		_light_layer.offset = offset


func _apply_visibility(force: bool) -> void:
	var day_alpha: float = 1.0 - _night_mix
	var night_alpha: float = _night_mix
	if _day_root != null:
		_day_root.visible = force or day_alpha > 0.001
		_day_root.modulate.a = day_alpha
		_day_loader.process_mode = Node.PROCESS_MODE_INHERIT if day_alpha > 0.001 else Node.PROCESS_MODE_DISABLED
	if _night_root != null:
		_night_root.visible = force or night_alpha > 0.001
		_night_root.modulate.a = night_alpha
		_night_loader.process_mode = Node.PROCESS_MODE_INHERIT if night_alpha > 0.001 else Node.PROCESS_MODE_DISABLED
	if _night_canvas != null:
		_night_canvas.visible = force or night_alpha > 0.001
	if _night_layer != null:
		_night_layer.modulate.a = night_alpha
	if _bloom != null:
		_bloom.modulate.a = night_alpha


func _update_bloom() -> void:
	if _bloom == null or _night_layer == null or _night_mix <= 0.01:
		return
	var lights: Array[Dictionary] = []
	for source in _night_layer.get_light_sources():
		var color: Color = source.get("color", ThemePalette.NIGHT_LANTERN)
		var alpha: float = clampf(float(source.get("glow_alpha", 0.30)), 0.0, 0.8)
		lights.append({
			"pos": source.get("pos", Vector2.ZERO),
			"radius": maxf(8.0, float(source.get("glow_radius", 60.0))),
			"color": Color(color.r, color.g, color.b, alpha),
			"power": clampf(float(source.get("power", 1.0)), 0.0, 1.0),
			"phase": float(source.get("phase", 0.0)),
		})
	_bloom.set_lights(lights)
