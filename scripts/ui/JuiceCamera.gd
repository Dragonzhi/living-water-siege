class_name JuiceCamera
extends Camera2D
## 自适应沙盘镜头 + 受控震屏。
## 镜头按 playfield_bounds 与 HUD 安全边距自动求缩放/居中；
## 震屏只接受高冲击白名单事件，以 trauma 平方衰减，屏幕偏移硬上限 6px。

const MAX_SCREEN_OFFSET: float = 6.0
const EVENT_COOLDOWN_MS: int = 150
const ALLOWED_EVENTS: Array[StringName] = [
	&"fury",
	&"sink",
	&"ram",
	&"skill",
	&"deter",
]

var _bounds: Rect2 = Rect2()
var _bounds_padding: float = 8.0
var _safe_top: float = 58.0
var _safe_bottom: float = 28.0
var _safe_side: float = 10.0

var _trauma: float = 0.0
var _trauma_decay: float = 0.0
var _last_event_ms: Dictionary = {}

var _hitstop_token: int = 0


func _ready() -> void:
	process_priority = -20
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	call_deferred("_recalculate")


func configure_bounds(
	bounds: Rect2,
	safe_top: float = 58.0,
	safe_bottom: float = 28.0,
	safe_side: float = 10.0
) -> void:
	_bounds = bounds
	_safe_top = maxf(0.0, safe_top)
	_safe_bottom = maxf(0.0, safe_bottom)
	_safe_side = maxf(0.0, safe_side)
	_recalculate()


func request_shake(event: StringName, amount: float, duration: float = 0.16) -> bool:
	if not ALLOWED_EVENTS.has(event):
		return false
	var now_ms: int = Time.get_ticks_msec()
	var last_ms: int = int(_last_event_ms.get(event, -100000))
	if now_ms - last_ms < EVENT_COOLDOWN_MS:
		return false
	_last_event_ms[event] = now_ms
	var clamped: float = clampf(amount, 0.0, 1.0)
	_trauma = maxf(_trauma, clamped)
	_trauma_decay = maxf(_trauma_decay, clamped / maxf(0.05, duration))
	return true


func hitstop(duration: float = 0.045) -> void:
	_hitstop_token += 1
	var token := _hitstop_token
	Engine.time_scale = 0.05
	await get_tree().create_timer(duration, true, false, true).timeout
	if token == _hitstop_token:
		Engine.time_scale = 1.0


func _process(delta: float) -> void:
	if _trauma > 0.0:
		_trauma = maxf(0.0, _trauma - _trauma_decay * delta)
		var zoom_scale: float = maxf(0.05, zoom.x)
		var amplitude: float = MAX_SCREEN_OFFSET * _trauma * _trauma / zoom_scale
		offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * amplitude
	else:
		_trauma_decay = 0.0
		offset = offset.lerp(Vector2.ZERO, minf(1.0, delta * 20.0))


func _on_viewport_size_changed() -> void:
	call_deferred("_recalculate")


func _recalculate() -> void:
	if _bounds.size.x <= 1.0 or _bounds.size.y <= 1.0:
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	if viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		return
	var safe_size := Vector2(
		maxf(1.0, viewport_size.x - _safe_side * 2.0),
		maxf(1.0, viewport_size.y - _safe_top - _safe_bottom)
	)
	var safe_center := Vector2(
		_safe_side + safe_size.x * 0.5,
		_safe_top + safe_size.y * 0.5
	)
	var padded := _bounds.grow(_bounds_padding)
	var fit: float = minf(safe_size.x / padded.size.x, safe_size.y / padded.size.y)
	fit = clampf(fit, 0.34, 3.0)
	zoom = Vector2(fit, fit)
	position = padded.get_center() - (safe_center - viewport_size * 0.5) / fit


func _exit_tree() -> void:
	if _hitstop_token >= 0:
		Engine.time_scale = 1.0
