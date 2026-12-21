extends Node

# VoiceRadioBus Autoload ("*res://autoloads/voice_radio_bus.gd")
# Real-time Microphone EMA-smoothed RMS dB meter via AudioEffectCapture -> converts loud
# player speech into in-game NoiseBus sound waves, supports Noise Gate offset & [M] Mic Mute,
# 3D Proximity Voice RPCs (idempotent stream registration), Walkie-Talkie (`push_to_radio`),
# and safe WASAPI teardown (`safe_shutdown_audio`) to prevent exit crashes.

signal mic_level_updated(db_level: float, normalized_level: float, is_loud_alert: bool)
signal mic_mute_changed(is_muted: bool)
signal noise_gate_changed(offset_db: float, effective_threshold_db: float)
signal radio_state_changed(peer_id: int, is_transmitting: bool)
signal voice_packet_received(sender_peer_id: int, via_walkie_talkie: bool, speaker_pos: Vector3)

const BUS_SFX: String = "SFX"
const BUS_AMBIENCE: String = "Ambience"
const BUS_VOICE_PROXIMITY: String = "VoiceProximity"
const BUS_RADIO_WALKIE: String = "RadioWalkie"
const BUS_MIC_CAPTURE_MUTED: String = "MicCaptureMuted"

const SILENT_FLOOR_DB: float = -60.0
const WHISPER_SAFE_THRESHOLD_DB: float = -26.0
const SHOUT_MAX_DB: float = -5.0
const EMA_SMOOTHING_TAU: float = 0.15
const MIN_VOICE_NOISE_RADIUS: float = 2.5
const MAX_VOICE_NOISE_RADIUS: float = 18.0
const MIC_NOISE_EMIT_INTERVAL: float = 0.20
const VOICE_SAMPLE_RATE: float = 16000.0
const MAX_PROXIMITY_DISTANCE: float = 22.0

var mic_monitoring_enabled: bool = true
var is_mic_muted: bool = false
var noise_gate_offset_db: float = 0.0
var voice_volume_linear: float = 1.0
var current_mic_db: float = -80.0
var current_mic_normalized: float = 0.0
var current_voice_noise_radius: float = 0.0
var is_speaking_loudly: bool = false
var is_radio_transmitting: bool = false
var local_speaker_position: Vector3 = Vector3.ZERO

var capture_effect: AudioEffectCapture = null
var _mic_stream_player: AudioStreamPlayer = null
var _radio_rx_player: AudioStreamPlayer = null
var _radio_rx_playback: AudioStreamGeneratorPlayback = null
var _peer_proximity_players: Dictionary = {}
var _peer_proximity_playbacks: Dictionary = {}
var _peer_radio_states: Dictionary = {}
var _noise_emit_cooldown: float = 0.0
var _smoothed_rms: float = 0.0
var _audio_shutting_down: bool = false


func _ready() -> void:
	_setup_audio_buses()
	_setup_radio_receiver_player()
	if DisplayServer.get_name() != "headless":
		_setup_hardware_microphone_input()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		safe_shutdown_audio()


func _exit_tree() -> void:
	safe_shutdown_audio()


func _process(delta: float) -> void:
	if _audio_shutting_down:
		return
	_noise_emit_cooldown = maxf(_noise_emit_cooldown - delta, 0.0)
	_poll_mic_mute_hotkey()
	_poll_radio_ptt_input()
	if mic_monitoring_enabled and capture_effect != null:
		_poll_audio_capture_buffer(delta)


func safe_shutdown_audio() -> void:
	if _audio_shutting_down:
		return
	_audio_shutting_down = true
	mic_monitoring_enabled = false
	is_radio_transmitting = false
	is_speaking_loudly = false
	set_process(false)

	_radio_rx_playback = null
	_peer_proximity_playbacks.clear()

	# Stop active playbacks WITHOUT nulling .stream or removing bus effects mid-mix,
	# keeping stream Refs valid while WASAPI drains its current mix callback.
	if _mic_stream_player != null and is_instance_valid(_mic_stream_player):
		_mic_stream_player.stop()

	if _radio_rx_player != null and is_instance_valid(_radio_rx_player):
		_radio_rx_player.stop()

	for p_key: Variant in _peer_proximity_players.keys():
		var node_obj: Variant = _peer_proximity_players[p_key]
		if node_obj != null and is_instance_valid(node_obj) and node_obj is AudioStreamPlayer3D:
			var p3d: AudioStreamPlayer3D = node_obj as AudioStreamPlayer3D
			p3d.stop()
	_peer_proximity_players.clear()

	AudioServer.lock()
	for bus_name: String in [BUS_MIC_CAPTURE_MUTED, BUS_VOICE_PROXIMITY, BUS_RADIO_WALKIE, BUS_AMBIENCE]:
		var b_idx: int = AudioServer.get_bus_index(bus_name)
		if b_idx >= 0:
			AudioServer.set_bus_mute(b_idx, true)
			for eff_i: int in range(AudioServer.get_bus_effect_count(b_idx)):
				AudioServer.set_bus_effect_enabled(b_idx, eff_i, false)
	if capture_effect != null:
		capture_effect.clear_buffer()
	AudioServer.unlock()
	capture_effect = null


func _setup_audio_buses() -> void:
	_ensure_bus(BUS_SFX, "Master", false)
	_ensure_bus(BUS_AMBIENCE, "Master", false)
	_ensure_bus(BUS_VOICE_PROXIMITY, "Master", false)
	_ensure_bus(BUS_RADIO_WALKIE, "Master", false)
	var mic_bus_idx: int = _ensure_bus(BUS_MIC_CAPTURE_MUTED, "Master", true)

	capture_effect = null
	var effect_count: int = AudioServer.get_bus_effect_count(mic_bus_idx)
	for i: int in range(effect_count):
		var eff: AudioEffect = AudioServer.get_bus_effect(mic_bus_idx, i)
		if eff is AudioEffectCapture:
			capture_effect = eff as AudioEffectCapture
			break
	if capture_effect == null:
		capture_effect = AudioEffectCapture.new()
		capture_effect.buffer_length = 0.25
		AudioServer.add_bus_effect(mic_bus_idx, capture_effect, 0)


func _ensure_bus(bus_name: String, send_target: String, muted: bool) -> int:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, send_target)
	AudioServer.set_bus_mute(idx, muted)
	return idx


func _setup_hardware_microphone_input() -> void:
	if _mic_stream_player != null:
		return
	_mic_stream_player = AudioStreamPlayer.new()
	_mic_stream_player.name = "MicCaptureInputPlayer"
	_mic_stream_player.bus = BUS_MIC_CAPTURE_MUTED
	_mic_stream_player.stream = AudioStreamMicrophone.new()
	add_child(_mic_stream_player)
	_mic_stream_player.play()


func _setup_radio_receiver_player() -> void:
	if _radio_rx_player != null:
		return
	_radio_rx_player = AudioStreamPlayer.new()
	_radio_rx_player.name = "WalkieTalkieReceiverPlayer"
	_radio_rx_player.bus = BUS_RADIO_WALKIE
	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = VOICE_SAMPLE_RATE
	gen.buffer_length = 0.35
	_radio_rx_player.stream = gen
	add_child(_radio_rx_player)
	if DisplayServer.get_name() != "headless":
		_radio_rx_player.play()
		_radio_rx_playback = _radio_rx_player.get_stream_playback() as AudioStreamGeneratorPlayback


func _is_typing_in_text_input() -> bool:
	if not is_inside_tree():
		return false
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var focused: Control = vp.gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit


func _is_blocking_ui_modal_active() -> bool:
	if _is_typing_in_text_input():
		return true
	if not is_inside_tree():
		return false
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	if tree.paused:
		return true
	return AutoloadBridge.is_any_blocking_modal_open(tree)


func _poll_mic_mute_hotkey() -> void:
	if not InputMap.has_action("toggle_mic_mute"):
		return
	if Input.is_action_just_pressed("toggle_mic_mute") and not _is_blocking_ui_modal_active():
		toggle_mic_mute()


func _poll_radio_ptt_input() -> void:
	if not InputMap.has_action("push_to_radio"):
		return
	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1
	var wants_ptt: bool = (
		not is_mic_muted
		and not _is_blocking_ui_modal_active()
		and Input.is_action_pressed("push_to_radio")
	)
	if wants_ptt != is_radio_transmitting:
		set_radio_ptt_active(wants_ptt, local_id)


# --- Mic Mute & Noise Gate Sensitivity Controls ---

func set_noise_gate_offset_db(offset_db: float) -> void:
	noise_gate_offset_db = clampf(offset_db, -20.0, 20.0)
	noise_gate_changed.emit(noise_gate_offset_db, get_effective_whisper_threshold_db())


func get_noise_gate_offset_db() -> float:
	return noise_gate_offset_db


func get_effective_whisper_threshold_db() -> float:
	return clampf(WHISPER_SAFE_THRESHOLD_DB + noise_gate_offset_db, -55.0, -6.0)


func set_voice_volume_linear(val: float) -> void:
	voice_volume_linear = clampf(val, 0.0, 1.5)
	for bus_name: String in [BUS_VOICE_PROXIMITY, BUS_RADIO_WALKIE]:
		var b_idx: int = _ensure_bus(bus_name, "Master", false)
		if b_idx >= 0:
			if voice_volume_linear <= 0.001:
				AudioServer.set_bus_volume_db(b_idx, -80.0)
				AudioServer.set_bus_mute(b_idx, true)
			else:
				AudioServer.set_bus_mute(b_idx, false)
				AudioServer.set_bus_volume_db(b_idx, linear_to_db(voice_volume_linear))


func get_voice_volume_linear() -> float:
	return voice_volume_linear


func set_mic_muted(muted: bool) -> void:
	is_mic_muted = muted
	if is_mic_muted:
		_smoothed_rms = 0.0
		current_mic_db = -80.0
		current_mic_normalized = 0.0
		current_voice_noise_radius = 0.0
		is_speaking_loudly = false
		if is_radio_transmitting:
			set_radio_ptt_active(false)
		mic_level_updated.emit(current_mic_db, current_mic_normalized, false)
	mic_mute_changed.emit(is_mic_muted)


func toggle_mic_mute() -> bool:
	set_mic_muted(not is_mic_muted)
	return is_mic_muted


func set_local_speaker_position(world_pos: Vector3) -> void:
	local_speaker_position = world_pos


func can_peer_use_walkie_talkie(peer_id: int = 1) -> bool:
	if PlayerProfileStore == null:
		return false
	return PlayerProfileStore.has_walkie_talkie(peer_id)


func set_radio_ptt_active(pressed: bool, peer_id: int = -1) -> bool:
	var resolved_peer: int = peer_id
	if resolved_peer <= 0:
		resolved_peer = NetworkManager.get_local_peer_id() if NetworkManager != null else 1

	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1
	var mute_block: bool = is_mic_muted and resolved_peer == local_id
	var allowed: bool = pressed and not mute_block and can_peer_use_walkie_talkie(resolved_peer)
	_peer_radio_states[resolved_peer] = allowed

	if resolved_peer == local_id:
		is_radio_transmitting = allowed
		if NetworkManager != null and NetworkManager.is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_set_peer_radio_state.rpc(resolved_peer, allowed)

	radio_state_changed.emit(resolved_peer, allowed)
	return allowed


func is_peer_radio_active(peer_id: int = 1) -> bool:
	return bool(_peer_radio_states.get(peer_id, false))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_peer_radio_state(peer_id: int, active: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_id: int = sender if sender > 0 else peer_id
	var validated: bool = active and can_peer_use_walkie_talkie(actual_id)
	_peer_radio_states[actual_id] = validated
	radio_state_changed.emit(actual_id, validated)


# --- Smoothed EMA RMS Microphone dB & Voice-to-Noise Conversion ---

func compute_rms_from_frames(frames: PackedVector2Array) -> float:
	if frames.is_empty():
		return 0.0
	var sum_sq: float = 0.0
	var count: int = frames.size()
	for i: int in range(count):
		var sample_mono: float = 0.5 * (frames[i].x + frames[i].y)
		sum_sq += sample_mono * sample_mono
	return sqrt(sum_sq / float(count))


func compute_db_from_frames(frames: PackedVector2Array) -> float:
	var rms: float = compute_rms_from_frames(frames)
	if rms <= 0.0001:
		return -80.0
	return clampf(linear_to_db(rms), -80.0, 0.0)


func compute_normalized_mic_level(db: float) -> float:
	return clampf((db - SILENT_FLOOR_DB) / (SHOUT_MAX_DB - SILENT_FLOOR_DB), 0.0, 1.0)


func compute_noise_radius_from_db(db: float) -> float:
	var threshold_db: float = get_effective_whisper_threshold_db()
	if db <= threshold_db:
		return 0.0
	var denom: float = maxf(SHOUT_MAX_DB - threshold_db, 1.0)
	var t: float = clampf((db - threshold_db) / denom, 0.0, 1.0)
	return lerpf(MIN_VOICE_NOISE_RADIUS, MAX_VOICE_NOISE_RADIUS, t)


func process_mic_db_sample(
	db: float,
	speaker_pos: Vector3 = Vector3.ZERO,
	peer_id: int = 1,
	emit_immediately: bool = true
) -> float:
	if is_mic_muted:
		current_mic_db = -80.0
		current_mic_normalized = 0.0
		current_voice_noise_radius = 0.0
		is_speaking_loudly = false
		mic_level_updated.emit(current_mic_db, current_mic_normalized, false)
		return 0.0

	current_mic_db = clampf(db, -80.0, 0.0)
	current_mic_normalized = compute_normalized_mic_level(current_mic_db)
	current_voice_noise_radius = compute_noise_radius_from_db(current_mic_db)
	is_speaking_loudly = current_voice_noise_radius > 0.0

	if is_speaking_loudly and emit_immediately and NoiseBus != null:
		var src_type: String = "voice_radio_mic" if is_peer_radio_active(peer_id) else "voice_mic"
		NoiseBus.emit_noise(speaker_pos, current_voice_noise_radius, src_type, peer_id)

	mic_level_updated.emit(current_mic_db, current_mic_normalized, is_speaking_loudly)
	return current_voice_noise_radius


func _poll_audio_capture_buffer(delta: float) -> void:
	if capture_effect == null or _audio_shutting_down:
		return
	var avail: int = capture_effect.get_frames_available()
	if avail < 256:
		return
	if is_mic_muted:
		capture_effect.clear_buffer()
		return

	var frames: PackedVector2Array = capture_effect.get_buffer(mini(avail, 2048))
	var raw_rms: float = compute_rms_from_frames(frames)
	var alpha: float = clampf(delta / maxf(EMA_SMOOTHING_TAU, 0.01), 0.05, 1.0)
	_smoothed_rms = lerpf(_smoothed_rms, raw_rms, alpha)
	var smoothed_db: float = -80.0 if _smoothed_rms <= 0.0001 else clampf(linear_to_db(_smoothed_rms), -80.0, 0.0)

	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1
	var should_emit_noise: bool = _noise_emit_cooldown <= 0.0
	var radius: float = process_mic_db_sample(smoothed_db, local_speaker_position, local_id, should_emit_noise)
	if radius > 0.0 and should_emit_noise:
		_noise_emit_cooldown = MIC_NOISE_EMIT_INTERVAL

	if NetworkManager != null and NetworkManager.is_online_multiplayer and smoothed_db > SILENT_FLOOR_DB:
		var mono_packet: PackedFloat32Array = _downsample_to_mono(frames)
		if not mono_packet.is_empty():
			transmit_voice_frames(mono_packet, local_speaker_position, is_radio_transmitting)


func _downsample_to_mono(stereo_frames: PackedVector2Array) -> PackedFloat32Array:
	var mix_rate: float = AudioServer.get_mix_rate()
	var step: int = maxi(int(round(mix_rate / VOICE_SAMPLE_RATE)), 1)
	var out: PackedFloat32Array = PackedFloat32Array()
	var idx: int = 0
	var total: int = stereo_frames.size()
	while idx < total:
		out.append(0.5 * (stereo_frames[idx].x + stereo_frames[idx].y))
		idx += step
	return out


# --- Idempotent 3D Proximity Voice & Walkie-Talkie Remote Routing ---

func register_peer_voice_player_3d(peer_id: int, parent_node_3d: Node3D) -> AudioStreamPlayer3D:
	if _audio_shutting_down or parent_node_3d == null or not is_instance_valid(parent_node_3d):
		return null

	# Strictly idempotent: reuse existing valid AudioStreamPlayer3D on the same parent!
	if _peer_proximity_players.has(peer_id):
		var existing_obj: Variant = _peer_proximity_players[peer_id]
		if existing_obj != null and is_instance_valid(existing_obj) and existing_obj is AudioStreamPlayer3D:
			var existing_p3d: AudioStreamPlayer3D = existing_obj as AudioStreamPlayer3D
			if not existing_p3d.is_queued_for_deletion():
				if existing_p3d.get_parent() == parent_node_3d:
					return existing_p3d
				if existing_p3d.get_parent() != null:
					existing_p3d.reparent(parent_node_3d, false)
				else:
					parent_node_3d.add_child(existing_p3d)
				return existing_p3d

	unregister_peer_voice_player_3d(peer_id)

	var p3d: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	p3d.name = "ProximityVoice3D_%d" % peer_id
	p3d.bus = BUS_VOICE_PROXIMITY
	p3d.max_distance = MAX_PROXIMITY_DISTANCE
	p3d.unit_size = 4.0
	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = VOICE_SAMPLE_RATE
	gen.buffer_length = 0.35
	p3d.stream = gen
	parent_node_3d.add_child(p3d)
	if DisplayServer.get_name() != "headless":
		p3d.play()
		_peer_proximity_playbacks[peer_id] = p3d.get_stream_playback() as AudioStreamGeneratorPlayback
	_peer_proximity_players[peer_id] = p3d
	return p3d


func unregister_peer_voice_player_3d(peer_id: int) -> void:
	_peer_proximity_playbacks.erase(peer_id)
	if _peer_proximity_players.has(peer_id):
		var old_node: Variant = _peer_proximity_players[peer_id]
		if old_node != null and is_instance_valid(old_node) and old_node is AudioStreamPlayer3D:
			var p3d: AudioStreamPlayer3D = old_node as AudioStreamPlayer3D
			p3d.stop()
			p3d.queue_free()
		_peer_proximity_players.erase(peer_id)


func transmit_voice_frames(
	pcm_mono: PackedFloat32Array,
	speaker_pos: Vector3,
	via_walkie_talkie: bool
) -> void:
	if _audio_shutting_down or is_mic_muted or pcm_mono.is_empty():
		return
	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1
	var use_radio: bool = via_walkie_talkie and can_peer_use_walkie_talkie(local_id)
	if NetworkManager != null and NetworkManager.is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_receive_voice_frames.rpc(local_id, pcm_mono, speaker_pos, use_radio)
	else:
		voice_packet_received.emit(local_id, use_radio, speaker_pos)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_receive_voice_frames(
	sender_peer_id: int,
	pcm_mono: PackedFloat32Array,
	speaker_pos: Vector3,
	via_walkie_talkie: bool
) -> void:
	if _audio_shutting_down:
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_sender: int = sender if sender > 0 else sender_peer_id
	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1

	var deliver_over_radio: bool = (
		via_walkie_talkie
		and can_peer_use_walkie_talkie(actual_sender)
		and can_peer_use_walkie_talkie(local_id)
	)
	if deliver_over_radio:
		_push_mono_to_playback(_radio_rx_playback, pcm_mono)
	else:
		if _peer_proximity_playbacks.has(actual_sender):
			var pb: AudioStreamGeneratorPlayback = (
				_peer_proximity_playbacks[actual_sender] as AudioStreamGeneratorPlayback
			)
			_push_mono_to_playback(pb, pcm_mono)

	voice_packet_received.emit(actual_sender, deliver_over_radio, speaker_pos)


func _push_mono_to_playback(
	playback: AudioStreamGeneratorPlayback,
	pcm_mono: PackedFloat32Array
) -> void:
	if playback == null or _audio_shutting_down:
		return
	var frames_avail: int = playback.get_frames_available()
	var count: int = mini(frames_avail, pcm_mono.size())
	for i: int in range(count):
		var s: float = pcm_mono[i]
		playback.push_frame(Vector2(s, s))
