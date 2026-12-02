class_name BattleFX
extends Node2D
## 战斗表现层：
## 士气光球、水波涟漪、漂浮字、稻田印章与 CPUParticles2D 迸溅粒子。
## 粒子纹理在运行时程序化生成，不依赖外部贴图。

class Orb:
	var start: Vector2 = Vector2.ZERO
	var end: Vector2 = Vector2.ZERO
	var elapsed: float = 0.0
	var duration: float = 0.78
	var arc_height: float = 70.0
	var good: bool = true
	var amount: float = 5.0


class Ripple:
	var position: Vector2 = Vector2.ZERO
	var elapsed: float = 0.0
	var duration: float = 0.72
	var max_radius: float = 80.0
	var color: Color = Color.WHITE
	var line_width: float = 2.2


class FloatingText:
	var position: Vector2 = Vector2.ZERO
	var text: String = ""
	var color: Color = Color.WHITE
	var font_size: int = 13
	var elapsed: float = 0.0
	var duration: float = 1.15


class Stamp:
	var position: Vector2 = Vector2.ZERO
	var text: String = ""
	var foreground: Color = Color.WHITE
	var elapsed: float = 0.0
	var duration: float = 1.45


class ChargeOrb:
	var points: PackedVector2Array = PackedVector2Array()
	var elapsed: float = 0.0
	var duration: float = 0.62
	var color: Color = Color.WHITE
	var size: float = 3.4


class ScoutStreak:
	## 望楼窥望第一段：稻田→望楼的一缕细粒子流光，0.25 秒抵达。
	var start: Vector2 = Vector2.ZERO
	var end: Vector2 = Vector2.ZERO
	var elapsed: float = 0.0
	var duration: float = 0.25
	var passed: bool = true


var _orbs: Array[Orb] = []
var _ripples: Array[Ripple] = []
var _texts: Array[FloatingText] = []
var _stamps: Array[Stamp] = []
var _charge_orbs: Array[ChargeOrb] = []
var _scout_streaks: Array[ScoutStreak] = []

var _paused: bool = false
var _time: float = 0.0
var _font_sans: Font
var _font_serif: Font
var _particle_texture: ImageTexture = null
var _vfx_root: Node2D = null


func _ready() -> void:
	z_index = 60
	# 战场粒子统一挂在这个世界空间容器下，绝不进 HUD CanvasLayer。
	_vfx_root = Node2D.new()
	_vfx_root.name = "WorldVFX"
	_vfx_root.z_index = 0
	# 运行时新增的粒子必须退出物理插值，避免首帧用 (0,0) 重置换算。
	_vfx_root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_vfx_root)
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	_build_particle_texture()


func _process(delta: float) -> void:
	if _paused:
		return
	_time += delta
	_update_effects(delta)
	queue_redraw()


func set_paused(value: bool) -> void:
	_paused = value


func spawn_morale_orb(start: Vector2, end: Vector2, good: bool, amount: float) -> void:
	var orb := Orb.new()
	orb.start = start
	orb.end = end
	orb.good = good
	orb.amount = amount
	orb.duration = 0.78
	orb.arc_height = 72.0
	_orbs.append(orb)


func spawn_scout_streak(start: Vector2, end: Vector2, passed: bool) -> void:
	## 轻盈细粒子：绿区稻浪为青白水光，旱涝露怯为暖褐枯烟。
	var streak := ScoutStreak.new()
	streak.start = start
	streak.end = end
	streak.passed = passed
	streak.duration = 0.25
	_scout_streaks.append(streak)


func spawn_dry_smoke(position: Vector2) -> void:
	_emit_cpu_particles(
		position,
		Color("#9A774F"),
		10,
		0.8,
		18.0,
		62.0,
		-38.0,
		2.6,
		5.4,
		70.0
	)


func spawn_ripple(
	position: Vector2,
	color: Color,
	max_radius: float = 80.0,
	duration: float = 0.72,
	line_width: float = 2.2
) -> void:
	var ripple := Ripple.new()
	ripple.position = position
	ripple.color = color
	ripple.max_radius = max_radius
	ripple.duration = duration
	ripple.line_width = line_width
	_ripples.append(ripple)


func spawn_text(position: Vector2, text: String, color: Color, font_size: int = 13) -> void:
	var label := FloatingText.new()
	label.position = position
	label.text = text
	label.color = color
	label.font_size = font_size
	_texts.append(label)


func spawn_stamp(position: Vector2, text: String, good: bool) -> void:
	var stamp := Stamp.new()
	stamp.position = position
	stamp.text = text
	stamp.foreground = ThemePalette.RIPE if good else ThemePalette.CRIMSON
	_stamps.append(stamp)


func spawn_burst(
	position: Vector2,
	color: Color,
	count: int = 12,
	speed: float = 140.0,
	size: float = 3.0
) -> void:
	_emit_cpu_particles(
		position, color, count, 0.45,
		speed * 0.3, speed, 260.0,
		size * 0.55, size * 1.15, 180.0
	)


func spawn_water_splash(position: Vector2, fury: bool = false) -> void:
	_emit_cpu_particles(
		position,
		ThemePalette.WATER_FOAM,
		30 if fury else 18,
		0.58,
		60.0,
		280.0 if fury else 210.0,
		300.0,
		2.0,
		4.2 if fury else 3.4,
		120.0
	)


func spawn_wood_chips(position: Vector2) -> void:
	_emit_cpu_particles(
		position,
		ThemePalette.WOOD_LIGHT,
		12,
		0.52,
		90.0,
		230.0,
		420.0,
		2.0,
		4.0,
		160.0
	)


func spawn_steam(position: Vector2) -> void:
	_emit_cpu_particles(
		position,
		ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.72),
		16,
		0.95,
		24.0,
		85.0,
		-45.0,
		3.5,
		7.5,
		80.0
	)


func spawn_sparks(position: Vector2, color: Color = ThemePalette.AMBER_LIGHT) -> void:
	_emit_cpu_particles(
		position,
		color,
		12,
		0.4,
		110.0,
		250.0,
		300.0,
		1.2,
		2.6,
		180.0
	)


func spawn_emerald_motes(position: Vector2) -> void:
	_emit_cpu_particles(
		position,
		ThemePalette.JADE_LIGHT,
		18,
		0.9,
		45.0,
		150.0,
		-20.0,
		1.6,
		3.4,
		150.0
	)
	_emit_cpu_particles(
		position,
		ThemePalette.AMBER_LIGHT,
		8,
		0.8,
		30.0,
		100.0,
		-15.0,
		1.4,
		2.8,
		120.0
	)


func spawn_gold_motes(position: Vector2) -> void:
	_emit_cpu_particles(
		position,
		ThemePalette.AMBER_LIGHT,
		24,
		1.2,
		50.0,
		180.0,
		-25.0,
		1.8,
		3.8,
		180.0
	)


func spawn_charge_orb(
	points: PackedVector2Array,
	color: Color,
	duration: float = 0.62,
	size: float = 3.4
) -> void:
	if points.size() < 2:
		return
	var orb := ChargeOrb.new()
	orb.points = points
	orb.color = color
	orb.duration = maxf(0.18, duration)
	orb.size = size
	_charge_orbs.append(orb)


func _build_particle_texture() -> void:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y in range(8):
		for x in range(8):
			var distance: float = Vector2(float(x) - 3.5, float(y) - 3.5).length() / 4.0
			var alpha: float = clampf(1.0 - distance, 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha * alpha))
	_particle_texture = ImageTexture.create_from_image(image)


func _emit_cpu_particles(
	position: Vector2,
	color: Color,
	count: int,
	lifetime: float,
	velocity_min: float,
	velocity_max: float,
	gravity_y: float,
	scale_min: float,
	scale_max: float,
	spread: float
) -> void:
	var particles := CPUParticles2D.new()
	particles.one_shot = true
	particles.emitting = false
	particles.amount = maxi(1, count)
	particles.lifetime = maxf(0.05, lifetime)
	particles.explosiveness = 1.0
	particles.randomness = 0.45
	particles.local_coords = true
	# 运行时挂载的粒子必须退出物理插值：否则首帧会用 (0,0) 的重置变换采样，
	# 一次性爆发全部落在屏幕左上角。位置在 add_child 之后显式写入。
	particles.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	particles.texture = _particle_texture
	particles.direction = Vector2.UP
	particles.spread = spread
	particles.gravity = Vector2(0.0, gravity_y)
	particles.initial_velocity_min = maxf(0.0, velocity_min)
	particles.initial_velocity_max = maxf(velocity_min, velocity_max)
	particles.scale_amount_min = scale_min
	particles.scale_amount_max = maxf(scale_min, scale_max)
	particles.color = color
	particles.damping_min = 8.0
	particles.damping_max = 28.0
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
	gradient.colors = PackedColorArray([
		color,
		ThemePalette.with_alpha(color, 0.65),
		ThemePalette.with_alpha(color, 0.0),
	])
	particles.color_ramp = gradient
	particles.z_index = 0
	# 先入世界容器，再显式写 global_position；父节点始终是 GamePlay 下的
	# 世界空间 Node2D，不会把 CanvasLayer 的屏幕坐标混进来。
	var vfx_parent: Node = _vfx_root if _vfx_root != null else self
	vfx_parent.add_child(particles)
	particles.global_position = position
	particles.reset_physics_interpolation()
	particles.emitting = true
	var cleanup := Timer.new()
	cleanup.one_shot = true
	cleanup.wait_time = particles.lifetime + 0.6
	cleanup.autostart = true
	particles.add_child(cleanup)
	cleanup.timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)


func clear_all() -> void:
	_orbs.clear()
	_ripples.clear()
	_texts.clear()
	_stamps.clear()
	_charge_orbs.clear()
	_scout_streaks.clear()
	queue_redraw()


func _update_effects(delta: float) -> void:
	for i in range(_orbs.size() - 1, -1, -1):
		var orb: Orb = _orbs[i]
		orb.elapsed += delta
		if orb.elapsed >= orb.duration:
			var color := ThemePalette.AMBER_LIGHT if orb.good else ThemePalette.CRIMSON_LIGHT
			spawn_ripple(orb.end, color, 72.0, 0.64, 2.6)
			var prefix := "-" if orb.good else "+"
			spawn_text(orb.end + Vector2(0.0, -34.0), "士气 %s%d%%" % [prefix, int(round(orb.amount))], color, 13)
			_orbs.remove_at(i)

	for i in range(_ripples.size() - 1, -1, -1):
		var ripple: Ripple = _ripples[i]
		ripple.elapsed += delta
		if ripple.elapsed >= ripple.duration:
			_ripples.remove_at(i)

	for i in range(_texts.size() - 1, -1, -1):
		var text: FloatingText = _texts[i]
		text.elapsed += delta
		if text.elapsed >= text.duration:
			_texts.remove_at(i)

	for i in range(_stamps.size() - 1, -1, -1):
		var stamp: Stamp = _stamps[i]
		stamp.elapsed += delta
		if stamp.elapsed >= stamp.duration:
			_stamps.remove_at(i)

	for i in range(_charge_orbs.size() - 1, -1, -1):
		var charge_orb: ChargeOrb = _charge_orbs[i]
		charge_orb.elapsed += delta
		if charge_orb.elapsed >= charge_orb.duration:
			var end_point: Vector2 = charge_orb.points[charge_orb.points.size() - 1]
			spawn_ripple(end_point, charge_orb.color, 24.0, 0.34, 1.2)
			_charge_orbs.remove_at(i)

	for i in range(_scout_streaks.size() - 1, -1, -1):
		var streak: ScoutStreak = _scout_streaks[i]
		streak.elapsed += delta
		if streak.elapsed >= streak.duration:
			_scout_streaks.remove_at(i)


func _draw() -> void:
	for ripple in _ripples:
		var t: float = clampf(ripple.elapsed / maxf(0.01, ripple.duration), 0.0, 1.0)
		var eased: float = 1.0 - pow(1.0 - t, 2.2)
		var radius: float = 8.0 + (ripple.max_radius - 8.0) * eased
		var alpha: float = (1.0 - t) * ripple.color.a
		draw_arc(ripple.position, radius, 0.0, TAU, 32, Color(ripple.color.r, ripple.color.g, ripple.color.b, alpha), ripple.line_width, true)

	for stamp in _stamps:
		_draw_stamp(stamp)

	for orb in _orbs:
		_draw_orb(orb)

	for charge_orb in _charge_orbs:
		_draw_charge_orb(charge_orb)

	for streak in _scout_streaks:
		_draw_scout_streak(streak)

	for text in _texts:
		_draw_text(text)


func _draw_charge_orb(orb: ChargeOrb) -> void:
	var t: float = clampf(orb.elapsed / maxf(0.01, orb.duration), 0.0, 1.0)
	var pos: Vector2 = DrawKit.sample_polyline(orb.points, t)
	for i in range(1, 4):
		var trail_t: float = maxf(0.0, t - float(i) * 0.05)
		var trail_pos: Vector2 = DrawKit.sample_polyline(orb.points, trail_t)
		draw_circle(
			trail_pos,
			orb.size * (1.0 - float(i) * 0.2),
			ThemePalette.with_alpha(orb.color, 0.28 - float(i) * 0.07)
		)
	DrawKit.glow_circle(self, pos, orb.size * 5.2, ThemePalette.with_alpha(orb.color, 0.3), 4)
	draw_circle(pos, orb.size * 1.9, ThemePalette.with_alpha(orb.color, 0.5))
	draw_circle(pos, orb.size, orb.color)
	draw_circle(pos, maxf(1.0, orb.size * 0.42), ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.9))


func _draw_scout_streak(streak: ScoutStreak) -> void:
	var t: float = clampf(streak.elapsed / maxf(0.01, streak.duration), 0.0, 1.0)
	var color: Color = Color("#8FD8E5") if streak.passed else Color("#C08A52")
	var pos: Vector2 = _scout_point(streak, t)
	for i in range(1, 5):
		var trail_t: float = maxf(0.0, t - float(i) * 0.055)
		var trail_pos: Vector2 = _scout_point(streak, trail_t)
		draw_circle(
			trail_pos,
			maxf(0.8, 2.6 - float(i) * 0.42),
			ThemePalette.with_alpha(color, 0.34 - float(i) * 0.06)
		)
	DrawKit.glow_circle(self, pos, 16.0, ThemePalette.with_alpha(color, 0.24), 4)
	draw_circle(pos, 5.0, ThemePalette.with_alpha(color, 0.52))
	draw_circle(pos, 2.2, color)
	draw_circle(pos, 0.9, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.92))


func _scout_point(streak: ScoutStreak, t: float) -> Vector2:
	return streak.start.lerp(streak.end, t) + Vector2(0.0, -sin(t * PI) * 28.0)


func _draw_orb(orb: Orb) -> void:
	var t: float = clampf(orb.elapsed / maxf(0.01, orb.duration), 0.0, 1.0)
	var pos: Vector2 = orb.start.lerp(orb.end, t) + Vector2(0.0, -sin(t * PI) * orb.arc_height)
	var color := ThemePalette.AMBER_LIGHT if orb.good else ThemePalette.CRIMSON_LIGHT
	for i in range(1, 4):
		var trail_t: float = maxf(0.0, t - float(i) * 0.045)
		var trail_pos: Vector2 = orb.start.lerp(orb.end, trail_t) + Vector2(0.0, -sin(trail_t * PI) * orb.arc_height)
		draw_circle(trail_pos, 4.0 - float(i) * 0.8, ThemePalette.with_alpha(color, 0.3 - float(i) * 0.07))
	draw_circle(pos, 12.0, ThemePalette.with_alpha(color, 0.18))
	draw_circle(pos, 6.0, ThemePalette.with_alpha(color, 0.55))
	draw_circle(pos, 3.2, color)
	draw_circle(pos, 1.4, ThemePalette.PAPER_LIGHT)


func _draw_stamp(stamp: Stamp) -> void:
	var t: float = clampf(stamp.elapsed / maxf(0.01, stamp.duration), 0.0, 1.0)
	var alpha: float = 1.0 if t < 0.65 else 1.0 - (t - 0.65) / 0.35
	if t < 0.14:
		alpha = t / 0.14
	var rect := Rect2(stamp.position.x - 54.0, stamp.position.y - 14.0, 108.0, 28.0)
	DrawKit.fill(self, Rect2(rect.position + Vector2(2.0, 3.0), rect.size), ThemePalette.with_alpha(ThemePalette.INK, 0.2 * alpha), 4.0)
	DrawKit.fill(
		self,
		rect,
		ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.94 * alpha),
		4.0,
		ThemePalette.with_alpha(stamp.foreground, 0.9 * alpha),
		1.6
	)
	DrawKit.label_center(
		self,
		_font_serif,
		rect.get_center(),
		stamp.text,
		13,
		ThemePalette.with_alpha(stamp.foreground, alpha),
		100.0
	)


func _draw_text(text: FloatingText) -> void:
	var t: float = clampf(text.elapsed / maxf(0.01, text.duration), 0.0, 1.0)
	var alpha: float = 1.0 - t
	var pos := text.position + Vector2(0.0, -36.0 * t)
	DrawKit.label_center(
		self,
		_font_serif,
		pos,
		text.text,
		text.font_size,
		ThemePalette.with_alpha(text.color, alpha),
		280.0,
		ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, alpha * 0.8),
		3
	)
