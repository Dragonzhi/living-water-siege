class_name WeatherFX
extends Node
## 天气与光照总控：夜雾、海雾、河灯/香案、泄洪浪与鼠标提灯。
##
## 分层约定（与 GamePlay.tscn 的 CanvasLayer 表一致）：
##   世界 0（水门/稻田水尺 z 20–30）
##   PostFX 5（宣纸后处理 + 夜雾 + 海雾）
##   NightFX 6（河灯/香案本体，已高于压暗层）
##   LightFX 7（加色暖光，低于 HUD）
##   HUD 10 / 弹窗 50 / 调试 100
##
## 海雾完全由关卡 JSON 驱动：
##   "sea_fog": { "enabled": true, "mode": "constant"|"dynamic"|"random",
##                "cycle_sec": 22, "density": 0.78, "evap_mult": 0.6 }
## 视觉为「墨岚纸雕 · 三层剪影」：清晰守望区按相机变换逐帧贴合护城河，
## 外围由三层 SDF 纸雕封闭；泄洪浪 / 河灯 / 鼠标提灯以 smin 并集破雾，
## 望楼信标以局部 alpha 轻揭，保证朱砂倒计时穿雾可读。
## 鼠标光晕：
##   "cursor_light": { "enabled": true, "mode": "lantern"|"subtle"|"auto",
##                     "radius": 128, "strength": 0.9 }
## 兼容旧键 "cursor_light_mode": "subtle"。

signal fog_changed(active: bool)

const MAX_LIGHTS := 16
const MAX_CLEARERS := 8
const MAX_CORRIDORS := 4
var _corridor_fade_time: float = 1.35
const CORRIDOR_START_OFFSET := 22.0
## 清晰守望区：护城河 64 + 最大潮位 8 + 外岸 9 + 呼吸边 17。
const CLEAR_PAD := 98.0
const LANTERN_COLOR := Color("#FFB84D")
const CURSOR_COLOR := Color("#FFC46B")
const SUBTLE_COLOR := Color("#FFE0B0")
const SURGE_COLOR := Color("#CFEFFF")

var network: WaterNetwork = null
var night: LanternNight = null
var watchtower: WatchtowerScout = null
var fort_rect: Rect2 = Rect2()

var night_fog: NightFogOverlay = null
var sea_fog: SeaFogOverlay = null
var light_bloom: LightBloom = null

var _post_parent: Node = null
var _light_layer: CanvasLayer = null
var _time: float = 0.0

var _sea_enabled: bool = false
var _sea_mode: String = "constant"
var _sea_cycle: float = 22.0
var _sea_density: float = 0.78
var _sea_evap_mult: float = 0.6
var _sea_active: bool = false
var _sea_timer: float = 0.0
var _sea_visual: float = 0.0

var _cursor_enabled: bool = false
var _cursor_mode: String = "lantern"
var _cursor_radius: float = 128.0
var _cursor_strength: float = 0.9

var _light_world: Array[Dictionary] = []
var _screen_points := PackedVector2Array()
var _screen_radii := PackedFloat32Array()
var _screen_powers := PackedFloat32Array()
var _bloom_lights: Array[Dictionary] = []

var _clearer_world: Array[Dictionary] = []
var _clearer_points := PackedVector2Array()
var _clearer_radii := PackedFloat32Array()
var _clearer_strengths := PackedFloat32Array()
var _clearer_count: int = 0

var _corridor_active: Dictionary = {}
var _corridor_trails: Array[Dictionary] = []
var _corridor_world: Array[Dictionary] = []
var _corridor_starts := PackedVector2Array()
var _corridor_ends := PackedVector2Array()
var _corridor_radii := PackedFloat32Array()
var _corridor_strengths := PackedFloat32Array()
var _corridor_count: int = 0

var _clear_screen_rect := Rect2()


func setup(
	p_network: WaterNetwork,
	level_data: Dictionary,
	post_parent: Node,
	p_night: LanternNight,
	p_fort_rect: Rect2,
	p_watchtower: WatchtowerScout = null
) -> void:
	network = p_network
	night = p_night
	watchtower = p_watchtower
	_post_parent = post_parent
	fort_rect = p_fort_rect
	_corridor_fade_time = maxf(0.1, float(GameConfig.weather("corridor_linger_sec", 1.35)))
	_parse_sea(level_data)
	_parse_cursor(level_data)
	_build_night_fog(level_data)
	_build_sea_fog()
	_build_light_layer()
	if network != null:
		network.set_sea_fog(_sea_enabled and _sea_active and _sea_mode == "constant", _sea_evap_mult)
	_sea_visual = 1.0 if (_sea_enabled and _sea_mode == "constant") else 0.0
	if sea_fog != null:
		sea_fog.set_density(_sea_density * _sea_visual)


func _parse_sea(level_data: Dictionary) -> void:
	var value: Variant = level_data.get("sea_fog", {})
	var config: Dictionary = value if value is Dictionary else {}
	_sea_enabled = bool(config.get("enabled", false))
	_sea_mode = str(config.get("mode", "constant")).to_lower()
	if _sea_mode != "dynamic" and _sea_mode != "random":
		_sea_mode = "constant"
	_sea_cycle = maxf(6.0, float(config.get("cycle_sec", GameConfig.weather("fog_cycle_sec", 22.0))))
	_sea_density = clampf(float(config.get("density", 0.78)), 0.0, 1.5)
	_sea_evap_mult = clampf(
		float(config.get("evap_mult", GameConfig.field("fog_evap_mult", 0.6))), 0.1, 1.0
	)
	_sea_active = _sea_enabled and _sea_mode == "constant"
	_sea_timer = _sea_cycle
	if _sea_enabled and _sea_mode == "dynamic":
		# 首轮海雾提前到约半周期，避免第 6 关在 22 秒前破门时玩家从未见过雾。
		_sea_timer = maxf(6.0, _sea_cycle * 0.55)
	elif _sea_enabled and _sea_mode == "random":
		_sea_timer = randf_range(_sea_cycle * 0.45, _sea_cycle * 0.8)


func _parse_cursor(level_data: Dictionary) -> void:
	_cursor_enabled = false
	_cursor_mode = "lantern"
	_cursor_radius = float(GameConfig.weather("cursor_clear_radius", 128.0))
	_cursor_strength = 0.62
	var value: Variant = level_data.get("cursor_light", null)
	if value is Dictionary:
		var config: Dictionary = value
		_cursor_enabled = bool(config.get("enabled", true))
		_cursor_mode = str(config.get("mode", "lantern")).to_lower()
		_cursor_radius = maxf(48.0, float(config.get("radius", GameConfig.weather("cursor_clear_radius", 128.0))))
		_cursor_strength = clampf(float(config.get("strength", 0.62)), 0.0, 1.0)
	elif value is String:
		_cursor_enabled = true
		_cursor_mode = str(value).to_lower()
	elif value is bool:
		_cursor_enabled = bool(value)
	var legacy := str(level_data.get("cursor_light_mode", "")).to_lower()
	if legacy != "":
		_cursor_enabled = true
		_cursor_mode = legacy
	# 旧版 subtle 是白昼的纸面微光；本轮起白昼完全关闭，统一收敛成夜/雾提灯。
	_cursor_mode = "lantern"
	# 严格限定：仅夜关，或当前海雾生效时可用。第 2 关等晴天关不配置即无光。
	if _cursor_enabled and night == null and not _sea_enabled:
		_cursor_enabled = false
	if not _cursor_enabled and (night != null or _sea_enabled):
		_cursor_enabled = true
	_cursor_radius = clampf(_cursor_radius, 110.0, 160.0)
	_cursor_strength = clampf(_cursor_strength, 0.50, 0.72)


func _build_night_fog(level_data: Dictionary) -> void:
	if night == null:
		return
	var night_value: Variant = level_data.get("night", {})
	var night_config: Dictionary = night_value if night_value is Dictionary else {}
	var density := clampf(float(night_config.get("fog_density", 0.66)) * 1.35, 0.0, 1.35)
	night_fog = NightFogOverlay.new()
	night_fog.name = "NightFog"
	_post_parent.add_child(night_fog)
	night_fog.set_strength(density)


func _build_sea_fog() -> void:
	if not _sea_enabled:
		return
	sea_fog = SeaFogOverlay.new()
	sea_fog.name = "SeaFog"
	_post_parent.add_child(sea_fog)
	sea_fog.set_density(0.0)
	sea_fog.set_night_mix(1.0 if night != null else 0.0)


func _build_light_layer() -> void:
	if night == null and not _sea_enabled and not _cursor_enabled:
		return
	_light_layer = CanvasLayer.new()
	_light_layer.name = "LightFX"
	_light_layer.layer = 7
	_light_layer.follow_viewport_enabled = true
	add_child(_light_layer)
	light_bloom = LightBloom.new()
	light_bloom.name = "LightBloom"
	_light_layer.add_child(light_bloom)


func is_sea_fog_enabled() -> bool:
	return _sea_enabled


func is_sea_fog_active() -> bool:
	return _sea_enabled and _sea_active


func is_cursor_enabled() -> bool:
	if not _cursor_enabled or _cursor_strength <= 0.0001:
		return false
	if night != null:
		return true
	# 海雾关只在雾幕真正起来时提灯；雾散后立刻收回，白昼画面保持纯净。
	return _sea_enabled and (_sea_active or _sea_visual > 0.035)


func get_cursor_radius() -> float:
	return _cursor_radius


func get_cursor_mode() -> String:
	return _cursor_mode


func get_cursor_strength() -> float:
	## 用于雾幕挖洞与船只显形的强度，不是屏幕加色亮度。
	if not is_cursor_enabled():
		return 0.0
	if night != null:
		return _cursor_strength
	return _cursor_strength * smoothstep(0.0, 0.55, _sea_visual)


func get_cursor_glow_alpha() -> float:
	## 加色辉光极克制：夜关 0.23，海雾 0.09，绝不刷成发白亮球。
	if night != null:
		return 0.23
	if _sea_enabled:
		return 0.09
	return 0.0


func get_cursor_glow_color() -> Color:
	return CURSOR_COLOR if night != null else SUBTLE_COLOR


func get_sea_visual() -> float:
	return _sea_visual


func step(
	delta: float,
	boats: Array[EnemyBoat],
	surges: Array[WaterSurge],
	cursor_world: Vector2,
	cursor_alpha: float,
	cursor_active: bool
) -> void:
	_time += delta
	_step_sea(delta)
	_sync_city_rect()
	_collect_lights(surges, cursor_world, cursor_alpha, cursor_active)
	_collect_clearers()
	_collect_corridors(surges, delta)
	_apply_fog_lights(cursor_world, cursor_alpha, cursor_active)
	_apply_bloom(cursor_world, cursor_alpha, cursor_active)
	_update_boat_visibility(boats, cursor_world, cursor_alpha, cursor_active)


func _step_sea(delta: float) -> void:
	if not _sea_enabled:
		return
	if _sea_mode == "constant":
		_sea_active = true
	else:
		_sea_timer -= delta
		if _sea_timer <= 0.0:
			_sea_active = not _sea_active
			if _sea_mode == "dynamic":
				_sea_timer = _sea_cycle
			else:
				_sea_timer = randf_range(_sea_cycle * 0.62, _sea_cycle * 1.25)
			if network != null:
				network.set_sea_fog(_sea_active, _sea_evap_mult)
			fog_changed.emit(_sea_active)
	var target_visual: float = 1.0 if _sea_active else 0.0
	_sea_visual = move_toward(_sea_visual, target_visual, delta * 0.55)
	if sea_fog != null:
		sea_fog.set_density(_sea_density * _sea_visual)


func _sync_city_rect() -> void:
	if sea_fog == null:
		return
	# 清晰区 = 城体 + 环城护城河 + 潮位 + 外岸 + 17px 呼吸边；
	# 用相机 / 画布变换换算到当前屏幕像素，横屏、超宽屏与竖屏都严丝合缝。
	var transform := get_viewport().get_canvas_transform()
	var clear := fort_rect.grow(CLEAR_PAD)
	var top_left: Vector2 = transform * clear.position
	var bottom_right: Vector2 = transform * clear.end
	_clear_screen_rect = Rect2(top_left, bottom_right - top_left)
	sea_fog.set_clear_rect_px(_clear_screen_rect)


func _collect_lights(
	surges: Array[WaterSurge],
	cursor_world: Vector2,
	cursor_alpha: float,
	cursor_active: bool
) -> void:
	_light_world.clear()
	if night != null:
		for light in night.get_light_sources():
			_light_world.append(light)
	for surge in surges:
		if surge == null or surge.finished:
			continue
		_light_world.append({
			"pos": surge.position,
			"radius": surge.width * 2.1 + 40.0,
			"power": 0.88,
			"color": SURGE_COLOR,
			"glow_radius": surge.width * 1.5 + 36.0,
			"glow_alpha": 0.24,
			"phase": float(surge.get_instance_id() % 17),
			"kind": "surge",
		})
	var cursor_power: float = cursor_alpha * get_cursor_strength() if (cursor_active and is_cursor_enabled()) else 0.0
	var list_count: int = mini(_light_world.size(), MAX_LIGHTS)
	_screen_points.resize(list_count)
	_screen_radii.resize(list_count)
	_screen_powers.resize(list_count)
	_bloom_lights.clear()
	var transform := get_viewport().get_canvas_transform()
	var scale: float = maxf(0.001, transform.get_scale().x)
	for i in range(list_count):
		var light: Dictionary = _light_world[i]
		var world_pos: Vector2 = light.get("pos", Vector2.ZERO)
		var world_radius: float = maxf(4.0, float(light.get("radius", 60.0)))
		_screen_points[i] = transform * world_pos
		_screen_radii[i] = world_radius * scale
		_screen_powers[i] = clampf(float(light.get("power", 1.0)), 0.0, 1.0)
		var color: Color = light.get("color", LANTERN_COLOR)
		var glow_radius: float = maxf(8.0, float(light.get("glow_radius", world_radius * 0.92)))
		var glow_alpha: float = clampf(float(light.get("glow_alpha", 0.30)), 0.0, 0.8)
		var glow_power: float = clampf(float(light.get("power", 1.0)), 0.0, 1.0)
		_bloom_lights.append({
			"pos": world_pos,
			"radius": glow_radius,
			"color": Color(color.r, color.g, color.b, glow_alpha),
			"power": glow_power,
			"phase": float(light.get("phase", 0.0)),
		})
	# 鼠标提灯不是“实体灯”，只进入雾幕 cursor uniform 与极克制的加色辉光。
	if cursor_power > 0.001:
		var glow_color := get_cursor_glow_color()
		var glow_alpha := get_cursor_glow_alpha()
		_bloom_lights.append({
			"pos": cursor_world,
			"radius": _cursor_radius * 1.06,
			"color": Color(glow_color.r, glow_color.g, glow_color.b, glow_alpha),
			"power": cursor_alpha * 0.92,
			"phase": 0.0,
		})


func _collect_clearers() -> void:
	## 纸雕雾的破雾通道：泄洪浪优先，河灯 / 香案其次，最多 8 个。
	## 与旧的“在雾幕上挖圆孔”不同，Shader 用 smin 把三层轮廓整体顶开。
	_clearer_world.clear()
	if sea_fog == null:
		_clearer_count = 0
		return
	for light in _light_world:
		if light.get("kind", "") != "surge":
			_append_clearer(light, 0.56, 0.72)
	var transform := get_viewport().get_canvas_transform()
	var scale: float = maxf(0.001, transform.get_scale().x)
	_clearer_count = _clearer_world.size()
	_clearer_points.resize(_clearer_count)
	_clearer_radii.resize(_clearer_count)
	_clearer_strengths.resize(_clearer_count)
	for i in range(_clearer_count):
		var clearer: Dictionary = _clearer_world[i]
		_clearer_points[i] = transform * Vector2(clearer.get("pos", Vector2.ZERO))
		_clearer_radii[i] = maxf(16.0, float(clearer.get("radius", 60.0))) * scale
		_clearer_strengths[i] = clampf(float(clearer.get("strength", 0.9)), 0.0, 1.0)


func _append_clearer(light: Dictionary, radius_ratio: float, strength: float) -> void:
	if _clearer_world.size() >= MAX_CLEARERS:
		return
	_clearer_world.append({
		"pos": light.get("pos", Vector2.ZERO),
		"radius": maxf(24.0, float(light.get("radius", 60.0)) * radius_ratio),
		"strength": strength,
	})


func _collect_corridors(surges: Array[WaterSurge], delta: float) -> void:
	## 活跃浪潮：闸口外缘 → 浪头，用胶囊走廊整段劈开纸雕；
	## 浪消散后保留 1.35 秒尾迹，半径收缩、强度淡出，让雾幕重新合拢。
	_corridor_world.clear()
	if sea_fog == null or _sea_density * _sea_visual <= 0.01:
		_corridor_active.clear()
		_corridor_trails.clear()
		_corridor_count = 0
		return

	var active_ids: Dictionary = {}
	for surge in surges:
		if surge == null or not is_instance_valid(surge) or surge.finished:
			continue
		var gate: WaterNetwork.Gate = network.get_gate(surge.gate_id) if network != null else null
		if gate == null:
			continue
		var start: Vector2 = gate.position + gate.facing * CORRIDOR_START_OFFSET
		var data := {
			"start": start,
			"end": surge.position,
			"radius": surge.width * 0.92 + 30.0,
			"strength": 0.98,
		}
		var id: int = int(surge.get_instance_id())
		_corridor_active[id] = data
		active_ids[id] = true

	for id_value in _corridor_active.keys():
		if active_ids.has(id_value):
			continue
		var trail: Dictionary = _corridor_active[id_value]
		trail["base_radius"] = float(trail.get("radius", 40.0))
		trail["age"] = 0.0
		_corridor_trails.append(trail)
		_corridor_active.erase(id_value)

	for i in range(_corridor_trails.size() - 1, -1, -1):
		var trail: Dictionary = _corridor_trails[i]
		var age: float = float(trail.get("age", 0.0)) + delta
		trail["age"] = age
		var t: float = clampf(age / _corridor_fade_time, 0.0, 1.0)
		if t >= 1.0:
			_corridor_trails.remove_at(i)
			continue
		var base_radius: float = float(trail.get("base_radius", 40.0))
		trail["radius"] = base_radius * (1.0 - t * t)
		trail["strength"] = 0.98 * pow(1.0 - t, 1.5)

	for data in _corridor_active.values():
		_corridor_world.append(data)
	for trail in _corridor_trails:
		_corridor_world.append(trail)
	if _corridor_world.size() > MAX_CORRIDORS:
		_corridor_world.resize(MAX_CORRIDORS)

	var transform := get_viewport().get_canvas_transform()
	var scale: float = maxf(0.001, transform.get_scale().x)
	_corridor_count = _corridor_world.size()
	_corridor_starts.resize(_corridor_count)
	_corridor_ends.resize(_corridor_count)
	_corridor_radii.resize(_corridor_count)
	_corridor_strengths.resize(_corridor_count)
	for i in range(_corridor_count):
		var data: Dictionary = _corridor_world[i]
		_corridor_starts[i] = transform * Vector2(data.get("start", Vector2.ZERO))
		_corridor_ends[i] = transform * Vector2(data.get("end", Vector2.ZERO))
		_corridor_radii[i] = maxf(8.0, float(data.get("radius", 40.0))) * scale
		_corridor_strengths[i] = clampf(float(data.get("strength", 1.0)), 0.0, 1.0)


func _distance_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var denom: float = ab.length_squared()
	if denom <= 0.0001:
		return point.distance_to(a)
	var t: float = clampf((point - a).dot(ab) / denom, 0.0, 1.0)
	return point.distance_to(a + ab * t)


func _apply_fog_lights(cursor_world: Vector2, cursor_alpha: float, cursor_active: bool) -> void:
	var transform := get_viewport().get_canvas_transform()
	var scale: float = maxf(0.001, transform.get_scale().x)
	var cursor_screen: Vector2 = transform * cursor_world
	var cursor_power: float = 0.0
	if cursor_active and is_cursor_enabled():
		cursor_power = clampf(cursor_alpha * get_cursor_strength(), 0.0, 1.0)
	if night_fog != null:
		night_fog.set_light_sources(
			_screen_points,
			_screen_radii,
			_screen_powers,
			_screen_points.size()
		)
		night_fog.set_cursor(cursor_screen, _cursor_radius * scale, cursor_power)
	if sea_fog != null:
		sea_fog.set_clearers(
			_clearer_points,
			_clearer_radii,
			_clearer_strengths,
			_clearer_count
		)
		sea_fog.set_corridors(
			_corridor_starts,
			_corridor_ends,
			_corridor_radii,
			_corridor_strengths,
			_corridor_count
		)
		sea_fog.set_cursor(cursor_screen, _cursor_radius * scale, cursor_power)
		_apply_beacon(transform, scale)


func _apply_beacon(transform: Transform2D, scale: float) -> void:
	## 望楼在护城河外围，纸雕雾会半掩塔身；用局部 alpha 轻揭，
	## 让朱砂倒计时环与望气虚线始终可读，不整块挖空、不丢机制信息。
	if watchtower == null or not is_instance_valid(watchtower):
		sea_fog.set_beacon(Vector2(-99999.0, -99999.0), 1.0, 0.0)
		return
	var screen: Vector2 = transform * watchtower.position
	var radius := 64.0
	var strength := 0.58
	match watchtower.phase:
		WatchtowerScout.PHASE_WARNING:
			radius = 78.0
			strength = 0.95
		WatchtowerScout.PHASE_SWEEPING:
			radius = 74.0
			strength = 0.90
	sea_fog.set_beacon(screen, radius * scale, strength)


func _apply_bloom(_cursor_world: Vector2, _cursor_alpha: float, _cursor_active: bool) -> void:
	if light_bloom == null:
		return
	light_bloom.set_lights(_bloom_lights)


func _update_boat_visibility(
	boats: Array[EnemyBoat],
	cursor_world: Vector2,
	cursor_alpha: float,
	cursor_active: bool
) -> void:
	## 海雾不再单独压敌船 alpha：98.5% 纸雕厚雾已在视觉上封死外河，
	## 提灯拨开 / 放浪切开雾幕的瞬间，底层敌船必须立即原样现形。
	## 这里只做“完全被厚雾盖住”的绘制剔除，绝不改 alpha；
	## 剔除范围与 Shader 的 clearer/cursor 同步，拨雾时会立刻恢复绘制。
	var base_visibility := 1.0
	if _sea_visual <= 0.01 and night != null:
		base_visibility = 0.32
	var cursor_reveal: float = cursor_alpha if (cursor_active and is_cursor_enabled()) else 0.0
	for boat in boats:
		if boat == null or not is_instance_valid(boat):
			continue
		if boat.dead or boat.retreating:
			boat.set_fog_visibility(1.0)
			boat.set_fog_culled(false)
			continue
		if _sea_visual > 0.01:
			# 海雾中 alpha 恒为 1：提灯 / 浪头的显形完全交给雾幕 SDF 剔除；
			# 不再逐船跑 16 盏灯的距离循环，也避免“拨开雾了船还隐身”。
			boat.set_fog_visibility(1.0)
			boat.set_fog_culled(_is_boat_deep_in_fog(boat.position, cursor_world, cursor_active))
			continue
		var exposure := 0.0
		for light in _light_world:
			var radius: float = maxf(4.0, float(light.get("radius", 60.0)))
			var distance: float = boat.position.distance_to(light.get("pos", Vector2.ZERO))
			if distance >= radius:
				continue
			var power: float = clampf(float(light.get("power", 1.0)), 0.0, 1.0)
			exposure = maxf(exposure, (1.0 - distance / radius) * power)
		if cursor_reveal > 0.001 and _cursor_radius > 1.0:
			var cursor_distance: float = boat.position.distance_to(cursor_world)
			if cursor_distance < _cursor_radius:
				exposure = maxf(exposure, (1.0 - cursor_distance / _cursor_radius) * cursor_reveal)
		var visibility: float = lerpf(base_visibility, 1.0, clampf(exposure * 1.35, 0.0, 1.0))
		boat.set_fog_visibility(clampf(visibility, 0.12, 1.0))
		boat.set_fog_culled(_is_boat_deep_in_fog(boat.position, cursor_world, cursor_active))


func _is_boat_deep_in_fog(world_pos: Vector2, cursor_world: Vector2, cursor_active: bool) -> bool:
	## 只在船体完全落入第三层厚雾、且远离任何拨雾场时剔除绘制。
	## 与 Shader 同一套 push/tier3 公式，起雾合拢途中绝不提前藏船。
	if _clear_screen_rect.size.x <= 1.0:
		return false
	var transform := get_viewport().get_canvas_transform()
	var screen: Vector2 = transform * world_pos
	var half: Vector2 = _clear_screen_rect.size * 0.5
	var d := _sd_rounded_box_cpu(screen - _clear_screen_rect.get_center(), half, 42.0)
	var density: float = _sea_density * _sea_visual
	var reveal := smoothstep(0.0, 0.78, density)
	var viewport_size := get_viewport().get_visible_rect().size
	var push := (1.0 - reveal) * (maxf(viewport_size.x, viewport_size.y) * 1.15 + 420.0)
	if d <= push + 92.0 + 16.0:
		return false
	var scale: float = maxf(0.001, transform.get_scale().x)
	if cursor_active:
		var cursor_screen: Vector2 = transform * cursor_world
		if screen.distance_to(cursor_screen) <= _cursor_radius * scale + 44.0:
			return false
	for i in range(_clearer_count):
		if screen.distance_to(_clearer_points[i]) <= _clearer_radii[i] + 44.0:
			return false
	for corridor in _corridor_world:
		var a: Vector2 = corridor.get("start", Vector2.ZERO)
		var b: Vector2 = corridor.get("end", Vector2.ZERO)
		var radius: float = float(corridor.get("radius", 0.0))
		if _distance_to_segment(world_pos, a, b) <= radius + 44.0:
			return false
	return true


func _sd_rounded_box_cpu(p: Vector2, b: Vector2, r: float) -> float:
	var q := Vector2(absf(p.x), absf(p.y)) - b + Vector2(r, r)
	var outside := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length()
	return outside + minf(maxf(q.x, q.y), 0.0) - r
