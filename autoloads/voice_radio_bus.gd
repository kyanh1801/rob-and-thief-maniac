extends Node

# VoiceRadioBus Autoload ("*res://autoloads/voice_radio_bus.gd")
# Real-time Microphone dB meter via AudioEffectCapture -> converts loud player speech
# into in-game NoiseBus sound waves, plus 3D Proximity Voice RPCs and Walkie-Talkie
# (`push_to_radio`) long-range radio routing.

signal mic_level_updated(db_level: float, normalized_level: float, is_loud_alert: bool)
signal radio_state_changed(peer_id: int, is_transmitting: bool)
signal voice_packet_received(sender_peer_id: int, via_walkie_talkie: bool, speaker_pos: Vector3)

const BUS_SFX: String = "SFX"
const BUS_VOICE_PROXIMITY: String = "VoiceProximity"
const BUS_RADIO_WALKIE: String = "RadioWalkie"
const BUS_MIC_CAPTURE_MUTED: String = "MicCaptureMuted"

const SILENT_FLOOR_DB: float = -60.0
const WHISPER_SAFE_THRESHOLD_DB: float = -35.0
const SHOUT_MAX_DB: float = -5.0
const MIN_VOICE_NOISE_RADIUS: float = 2.5
const MAX_VOICE_NOISE_RADIUS: float = 18.0
const MIC_NOISE_EMIT_INTERVAL: float = 0.20
const VOICE_SAMPLE_RATE: float = 16000.0
const MAX_PROXIMITY_DISTANCE: float = 22.0

var mic_monitoring_enabled: bool = true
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


func _ready() -> void:
	_setup_audio_buses()
	_setup_radio_receiver_player()
	if DisplayServer.get_name() != "headless":
		_setup_hardware_microphone_input()


func _process(delta: float) -> void:
	_noise_emit_cooldown = maxf(_noise_emit_cooldown - delta, 0.0)
	_poll_radio_ptt_input()
	if mic_monitoring_enabled and capture_effect != null:
		_poll_audio_capture_buffer()


func _setup_audio_buses() -> void:
	_ensure_bus(BUS_SFX, "Master", false)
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


func _poll_radio_ptt_input() -> void:
	if not InputMap.has_action("push_to_radio"):
		return
	var local_id: int = 1
	if NetworkManager != null:
		local_id = NetworkManager.get_local_peer_id()
	var wants_ptt: bool = Input.is_action_pressed("push_to_radio")
	if wants_ptt != is_radio_transmitting:
		set_radio_ptt_active(wants_ptt, local_id)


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

	var allowed: bool = pressed and can_peer_use_walkie_talkie(resolved_peer)
	_peer_radio_states[resolved_peer] = allowed

	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1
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
	var sender: int = multiplayer.get_remote_sender_id()
	var actual_id: int = sender if sender > 0 else peer_id
	var validated: bool = active and can_peer_use_walkie_talkie(actual_id)
	_peer_radio_states[actual_id] = validated
	radio_state_changed.emit(actual_id, validated)


# --- Microphone dB Calculation & Voice-to-Noise Conversion ---

func compute_db_from_frames(frames: PackedVector2Array) -> float:
	if frames.is_empty():
		return -80.0
	var sum_sq: float = 0.0
	var peak: float = 0.0
	var count: int = frames.size()
	for i: int in range(count):
		var sample_mono: float = 0.5 * (frames[i].x + frames[i].y)
		var abs_s: float = absf(sample_mono)
		if abs_s > peak:
			peak = abs_s
		sum_sq += sample_mono * sample_mono
	var rms: float = sqrt(sum_sq / float(count))
	var effective_amp: float = maxf(rms * 1.35, peak * 0.75)
	if effective_amp <= 0.0001:
		return -80.0
	return clampf(linear_to_db(effective_amp), -80.0, 0.0)


func compute_normalized_mic_level(db: float) -> float:
	return clampf((db - SILENT_FLOOR_DB) / (SHOUT_MAX_DB - SILENT_FLOOR_DB), 0.0, 1.0)


func compute_noise_radius_from_db(db: float) -> float:
	if db <= WHISPER_SAFE_THRESHOLD_DB:
		return 0.0
	var t: float = clampf(
		(db - WHISPER_SAFE_THRESHOLD_DB) / (SHOUT_MAX_DB - WHISPER_SAFE_THRESHOLD_DB),
		0.0,
		1.0
	)
	return lerpf(MIN_VOICE_NOISE_RADIUS, MAX_VOICE_NOISE_RADIUS, t)


func process_mic_db_sample(
	db: float,
	speaker_pos: Vector3 = Vector3.ZERO,
	peer_id: int = 1,
	emit_immediately: bool = true
) -> float:
	current_mic_db = clampf(db, -80.0, 0.0)
	current_mic_normalized = compute_normalized_mic_level(current_mic_db)
	current_voice_noise_radius = compute_noise_radius_from_db(current_mic_db)
	is_speaking_loudly = current_voice_noise_radius > 0.0

	if is_speaking_loudly and emit_immediately and NoiseBus != null:
		var src_type: String = "voice_radio_mic" if is_peer_radio_active(peer_id) else "voice_mic"
		NoiseBus.emit_noise(speaker_pos, current_voice_noise_radius, src_type, peer_id)

	mic_level_updated.emit(current_mic_db, current_mic_normalized, is_speaking_loudly)
	return current_voice_noise_radius


func _poll_audio_capture_buffer() -> void:
	if capture_effect == null:
		return
	var avail: int = capture_effect.get_frames_available()
	if avail < 256:
		return
	var frames: PackedVector2Array = capture_effect.get_buffer(mini(avail, 2048))
	var db: float = compute_db_from_frames(frames)
	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1

	var should_emit_noise: bool = _noise_emit_cooldown <= 0.0
	var radius: float = process_mic_db_sample(db, local_speaker_position, local_id, should_emit_noise)
	if radius > 0.0 and should_emit_noise:
		_noise_emit_cooldown = MIC_NOISE_EMIT_INTERVAL

	if NetworkManager != null and NetworkManager.is_online_multiplayer and db > SILENT_FLOOR_DB:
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


# --- 3D Proximity Voice & Walkie-Talkie Remote Routing ---

func register_peer_voice_player_3d(peer_id: int, parent_node_3d: Node3D) -> AudioStreamPlayer3D:
	if parent_node_3d == null:
		return null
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
		var old_node: Object = _peer_proximity_players[peer_id]
		if is_instance_valid(old_node) and old_node is Node:
			(old_node as Node).queue_free()
		_peer_proximity_players.erase(peer_id)


func transmit_voice_frames(
	pcm_mono: PackedFloat32Array,
	speaker_pos: Vector3,
	via_walkie_talkie: bool
) -> void:
	if pcm_mono.is_empty():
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
	var sender: int = multiplayer.get_remote_sender_id()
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
	if playback == null:
		return
	var frames_avail: int = playback.get_frames_available()
	var count: int = mini(frames_avail, pcm_mono.size())
	for i: int in range(count):
		var s: float = pcm_mono[i]
		playback.push_frame(Vector2(s, s))
