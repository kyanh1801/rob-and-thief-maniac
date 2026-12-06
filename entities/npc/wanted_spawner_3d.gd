class_name WantedSpawner3D
extends Node3D

signal police_units_spawned(units: Array[NPCBrain3D], wanted_stars: int)
signal swat_units_spawned(units: Array[NPCBrain3D])
signal reinforcements_retired(retired_count: int)

@export var police_scene_path: String = "res://entities/npc/npc_police.tscn"
@export var swat_scene_path: String = "res://entities/npc/npc_swat.tscn"
@export var max_spawned_police: int = 4
@export var max_spawned_swat: int = 2
@export var spawn_offsets: PackedVector3Array = PackedVector3Array([
	Vector3(-2.2, 0.0, 3.0),
	Vector3(2.2, 0.0, 3.0),
	Vector3(-3.5, 0.0, 4.8),
	Vector3(3.5, 0.0, 4.8),
])

var spawned_police_units: Array[NPCBrain3D] = []
var spawned_swat_units: Array[NPCBrain3D] = []
var _last_seen_wanted_stars: int = 0
var _last_incident_pos: Vector3 = Vector3.ZERO
var _has_incident_pos: bool = false
var _spawn_serial: int = 0


func _ready() -> void:
	add_to_group("wanted_spawner")
	_connect_game_session()
	_last_seen_wanted_stars = _get_wanted_stars()
	if _last_seen_wanted_stars > 0:
		call_deferred("_deferred_initial_wanted_check")


func _deferred_initial_wanted_check() -> void:
	if not is_inside_tree():
		return
	var current_stars: int = _get_wanted_stars()
	_last_seen_wanted_stars = current_stars
	if current_stars > 0:
		var target_pt: Vector3 = _last_incident_pos if _has_incident_pos else _safe_world_pos()
		_handle_wanted_escalation(current_stars, target_pt)


func _process(_delta: float) -> void:
	if not is_inside_tree():
		return
	var current_stars: int = _get_wanted_stars()
	if current_stars != _last_seen_wanted_stars:
		var prev: int = _last_seen_wanted_stars
		_last_seen_wanted_stars = current_stars
		if current_stars <= 0:
			retire_spawned_reinforcements()
		elif current_stars > prev:
			var target_pt: Vector3 = _last_incident_pos if _has_incident_pos else _safe_world_pos()
			_handle_wanted_escalation(current_stars, target_pt)


func _connect_game_session() -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return
	for sig_name: String in ["wanted_stars_changed", "wanted_level_changed"]:
		if gs.has_signal(sig_name):
			var cb: Callable = Callable(self, "_on_game_session_wanted_changed")
			if not gs.is_connected(sig_name, cb):
				gs.connect(sig_name, cb)


func _on_game_session_wanted_changed(new_stars: Variant = 0, _old_stars: Variant = 0) -> void:
	var stars: int = int(new_stars)
	if stars <= 0:
		_last_seen_wanted_stars = 0
		_has_incident_pos = false
		retire_spawned_reinforcements()
	elif stars > _last_seen_wanted_stars:
		_last_seen_wanted_stars = stars
		if is_inside_tree():
			var target_pt: Vector3 = _last_incident_pos if _has_incident_pos else _safe_world_pos()
			_handle_wanted_escalation(stars, target_pt)
	else:
		_last_seen_wanted_stars = stars


func retire_spawned_reinforcements() -> int:
	_prune_invalid_units()
	var retired: int = 0

	var kept_police: Array[NPCBrain3D] = []
	for cop: NPCBrain3D in spawned_police_units:
		if cop == null or not is_instance_valid(cop):
			continue
		if cop.is_incapacitated() or cop.is_being_carried:
			kept_police.append(cop)
		else:
			cop.cancel_handcuff_windup()
			cop.remove_from_group("npc")
			cop.remove_from_group("npcs")
			cop.remove_from_group("npc_police")
			cop.queue_free()
			retired += 1
	spawned_police_units = kept_police

	var kept_swat: Array[NPCBrain3D] = []
	for swat: NPCBrain3D in spawned_swat_units:
		if swat == null or not is_instance_valid(swat):
			continue
		if swat.is_incapacitated() or swat.is_being_carried:
			kept_swat.append(swat)
		else:
			swat.cancel_handcuff_windup()
			swat.remove_from_group("npc")
			swat.remove_from_group("npcs")
			swat.remove_from_group("npc_swat")
			swat.queue_free()
			retired += 1
	spawned_swat_units = kept_swat

	if retired > 0:
		reinforcements_retired.emit(retired)
	return retired


func on_police_incident_reported(incident_pos: Vector3, wanted_stars: int, _is_lethal: bool = false) -> void:
	_last_incident_pos = incident_pos
	_has_incident_pos = true
	_last_seen_wanted_stars = maxi(_last_seen_wanted_stars, wanted_stars)
	if is_inside_tree():
		_handle_wanted_escalation(wanted_stars, incident_pos)


func _handle_wanted_escalation(wanted_stars: int, target_pos: Vector3) -> void:
	if not is_inside_tree():
		return
	_prune_invalid_units()
	if wanted_stars >= 3:
		var needed_swat: int = maxi(0, mini(2, max_spawned_swat) - spawned_swat_units.size())
		if needed_swat > 0:
			_play_siren_sfx()
			spawn_swat_squad(target_pos, needed_swat)
		for swat: NPCBrain3D in spawned_swat_units:
			if not swat.is_incapacitated():
				swat.last_known_threat_pos = target_pos
				swat.has_threat_pos = true
	elif wanted_stars >= 1:
		var target_count: int = mini(wanted_stars * 2, max_spawned_police)
		var needed_police: int = maxi(0, target_count - spawned_police_units.size())
		if needed_police > 0:
			_play_siren_sfx()
			spawn_police_patrol(target_pos, needed_police)
		for cop: NPCBrain3D in spawned_police_units:
			if not cop.is_incapacitated():
				cop.investigate_point(target_pos, 16.0)


func spawn_police_patrol(target_pos: Vector3, count: int = 2) -> Array[NPCBrain3D]:
	_prune_invalid_units()
	var created: Array[NPCBrain3D] = []
	var can_add: int = maxi(0, max_spawned_police - spawned_police_units.size())
	var to_spawn: int = mini(count, can_add)
	for i: int in range(to_spawn):
		var unit: NPCBrain3D = _instantiate_unit(police_scene_path, NPCBrain3D.NPCRole.POLICE, spawned_police_units.size())
		if unit != null:
			unit.last_known_threat_pos = target_pos
			unit.has_threat_pos = true
			unit.investigate_point(target_pos, 16.0)
			spawned_police_units.append(unit)
			created.append(unit)
	if not created.is_empty():
		police_units_spawned.emit(created, _get_wanted_stars())
	return created


func spawn_swat_squad(target_pos: Vector3, count: int = 2) -> Array[NPCBrain3D]:
	_prune_invalid_units()
	var created: Array[NPCBrain3D] = []
	var can_add: int = maxi(0, max_spawned_swat - spawned_swat_units.size())
	var to_spawn: int = mini(count, can_add)
	for i: int in range(to_spawn):
		var unit: NPCBrain3D = _instantiate_unit(swat_scene_path, NPCBrain3D.NPCRole.SWAT, spawned_swat_units.size())
		if unit != null:
			unit.last_known_threat_pos = target_pos
			unit.has_threat_pos = true
			spawned_swat_units.append(unit)
			created.append(unit)
	if not created.is_empty():
		swat_units_spawned.emit(created)
	return created


func _instantiate_unit(scene_path: String, fallback_role: NPCBrain3D.NPCRole, slot_idx: int) -> NPCBrain3D:
	if not is_inside_tree():
		return null
	var npc: NPCBrain3D = null
	if ResourceLoader.exists(scene_path):
		var res: Resource = load(scene_path)
		if res is PackedScene:
			var inst: Node = (res as PackedScene).instantiate()
			if inst is NPCBrain3D:
				npc = inst as NPCBrain3D
	if npc == null:
		npc = NPCBrain3D.new()
		npc.role = fallback_role

	_spawn_serial += 1
	var prefix: String = "SpawnedSWAT" if fallback_role == NPCBrain3D.NPCRole.SWAT else "SpawnedPolice"
	npc.name = "%s_%d" % [prefix, _spawn_serial]
	npc.dispatched_by_spawner = true

	var offset: Vector3 = Vector3(float(slot_idx) * 1.5, 0.0, 2.5)
	if not spawn_offsets.is_empty():
		offset = spawn_offsets[slot_idx % spawn_offsets.size()]

	npc.position = offset
	add_child(npc)
	if is_inside_tree() and npc.is_inside_tree():
		npc.global_position = global_position + offset
	return npc


func _play_siren_sfx() -> void:
	if not is_inside_tree():
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		sfx.call("play_3d", "police_siren", _safe_world_pos(), -1.0, 0.03, false)


func _safe_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _prune_invalid_units() -> void:
	var valid_police: Array[NPCBrain3D] = []
	for u: NPCBrain3D in spawned_police_units:
		if u != null and is_instance_valid(u):
			valid_police.append(u)
	spawned_police_units = valid_police

	var valid_swat: Array[NPCBrain3D] = []
	for s: NPCBrain3D in spawned_swat_units:
		if s != null and is_instance_valid(s):
			valid_swat.append(s)
	spawned_swat_units = valid_swat


func _get_wanted_stars() -> int:
	if not is_inside_tree():
		return 0
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return 0
	if gs.has_method("get_wanted_stars"):
		return int(gs.call("get_wanted_stars"))
	var ws: Variant = gs.get("wanted_stars")
	if ws != null:
		return int(ws)
	return 0
