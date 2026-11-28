class_name DebugOverlay
extends Control
## F3 轻量性能浮层：默认隐藏，每 0.25 秒刷新一次文本。
## 只读取引擎监控值与场景节点数，不做任何逐帧遍历或高开销采样。

const REFRESH_INTERVAL: float = 0.25
const SPIKE_WINDOW_MS: int = 2000
const MAX_SAMPLES: int = 360

var gameplay: Node = null
var network: WaterNetwork = null

var _panel: PanelContainer = null
var _label: Label = null
var _open: bool = false
var _accum: float = 0.0
var _last_frame_ms: float = 0.0
var _sample_times: PackedFloat32Array = PackedFloat32Array()
var _sample_values: PackedFloat32Array = PackedFloat32Array()
var _sample_index: int = 0
var _sample_count: int = 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sample_times.resize(MAX_SAMPLES)
	_sample_values.resize(MAX_SAMPLES)
	_build_panel()
	visible = false


func bind(p_gameplay: Node, p_network: WaterNetwork) -> void:
	gameplay = p_gameplay
	network = p_network
	if _open:
		_refresh()


func toggle() -> void:
	set_open(not _open)


func set_open(value: bool) -> void:
	_open = value
	visible = value
	if _panel != null:
		_panel.visible = value
	if value:
		_refresh()


func is_open() -> bool:
	return _open


func _process(delta: float) -> void:
	_last_frame_ms = delta * 1000.0
	_sample_times[_sample_index] = float(Time.get_ticks_msec())
	_sample_values[_sample_index] = _last_frame_ms
	_sample_index = (_sample_index + 1) % MAX_SAMPLES
	_sample_count = mini(_sample_count + 1, MAX_SAMPLES)
	if not _open:
		return
	_accum += delta
	if _accum >= REFRESH_INTERVAL:
		_accum = 0.0
		_refresh()


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.0
	_panel.anchor_right = 0.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 0.0
	_panel.offset_left = 16.0
	_panel.offset_right = 920.0
	_panel.offset_top = 64.0
	_panel.offset_bottom = 134.0
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = ThemePalette.with_alpha(Color("#0A121C"), 0.88)
	style.border_color = ThemePalette.with_alpha(ThemePalette.AMBER, 0.78)
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 统一用随包 Sans：避免等宽系统字体缺中文时逐行回退，F3 自身少几十次绘制。
	_label.add_theme_font_override("font", ThemePalette.sans_font())
	_label.add_theme_font_size_override("font_size", 10)
	_label.add_theme_color_override("font_color", Color("#F2EAD8"))
	_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_panel.add_child(_label)


func _refresh() -> void:
	if _label == null:
		return
	var fps: float = Engine.get_frames_per_second()
	var peak_ms: float = _peak_frame_ms()
	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var objects: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var boats: int = 0
	var waves: int = 0
	if gameplay != null and gameplay.has_method("get_debug_counts"):
		var counts: Dictionary = gameplay.get_debug_counts()
		boats = int(counts.get("boats", 0))
		waves = int(counts.get("surges", 0))
	var particles: int = 0
	var scene := get_tree().current_scene
	if scene != null:
		particles = _count_particles(scene)

	var renderer := RenderingServer.get_current_rendering_method()
	var gpu := RenderingServer.get_video_adapter_name()
	var api := RenderingServer.get_video_adapter_api_version()
	var interp := bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false))

	var line1 := "F3 性能 · FPS %.1f · %.1fms · 2s峰值 %.1fms · Draw %d · %s" % [
		fps, _last_frame_ms, peak_ms, draw_calls, renderer
	]
	var line2 := "Obj %d · 船 %d · 浪 %d · 粒 %d · Interp %s · %s" % [
		objects, boats, waves, particles, "ON" if interp else "OFF", _short_gpu(gpu, api)
	]
	var line3 := ""
	if network != null:
		line3 = "均压 %d%% · 均熟 %d%% · 健田 %d" % [
			int(round(network.get_average_pressure())),
			int(round(network.get_average_maturity())),
			network.get_healthy_field_count(),
		]
	_label.text = line1 + "\n" + line2 + ("\n" + line3 if line3 != "" else "")


func _peak_frame_ms() -> float:
	if _sample_count <= 0:
		return 0.0
	var now_ms: int = Time.get_ticks_msec()
	var peak := 0.0
	for i in range(_sample_count):
		if now_ms - int(_sample_times[i]) > SPIKE_WINDOW_MS:
			continue
		peak = maxf(peak, _sample_values[i])
	return peak


func _short_gpu(gpu: String, api: String) -> String:
	var text := gpu
	if text == "":
		text = "unknown"
	if text.length() > 34:
		text = text.substr(0, 34) + "..."
	if api != "":
		text += " · " + api
	if text.length() > 58:
		text = text.substr(0, 58) + "..."
	return text


func _count_particles(node: Node) -> int:
	var total: int = 1 if node is CPUParticles2D else 0
	for child in node.get_children():
		total += _count_particles(child)
	return total
