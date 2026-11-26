class_name WatchtowerScout
extends Node2D
## 敌酋望楼：定时号角预警、琥珀红光束扫田、逐田检定。
## 士气增减与突袭生成以信号交给 GamePlay，避免表现层直接改全局状态。

signal warning_started
signal sweep_started
signal field_inspected(
	field_id: StringName,
	passed: bool,
	morale_delta: float,
	reason: String,
	raid_gate_id: StringName
)
signal sweep_finished(pass_count: int, fail_count: int, all_passed: bool, bonus_damage: float)

const PHASE_COOLDOWN: StringName = &"cooldown"
const PHASE_WARNING: StringName = &"warning"
const PHASE_SWEEPING: StringName = &"sweeping"

var network: WaterNetwork = null
var phase: StringName = PHASE_COOLDOWN
var enemy_morale: float = 100.0
var beam_overlay: ScoutBeamOverlay = null

var first_delay: float = 12.5
var cooldown_duration: float = 16.0
var warning_duration: float = 2.5
var sweep_duration: float = 4.6
var beam_length: float = 900.0
var beam_half_angle: float = 0.15

var timer: float = 12.5
var sweep_progress: float = 0.0
var beam_angle: float = 0.0
var beam_start_angle: float = 0.0
var beam_end_angle: float = 0.0

var pass_count: int = 0
var fail_count: int = 0
var inspected: Dictionary = {}

var _previous_angle: float = 0.0
var _fields_total: int = 0
var _countdown_total: float = 12.5
var _time: float = 0.0
var _font_sans: Font
var _font_serif: Font


func setup(p_network: WaterNetwork, config: Dictionary) -> void:
	network = p_network
	position = Vector2(float(config.get("x", 1048.0)), float(config.get("y", 142.0)))
	first_delay = maxf(1.0, float(config.get("first_delay", 12.5)))
	cooldown_duration = maxf(2.0, float(config.get("cooldown", 16.0)))
	warning_duration = maxf(0.5, float(config.get("warning_duration", 2.5)))
	sweep_duration = maxf(1.0, float(config.get("sweep_duration", 4.6)))
	beam_length = maxf(200.0, float(config.get("beam_length", 900.0)))
	beam_half_angle = clampf(float(config.get("beam_half_angle", 0.15)), 0.02, 0.5)
	phase = PHASE_COOLDOWN
	timer = first_delay
	_countdown_total = first_delay
	_fields_total = network.field_order.size() if network != null else 0
	_compute_sweep_angles()
	beam_angle = beam_start_angle
	_font_sans = ThemePalette.sans_font()
	_font_serif = ThemePalette.serif_font()
	z_index = 32
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	_update_beam_overlay()
	queue_redraw()


func bind_beam_overlay(overlay: ScoutBeamOverlay) -> void:
	beam_overlay = overlay
	if beam_overlay != null and phase == PHASE_COOLDOWN:
		beam_overlay.clear_beam()


func step(delta: float) -> void:
	if network == null:
		return
	match phase:
		PHASE_COOLDOWN:
			timer -= delta
			if timer <= 0.0:
				phase = PHASE_WARNING
				timer = warning_duration
				beam_angle = beam_start_angle
				warning_started.emit()
		PHASE_WARNING:
			timer -= delta
			if timer <= 0.0:
				phase = PHASE_SWEEPING
				sweep_progress = 0.0
				pass_count = 0
				fail_count = 0
				inspected.clear()
				_previous_angle = beam_start_angle
				beam_angle = beam_start_angle
				sweep_started.emit()
		PHASE_SWEEPING:
			sweep_progress = minf(1.0, sweep_progress + delta / sweep_duration)
			var p: float = sweep_progress
			var eased: float = p * p * (3.0 - 2.0 * p)
			beam_angle = lerpf(beam_start_angle, beam_end_angle, eased)
			_detect_fields(p)
			_previous_angle = beam_angle
			if sweep_progress >= 1.0:
				_finish_sweep()


func set_enemy_morale(value: float) -> void:
	var max_morale: float = network.morale_max if network != null else 100.0
	enemy_morale = clampf(value, 0.0, max_morale)


func get_phase() -> StringName:
	return phase


func get_timer() -> float:
	return timer


func get_sweep_progress() -> float:
	return sweep_progress


func stop_scouting() -> void:
	phase = PHASE_COOLDOWN
	timer = cooldown_duration
	_countdown_total = cooldown_duration
	sweep_progress = 0.0
	beam_angle = beam_start_angle
	if beam_overlay != null:
		beam_overlay.clear_beam()
	queue_redraw()


func _update_beam_overlay() -> void:
	if beam_overlay == null:
		return
	if phase == PHASE_COOLDOWN:
		beam_overlay.clear_beam()
		return
	var active_angle: float = beam_start_angle if phase == PHASE_WARNING else beam_angle
	var alpha: float = 0.32 if phase == PHASE_WARNING else 1.0
	var canvas_transform := get_viewport().get_canvas_transform()
	var origin_pixel: Vector2 = canvas_transform * global_position
	var target_world: Vector2 = global_position + Vector2(cos(active_angle), sin(active_angle)) * beam_length
	var target_pixel: Vector2 = canvas_transform * target_world
	beam_overlay.update_beam(origin_pixel, target_pixel, beam_half_angle, alpha)


func _compute_sweep_angles() -> void:
	beam_start_angle = PI * 0.7
	beam_end_angle = PI * 0.9
	if network == null:
		return
	var angles: Array[float] = []
	for field_id in network.field_order:
		var field := network.get_field(field_id)
		if field == null:
			continue
		var center := field.center()
		var angle: float = atan2(center.y - position.y, center.x - position.x)
		angles.append(angle)
	if angles.is_empty():
		return
	angles.sort()
	beam_start_angle = angles[0] - beam_half_angle * 0.8
	beam_end_angle = angles[angles.size() - 1] + beam_half_angle * 0.8


func _detect_fields(progress: float) -> void:
	if network == null:
		return
	for field_id in network.field_order:
		if inspected.has(field_id):
			continue
		var field := network.get_field(field_id)
		if field == null:
			continue
		var center := field.center()
		var field_angle: float = atan2(center.y - position.y, center.x - position.x)
		var low: float = minf(_previous_angle, beam_angle)
		var high: float = maxf(_previous_angle, beam_angle)
		var crossed: bool = field_angle >= low - 0.005 and field_angle <= high + 0.005
		var close_enough: bool = absf(field_angle - beam_angle) <= beam_half_angle * 0.5
		if crossed or close_enough or progress >= 0.975:
			inspected[field_id] = true
			_inspect_field(field)


func _inspect_field(field: WaterNetwork.Field) -> void:
	var shielded: bool = network.rice_shield_timer > 0.0
	var burning: bool = field.fire > 0.0
	var dry: bool = field.moisture < WaterNetwork.FIELD_SAFE_MIN
	var flooded: bool = field.moisture > WaterNetwork.FIELD_SAFE_MAX
	var passed: bool = shielded or (not burning and not dry and not flooded)

	field.inspect_flash = 1.0
	field.inspect_pass = passed

	if passed:
		pass_count += 1
		var damage: float = 4.2 + (field.maturity / 100.0) * 5.2
		var reason := "金盾护稻·慑敌" if shielded else "稻丰·慑敌"
		field_inspected.emit(field.id, true, -damage, reason, &"")
	else:
		fail_count += 1
		var reason := "涝淹·露怯"
		if burning:
			reason = "火患·露怯"
		elif dry:
			reason = "旱裂·露怯"
		var raid_gate: StringName = _nearest_gate(field.center())
		field_inspected.emit(field.id, false, 4.5, reason, raid_gate)


func _finish_sweep() -> void:
	var all_passed: bool = _fields_total > 0 and pass_count == _fields_total
	var bonus: float = 0.0
	if all_passed and network != null:
		bonus = 10.0 + (network.get_average_maturity() / 100.0) * 6.0
	sweep_finished.emit(pass_count, fail_count, all_passed, bonus)
	phase = PHASE_COOLDOWN
	timer = cooldown_duration
	_countdown_total = cooldown_duration
	beam_angle = beam_start_angle


func _nearest_gate(world_position: Vector2) -> StringName:
	if network == null:
		return &""
	var best_id: StringName = &""
	var best_distance := INF
	for gate_id in network.gate_order:
		var gate := network.get_gate(gate_id)
		if gate == null or not gate.enabled:
			continue
		var d: float = world_position.distance_squared_to(gate.position)
		if d < best_distance:
			best_distance = d
			best_id = gate_id
	return best_id


# ---------------------------------------------------------------------------
# 绘制
# ---------------------------------------------------------------------------
func _draw() -> void:
	if network == null:
		return
	_draw_beam()
	_draw_tower()


func _draw_beam() -> void:
	if phase == PHASE_WARNING:
		var pulse: float = 0.4 + 0.35 * sin(_time * 16.0)
		var end_point := Vector2(cos(beam_start_angle), sin(beam_start_angle)) * beam_length
		DrawKit.dashed_polyline(
			self,
			PackedVector2Array([Vector2.ZERO, end_point]),
			ThemePalette.with_alpha(ThemePalette.AMBER, pulse),
			2.2,
			10.0,
			8.0,
			-_time * 24.0
		)
		return
	if phase != PHASE_SWEEPING:
		return
	if beam_overlay != null:
		return

	# 外层柔光扇形
	var outer := PackedVector2Array()
	outer.append(Vector2.ZERO)
	var segments := 28
	for i in range(segments + 1):
		var a: float = beam_angle - beam_half_angle + (beam_half_angle * 2.0) * float(i) / float(segments)
		outer.append(Vector2(cos(a), sin(a)) * beam_length)
	var beam_color := ThemePalette.with_alpha(ThemePalette.AMBER, 0.22 + 0.05 * sin(_time * 7.0))
	draw_colored_polygon(outer, beam_color)

	# 中层
	var mid := PackedVector2Array()
	mid.append(Vector2.ZERO)
	for i in range(segments + 1):
		var a: float = beam_angle - beam_half_angle * 0.52 + (beam_half_angle * 1.04) * float(i) / float(segments)
		mid.append(Vector2(cos(a), sin(a)) * beam_length)
	draw_colored_polygon(mid, ThemePalette.with_alpha(ThemePalette.CRIMSON, 0.19 + 0.03 * sin(_time * 9.0)))

	# 核心窄束
	var core := PackedVector2Array()
	core.append(Vector2.ZERO)
	for i in range(segments + 1):
		var a: float = beam_angle - beam_half_angle * 0.2 + (beam_half_angle * 0.4) * float(i) / float(segments)
		core.append(Vector2(cos(a), sin(a)) * beam_length)
	draw_colored_polygon(core, ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, 0.13))

	# 中心扫描线
	var line_end := Vector2(cos(beam_angle), sin(beam_angle)) * beam_length
	draw_line(Vector2.ZERO, line_end, ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.78), 2.0, true)

	# 尘粒
	for i in range(10):
		var t: float = fposmod(_time * 0.1 + float(i) / 10.0, 1.0)
		var a: float = beam_angle + sin(_time * 1.1 + float(i) * 1.7) * beam_half_angle * 0.55
		var radius: float = t * beam_length
		draw_circle(
			Vector2(cos(a), sin(a)) * radius,
			1.0 + (1.0 - t) * 1.0,
			ThemePalette.with_alpha(ThemePalette.AMBER_LIGHT, sin(t * PI) * 0.28)
		)


func _draw_tower() -> void:
	var warning: bool = phase != PHASE_COOLDOWN
	if warning:
		DrawKit.glow_circle(self, Vector2(0.0, 4.0), 68.0, ThemePalette.with_alpha(ThemePalette.AMBER, 0.18), 4)

	# 台基
	var shadow := DrawKit.ellipse_points(Vector2(5.0, 9.0), 48.0, 26.0, 0.0, 36)
	draw_colored_polygon(shadow, ThemePalette.SHADOW)
	var platform := DrawKit.ellipse_points(Vector2(0.0, 4.0), 48.0, 26.0, 0.0, 36)
	draw_colored_polygon(platform, ThemePalette.PAPER_SHADE)
	platform.append(platform[0])
	draw_polyline(platform, ThemePalette.INK, 1.6, true)
	var inner_platform := DrawKit.ellipse_points(Vector2.ZERO, 37.0, 19.0, 0.0, 32)
	draw_colored_polygon(inner_platform, ThemePalette.WALL_TOP)
	inner_platform.append(inner_platform[0])
	draw_polyline(inner_platform, ThemePalette.INK, 1.4, true)

	# 向下偏置的塔身，让木楼从台基上“立”起来
	var body := Rect2(-16.0, -38.0, 32.0, 40.0)
	DrawKit.slab(self, body, ThemePalette.WOOD, ThemePalette.WOOD_DARK, ThemePalette.INK, 4.0, 2.0, Vector2(4.0, 5.0))
	for i in range(3):
		var y: float = body.position.y + 7.0 + float(i) * 10.0
		draw_line(Vector2(body.position.x + 3.0, y), Vector2(body.end.x - 3.0, y), ThemePalette.with_alpha(ThemePalette.WOOD_DARK, 0.46), 1.0, true)
	draw_rect(Rect2(-5.0, -24.0, 10.0, 14.0), ThemePalette.with_alpha(ThemePalette.NIGHT_BG, 0.72))
	draw_rect(Rect2(-5.0, -24.0, 10.0, 14.0), ThemePalette.with_alpha(ThemePalette.AMBER, 0.4), false, 1.0)

	# 敌楼屋顶
	var roof := PackedVector2Array([
		Vector2(-28.0, -38.0),
		Vector2(-16.0, -52.0),
		Vector2(0.0, -57.0),
		Vector2(16.0, -52.0),
		Vector2(28.0, -38.0),
		Vector2(12.0, -41.0),
		Vector2(0.0, -39.5),
		Vector2(-12.0, -41.0),
	])
	draw_colored_polygon(roof, ThemePalette.WALL_SIDE)
	roof.append(roof[0])
	draw_polyline(roof, ThemePalette.INK, 1.8, true)
	draw_line(Vector2(0.0, -57.0), Vector2(0.0, -64.0), ThemePalette.INK, 1.4, true)
	draw_circle(Vector2(0.0, -64.0), 2.2, ThemePalette.CRIMSON)

	# 敌军旌旗随士气低垂
	var max_morale: float = network.morale_max if network != null else 100.0
	var droop: float = (1.0 - enemy_morale / maxf(1.0, max_morale)) * 0.45
	draw_set_transform(Vector2(24.0, 2.0), droop, Vector2.ONE)
	draw_line(Vector2.ZERO, Vector2(0.0, -36.0), ThemePalette.PAPER_SHADE, 2.0, true)
	var flutter: float = sin(_time * 7.5) * 2.5
	var flag := PackedVector2Array([
		Vector2(0.0, -36.0),
		Vector2(24.0, -31.0 + flutter),
		Vector2(19.0, -21.0 + flutter * 0.6),
		Vector2(0.0, -19.0),
	])
	draw_colored_polygon(flag, ThemePalette.CRIMSON if enemy_morale > max_morale * 0.3 else ThemePalette.CRIMSON_DEEP)
	flag.append(flag[0])
	draw_polyline(flag, ThemePalette.INK, 1.2, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 窥望倒计时环
	var ring_radius := 43.0
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 48, ThemePalette.with_alpha(ThemePalette.INK, 0.22), 4.5, true)
	var ratio := 1.0
	var ring_color := ThemePalette.AMBER
	if phase == PHASE_COOLDOWN:
		ratio = 1.0 - clampf(timer / maxf(0.1, _countdown_total), 0.0, 1.0)
	elif phase == PHASE_WARNING:
		ratio = 1.0
		ring_color = ThemePalette.CRIMSON if int(_time * 10.0) % 2 == 0 else ThemePalette.AMBER_LIGHT
	else:
		ratio = 1.0 - sweep_progress
		ring_color = ThemePalette.CRIMSON
	draw_arc(
		Vector2.ZERO,
		ring_radius,
		-PI * 0.5,
		-PI * 0.5 + TAU * ratio,
		56,
		ring_color,
		4.5,
		true
	)

	var label := "敌酋望楼"
	var label_color := ThemePalette.CRIMSON_DEEP
	if phase == PHASE_WARNING:
		label = "登高号角!"
		label_color = ThemePalette.CRIMSON
	elif phase == PHASE_SWEEPING:
		label = "正在窥望!"
		label_color = ThemePalette.CRIMSON
	DrawKit.label_center(
		self,
		_font_serif,
		Vector2(0.0, 61.0),
		label,
		12,
		label_color,
		110.0,
		ThemePalette.with_alpha(ThemePalette.PAPER_LIGHT, 0.7),
		3
	)
