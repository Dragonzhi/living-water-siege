class_name IntakeValve
extends Node2D
## 城内引水闸 / 单向分流阀。
## 菱形石闸 + 可旋转木轮，开启时引水润田，关闭时防涝。

const HIT_RADIUS := 36.0
const BRANCH_SHADER := preload("res://shaders/branch.gdshader")
const SUPPLY_HALF_WIDTH := 6.2
const MAIN_CANAL_HALF_WIDTH := 19.0

var valve: WaterNetwork.Valve = null
var network: WaterNetwork = null
var hovered: bool = false

var _time: float = 0.0
var _wheel_angle: float = 0.0
var _font_sans: Font
var _font_serif: Font
var _texture_closed: ImageTexture = null
var _texture_open: ImageTexture = null
var _state_baking: bool = false
var _wheel_texture_closed: ImageTexture = null
var _wheel_texture_open: ImageTexture = null
var _wheel_baking: bool = false
var _body_sprite: Sprite2D = null
var _wheel_sprite: Sprite2D = null
var _branch_art: BranchArt = null
var _supply_art: SupplyArt = null
var _supply_anim_snapshot: float = -1.0
var _branch_rects: Array[ColorRect] = []
var _branch_materials: Array[ShaderMaterial] = []
var _closed_state_attempted: bool = false
var _open_state_attempted: bool = false
var _closed_wheel_attempted: bool = false
var _open_wheel_attempted: bool = false


class StateArt extends Node2D:
	var bake_valve: IntakeValve = null

	func _draw() -> void:
		if bake_valve != null:
			bake_valve._draw_baked_state(self)

	func _exit_tree() -> void:
		if is_instance_valid(bake_valve):
			bake_valve.free()


class WheelArt extends Node2D:
	var bake_valve: IntakeValve = null

	func _draw() -> void:
		if bake_valve != null:
			bake_valve._draw_wheel_static(self)

	func _exit_tree() -> void:
		if is_instance_valid(bake_valve):
			bake_valve.free()


class BranchArt extends Node2D:
	## 输水支渠单独一层，z 低于稻田与阀体，让两端自然插进田埂和阀门底座。
	var valve_view: IntakeValve = null

	func _draw() -> void:
		if valve_view != null:
			valve_view._draw_branch_layer(self)


class SupplyArt extends Node2D:
	## 主渠→阀门供水石渠：仅在阀体与田埂之下露出的静态石渠身。
	var valve_view: IntakeValve = null

	func _draw() -> void:
		if valve_view != null:
			valve_view._draw_supply_channel(self)


func setup(p_valve: WaterNetwork.Valve, p_network: WaterNetwork) -> void:
	valve = p_valve
	network = p_network
	position = valve.position
	name = "Valve_%s" % String(valve.id)
	z_index = 24
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_body_sprite = Sprite2D.new()
	_body_sprite.name = "BodySprite"
	_body_sprite.centered = true
	_body_sprite.z_index = -1
	_body_sprite.visible = false
	add_child(_body_sprite)
	_wheel_sprite = Sprite2D.new()
	_wheel_sprite.name = "WheelSprite"
	_wheel_sprite.centered = true
	_wheel_sprite.position = Vector2(0.0, 1.0)
	_wheel_sprite.z_index = 1
	_wheel_sprite.visible = false
	add_child(_wheel_sprite)
	# 供水石渠：单独静态层，有效 z = 24 - 16 = 8，压在阀体/田埂/支渠水流之下。
	_supply_art = SupplyArt.new()
	_supply_art.name = "SupplyArt"
	_supply_art.valve_view = self
	_supply_art.z_index = -16
	add_child(_supply_art)
	# 每条支渠一个 Shader ColorRect：有效 z = 24 - 16 = 8，
	# 高于宣纸地形、低于稻田（10）与阀体（23）。
	for i in range(4):
		var branch := ColorRect.new()
		branch.name = "Branch%d" % i
		branch.color = Color.WHITE
		branch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		branch.visible = false
		branch.z_index = -16
		var branch_material := ShaderMaterial.new()
		branch_material.shader = BRANCH_SHADER
		branch.material = branch_material
		add_child(branch)
		_branch_rects.append(branch)
		_branch_materials.append(branch_material)
	call_deferred("_start_state_bake")
	queue_redraw()


func _process(delta: float) -> void:
	if valve == null:
		return
	_time += delta
	var target: float = 1.0 if valve.is_open else 0.0
	valve.open_anim = lerpf(valve.open_anim, target, minf(1.0, delta * 12.0))
	# 开闸时水轮持续缓转，闭闸后随 open_anim 平滑停住。
	_wheel_angle += delta * valve.open_anim * 2.35
	var body_texture: ImageTexture = _texture_open if valve.is_open else _texture_closed
	if _body_sprite != null:
		if body_texture != null:
			_body_sprite.texture = body_texture
			_body_sprite.visible = true
		else:
			_body_sprite.visible = false
	var wheel_texture: ImageTexture = _wheel_texture_open if valve.is_open else _wheel_texture_closed
	if _wheel_sprite != null:
		if wheel_texture != null:
			_wheel_sprite.texture = wheel_texture
			_wheel_sprite.visible = true
			_wheel_sprite.rotation = _wheel_angle
		else:
			_wheel_sprite.visible = false
	_update_branch_rects()
	if _supply_art != null and absf(valve.open_anim - _supply_anim_snapshot) > 0.06:
		_supply_anim_snapshot = valve.open_anim
		_supply_art.queue_redraw()
	queue_redraw()


func set_hovered(value: bool) -> void:
	if hovered == value:
		return
	hovered = value
	if valve != null:
		valve.hovered = value
	queue_redraw()


func get_hit_radius() -> float:
	return HIT_RADIUS


func _draw() -> void:
	if valve == null:
		return
	if _has_fire():
		var pulse: float = 0.5 + 0.35 * sin(_time * 10.0)
		draw_arc(Vector2.ZERO, 31.0 + pulse * 3.0, 0.0, TAU, 32, ThemePalette.with_alpha(ThemePalette.CRIMSON, 0.8), 2.2, true)

	# 阀体与支渠底槽由预烘 Sprite 常驻；每帧只补流水、脉冲与转轮。
	if _body_sprite == null or not _body_sprite.visible:
		if valve.is_open and _texture_open != null:
			draw_texture_rect(_texture_open, Rect2(-96.0, -96.0, 192.0, 192.0), false)
		elif not valve.is_open and _texture_closed != null:
			draw_texture_rect(_texture_closed, Rect2(-96.0, -96.0, 192.0, 192.0), false)
		else:
			_draw_baked_state(self)
	_draw_state_pulse()
	if _wheel_sprite == null or not _wheel_sprite.visible:
		_draw_wheel()
	if hovered:
		DrawKit.bracket(self, Rect2(-34.0, -34.0, 68.0, 66.0), ThemePalette.AMBER, 10.0, 2.2)
	# 阀门铭牌与键位印统一由 HUD 世界状态层绘制，昼夜都不会被后处理压暗。


func _draw_baked_state(canvas: CanvasItem) -> void:
	_draw_base(canvas)
	_draw_state_frame(canvas)


func _start_state_bake() -> void:
	if _state_baking or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	if _texture_closed != null and _texture_open != null:
		if _wheel_texture_closed != null and _wheel_texture_open != null:
			return
		_state_baking = true
		_bake_wheel(false)
		return
	_state_baking = true
	_bake_state(false)


func _bake_state(open_state: bool) -> void:
	if open_state:
		_open_state_attempted = true
	else:
		_closed_state_attempted = true
	var fake_valve := WaterNetwork.Valve.new()
	fake_valve.id = valve.id
	fake_valve.position = valve.position
	fake_valve.is_open = open_state
	fake_valve.open_anim = 1.0 if open_state else 0.0
	var baker := IntakeValve.new()
	baker.valve = fake_valve
	baker.network = network

	var viewport := SubViewport.new()
	viewport.name = "ValveStateViewport_%s" % ("open" if open_state else "closed")
	viewport.size = Vector2i(192, 192)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := StateArt.new()
	art.name = "StateArt"
	art.bake_valve = baker
	art.position = Vector2(96.0, 96.0)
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
	if not open_state and not _open_state_attempted:
		call_deferred("_bake_state", true)
	elif not _closed_wheel_attempted:
		call_deferred("_bake_wheel", false)
	elif not _open_wheel_attempted:
		call_deferred("_bake_wheel", true)
	else:
		_state_baking = false
	queue_redraw()


func _bake_wheel(open_state: bool) -> void:
	if open_state:
		_open_wheel_attempted = true
	else:
		_closed_wheel_attempted = true
	var fake_valve := WaterNetwork.Valve.new()
	fake_valve.id = valve.id
	fake_valve.position = valve.position
	fake_valve.is_open = open_state
	fake_valve.open_anim = 1.0 if open_state else 0.0
	var baker := IntakeValve.new()
	baker.valve = fake_valve
	baker.network = network
	baker._wheel_angle = 0.0
	var viewport := SubViewport.new()
	viewport.name = "ValveWheelViewport_%s" % ("open" if open_state else "closed")
	viewport.size = Vector2i(64, 64)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := WheelArt.new()
	art.name = "WheelArt"
	art.bake_valve = baker
	art.position = Vector2(32.0, 32.0)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(
		_on_wheel_bake_done.bind(viewport, open_state),
		CONNECT_ONE_SHOT
	)


func _on_wheel_bake_done(viewport: SubViewport, open_state: bool) -> void:
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		var texture := ImageTexture.create_from_image(image)
		if open_state:
			_wheel_texture_open = texture
		else:
			_wheel_texture_closed = texture
	viewport.queue_free()
	if not open_state and not _open_wheel_attempted:
		call_deferred("_bake_wheel", true)
	else:
		_state_baking = false
	queue_redraw()


func _update_branch_rects() -> void:
	## 支渠改为 Shader 单 draw call：每帧只更新矩形与 uniform，不重绘多段线。
	var used := 0
	var open_t: float = clampf(valve.open_anim, 0.0, 1.0) if valve != null else 0.0
	var wet_color: Color = ThemePalette.WATER_LOW.darkened(0.35).lerp(
		ThemePalette.WATER_HIGH,
		0.45 + open_t * 0.55
	)
	if network != null and valve != null:
		for field_id in network.get_valve_fields(valve.id):
			var field := network.get_field(field_id)
			if field == null or used >= _branch_rects.size():
				continue
			var data := _branch_data(field)
			if data.is_empty():
				continue
			var rect: Rect2 = data["rect"]
			var branch := _branch_rects[used]
			var material := _branch_materials[used]
			branch.position = rect.position
			branch.size = rect.size
			branch.visible = true
			material.set_shader_parameter("rect_px", rect.size)
			material.set_shader_parameter("vertical", 1.0 if bool(data["vertical"]) else 0.0)
			material.set_shader_parameter("reverse", 1.0 if bool(data["reverse"]) else 0.0)
			material.set_shader_parameter("open_t", open_t)
			material.set_shader_parameter("time_s", _time)
			material.set_shader_parameter("wet_color", wet_color)
			used += 1
	for i in range(used, _branch_rects.size()):
		_branch_rects[i].visible = false


func _draw_branch_layer(canvas: CanvasItem) -> void:
	## 垂直/水平直连短渠：只画一条矩形直渠，禁止 L 形折弯与斜线。
	## 本层有效 z 低于田埂与阀体，渠首渠尾分别被阀门底座、田埂压住。
	if network == null:
		return
	for field_id in network.get_valve_fields(valve.id):
		var field := network.get_field(field_id)
		if field == null:
			continue
		var data := _branch_data(field)
		if data.is_empty():
			continue
		var rect: Rect2 = data["rect"]
		var start: Vector2 = data["start"]
		var end: Vector2 = data["end"]
		var vertical: bool = bool(data["vertical"])
		var open_t: float = clampf(valve.open_anim, 0.0, 1.0)
		var wet_color: Color = ThemePalette.WATER_LOW.darkened(0.35).lerp(
			ThemePalette.WATER_HIGH,
			0.45 + open_t * 0.55
		)
		var channel_color: Color = Color("#343B40").lerp(wet_color, open_t)

		# 渠岸 + 渠身：一条笔直矩形，两端不画封口。
		canvas.draw_rect(rect.grow(1.6), ThemePalette.with_alpha(ThemePalette.INK, 0.84))
		canvas.draw_rect(rect, channel_color)
		if vertical:
			canvas.draw_line(
				Vector2(rect.position.x + 0.9, rect.position.y),
				Vector2(rect.position.x + 0.9, rect.end.y),
				ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.4),
				1.0,
				true
			)
			canvas.draw_line(
				Vector2(rect.end.x - 0.9, rect.position.y),
				Vector2(rect.end.x - 0.9, rect.end.y),
				ThemePalette.with_alpha(ThemePalette.INK, 0.5),
				1.0,
				true
			)
		else:
			canvas.draw_line(
				Vector2(rect.position.x, rect.position.y + 0.9),
				Vector2(rect.end.x, rect.position.y + 0.9),
				ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.4),
				1.0,
				true
			)
			canvas.draw_line(
				Vector2(rect.position.x, rect.end.y - 0.9),
				Vector2(rect.end.x, rect.end.y - 0.9),
				ThemePalette.with_alpha(ThemePalette.INK, 0.5),
				1.0,
				true
			)

		var span: float = absf(end.y - start.y) if vertical else absf(end.x - start.x)
		if open_t > 0.04 and span > 6.0:
			# 开闸：三道水纹从阀门一侧笔直推向田埂。
			for k in range(3):
				var t: float = fposmod(_time * 0.9 + float(k) / 3.0, 1.0)
				var center := start.lerp(end, t)
				var half_dash: float = 5.0 * open_t
				var from := center
				var to := center
				if vertical:
					from.y -= half_dash
					to.y += half_dash
				else:
					from.x -= half_dash
					to.x += half_dash
				canvas.draw_line(
					from,
					to,
					ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.28 + 0.36 * open_t),
					1.6,
					true
				)
		elif open_t <= 0.04:
			# 闭闸：渠心一道干涸暗线，末端一枚沉暗朱砂止点。
			var center_line := rect.get_center()
			if vertical:
				canvas.draw_line(
					Vector2(center_line.x, start.y),
					Vector2(center_line.x, end.y),
					ThemePalette.with_alpha(ThemePalette.INK, 0.42),
					1.0,
					true
				)
			else:
				canvas.draw_line(
					Vector2(start.x, center_line.y),
					Vector2(end.x, center_line.y),
					ThemePalette.with_alpha(ThemePalette.INK, 0.42),
					1.0,
					true
				)
				canvas.draw_rect(
					Rect2(end - Vector2(2.2, 2.2), Vector2(4.4, 4.4)),
					ThemePalette.with_alpha(ThemePalette.CRIMSON_DEEP, 0.62)
				)


func _draw_supply_channel(canvas: CanvasItem) -> void:
	## 主渠→北/南阀的严格垂直石渠。与出水短管同层，压在阀门底座与田埂之下；
	## 东/西阀直接坐在东西主干渠上，主干渠本身就是其供水来源。
	if network == null:
		return
	var canal_y: float = network.fort_center.y
	var offset_y: float = valve.position.y - canal_y
	if absf(offset_y) <= MAIN_CANAL_HALF_WIDTH + 10.0:
		return
	var span := _main_canal_span()
	if span.x >= span.y:
		return
	if valve.position.x < span.x + SUPPLY_HALF_WIDTH or valve.position.x > span.y - SUPPLY_HALF_WIDTH:
		return
	var direction: float = signf(offset_y)
	var canal_edge_y: float = canal_y + direction * MAIN_CANAL_HALF_WIDTH
	var end_y: float = valve.position.y
	if absf(end_y - canal_edge_y) < 8.0:
		return
	var half: float = SUPPLY_HALF_WIDTH
	var local_start_y: float = canal_edge_y - valve.position.y
	var local_end_y: float = end_y - valve.position.y
	var rect := Rect2(
		-half,
		minf(local_start_y, local_end_y),
		half * 2.0,
		absf(local_end_y - local_start_y)
	)
	var open_t: float = clampf(valve.open_anim, 0.0, 1.0)
	var stone_color := Color("#343B40").lerp(
		ThemePalette.WATER_LOW.darkened(0.22),
		open_t * 0.26
	)
	# 与出水支渠一致的墨边 + 深色石渠身；两端不封口，分别插进主渠与阀座。
	canvas.draw_rect(rect.grow(1.8), ThemePalette.with_alpha(ThemePalette.INK, 0.84))
	canvas.draw_rect(rect, stone_color)
	canvas.draw_line(
		Vector2(rect.position.x + 0.9, rect.position.y),
		Vector2(rect.position.x + 0.9, rect.end.y),
		ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.42),
		1.0,
		true
	)
	canvas.draw_line(
		Vector2(rect.end.x - 0.9, rect.position.y),
		Vector2(rect.end.x - 0.9, rect.end.y),
		ThemePalette.with_alpha(ThemePalette.INK, 0.52),
		1.0,
		true
	)
	# 疏落石砌横缝：让长条供水渠读得出“石块砌成”，而不是一根深色塑料管。
	var seam_y: float = rect.position.y + 18.0
	while seam_y < rect.end.y - 8.0:
		canvas.draw_line(
			Vector2(rect.position.x + 1.6, seam_y),
			Vector2(rect.end.x - 1.6, seam_y),
			ThemePalette.with_alpha(ThemePalette.INK, 0.22),
			0.7,
			true
		)
		seam_y += 18.0
	var center_x: float = rect.get_center().x
	canvas.draw_line(
		Vector2(center_x, rect.position.y),
		Vector2(center_x, rect.end.y),
		ThemePalette.with_alpha(ThemePalette.INK, 0.46),
		1.1,
		true
	)
	if open_t > 0.04:
		# 开阀时渠心透出一线活水青光；闭阀时只留干涸暗线。
		canvas.draw_line(
			Vector2(center_x, rect.position.y + 3.0),
			Vector2(center_x, rect.end.y - 3.0),
			ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.12 + open_t * 0.20),
			1.4,
			true
		)
	# 主渠岸边的石砌进水口：两片短石唇夹住渠口，避免石渠直接“贴”在水面上。
	var lip_len: float = 5.0
	var local_edge_y: float = canal_edge_y - valve.position.y
	for side in [-1.0, 1.0]:
		var lip_x: float = side * (half + 1.8)
		canvas.draw_rect(
			Rect2(lip_x - 1.5, local_edge_y - direction * lip_len * 0.35, 3.0, lip_len),
			ThemePalette.with_alpha(ThemePalette.WALL_SIDE, 0.92)
		)


func _main_canal_span() -> Vector2:
	## 东西主干渠在城门之间的可供水范围；没有水平城门时退回堡体中线两侧。
	var left: float = INF
	var right: float = -INF
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null:
			continue
		if absf(gate.facing.x) <= absf(gate.facing.y):
			continue
		left = minf(left, gate.position.x)
		right = maxf(right, gate.position.x)
	if left == INF or right <= left:
		return Vector2(network.fort_center.x - 180.0, network.fort_center.x + 180.0)
	return Vector2(left + 2.0, right - 2.0)


func _branch_data(field: WaterNetwork.Field) -> Dictionary:
	## 端点规则：田在阀正上/下方则取阀门中心 x（钳制在田面安全区内），
	## 垂直连到田埂内侧 6px；田在左右则取水平直连。
	var rect: Rect2 = field.rect
	var to_field: Vector2 = field.center() - valve.position
	if to_field.length_squared() < 4.0:
		return {}
	var vertical: bool = absf(to_field.y) >= absf(to_field.x)
	var start := Vector2.ZERO
	var end := Vector2.ZERO
	var channel := Rect2()
	if vertical:
		var x_world: float = clampf(
			valve.position.x,
			rect.position.x + 12.0,
			rect.end.x - 12.0
		)
		var end_y: float
		if to_field.y < 0.0:
			# 田在上方：插进下田埂内侧 6px。
			end_y = rect.end.y - 6.0
		else:
			# 田在下方：插进上田埂内侧 6px。
			end_y = rect.position.y + 6.0
		start = Vector2(x_world - valve.position.x, 0.0)
		end = Vector2(x_world - valve.position.x, end_y - valve.position.y)
		if absf(end.y - start.y) < 6.0:
			return {}
		channel = Rect2(start.x - 4.6, minf(start.y, end.y), 9.2, absf(end.y - start.y))
	else:
		var y_world: float = clampf(
			valve.position.y,
			rect.position.y + 12.0,
			rect.end.y - 12.0
		)
		var end_x: float
		if to_field.x < 0.0:
			end_x = rect.end.x - 6.0
		else:
			end_x = rect.position.x + 6.0
		start = Vector2(0.0, y_world - valve.position.y)
		end = Vector2(end_x - valve.position.x, y_world - valve.position.y)
		if absf(end.x - start.x) < 6.0:
			return {}
		channel = Rect2(minf(start.x, end.x), start.y - 4.6, absf(end.x - start.x), 9.2)
	return {
		"start": start,
		"end": end,
		"vertical": vertical,
		"reverse": (vertical and to_field.y < 0.0) or (not vertical and to_field.x < 0.0),
		"rect": channel,
	}


func _draw_state_frame(canvas: CanvasItem) -> void:
	var open_t: float = clampf(valve.open_anim, 0.0, 1.0)
	var diamond := PackedVector2Array([
		Vector2(0.0, -23.4), Vector2(23.4, 0.0), Vector2(0.0, 23.4), Vector2(-23.4, 0.0),
	])
	diamond.append(diamond[0])
	if open_t > 0.02:
		var cyan := Color("#8FD8E5")
		canvas.draw_polyline(
			diamond,
			ThemePalette.with_alpha(cyan, 0.38 + 0.34 * open_t),
			2.2 + open_t * 0.8,
			true
		)
	else:
		var iron := Color("#3A444C")
		# 闭闸：整体沉为暗铁灰，四角泛朱砂“止”色。
		canvas.draw_colored_polygon(
			PackedVector2Array([
				Vector2(0.0, -22.0), Vector2(22.0, 0.0), Vector2(0.0, 22.0), Vector2(-22.0, 0.0),
			]),
			ThemePalette.with_alpha(Color("#151C22"), 0.24)
		)
		canvas.draw_polyline(diamond, ThemePalette.with_alpha(iron, 0.92), 2.4, true)
		for i in range(4):
			var angle: float = -PI * 0.5 + TAU * float(i) / 4.0
			var corner := Vector2(cos(angle), sin(angle)) * 22.0
			canvas.draw_circle(corner, 2.2, ThemePalette.with_alpha(ThemePalette.CRIMSON_DEEP, 0.72))
			canvas.draw_line(
				corner + Vector2(-2.0, 0.0),
				corner + Vector2(2.0, 0.0),
				ThemePalette.with_alpha(ThemePalette.CRIMSON_LIGHT, 0.64),
				1.0,
				true
			)


func _draw_state_pulse() -> void:
	var open_t: float = clampf(valve.open_anim, 0.0, 1.0)
	if open_t <= 0.6:
		return
	var pulse: float = 0.72 + 0.28 * sin(_time * 3.4)
	var cyan := Color("#8FD8E5")
	var glow := PackedVector2Array([
		Vector2(0.0, -26.0), Vector2(26.0, 0.0), Vector2(0.0, 26.0), Vector2(-26.0, 0.0),
	])
	glow.append(glow[0])
	draw_polyline(glow, ThemePalette.with_alpha(cyan, 0.16 * (open_t - 0.6) * pulse), 1.2, true)


func _draw_base(canvas: CanvasItem) -> void:
	var shadow := PackedVector2Array([
		Vector2(5.0, -21.0), Vector2(30.0, 4.0), Vector2(5.0, 29.0), Vector2(-20.0, 4.0),
	])
	canvas.draw_colored_polygon(shadow, ThemePalette.SHADOW)

	var side := PackedVector2Array([
		Vector2(0.0, -20.0), Vector2(26.0, 6.0), Vector2(0.0, 32.0), Vector2(-26.0, 6.0),
	])
	canvas.draw_colored_polygon(side, ThemePalette.WALL_SIDE)
	side.append(side[0])
	canvas.draw_polyline(side, ThemePalette.INK, 1.6, true)

	var top := PackedVector2Array([
		Vector2(0.0, -26.0), Vector2(26.0, 0.0), Vector2(0.0, 26.0), Vector2(-26.0, 0.0),
	])
	var supply := 0.0
	if network != null:
		supply = network.get_valve_supply(valve.id)
	var top_color := ThemePalette.WALL_TOP
	if valve.is_open:
		top_color = ThemePalette.WALL_TOP.lerp(ThemePalette.WATER_LOW, 0.35)
	canvas.draw_colored_polygon(top, top_color)
	top.append(top[0])
	canvas.draw_polyline(top, ThemePalette.INK, 2.0, true)

	# 阀门内胆：开启时透出活水
	var inner := PackedVector2Array([
		Vector2(0.0, -16.0), Vector2(16.0, 0.0), Vector2(0.0, 16.0), Vector2(-16.0, 0.0),
	])
	var channel_color := ThemePalette.WATER_LOW.darkened(0.4)
	if valve.is_open:
		channel_color = ThemePalette.water_color(supply)
	canvas.draw_colored_polygon(inner, channel_color)
	inner.append(inner[0])
	canvas.draw_polyline(inner, ThemePalette.with_alpha(ThemePalette.INK, 0.7), 1.2, true)

	# 四角铆钉
	for p in [Vector2(0.0, -19.0), Vector2(19.0, 0.0), Vector2(0.0, 19.0), Vector2(-19.0, 0.0)]:
		canvas.draw_circle(p, 1.8, ThemePalette.with_alpha(ThemePalette.PAPER_SHADE, 0.85))


func _draw_wheel() -> void:
	_draw_wheel_static(self)


func _draw_wheel_static(canvas: CanvasItem) -> void:
	var center := Vector2(0.0, 1.0)
	var open_t: float = clampf(valve.open_anim, 0.0, 1.0)
	var radius: float = 9.0 + open_t * 2.0
	canvas.draw_circle(center + Vector2(1.5, 2.0), radius + 2.0, ThemePalette.with_alpha(ThemePalette.INK, 0.22))
	var wheel_color := Color("#343E46").lerp(ThemePalette.WOOD_LIGHT, open_t)
	var spoke_color := Color("#1E262C").lerp(ThemePalette.WOOD_DARK, open_t)
	canvas.draw_circle(center, radius, wheel_color)
	canvas.draw_arc(center, radius, 0.0, TAU, 24, ThemePalette.INK, 1.6, true)
	var spokes := PackedVector2Array()
	for i in range(6):
		var a: float = _wheel_angle + TAU * float(i) / 6.0
		spokes.append(center)
		spokes.append(center + Vector2(cos(a), sin(a)) * (radius - 1.5))
	canvas.draw_multiline(spokes, spoke_color, 1.8, true)
	canvas.draw_circle(center, 2.4, ThemePalette.INK)
	# 中心轴：开闸亮澄青，闭闸暗朱砂。
	canvas.draw_circle(
		center,
		1.5,
		Color("#8FD8E5") if valve.is_open else ThemePalette.with_alpha(ThemePalette.CRIMSON_DEEP, 0.9)
	)


func _has_fire() -> bool:
	if network == null:
		return false
	for field_id in network.get_valve_fields(valve.id):
		var field := network.get_field(field_id)
		if field != null and field.fire > 0.0:
			return true
	return false
