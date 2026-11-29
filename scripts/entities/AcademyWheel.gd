class_name AcademyWheel
extends Node2D
## 中央「十三进士书院 · 活水水车」。
## 水车转速由健康水田数量驱动；底座外环以石青→鎏金显示守望令充能。

const HIT_RADIUS := 62.0

var academy: WaterNetwork.Academy = null
var network: WaterNetwork = null
var hovered: bool = false

var _time: float = 0.0
var _wheel_angle: float = 0.0
var _wheel_speed: float = 0.0
var _font_serif: Font
var _static_texture: ImageTexture = null
var _static_baking: bool = false
var _glow_texture: ImageTexture = null
var _wheel_texture: ImageTexture = null
var _wheel_baking: bool = false
var _wheel_attempted: bool = false
var _wheel_sprite: Sprite2D = null
var _ready_glow: Sprite2D = null
var _seal_art: Node2D = null
var _last_charge_key: int = -99999
var _hover_alpha: float = 0.0
## 主界面预览：只画水枢石沿、桥亭与旋转水轮，不画蓄能环/满能印/悬停卡。
var preview_mode: bool = false


class WheelArt extends Node2D:
	var bake_academy: AcademyWheel = null

	func _draw() -> void:
		if bake_academy != null:
			bake_academy._draw_wheel_static(self, Vector2.ZERO)

	func _exit_tree() -> void:
		if is_instance_valid(bake_academy):
			bake_academy.free()


class StaticArt extends Node2D:
	var academy_view: AcademyWheel = null

	func _draw() -> void:
		if academy_view != null:
			academy_view._draw_basin(self, 50.0)
			academy_view._draw_pavilion(self)
			academy_view._draw_basin_shadow(self)
			if not academy_view.preview_mode:
				academy_view._draw_charge_ring_static(self)


class SealArt extends Node2D:
	## 满能 Space 印必须高于旋转水轮（Sprite z=1），否则会被轮辐切成两半。
	var academy_view: AcademyWheel = null

	func _draw() -> void:
		if academy_view != null and not academy_view.preview_mode:
			academy_view._draw_space_seal_overlay(self)


func setup(p_academy: WaterNetwork.Academy, p_network: WaterNetwork) -> void:
	academy = p_academy
	network = p_network
	position = academy.position
	name = "AcademyWheel"
	z_index = 18
	_font_serif = ThemePalette.serif_font()
	_build_glow_texture()
	_ready_glow = Sprite2D.new()
	_ready_glow.name = "ReadyGlow"
	_ready_glow.texture = _glow_texture
	_ready_glow.centered = true
	_ready_glow.scale = Vector2(164.0 / 64.0, 164.0 / 64.0)
	_ready_glow.z_index = -1
	_ready_glow.modulate = Color(1.0, 1.0, 1.0, 0.0)
	add_child(_ready_glow)
	_wheel_sprite = Sprite2D.new()
	_wheel_sprite.name = "WheelSprite"
	_wheel_sprite.centered = true
	_wheel_sprite.position = Vector2(13.0, 8.0)
	_wheel_sprite.z_index = 1
	_wheel_sprite.visible = false
	add_child(_wheel_sprite)
	_seal_art = SealArt.new()
	_seal_art.name = "SealArt"
	_seal_art.z_index = 2
	(_seal_art as SealArt).academy_view = self
	add_child(_seal_art)
	call_deferred("_start_static_bake")
	call_deferred("_start_wheel_bake")
	queue_redraw()


func set_preview_mode(value: bool) -> void:
	preview_mode = value
	if _ready_glow != null:
		_ready_glow.visible = false
	if _seal_art != null:
		_seal_art.queue_redraw()
	queue_redraw()


func _start_wheel_bake() -> void:
	if _wheel_baking or _wheel_texture != null or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	_wheel_baking = true
	_wheel_attempted = true
	var fake_academy := WaterNetwork.Academy.new()
	fake_academy.id = academy.id
	fake_academy.position = academy.position
	fake_academy.charge = 0.0
	fake_academy.enabled = true
	var baker := AcademyWheel.new()
	baker.academy = fake_academy
	baker.network = network
	baker._wheel_angle = 0.0
	var viewport := SubViewport.new()
	viewport.name = "AcademyWheelViewport"
	viewport.size = Vector2i(96, 96)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := WheelArt.new()
	art.name = "WheelArt"
	art.bake_academy = baker
	art.position = Vector2(48.0, 48.0)
	viewport.add_child(art)
	RenderingServer.frame_post_draw.connect(
		_on_wheel_bake_done.bind(viewport),
		CONNECT_ONE_SHOT
	)


func _on_wheel_bake_done(viewport: SubViewport) -> void:
	_wheel_baking = false
	if not is_instance_valid(viewport):
		return
	var image := viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		_wheel_texture = ImageTexture.create_from_image(image)
	viewport.queue_free()
	if _wheel_sprite != null and _wheel_texture != null:
		_wheel_sprite.texture = _wheel_texture
		_wheel_sprite.visible = true
	queue_redraw()


func _process(delta: float) -> void:
	if academy == null:
		return
	_time += delta
	var avg_pressure: float = 0.0
	if network != null:
		avg_pressure = network.get_average_pressure()
	var healthy: int = network.get_healthy_field_count() if network != null else 0
	# 健康水田越多，水车转得越快；全田旱涝时明显迟滞。
	var target_speed: float = 0.28 + float(healthy) * 0.95 + avg_pressure / 100.0 * 0.55
	_wheel_speed = lerpf(_wheel_speed, target_speed, minf(1.0, delta * 2.2))
	_wheel_angle += delta * _wheel_speed
	# 水轮由预烘 Sprite 旋转变换驱动；底座与蓄能环只在数值变化时重绘。
	if _wheel_sprite != null:
		_wheel_sprite.rotation = _wheel_angle
	var ready: bool = academy.charge >= 100.0
	if _ready_glow != null:
		var glow_target: float = 0.0
		if ready and not preview_mode:
			glow_target = 0.24 + 0.08 * sin(_time * 5.0)
		var glow_alpha: float = lerpf(_ready_glow.modulate.a, glow_target, minf(1.0, delta * 4.0))
		_ready_glow.modulate = Color(1.0, 1.0, 1.0, glow_alpha)
		_ready_glow.visible = glow_alpha > 0.005
	var charge_key: int = int(academy.charge * 2.0) * 2 + (1 if ready else 0)
	var needs_redraw := charge_key != _last_charge_key
	if charge_key != _last_charge_key:
		_last_charge_key = charge_key
	var hover_target := 1.0 if hovered else 0.0
	if absf(_hover_alpha - hover_target) > 0.001:
		_hover_alpha = move_toward(_hover_alpha, hover_target, delta * 7.0)
		needs_redraw = true
	# 满能 Space 印与悬停卡都带呼吸/淡入动画，只有此时才逐帧重绘。
	if ready or _hover_alpha > 0.001 or _show_space_watermark():
		needs_redraw = true
	if needs_redraw:
		queue_redraw()
		if _seal_art != null:
			_seal_art.queue_redraw()


func set_hovered(value: bool) -> void:
	if hovered == value:
		return
	hovered = value
	if academy != null:
		academy.hovered = value
	queue_redraw()


func get_hit_radius() -> float:
	return HIT_RADIUS


func _start_static_bake() -> void:
	if _static_texture != null or _static_baking or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		return
	_static_baking = true
	var viewport := SubViewport.new()
	viewport.name = "AcademyBakeViewport"
	# 2× 烘焙：水枢石沿、桥亭与蓄能环底槽在世界空间随镜头缩放时保持笔画锐度。
	viewport.size = Vector2i(320, 320)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.disable_3d = true
	add_child(viewport)
	var art := StaticArt.new()
	art.name = "StaticArt"
	art.academy_view = self
	art.position = Vector2(160.0, 160.0)
	art.scale = Vector2(2.0, 2.0)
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


func _draw() -> void:
	if academy == null:
		return
	var avg_pressure: float = 0.0
	if network != null:
		avg_pressure = network.get_average_pressure()
	var ready := academy.charge >= 100.0

	if _static_texture != null:
		draw_texture_rect(_static_texture, Rect2(-80.0, -80.0, 160.0, 160.0), false)
	else:
		_draw_basin(self, avg_pressure)
		_draw_pavilion(self)
	# 水轮投影与蓄能环底槽已烘进静态贴图。
	if not preview_mode:
		_draw_charge_ring(ready)
	if _wheel_sprite == null or not _wheel_sprite.visible:
		_draw_wheel()

	# 平时不挂任何常驻文字/书印；悬停时只保留唯一一张信息卡。
	# 满能 Space 印由 z=2 的 SealArt 子节点绘制，确保盖在旋转水轮之上。
	if not preview_mode and _hover_alpha > 0.01:
		_draw_hover_card(_hover_alpha, ready)


func _show_space_watermark() -> bool:
	## 与 NightWorldLabels 的键位提示三态保持一致：第 1 关常显，2 关起悬停。
	var mode := str(GameState.settings.get("key_hint_mode", "auto"))
	if mode == "always":
		return true
	if mode == "hover":
		return false
	return network != null and String(network.level_id) == "level_01"


func _draw_space_seal_overlay(canvas: CanvasItem) -> void:
	if academy == null or _hover_alpha > 0.02:
		return
	if academy.charge >= 100.0:
		_draw_space_seal(canvas, 1.0, true)
	elif _show_space_watermark():
		_draw_space_seal(canvas, 0.14, false)


func _draw_space_seal(canvas: CanvasItem, alpha: float, ready: bool) -> void:
	var pulse: float = 0.92 + 0.08 * sin(_time * 3.4) if ready else 1.0
	var size := Vector2(40.0, 15.0) * pulse
	var center := Vector2(13.0, 8.0)
	var rect := Rect2(center - size * 0.5, size)
	var final_alpha: float = alpha * (0.78 + 0.18 * (0.5 + 0.5 * sin(_time * 3.4))) if ready else alpha
	var fill := ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.88 * final_alpha)
	var border := ThemePalette.with_alpha(ThemePalette.AMBER, final_alpha)
	var text_color := ThemePalette.with_alpha(ThemePalette.INK, final_alpha)
	if ready:
		# 满能时给印面一层很轻的金色暖场，不额外弹出节点。
		canvas.draw_circle(center, 24.0, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.10 * final_alpha))
	DrawKit.fill(canvas, rect, fill, 3.0, border, 1.0)
	DrawKit.label_center(canvas, ThemePalette.mono_font(), rect.get_center(), "Space", 8, text_color, rect.size.x - 4.0)


func _draw_hover_card(alpha: float, ready: bool) -> void:
	var ratio: int = 100 if ready else int(clampf(academy.charge, 0.0, 99.0))
	var text := "[Space] 十三进士书院 · 守望令就绪" if ready else "[Space] 十三进士书院 · 守望令 %d%%" % ratio
	var font := _font_serif
	var font_size := 11
	var padding := Vector2(14.0, 7.0)
	var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	var size := Vector2(text_size.x + padding.x * 2.0, 26.0)
	# 唯一卡片固定悬在书院下方；不与键帽、名牌、蓄能条叠成多层。
	var rect := Rect2(Vector2(13.0, 78.0) - Vector2(size.x * 0.5, 0.0), size)
	var night: bool = network != null and network.theme_mode == &"lantern_night"
	var fill := ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.96 * alpha)
	var border := ThemePalette.with_alpha(ThemePalette.INK, 0.62 * alpha)
	var text_color := ThemePalette.with_alpha(ThemePalette.INK, alpha)
	if night:
		fill = ThemePalette.with_alpha(Color("#0A1420"), 0.94 * alpha)
		border = ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.66 * alpha)
		text_color = ThemePalette.with_alpha(Color("#F2EAD8"), alpha)
	if ready:
		border = ThemePalette.with_alpha(ThemePalette.AMBER, alpha)
	DrawKit.fill(self, Rect2(rect.position + Vector2(2.0, 3.0), rect.size), ThemePalette.with_alpha(ThemePalette.SHADOW_SOFT, 0.7 * alpha), 5.0)
	DrawKit.fill(self, rect, fill, 5.0, border, 1.2)
	DrawKit.label_center(self, font, rect.get_center(), text, font_size, text_color, rect.size.x - 12.0)


func _build_glow_texture() -> void:
	if _glow_texture != null:
		return
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var uv := Vector2((float(x) + 0.5) / 64.0 * 2.0 - 1.0, (float(y) + 0.5) / 64.0 * 2.0 - 1.0)
			var distance := clampf(uv.length(), 0.0, 1.0)
			var alpha := pow(1.0 - distance, 1.6)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_glow_texture = ImageTexture.create_from_image(image)


func _draw_basin(canvas: CanvasItem, avg_pressure: float) -> void:
	canvas.draw_circle(Vector2(6.0, 9.0), 53.0, ThemePalette.SHADOW)
	canvas.draw_circle(Vector2(0.0, 5.0), 52.0, ThemePalette.WALL_SIDE)
	canvas.draw_circle(Vector2.ZERO, 52.0, ThemePalette.WALL_TOP)
	canvas.draw_arc(Vector2.ZERO, 52.0, 0.0, TAU, 48, ThemePalette.INK, 2.0, true)

	var water_color := ThemePalette.water_color(avg_pressure)
	canvas.draw_circle(Vector2.ZERO, 45.0, water_color)
	canvas.draw_circle(Vector2.ZERO, 45.0, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, 0.06))
	canvas.draw_arc(Vector2.ZERO, 45.0, 0.0, TAU, 48, ThemePalette.with_alpha(ThemePalette.INK, 0.62), 1.6, true)

	# 石砌水枢边缘刻度（合并为一次 draw_multiline）
	var ticks := PackedVector2Array()
	for i in range(16):
		var a: float = TAU * float(i) / 16.0
		ticks.append(Vector2(cos(a), sin(a)) * 46.0)
		ticks.append(Vector2(cos(a), sin(a)) * 51.0)
	canvas.draw_multiline(ticks, ThemePalette.with_alpha(ThemePalette.INK, 0.32), 1.2, false)

	# 水面涟漪
	for i in range(2):
		var phase: float = fposmod(_time * 0.4 + float(i) * 0.5, 1.0)
		var radius: float = 8.0 + phase * 34.0
		var alpha: float = (1.0 - phase) * 0.16
		canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, ThemePalette.with_alpha(ThemePalette.WATER_FOAM, alpha), 1.2, true)


func _draw_basin_shadow(canvas: CanvasItem) -> void:
	canvas.draw_circle(Vector2(15.0, 11.0), 30.5, ThemePalette.with_alpha(ThemePalette.INK, 0.2))


func _draw_charge_ring_static(canvas: CanvasItem) -> void:
	var radius := 59.0
	canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 56, ThemePalette.with_alpha(ThemePalette.INK, 0.22), 4.2, true)
	var ring_ticks := PackedVector2Array()
	for i in range(4):
		var angle: float = -PI * 0.5 + TAU * float(i) / 4.0
		ring_ticks.append(Vector2(cos(angle), sin(angle)) * (radius - 3.0))
		ring_ticks.append(Vector2(cos(angle), sin(angle)) * (radius + 3.0))
	canvas.draw_multiline(ring_ticks, ThemePalette.with_alpha(ThemePalette.INK, 0.34), 1.0, false)


func _draw_charge_ring(ready: bool) -> void:
	var radius := 59.0
	var ratio: float = clampf(academy.charge / 100.0, 0.0, 1.0)
	var color := ThemePalette.WATER_LOW.lerp(ThemePalette.AMBER, ratio)
	if ready:
		color = ThemePalette.AMBER_LIGHT
	draw_arc(
		Vector2.ZERO,
		radius,
		-PI * 0.5,
		-PI * 0.5 + TAU * ratio,
		56,
		color,
		4.2,
		true
	)
	# 石青刻度已烘进静态底图。
	if ratio > 0.01:
		var head_angle: float = -PI * 0.5 + TAU * ratio
		draw_circle(Vector2(cos(head_angle), sin(head_angle)) * radius, 2.4, color)
	if ready:
		draw_arc(Vector2.ZERO, radius + 3.0, 0.0, TAU, 56, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.4), 1.2, true)


func _draw_pavilion(canvas: CanvasItem) -> void:
	var base := Rect2(-31.0, -35.0, 24.0, 20.0)
	DrawKit.slab(canvas, base, ThemePalette.PAPER_SHADE, ThemePalette.WALL_SIDE, ThemePalette.INK, 4.0, 2.0, Vector2(3.0, 4.0))

	var posts := PackedVector2Array()
	for x in [-9.0, 9.0]:
		posts.append(Vector2(-19.0 + x, -17.0))
		posts.append(Vector2(-19.0 + x, -29.0))
	canvas.draw_multiline(posts, ThemePalette.WOOD_DARK, 2.0, false)

	var roof_center := Vector2(-19.0, -32.0)
	var roof := PackedVector2Array([
		roof_center + Vector2(-18.0, 3.0),
		roof_center + Vector2(-10.0, -7.0),
		roof_center + Vector2(0.0, -11.0),
		roof_center + Vector2(10.0, -7.0),
		roof_center + Vector2(18.0, 3.0),
		roof_center + Vector2(7.0, 1.0),
		roof_center + Vector2(0.0, 2.5),
		roof_center + Vector2(-7.0, 1.0),
	])
	canvas.draw_colored_polygon(roof, ThemePalette.WALL_SIDE)
	roof.append(roof[0])
	canvas.draw_polyline(roof, ThemePalette.INK, 1.8, true)
	var roof_lines := PackedVector2Array()
	for i in range(1, 4):
		var t: float = float(i) / 4.0
		roof_lines.append(roof_center + Vector2(-16.0 * t, 2.0))
		roof_lines.append(roof_center + Vector2(16.0 * t, 2.0))
	canvas.draw_multiline(roof_lines, ThemePalette.with_alpha(ThemePalette.WALL_RIM, 0.4), 1.0, false)
	canvas.draw_circle(roof_center + Vector2(0.0, -8.0), 1.8, ThemePalette.AMBER_LIGHT)

	# 檐下暖灯
	var lamp_alpha: float = 0.55 + 0.2 * sin(_time * 3.6)
	canvas.draw_circle(Vector2(-19.0, -18.0), 5.5, ThemePalette.with_alpha(ThemePalette.AMBER, lamp_alpha * 0.35))
	canvas.draw_circle(Vector2(-19.0, -18.0), 2.2, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, lamp_alpha))


func _draw_wheel() -> void:
	_draw_wheel_static(self, Vector2(13.0, 8.0))


func _draw_wheel_static(canvas: CanvasItem, center: Vector2) -> void:
	var radius := 29.0
	var rim_color := ThemePalette.WOOD
	if academy.charge >= 100.0:
		rim_color = ThemePalette.WOOD_LIGHT
	var spokes := PackedVector2Array()
	var paddles := PackedVector2Array()
	for i in range(8):
		var a: float = _wheel_angle + TAU * float(i) / 8.0
		var spoke_end := center + Vector2(cos(a), sin(a)) * radius
		spokes.append(center)
		spokes.append(spoke_end)
		var paddle_dir := Vector2(-sin(a), cos(a))
		paddles.append(spoke_end - paddle_dir * 4.0)
		paddles.append(spoke_end + paddle_dir * 4.0)
	canvas.draw_multiline(spokes, ThemePalette.WOOD_DARK, 2.2, true)
	canvas.draw_multiline(paddles, rim_color, 2.4, false)

	canvas.draw_arc(center, radius, 0.0, TAU, 40, ThemePalette.WOOD_DARK, 2.0, true)
	canvas.draw_circle(center, 5.0, ThemePalette.WOOD_LIGHT)
	canvas.draw_arc(center, 5.0, 0.0, TAU, 18, ThemePalette.INK, 1.4, true)
	canvas.draw_circle(center, 1.8, ThemePalette.INK)
