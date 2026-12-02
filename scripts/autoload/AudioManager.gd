extends Node
## 预烘焙内存音效引擎。
## 全部音色在 _ready() 中用 GDScript 合成 16-bit / 22050Hz PCM，
## 使用 10 个 AudioStreamPlayer 对象池播放；Web 端首次点击/按键时解锁。

const SAMPLE_RATE: int = 22050
const POOL_SIZE: int = 10

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _muted: bool = false
var _unlocked: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 20261126
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		_muted = bool(game_state.settings.get("muted", false))
	_build_streams()
	_build_players()


func unlock() -> void:
	if _unlocked:
		return
	_unlocked = true
	if _players.is_empty() or not _streams.has(&"silence"):
		return
	var player := _players[0]
	player.stream = _streams[&"silence"]
	player.volume_db = -80.0
	player.play()


func _exit_tree() -> void:
	for player in _players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_players.clear()
	_streams.clear()


func set_muted(value: bool) -> void:
	_muted = value
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		game_state.settings["muted"] = value
		game_state.save_profile()
	if _muted:
		for player in _players:
			player.stop()


func is_muted() -> bool:
	return _muted


func play(key: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if _muted or _players.is_empty():
		return
	var stream: AudioStreamWAV = _streams.get(key)
	if stream == null:
		return
	var player: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	player.stop()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.play()


func play_gate_toggle(open: bool) -> void:
	play(&"gate_open" if open else &"gate_close", -6.0, 1.0)


func play_gate_thud() -> void:
	## 水压不足：低沉闷响，不伴随开闸水声。
	play(&"gate_close", -10.5, 0.72)


func play_surge(tier: int = 3) -> void:
	if tier >= 3:
		play(&"surge_fury", -2.0, 1.0)
	elif tier == 2:
		play(&"surge", -4.5, 1.04)
	else:
		play(&"surge", -8.5, 1.18)


func play_surge_weak() -> void:
	play(&"surge_weak", -6.0, 1.0)


func play_ship_sink() -> void:
	play(&"ship_sink", -3.0, 1.0)


func play_culvert() -> void:
	play(&"culvert", -7.0, 1.0)


func play_horn() -> void:
	play(&"horn", -1.0, 1.0)


func play_chime(good: bool = true) -> void:
	play(&"chime_good" if good else &"chime_bad", -4.0, 1.0)


func play_steam() -> void:
	play(&"steam", -8.0, 1.0)


func play_fire() -> void:
	play(&"fire", -8.0, 1.0)


func play_fire_arrow() -> void:
	play(&"fire_arrow", -7.0, 1.0)


func play_oar_warning() -> void:
	play(&"oar_warning", -11.5, 1.0)


func play_gate_ram() -> void:
	play(&"gate_ram", -5.0, 1.0)


func play_skill() -> void:
	play(&"skill", -2.0, 1.0)


func play_victory() -> void:
	play(&"victory", -2.0, 1.0)


func play_tide(high: bool) -> void:
	play(&"horn", -11.0, 1.35 if high else 0.82)


# ---------------------------------------------------------------------------
# 播放池与 PCM 烘焙
# ---------------------------------------------------------------------------
func _build_players() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFX_%02d" % i
		player.volume_db = -4.0
		add_child(player)
		_players.append(player)


func _build_streams() -> void:
	_streams[&"silence"] = _make_wav(_silent_samples(512), false)
	_streams[&"gate_open"] = _synth_gate(true)
	_streams[&"gate_close"] = _synth_gate(false)
	_streams[&"surge"] = _synth_surge(false)
	_streams[&"surge_fury"] = _synth_surge(true)
	_streams[&"surge_weak"] = _synth_surge_weak()
	_streams[&"ship_sink"] = _synth_ship_sink()
	_streams[&"culvert"] = _synth_culvert()
	_streams[&"horn"] = _synth_horn()
	_streams[&"chime_good"] = _synth_chime(true)
	_streams[&"chime_bad"] = _synth_chime(false)
	_streams[&"steam"] = _synth_steam()
	_streams[&"fire"] = _synth_fire()
	_streams[&"fire_arrow"] = _synth_fire_arrow()
	_streams[&"oar_warning"] = _synth_oar_warning()
	_streams[&"gate_ram"] = _synth_gate_ram()
	_streams[&"skill"] = _synth_skill()
	_streams[&"victory"] = _synth_victory()


func _silent_samples(count: int) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(count)
	return samples


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		var value := int(round(clampf(samples[i], -1.0, 1.0) * 32767.0))
		if value < 0:
			value += 65536
		data[i * 2] = value & 0xFF
		data[i * 2 + 1] = (value >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


func _synth_gate(open: bool) -> AudioStreamWAV:
	var duration := 0.22
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var frequency := 196.0 if open else 147.0
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 17.0) * (1.0 - exp(-t * 130.0))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.20)
		var tone: float = sin(TAU * frequency * t) * 0.48 + sin(TAU * frequency * 2.05 * t) * 0.18
		samples[i] = (lowpass * 0.62 + tone) * env * 0.55
	return _make_wav(samples)


func _synth_surge(fury: bool) -> AudioStreamWAV:
	var duration := 1.35 if fury else 0.85
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	var rumble := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var p: float = clampf(t / duration, 0.0, 1.0)
		var env: float = sin(p * PI) * (1.0 - smoothstep(0.75, 1.0, p))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.055 if fury else 0.04)
		rumble = lerpf(rumble, lowpass, 0.075)
		var sweep_frequency: float = (82.0 + 52.0 * (1.0 - p)) if fury else (96.0 + 36.0 * (1.0 - p))
		var tone: float = sin(TAU * sweep_frequency * t) * 0.26
		var roar: float = rumble * (2.6 if fury else 1.8) + lowpass * 0.55
		samples[i] = (roar + tone) * env * (0.52 if fury else 0.4)
	return _make_wav(samples)


func _synth_surge_weak() -> AudioStreamWAV:
	## 1 级涌流拍在重甲上的闷响：低频水锤，短促、不刺耳。
	var duration := 0.26
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 15.0) * (1.0 - exp(-t * 90.0))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.09)
		var thud: float = sin(TAU * (72.0 - t * 70.0) * t) * 0.42
		samples[i] = (lowpass * 1.45 + thud) * env * 0.52
	return _make_wav(samples)


func _synth_ship_sink() -> AudioStreamWAV:
	var duration := 0.5
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var p: float = clampf(t / duration, 0.0, 1.0)
		var env: float = exp(-t * 5.5) * (1.0 - exp(-t * 70.0))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.28)
		var frequency: float = 190.0 - 125.0 * p
		var crack: float = sin(TAU * frequency * t) * 0.34
		samples[i] = (lowpass * 0.9 + crack) * env * 0.5
	return _make_wav(samples)


func _synth_culvert() -> AudioStreamWAV:
	var duration := 0.32
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 16.0)
		var frequency: float = 1050.0 * exp(-t * 3.5) + 380.0
		var drop: float = sin(TAU * frequency * t) * env * 0.42
		var second_t: float = t - 0.075
		if second_t > 0.0:
			var env2: float = exp(-second_t * 22.0)
			var f2: float = 1500.0 * exp(-second_t * 4.0) + 520.0
			drop += sin(TAU * f2 * second_t) * env2 * 0.28
		samples[i] = drop
	return _make_wav(samples)


func _synth_horn() -> AudioStreamWAV:
	var duration := 1.1
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var attack: float = clampf(t / 0.16, 0.0, 1.0)
		var release: float = clampf((duration - t) / 0.32, 0.0, 1.0)
		var env: float = attack * release
		var vibrato: float = 1.0 + 0.012 * sin(TAU * 5.1 * t)
		var base: float = 110.0 * vibrato
		var tone: float = sin(TAU * base * t) * 0.42
		tone += sin(TAU * base * 1.5 * t) * 0.22
		tone += sin(TAU * base * 0.5 * t) * 0.16
		tone += sin(TAU * base * 2.0 * t) * 0.08
		samples[i] = tone * env * 0.55
	return _make_wav(samples)


func _synth_chime(good: bool) -> AudioStreamWAV:
	var notes := PackedFloat32Array([523.25, 587.33, 659.25, 783.99, 880.0])
	if not good:
		notes = PackedFloat32Array([220.0, 196.0, 164.81])
	var spacing := 0.13
	var note_length := 0.72
	var total: float = spacing * float(notes.size() - 1) + note_length
	var count := int(total * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for n in range(notes.size()):
		var frequency := notes[n]
		var start := int(float(n) * spacing * SAMPLE_RATE)
		var note_samples := int(note_length * SAMPLE_RATE)
		for j in range(note_samples):
			var idx := start + j
			if idx >= count:
				break
			var t := float(j) / float(SAMPLE_RATE)
			var env: float = exp(-t * (5.2 if good else 3.8)) * (1.0 - exp(-t * 90.0))
			var tone: float = sin(TAU * frequency * t)
			tone += sin(TAU * frequency * 2.01 * t) * 0.28
			tone += sin(TAU * frequency * 3.92 * t) * 0.10
			if not good:
				tone += sin(TAU * frequency * 1.49 * t) * 0.3
			samples[idx] = samples[idx] + tone * env * (0.22 if good else 0.30)
	return _make_wav(samples)


func _synth_steam() -> AudioStreamWAV:
	var duration := 0.72
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var p: float = clampf(t / duration, 0.0, 1.0)
		var env: float = sin(p * PI) * (1.0 - p * 0.35)
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.12)
		var hiss: float = noise - lowpass
		var bubble: float = sin(TAU * (620.0 + 160.0 * sin(t * 37.0)) * t) * 0.08
		samples[i] = (hiss * 0.35 + lowpass * 0.12 + bubble) * env * 0.5
	return _make_wav(samples)


func _synth_fire() -> AudioStreamWAV:
	var duration := 0.75
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = sin(clampf(t / duration, 0.0, 1.0) * PI)
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.045)
		var crackle := 0.0
		if _rng.randf() < 0.012:
			crackle = _rng.randf_range(0.25, 0.8)
		samples[i] = (lowpass * 1.1 + crackle * noise) * env * 0.38
	return _make_wav(samples)


func _synth_fire_arrow() -> AudioStreamWAV:
	var duration := 0.52
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	var highpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var p: float = clampf(t / duration, 0.0, 1.0)
		var env: float = sin(p * PI) * (1.0 - p * 0.45)
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.18)
		highpass = noise - lowpass
		var whistle: float = sin(TAU * (980.0 - 520.0 * p) * t) * 0.12
		var crackle := 0.0
		if _rng.randf() < 0.02:
			crackle = _rng.randf_range(0.2, 0.6)
		samples[i] = (highpass * 0.22 + lowpass * 0.18 + whistle + crackle * noise) * env * 0.55
	return _make_wav(samples)


func _synth_oar_warning() -> AudioStreamWAV:
	var duration := 0.95
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var p: float = clampf(t / duration, 0.0, 1.0)
		var env: float = sin(p * PI) * (0.55 + 0.45 * (1.0 - p))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.045)
		var water: float = lowpass * 0.72 + (noise - lowpass) * 0.10
		var creak_frequency: float = 132.0 + 16.0 * sin(TAU * 1.7 * t) + 6.0 * sin(TAU * 4.3 * t)
		var creak: float = sin(TAU * creak_frequency * t) * (0.35 + 0.65 * absf(sin(TAU * 2.9 * t))) * 0.11
		samples[i] = (water * 0.62 + creak) * env * 0.42
	return _make_wav(samples)


func _synth_gate_ram() -> AudioStreamWAV:
	var duration := 0.3
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 15.0) * (1.0 - exp(-t * 160.0))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.08)
		var thump: float = sin(TAU * (72.0 - 22.0 * t / duration) * t) * 0.6
		samples[i] = (lowpass * 0.9 + thump) * env * 0.6
	return _make_wav(samples)


func _synth_skill() -> AudioStreamWAV:
	var duration := 1.5
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var notes := PackedFloat32Array([392.0, 523.25, 659.25, 783.99, 1046.5])
	for n in range(notes.size()):
		var frequency := notes[n]
		var start := int(float(n) * 0.16 * SAMPLE_RATE)
		var note_samples := int(0.9 * SAMPLE_RATE)
		for j in range(note_samples):
			var idx := start + j
			if idx >= count:
				break
			var t := float(j) / float(SAMPLE_RATE)
			var env: float = exp(-t * 4.6) * (1.0 - exp(-t * 100.0))
			var tone: float = sin(TAU * frequency * t) + sin(TAU * frequency * 2.0 * t) * 0.25
			samples[idx] = samples[idx] + tone * env * 0.2
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var drone_env: float = sin(clampf(t / duration, 0.0, 1.0) * PI)
		samples[i] = samples[i] + sin(TAU * 98.0 * t) * 0.08 * drone_env
	return _make_wav(samples)


func _synth_victory() -> AudioStreamWAV:
	var duration := 2.4
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var notes := PackedFloat32Array([392.0, 523.25, 659.25, 783.99, 1046.5, 783.99, 1046.5])
	for n in range(notes.size()):
		var frequency := notes[n]
		var start := int(float(n) * 0.22 * SAMPLE_RATE)
		var note_samples := int(1.1 * SAMPLE_RATE)
		for j in range(note_samples):
			var idx := start + j
			if idx >= count:
				break
			var t := float(j) / float(SAMPLE_RATE)
			var env: float = exp(-t * 3.8) * (1.0 - exp(-t * 80.0))
			var tone: float = sin(TAU * frequency * t) + sin(TAU * frequency * 2.0 * t) * 0.24 + sin(TAU * frequency * 3.01 * t) * 0.08
			samples[idx] = samples[idx] + tone * env * 0.18
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var drone_env: float = sin(clampf(t / duration, 0.0, 1.0) * PI)
		samples[i] = samples[i] + sin(TAU * 98.0 * t) * 0.07 * drone_env
	return _make_wav(samples)
