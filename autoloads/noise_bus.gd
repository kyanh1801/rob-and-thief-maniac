extends Node

# NoiseBus Autoload ("*res://autoloads/noise_bus.gd")
# Global 3D acoustic event bus for footsteps, door breaking, dropped heavy loot,
# gunfire, Hacker fake camera alarms, and real Microphone loudness.

signal noise_emitted(world_pos: Vector3, radius: float, source_type: String, source_peer_id: int)

const MAX_HISTORY_SIZE: int = 32

var last_noise_event: Dictionary = {}
var recent_noises: Array[Dictionary] = []


func emit_noise(
	pos: Vector3,
	radius: float,
	source_type: String = "generic",
	peer_id: int = 1
) -> void:
	if radius <= 0.0:
		return
	if NetworkManager != null and NetworkManager.is_online_multiplayer and is_inside_tree() and multiplayer.multiplayer_peer != null:
		_rpc_broadcast_noise.rpc(pos, radius, source_type, peer_id)
	else:
		_record_and_emit_local(pos, radius, source_type, peer_id)


@rpc("any_peer", "call_local", "unreliable")
func _rpc_broadcast_noise(
	pos: Vector3,
	radius: float,
	source_type: String,
	peer_id: int
) -> void:
	_record_and_emit_local(pos, radius, source_type, peer_id)


func _is_player_footstep_source(source_type: String) -> bool:
	var s: String = source_type.to_lower()
	return (
		s.contains("footstep")
		or s == "sprint"
		or s == "walk"
		or s == "player_sprint"
		or s == "player_walk"
	)


func _record_and_emit_local(
	pos: Vector3,
	radius: float,
	source_type: String,
	peer_id: int
) -> void:
	var effective_radius: float = radius
	var ghost_soles_applied: bool = false
	if GameSession != null and _is_player_footstep_source(source_type):
		var mult: float = GameSession.get_footstep_noise_multiplier()
		var s_low: String = source_type.to_lower()
		var already_halved: bool = (
			(s_low.contains("sprint") and radius <= 5.5)
			or (not s_low.contains("sprint") and radius <= 2.5)
		)
		if mult < 0.999 and not already_halved:
			effective_radius = radius * mult
			ghost_soles_applied = true
	if effective_radius <= 0.0:
		return

	var event_data: Dictionary = {
		"position": pos,
		"radius": effective_radius,
		"raw_radius": radius,
		"ghost_soles_applied": ghost_soles_applied,
		"source_type": source_type,
		"peer_id": peer_id,
		"timestamp_msec": Time.get_ticks_msec(),
	}
	last_noise_event = event_data
	recent_noises.append(event_data)
	if recent_noises.size() > MAX_HISTORY_SIZE:
		recent_noises.pop_front()
	noise_emitted.emit(pos, effective_radius, source_type, peer_id)


func is_position_within_noise(
	listener_pos: Vector3,
	noise_pos: Vector3,
	noise_radius: float
) -> bool:
	if noise_radius <= 0.0:
		return false
	return listener_pos.distance_squared_to(noise_pos) <= noise_radius * noise_radius


func clear_history() -> void:
	last_noise_event = {}
	recent_noises.clear()
