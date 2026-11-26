class_name BattleFX
extends Node2D
## 阶段 2 的轻量战斗表现层：
## 士气光球、水波涟漪、漂浮字、稻田印章与简易迸溅粒子。
## 阶段 3 将用 CPUParticles2D 与 Shader 进一步替换/增强。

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


class Spark:
	var position: Vector2 = Vector2.ZERO
	var velocity: Vector2 = Vector2.ZERO
	var color: Color = Color.WHITE
	var radius: float = 2.0
	var elapsed: float = 0.0
	var duration: float = 0.45


var _orbs: Array[Orb] = []
var _ripples: Array[Ripple] = []
var _texts: Array[FloatingText] = []
var _stamps: Array[Stamp] = []
var _sparks: Array[Spark] = []

var _paused: bool = false
var _time: float = 0.0
var _font_sans: Font
var _font_serif: Font


func _ready() -> void:
	z_index = 60
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()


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
	for i in range(count):
		var angle: float = randf_range(0.0, TAU)
		var magnitude: float = randf_range(speed * 0.25, speed)
		var spark := Spark.new()
		spark.position = position
		spark.velocity = Vector2(cos(angle), sin(angle)) * magnitude
		spark.color = color
		spark.radius = randf_range(size * 0.5, size)
		spark.duration = randf_range(0.3, 0.6)
		_sparks.append(spark)


func clear_all() -> void:
	_orbs.clear()
	_ripples.clear()
	_texts.clear()
	_stamps.clear()
	_sparks.clear()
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

	for i in range(_sparks.size() - 1, -1, -1):
		var spark: Spark = _sparks[i]
		spark.elapsed += delta
		spark.position += spark.velocity * delta
		spark.velocity *= pow(0.12, delta)
		if spark.elapsed >= spark.duration:
			_sparks.remove_at(i)


func _draw() -> void:
	for ripple in _ripples:
		var t: float = clampf(ripple.elapsed / maxf(0.01, ripple.duration), 0.0, 1.0)
		var eased: float = 1.0 - pow(1.0 - t, 2.2)
		var radius: float = 8.0 + (ripple.max_radius - 8.0) * eased
		var alpha: float = (1.0 - t) * ripple.color.a
		draw_arc(ripple.position, radius, 0.0, TAU, 32, Color(ripple.color.r, ripple.color.g, ripple.color.b, alpha), ripple.line_width, true)

	for spark in _sparks:
		var t: float = clampf(spark.elapsed / maxf(0.01, spark.duration), 0.0, 1.0)
		draw_circle(spark.position, spark.radius * (1.0 - t * 0.6), ThemePalette.with_alpha(spark.color, 1.0 - t))

	for stamp in _stamps:
		_draw_stamp(stamp)

	for orb in _orbs:
		_draw_orb(orb)

	for text in _texts:
		_draw_text(text)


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
