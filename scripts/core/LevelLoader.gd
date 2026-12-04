class_name LevelLoader
extends Node2D
## 关卡装载器与沙盘地图渲染器。
## 只读取 JSON、实例化实体视图、绘制城墙/水道/暗渠/宣纸地形。
## 水网数值全部在 WaterNetwork 中，视图不反向写模拟。

const WATER_SHADER := preload("res://shaders/water_flow.gdshader")
## 敌船等河道动态物共享的末端羽化材质；只按世界坐标压 alpha，不覆盖地形。
const RIVER_MASK_SHADER := preload("res://shaders/river_bounds_mask.gdshader")
## 定版手调永昌堡周边写意地形：2200×1500 逻辑画布，单色白线（内建分层透明度），
## 以一张静态纹理承担全部地形线稿，运行时 1 个 Sprite2D / 1 个 draw call。
const TERRAIN_TEXTURE := preload("res://assets/terrain/yongchang_contours.svg")
## SVG viewBox="-1100 -750 2200 1500"，原点即永昌堡中心。
## 导入时可下调 svg/scale 控制显存；这里按纹理实际宽度自动反算世界尺寸。
const TERRAIN_SOURCE_SIZE := Vector2(2200.0, 1500.0)

## 护城河静态堤岸比水面外扩的像素量；水面圆角 = 堤岸圆角 - 该值。
const MOAT_BANK_GROW := 9.0
const MOAT_GAP := 64.0
## 竖屏专属望楼锚点：从 (1160,48) 向西南内收约 110px，落在北河道以东、
## 东河道以北的空白区，镜头按堡体居中放大后仍完整可见且不裁右缘。
const PORTRAIT_TOWER_POSITION := Vector2(1050.0, 32.0)
const RIVER_HALF_WIDTH := 34.0
## 羽化遮罩横向多留 18px：覆盖未随船旋转的血条（最远约 43px）与尾迹，
## 纵向 fade_inner -> fade_outer 仍严格按河道长度，不受影响。
const RIVER_MASK_HALF_WIDTH := RIVER_HALF_WIDTH + 18.0


static func moat_corner_radius(moat_size: Vector2) -> float:
	## 与 water_flow.gdshader 的 moat_corner_radius 保持同一公式，
	## 主界面十字水席与局内环城水席因此共用同一套外缘圆角。
	var half := moat_size * 0.5
	return clampf(minf(half.x, half.y) * 0.075, 10.0, 30.0)


var network: WaterNetwork = null
var level_data: Dictionary = {}
var fort_rect: Rect2 = Rect2()
var playfield_bounds: Rect2 = Rect2()
var river_bounds: Rect2 = Rect2()

## 构图参数：外河道固定世界长度，与视口尺寸脱钩；横屏/竖屏各用一组。
@export var landscape_river_ew: float = 235.0
@export var landscape_river_ns: float = 155.0
@export var portrait_river_ew: float = 150.0
@export var portrait_river_ns: float = 230.0
@export var camera_padding: float = 18.0
@export var river_fade_length: float = 48.0

var _portrait: bool = false
var _river_ew: float = 235.0
var _river_ns: float = 155.0
var river_mask_material: ShaderMaterial = null

var _terrain_sprite: Sprite2D = null
var _terrain_scale: float = 1.0
var _terrain_base_scale: float = 1.0
var _terrain_portrait_mult: float = 1.0
var _terrain_offset: Vector2 = Vector2.ZERO
var _terrain_day_color: Color = Color("#6E5E48")
var _terrain_night_color: Color = Color("#587894")
var _terrain_day_alpha: float = 0.95
var _terrain_night_alpha: float = 0.65
var _surge_range_ratios: Array[float] = [0.50, 0.75, 0.90]
var terrain_ready: bool = false

class StaticWorldArt extends Node2D:
	var loader: LevelLoader = null

	func _draw() -> void:
		if loader != null:
			# 一次性烘焙：宣纸底纹、城内地坪、护城河静态渠床、城内暗渠与城墙敌台。
			# 运行时只剩波光、水纹与角色层，静态地形每帧 1 张纹理。
			# 先铺护城河外岸，再铺城内地坪：外岸整块填充会盖住庭院，
			# 顺序反过来才能让地坪石缝与夜靛罩层真正露出来。
			loader._draw_static_moat(self)
			loader._draw_static_ground(self)
			loader._draw_static_canal_bed(self)
			loader._draw_culvert_ring_static(self)
			loader._draw_walls(self)
			loader._draw_towers(self)
			loader._draw_tower_actor_static(self)


class BaseArt extends Node2D:
	var loader: LevelLoader = null

	func _draw() -> void:
		if loader != null:
			loader._draw_base_layer(self)


class MoatArt extends Node2D:
	var loader: LevelLoader = null

	func _draw() -> void:
		if loader != null:
			loader._draw_moat_and_waves(self)


class CanalArt extends Node2D:
	var loader: LevelLoader = null

	func _draw() -> void:
		if loader != null:
			loader._draw_canals(self)


class WorldArt extends Node2D:
	var loader: LevelLoader = null

	func _draw() -> void:
		if loader != null:
			loader._draw_world_layer(self)


class WorldFxArt extends Node2D:
	var loader: LevelLoader = null

	func _draw() -> void:
		if loader != null:
			loader._draw_culvert_ring(self)
			loader._draw_transfers(self)


class ReedArt extends Node2D:
	var loader: LevelLoader = null

	func _draw() -> void:
		if loader != null:
			loader._draw_reeds(self)


var gate_views: Dictionary = {}
var valve_views: Dictionary = {}
var field_views: Dictionary = {}
var academy_view: AcademyWheel = null
var watchtower_view: WatchtowerScout = null
var lantern_night: LanternNight = null
var _night_canvas: CanvasLayer = null

## 主界面装饰沙盘：不铺自身纸底（交给全屏宣纸），外河收成短段，
## 并隐藏水位尺等实战 HUD 元素。局内保持默认 false，行为完全不变。
var preview_mode: bool = false
var preview_night: bool = false
var preview_night_config: Dictionary = {}

var _actors: Node2D = null
var _time: float = 0.0
var _tide_moat_offset: float = 0.0
var _tide_phase: StringName = &""
var _tide_enabled: bool = false
var _water_layers: Array[Dictionary] = []
var _water_edges: Array[Line2D] = []
var _water_edge_points: PackedVector2Array = PackedVector2Array()
var _transfer_glows: Array[PulseGlow] = []
var _hover_key: String = ""
var _hovered: Dictionary = {}
var _font_sans: Font
var _static_world_texture: ImageTexture = null
var _static_world_baking: bool = false
var _bake_generation: int = 0
var _bake_restart_queued: bool = false
var _font_serif: Font
var _base_art: BaseArt = null
var _moat_art: MoatArt = null
var _canal_art: CanalArt = null
var _world_art: WorldArt = null
var _world_fx_art: WorldFxArt = null
var _reed_art: ReedArt = null
var _canal_image: Image = null
var _canal_texture: ImageTexture = null
var _canal_last_west: float = -999.0
var _canal_last_east: float = -999.0
var _touch_hit_scale: float = 1.0

# 书院鎏金蓄能环外缘约 61px，阀门菱形外缘 23.4px；再加 16px 留白。
const ACADEMY_RING_RADIUS := 61.0
const VALVE_DIAMOND_RADIUS := 23.4
const ACADEMY_VALVE_MIN_GAP := 16.0


func _ready() -> void:
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_build_canal_texture()
	_ensure_art_layers()


func _build_canal_texture() -> void:
	## 城内横渠的压差渐变用一张 128×1 贴图表达，替代 14 段 draw_rect。
	## 只在压力变化超过 0.5% 时重写像素，避免 GradientTexture2D 每帧重建。
	_canal_image = Image.create(128, 1, false, Image.FORMAT_RGBA8)
	for x in range(128):
		_canal_image.set_pixel(x, 0, ThemePalette.WATER_LOW)
	_canal_texture = ImageTexture.create_from_image(_canal_image)


func _ensure_art_layers() -> void:
	## 静态地形拆层：每层命令只在关卡载入/烘焙完成时重建一次；
	## 只有护城河波光、渠道流水、暗渠流光与芦苇逐帧重绘。
	if _base_art != null:
		return
	_base_art = BaseArt.new()
	_base_art.name = "BaseArt"
	_base_art.loader = self
	_base_art.z_index = 0
	add_child(_base_art)
	# 定版写意地形贴图：单张 Sprite 常驻，位于纸底之上、城体/水体之下。
	# SVG 原点即永昌堡中心，局内按 fort_center + 配置偏移摆放。
	_terrain_sprite = Sprite2D.new()
	_terrain_sprite.name = "TerrainContours"
	_terrain_sprite.centered = true
	_terrain_sprite.z_index = 1
	_terrain_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_terrain_sprite.texture = TERRAIN_TEXTURE
	_terrain_sprite.visible = false
	add_child(_terrain_sprite)
	_moat_art = MoatArt.new()
	_moat_art.name = "MoatArt"
	_moat_art.loader = self
	_moat_art.z_index = 6
	add_child(_moat_art)
	# FortArt 的地坪与夜靛罩层已并入静态世界贴图，不再单独逐帧绘制。
	_canal_art = CanalArt.new()
	_canal_art.name = "CanalArt"
	_canal_art.loader = self
	# 城内干渠必须高于烘焙后的静态世界贴图（z=4），否则压差水色与水线会被渠床盖住。
	_canal_art.z_index = 5
	add_child(_canal_art)
	_world_art = WorldArt.new()
	_world_art.name = "WorldArt"
	_world_art.loader = self
	_world_art.z_index = 4
	add_child(_world_art)
	_world_fx_art = WorldFxArt.new()
	_world_fx_art.name = "WorldFxArt"
	_world_fx_art.loader = self
	_world_fx_art.z_index = 4
	add_child(_world_fx_art)
	_reed_art = ReedArt.new()
	_reed_art.name = "ReedArt"
	_reed_art.loader = self
	_reed_art.z_index = 4
	add_child(_reed_art)


func _process(delta: float) -> void:
	_time += delta
	_update_water_surfaces()
	_update_transfer_glows()
	if _moat_art != null:
		_moat_art.queue_redraw()
	if _canal_art != null:
		_canal_art.queue_redraw()
	if _world_fx_art != null:
		_world_fx_art.queue_redraw()
	if _reed_art != null:
		_reed_art.queue_redraw()


func load_level(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("关卡文件无法打开：%s" % path)
		return false
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("关卡 JSON 解析失败：%s" % path)
		return false
	level_data = parsed
	_apply_layout_config()
	network = WaterNetwork.new()
	if not network.configure(level_data):
		push_error("水网拓扑校验失败：%s" % network.last_error)
		return false
	if preview_mode and preview_night:
		# 主界面用同一张白天地图原地换夜，避免再实例化一套不同布局的夜关。
		network.theme_mode = &"lantern_night"
		if not preview_night_config.is_empty():
			level_data["night"] = preview_night_config.duplicate(true)

	fort_rect = Rect2(network.fort_center - network.fort_half, network.fort_half * 2.0)
	_portrait = _detect_portrait()
	_apply_river_lengths()
	_update_river_mask_material()
	_rebuild_playfield_bounds()
	_ensure_art_layers()
	_configure_terrain()
	_clear_actors()
	_hover_key = ""
	_hovered = {}
	_build_views()
	_validate_layout_clearances()
	_build_water_surfaces()
	_build_night_ambience()
	_static_world_texture = null
	_request_static_world_bake()
	_refresh_all_layers()
	return true


func set_night_preview(enabled: bool, night_config: Dictionary = {}) -> void:
	## 主界面昼夜切换只更新调色盘与河灯，不重建关卡、不叠加第二张地图。
	if network == null:
		preview_night = enabled
		return
	if not night_config.is_empty():
		preview_night_config = night_config.duplicate(true)
		level_data["night"] = preview_night_config.duplicate(true)
	preview_night = enabled
	var target: StringName = &"lantern_night" if enabled else &"day"
	var ambience_matches: bool = (enabled and lantern_night != null) or (not enabled and lantern_night == null)
	if network.theme_mode == target and ambience_matches:
		return
	network.theme_mode = target
	for layer in _water_layers:
		var material: ShaderMaterial = layer.get("material")
		if material != null:
			material.set_shader_parameter("night_amount", 1.0 if enabled else 0.0)
	for field_id in field_views.keys():
		var field_view := field_views.get(field_id) as RiceField
		if field_view != null:
			field_view.set_night_mode(enabled)
	# 渠道压差贴图按当前昼夜取色；主题变化时必须强制重写一次 128×1 像素。
	_canal_last_west = -999.0
	_canal_last_east = -999.0
	if enabled:
		_build_night_ambience()
	else:
		_clear_night_ambience()
	_request_static_world_bake()
	_apply_terrain_theme()
	_refresh_all_layers()


func _validate_layout_clearances() -> void:
	## 启动期轻量校验：防止自制 JSON 把关阀摆到书院蓄能环上。
	## 阈值 = 环外缘 61 + 阀菱形 23.4 + 留白 16 = 100.4px。
	if network == null or network.academy == null:
		return
	var academy_center: Vector2 = network.academy.position
	var min_distance: float = ACADEMY_RING_RADIUS + VALVE_DIAMOND_RADIUS + ACADEMY_VALVE_MIN_GAP
	for valve_id in network.valve_order:
		var valve := network.get_valve(valve_id)
		if valve == null:
			continue
		var distance: float = academy_center.distance_to(valve.position)
		if distance < min_distance:
			push_warning(
				"[LevelLoader] 关卡 %s：阀门 %s 距书院中心 %.1fpx，小于安全间距 %.1fpx，可能压住金色蓄能环。"
				% [String(network.level_id), String(valve.id), distance, min_distance]
			)


func _refresh_all_layers() -> void:
	if _base_art != null:
		_base_art.queue_redraw()
	if _moat_art != null:
		_moat_art.queue_redraw()
	if _canal_art != null:
		_canal_art.queue_redraw()
	if _world_art != null:
		_world_art.queue_redraw()
	if _world_fx_art != null:
		_world_fx_art.queue_redraw()
	if _reed_art != null:
		_reed_art.queue_redraw()


func _request_static_world_bake() -> void:
	## 每次换夜/换昼都递增代次；旧主题的烘焙结果回来时直接丢弃并重烘。
	_bake_generation += 1
	_static_world_texture = null
	if _static_world_baking:
		_bake_restart_queued = true
		return
	call_deferred("_start_static_world_bake")


func _start_static_world_bake() -> void:
	if _static_world_texture != null or _static_world_baking or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	_static_world_baking = true
	var generation := _bake_generation
	var bake_scale := 1.5
	var viewport := SubViewport.new()
	viewport.name = "StaticWorldBakeViewport"
	viewport.size = Vector2i(int(network.world_size.x * bake_scale), int(network.world_size.y * bake_scale))
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := StaticWorldArt.new()
	art.name = "StaticWorldArt"
	art.loader = self
	art.scale = Vector2(bake_scale, bake_scale)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(_on_static_world_bake_done.bind(viewport, generation), CONNECT_ONE_SHOT)


func _on_static_world_bake_done(viewport: SubViewport, generation: int) -> void:
	_static_world_baking = false
	if not is_instance_valid(viewport):
		return
	if generation != _bake_generation:
		# 主题已再次切换，这张贴图属于旧昼夜调色，不能贴到新城堡上。
		viewport.queue_free()
		_bake_restart_queued = false
		call_deferred("_start_static_world_bake")
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		_static_world_texture = ImageTexture.create_from_image(image)
	viewport.queue_free()
	if watchtower_view != null:
		watchtower_view.set_world_baked(true)
	if _world_art != null:
		_world_art.queue_redraw()
	if _bake_restart_queued:
		_bake_restart_queued = false
		call_deferred("_start_static_world_bake")


func _draw_tower_actor_static(canvas: CanvasItem) -> void:
	if watchtower_view == null:
		return
	canvas.draw_set_transform(watchtower_view.position, 0.0, Vector2.ONE)
	watchtower_view._draw_tower_body(canvas)
	watchtower_view._draw_tower_ring_static(canvas)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _clear_actors() -> void:
	gate_views.clear()
	valve_views.clear()
	field_views.clear()
	academy_view = null
	watchtower_view = null
	_clear_night_ambience()
	_clear_water_surfaces()
	if _actors != null and is_instance_valid(_actors):
		remove_child(_actors)
		_actors.queue_free()
	_actors = null


func _build_views() -> void:
	_actors = Node2D.new()
	_actors.name = "Actors"
	add_child(_actors)

	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field == null:
			continue
		var view := RiceField.new()
		_actors.add_child(view)
		view.setup(field, network)
		if preview_mode:
			# 主界面是古建插画，不显示实战稻田水位尺。
			view.set_gauge_visible(false)
		field_views[field_id] = view

	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		var view := WaterGate.new()
		_actors.add_child(view)
		view.setup(gate, network)
		if preview_mode:
			# 城门压力水尺同样属于实战 HUD，主界面隐藏。
			view.set_gauge_visible(false)
		gate_views[gate_id] = view

	for valve_id in network.valve_order:
		var valve := network.get_valve(valve_id)
		if valve == null:
			continue
		var view := IntakeValve.new()
		_actors.add_child(view)
		view.setup(valve, network)
		valve_views[valve_id] = view

	if network.academy != null:
		var view := AcademyWheel.new()
		_actors.add_child(view)
		view.setup(network.academy, network)
		if preview_mode:
			# 主界面只保留水车本体：隐藏蓄能环、满能辉光与悬停卡。
			view.set_preview_mode(true)
		academy_view = view

	var tower_value: Variant = level_data.get("watchtower", {})
	if tower_value is Dictionary:
		var tower_config: Dictionary = tower_value
		if bool(tower_config.get("enabled", false)):
			var tower := WatchtowerScout.new()
			_actors.add_child(tower)
			tower.setup(network, tower_config)
			tower.position = _get_tower_position()
			if preview_mode:
				# 保留望楼剪影与旗帜，隐藏窥望倒计时环与扫田扇面。
				tower.set_preview_mode(true)
			watchtower_view = tower


func get_playfield_bounds() -> Rect2:
	return playfield_bounds


func _detect_portrait() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	var size := viewport.get_visible_rect().size
	if size.x <= 1.0 or size.y <= 1.0:
		return false
	return size.y > size.x * 1.05


func _apply_river_lengths() -> void:
	_river_ew = maxf(60.0, portrait_river_ew if _portrait else landscape_river_ew)
	_river_ns = maxf(60.0, portrait_river_ns if _portrait else landscape_river_ns)


func is_portrait_layout() -> bool:
	return _portrait


func set_orientation(value: bool) -> bool:
	## 横竖屏切换时只重算构图边界与四条外河水面，不重建关卡/水田/等高线。
	if value == _portrait:
		return false
	_portrait = value
	_apply_river_lengths()
	_update_river_mask_material()
	_apply_terrain_transform()
	_rebuild_playfield_bounds()
	if watchtower_view != null:
		# 望楼锚点随横竖屏切换；塔身已烘进静态世界，必须连带重烘一次。
		watchtower_view.position = _get_tower_position()
		_request_static_world_bake()
	if network != null:
		_build_water_surfaces()
		_refresh_all_layers()
	return true


func _get_tower_position() -> Vector2:
	if _portrait:
		return PORTRAIT_TOWER_POSITION
	var tower_position := Vector2(1160.0, 48.0)
	var tower_value: Variant = level_data.get("watchtower", {})
	if tower_value is Dictionary:
		var tower_config: Dictionary = tower_value
		if bool(tower_config.get("enabled", false)):
			tower_position = Vector2(
				float(tower_config.get("x", 1160.0)),
				float(tower_config.get("y", 48.0))
			)
	return tower_position


func get_fort_center() -> Vector2:
	if network != null:
		return network.fort_center
	return fort_rect.get_center()


func get_portrait_camera_span() -> Vector2:
	## 横向：堡体 + 两侧护城河 + 外河未淡出段（约 932px），作为 94.5% 屏宽的取景跨度。
	## 纵向：保底容纳堡体 + 护城河（约 708px），短屏时优先不裁城墙。
	var effective_river: float = maxf(0.0, _river_ew - river_fade_length)
	return Vector2(
		fort_rect.size.x + 2.0 * (MOAT_GAP + effective_river),
		fort_rect.size.y + 2.0 * (MOAT_GAP + 40.0)
	)


func _rebuild_playfield_bounds() -> void:
	## 严格包裹「方案 B 堡体 + 护城河 + 横竖屏各自固定长度的外河道 + 东北望楼」，
	## 再外扩 camera_padding；相机不再按视口猜河道尽头。
	var pad_x: float = MOAT_GAP + _river_ew
	var pad_y: float = MOAT_GAP + _river_ns
	var bounds := Rect2(
		fort_rect.position - Vector2(pad_x, pad_y),
		fort_rect.size + Vector2(pad_x * 2.0, pad_y * 2.0)
	)
	var tower_value: Variant = level_data.get("watchtower", {})
	if tower_value is Dictionary:
		var tower_config: Dictionary = tower_value
		if bool(tower_config.get("enabled", false)):
			var tower_position := _get_tower_position()
			bounds = bounds.merge(Rect2(tower_position - Vector2(76.0, 82.0), Vector2(152.0, 164.0)))
	playfield_bounds = bounds.grow(camera_padding)
	if preview_mode:
		# 主界面沙盘：四条外河一直延伸到超宽屏之外，再由左侧全高渐变遮罩
		# 把西河隐入宣纸留白；不再用短水口产生可见的硬截断。
		river_bounds = Rect2(
			fort_rect.position.x - 700.0,
			fort_rect.position.y - 500.0,
			fort_rect.size.x + 1400.0,
			fort_rect.size.y + 1000.0
		)
		return
	# 河道长度固定，但宣纸大底仍需覆盖超宽屏/竖屏可视范围，避免出现矩形色差。
	river_bounds = bounds.grow(900.0)


func get_river_length_for_direction(direction: Vector2) -> float:
	return _river_ew if absf(direction.x) >= absf(direction.y) else _river_ns


func get_river_end_distance(gate: WaterNetwork.Gate) -> float:
	## 水门中心到固定河道末端的距离；护城河外缘在门外 MOAT_GAP 处。
	if gate == null:
		return MOAT_GAP
	return MOAT_GAP + get_river_length_for_direction(gate.facing)


func get_river_fade_start_distance(gate: WaterNetwork.Gate) -> float:
	## 淡出区起点：敌船在此处完全显形，之前 river_fade_length 为破烟渐显段。
	return maxf(MOAT_GAP, get_river_end_distance(gate) - river_fade_length)


func _update_river_mask_material() -> void:
	## 与 _build_water_surfaces() 的四条外河 Rect2 共用同一组几何量：
	## 护城河外缘是 fade 起点，外河长度决定 fade_outer，河半宽限定横向作用域。
	if river_mask_material == null:
		river_mask_material = ShaderMaterial.new()
		river_mask_material.shader = RIVER_MASK_SHADER
	river_mask_material.set_shader_parameter("moat_outer", Vector4(
		fort_rect.position.x - MOAT_GAP,
		fort_rect.position.y - MOAT_GAP,
		fort_rect.end.x + MOAT_GAP,
		fort_rect.end.y + MOAT_GAP
	))
	river_mask_material.set_shader_parameter("river_length", Vector2(_river_ew, _river_ns))
	river_mask_material.set_shader_parameter("fade_length", maxf(0.001, river_fade_length))
	river_mask_material.set_shader_parameter("river_half_width", RIVER_MASK_HALF_WIDTH)


func get_river_mask_material() -> ShaderMaterial:
	return river_mask_material


func get_river_surge_distance(gate: WaterNetwork.Gate, tier: int, travel_start_offset: float = 18.0) -> float:
	## 浪头从水门中心出发，按固定河道比例收束（全局默认 50% / 75% / 90%，
	## game_config.json 可调）；淡出区内仍在渐显的船由 WaterSurge 免疫。
	var factor: float = _surge_range_ratios[clampi(tier, 1, 3) - 1]
	var to_moat: float = maxf(0.0, MOAT_GAP - travel_start_offset)
	return to_moat + get_river_length_for_direction(gate.facing) * factor


func get_night_layer() -> LanternNight:
	return lantern_night


func _build_night_ambience() -> void:
	_clear_night_ambience()
	if network == null:
		return
	var night_value: Variant = level_data.get("night", {})
	var night_config: Dictionary = night_value if night_value is Dictionary else {}
	var is_night: bool = network.theme_mode == &"lantern_night" or bool(level_data.get("night_fog", false))
	if not is_night and not bool(night_config.get("enabled", false)):
		return
	var night := LanternNight.new()
	_night_canvas = CanvasLayer.new()
	_night_canvas.name = "NightFX"
	# 河灯/香案本体必须高于 PostFX(5) 上的夜雾压暗层，否则会被雾幕盖成暗灰；
	# 加色辉光由 WeatherFX 的 LightFX(7) 再叠一层，仍低于 HUD(10)。
	_night_canvas.layer = 6
	_night_canvas.follow_viewport_enabled = true
	add_child(_night_canvas)
	_night_canvas.add_child(night)
	night.setup(network, night_config, fort_rect)
	lantern_night = night


func _clear_night_ambience() -> void:
	if _night_canvas != null and is_instance_valid(_night_canvas):
		remove_child(_night_canvas)
		_night_canvas.queue_free()
		_night_canvas = null
		lantern_night = null
	elif lantern_night != null and is_instance_valid(lantern_night):
		lantern_night.queue_free()
		lantern_night = null


func add_dynamic_actor(node: Node2D) -> void:
	if node == null:
		return
	if _actors != null and is_instance_valid(_actors):
		_actors.add_child(node)
	else:
		add_child(node)


func spawn_pulse_glow(
	world_position: Vector2,
	pixel_size: Vector2,
	color: Color,
	lifetime: float,
	intensity: float = 1.0
) -> PulseGlow:
	var glow := PulseGlow.new()
	glow.setup(pixel_size, color, intensity, Vector2.RIGHT, lifetime)
	glow.z_index = 45
	add_child(glow)
	glow.position = world_position - pixel_size * 0.5
	return glow


func _build_water_surfaces() -> void:
	_clear_water_surfaces()
	if network == null:
		return

	var west := _find_horizontal_gate(-1.0)
	var east := _find_horizontal_gate(1.0)
	var center := network.fort_center
	var gap := MOAT_GAP
	var half_wall: float = network.wall_thickness * 0.5

	if west != null and east != null:
		# 城内横渠由 CanalArt 的压差渐变贴图与流向水纹绘制，不再叠一层 Shader 水席。
		_add_water_edge(Vector2(west.position.x, center.y - 19.0), Vector2(east.position.x, center.y - 19.0))
		_add_water_edge(Vector2(west.position.x, center.y + 19.0), Vector2(east.position.x, center.y + 19.0))

	if preview_mode:
		# 主界面：环城护城河与四条外河合并成一张「十字水席」。
		# 五个水域在同一 Shader Pass 内按区域取局部坐标，河口不再有
		# 两层 ColorRect 的 alpha 叠加缝、贴岸白沫断线或矩形压边。
		_add_preview_cross_surface()
		return

	# 护城河合并为一张环形水席：城内矩形在 Shader 内 discard，
	# 保留完整环形水面与动态波光，同时减少 3 个 Shader 断点。
	var moat_rect := Rect2(
		fort_rect.position - Vector2(gap, gap),
		fort_rect.size + Vector2(gap * 2.0, gap * 2.0)
	)
	var moat_hole := fort_rect.grow(half_wall)
	_add_water_surface(
		moat_rect,
		Vector2.RIGHT,
		&"moat",
		Vector4.ZERO,
		0.0,
		5,
		Vector4(
			moat_hole.position.x - moat_rect.position.x,
			moat_hole.position.y - moat_rect.position.y,
			moat_hole.size.x,
			moat_hole.size.y
		)
	)

	# 护城河墨边在四座水门处断开：河口由上层水席连续穿过，
	# 若墨线横跨水面，会再次形成一条生硬的“闸线”。
	var mouth_gap := 35.0
	_add_water_edge_gapped(
		Vector2(fort_rect.position.x + 22.0, fort_rect.position.y - gap),
		Vector2(fort_rect.end.x - 22.0, fort_rect.position.y - gap),
		center.x,
		mouth_gap
	)
	_add_water_edge_gapped(
		Vector2(fort_rect.position.x + 22.0, fort_rect.position.y - half_wall),
		Vector2(fort_rect.end.x - 22.0, fort_rect.position.y - half_wall),
		center.x,
		mouth_gap
	)
	_add_water_edge_gapped(
		Vector2(fort_rect.position.x + 22.0, fort_rect.end.y + half_wall),
		Vector2(fort_rect.end.x - 22.0, fort_rect.end.y + half_wall),
		center.x,
		mouth_gap
	)
	_add_water_edge_gapped(
		Vector2(fort_rect.position.x + 22.0, fort_rect.end.y + gap),
		Vector2(fort_rect.end.x - 22.0, fort_rect.end.y + gap),
		center.x,
		mouth_gap
	)
	_add_water_edge_gapped(
		Vector2(fort_rect.position.x - gap, fort_rect.position.y + 22.0),
		Vector2(fort_rect.position.x - gap, fort_rect.end.y - 22.0),
		center.y,
		mouth_gap
	)
	_add_water_edge_gapped(
		Vector2(fort_rect.position.x - half_wall, fort_rect.position.y + 22.0),
		Vector2(fort_rect.position.x - half_wall, fort_rect.end.y - 22.0),
		center.y,
		mouth_gap
	)
	_add_water_edge_gapped(
		Vector2(fort_rect.end.x + half_wall, fort_rect.position.y + 22.0),
		Vector2(fort_rect.end.x + half_wall, fort_rect.end.y - 22.0),
		center.y,
		mouth_gap
	)
	_add_water_edge_gapped(
		Vector2(fort_rect.end.x + gap, fort_rect.position.y + 22.0),
		Vector2(fort_rect.end.x + gap, fort_rect.end.y - 22.0),
		center.y,
		mouth_gap
	)

	# 四条外河固定世界长度：自护城河外缘向外延伸，末端按 river_fade_length 入纸。
	# 敌船生成点严格绑定在这些末端，不再读取视口尺寸。
	var moat_left: float = fort_rect.position.x - gap
	var moat_right: float = fort_rect.end.x + gap
	var moat_top: float = fort_rect.position.y - gap
	var moat_bottom: float = fort_rect.end.y + gap
	var ew_fade: float = clampf(river_fade_length / maxf(1.0, _river_ew), 0.10, 0.45)
	var ns_fade: float = clampf(river_fade_length / maxf(1.0, _river_ns), 0.10, 0.45)
	_add_water_surface(
		Rect2(moat_left - _river_ew, center.y - RIVER_HALF_WIDTH, _river_ew, RIVER_HALF_WIDTH * 2.0),
		Vector2.LEFT,
		&"approach",
		Vector4(0.0, 0.0, 1.0, 0.0),
		1.0,
		5,
		Vector4(-1.0, -1.0, 0.0, 0.0),
		ew_fade
	)
	_add_water_surface(
		Rect2(moat_right, center.y - RIVER_HALF_WIDTH, _river_ew, RIVER_HALF_WIDTH * 2.0),
		Vector2.RIGHT,
		&"approach",
		Vector4(0.0, 0.0, 0.0, 1.0),
		1.0,
		5,
		Vector4(-1.0, -1.0, 0.0, 0.0),
		ew_fade
	)
	_add_water_surface(
		Rect2(center.x - RIVER_HALF_WIDTH, moat_top - _river_ns, RIVER_HALF_WIDTH * 2.0, _river_ns),
		Vector2.UP,
		&"approach",
		Vector4(1.0, 0.0, 0.0, 0.0),
		1.0,
		5,
		Vector4(-1.0, -1.0, 0.0, 0.0),
		ns_fade
	)
	_add_water_surface(
		Rect2(center.x - RIVER_HALF_WIDTH, moat_bottom, RIVER_HALF_WIDTH * 2.0, _river_ns),
		Vector2.DOWN,
		&"approach",
		Vector4(0.0, 1.0, 0.0, 0.0),
		1.0,
		5,
		Vector4(-1.0, -1.0, 0.0, 0.0),
		ns_fade
	)


func _add_preview_cross_surface() -> void:
	var rect := river_bounds
	if rect.size.x <= 4.0 or rect.size.y <= 4.0:
		return
	var node := ColorRect.new()
	node.name = "PreviewCrossWater"
	node.position = rect.position
	node.size = rect.size
	node.color = Color.WHITE
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.z_index = 5
	var shader_material := ShaderMaterial.new()
	shader_material.shader = WATER_SHADER
	var moat_pad := MOAT_GAP
	shader_material.set_shader_parameter("rect_size", rect.size)
	shader_material.set_shader_parameter("flow_mode", 0)
	shader_material.set_shader_parameter("cross_mode", 1)
	var fort_local := fort_rect.position - rect.position
	shader_material.set_shader_parameter("cross_fort", Vector4(
		fort_local.x,
		fort_local.y,
		fort_rect.size.x,
		fort_rect.size.y
	))
	shader_material.set_shader_parameter("cross_moat_pad", moat_pad)
	shader_material.set_shader_parameter("cross_half_wall", network.wall_thickness * 0.5)
	shader_material.set_shader_parameter("cross_river_half", 34.0)
	# 与局内环城水席共用同一套外缘圆角参数。
	shader_material.set_shader_parameter(
		"moat_corner",
		moat_corner_radius(fort_rect.size + Vector2(moat_pad, moat_pad) * 2.0)
	)
	shader_material.set_shader_parameter("low_color", ThemePalette.WATER_SURFACE_LOW)
	shader_material.set_shader_parameter("high_color", ThemePalette.WATER_SURFACE_HIGH)
	shader_material.set_shader_parameter("foam_color", ThemePalette.WATER_FOAM)
	shader_material.set_shader_parameter(
		"night_amount",
		1.0 if network != null and network.theme_mode == &"lantern_night" else 0.0
	)
	# 四个方向都向屏幕外延伸，只让最外缘淡出；左侧另有 UI 渐变遮罩。
	shader_material.set_shader_parameter("fade_mask", Vector4(1.0, 1.0, 1.0, 1.0))
	shader_material.set_shader_parameter("end_fade_length", 0.20)
	shader_material.set_shader_parameter("shore_strength", 0.9)
	shader_material.set_shader_parameter("bank_foam_strength", 0.9)
	node.material = shader_material
	add_child(node)
	_water_layers.append({
		"rect": node,
		"material": shader_material,
		"kind": &"cross",
	})


func _add_water_surface(
	rect: Rect2,
	flow_dir: Vector2,
	kind: StringName,
	fade_mask: Vector4 = Vector4.ZERO,
	shore_strength: float = 0.0,
	z_index: int = 5,
	hole_rect: Vector4 = Vector4(-1.0, -1.0, 0.0, 0.0),
	end_fade_length: float = 0.26
) -> void:
	if rect.size.x <= 3.0 or rect.size.y <= 3.0:
		return
	var node := ColorRect.new()
	node.position = rect.position
	node.size = rect.size
	node.color = Color.WHITE
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.z_index = z_index
	var shader_material := ShaderMaterial.new()
	shader_material.shader = WATER_SHADER
	shader_material.set_shader_parameter("rect_size", rect.size)
	shader_material.set_shader_parameter("flow_dir", flow_dir)
	shader_material.set_shader_parameter("flow_mode", 1 if kind == &"moat" else 0)
	shader_material.set_shader_parameter("low_color", ThemePalette.WATER_SURFACE_LOW)
	shader_material.set_shader_parameter("high_color", ThemePalette.WATER_SURFACE_HIGH)
	shader_material.set_shader_parameter("foam_color", ThemePalette.WATER_FOAM)
	shader_material.set_shader_parameter("night_amount", 1.0 if network != null and network.theme_mode == &"lantern_night" else 0.0)
	shader_material.set_shader_parameter("fade_mask", fade_mask)
	shader_material.set_shader_parameter("end_fade_length", clampf(end_fade_length, 0.10, 0.45))
	shader_material.set_shader_parameter("shore_strength", shore_strength)
	var bank_foam := 0.38
	if kind == &"moat":
		bank_foam = 0.72
	elif kind == &"approach":
		bank_foam = 1.0
	shader_material.set_shader_parameter("bank_foam_strength", bank_foam)
	shader_material.set_shader_parameter("hole_rect", hole_rect)
	if kind == &"moat":
		# 水面外缘圆角与静态堤岸同心；堤岸外扩 MOAT_BANK_GROW，因此两者平行。
		shader_material.set_shader_parameter("moat_corner", moat_corner_radius(rect.size))
	node.material = shader_material
	add_child(node)
	_water_layers.append({
		"rect": node,
		"material": shader_material,
		"kind": kind,
	})


func _add_water_edge(from_point: Vector2, to_point: Vector2) -> void:
	## 河道墨边只存端点，MoatArt 用一条 draw_multiline 一次画完。
	_water_edge_points.append(from_point)
	_water_edge_points.append(to_point)


func _add_water_edge_gapped(
	from_point: Vector2,
	to_point: Vector2,
	gap_center: float,
	gap_half: float
) -> void:
	## 轴对齐墨边在水门处留出缺口，避免墨线横穿连续水面。
	if absf(from_point.y - to_point.y) < 0.5:
		var y := from_point.y
		var x0 := minf(from_point.x, to_point.x)
		var x1 := maxf(from_point.x, to_point.x)
		var gap0 := gap_center - gap_half
		var gap1 := gap_center + gap_half
		if gap0 > x0:
			_add_water_edge(Vector2(x0, y), Vector2(minf(gap0, x1), y))
		if gap1 < x1:
			_add_water_edge(Vector2(maxf(gap1, x0), y), Vector2(x1, y))
	elif absf(from_point.x - to_point.x) < 0.5:
		var x := from_point.x
		var y0 := minf(from_point.y, to_point.y)
		var y1 := maxf(from_point.y, to_point.y)
		var gap0 := gap_center - gap_half
		var gap1 := gap_center + gap_half
		if gap0 > y0:
			_add_water_edge(Vector2(x, y0), Vector2(x, minf(gap0, y1)))
		if gap1 < y1:
			_add_water_edge(Vector2(x, maxf(gap1, y0)), Vector2(x, y1))


func _clear_water_surfaces() -> void:
	for layer in _water_layers:
		var node: ColorRect = layer.get("rect")
		if node != null and is_instance_valid(node):
			node.queue_free()
	_water_layers.clear()
	_water_edges.clear()
	_water_edge_points.clear()
	for glow in _transfer_glows:
		if glow != null and is_instance_valid(glow):
			glow.queue_free()
	_transfer_glows.clear()


func _update_water_surfaces() -> void:
	if network == null:
		return
	var average_pressure: float = clampf(network.get_average_pressure() / 100.0, 0.0, 1.0)
	var tide_speed: float = 0.0
	if _tide_enabled:
		if _tide_phase == &"high":
			tide_speed = 1.0
		elif _tide_phase == &"low":
			tide_speed = -0.42
	# 外河与护城河河口段必须共用同一套流速/压力，Shader 里的水纹相位才能对齐；
	# 否则两条水席的 flow_t 会随时间错开，汇合口仍会出现缓慢移动的接缝。
	var river_pressure := clampf(0.20 + tide_speed * 0.30, 0.0, 1.0)
	var river_speed := 0.26 + maxf(tide_speed, 0.0) * 1.05
	for layer in _water_layers:
		var shader_material: ShaderMaterial = layer.get("material")
		var kind: StringName = layer.get("kind", &"moat")
		var pressure := average_pressure
		var speed := 0.55 + average_pressure * 1.4
		if kind == &"cross":
			# 主界面十字水席：不跑战局，保持稳定缓流即可。
			pressure = clampf(0.34 + average_pressure * 0.16, 0.0, 1.0)
			speed = 0.58
		elif kind == &"moat":
			# 护城河顺时针缓流：即便涨潮也保持慢速环流，只让水色与浪沫更亮。
			pressure = clampf(0.22 + tide_speed * 0.30 + average_pressure * 0.18, 0.0, 1.0)
			speed = river_speed
			if shader_material != null:
				shader_material.set_shader_parameter("mouth_pressure", river_pressure)
		elif kind != &"canal":
			# 潮位直接驱动水色、流速与贴岸浪沫宽度，涨落要一眼可辨。
			pressure = river_pressure
			speed = river_speed
		if shader_material != null:
			shader_material.set_shader_parameter("pressure", pressure)
			shader_material.set_shader_parameter("flow_speed", speed)
			shader_material.set_shader_parameter("tide_lift", tide_speed)


func _update_transfer_glows() -> void:
	var transfers: Array = network.get_transfers() if network != null else []
	for i in range(transfers.size()):
		var glow: PulseGlow
		if i < _transfer_glows.size():
			glow = _transfer_glows[i]
		else:
			glow = PulseGlow.new()
			glow.setup(Vector2(64.0, 64.0), ThemePalette.WATER_HIGH, 0.5, Vector2.RIGHT, -1.0)
			glow.z_index = 45
			add_child(glow)
			_transfer_glows.append(glow)
		var transfer: WaterNetwork.Transfer = transfers[i]
		var point := DrawKit.sample_polyline(transfer.path, transfer.progress)
		var ahead := DrawKit.sample_polyline(transfer.path, minf(1.0, transfer.progress + 0.08))
		var direction := (ahead - point).normalized()
		if direction.length_squared() < 0.001:
			direction = Vector2.RIGHT
		glow.visible = true
		glow.position = point - Vector2(32.0, 32.0)
		glow.rotation = atan2(direction.y, direction.x)
		glow.set_trail_dir(Vector2.RIGHT)
		glow.set_intensity(0.42 + 0.12 * sin(_time * 9.0 + float(i)))
	for i in range(transfers.size(), _transfer_glows.size()):
		_transfer_glows[i].visible = false


func set_tide_visual(moat_offset: float, phase_id: StringName, enabled: bool) -> void:
	_tide_moat_offset = moat_offset
	_tide_phase = phase_id
	_tide_enabled = enabled
	# 潮位只影响护城河层；波光本身逐帧重绘。
	if _moat_art != null:
		_moat_art.queue_redraw()


# ---------------------------------------------------------------------------
# 交互查询
# ---------------------------------------------------------------------------
func set_touch_hit_scale(value: float) -> void:
	_touch_hit_scale = clampf(value, 1.0, 1.8)


func hit_test(world_position: Vector2) -> Dictionary:
	if network == null:
		return {}
	var scale := _touch_hit_scale
	# 热区统一外扩后相邻实体可能重叠：收集全部候选，取世界坐标中心最近者。
	var best: Dictionary = {}
	var best_distance: float = INF
	for valve_id in network.valve_order:
		var valve_view := get_valve_view(valve_id)
		if valve_view == null:
			continue
		var valve_distance: float = world_position.distance_to(valve_view.position)
		if valve_distance <= valve_view.get_hit_radius() * scale and valve_distance < best_distance:
			best_distance = valve_distance
			best = {"type": "valve", "id": valve_id, "center": valve_view.position}
	if academy_view != null and network.academy != null:
		var academy_distance: float = world_position.distance_to(academy_view.position)
		if academy_distance <= academy_view.get_hit_radius() * scale and academy_distance < best_distance:
			best_distance = academy_distance
			best = {"type": "academy", "id": network.academy.id, "center": academy_view.position}
	for gate_id in network.gate_order:
		var gate_view := get_gate_view(gate_id)
		if gate_view == null or gate_view.gate == null or not gate_view.gate.enabled:
			continue
		var local := world_position - gate_view.position
		var gate_distance: float = local.length()
		if gate_distance >= best_distance:
			continue
		var in_hotspot: bool = gate_distance <= gate_view.get_hit_radius() * scale
		if not in_hotspot:
			in_hotspot = gate_view.get_nameplate_rect().grow(4.0 * scale).has_point(local)
		if in_hotspot:
			best_distance = gate_distance
			best = {"type": "gate", "id": gate_id, "center": gate_view.position}
	return best


func update_hover(world_position: Vector2) -> Dictionary:
	var hit := hit_test(world_position)
	var key := "%s:%s" % [str(hit.get("type", "")), str(hit.get("id", ""))]
	if key == _hover_key:
		return hit
	_hover_key = key
	_hovered = hit
	for valve_id in valve_views.keys():
		var valve_view := get_valve_view(valve_id)
		if valve_view != null:
			valve_view.set_hovered(false)
	for gate_id in gate_views.keys():
		var gate_view := get_gate_view(gate_id)
		if gate_view != null:
			gate_view.set_hovered(false)
	if academy_view != null:
		academy_view.set_hovered(false)

	var hit_type := str(hit.get("type", ""))
	var hit_id := StringName(str(hit.get("id", "")))
	if hit_type == "gate":
		var view := get_gate_view(hit_id)
		if view != null:
			view.set_hovered(true)
	elif hit_type == "valve":
		var view := get_valve_view(hit_id)
		if view != null:
			view.set_hovered(true)
	elif hit_type == "academy" and academy_view != null:
		academy_view.set_hovered(true)
	return hit


func get_gate_view(gate_id: StringName) -> WaterGate:
	var value: Variant = gate_views.get(gate_id)
	if value == null:
		return null
	return value as WaterGate


func get_valve_view(valve_id: StringName) -> IntakeValve:
	var value: Variant = valve_views.get(valve_id)
	if value == null:
		return null
	return value as IntakeValve


func get_field_view(field_id: StringName) -> RiceField:
	var value: Variant = field_views.get(field_id)
	if value == null:
		return null
	return value as RiceField


# ---------------------------------------------------------------------------
# 沙盘渲染
# ---------------------------------------------------------------------------
func _draw_base_layer(canvas: CanvasItem) -> void:
	if network == null:
		return
	var world := Rect2(Vector2.ZERO, network.world_size)
	var night := network.theme_mode == &"lantern_night"
	var background := river_bounds if river_bounds.size.x > 1.0 else world
	# 局内：宣纸大底只需一条满铺矩形。
	# 主界面：不铺本地纸底，完全透出 MainMenu 的全屏宣纸/夜色，避免出现矩形色差，
	# 也避免左侧裁剪边缘形成竖向接缝。
	if not preview_mode:
		canvas.draw_rect(background, Color("#101A28") if night else ThemePalette.PAPER)
	if _static_world_texture == null:
		# 烘焙完成前的过渡帧：先画地坪，避免地面短暂空缺。
		_draw_fort_ground(canvas, night)


func _draw_static_ground(canvas: CanvasItem) -> void:
	## 静态世界烘焙顺序：地坪（等高线已独立烘焙为全幅地形贴图）。
	## 夜色地坪直接使用靛青石色，而不是在米色地坪上盖半透明黑罩：
	## 后者会透出 18% 的暖米底，混合成发脏的灰褐色。
	var night: bool = network != null and network.theme_mode == &"lantern_night"
	_draw_fort_ground(canvas, night)


func _draw_static_moat(canvas: CanvasItem) -> void:
	## 护城河与四向来水道的静态渠床；波光与潮痕留给 MoatArt 逐帧。
	var moat_pad: float = MOAT_GAP + _tide_moat_offset
	var moat := Rect2(
		fort_rect.position - Vector2(moat_pad, moat_pad),
		fort_rect.size + Vector2(moat_pad * 2.0, moat_pad * 2.0)
	)
	var bank := moat.grow(MOAT_BANK_GROW)

	# 水面由合并后的 Shader 水席绘制；静态层只留纸色外岸与内岸压边。
	# 局内保留原纸色岸沿；主界面不再铺整块圆角纸色底（那会形成一圈发白的画框），
	# 只画一条 1.6px 的贴水石沿，河口处被上层水席自然盖住。
	var night: bool = network != null and network.theme_mode == &"lantern_night"
	if preview_mode:
		var rim_color := ThemePalette.with_alpha(ThemePalette.INK, 0.26)
		if night:
			rim_color = Color(0.55, 0.67, 0.78, 0.30)
		DrawKit.fill(canvas, moat.grow(2.0), Color.TRANSPARENT, 26.0, rim_color, 1.6)
	else:
		var bank_color := ThemePalette.PAPER
		if night:
			bank_color = Color("#101A28")
		# 堤岸圆角 = 水面圆角 + 外扩量（两者同心），水面裁切后严丝合缝贴住浅色堤岸。
		DrawKit.fill(
			canvas,
			bank,
			bank_color,
			moat_corner_radius(moat.size) + MOAT_BANK_GROW,
			ThemePalette.ink_alpha(0.22),
			1.4
		)
	DrawKit.fill(canvas, fort_rect.grow(4.0), Color.TRANSPARENT, 10.0, ThemePalette.with_alpha(ThemePalette.WALL_SIDE, 0.65), 2.0)


func _draw_static_canal_bed(canvas: CanvasItem) -> void:
	## 城内横渠的渠床与墨边；动态压差水色仍由 CanalArt 的 128×1 纹理绘制。
	var west_gate := _find_horizontal_gate(-1.0)
	var east_gate := _find_horizontal_gate(1.0)
	if west_gate == null or east_gate == null:
		return
	var x0: float = west_gate.position.x + 2.0
	var x1: float = east_gate.position.x - 2.0
	var canal_y: float = network.fort_center.y
	var width := 38.0
	canvas.draw_rect(
		Rect2(x0, canal_y - width * 0.5 - 1.0, x1 - x0, width + 2.0),
		ThemePalette.WATER_DEEP
	)
	canvas.draw_line(
		Vector2(x0, canal_y - width * 0.5),
		Vector2(x1, canal_y - width * 0.5),
		ThemePalette.INK,
		1.8,
		true
	)
	canvas.draw_line(
		Vector2(x0, canal_y + width * 0.5),
		Vector2(x1, canal_y + width * 0.5),
		ThemePalette.INK,
		1.8,
		true
	)


func _draw_world_layer(canvas: CanvasItem) -> void:
	if network == null:
		return
	if _static_world_texture != null:
		canvas.draw_texture_rect(_static_world_texture, Rect2(Vector2.ZERO, network.world_size), false)
	else:
		_draw_walls(canvas)
		_draw_towers(canvas)


func _apply_layout_config() -> void:
	## 构图参数：全局 game_config.json 为底，单关 JSON 的 "layout" 显式字段覆盖。
	var override := _config_dict(level_data.get("layout", {}))
	landscape_river_ew = maxf(
		60.0, float(override.get("landscape_river_ew", GameConfig.layout("landscape_river_ew", landscape_river_ew)))
	)
	landscape_river_ns = maxf(
		60.0, float(override.get("landscape_river_ns", GameConfig.layout("landscape_river_ns", landscape_river_ns)))
	)
	portrait_river_ew = maxf(
		60.0, float(override.get("portrait_river_ew", GameConfig.layout("portrait_river_ew", portrait_river_ew)))
	)
	portrait_river_ns = maxf(
		60.0, float(override.get("portrait_river_ns", GameConfig.layout("portrait_river_ns", portrait_river_ns)))
	)
	river_fade_length = maxf(
		0.0, float(override.get("river_fade_length", GameConfig.layout("river_fade_length", river_fade_length)))
	)
	camera_padding = maxf(
		0.0, float(override.get("camera_padding", GameConfig.layout("camera_padding", camera_padding)))
	)
	_surge_range_ratios = GameConfig.surge_range_ratios()
	var water_override := _config_dict(level_data.get("water_network", {}))
	var ratios: Variant = water_override.get("surge_range_ratios", null)
	if ratios is Array:
		var source: Array = ratios
		for i in range(mini(source.size(), _surge_range_ratios.size())):
			_surge_range_ratios[i] = clampf(float(source[i]), 0.05, 1.0)


func _configure_terrain() -> void:
	## 定版写意底图：SVG 原点即永昌堡中心；这里只做配置缩放/偏移与昼夜着色。
	if _terrain_sprite == null:
		return
	var override := _config_dict(level_data.get("terrain", {}))
	_terrain_base_scale = clampf(
		float(override.get("svg_scale", GameConfig.float_value("terrain", "svg_scale", 1.0))), 0.1, 8.0
	)
	_terrain_portrait_mult = clampf(
		float(override.get("portrait_scale_mult", GameConfig.float_value("terrain", "portrait_scale_mult", 1.0))),
		0.5, 4.0
	)
	_terrain_offset = Vector2(
		float(override.get("svg_offset_x", GameConfig.float_value("terrain", "svg_offset_x", 0.0))),
		float(override.get("svg_offset_y", GameConfig.float_value("terrain", "svg_offset_y", 0.0)))
	)
	_terrain_day_color = _color_or(
		str(override.get("day_color", GameConfig.value("terrain", "day_color", "#6E5E48"))),
		Color("#6E5E48")
	)
	_terrain_night_color = _color_or(
		str(override.get("night_color", GameConfig.value("terrain", "night_color", "#587894"))),
		Color("#587894")
	)
	_terrain_day_alpha = clampf(
		float(override.get("day_alpha", GameConfig.float_value("terrain", "day_alpha", 0.95))), 0.0, 1.0
	)
	_terrain_night_alpha = clampf(
		float(override.get("night_alpha", GameConfig.float_value("terrain", "night_alpha", 0.65))), 0.0, 1.0
	)
	_terrain_sprite.texture = TERRAIN_TEXTURE
	_terrain_sprite.visible = true
	_apply_terrain_transform()
	terrain_ready = _terrain_sprite.texture != null
	_apply_terrain_theme()


func _apply_terrain_transform() -> void:
	if _terrain_sprite == null or network == null:
		return
	_terrain_scale = _terrain_base_scale * (_terrain_portrait_mult if _portrait else 1.0)
	# 导入阶段可能为控显存下调 svg/scale；按实际纹理宽度反算，
	# 保证 svg_scale=1.0 严格对应 SVG 原始 2200×1500 世界逻辑尺寸。
	var import_scale: float = 1.0
	if _terrain_sprite.texture != null:
		var tex_size: Vector2 = _terrain_sprite.texture.get_size()
		if tex_size.x > 0.0:
			import_scale = tex_size.x / TERRAIN_SOURCE_SIZE.x
	var pixel_scale: float = _terrain_scale / maxf(import_scale, 0.001)
	_terrain_sprite.position = network.fort_center + _terrain_offset
	_terrain_sprite.scale = Vector2(pixel_scale, pixel_scale)


func _apply_terrain_theme() -> void:
	if _terrain_sprite == null:
		return
	var night: bool = network != null and network.theme_mode == &"lantern_night"
	var color: Color = _terrain_night_color if night else _terrain_day_color
	color.a = _terrain_night_alpha if night else _terrain_day_alpha
	_terrain_sprite.modulate = color


func _color_or(raw: String, fallback: Color) -> Color:
	if raw.is_empty():
		return fallback
	return Color(raw)


func _config_dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _draw_moat_and_waves(canvas: CanvasItem) -> void:
	var moat_pad: float = MOAT_GAP + _tide_moat_offset
	var moat := Rect2(
		fort_rect.position - Vector2(moat_pad, moat_pad),
		fort_rect.size + Vector2(moat_pad * 2.0, moat_pad * 2.0)
	)

	# 渠床、岸线、内岸压边已并入静态世界贴图；这里只画动态波光与潮痕。
	if _static_world_texture == null:
		_draw_static_moat(canvas)
	if preview_mode:
		# 主界面水面由十字水席 Shader 统一绘制；本层只补城内横渠墨边。
		if not _water_edge_points.is_empty():
			var edge_color := ThemePalette.with_alpha(ThemePalette.INK, 0.72)
			if network != null and network.theme_mode == &"lantern_night":
				edge_color = Color(0.55, 0.67, 0.78, 0.34)
			canvas.draw_multiline(_water_edge_points, edge_color, 1.8, true)
		return
	var wave_speed := 18.0
	var wave_gain := 1.0
	if _tide_enabled:
		if _tide_phase == &"high":
			wave_speed = 44.0
			wave_gain = 1.62
		elif _tide_phase == &"low":
			wave_speed = 8.0
			wave_gain = 0.56

	# 水面波光：上下左右四条护城河带
	var shift: float = fposmod(_time * wave_speed, 62.0)
	var color := ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.15 * wave_gain)
	var color_soft := ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.07 * wave_gain)
	var band_top: float = moat.position.y + 18.0
	var band_bottom: float = moat.end.y - 18.0
	var bright_waves := PackedVector2Array()
	var soft_waves := PackedVector2Array()
	var x := moat.position.x + 28.0
	while x < moat.end.x - 28.0:
		var wobble: float = sin(_time * 1.5 + x * 0.03) * 2.0
		bright_waves.append(Vector2(x + shift * 0.4, band_top + wobble))
		bright_waves.append(Vector2(x + shift * 0.4 + 16.0, band_top + wobble))
		soft_waves.append(Vector2(x - shift * 0.25, band_bottom - wobble))
		soft_waves.append(Vector2(x - shift * 0.25 + 13.0, band_bottom - wobble))
		x += 56.0
	var y := moat.position.y + 30.0
	while y < moat.end.y - 30.0:
		var wobble2: float = sin(_time * 1.4 + y * 0.035) * 1.6
		soft_waves.append(Vector2(moat.position.x + 18.0, y + shift * 0.3 + wobble2))
		soft_waves.append(Vector2(moat.position.x + 18.0, y + shift * 0.3 + wobble2 + 13.0))
		bright_waves.append(Vector2(moat.end.x - 18.0, y - shift * 0.22 - wobble2))
		bright_waves.append(Vector2(moat.end.x - 18.0, y - shift * 0.22 - wobble2 + 12.0))
		y += 52.0
	if not bright_waves.is_empty():
		canvas.draw_multiline(bright_waves, color, 1.3, false)
	if not soft_waves.is_empty():
		canvas.draw_multiline(soft_waves, color_soft, 1.1, false)

	# 河道墨边合并为一条多段线（替代 10 个 Line2D 节点）。
	if not _water_edge_points.is_empty():
		canvas.draw_multiline(_water_edge_points, ThemePalette.INK, 1.8, true)


func _draw_fort_ground(canvas: CanvasItem, night: bool = false) -> void:
	var top_color := ThemePalette.PAPER_DEEP
	var side_color := ThemePalette.PAPER_SHADE
	var outline_color := ThemePalette.INK
	var inner_color := ThemePalette.with_alpha(ThemePalette.PAPER_SHADE, 0.8)
	var grid_color := ThemePalette.ink_alpha(0.045)
	var stain_color := ThemePalette.with_alpha(ThemePalette.PAPER_SHADE, 0.12)
	var shadow_color := ThemePalette.SHADOW
	if night:
		# 夜色石坪：基色落在 #101A28–#162336 区间，保持通透靛青，不掺暖米底。
		top_color = Color("#132030")
		side_color = Color("#0C1622")
		outline_color = Color("#2C3E52")
		inner_color = Color(0.72, 0.80, 0.90, 0.16)
		grid_color = Color(0.72, 0.80, 0.90, 0.045)
		stain_color = Color(0.09, 0.14, 0.21, 0.55)
		shadow_color = Color(0.0, 0.0, 0.0, 0.34)
	DrawKit.fill(
		canvas,
		Rect2(fort_rect.position + Vector2(13.0, 17.0), fort_rect.size),
		shadow_color,
		10.0
	)
	DrawKit.slab(
		canvas,
		fort_rect,
		top_color,
		side_color,
		outline_color,
		9.0,
		9.0,
		Vector2.ZERO,
		Color(0.0, 0.0, 0.0, 0.0)
	)
	DrawKit.fill(canvas, fort_rect, Color.TRANSPARENT, 9.0, outline_color, 2.0)
	DrawKit.fill(canvas, fort_rect.grow(-17.0), Color.TRANSPARENT, 6.0, inner_color, 1.4)

	# 青石板缝合并为一次 draw_multiline
	var grid := PackedVector2Array()
	for gx in range(int(fort_rect.position.x + 44.0), int(fort_rect.end.x), 44):
		grid.append(Vector2(float(gx), fort_rect.position.y + 8.0))
		grid.append(Vector2(float(gx), fort_rect.end.y - 8.0))
	for gy in range(int(fort_rect.position.y + 44.0), int(fort_rect.end.y), 44):
		grid.append(Vector2(fort_rect.position.x + 8.0, float(gy)))
		grid.append(Vector2(fort_rect.end.x - 8.0, float(gy)))
	if not grid.is_empty():
		canvas.draw_multiline(grid, grid_color, 1.0, false)

	# 旧石渍
	for i in range(6):
		var px: float = fort_rect.position.x + 70.0 + float((i * 97) % 420)
		var py: float = fort_rect.position.y + 56.0 + float((i * 61) % 250)
		canvas.draw_circle(Vector2(px, py), 12.0 + float(i % 3) * 7.0, stain_color)


func _draw_canals(canvas: CanvasItem) -> void:
	var west_gate := _find_horizontal_gate(-1.0)
	var east_gate := _find_horizontal_gate(1.0)
	var avg_pressure := network.get_average_pressure()

	if west_gate != null and east_gate != null:
		var x0: float = west_gate.position.x + 2.0
		var x1: float = east_gate.position.x - 2.0
		var canal_y: float = network.fort_center.y
		var width := 38.0
		# 压差渐变贴图只在压力变化超过 0.5% 时重写 128 个像素。
		if (
			absf(west_gate.pressure - _canal_last_west) > 0.5
			or absf(east_gate.pressure - _canal_last_east) > 0.5
			or _canal_last_west < -900.0
		):
			_canal_last_west = west_gate.pressure
			_canal_last_east = east_gate.pressure
			var night: bool = network != null and network.theme_mode == &"lantern_night"
			var west_color := ThemePalette.water_surface_color(west_gate.pressure, night)
			var east_color := ThemePalette.water_surface_color(east_gate.pressure, night)
			for px in range(128):
				_canal_image.set_pixel(px, 0, west_color.lerp(east_color, float(px) / 127.0))
			_canal_texture.update(_canal_image)
		canvas.draw_texture_rect(
			_canal_texture,
			Rect2(x0, canal_y - width * 0.5, x1 - x0, width),
			false
		)
		# 渠床与墨边已烘进静态世界贴图；这里只保留压差水色与流向水纹。
		_draw_canal_flow(canvas, x0, x1, canal_y, avg_pressure)

	# 引水支渠不再在此层斜向绘制：阀→田短管由 IntakeValve 的支渠 Shader 绘制，
	# 主渠→阀供水石渠由 SupplyArt 静态层绘制，两者都低于田埂与阀体，
	# 避免斜线压边与 L 形折弯。


func _draw_canal_flow(canvas: CanvasItem, x0: float, x1: float, canal_y: float, avg_pressure: float) -> void:
	## 城内干渠：以书院水枢为中心，向左/右两翼水田与城门流出。
	## 与 water_flow.gdshader 同一套「宋画水图」配方：细长断续行波 + 暗衬 + 贴岸微沫。
	var center_x: float = network.fort_center.x
	var night: bool = network != null and network.theme_mode == &"lantern_night"
	var p: float = clampf(avg_pressure / 100.0, 0.0, 1.0)
	var speed: float = 10.0 + p * 30.0
	# 与护城河/外河同一条宋画水纹的观感：略提高线亮度与夜间保留率，
	# 避免城内干渠在缩略视距下退化成一条纯色带。
	var alpha: float = (0.30 + p * 0.24) * (0.86 if night else 1.0)
	var light := PackedVector2Array()
	var light_colors := PackedColorArray()
	var under := PackedVector2Array()
	var under_colors := PackedColorArray()
	var lanes := [-9.0, 0.0, 9.0]
	for side: float in [-1.0, 1.0]:
		var edge_x: float = (x0 + 12.0) if side < 0.0 else (x1 - 12.0)
		var inner_x: float = center_x + side * 30.0
		for lane_idx in range(lanes.size()):
			var lane: float = lanes[lane_idx]
			for pulse in range(4):
				var travel: float = fposmod(_time * speed / 340.0 + float(pulse) / 4.0 + float(lane_idx) * 0.08, 1.0)
				var fade: float = sin(travel * PI)
				var stroke_color := ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha * fade)
				var stroke_under := ThemePalette.with_alpha(ThemePalette.WATER_DEEP, alpha * 0.62 * fade)
				var start_x: float = lerpf(inner_x, edge_x - side * 58.0, travel)
				var stroke: float = 46.0 + float(lane_idx) * 9.0
				var prev := Vector2.ZERO
				for step in range(7):
					var k: float = float(step) / 6.0
					var px: float = start_x + side * stroke * k
					var py: float = canal_y + lane + sin(px * 0.075 - _time * 1.8 + float(lane_idx) * 1.9) * 1.7
					var point := Vector2(px, py)
					if step > 0:
						light.append(prev)
						light.append(point)
						light_colors.append(stroke_color)
						under.append(prev + Vector2(0.0, 1.5))
						under.append(point + Vector2(0.0, 1.5))
						under_colors.append(stroke_under)
					prev = point
		# 贴岸断续微沫：参数沿渠流动，不静态贴图。
		for edge: float in [canal_y - 15.0, canal_y + 15.0]:
			var dash_x: float = x0 + 12.0 + fposmod(-_time * speed * 0.9, 28.0)
			while dash_x < x1 - 12.0:
				if dash_x > center_x - 24.0 and dash_x < center_x + 24.0:
					dash_x += 28.0
					continue
				light.append(Vector2(dash_x, edge + sin(dash_x * 0.09 - _time * 2.1) * 0.7))
				light.append(Vector2(dash_x + 13.0, edge + sin((dash_x + 13.0) * 0.09 - _time * 2.1) * 0.7))
				light_colors.append(ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha * 0.46))
				dash_x += 28.0
	if not under.is_empty():
		canvas.draw_multiline_colors(under, under_colors, 2.4, false)
	if not light.is_empty():
		canvas.draw_multiline_colors(light, light_colors, 1.25, false)


func _draw_culvert_ring_static(canvas: CanvasItem) -> void:
	## 暗渠环路与单向箭头是静态提示，烘进世界贴图，空闲时 0 draw call。
	var path := network.get_culvert_ring_path()
	if path.size() < 2:
		return
	canvas.draw_polyline(path, ThemePalette.ink_alpha(0.09), 7.0, true)
	DrawKit.dashed_polyline(canvas, path, ThemePalette.ink_alpha(0.3), 1.5, 7.0, 6.0, 0.0)
	_draw_one_way_arrows(canvas, false)


func _draw_culvert_ring(canvas: CanvasItem) -> void:
	if network.get_transfers().is_empty():
		return
	# 只有暗渠真的有水在传压时才画流动虚线；静态环路已烘入世界贴图。
	var path := network.get_culvert_ring_path()
	if path.size() < 2:
		return
	var color := ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.62)
	DrawKit.dashed_polyline(canvas, path, color, 2.0, 9.0, 6.0, -_time * 42.0)
	_draw_one_way_arrows(canvas, true)


func _draw_one_way_arrows(canvas: CanvasItem, active: bool) -> void:
	for edge in network.get_culvert_edges():
		if edge.bidirectional:
			continue
		var path := network.build_culvert_path(edge.from_id, edge.to_id)
		if path.size() < 2:
			continue
		var arrow_color := ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.78) if active else ThemePalette.with_alpha(ThemePalette.INK, 0.4)
		for fraction in [0.24, 0.5, 0.76]:
			var point := DrawKit.sample_polyline(path, float(fraction))
			var ahead := DrawKit.sample_polyline(path, minf(1.0, float(fraction) + 0.035))
			var direction := (ahead - point).normalized()
			if direction.length_squared() < 0.01:
				continue
			var perpendicular := Vector2(-direction.y, direction.x)
			var arrow := PackedVector2Array([
				point + direction * 6.5,
				point - direction * 4.0 + perpendicular * 4.2,
				point - direction * 4.0 - perpendicular * 4.2,
			])
			canvas.draw_colored_polygon(arrow, arrow_color)


func _draw_walls(canvas: CanvasItem) -> void:
	var thickness: float = network.wall_thickness
	var top_y: float = fort_rect.position.y
	var bottom_y: float = fort_rect.end.y
	var left_x: float = fort_rect.position.x
	var right_x: float = fort_rect.end.x

	# 南北墙（横）
	for interval in _horizontal_wall_intervals(top_y):
		_draw_wall_segment(
			canvas,
			Rect2(interval.x, top_y - thickness * 0.5, interval.y - interval.x, thickness),
			true
		)
	for interval in _horizontal_wall_intervals(bottom_y):
		_draw_wall_segment(
			canvas,
			Rect2(interval.x, bottom_y - thickness * 0.5, interval.y - interval.x, thickness),
			true
		)

	# 东西墙（竖）
	for interval in _vertical_wall_intervals(left_x):
		_draw_wall_segment(
			canvas,
			Rect2(left_x - thickness * 0.5, interval.x, thickness, interval.y - interval.x),
			false
		)
	for interval in _vertical_wall_intervals(right_x):
		_draw_wall_segment(
			canvas,
			Rect2(right_x - thickness * 0.5, interval.x, thickness, interval.y - interval.x),
			false
		)


func _draw_wall_segment(canvas: CanvasItem, rect: Rect2, horizontal: bool) -> void:
	DrawKit.slab(
		canvas,
		rect,
		ThemePalette.WALL_TOP,
		ThemePalette.WALL_SIDE,
		ThemePalette.INK,
		9.0,
		2.0,
		Vector2(7.0, 9.0)
	)

	# 垛口与砖缝合并为 draw_multiline，避免每块砖各发一次 draw call。
	var crenels := PackedVector2Array()
	var seams := PackedVector2Array()
	if horizontal:
		for x in range(int(rect.position.x + 5.0), int(rect.end.x) - 10, 26):
			var cy: float = rect.position.y + 4.75
			crenels.append(Vector2(float(x), cy))
			crenels.append(Vector2(float(x) + 12.0, cy))
		for x in range(int(rect.position.x + 12.0), int(rect.end.x), 34):
			seams.append(Vector2(float(x), rect.position.y + 3.0))
			seams.append(Vector2(float(x), rect.end.y - 3.0))
	else:
		for y in range(int(rect.position.y + 5.0), int(rect.end.y) - 10, 26):
			var cx: float = rect.position.x + 4.75
			crenels.append(Vector2(cx, float(y)))
			crenels.append(Vector2(cx, float(y) + 12.0))
		for y in range(int(rect.position.y + 12.0), int(rect.end.y), 34):
			seams.append(Vector2(rect.position.x + 3.0, float(y)))
			seams.append(Vector2(rect.end.x - 3.0, float(y)))
	if not crenels.is_empty():
		canvas.draw_multiline(crenels, ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.62), 4.5, false)
	if not seams.is_empty():
		canvas.draw_multiline(seams, ThemePalette.ink_alpha(0.13), 1.0, false)

	# 内缘阴影
	var inner_color := ThemePalette.with_alpha(ThemePalette.INK, 0.28)
	if horizontal:
		canvas.draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y), inner_color, 2.0, true)
	else:
		canvas.draw_line(Vector2(rect.position.x, rect.position.y), Vector2(rect.position.x, rect.end.y), inner_color, 2.0, true)


func _horizontal_wall_intervals(side_y: float) -> Array[Vector2]:
	var cuts: Array[Vector2] = []
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		if absf(gate.position.y - side_y) > 42.0:
			continue
		cuts.append(Vector2(gate.position.x - 48.0, gate.position.x + 48.0))
	cuts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var intervals: Array[Vector2] = []
	var cursor: float = fort_rect.position.x
	for cut in cuts:
		if cut.x > cursor + 2.0:
			intervals.append(Vector2(cursor, cut.x))
		cursor = maxf(cursor, cut.y)
	if cursor < fort_rect.end.x - 2.0:
		intervals.append(Vector2(cursor, fort_rect.end.x))
	return intervals


func _vertical_wall_intervals(side_x: float) -> Array[Vector2]:
	var cuts: Array[Vector2] = []
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		if absf(gate.position.x - side_x) > 42.0:
			continue
		cuts.append(Vector2(gate.position.y - 48.0, gate.position.y + 48.0))
	cuts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var intervals: Array[Vector2] = []
	var cursor: float = fort_rect.position.y
	for cut in cuts:
		if cut.x > cursor + 2.0:
			intervals.append(Vector2(cursor, cut.x))
		cursor = maxf(cursor, cut.y)
	if cursor < fort_rect.end.y - 2.0:
		intervals.append(Vector2(cursor, fort_rect.end.y))
	return intervals


func _draw_towers(canvas: CanvasItem) -> void:
	var corners: Array[Vector2] = [
		fort_rect.position,
		Vector2(fort_rect.end.x, fort_rect.position.y),
		fort_rect.end,
		Vector2(fort_rect.position.x, fort_rect.end.y),
	]
	for corner in corners:
		var rect := Rect2(corner - Vector2(19.0, 19.0), Vector2(38.0, 38.0))
		DrawKit.slab(
			canvas,
			rect,
			ThemePalette.WALL_TOP.lightened(0.08),
			ThemePalette.WALL_SIDE,
			ThemePalette.INK,
			8.0,
			2.0,
			Vector2(6.0, 8.0)
		)
		var inner := rect.grow(-8.0)
		canvas.draw_rect(inner, ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.25))
		canvas.draw_rect(inner, ThemePalette.ink_alpha(0.4), false, 1.0)
		canvas.draw_line(inner.position, inner.end, ThemePalette.ink_alpha(0.3), 1.0)
		canvas.draw_line(Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), ThemePalette.ink_alpha(0.3), 1.0)
		var lamp := corner + Vector2(0.0, -6.0)
		canvas.draw_circle(lamp, 5.0, ThemePalette.with_alpha(ThemePalette.AMBER, 0.2))
		canvas.draw_circle(lamp, 2.0, ThemePalette.AMBER)


func _draw_transfers(canvas: CanvasItem) -> void:
	var transfers := network.get_transfers()
	for transfer_value in transfers:
		var transfer: WaterNetwork.Transfer = transfer_value
		var point := DrawKit.sample_polyline(transfer.path, transfer.progress)
		for i in range(1, 5):
			var trail_p: float = transfer.progress - float(i) * 0.035
			if trail_p < 0.0:
				break
			var trail_point := DrawKit.sample_polyline(transfer.path, trail_p)
			canvas.draw_circle(
				trail_point,
				5.5 - float(i) * 0.9,
				ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.26 - float(i) * 0.045)
			)
		DrawKit.glow_circle(canvas, point, 22.0, ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.46), 4)
		canvas.draw_circle(point, 4.6, ThemePalette.WATER_FOAM)
		canvas.draw_circle(point, 2.2, Color.WHITE)
		canvas.draw_arc(point, 10.0 + sin(_time * 18.0) * 1.5, 0.0, TAU, 20, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.7), 1.4, true)


func _draw_reeds(canvas: CanvasItem) -> void:
	var clusters: Array[Vector2] = [
		Vector2(250.0, 700.0),
		Vector2(1030.0, 700.0),
		Vector2(250.0, 40.0),
	]
	var reed_lines := PackedVector2Array()
	for cluster in clusters:
		for i in range(4):
			var base := cluster + Vector2(float(i) * 5.0 - 7.0, 0.0)
			var sway: float = sin(_time * 2.2 + float(i) * 1.7) * 2.2
			reed_lines.append(base)
			reed_lines.append(base + Vector2(sway, -14.0 - float(i % 2) * 5.0))
	canvas.draw_multiline(reed_lines, ThemePalette.with_alpha(ThemePalette.JADE, 0.4), 1.2, true)


func _find_horizontal_gate(direction: float) -> WaterNetwork.Gate:
	var fallback: WaterNetwork.Gate = null
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		if direction < 0.0 and gate.facing.x < -0.5:
			if gate.enabled:
				return gate
			fallback = gate
		elif direction > 0.0 and gate.facing.x > 0.5:
			if gate.enabled:
				return gate
			fallback = gate
	return fallback
