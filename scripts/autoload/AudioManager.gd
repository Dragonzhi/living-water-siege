extends Node
## 预加载 OGG Vorbis 音频引擎：2 首无缝循环国风 BGM + 1 条 28s 护城河流水环境 + 23 个 44.1kHz 实录混音音效。
## 三轨总线（BGM / Ambience / SFX）独立挂载滤波与混音；Web 端首次点击/按键解锁后自动淡入。

const POOL_SIZE: int = 16

const BUS_MASTER := &"Master"
const BUS_BGM := &"BGM"
const BUS_AMBIENCE := &"Ambience"
const BUS_SFX := &"SFX"

const CLEAR_CUTOFF_HZ: float = 18000.0
const MUFFLE_CUTOFF_HZ: float = 1100.0
const SFX_DEDUP_MS: int = 60

const BGM_STREAMS := {
	&"bgm_calm": preload("res://assets/audio/bgm_calm.ogg"),
	&"bgm_tense": preload("res://assets/audio/bgm_tense.ogg"),
}

const AMB_RIVER_STREAM := preload("res://assets/audio/amb_river.ogg")

const SFX_STREAMS := {
	&"surge_1": preload("res://assets/audio/sfx_gate_surge_1.ogg"),
	&"surge_2": preload("res://assets/audio/sfx_gate_surge_2.ogg"),
	&"surge_3": preload("res://assets/audio/sfx_gate_surge_3.ogg"),
	&"gate_thud": preload("res://assets/audio/sfx_gate_thud.ogg"),
	&"gate_open": preload("res://assets/audio/sfx_valve_open.ogg"),
	&"gate_close": preload("res://assets/audio/sfx_valve_close.ogg"),
	&"culvert": preload("res://assets/audio/sfx_culvert.ogg"),
	&"ship_sink": preload("res://assets/audio/sfx_ship_sink.ogg"),
	&"gate_ram": preload("res://assets/audio/sfx_gate_ram.ogg"),
	&"fire_arrow": preload("res://assets/audio/sfx_fire_arrow.ogg"),
	&"fire": preload("res://assets/audio/sfx_fire_burn.ogg"),
	&"steam": preload("res://assets/audio/sfx_water_extinguish.ogg"),
	&"horn": preload("res://assets/audio/sfx_horn.ogg"),
	&"oar_warning": preload("res://assets/audio/sfx_oar_warning.ogg"),
	&"morale_drop": preload("res://assets/audio/sfx_morale_drop.ogg"),
	&"morale_rise": preload("res://assets/audio/sfx_morale_rise.ogg"),
	&"field_warn": preload("res://assets/audio/sfx_field_warn.ogg"),
	&"fog_shift": preload("res://assets/audio/sfx_fog_shift.ogg"),
	&"skill": preload("res://assets/audio/sfx_skill.ogg"),
	&"victory": preload("res://assets/audio/sfx_victory.ogg"),
	&"defeat": preload("res://assets/audio/sfx_defeat.ogg"),
	&"ui_click": preload("res://assets/audio/sfx_ui_click.ogg"),
	&"ui_paper": preload("res://assets/audio/sfx_ui_paper.ogg"),
}

## UI 轻点、翻页与士气流光撞击不参与 60ms 去重，保证连续交互与多田同步反馈不丢失。
const DEDUP_EXEMPT_KEYS := {
	&"ui_click": true,
	&"ui_paper": true,
	&"morale_drop": true,
	&"morale_rise": true,
}

## 战斗与水网音效叠加微随机音高（0.95~1.05）与音量（-1.5~0.0 dB），避免连发机械感。
const VARIATION_KEYS := {
	&"gate_open": true,
	&"gate_close": true,
	&"gate_thud": true,
	&"surge_1": true,
	&"surge_2": true,
	&"surge_3": true,
	&"ship_sink": true,
	&"gate_ram": true,
	&"fire_arrow": true,
	&"fire": true,
	&"steam": true,
	&"culvert": true,
	&"oar_warning": true,
}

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

var _bgm_players: Array[AudioStreamPlayer] = []
var _bgm_active_index: int = 0
var _bgm_fade_tween: Tween = null
var _current_bgm_key: StringName = &""
var _pending_bgm_key: StringName = &"bgm_calm"
var _music_mood: StringName = &"menu"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 20261202
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		_muted = bool(game_state.settings.get("muted", false))
	_setup_buses()
	_load_streams()
	_build_players()
	_build_ambience()
	_build_bgm_players()
	_apply_master_mute()
	# Web 端等首次手势解锁后再启动环境音与 BGM，确保淡入从可听状态开始。
	if not OS.has_feature("web"):
		_unlocked = true
		_start_ambience()
		play_bgm(_track_for_mood(_music_mood), 1.2)


func unlock() -> void:
	if _unlocked:
		return
	_unlocked = true
	_start_ambience()
	play_bgm(_pending_bgm_key if _pending_bgm_key != &"" else _track_for_mood(_music_mood), 1.2)


func is_unlocked() -> bool:
	return _unlocked


func _exit_tree() -> void:
	for player in _players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_players.clear()
	if _ambience_fade_tween != null and _ambience_fade_tween.is_valid():
		_ambience_fade_tween.kill()
	if _bgm_fade_tween != null and _bgm_fade_tween.is_valid():
		_bgm_fade_tween.kill()
	if _muffle_tween != null and _muffle_tween.is_valid():
		_muffle_tween.kill()
	if _ambience_player != null and is_instance_valid(_ambience_player):
		_ambience_player.stop()
		_ambience_player.stream = null
	for player in _bgm_players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_bgm_players.clear()
	_streams.clear()


func set_muted(value: bool) -> void:
	_muted = value
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		game_state.settings["muted"] = value
		game_state.save_profile()
	_apply_master_mute()
	if _muted:
		for player in _players:
			player.stop()


func is_muted() -> bool:
	return _muted


func play(key: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if _muted or _players.is_empty():
		return
	var stream: AudioStream = _streams.get(key)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	if not DEDUP_EXEMPT_KEYS.has(key):
		var last := int(_last_play_ms.get(key, -SFX_DEDUP_MS * 4))
		if now - last < SFX_DEDUP_MS:
			return
	_last_play_ms[key] = now
	if VARIATION_KEYS.has(key):
		pitch *= _rng.randf_range(0.95, 1.05)
		volume_db += _rng.randf_range(-1.5, 0.0)
	var player: AudioStreamPlayer = _players[_next_player]
	for offset in range(_players.size()):
		var idx := (_next_player + offset) % _players.size()
		if not _players[idx].playing:
			player = _players[idx]
			_next_player = (idx + 1) % _players.size()
			break
	if player.playing:
		_next_player = (_next_player + 1) % _players.size()
	player.stop()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.play()


func play_gate_toggle(open: bool) -> void:
	play(&"gate_open" if open else &"gate_close", -5.0, 1.0)


func play_gate_thud() -> void:
	## 水压不足：沉闷木石顿挫声，不伴随开闸水声。
	play(&"gate_thud", -3.5, 1.0)


func play_surge(tier: int = 3) -> void:
	if tier >= 3:
		play(&"surge_3", -1.5, 1.0)
	elif tier == 2:
		play(&"surge_2", -3.0, 1.0)
	else:
		play(&"surge_1", -4.5, 1.0)


func play_surge_weak() -> void:
	play(&"gate_thud", -5.0, 0.90)


func play_ship_sink() -> void:
	play(&"ship_sink", -2.0, 1.0)


func play_culvert() -> void:
	play(&"culvert", -5.5, 1.0)


func play_horn() -> void:
	play(&"horn", -1.5, 1.0)


func play_chime(good: bool = true) -> void:
	play(&"morale_drop" if good else &"field_warn", -4.5 if good else -5.5, 1.0)


func play_steam() -> void:
	play(&"steam", -6.0, 1.0)


func play_fire() -> void:
	play(&"fire", -6.0, 1.0)


func play_fire_arrow() -> void:
	play(&"fire_arrow", -5.5, 1.0)


func play_oar_warning() -> void:
	play(&"oar_warning", -8.5, 1.0)


func play_gate_ram() -> void:
	play(&"gate_ram", -3.5, 1.0)


func play_skill() -> void:
	play(&"skill", -1.5, 1.0)


func play_victory() -> void:
	play(&"victory", -1.5, 1.0)


func play_defeat() -> void:
	play(&"defeat", -1.5, 1.0)


func play_tide(high: bool) -> void:
	play(&"horn", -11.0, 1.22 if high else 0.84)


func play_ui_click() -> void:
	play(&"ui_click", -8.0, 1.0)


func play_ui_paper() -> void:
	play(&"ui_paper", -8.5, 1.0)


func play_morale_hit(morale_up: bool) -> void:
	## morale_up=true 表示敌军士气回升（低沉战鼓/木梆）；false 表示敌军士气受挫（清亮泛音/编钟）。
	play(&"morale_rise" if morale_up else &"morale_drop", -4.5, 1.0)


func play_fog_shift() -> void:
	play(&"fog_shift", -6.5, 1.0)


func play_field_warn() -> void:
	play(&"field_warn", -6.0, 1.0)


# ---------------------------------------------------------------------------
# 总线、滤波与静音
# ---------------------------------------------------------------------------
func _setup_buses() -> void:
	## 总线已由 default_bus_layout.tres 在引擎启动时创建；运行时只做兜底。
	## 不能依赖 add_bus()：Godot 4.3–4.7 Web 会因此打乱 JS bus 数组，
	## 把 Master 的 send 指向错误总线并断开输出，造成全部 sample 播放静音。
	_ensure_bus(BUS_BGM, -7.5, true)
	_ensure_bus(BUS_AMBIENCE, -10.0, true)
	_ensure_bus(BUS_SFX, 0.0, false)
	_bgm_filter = _find_lowpass(BUS_BGM)
	_ambience_filter = _find_lowpass(BUS_AMBIENCE)


func _ensure_bus(bus_name: StringName, volume_db: float, with_lowpass: bool) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		index = AudioServer.bus_count
		if OS.has_feature("web"):
			# Godot 4.3–4.7 Web 的运行时 add_bus() 会打乱 JS bus 数组，
			# 使 Master 的 send 指向错误总线并断开输出，所有 sample 播放静音。
			# 直接扩 bus_count 可避开 Bus.addAt(-1)；总线正常情况下由
			# default_bus_layout.tres 在引擎启动时创建，这里仅作兜底。
			AudioServer.bus_count = index + 1
			AudioServer.set_bus_name(index, bus_name)
		else:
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
# 环境音与双轨交叉淡化 BGM
# ---------------------------------------------------------------------------
func _build_ambience() -> void:
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbienceRiver"
	_ambience_player.bus = BUS_AMBIENCE
	_ambience_player.volume_db = -60.0
	add_child(_ambience_player)
	var amb_stream: AudioStream = AMB_RIVER_STREAM
	if amb_stream is AudioStreamOggVorbis:
		(amb_stream as AudioStreamOggVorbis).loop = true
	_ambience_player.stream = amb_stream


func _start_ambience() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _ambience_started or _ambience_player == null or _ambience_player.stream == null:
		return
	_ambience_started = true
	_ambience_player.volume_db = -60.0
	_ambience_player.play()
	_fade_ambience(0.0, 2.0)


func _fade_ambience(target_db: float, duration: float) -> void:
	if _ambience_player == null:
		return
	if _ambience_fade_tween != null and _ambience_fade_tween.is_valid():
		_ambience_fade_tween.kill()
	_ambience_fade_tween = create_tween()
	_ambience_fade_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_ambience_fade_tween.tween_property(_ambience_player, "volume_db", target_db, duration)


func _build_bgm_players() -> void:
	for i in range(2):
		var player := AudioStreamPlayer.new()
		player.name = "BGM_%d" % i
		player.bus = BUS_BGM
		player.volume_db = -60.0
		add_child(player)
		_bgm_players.append(player)


func _normalize_bgm_key(track_key: StringName) -> StringName:
	match track_key:
		&"calm", &"bgm_calm":
			return &"bgm_calm"
		&"tense", &"night", &"bgm_tense":
			return &"bgm_tense"
		_:
			return &"bgm_calm"


func _track_for_mood(mood: StringName) -> StringName:
	match mood:
		&"night", &"tense", &"fog", &"endless":
			return &"bgm_tense"
		_:
			return &"bgm_calm"


func set_music_mood(mood: StringName) -> void:
	## menu / day -> bgm_calm；night / tense / fog / endless -> bgm_tense。
	_music_mood = mood
	play_bgm(_track_for_mood(mood), 1.2)


func play_bgm(track_key: StringName, fade_sec: float = 1.2) -> void:
	var resolved := _normalize_bgm_key(track_key)
	_pending_bgm_key = resolved
	if DisplayServer.get_name() == "headless":
		_current_bgm_key = resolved
		return
	if OS.has_feature("web") and not _unlocked:
		return
	if _bgm_players.size() < 2:
		return
	if resolved == _current_bgm_key and _bgm_players[_bgm_active_index].playing:
		return
	var stream: AudioStream = BGM_STREAMS.get(resolved) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true

	var outgoing := _bgm_players[_bgm_active_index]
	var next_idx := 1 - _bgm_active_index
	var incoming := _bgm_players[next_idx]
	_bgm_active_index = next_idx
	_current_bgm_key = resolved

	if _bgm_fade_tween != null and _bgm_fade_tween.is_valid():
		_bgm_fade_tween.kill()

	incoming.stop()
	incoming.stream = stream
	incoming.volume_db = -60.0 if fade_sec > 0.05 else 0.0
	incoming.play()

	if fade_sec <= 0.05:
		outgoing.stop()
		outgoing.volume_db = -60.0
		return

	_bgm_fade_tween = create_tween()
	_bgm_fade_tween.set_parallel(true)
	_bgm_fade_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_bgm_fade_tween.tween_property(incoming, "volume_db", 0.0, fade_sec)
	if outgoing.playing:
		_bgm_fade_tween.tween_property(outgoing, "volume_db", -60.0, fade_sec)
		_bgm_fade_tween.chain().tween_callback(outgoing.stop)


# ---------------------------------------------------------------------------
# SFX 资源与播放池
# ---------------------------------------------------------------------------
func _build_players() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFX_%02d" % i
		player.bus = BUS_SFX
		player.volume_db = 0.0
		add_child(player)
		_players.append(player)


func _load_streams() -> void:
	_streams.clear()
	for key in SFX_STREAMS:
		var stream: AudioStream = SFX_STREAMS[key] as AudioStream
		if stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = false
		_streams[key] = stream
