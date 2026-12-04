class_name TitleSandbox
extends Node2D
## 主界面实时沙盘：只加载一张白天地图，原地切换昼/夜调色。
## 不接 HUD、不生成敌船、不跑波次；纸底完全交给 MainMenu 的全屏宣纸，
## 因此不会出现局部矩形色差或左侧竖向接缝。

const DAY_LEVEL := "res://data/levels/level_02.json"
const WORLD_SIZE := Vector2(1280.0, 720.0)

## 白天地图没有夜关配置，主界面用一套装饰性河灯/香火参数原地启用。
const NIGHT_LANTERN_COUNT := 10
const NIGHT_LANTERN_RADIUS := 108
const NIGHT_LANTERN_SLOW := 0.56

var initial_night: bool = false

var _loader: LevelLoader = null
var _light_layer: CanvasLayer = null
var _bloom: LightBloom = null
var _night_mix: float = 0.0
var _target_mix: float = 0.0
var _sandbox_scale: float = 0.78
var _sandbox_offset: Vector2 = Vector2.ZERO
var _ready_done: bool = false


func _ready() -> void:
	z_index = 1
	_target_mix = 1.0 if initial_night else 0.0
	_night_mix = _target_mix
	_build_stage()
	_light_layer = CanvasLayer.new()
	_light_layer.name = "TitleLightFX"
	_light_layer.layer = 7
	add_child(_light_layer)
	_bloom = LightBloom.new()
	_bloom.name = "TitleLightBloom"
	_light_layer.add_child(_bloom)
	_ready_done = true
	_sync_night_layer()
	_update_night_alpha()


func _build_stage() -> void:
	# 不套局部 SubViewport/裁剪容器：沙盘直接挂在全屏画布上，
	# 由视口在屏幕边缘自然裁切。左侧留白与地图偏移只靠 loader.position 控制。
	_loader = LevelLoader.new()
	_loader.name = "LevelLoader"
	_loader.preview_mode = true
	_loader.preview_night = _target_mix > 0.5
	_loader.preview_night_config = _night_config()
	add_child(_loader)
	_loader.load_level(DAY_LEVEL)


func _night_config() -> Dictionary:
	return {
		"enabled": true,
		"fog_density": 0.62,
		"lantern_count": NIGHT_LANTERN_COUNT,
		"lantern_radius": NIGHT_LANTERN_RADIUS,
		"lantern_slow": NIGHT_LANTERN_SLOW,
		"incense_interval": 11.0,
		"incense_charge": 7.0,
		"incense_radius": 170.0,
		"incense": [
			{"x": 600.0, "y": 302.0, "name": "稻香祠"},
			{"x": 470.0, "y": 494.0, "name": "田头香火"},
			{"x": 810.0, "y": 494.0, "name": "堤畔香火"},
		],
	}


func _process(delta: float) -> void:
	if not _ready_done:
		return
	_night_mix = move_toward(_night_mix, _target_mix, delta * 2.4)
	var night_layer := _loader.get_night_layer() if _loader != null else null
	if night_layer != null:
		# 主界面不跑敌船，但仍要推进河灯环流与香火计时。
		var no_boats: Array[EnemyBoat] = []
		night_layer.step(delta, no_boats)
	_update_night_alpha()
	_update_bloom()


func set_night(active: bool) -> void:
	_target_mix = 1.0 if active else 0.0
	if not _ready_done:
		_night_mix = _target_mix
		return
	if _loader != null:
		_loader.set_night_preview(active, _night_config())
	_sync_night_layer()


func is_night() -> bool:
	return _target_mix > 0.5


func get_night_mix() -> float:
	return _night_mix


func apply_layout(viewport_size: Vector2) -> void:
	if viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		return
	var portrait := viewport_size.y > viewport_size.x * 1.05
	var scale_value := 1.0
	var offset := Vector2.ZERO
	if portrait:
		var fit := clampf(
			minf(viewport_size.x * 0.98 / WORLD_SIZE.x, viewport_size.y * 0.42 / WORLD_SIZE.y),
			0.40,
			0.98
		)
		# 360×640 等短屏：题额 + 底部选单占去约 1129 逻辑高，城体需缩一档并上移，
		# 避免南河道压住「开始守望」。390×844 及以上保持 0.98 的大沙盘。
		if viewport_size.y < 2300.0:
			var available_h: float = maxf(0.0, viewport_size.y - 1129.0)
			var fit_h: float = clampf(available_h * 0.84 / 1124.0, 0.40, 0.78)
			fit = minf(fit, fit_h)
			offset.y = viewport_size.y * 0.5 - 138.0 - 360.0 * fit
		else:
			offset.y = viewport_size.y * 0.29
		scale_value = fit
		offset.x = (viewport_size.x - WORLD_SIZE.x * scale_value) * 0.5
	else:
		# 横屏：整张沙盘按屏高铺满并略微右移，让城体落在左侧卷轴栏之外；
		# 西河一直延伸到屏幕外，再由 MainMenu 的 0–34% 全高渐变遮罩隐入纸面。
		scale_value = clampf(
			minf(viewport_size.y * 0.98 / WORLD_SIZE.y, viewport_size.x * 0.94 / WORLD_SIZE.x),
			0.66,
			0.80
		)
		var min_offset_x := 500.0 - 340.0 * scale_value
		offset.x = maxf(min_offset_x, viewport_size.x - WORLD_SIZE.x * scale_value - 40.0)
		offset.y = (viewport_size.y - WORLD_SIZE.y * scale_value) * 0.5
	_sandbox_scale = scale_value
	_sandbox_offset = offset
	if _loader != null:
		_loader.position = offset
		_loader.scale = Vector2(scale_value, scale_value)
	_sync_night_layer()
	if _light_layer != null:
		_light_layer.scale = Vector2(scale_value, scale_value)
		_light_layer.offset = offset


func _sync_night_layer() -> void:
	if _loader == null:
		return
	var canvas := _loader.get_node_or_null("NightFX") as CanvasLayer
	if canvas != null:
		canvas.layer = 6
		canvas.scale = Vector2(_sandbox_scale, _sandbox_scale)
		canvas.offset = _sandbox_offset
		canvas.visible = _night_mix > 0.001
	var night_layer := _loader.get_night_layer()
	if night_layer != null:
		night_layer.modulate.a = _night_mix


func _update_night_alpha() -> void:
	if _loader == null:
		return
	var canvas := _loader.get_node_or_null("NightFX") as CanvasLayer
	if canvas != null:
		canvas.visible = _night_mix > 0.001
	var night_layer := _loader.get_night_layer()
	if night_layer != null:
		night_layer.modulate.a = _night_mix
	if _bloom != null:
		_bloom.modulate.a = _night_mix


func _update_bloom() -> void:
	if _bloom == null:
		return
	var night_layer := _loader.get_night_layer() if _loader != null else null
	if night_layer == null or _night_mix <= 0.01:
		_bloom.set_lights([])
		return
	var lights: Array[Dictionary] = []
	for source in night_layer.get_light_sources():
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
