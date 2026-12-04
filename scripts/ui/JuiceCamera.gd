class_name JuiceCamera
extends Camera2D
## 自适应沙盘镜头 + 受控震屏。
## 镜头按 playfield_bounds 与 HUD 安全边距自动求缩放/居中；
## 震屏只接受高冲击白名单事件，以 trauma 平方衰减，屏幕偏移硬上限 6px。

const MAX_SCREEN_OFFSET: float = 6.0
const EVENT_COOLDOWN_MS: int = 150
## 竖屏：城堡主体 + 东西外河道未淡出段占屏宽 94.5%（390×844 约 1.29×，
## 比旧的按含望楼包围盒取景放大约 12%）。南北外河末端仍完整落在安全区内。
const PORTRAIT_SCREEN_FILL: float = 0.945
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
var _portrait: bool = false

## 竖屏取景：城池中心严格锁定 fort_center，横向跨度只算堡体 + 两翼有效河道，
## 不再把东北望楼并进包围盒导致整体缩水。
var _focus_center: Vector2 = Vector2.ZERO
var _focus_span: Vector2 = Vector2.ZERO
var _focus_ready: bool = false

var _trauma: float = 0.0
var _trauma_decay: float = 0.0
var _last_event_ms: Dictionary = {}

var _hitstop_token: int = 0
var _hitstop_until_ms: int = 0


func _init() -> void:
	## 在入树前声明镜头不参与物理插值，避免 Camera2D 被强制切到 physics callback。
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	process_priority = -20
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	call_deferred("_recalculate")


func configure_bounds(
	bounds: Rect2,
	safe_top: float = 58.0,
	safe_bottom: float = 28.0,
	safe_side: float = 10.0,
	padding: float = 8.0
) -> void:
	_bounds = bounds
	_bounds_padding = maxf(0.0, padding)
	_safe_top = maxf(0.0, safe_top)
	_safe_bottom = maxf(0.0, safe_bottom)
	_safe_side = maxf(0.0, safe_side)
	_recalculate()


func set_portrait(value: bool) -> void:
	if _portrait == value:
		return
	_portrait = value
	_recalculate()


func configure_portrait_focus(center: Vector2, span: Vector2) -> void:
	## center：城池中心（x 严格居中，y 落在安全可视区正中）；
	## span：横向有效取景跨度 / 纵向保底跨度（至少容纳堡体与护城河）。
	_focus_center = center
	_focus_span = Vector2(maxf(1.0, span.x), maxf(1.0, span.y))
	_focus_ready = true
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
	## 不使用 await/Tween：旧场景重载后协程恢复会踩到已释放节点。
	## 以墙钟时间记录结束点，由 _process 统一恢复，退出场景时也能干净复位。
	_hitstop_token += 1
	_hitstop_until_ms = maxi(_hitstop_until_ms, Time.get_ticks_msec() + int(maxf(0.0, duration) * 1000.0))
	Engine.time_scale = 0.05


func cancel_hitstop() -> void:
	_hitstop_token += 1
	_hitstop_until_ms = 0
	Engine.time_scale = 1.0


func _process(delta: float) -> void:
	if _hitstop_until_ms > 0 and Time.get_ticks_msec() >= _hitstop_until_ms:
		_hitstop_until_ms = 0
		Engine.time_scale = 1.0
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
	var safe_top := _safe_top
	var safe_bottom := _safe_bottom
	var safe_side := _safe_side
	if _portrait:
		# 顶部单行 HUD + 底部原生操控盘各占一段安全边距；
		# 操控盘高 510 + 底部 86px 安全区，折算逻辑高约 681，故下边界至少留 720。
		safe_top = maxf(viewport_size.y * 0.155, 390.0)
		safe_bottom = maxf(viewport_size.y * 0.215, 720.0)
		safe_side = 8.0
	var safe_size := Vector2(
		maxf(1.0, viewport_size.x - safe_side * 2.0),
		maxf(1.0, viewport_size.y - safe_top - safe_bottom)
	)
	var safe_center := Vector2(
		safe_side + safe_size.x * 0.5,
		safe_top + safe_size.y * 0.5
	)
	if _portrait and _focus_ready:
		# 横向按「堡体 + 两翼有效河道」占屏宽取景；纵向只保底堡体 + 护城河，
		# 短屏（如 360×562）也不会裁掉城墙，长屏则让南北外河自然填满安全区。
		var width_fit: float = viewport_size.x * PORTRAIT_SCREEN_FILL / _focus_span.x
		var height_cap: float = safe_size.y / _focus_span.y
		var portrait_fit: float = clampf(minf(width_fit, height_cap), 0.34, 3.0)
		zoom = Vector2(portrait_fit, portrait_fit)
		position = Vector2(
			_focus_center.x,
			_focus_center.y - (safe_center.y - viewport_size.y * 0.5) / portrait_fit
		)
		return
	var padded := _bounds.grow(_bounds_padding)
	var fit: float = minf(safe_size.x / padded.size.x, safe_size.y / padded.size.y)
	fit = clampf(fit, 0.34, 3.0)
	zoom = Vector2(fit, fit)
	position = padded.get_center() - (safe_center - viewport_size * 0.5) / fit


func _exit_tree() -> void:
	_hitstop_token += 1
	_hitstop_until_ms = 0
	Engine.time_scale = 1.0
