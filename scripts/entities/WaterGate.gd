class_name WaterGate
extends Node2D
## 上桥下闸的外水门实体视图。
## 数值在 WaterNetwork.Gate，本脚本只负责 2.5D 沙盘绘制与悬停反馈。

const HIT_RADIUS := 64.0
const GAUGE_SHADER := preload("res://shaders/gate_gauge.gdshader")
const GAUGE_SIZE := Vector2(72.0, 22.0)
const GAUGE_SEGMENT_1 := Color("#2D8A99")
const GAUGE_SEGMENT_2 := Color("#3EB5C4")
const GAUGE_TIER3 := Color("#6FE3EE")
const GAUGE_DARK_CYAN := Color("#1E6B78")
const GAUGE_BORDER_DAY := Color("#1A2026")
const GAUGE_BORDER_NIGHT := Color("#101720")
const GATE_WOOD := Color("#5A3D27")
const GATE_WOOD_LIGHT := Color("#7A5435")
const GATE_WOOD_DARK := Color("#3B281A")
const GATE_IRON := Color("#222B32")
const GATE_IRON_LIGHT := Color("#46535C")
const BRIDGE_STONE := Color("#5B6B74")
const BRIDGE_STONE_DARK := Color("#333F48")
const ROOF_TILE := Color("#394650")
const ROOF_TILE_LIGHT := Color("#65747D")

var gate: WaterNetwork.Gate = null
var network: WaterNetwork = null
var hovered: bool = false

var _time: float = 0.0
var _font_sans: Font
var _font_serif: Font
var _steam_sprite: Sprite2D = null
var _glow_texture: ImageTexture = null
var _static_texture: ImageTexture = null
var _static_baking: bool = false
var _texture_closed: ImageTexture = null
var _texture_open: ImageTexture = null
var _texture_sealed: ImageTexture = null
var _state_baking: bool = false
var _sealed_attempted: bool = false
var _jitter: Vector2 = Vector2.ZERO
var _jitter_amp: float = 0.0
var _flow_art: FlowArt = null
var _hover_art: HoverArt = null
var _body_key: String = ""
var _gauge: ColorRect = null
var _gauge_material: ShaderMaterial = null
var _gauge_horizontal: bool = true
var _gauge_allowed: bool = true


class StaticArt extends Node2D:
	var gate_view: WaterGate = null

	func _draw() -> void:
		if gate_view != null:
			gate_view._draw_static_parts(self)


class StateArt extends Node2D:
	var bake_gate: WaterGate = null

	func _draw() -> void:
		if bake_gate != null:
			bake_gate._draw_structure_dynamic(self)

	func _exit_tree() -> void:
		if is_instance_valid(bake_gate):
			bake_gate.free()


class SealedArt extends Node2D:
	var bake_gate: WaterGate = null

	func _draw() -> void:
		if bake_gate != null:
			bake_gate._draw_sealed_static(self)

	func _exit_tree() -> void:
		if is_instance_valid(bake_gate):
			bake_gate.free()


class FlowArt extends Node2D:
	## 白沫、开闸水流、暗渠青光与受击闪红逐帧重绘；静态门体贴图不参与。
	var gate_view: WaterGate = null

	func _draw() -> void:
		if gate_view != null:
			gate_view._draw_flow(self)


class HoverArt extends Node2D:
	var gate_view: WaterGate = null

	func _draw() -> void:
		if gate_view != null:
			gate_view._draw_hover_marks(self)


func setup(p_gate: WaterNetwork.Gate, p_network: WaterNetwork) -> void:
	gate = p_gate
	network = p_network
	position = gate.position
	name = "Gate_%s" % String(gate.id)
	z_index = 20
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_build_steam()
	var angle: float = atan2(gate.facing.y, gate.facing.x)
	_flow_art = FlowArt.new()
	_flow_art.name = "FlowArt"
	_flow_art.gate_view = self
	_flow_art.rotation = angle
	_flow_art.z_index = 1
	add_child(_flow_art)
	_hover_art = HoverArt.new()
	_hover_art.name = "HoverArt"
	_hover_art.gate_view = self
	_hover_art.z_index = 3
	add_child(_hover_art)
	_build_gate_gauge()
	add_to_group("water_gates")
	call_deferred("_start_static_bake")
	call_deferred("_start_state_bake")
	queue_redraw()


func _process(delta: float) -> void:
	if gate == null:
		return
	_time += delta
	var gate_open: bool = gate.is_open or gate.surge_pulse > 0.0
	if gate.surge_pulse > 0.0:
		# 单次放浪：0.36s 内完成开闸→回闭，动画与脉冲同源，不依赖 lerp 追赶。
		var pulse_t: float = 1.0 - gate.surge_pulse / WaterNetwork.GATE_PULSE_DURATION
		gate.open_anim = clampf(sin(clampf(pulse_t, 0.0, 1.0) * PI), 0.0, 1.0)
	else:
		var target: float = 1.0 if gate.is_open else 0.0
		gate.open_anim = lerpf(gate.open_anim, target, minf(1.0, delta * 20.0))
	# 三级狂澜阈值 80%：水压逼近满格时才有蒸汽与门体微颤。
	var wants_steam: bool = gate.enabled and not gate_open and gate.pressure >= 85.0
	if _steam_sprite != null:
		var steam_target: float = 0.0
		if wants_steam:
			steam_target = clampf((gate.pressure - 82.0) / 18.0, 0.0, 1.0) * (0.48 + 0.10 * sin(_time * 4.6))
		var steam_alpha: float = lerpf(_steam_sprite.modulate.a, steam_target, minf(1.0, delta * 3.2))
		_steam_sprite.modulate = Color(1.0, 1.0, 1.0, steam_alpha)
		_steam_sprite.visible = steam_alpha > 0.012
		_steam_sprite.position.y = -66.0 + sin(_time * 1.7) * 2.0
	# 连续正弦微颤直接推动门体节点，静态门体贴图不重绘，只走 transform。
	var pressure_amp: float = clampf((gate.pressure - 75.0) / 25.0, 0.0, 1.0)
	var target_amp: float = smoothstep(0.0, 1.0, pressure_amp) * 1.4
	if gate_open or not gate.enabled:
		target_amp = 0.0
	# 水压不足时的一次轻颤：比高压微颤更短促，不改变任何状态。
	target_amp += gate.deny_pulse * 2.6
	_jitter_amp = lerpf(_jitter_amp, target_amp, minf(1.0, delta * 14.0))
	_jitter = Vector2(sin(_time * 48.0), cos(_time * 61.0)) * _jitter_amp
	position = gate.position + _jitter
	_update_gate_gauge()

	if _flow_art != null:
		_flow_art.queue_redraw()
	var transitioning: bool = gate.open_anim > 0.08 and gate.open_anim < 0.92
	var body_key := "%s|%s|%s|%s" % [gate.enabled, gate_open, _texture_closed != null, _texture_open != null]
	if transitioning or body_key != _body_key:
		_body_key = body_key
		queue_redraw()


func set_hovered(value: bool) -> void:
	if hovered == value:
		return
	hovered = value
	if gate != null:
		gate.hovered = value
	if _hover_art != null:
		_hover_art.queue_redraw()


func set_gauge_visible(value: bool) -> void:
	## 主界面装饰沙盘不显示城门压力水尺；局内默认保持可见。
	_gauge_allowed = value
	if _gauge != null:
		_gauge.visible = _gauge_allowed and gate != null and gate.enabled


func get_hit_radius() -> float:
	return HIT_RADIUS


func get_nameplate_rect() -> Rect2:
	return status_rect_for(gate)


static func status_center_for(p_gate: WaterNetwork.Gate) -> Vector2:
	## 三节石刻水尺紧贴桥面向城内一侧的瓦檐外缘，沿桥轴居中。
	## 桥体局部 x=-19 为桥面内缘、x=-23 为内瓦檐外缘；水尺厚 10.5，
	## 中心落在局部 x=-28.5，恰好让石刻底座咬住瓦檐而不压桥面。
	if p_gate == null:
		return Vector2.ZERO
	return p_gate.position - p_gate.facing.normalized() * 28.5


func _build_gate_gauge() -> void:
	## 三节水尺作为 WaterGate 的世界层子节点：有效 z = 20 + 6 = 26。
	## 只有 shader 水尺留在世界层，结算弹窗在 CanvasLayer 50，绝无穿透可能。
	_gauge_horizontal = absf(gate.facing.y) > 0.5
	var gauge_size := GAUGE_SIZE if _gauge_horizontal else Vector2(GAUGE_SIZE.y, GAUGE_SIZE.x)
	_gauge = ColorRect.new()
	_gauge.name = "GateGauge"
	_gauge.color = Color.WHITE
	_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gauge.z_index = 6
	_gauge.size = gauge_size
	_gauge.pivot_offset = gauge_size * 0.5
	var local_center: Vector2 = status_center_for(gate) - gate.position
	_gauge.position = local_center - gauge_size * 0.5
	_gauge_material = ShaderMaterial.new()
	_gauge_material.shader = GAUGE_SHADER
	_gauge_material.set_shader_parameter("rect_px", gauge_size)
	_gauge_material.set_shader_parameter("gauge_scale", 1.0)
	_gauge_material.set_shader_parameter("vertical", 0.0 if _gauge_horizontal else 1.0)
	_gauge.material = _gauge_material
	add_child(_gauge)
	_update_gate_gauge()


func _update_gate_gauge() -> void:
	if _gauge == null or _gauge_material == null or gate == null:
		return
	_gauge.visible = _gauge_allowed and gate.enabled
	if not gate.enabled:
		return
	# 反向抵消相机缩放，水尺在屏幕上始终约 72×22px，不随镜头忽大忽小。
	var canvas_scale: float = get_viewport().get_canvas_transform().get_scale().x
	var counter: float = 1.0 / maxf(0.2, canvas_scale)
	_gauge.scale = Vector2(counter, counter)
	var pressure := gate.pressure
	var pulse: float = 0.5 + 0.5 * sin(_time * 7.0)
	var night: bool = network != null and network.theme_mode == &"lantern_night"
	_gauge_material.set_shader_parameter("fill_ratio", _gauge_fill_ratio(pressure))
	_gauge_material.set_shader_parameter("tier_color", _gauge_fill_color(pressure))
	_gauge_material.set_shader_parameter("border_color", GAUGE_BORDER_NIGHT if night else GAUGE_BORDER_DAY)
	_gauge_material.set_shader_parameter("inset_color", Color("#0E1620") if night else Color("#252E35"))
	_gauge_material.set_shader_parameter("night", 1.0 if night else 0.0)
	_gauge_material.set_shader_parameter("glow", (0.55 + 0.45 * pulse) if pressure >= 80.0 else 0.0)
	_gauge_material.set_shader_parameter("time_s", _time)


func _gauge_fill_ratio(pressure: float) -> float:
	## 三段门槛线性映射到视觉三等分：30/55/80 → 1/3、2/3、1.0。
	if pressure <= 30.0:
		return clampf(pressure / 30.0, 0.0, 1.0) / 3.0
	if pressure <= 55.0:
		return (1.0 + (pressure - 30.0) / 25.0) / 3.0
	if pressure <= 80.0:
		return (2.0 + (pressure - 55.0) / 25.0) / 3.0
	return 1.0


func _gauge_fill_color(pressure: float) -> Color:
	## 填充色在档位门槛前后 3% 内平滑过渡，避免整条水柱突然跳色。
	var color := GAUGE_DARK_CYAN
	color = color.lerp(GAUGE_SEGMENT_1, smoothstep(27.0, 30.0, pressure))
	color = color.lerp(GAUGE_SEGMENT_2, smoothstep(52.0, 55.0, pressure))
	color = color.lerp(GAUGE_TIER3, smoothstep(77.0, 80.0, pressure))
	return color


static func status_rect_for(p_gate: WaterNetwork.Gate) -> Rect2:
	if p_gate == null:
		return Rect2(-35.0, -35.0, 70.0, 70.0)
	var local_center := status_center_for(p_gate) - p_gate.position
	return Rect2(local_center - Vector2(35.0, 35.0), Vector2(70.0, 70.0))


static func plate_rect_for(p_gate: WaterNetwork.Gate) -> Rect2:
	## 兼容旧命中测试命名；现在返回紧凑状态组，而非大号白底铭牌。
	return status_rect_for(p_gate)


func _draw() -> void:
	if gate == null:
		return
	if not gate.enabled:
		_draw_sealed_gate()
		return
	var angle: float = atan2(gate.facing.y, gate.facing.x)
	draw_set_transform(Vector2.ZERO, angle, Vector2.ONE)
	_draw_body()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_body() -> void:
	var pressure01: float = clampf(gate.pressure / 100.0, 0.0, 1.0)
	var gate_open: bool = gate.is_open or gate.surge_pulse > 0.0
	if not gate_open and gate.open_anim < 0.08 and _texture_closed != null:
		draw_texture_rect(_texture_closed, Rect2(-80.0, -80.0, 160.0, 160.0), false)
	elif gate_open and gate.open_anim > 0.92 and _texture_open != null:
		draw_texture_rect(_texture_open, Rect2(-80.0, -80.0, 160.0, 160.0), false)
	else:
		# 开合过渡的几帧才走完整动态绘制；静态门体在其余时间不重绘。
		_draw_structure_dynamic(self)


func _draw_flow(canvas: CanvasItem) -> void:
	if gate == null or not gate.enabled:
		return
	var transitioning: bool = gate.open_anim > 0.08 and gate.open_anim < 0.92
	if transitioning:
		return
	var pressure01: float = clampf(gate.pressure / 100.0, 0.0, 1.0)
	if gate.culvert_glow > 0.02:
		if _glow_texture == null:
			_build_glow_texture()
		canvas.draw_texture_rect(
			_glow_texture,
			Rect2(-76.0, -76.0, 152.0, 152.0),
			false,
			ThemePalette.with_alpha(ThemePalette.WATER_HIGH, gate.culvert_glow * 0.34)
		)
	if gate.durability < 35.0:
		var danger_pulse: float = 0.35 + 0.25 * sin(_time * 8.0)
		canvas.draw_arc(
			Vector2.ZERO,
			54.0 + danger_pulse * 5.0,
			0.0,
			TAU,
			40,
			ThemePalette.with_alpha(ThemePalette.CRIMSON, danger_pulse),
			2.0,
			true
		)
	var gate_open: bool = gate.is_open or gate.surge_pulse > 0.0
	if not gate_open:
		_draw_pressure_foam(canvas, pressure01)
	else:
		_draw_open_flow(canvas, pressure01)
	if gate.hit_flash > 0.0:
		canvas.draw_rect(
			Rect2(-34.0, -24.0, 68.0, 48.0),
			ThemePalette.with_alpha(ThemePalette.CRIMSON, gate.hit_flash * 0.28)
		)


func _draw_hover_marks(canvas: CanvasItem) -> void:
	if not hovered:
		return
	DrawKit.bracket(canvas, Rect2(-58.0, -56.0, 116.0, 112.0), ThemePalette.AMBER, 14.0, 2.4)
	# 水尺已紧贴桥檐，短引线仅在间距足够时保留，避免零长度线。
	var group_center := status_center_for(gate) - gate.position
	if group_center.length() > 34.0:
		var start := group_center.normalized() * 24.0
		var end := group_center.normalized() * maxf(24.0, group_center.length() - 24.0)
		canvas.draw_line(start, end, ThemePalette.with_alpha(ThemePalette.AMBER, 0.38), 1.0, true)


# ---------------------------------------------------------------------------
# 桥闸实体
# ---------------------------------------------------------------------------
func _draw_structure_dynamic(canvas: CanvasItem) -> void:
	var closed_pressure: float = clampf(gate.pressure / 100.0, 0.0, 1.0)
	var channel_rect := Rect2(-34.0, -24.0, 68.0, 48.0)

	# 闸下深青河水
	DrawKit.fill(canvas, channel_rect, ThemePalette.WATER_DEEP, 4.0, ThemePalette.INK, 1.8)
	DrawKit.fill(canvas, channel_rect.grow(-2.0), ThemePalette.with_alpha(ThemePalette.WATER_LOW, 0.34), 3.0)
	_draw_channel_water(canvas, channel_rect, closed_pressure)


	# 木闸板（先画，随后桥面会盖住收起的上半段）
	_draw_wood_panel(canvas, closed_pressure)

	# 桥墩与桥上过道：启动时烘焙为一张静态贴图，每帧只发 1 次 draw call。
	if _static_texture != null:
		canvas.draw_texture_rect(_static_texture, Rect2(-80.0, -80.0, 160.0, 160.0), false)
	else:
		_draw_static_parts(canvas)

	# 开闸时桥下奔涌的亮水
	if gate.is_open or gate.surge_pulse > 0.0 or gate.open_anim > 0.35:
		_draw_open_flow(canvas, closed_pressure)


func _draw_pressure_foam(canvas: CanvasItem, pressure01: float) -> void:
	if pressure01 <= 0.30:
		return
	var foam_alpha: float = 0.12 + pressure01 * 0.52
	canvas.draw_arc(
		Vector2(26.0, 0.0),
		11.0 + sin(_time * 2.6) * 0.8,
		-1.32,
		1.32,
		18,
		ThemePalette.with_alpha(ThemePalette.WATER_FOAM, foam_alpha * 0.8),
		1.8,
		true
	)
	canvas.draw_line(
		Vector2(24.0, -20.0),
		Vector2(24.0, 20.0),
		ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.16 + pressure01 * 0.52),
		2.4,
		true
	)


func _draw_static_parts(canvas: CanvasItem) -> void:
	# 两侧深青砖石桥墩
	_draw_stone_pier(canvas, Rect2(-30.0, -48.0, 60.0, 20.0))
	_draw_stone_pier(canvas, Rect2(-30.0, 28.0, 60.0, 20.0))
	# 桥上过道、瓦檐与横木
	_draw_bridge(canvas)


func _start_static_bake() -> void:
	if _static_texture != null or _static_baking or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	_static_baking = true
	var viewport := SubViewport.new()
	viewport.name = "StaticBakeViewport"
	viewport.size = Vector2i(160, 160)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := StaticArt.new()
	art.name = "StaticArt"
	art.gate_view = self
	art.position = Vector2(80.0, 80.0)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(_on_static_bake_done.bind(viewport), CONNECT_ONE_SHOT)


func _on_static_bake_done(viewport: SubViewport) -> void:
	_static_baking = false
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		_static_texture = ImageTexture.create_from_image(image)
	viewport.queue_free()
	queue_redraw()


func _start_state_bake() -> void:
	if _state_baking or not is_inside_tree():
		return
	if _texture_closed != null and _texture_open != null:
		if _texture_sealed == null and not _sealed_attempted:
			_state_baking = true
			_bake_sealed_texture()
		return
	if DisplayServer.get_name() == "headless":
		return
	_state_baking = true
	# 两个 SubViewport 同帧各自 UPDATE_ONCE 时，Web 端第二个可能拿不到渲染结果；
	# 改为先烘闭闸、回调里再烘开闸，确保两张状态贴图都可靠生成。
	_bake_state_texture(false)


func _bake_state_texture(open_state: bool) -> void:
	var fake_gate := WaterNetwork.Gate.new()
	fake_gate.id = gate.id
	fake_gate.enabled = true
	fake_gate.is_open = open_state
	fake_gate.open_anim = 1.0 if open_state else 0.0
	fake_gate.pressure = 0.0
	var baker := WaterGate.new()
	baker.gate = fake_gate
	baker.network = network
	baker._time = 0.0

	var viewport := SubViewport.new()
	viewport.name = "StateBakeViewport_%s" % ("open" if open_state else "closed")
	viewport.size = Vector2i(160, 160)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := StateArt.new()
	art.name = "StateArt"
	art.bake_gate = baker
	art.position = Vector2(80.0, 80.0)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(
		_on_state_bake_done.bind(viewport, open_state),
		CONNECT_ONE_SHOT
	)


func _on_state_bake_done(viewport: SubViewport, open_state: bool) -> void:
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		var texture := ImageTexture.create_from_image(image)
		if open_state:
			_texture_open = texture
		else:
			_texture_closed = texture
	viewport.queue_free()
	if not open_state and _texture_open == null:
		call_deferred("_bake_state_texture", true)
	elif _texture_closed != null and _texture_open != null:
		if _texture_sealed == null and not _sealed_attempted:
			call_deferred("_bake_sealed_texture")
		else:
			_state_baking = false
	else:
		_state_baking = false
	queue_redraw()


func _bake_sealed_texture() -> void:
	## 封存门整块烘成一张贴图：闭闸门体 + 封条 + 桥体 + 退色朱印。
	if _sealed_attempted or _texture_sealed != null:
		_state_baking = false
		return
	_sealed_attempted = true
	var fake_gate := WaterNetwork.Gate.new()
	fake_gate.id = gate.id
	fake_gate.enabled = false
	fake_gate.is_open = false
	fake_gate.open_anim = 0.0
	fake_gate.pressure = 0.0
	var baker := WaterGate.new()
	baker.gate = fake_gate
	baker.network = network
	baker._font_serif = _font_serif
	baker._font_sans = _font_sans

	var viewport := SubViewport.new()
	viewport.name = "SealedStateViewport"
	viewport.size = Vector2i(160, 160)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := SealedArt.new()
	art.name = "SealedArt"
	art.bake_gate = baker
	art.position = Vector2(80.0, 80.0)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(_on_sealed_bake_done.bind(viewport), CONNECT_ONE_SHOT)


func _on_sealed_bake_done(viewport: SubViewport) -> void:
	_state_baking = false
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		_texture_sealed = ImageTexture.create_from_image(image)
	viewport.queue_free()
	queue_redraw()


func _draw_channel_water(canvas: CanvasItem, channel_rect: Rect2, pressure01: float) -> void:
	var gate_open: bool = gate.is_open or gate.surge_pulse > 0.0
	var flow_phase: float = fposmod(_time * (28.0 + pressure01 * 40.0), 44.0)
	if gate_open:
		flow_phase = fposmod(_time * 92.0, 44.0)
	var flow_lines := PackedVector2Array()
	for i in range(3):
		var y: float = channel_rect.position.y + 9.0 + float(i) * 13.0
		var start_x: float = channel_rect.position.x - 10.0 + flow_phase + float(i) * 15.0
		flow_lines.append(Vector2(start_x, y))
		flow_lines.append(Vector2(start_x + 15.0, y))
	canvas.draw_multiline(
		flow_lines,
		ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.14 + pressure01 * 0.18),
		1.2,
		false
	)

	if not gate_open:
		# 闭闸蓄压：水在闸板外侧受阻鼓起，白沫随压力翻涌。
		var panel_outer := 24.0
		var half := 22.0
		var foam_alpha: float = 0.12 + pressure01 * 0.52
		for i in range(2):
			var radius: float = 8.0 + float(i) * 6.0 + sin(_time * 2.6 + float(i)) * 0.8
			canvas.draw_arc(
				Vector2(panel_outer + 2.0, 0.0),
				radius,
				-1.32,
				1.32,
				18,
				ThemePalette.with_alpha(ThemePalette.WATER_FOAM, foam_alpha * (0.8 - float(i) * 0.18)),
				1.8 if i == 0 else 1.1,
				true
			)
		canvas.draw_line(
			Vector2(panel_outer, -half + 2.0),
			Vector2(panel_outer, half - 2.0),
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.16 + pressure01 * 0.52),
			2.4,
			true
		)
		for i in range(4):
			var y: float = -half + 7.0 + float(i) * 10.0
			var wobble: float = sin(_time * 5.0 + float(i) * 1.3) * 2.0
			canvas.draw_circle(
				Vector2(panel_outer + 5.0 + wobble, y),
				1.2 + pressure01 * 1.4,
				ThemePalette.with_alpha(ThemePalette.WATER_FOAM, foam_alpha * 0.8)
			)


func _draw_wood_panel(canvas: CanvasItem, pressure01: float) -> void:
	if gate.open_anim >= 0.94:
		return
	var open_t: float = clampf(gate.open_anim, 0.0, 1.0)
	var panel_x: float = lerpf(13.0, -13.0, open_t)
	var half: float = lerpf(23.0, 12.0, open_t)
	var panel := Rect2(panel_x - 10.0, -half, 20.0, half * 2.0)
	var panel_color := GATE_WOOD
	if gate.hit_flash > 0.0:
		panel_color = ThemePalette.CRIMSON.lerp(GATE_WOOD, 1.0 - gate.hit_flash * 0.7)

	# 投影 + 侧厚 + 木面
	DrawKit.fill(canvas, Rect2(panel.position + Vector2(3.0, 4.0), panel.size), ThemePalette.SHADOW, 2.0)
	DrawKit.fill(canvas, panel, panel_color, 2.0, ThemePalette.INK, 1.8)
	DrawKit.fill(canvas, panel.grow(-1.4), GATE_WOOD_LIGHT, 1.4, Color.TRANSPARENT, 0.0)

	# 横向木条拼接（合并为两条多段线）
	var dark_seams := PackedVector2Array()
	var light_seams := PackedVector2Array()
	for i in range(1, 5):
		var x: float = panel.position.x + 2.0 + float(i) * (panel.size.x - 4.0) / 5.0
		dark_seams.append(Vector2(x, panel.position.y + 2.0))
		dark_seams.append(Vector2(x, panel.end.y - 2.0))
		light_seams.append(Vector2(x + 0.7, panel.position.y + 2.0))
		light_seams.append(Vector2(x + 0.7, panel.end.y - 2.0))
	canvas.draw_multiline(dark_seams, ThemePalette.with_alpha(GATE_WOOD_DARK, 0.85), 0.9, false)
	canvas.draw_multiline(light_seams, ThemePalette.with_alpha(ThemePalette.WOOD_LIGHT, 0.22), 0.6, false)

	# 暗铁箍与铆钉
	var band_lines := PackedVector2Array()
	for band_x in [panel.position.x + 0.6, panel.end.x - 2.8]:
		var x: float = band_x
		canvas.draw_rect(Rect2(x, panel.position.y, 2.2, panel.size.y), GATE_IRON)
		band_lines.append(Vector2(x + 1.1, panel.position.y))
		band_lines.append(Vector2(x + 1.1, panel.end.y))
		var rivet_y: float = panel.position.y + panel.size.y * 0.34
		canvas.draw_circle(Vector2(x + 1.1, rivet_y), 1.4, GATE_IRON_LIGHT)
	canvas.draw_multiline(band_lines, GATE_IRON_LIGHT, 0.7, false)

	# 门环（单环，减少细节 draw call）
	var ring_center := Vector2(panel.get_center().x, 0.0)
	canvas.draw_arc(ring_center, 3.8, 0.0, TAU, 14, GATE_IRON, 1.6, true)
	canvas.draw_arc(ring_center, 3.8, -0.5, 1.9, 10, GATE_IRON_LIGHT, 0.7, true)

	# 高压时门板边缘渗出白沫
	if pressure01 > 0.45:
		for i in range(2):
			var y: float = -half + 8.0 + float(i) * (half - 4.0) * 0.7
			var pulse: float = 0.4 + 0.6 * absf(sin(_time * 4.2 + float(i) * 2.1))
			canvas.draw_circle(
				Vector2(panel.end.x + 1.0, y),
				1.0 + pressure01 * 1.2,
				ThemePalette.with_alpha(ThemePalette.WATER_FOAM, (pressure01 - 0.4) * 1.2 * pulse)
			)


func _draw_stone_pier(canvas: CanvasItem, rect: Rect2) -> void:
	# 手工两层矩形替代 slab 的多次 fill，减少每帧 draw call。
	canvas.draw_rect(Rect2(rect.position + Vector2(4.0, 5.0), rect.size), ThemePalette.SHADOW)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.0, 6.0), rect.size), BRIDGE_STONE_DARK)
	canvas.draw_rect(rect, ThemePalette.WALL_TOP)
	canvas.draw_rect(rect, ThemePalette.INK, false, 1.6)
	# 砖缝：短横线错缝排布，合并为一次 draw_multiline
	var seams := PackedVector2Array()
	for row in range(3):
		var y: float = rect.position.y + 4.0 + float(row) * 5.0
		seams.append(Vector2(rect.position.x + 3.0, y))
		seams.append(Vector2(rect.end.x - 3.0, y))
		for col in range(3):
			var x: float = rect.position.x + 9.0 + float(col) * 18.0 + (4.0 if row % 2 == 1 else 0.0)
			seams.append(Vector2(x, y))
			seams.append(Vector2(x, y + 5.0))
	canvas.draw_multiline(seams, ThemePalette.with_alpha(ThemePalette.INK, 0.42), 0.8, false)
	# 内岸压边
	canvas.draw_line(
		Vector2(rect.position.x + 4.0, rect.position.y + 1.0),
		Vector2(rect.end.x - 4.0, rect.position.y + 1.0),
		ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.65),
		1.0,
		true
	)


func _draw_bridge(canvas: CanvasItem) -> void:
	var deck := Rect2(-19.0, -47.0, 20.0, 94.0)
	# 桥下阴影，压出水道纵深
	DrawKit.fill(canvas, Rect2(-8.0, -24.0, 22.0, 48.0), ThemePalette.with_alpha(ThemePalette.INK, 0.18), 3.0)
	canvas.draw_arc(Vector2(4.0, 0.0), 22.0, -1.35, 1.35, 20, ThemePalette.with_alpha(ThemePalette.INK, 0.55), 1.2, true)
	canvas.draw_arc(Vector2(1.0, 0.0), 26.0, -1.25, 1.25, 20, ThemePalette.with_alpha(ThemePalette.INK, 0.24), 0.9, true)

	# 木质过道（两层矩形 + 描边）
	canvas.draw_rect(Rect2(deck.position + Vector2(5.0, 7.0), deck.size), ThemePalette.SHADOW)
	canvas.draw_rect(Rect2(deck.position + Vector2(0.0, 7.0), deck.size), ThemePalette.WOOD_DARK)
	canvas.draw_rect(deck, ThemePalette.WOOD_LIGHT)
	canvas.draw_rect(deck, ThemePalette.INK, false, 1.5)
	var planks := PackedVector2Array()
	for y in range(-44, 45, 9):
		planks.append(Vector2(deck.position.x + 2.0, float(y)))
		planks.append(Vector2(deck.end.x - 2.0, float(y)))
	canvas.draw_multiline(planks, ThemePalette.with_alpha(ThemePalette.WOOD_DARK, 0.55), 0.9, false)

	# 两侧瓦檐
	var tile_lines := PackedVector2Array()
	for eave_x in [-23.0, 1.0]:
		var x: float = eave_x
		var eave := Rect2(x, -49.0, 4.0, 98.0)
		canvas.draw_rect(eave, ROOF_TILE_LIGHT)
		canvas.draw_rect(eave, ThemePalette.INK, false, 0.9)
		for y in range(-47, 48, 7):
			tile_lines.append(Vector2(eave.position.x + 0.5, float(y)))
			tile_lines.append(Vector2(eave.end.x - 0.5, float(y)))
	canvas.draw_multiline(tile_lines, ThemePalette.with_alpha(ThemePalette.INK, 0.42), 0.8, false)

	# 横木梁
	var beam_highlights := PackedVector2Array()
	for beam_y in [-31.0, 0.0, 31.0]:
		var y: float = beam_y
		canvas.draw_rect(Rect2(-23.0, y - 2.0, 28.0, 4.0), ThemePalette.WOOD_DARK)
		beam_highlights.append(Vector2(-22.0, y - 0.8))
		beam_highlights.append(Vector2(4.0, y - 0.8))
		canvas.draw_circle(Vector2(-21.0, y), 1.3, GATE_IRON_LIGHT)
	canvas.draw_multiline(beam_highlights, ThemePalette.with_alpha(ThemePalette.WOOD_LIGHT, 0.4), 0.7, false)

	# 桥头石栏压边
	canvas.draw_line(Vector2(-20.0, -47.0), Vector2(-20.0, 47.0), ThemePalette.with_alpha(ThemePalette.INK, 0.75), 1.4, true)
	canvas.draw_line(Vector2(1.0, -47.0), Vector2(1.0, 47.0), ThemePalette.with_alpha(ThemePalette.INK, 0.45), 1.0, true)


func _draw_open_flow(canvas: CanvasItem, pressure01: float) -> void:
	var open_t: float = clampf(gate.open_anim, 0.0, 1.0)
	var alpha: float = (0.20 + pressure01 * 0.30) * open_t
	var open_lines := PackedVector2Array()
	for i in range(4):
		var y: float = -18.0 + float(i) * 12.0
		var phase: float = fposmod(_time * 130.0 + float(i) * 16.0, 56.0)
		var x: float = -30.0 + phase
		open_lines.append(Vector2(x, y))
		open_lines.append(Vector2(x + 22.0, y + sin(_time * 7.0 + float(i)) * 1.5))
	canvas.draw_multiline(open_lines, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha), 1.6, false)
	# 桥下亮水口
	canvas.draw_rect(
		Rect2(-7.0, -17.0, 13.0, 34.0),
		ThemePalette.with_alpha(ThemePalette.WATER_HIGH, 0.14 * open_t)
	)
	var lip: float = 0.22 + pressure01 * 0.38
	for i in range(2):
		canvas.draw_arc(
			Vector2(8.0, 0.0),
			12.0 + float(i) * 5.0,
			-1.2,
			1.2,
			16,
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, lip * (1.0 - float(i) * 0.3)),
			1.4,
			true
		)


func _draw_sealed_gate() -> void:
	var angle: float = atan2(gate.facing.y, gate.facing.x)
	draw_set_transform(Vector2.ZERO, angle, Vector2.ONE)
	if _texture_sealed != null:
		# 封存门整块已烘成一张贴图，常驻仅 1 次 draw call。
		draw_texture_rect(_texture_sealed, Rect2(-80.0, -80.0, 160.0, 160.0), false)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	if _texture_closed != null:
		draw_texture_rect(_texture_closed, Rect2(-80.0, -80.0, 160.0, 160.0), false)
		_draw_sealed_overlay()
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	var channel_rect := Rect2(-34.0, -24.0, 68.0, 48.0)
	DrawKit.fill(self, channel_rect, ThemePalette.PAPER_SHADE.darkened(0.18), 4.0, ThemePalette.INK, 1.8)

	# 封存闸板：更深、更旧，正中盖一枚退色朱印
	var panel := Rect2(7.0, -23.0, 20.0, 46.0)
	DrawKit.fill(self, Rect2(panel.position + Vector2(3.0, 4.0), panel.size), ThemePalette.SHADOW, 2.0)
	DrawKit.fill(self, panel, GATE_WOOD_DARK, 2.0, ThemePalette.INK, 1.8)
	for i in range(1, 4):
		var x: float = panel.position.x + 2.0 + float(i) * panel.size.x / 4.0
		draw_line(Vector2(x, panel.position.y + 2.0), Vector2(x, panel.end.y - 2.0), ThemePalette.with_alpha(ThemePalette.INK, 0.75), 0.9, true)
	draw_rect(Rect2(panel.position.x + 1.0, panel.position.y, 2.0, panel.size.y), GATE_IRON)
	draw_rect(Rect2(panel.end.x - 3.0, panel.position.y, 2.0, panel.size.y), GATE_IRON)
	for i in range(4):
		var y: float = panel.position.y + 5.0 + float(i) * 12.0
		draw_circle(Vector2(panel.position.x + 2.0, y), 1.0, GATE_IRON_LIGHT)
		draw_circle(Vector2(panel.end.x - 2.0, y), 1.0, GATE_IRON_LIGHT)
	if _static_texture != null:
		draw_texture_rect(_static_texture, Rect2(-80.0, -80.0, 160.0, 160.0), false)
	else:
		_draw_static_parts(self)
	DrawKit.seal(
		self,
		_font_serif,
		Rect2(panel.get_center().x - 7.0, panel.get_center().y - 7.0, 14.0, 14.0),
		"封",
		ThemePalette.with_alpha(ThemePalette.CRIMSON_DEEP, 0.78),
		10
	)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_sealed_static(canvas: CanvasItem) -> void:
	## 封存门烘焙用：不读任何运行贴图，直接画一次完整静态封存门。
	var channel_rect := Rect2(-34.0, -24.0, 68.0, 48.0)
	DrawKit.fill(canvas, channel_rect, ThemePalette.PAPER_SHADE.darkened(0.18), 4.0, ThemePalette.INK, 1.8)

	var panel := Rect2(7.0, -23.0, 20.0, 46.0)
	DrawKit.fill(canvas, Rect2(panel.position + Vector2(3.0, 4.0), panel.size), ThemePalette.SHADOW, 2.0)
	DrawKit.fill(canvas, panel, GATE_WOOD_DARK, 2.0, ThemePalette.INK, 1.8)
	var seams := PackedVector2Array()
	for i in range(1, 4):
		var x: float = panel.position.x + 2.0 + float(i) * panel.size.x / 4.0
		seams.append(Vector2(x, panel.position.y + 2.0))
		seams.append(Vector2(x, panel.end.y - 2.0))
	canvas.draw_multiline(seams, ThemePalette.with_alpha(ThemePalette.INK, 0.75), 0.9, false)
	canvas.draw_rect(Rect2(panel.position.x + 1.0, panel.position.y, 2.0, panel.size.y), GATE_IRON)
	canvas.draw_rect(Rect2(panel.end.x - 3.0, panel.position.y, 2.0, panel.size.y), GATE_IRON)
	for y in range(int(panel.position.y + 5.0), int(panel.end.y), 12):
		canvas.draw_circle(Vector2(panel.position.x + 2.0, float(y)), 1.0, GATE_IRON_LIGHT)
		canvas.draw_circle(Vector2(panel.end.x - 2.0, float(y)), 1.0, GATE_IRON_LIGHT)
	_draw_static_parts(canvas)
	DrawKit.seal(
		canvas,
		_font_serif,
		Rect2(panel.get_center().x - 7.0, panel.get_center().y - 7.0, 14.0, 14.0),
		"封",
		ThemePalette.with_alpha(ThemePalette.CRIMSON_DEEP, 0.78),
		10
	)


func _draw_sealed_overlay() -> void:
	var panel := Rect2(7.0, -23.0, 20.0, 46.0)
	DrawKit.fill(self, panel, GATE_WOOD_DARK, 2.0, ThemePalette.INK, 1.8)
	var seams := PackedVector2Array()
	for i in range(1, 3):
		var x: float = panel.position.x + float(i) * panel.size.x / 3.0
		seams.append(Vector2(x, panel.position.y + 2.0))
		seams.append(Vector2(x, panel.end.y - 2.0))
	draw_multiline(seams, ThemePalette.with_alpha(ThemePalette.INK, 0.75), 0.9, false)
	draw_rect(Rect2(panel.position.x + 1.0, panel.position.y, 2.0, panel.size.y), GATE_IRON)
	draw_rect(Rect2(panel.end.x - 3.0, panel.position.y, 2.0, panel.size.y), GATE_IRON)
	DrawKit.seal(
		self,
		_font_serif,
		Rect2(panel.get_center().x - 7.0, panel.get_center().y - 7.0, 14.0, 14.0),
		"封",
		ThemePalette.with_alpha(ThemePalette.CRIMSON_DEEP, 0.78),
		10
	)


func _build_steam() -> void:
	## 预烘一张 48×64 蒸汽羽状贴图，用 modulate.a 随压力淡入；
	## 不再使用 CPUParticles2D，避免每帧粒子模拟拖慢 Web 主线程。
	if _steam_sprite != null:
		return
	var image := Image.create(48, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		var t: float = float(y) / 63.0
		var center: float = 24.0 + sin(t * 5.2) * 5.0
		var half: float = 7.0 + (1.0 - t) * 9.0
		for x in range(48):
			var dx: float = absf(float(x) - center) / half
			var alpha: float = clampf(1.0 - dx, 0.0, 1.0)
			alpha = pow(alpha, 1.6) * smoothstep(0.0, 0.18, t) * (1.0 - t * 0.45) * 0.22
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_steam_sprite = Sprite2D.new()
	_steam_sprite.name = "PressureSteam"
	_steam_sprite.texture = ImageTexture.create_from_image(image)
	_steam_sprite.position = Vector2(-24.0, -66.0)
	_steam_sprite.z_index = 2
	_steam_sprite.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_steam_sprite.visible = false
	add_child(_steam_sprite)


func _build_glow_texture() -> void:
	if _glow_texture != null:
		return
	## 64×64 预烘软光斑，替代逐帧四层同心圆。
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var uv := Vector2((float(x) + 0.5) / 64.0 * 2.0 - 1.0, (float(y) + 0.5) / 64.0 * 2.0 - 1.0)
			var distance := clampf(uv.length(), 0.0, 1.0)
			var alpha := pow(1.0 - distance, 1.8)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_glow_texture = ImageTexture.create_from_image(image)
