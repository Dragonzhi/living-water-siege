extends Node
## 预烘焙内存音频引擎：17 种战斗/场景音效 + 6 种 UI/反馈音 + 流水环境 + 生成式古琴 BGM。
## 全部音色在 _ready() 中用 GDScript 合成 16-bit / 22050Hz PCM，
## 三轨总线（BGM / Ambience / SFX）可独立滤波与调音；Web 端首次点击/按键时解锁。
## 不依赖任何外部音频文件，外部 bgm_day.ogg 仅作为未来可选替换。

const SAMPLE_RATE: int = 22050
const POOL_SIZE: int = 16

const BUS_MASTER := &"Master"
const BUS_BGM := &"BGM"
const BUS_AMBIENCE := &"Ambience"
const BUS_SFX := &"SFX"

const CLEAR_CUTOFF_HZ: float = 18000.0
const MUFFLE_CUTOFF_HZ: float = 1100.0
const SFX_DEDUP_MS: int = 60
const EXTERNAL_BGM_PATH := "res://assets/audio/bgm_day.ogg"

## UI 音与士气撞击不参与 60ms 去重：它们本身极短，连续点击仍需保留反馈。
const DEDUP_EXEMPT_KEYS := {
	&"ui_click": true,
	&"ui_paper": true,
	&"morale_hit_good": true,
	&"morale_hit_bad": true,
}

## 水门、阀门、击沉、撞门、暗渠与火矢叠加 0.94–1.06 倍音高微随机。
const PITCH_JITTER_KEYS := {
	&"gate_open": true,
	&"gate_close": true,
	&"surge": true,
	&"surge_fury": true,
	&"surge_weak": true,
	&"ship_sink": true,
	&"gate_ram": true,
	&"fire_arrow": true,
	&"culvert": true,
}

## D 宫五声音阶：D3 E3 F#3 A3 B3 D4 E4 A4。
const GUQIN_FREQUENCIES: Array[float] = [
	146.83, 164.81, 185.00, 220.00, 246.94, 293.66, 329.63, 440.00,
]
const GUQIN_NOTE_SECONDS: float = 2.8
const GUQIN_VOICES: int = 6

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _last_play_ms: Dictionary = {}
var _muted: bool = false
var _unlocked: bool = false
var _rng := RandomNumberGenerator.new()

var _bgm_filter: AudioEffectLowPassFilter = null
var _ambience_filter: AudioEffectLowPassFilter = null
var _muffle_tween: Tween = null
var _muffled: bool = false

var _ambience_player: AudioStreamPlayer = null
var _ambience_started: bool = false
var _ambience_fade_tween: Tween = null
var _bgm_player: AudioStreamPlayer = null
var _external_bgm: AudioStream = null
var _guqin_notes: Array[AudioStreamWAV] = []
var _guqin_tuning: Array[float] = []
var _guqin_players: Array[AudioStreamPlayer] = []
var _guqin_next: int = 0
var _music_mood: StringName = &"menu"
var _music_timer: float = 1.2


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 20261126
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		_muted = bool(game_state.settings.get("muted", false))
	_setup_buses()
	_build_streams()
	_build_players()
	_build_ambience()
	_build_bgm()
	_apply_master_mute()
	# Web 端等首次手势解锁后再启动环境音与古琴，确保 2s 淡入从可听状态开始。
	if not OS.has_feature("web"):
		_start_ambience()
	set_process(true)


func unlock() -> void:
	if _unlocked:
		return
	_unlocked = true
	# Web 端首次手势后再启动环境音，确保 AudioWorklet 已恢复运行。
	_start_ambience()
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
	if _ambience_fade_tween != null and _ambience_fade_tween.is_valid():
		_ambience_fade_tween.kill()
	if _muffle_tween != null and _muffle_tween.is_valid():
		_muffle_tween.kill()
	if _ambience_player != null and is_instance_valid(_ambience_player):
		_ambience_player.stop()
		_ambience_player.stream = null
	if _bgm_player != null and is_instance_valid(_bgm_player):
		_bgm_player.stop()
		_bgm_player.stream = null
	for player in _guqin_players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_guqin_players.clear()
	_streams.clear()


func set_muted(value: bool) -> void:
	_muted = value
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		game_state.settings["muted"] = value
		game_state.save_profile()
	# 统一静音 Master：BGM、环境音与 SFX 一次全部静默，不再逐轨处理。
	_apply_master_mute()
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
	# 同一 key 60ms 内只触发一次：3 级狂澜连沉多船时不再爆音或抢占声道。
	var now := Time.get_ticks_msec()
	if not DEDUP_EXEMPT_KEYS.has(key):
		var last := int(_last_play_ms.get(key, -SFX_DEDUP_MS * 4))
		if now - last < SFX_DEDUP_MS:
			return
	_last_play_ms[key] = now
	if PITCH_JITTER_KEYS.has(key):
		pitch *= randf_range(0.94, 1.06)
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


func play_ui_click() -> void:
	play(&"ui_click", -9.0, 1.0)


func play_ui_paper() -> void:
	play(&"ui_paper", -10.0, 1.0)


func play_morale_hit(good: bool) -> void:
	play(&"morale_hit_good" if good else &"morale_hit_bad", -5.0, 1.0)


func play_fog_shift() -> void:
	play(&"fog_shift", -8.0, 1.0)


func play_field_warn() -> void:
	play(&"field_warn", -7.0, 1.0)


# ---------------------------------------------------------------------------
# 总线、滤波与静音
# ---------------------------------------------------------------------------
func _setup_buses() -> void:
	_ensure_bus(BUS_BGM, -8.0, true)
	_ensure_bus(BUS_AMBIENCE, -12.0, true)
	_ensure_bus(BUS_SFX, 0.0, false)
	_bgm_filter = _find_lowpass(BUS_BGM)
	_ambience_filter = _find_lowpass(BUS_AMBIENCE)


func _ensure_bus(bus_name: StringName, volume_db: float, with_lowpass: bool) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		index = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, BUS_MASTER)
	AudioServer.set_bus_volume_db(index, volume_db)
	if not with_lowpass:
		return
	for i in range(AudioServer.get_bus_effect_count(index)):
		var effect := AudioServer.get_bus_effect(index, i)
		if effect is AudioEffectLowPassFilter:
			(effect as AudioEffectLowPassFilter).cutoff_hz = CLEAR_CUTOFF_HZ
			return
	var filter := AudioEffectLowPassFilter.new()
	filter.cutoff_hz = CLEAR_CUTOFF_HZ
	AudioServer.add_bus_effect(index, filter)


func _find_lowpass(bus_name: StringName) -> AudioEffectLowPassFilter:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return null
	for i in range(AudioServer.get_bus_effect_count(index)):
		var effect := AudioServer.get_bus_effect(index, i)
		if effect is AudioEffectLowPassFilter:
			return effect as AudioEffectLowPassFilter
	return null


func _apply_master_mute() -> void:
	var index := AudioServer.get_bus_index(BUS_MASTER)
	if index >= 0:
		AudioServer.set_bus_mute(index, _muted)


func set_muffled(enabled: bool, duration: float = 0.45) -> void:
	## 暂停或浓海雾时压低 BGM / Ambience 的高频，恢复时平滑回到通透。
	_muffled = enabled
	if _muffle_tween != null and _muffle_tween.is_valid():
		_muffle_tween.kill()
	var target := MUFFLE_CUTOFF_HZ if enabled else CLEAR_CUTOFF_HZ
	_muffle_tween = create_tween()
	_muffle_tween.set_parallel(true)
	_muffle_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if _bgm_filter != null:
		_muffle_tween.tween_property(_bgm_filter, "cutoff_hz", target, duration)
	if _ambience_filter != null:
		_muffle_tween.tween_property(_ambience_filter, "cutoff_hz", target, duration)


func is_muffled() -> bool:
	return _muffled


# ---------------------------------------------------------------------------
# 环境音与生成式古琴 BGM
# ---------------------------------------------------------------------------
func _build_ambience() -> void:
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbienceWater"
	_ambience_player.bus = BUS_AMBIENCE
	_ambience_player.volume_db = -60.0
	add_child(_ambience_player)
	var stream_value: Variant = _streams.get(&"ambience_water")
	if stream_value is AudioStreamWAV:
		_ambience_player.stream = stream_value


func _start_ambience() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _ambience_started or _ambience_player == null or _ambience_player.stream == null:
		return
	_ambience_started = true
	_ambience_player.volume_db = -60.0
	_ambience_player.play()
	_fade_player(_ambience_player, 0.0, 2.0)


func _fade_player(player: AudioStreamPlayer, target_db: float, duration: float) -> void:
	if player == null:
		return
	if _ambience_fade_tween != null and _ambience_fade_tween.is_valid():
		_ambience_fade_tween.kill()
	_ambience_fade_tween = create_tween()
	_ambience_fade_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_ambience_fade_tween.tween_property(player, "volume_db", target_db, duration)


func _build_bgm() -> void:
	if ResourceLoader.exists(EXTERNAL_BGM_PATH):
		var loaded: Resource = load(EXTERNAL_BGM_PATH)
		if loaded is AudioStream:
			_external_bgm = loaded as AudioStream
	if _external_bgm != null:
		# 外挂优先：未来放入 bgm_day.ogg 后无需改代码即可替换生成式古琴。
		if _external_bgm is AudioStreamOggVorbis:
			(_external_bgm as AudioStreamOggVorbis).loop = true
		_bgm_player = AudioStreamPlayer.new()
		_bgm_player.name = "BGM_External"
		_bgm_player.bus = BUS_BGM
		_bgm_player.volume_db = -2.0
		_bgm_player.stream = _external_bgm
		add_child(_bgm_player)
		_bgm_player.play()
		return
	for frequency in GUQIN_FREQUENCIES:
		_guqin_notes.append(_synth_guqin(frequency, GUQIN_NOTE_SECONDS))
		# 延迟环长度取整会略微偏音；播放时按目标频率回正，保证五声音阶纯净。
		var period := maxi(2, int(round(float(SAMPLE_RATE) / frequency)))
		_guqin_tuning.append(frequency * (float(period) + 0.5) / float(SAMPLE_RATE))
	for i in range(GUQIN_VOICES):
		var player := AudioStreamPlayer.new()
		player.name = "BGM_Guqin_%02d" % i
		player.bus = BUS_BGM
		player.volume_db = -4.0
		add_child(player)
		_guqin_players.append(player)
	_music_timer = _rng.randf_range(0.8, 1.6)


func set_music_mood(mood: StringName) -> void:
	## menu / day / night / tense：夜守与高压波次压低音域并收紧间隔。
	if mood == _music_mood:
		return
	_music_mood = mood
	_music_timer = minf(_music_timer, 0.9)


func _process(delta: float) -> void:
	if OS.has_feature("web") and not _unlocked:
		return
	if _external_bgm != null or _guqin_players.is_empty() or _muted:
		return
	_music_timer -= delta
	if _music_timer > 0.0:
		return
	_pluck_guqin()
	_music_timer = _next_music_interval()


func _pluck_guqin() -> void:
	var cfg: Dictionary = _music_config()
	var low := int(cfg.get("low", 0))
	var high := maxi(low, int(cfg.get("high", GUQIN_FREQUENCIES.size() - 1)))
	var first := _rng.randi_range(low, high)
	var velocity := _rng.randf_range(0.45, 0.95)
	_play_guqin_note(first, velocity, false)
	var chord_value: Variant = cfg.get("chord", 0.10)
	if _rng.randf() >= float(chord_value):
		return
	# 偶尔加一枚高八度泛音或邻近音，形成留白里的轻微和弦。
	var second := mini(high, first + _rng.randi_range(2, 4))
	if second <= first:
		second = maxi(low, first - 2)
	var delay := _rng.randf_range(0.14, 0.32)
	var tween := create_tween()
	tween.tween_interval(delay)
	tween.tween_callback(_play_guqin_note.bind(second, velocity * 0.62, true))


func _play_guqin_note(index: int, velocity: float, harmonic: bool) -> void:
	if _muted or _guqin_notes.is_empty() or _guqin_players.is_empty():
		return
	var cfg: Dictionary = _music_config()
	var gain := float(cfg.get("gain", -4.0))
	var player := _guqin_players[_guqin_next]
	_guqin_next = (_guqin_next + 1) % _guqin_players.size()
	player.stop()
	var note_index := clampi(index, 0, _guqin_notes.size() - 1)
	player.stream = _guqin_notes[note_index]
	player.volume_db = gain + linear_to_db(clampf(velocity, 0.08, 1.0))
	var tuning: float = _guqin_tuning[note_index] if note_index < _guqin_tuning.size() else 1.0
	player.pitch_scale = tuning * (2.0 if harmonic else 1.0)
	player.play()


func _music_config() -> Dictionary:
	match _music_mood:
		&"night":
			return {"low": 0, "high": 4, "gap": Vector2(1.6, 2.8), "chord": 0.10, "gain": -2.5}
		&"tense":
			return {"low": 0, "high": 3, "gap": Vector2(1.4, 2.4), "chord": 0.06, "gain": -2.0}
		&"day":
			return {"low": 0, "high": 7, "gap": Vector2(1.6, 3.4), "chord": 0.14, "gain": -3.0}
		_:
			return {"low": 1, "high": 7, "gap": Vector2(2.0, 3.4), "chord": 0.10, "gain": -3.5}


func _next_music_interval() -> float:
	var cfg: Dictionary = _music_config()
	var gap_value: Variant = cfg.get("gap", Vector2(2.0, 3.0))
	var gap: Vector2 = gap_value
	return _rng.randf_range(gap.x, gap.y)


# ---------------------------------------------------------------------------
# 播放池与 PCM 烘焙
# ---------------------------------------------------------------------------
func _build_players() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFX_%02d" % i
		player.bus = BUS_SFX
		player.volume_db = -4.0
		add_child(player)
		_players.append(player)


func _build_streams() -> void:
	_streams[&"silence"] = _make_wav(_silent_samples(512), false)
	_streams[&"ambience_water"] = _synth_ambience()
	_streams[&"ui_click"] = _synth_ui_click()
	_streams[&"ui_paper"] = _synth_ui_paper()
	_streams[&"morale_hit_good"] = _synth_morale_hit(true)
	_streams[&"morale_hit_bad"] = _synth_morale_hit(false)
	_streams[&"fog_shift"] = _synth_fog_shift()
	_streams[&"field_warn"] = _synth_field_warn()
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


# ---------------------------------------------------------------------------
# 第 18 轮新增：UI / 士气撞击 / 海雾 / 田险
# ---------------------------------------------------------------------------
func _synth_ui_click() -> AudioStreamWAV:
	## 温润木质轻点：极短双正弦 + 一点低通噪声，0.05s。
	var duration := 0.05
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 78.0) * (1.0 - exp(-t * 700.0))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.45)
		var tone: float = sin(TAU * 760.0 * t) * 0.45 + sin(TAU * 1210.0 * t) * 0.16
		samples[i] = (tone + lowpass * 0.18) * env * 0.42
	return _make_wav(samples)


func _synth_ui_paper() -> AudioStreamWAV:
	## 宣纸翻页：短促高频噪声 + 轻微抖动，0.12s。
	var duration := 0.12
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = minf(1.0, t / 0.008) * exp(-t * 26.0)
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.55)
		var high: float = noise - lowpass
		var flutter: float = 0.55 + 0.45 * absf(sin(TAU * 41.0 * t + 0.6 * sin(TAU * 7.0 * t)))
		var grain := 1.0
		if _rng.randf() < 0.03:
			grain = _rng.randf_range(1.2, 1.9)
		samples[i] = (high * 0.30 + lowpass * 0.10) * env * flutter * grain * 0.55
	var peak := 0.0
	for i in range(count):
		peak = maxf(peak, absf(samples[i]))
	if peak > 0.0001:
		var gain := 0.20 / peak
		for i in range(count):
			samples[i] *= gain
	return _make_wav(samples)


func _synth_morale_hit(good: bool) -> AudioStreamWAV:
	## 清亮五音短击 / 低沉木梆闷响，0.18s；与士气白条同时发声。
	var duration := 0.18
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		if good:
			var env: float = exp(-t * 24.0) * (1.0 - exp(-t * 500.0))
			var tone: float = sin(TAU * 880.0 * t) * 0.30
			tone += sin(TAU * 1318.51 * t) * 0.12
			tone += sin(TAU * 1760.0 * t) * 0.05
			var t2: float = t - 0.045
			if t2 > 0.0:
				var env2: float = exp(-t2 * 28.0) * (1.0 - exp(-t2 * 600.0))
				tone += (sin(TAU * 1174.66 * t2) * 0.18 + sin(TAU * 1760.0 * t2) * 0.06) * env2
			samples[i] = tone * env * 0.55
		else:
			var p: float = clampf(t / duration, 0.0, 1.0)
			var env: float = exp(-t * 20.0) * (1.0 - exp(-t * 260.0))
			var noise := _rng.randf_range(-1.0, 1.0)
			lowpass = lerpf(lowpass, noise, 0.10)
			var knock: float = sin(TAU * (138.0 - 42.0 * p) * t) * 0.50 + lowpass * 0.35
			samples[i] = knock * env * 0.55
	return _make_wav(samples)


func _synth_fog_shift() -> AudioStreamWAV:
	## 柔和长风：慢起慢落的低通噪声，0.75s。
	var duration := 0.75
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	var lowpass2 := 0.0
	var peak := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var p: float = clampf(t / duration, 0.0, 1.0)
		var env: float = sin(p * PI) * (1.0 - 0.25 * p)
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.035)
		lowpass2 = lerpf(lowpass2, lowpass, 0.08)
		var gust: float = 0.55 + 0.45 * sin(TAU * 1.1 * t + 0.4)
		samples[i] = (lowpass2 * 2.1 + (lowpass - lowpass2) * 0.4) * env * gust * 0.34
		peak = maxf(peak, absf(samples[i]))
	if peak > 0.0001:
		var gain := 0.42 / peak
		for i in range(count):
			samples[i] *= gain
	return _make_wav(samples)


func _synth_field_warn() -> AudioStreamWAV:
	## 干木敲击：短促、克制，0.12s。
	var duration := 0.12
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var lowpass := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 55.0) * (1.0 - exp(-t * 800.0))
		var noise := _rng.randf_range(-1.0, 1.0)
		lowpass = lerpf(lowpass, noise, 0.40)
		var tone: float = sin(TAU * 420.0 * t) * 0.42 + sin(TAU * 635.0 * t) * 0.18
		samples[i] = (tone + lowpass * 0.16) * env * 0.52
	return _make_wav(samples)


# ---------------------------------------------------------------------------
# 第 18 轮新增：4s 无缝流水环境音与 Karplus-Strong 古琴
# ---------------------------------------------------------------------------
func _synth_ambience() -> AudioStreamWAV:
	## 4.0s 柔和水流 + 极轻风声；首尾各 0.25s 交叉淡化后裁剪，循环无接缝。
	var duration := 4.0
	var count := int(duration * SAMPLE_RATE)
	var fade := int(0.25 * SAMPLE_RATE)
	var total := count + fade
	var samples := PackedFloat32Array()
	samples.resize(total)
	var water_lp := 0.0
	var water_lp2 := 0.0
	var wind_lp := 0.0
	var wind_lp2 := 0.0
	var soft_lp := 0.0
	for i in range(total):
		var t := float(i) / float(SAMPLE_RATE)
		var noise := _rng.randf_range(-1.0, 1.0)
		# 水流：中低频噪声主体 + 少量高频水花，慢速起伏避免机械循环感。
		water_lp = lerpf(water_lp, noise, 0.22)
		water_lp2 = lerpf(water_lp2, water_lp, 0.35)
		var water_hiss: float = noise - water_lp
		var flow: float = 0.60 + 0.20 * sin(TAU * 0.19 * t) + 0.10 * sin(TAU * 0.43 * t + 1.3)
		var water: float = water_lp2 * 0.70 + water_hiss * 0.045
		# 风：更低通的缓慢起伏，只作为极轻底噪。
		wind_lp = lerpf(wind_lp, noise, 0.06)
		wind_lp2 = lerpf(wind_lp2, wind_lp, 0.12)
		var air: float = noise - wind_lp
		var gust: float = 0.55 + 0.45 * sin(TAU * 0.11 * t + 0.7)
		var raw: float = water * flow * 0.55 + wind_lp2 * gust * 2.2 + air * gust * 0.012
		# 末级约 4.5 kHz 低通，削掉刺耳高频，只留柔和的水气。
		soft_lp = lerpf(soft_lp, raw, 0.72)
		samples[i] = soft_lp
	# 尾段与头段交叉淡化：循环点从 samples[count] 自然接回 samples[0]。
	for i in range(fade):
		var weight := float(i) / float(fade)
		samples[i] = lerpf(samples[count + i], samples[i], weight)
	samples.resize(count)
	var mean := 0.0
	for i in range(count):
		mean += samples[i]
	mean /= float(count)
	var peak := 0.0
	for i in range(count):
		samples[i] -= mean
		peak = maxf(peak, absf(samples[i]))
	if peak > 0.0001:
		var gain := 0.42 / peak
		for i in range(count):
			samples[i] *= gain
	return _make_wav(samples, true)


func _synth_guqin(frequency: float, duration: float) -> AudioStreamWAV:
	## Karplus-Strong 拨弦：噪声激励 + 延迟环低通，得到温润、带自然余韵的古琴音。
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var period := maxi(2, int(round(float(SAMPLE_RATE) / maxf(20.0, frequency))))
	var buffer := PackedFloat32Array()
	buffer.resize(period)
	var excitation_lp := 0.0
	var excitation_mean := 0.0
	for i in range(period):
		excitation_lp = lerpf(excitation_lp, _rng.randf_range(-1.0, 1.0), 0.55)
		buffer[i] = excitation_lp
		excitation_mean += excitation_lp
	excitation_mean /= float(period)
	for i in range(period):
		buffer[i] -= excitation_mean
	var idx := 0
	var previous := 0.0
	var body := 0.0
	var decay := pow(0.02, 1.0 / float(count))
	var attack_samples := mini(64, count)
	var tail_samples := mini(256, count)
	for i in range(count):
		var current := buffer[idx]
		var filtered := (current + previous) * 0.5
		previous = current
		buffer[idx] = filtered * decay
		idx = (idx + 1) % period
		# 输出再低通一次，削掉拨弦的毛刺，贴近古琴的温润木声。
		body = lerpf(body, current, 0.55)
		var attack: float = 1.0 if i >= attack_samples else float(i) / float(attack_samples)
		var tail: float = 1.0 if i < count - tail_samples else float(count - i) / float(tail_samples)
		samples[i] = body * attack * tail
	var peak := 0.0
	for i in range(count):
		peak = maxf(peak, absf(samples[i]))
	if peak > 0.0001:
		var gain := 0.52 / peak
		for i in range(count):
			samples[i] *= gain
	return _make_wav(samples)
