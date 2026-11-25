class_name JuiceCamera
extends Camera2D
## 屏幕微震与顿帧管理器。
## 微震通过 Camera2D.offset 实现；顿帧通过 Engine.time_scale 短暂压低，
## 使用 ignore_time_scale 的计时器在真实时间中恢复，避免 Web 端卡死。

var _shake_strength: float = 0.0
var _shake_time: float = 0.0
var _shake_duration: float = 0.0
var _hitstop_token: int = 0


func _ready() -> void:
	process_priority = -20


func _process(delta: float) -> void:
	if _shake_time > 0.0:
		_shake_time = maxf(0.0, _shake_time - delta)
		var falloff: float = _shake_time / maxf(0.001, _shake_duration)
		var magnitude: float = _shake_strength * falloff
		offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * magnitude
	else:
		offset = offset.lerp(Vector2.ZERO, minf(1.0, delta * 18.0))


func shake(strength: float, duration: float = 0.24) -> void:
	_shake_strength = maxf(_shake_strength, strength)
	_shake_duration = maxf(0.01, duration)
	_shake_time = _shake_duration


func hitstop(duration: float = 0.045) -> void:
	_hitstop_token += 1
	var token := _hitstop_token
	Engine.time_scale = 0.05
	await get_tree().create_timer(duration, true, false, true).timeout
	if token == _hitstop_token:
		Engine.time_scale = 1.0


func _exit_tree() -> void:
	if _hitstop_token >= 0:
		Engine.time_scale = 1.0
