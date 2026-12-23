extends Node

# SfxManager Autoload ("*res://autoloads/sfx_manager.gd")
# Pooled UI & 3D spatial sound effects player with automatic .wav loading,
# raw RIFF PCM fallback (pre-import), synthesized AudioStreamWAV fallback,
# optional Co-op 3D RPC broadcast, and clean WASAPI shutdown on exit.

signal sfx_played(sfx_id: String, is_3d: bool, world_pos: Vector3)

const BUS_SFX: String = "SFX"
const BUS_AMBIENCE: String = "Ambience"
const SFX_DIR: String = "res://assets/audio/sfx/"
const UI_POOL_SIZE: int = 8
const SPATIAL_POOL_SIZE: int = 16
const SYNTH_MIX_RATE: int = 22050

var master_volume_linear: float = 1.0
var sfx_volume_linear: float = 1.0
var ambience_volume_linear: float = 1.0
var play_count: int = 0
var last_played_sfx_id: String = ""

var _stream_cache: Dictionary = {}
var _ui_pool: Array[AudioStreamPlayer] = []
var _spatial_pool: Array[AudioStreamPlayer3D] = []
var _ui_cursor: int = 0
var _spatial_cursor: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _shutting_down: bool = false


func _ready() -> void:
	_rng.randomize()
	_ensure_sfx_bus()
	_ensure_ambience_bus()
	_build_pools()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		safe_shutdown_sfx()


func _exit_tree() -> void:
	safe_shutdown_sfx()


func _ensure_sfx_bus() -> int:
	var idx: int = AudioServer.get_bus_index(BUS_SFX)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, BUS_SFX)
		AudioServer.set_bus_send(idx, "Master")
	return idx


func _ensure_ambience_bus() -> int:
	var idx: int = AudioServer.get_bus_index(BUS_AMBIENCE)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, BUS_AMBIENCE)
		AudioServer.set_bus_send(idx, "Master")
	return idx


func _build_pools() -> void:
	if not _ui_pool.is_empty():
		return
	for i: int in range(UI_POOL_SIZE):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.name = "UISfxPlayer_%d" % i
		p.bus = BUS_SFX
		add_child(p)
		_ui_pool.append(p)
	for i: int in range(SPATIAL_POOL_SIZE):
		var p3d: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		p3d.name = "SpatialSfxPlayer3D_%d" % i
		p3d.bus = BUS_SFX
		p3d.max_distance = 38.0
		p3d.unit_size = 5.5
		p3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p3d)
		_spatial_pool.append(p3d)


func safe_shutdown_sfx() -> void:
	if _shutting_down:
		return
	_shutting_down = true
	for p: AudioStreamPlayer in _ui_pool:
		if p != null and is_instance_valid(p):
			p.stop()
	for p3d: AudioStreamPlayer3D in _spatial_pool:
		if p3d != null and is_instance_valid(p3d):
			p3d.stop()
	AudioServer.lock()
	var sfx_idx: int = AudioServer.get_bus_index(BUS_SFX)
	if sfx_idx >= 0:
		AudioServer.set_bus_mute(sfx_idx, true)
	var amb_idx: int = AudioServer.get_bus_index(BUS_AMBIENCE)
	if amb_idx >= 0:
		AudioServer.set_bus_mute(amb_idx, true)
	AudioServer.unlock()


func set_master_volume_linear(val: float) -> void:
	master_volume_linear = clampf(val, 0.0, 1.5)
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		if master_volume_linear <= 0.001:
			AudioServer.set_bus_volume_db(master_idx, -80.0)
			AudioServer.set_bus_mute(master_idx, true)
		else:
			AudioServer.set_bus_mute(master_idx, false)
			AudioServer.set_bus_volume_db(master_idx, linear_to_db(master_volume_linear))


func get_master_volume_linear() -> float:
	return master_volume_linear


func set_sfx_volume_linear(val: float) -> void:
	sfx_volume_linear = clampf(val, 0.0, 1.5)
	var sfx_idx: int = _ensure_sfx_bus()
	if sfx_idx >= 0:
		if sfx_volume_linear <= 0.001:
			AudioServer.set_bus_volume_db(sfx_idx, -80.0)
			AudioServer.set_bus_mute(sfx_idx, true)
		else:
			AudioServer.set_bus_mute(sfx_idx, false)
			AudioServer.set_bus_volume_db(sfx_idx, linear_to_db(sfx_volume_linear))


func get_sfx_volume_linear() -> float:
	return sfx_volume_linear


func set_ambience_volume_linear(val: float) -> void:
	ambience_volume_linear = clampf(val, 0.0, 1.5)
	var amb_idx: int = _ensure_ambience_bus()
	if amb_idx >= 0:
		if ambience_volume_linear <= 0.001:
			AudioServer.set_bus_volume_db(amb_idx, -80.0)
			AudioServer.set_bus_mute(amb_idx, true)
		else:
			AudioServer.set_bus_mute(amb_idx, false)
			AudioServer.set_bus_volume_db(amb_idx, linear_to_db(ambience_volume_linear))


func get_ambience_volume_linear() -> float:
	return ambience_volume_linear


func has_sfx(sfx_id: String) -> bool:
	if sfx_id.is_empty():
		return false
	return get_stream(sfx_id) != null


func get_stream(sfx_id: String) -> AudioStream:
	if sfx_id.is_empty():
		return null
	var clean_id: String = sfx_id.trim_suffix(".wav")
	if _stream_cache.has(clean_id):
		return _stream_cache[clean_id] as AudioStream

	var wav_path: String = SFX_DIR + clean_id + ".wav"
	var stream: AudioStream = null

	if ResourceLoader.exists(wav_path):
		var loaded: Resource = load(wav_path)
		if loaded is AudioStream:
			stream = loaded as AudioStream

	if stream == null and FileAccess.file_exists(wav_path):
		stream = _load_raw_pcm_wav_file(wav_path)

	if stream == null:
		stream = _synthesize_fallback_stream(clean_id)

	_stream_cache[clean_id] = stream
	return stream


func play_ui(sfx_id: String, vol_db: float = 0.0) -> void:
	if _shutting_down or sfx_id.is_empty():
		return
	var stream: AudioStream = get_stream(sfx_id)
	if stream == null:
		return
	play_count += 1
	last_played_sfx_id = sfx_id.trim_suffix(".wav")
	sfx_played.emit(last_played_sfx_id, false, Vector3.ZERO)

	if DisplayServer.get_name() == "headless" or _ui_pool.is_empty():
		return
	var player: AudioStreamPlayer = _ui_pool[_ui_cursor % _ui_pool.size()]
	_ui_cursor = (_ui_cursor + 1) % _ui_pool.size()
	if player != null and is_instance_valid(player):
		player.stop()
		player.stream = stream
		player.volume_db = vol_db
		player.pitch_scale = 1.0
		player.play()


func play_3d(
	sfx_id: String,
	pos: Vector3,
	vol_db: float = 0.0,
	pitch_jitter: float = 0.06,
	sync_rpc: bool = false
) -> void:
	if _shutting_down or sfx_id.is_empty():
		return
	_play_3d_local(sfx_id, pos, vol_db, pitch_jitter)
	if (
		sync_rpc
		and NetworkManager != null
		and NetworkManager.is_online_multiplayer
		and is_inside_tree()
		and multiplayer.multiplayer_peer != null
	):
		_rpc_play_3d_remote.rpc(sfx_id, pos, vol_db, pitch_jitter)


func play_surface_footstep(
	surface_kind: String,
	pos: Vector3,
	is_sprinting: bool = false,
	is_crouching: bool = false,
	sync_rpc: bool = false
) -> void:
	var clean_surf: String = surface_kind.strip_edges().to_lower()
	var sfx_id: String = "step_concrete"
	if clean_surf in ["metal", "steel", "van", "team_van", "ramp"]:
		sfx_id = "step_metal"
	elif clean_surf in ["wood", "plank", "planks", "floor_wood", "interior_wood"]:
		sfx_id = "step_wood"
	elif clean_surf in ["grass", "lawn", "turf", "foliage", "bush"]:
		sfx_id = "step_grass"
	var vol_db: float = -8.5 if is_crouching else (-1.0 if is_sprinting else -4.2)
	var jitter: float = 0.06 if is_crouching else (0.11 if is_sprinting else 0.08)
	play_3d(sfx_id, pos, vol_db, jitter, sync_rpc)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_play_3d_remote(
	sfx_id: String,
	pos: Vector3,
	vol_db: float,
	pitch_jitter: float
) -> void:
	_play_3d_local(sfx_id, pos, vol_db, pitch_jitter)


func _play_3d_local(
	sfx_id: String,
	pos: Vector3,
	vol_db: float,
	pitch_jitter: float
) -> void:
	if _shutting_down or sfx_id.is_empty():
		return
	var stream: AudioStream = get_stream(sfx_id)
	if stream == null:
		return
	play_count += 1
	last_played_sfx_id = sfx_id.trim_suffix(".wav")
	sfx_played.emit(last_played_sfx_id, true, pos)

	if DisplayServer.get_name() == "headless" or _spatial_pool.is_empty():
		return
	var p3d: AudioStreamPlayer3D = _spatial_pool[_spatial_cursor % _spatial_pool.size()]
	_spatial_cursor = (_spatial_cursor + 1) % _spatial_pool.size()
	if p3d != null and is_instance_valid(p3d) and p3d.is_inside_tree():
		p3d.stop()
		p3d.global_position = pos
		p3d.stream = stream
		p3d.volume_db = vol_db
		var jitter: float = clampf(pitch_jitter, 0.0, 0.35)
		p3d.pitch_scale = 1.0 + _rng.randf_range(-jitter, jitter) if jitter > 0.0 else 1.0
		p3d.play()


func _load_raw_pcm_wav_file(path: String) -> AudioStreamWAV:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.size() < 44:
		return null
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return null
	var channels: int = bytes.decode_u16(22)
	var sample_rate: int = int(bytes.decode_u32(24))
	var bits_per_sample: int = bytes.decode_u16(34)

	var cursor: int = 12
	var pcm_data: PackedByteArray = PackedByteArray()
	while cursor + 8 <= bytes.size():
		var chunk_id: String = bytes.slice(cursor, cursor + 4).get_string_from_ascii()
		var chunk_size: int = int(bytes.decode_u32(cursor + 4))
		cursor += 8
		if chunk_id == "data":
			var end_idx: int = mini(cursor + chunk_size, bytes.size())
			pcm_data = bytes.slice(cursor, end_idx)
			break
		cursor += chunk_size
	if pcm_data.is_empty():
		return null

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS if bits_per_sample == 16 else AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = maxi(sample_rate, 8000)
	wav.stereo = channels >= 2
	wav.data = pcm_data
	return wav


func _synthesize_fallback_stream(sfx_id: String) -> AudioStreamWAV:
	var duration: float = 0.14
	var base_freq: float = 280.0
	var end_freq: float = 140.0
	var noise_mix: float = 0.25
	var gain: float = 0.45

	if sfx_id.begins_with("step_"):
		duration = 0.09
		base_freq = 135.0 if sfx_id == "step_sprint" else 95.0
		end_freq = 48.0
		noise_mix = 0.45
		gain = 0.35
	elif sfx_id == "shot_barrett":
		duration = 0.38
		base_freq = 160.0
		end_freq = 36.0
		noise_mix = 0.78
		gain = 0.72
	elif sfx_id == "shot_ak47":
		duration = 0.18
		base_freq = 240.0
		end_freq = 65.0
		noise_mix = 0.70
		gain = 0.62
	elif sfx_id == "shot_silenced":
		duration = 0.11
		base_freq = 520.0
		end_freq = 150.0
		noise_mix = 0.55
		gain = 0.35
	elif sfx_id == "police_siren":
		duration = 0.42
		base_freq = 660.0
		end_freq = 920.0
		noise_mix = 0.02
		gain = 0.42
	elif sfx_id == "cash_lever" or sfx_id == "item_pickup" or sfx_id == "ping_mark":
		duration = 0.16
		base_freq = 540.0
		end_freq = 880.0
		noise_mix = 0.05
		gain = 0.40
	elif sfx_id == "ui_click" or sfx_id == "lockpick_tick" or sfx_id == "reload_click":
		duration = 0.06
		base_freq = 920.0
		end_freq = 620.0
		noise_mix = 0.15
		gain = 0.32
	elif sfx_id == "hitmarker_tick":
		duration = 0.045
		base_freq = 1650.0
		end_freq = 980.0
		noise_mix = 0.22
		gain = 0.38
	elif sfx_id == "headshot_ding":
		duration = 0.22
		base_freq = 1480.0
		end_freq = 1520.0
		noise_mix = 0.03
		gain = 0.48
	elif sfx_id == "armor_deflect":
		duration = 0.15
		base_freq = 1120.0
		end_freq = 560.0
		noise_mix = 0.32
		gain = 0.44
	elif sfx_id == "bullet_whiz":
		duration = 0.14
		base_freq = 1850.0
		end_freq = 410.0
		noise_mix = 0.58
		gain = 0.40
	elif sfx_id == "heartbeat_low_hp":
		duration = 0.32
		base_freq = 72.0
		end_freq = 44.0
		noise_mix = 0.04
		gain = 0.50
	elif sfx_id == "pocket_stash":
		duration = 0.11
		base_freq = 460.0
		end_freq = 740.0
		noise_mix = 0.50
		gain = 0.35
	elif sfx_id == "drawer_slide":
		duration = 0.18
		base_freq = 210.0
		end_freq = 320.0
		noise_mix = 0.55
		gain = 0.36
	elif sfx_id == "safe_dial_tick":
		duration = 0.035
		base_freq = 1420.0
		end_freq = 1120.0
		noise_mix = 0.10
		gain = 0.32
	elif sfx_id == "safe_unlock_clunk":
		duration = 0.24
		base_freq = 280.0
		end_freq = 115.0
		noise_mix = 0.26
		gain = 0.52
	elif sfx_id == "wire_spark":
		duration = 0.14
		base_freq = 1360.0
		end_freq = 480.0
		noise_mix = 0.68
		gain = 0.44
	elif sfx_id == "pos_beep" or sfx_id == "camera_beep":
		duration = 0.08
		base_freq = 1180.0 if sfx_id == "pos_beep" else 1560.0
		end_freq = 1180.0 if sfx_id == "pos_beep" else 1480.0
		noise_mix = 0.03
		gain = 0.36
	elif sfx_id == "pos_denied":
		duration = 0.22
		base_freq = 240.0
		end_freq = 165.0
		noise_mix = 0.12
		gain = 0.44
	elif sfx_id == "light_switch_click":
		duration = 0.045
		base_freq = 1320.0
		end_freq = 760.0
		noise_mix = 0.18
		gain = 0.34
	elif sfx_id == "breaker_thunk":
		duration = 0.20
		base_freq = 190.0
		end_freq = 68.0
		noise_mix = 0.34
		gain = 0.54
	elif sfx_id == "gas_hiss":
		duration = 0.36
		base_freq = 1600.0
		end_freq = 920.0
		noise_mix = 0.88
		gain = 0.38
	elif sfx_id == "cash_rain":
		duration = 0.30
		base_freq = 760.0
		end_freq = 1280.0
		noise_mix = 0.24
		gain = 0.45
	elif sfx_id == "summary_stamp":
		duration = 0.19
		base_freq = 175.0
		end_freq = 56.0
		noise_mix = 0.42
		gain = 0.56
	elif sfx_id == "blowtorch_loop":
		duration = 0.28
		base_freq = 440.0
		end_freq = 390.0
		noise_mix = 0.82
		gain = 0.40
	elif sfx_id == "electronics_dent":
		duration = 0.17
		base_freq = 540.0
		end_freq = 190.0
		noise_mix = 0.56
		gain = 0.48
	elif sfx_id == "wrench_repair":
		duration = 0.19
		base_freq = 680.0
		end_freq = 980.0
		noise_mix = 0.28
		gain = 0.45
	elif sfx_id == "arcade_jingle":
		duration = 0.32
		base_freq = 520.0
		end_freq = 1180.0
		noise_mix = 0.04
		gain = 0.46
	elif sfx_id == "smoke_chirp":
		duration = 0.09
		base_freq = 2650.0
		end_freq = 2520.0
		noise_mix = 0.02
		gain = 0.44
	elif sfx_id == "decoy_ring":
		duration = 0.26
		base_freq = 1340.0
		end_freq = 1580.0
		noise_mix = 0.22
		gain = 0.50
	elif sfx_id == "glass_score_trace":
		duration = 0.22
		base_freq = 2200.0
		end_freq = 1850.0
		noise_mix = 0.72
		gain = 0.34
	elif sfx_id == "dog_growl":
		duration = 0.34
		base_freq = 115.0
		end_freq = 82.0
		noise_mix = 0.42
		gain = 0.46
	elif sfx_id == "dog_bark":
		duration = 0.20
		base_freq = 390.0
		end_freq = 175.0
		noise_mix = 0.38
		gain = 0.58
	elif sfx_id == "meat_chomp_sleep":
		duration = 0.28
		base_freq = 260.0
		end_freq = 110.0
		noise_mix = 0.34
		gain = 0.42
	elif sfx_id == "laser_hum_trip":
		duration = 0.26
		base_freq = 1680.0
		end_freq = 640.0
		noise_mix = 0.24
		gain = 0.50
	elif sfx_id == "duffle_zip":
		duration = 0.19
		base_freq = 640.0
		end_freq = 1120.0
		noise_mix = 0.62
		gain = 0.42
	elif sfx_id == "decoder_lock":
		duration = 0.24
		base_freq = 880.0
		end_freq = 1320.0
		noise_mix = 0.06
		gain = 0.46
	elif sfx_id == "interceptor_siren":
		duration = 0.46
		base_freq = 620.0
		end_freq = 980.0
		noise_mix = 0.04
		gain = 0.48
	elif sfx_id == "truck_horn_alarm" or sfx_id == "truck_alarm_horn":
		duration = 0.36
		base_freq = 185.0
		end_freq = 168.0
		noise_mix = 0.18
		gain = 0.56
	elif sfx_id == "spike_tire_blowout" or sfx_id == "tire_blowout":
		duration = 0.32
		base_freq = 310.0
		end_freq = 72.0
		noise_mix = 0.84
		gain = 0.60
	elif sfx_id == "blowtorch_hiss":
		duration = 0.28
		base_freq = 920.0
		end_freq = 680.0
		noise_mix = 0.86
		gain = 0.42
	elif sfx_id == "smoke_chirp_alarm":
		duration = 0.16
		base_freq = 2950.0
		end_freq = 2780.0
		noise_mix = 0.04
		gain = 0.48
	elif sfx_id == "wood_splinter_crack" or sfx_id == "wood_splinter":
		duration = 0.21
		base_freq = 320.0
		end_freq = 92.0
		noise_mix = 0.74
		gain = 0.54
	elif sfx_id == "metallic_safe_thud" or sfx_id == "metal_thud":
		duration = 0.28
		base_freq = 135.0
		end_freq = 42.0
		noise_mix = 0.46
		gain = 0.64
	elif sfx_id == "glass_shard_tinkle" or sfx_id == "glass_tinkle":
		duration = 0.18
		base_freq = 2840.0
		end_freq = 1620.0
		noise_mix = 0.36
		gain = 0.40
	elif sfx_id == "clutter_rattle" or sfx_id == "metal_clatter":
		duration = 0.15
		base_freq = 780.0
		end_freq = 310.0
		noise_mix = 0.48
		gain = 0.42
	elif sfx_id == "jewelry_clink":
		duration = 0.16
		base_freq = 2150.0
		end_freq = 2480.0
		noise_mix = 0.08
		gain = 0.38
	elif sfx_id == "fabric_duffle_thud" or sfx_id == "duffle_thud":
		duration = 0.17
		base_freq = 165.0
		end_freq = 64.0
		noise_mix = 0.56
		gain = 0.45
	elif sfx_id == "bullet_spark" or sfx_id == "ricochet_spark":
		duration = 0.11
		base_freq = 2420.0
		end_freq = 860.0
		noise_mix = 0.44
		gain = 0.42
	elif sfx_id == "ragdoll_body_thud":
		duration = 0.22
		base_freq = 120.0
		end_freq = 46.0
		noise_mix = 0.52
		gain = 0.50
	elif sfx_id == "cardboard_thud":
		duration = 0.16
		base_freq = 155.0
		end_freq = 68.0
		noise_mix = 0.62
		gain = 0.44
	elif sfx_id == "ceramic_clink":
		duration = 0.14
		base_freq = 1680.0
		end_freq = 1240.0
		noise_mix = 0.18
		gain = 0.42
	elif sfx_id == "rubber_cone_thud":
		duration = 0.15
		base_freq = 180.0
		end_freq = 95.0
		noise_mix = 0.40
		gain = 0.40
	elif sfx_id == "trash_bin_clang":
		duration = 0.24
		base_freq = 620.0
		end_freq = 240.0
		noise_mix = 0.50
		gain = 0.50
	elif sfx_id == "van_terminal_boot":
		duration = 0.18
		base_freq = 540.0
		end_freq = 1080.0
		noise_mix = 0.08
		gain = 0.38
	elif sfx_id == "supply_drop_chime":
		duration = 0.22
		base_freq = 760.0
		end_freq = 1140.0
		noise_mix = 0.14
		gain = 0.44
	elif sfx_id == "vehicle_bumper_thud":
		duration = 0.24
		base_freq = 135.0
		end_freq = 44.0
		noise_mix = 0.58
		gain = 0.56
	elif sfx_id == "footstep_metal_deck" or sfx_id == "step_metal":
		duration = 0.11
		base_freq = 480.0
		end_freq = 195.0
		noise_mix = 0.36
		gain = 0.34
	elif sfx_id == "footstep_wood_plank" or sfx_id == "step_wood":
		duration = 0.12
		base_freq = 230.0
		end_freq = 105.0
		noise_mix = 0.42
		gain = 0.34
	elif sfx_id == "footstep_grass_soft" or sfx_id == "step_grass":
		duration = 0.13
		base_freq = 310.0
		end_freq = 140.0
		noise_mix = 0.82
		gain = 0.26
	elif sfx_id == "footstep_asphalt" or sfx_id == "step_concrete":
		duration = 0.10
		base_freq = 290.0
		end_freq = 130.0
		noise_mix = 0.56
		gain = 0.32
	elif sfx_id == "melee_whoosh" or sfx_id == "melee_slash_whoosh":
		duration = 0.18
		base_freq = 420.0
		end_freq = 150.0
		noise_mix = 0.72
		gain = 0.42
	elif sfx_id == "shove_thud" or sfx_id == "shove_tackle":
		duration = 0.20
		base_freq = 175.0
		end_freq = 58.0
		noise_mix = 0.46
		gain = 0.52
	elif sfx_id == "heavy_thwack" or sfx_id == "heavy_impact":
		duration = 0.26
		base_freq = 220.0
		end_freq = 46.0
		noise_mix = 0.54
		gain = 0.62
	elif sfx_id == "backstab_crit" or sfx_id == "ambush_backstab":
		duration = 0.24
		base_freq = 1280.0
		end_freq = 185.0
		noise_mix = 0.32
		gain = 0.56
	elif sfx_id == "phone_fumble" or sfx_id == "call_interrupted":
		duration = 0.22
		base_freq = 1180.0
		end_freq = 540.0
		noise_mix = 0.48
		gain = 0.44
	elif sfx_id == "drone_hum" or sfx_id == "drone_rotor_hum":
		duration = 0.36
		base_freq = 186.0
		end_freq = 192.0
		noise_mix = 0.18
		gain = 0.30
	elif sfx_id == "drone_chirp" or sfx_id == "drone_sonic_chirp":
		duration = 0.22
		base_freq = 1720.0
		end_freq = 3240.0
		noise_mix = 0.06
		gain = 0.46
	elif sfx_id == "pickpocket_zip":
		duration = 0.18
		base_freq = 1480.0
		end_freq = 2420.0
		noise_mix = 0.64
		gain = 0.38
	elif sfx_id == "signal_clone" or sfx_id == "signal_hijack":
		duration = 0.26
		base_freq = 1120.0
		end_freq = 1980.0
		noise_mix = 0.14
		gain = 0.44
	elif sfx_id == "impact_wrench" or sfx_id == "chop_lift_wrench":
		duration = 0.26
		base_freq = 920.0
		end_freq = 580.0
		noise_mix = 0.58
		gain = 0.54
	elif sfx_id == "wire_snip" or sfx_id == "alarm_wire_cut":
		duration = 0.14
		base_freq = 2240.0
		end_freq = 780.0
		noise_mix = 0.44
		gain = 0.46
	elif sfx_id.contains("glass") or sfx_id.contains("door") or sfx_id == "heavy_thud":
		duration = 0.22
		base_freq = 220.0
		end_freq = 55.0
		noise_mix = 0.68
		gain = 0.55

	var sample_count: int = maxi(int(duration * float(SYNTH_MIX_RATE)), 64)
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(sample_count * 2)

	var phase: float = 0.0
	var seed_state: int = absi(sfx_id.hash()) + 1337
	for i: int in range(sample_count):
		var t: float = float(i) / float(sample_count)
		var env: float = pow(1.0 - t, 1.65)
		var freq: float = lerpf(base_freq, end_freq, t)
		phase += TAU * freq / float(SYNTH_MIX_RATE)
		seed_state = int((seed_state * 1103515245 + 12345) & 0x7fffffff)
		var white: float = (float(seed_state % 65536) / 32768.0) - 1.0
		var sample_val: float = (sin(phase) * (1.0 - noise_mix) + white * noise_mix) * env * gain
		var s16: int = clampi(int(round(sample_val * 32767.0)), -32768, 32767)
		pcm.encode_s16(i * 2, s16)

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SYNTH_MIX_RATE
	wav.stereo = false
	wav.data = pcm
	return wav
