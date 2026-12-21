class_name PoliceStationController
extends Node3D

## Controls the regional Police Station:
## - Locked JailCell with iron prison bars (unlockable via Lockpick, Crowbar/Weapon breach, or clearing station guards)
## - EvidenceTable3D right outside the cell storing confiscated gear
## - Confiscates 100% of gear on arrest; restores 100% if rescued & claimed during the night;
##   permanently destroys unclaimed gear at night end (retreat / 07:00 AM / team wipe)!
## - Escalates to 3-Star SWAT if station is attacked or lethal corpse is reported!

signal player_arrested(peer_id: int, player: Node, confiscated_pkg: Dictionary)
signal player_rescued_from_jail(peer_id: int, player: Node, rescue_method: String)
signal station_guards_cleared()
signal station_night_concluded(reason: String, destroyed_evidence_count: int)

@export var jail_cell_door_path: NodePath = NodePath("JailCellDoor")
@export var evidence_table_path: NodePath = NodePath("EvidenceTable")
@export var jail_spawn_marker_path: NodePath = NodePath("JailCell/JailSpawnMarker")
@export var release_spawn_marker_path: NodePath = NodePath("ReleaseSpawnMarker")
@export var wanted_spawner_path: NodePath = NodePath("StationWantedSpawner")
@export var auto_trigger_wipe_when_all_arrested: bool = true

var jail_cell_door: JailCellDoor3D = null
var evidence_table: EvidenceTable3D = null
var jail_spawn_marker: Marker3D = null
var release_spawn_marker: Marker3D = null
var wanted_spawner: WantedSpawner3D = null

var jailed_peers: Dictionary = {}
var station_officers: Array[NPCBrain3D] = []
var _guards_cleared_unlocked_once: bool = false


func _ready() -> void:
	add_to_group("police_station")
	_ensure_station_nodes()
	_apply_station_textures()
	_build_iron_cell_bars_visuals()
	_register_station_officers()
	_connect_game_session()


func _apply_station_textures() -> void:
	var shell: Node3D = get_node_or_null("BuildingShell") as Node3D
	if shell == null:
		return
	var floor_tex_path: String = "res://assets/textures/concrete_floor.png"
	if ResourceLoader.exists(floor_tex_path):
		var floor_tex: Texture2D = load(floor_tex_path) as Texture2D
		var floor_mesh: MeshInstance3D = shell.get_node_or_null("FloorMesh") as MeshInstance3D
		if floor_tex != null and floor_mesh != null:
			var fmat := StandardMaterial3D.new()
			fmat.albedo_color = Color(0.76, 0.80, 0.88, 1.0)
			fmat.albedo_texture = floor_tex
			fmat.roughness = 0.86
			fmat.uv1_triplanar = true
			fmat.uv1_world_triplanar = true
			fmat.uv1_scale = Vector3(0.42, 0.42, 0.42)
			floor_mesh.material_override = fmat

	var wall_tex_path: String = "res://assets/textures/plaster_siding.png"
	if ResourceLoader.exists(wall_tex_path):
		var wall_tex: Texture2D = load(wall_tex_path) as Texture2D
		if wall_tex != null:
			var wmat := StandardMaterial3D.new()
			wmat.albedo_color = Color(0.58, 0.68, 0.86, 1.0)
			wmat.albedo_texture = wall_tex
			wmat.roughness = 0.84
			wmat.uv1_triplanar = true
			wmat.uv1_world_triplanar = true
			wmat.uv1_scale = Vector3(0.45, 0.45, 0.45)
			for wname: String in ["BackWallMesh", "LeftWallMesh", "RightWallMesh", "FrontWallLeftMesh", "FrontWallRightMesh"]:
				var wm: MeshInstance3D = shell.get_node_or_null(wname) as MeshInstance3D
				if wm != null:
					wm.material_override = wmat


func _ensure_station_nodes() -> void:
	if not jail_cell_door_path.is_empty():
		jail_cell_door = get_node_or_null(jail_cell_door_path) as JailCellDoor3D
	if jail_cell_door == null:
		jail_cell_door = get_node_or_null("JailCellDoor") as JailCellDoor3D
	if jail_cell_door == null:
		jail_cell_door = JailCellDoor3D.new()
		jail_cell_door.name = "JailCellDoor"
		jail_cell_door.position = Vector3(-1.6, 0.06, -3.25)
		add_child(jail_cell_door)
	jail_cell_door.police_station = self

	if not evidence_table_path.is_empty():
		evidence_table = get_node_or_null(evidence_table_path) as EvidenceTable3D
	if evidence_table == null:
		evidence_table = get_node_or_null("EvidenceTable") as EvidenceTable3D
	if evidence_table == null:
		evidence_table = EvidenceTable3D.new()
		evidence_table.name = "EvidenceTable"
		evidence_table.position = Vector3(1.8, 0.06, -3.2)
		add_child(evidence_table)
	evidence_table.police_station = self

	if not jail_spawn_marker_path.is_empty():
		jail_spawn_marker = get_node_or_null(jail_spawn_marker_path) as Marker3D
	if jail_spawn_marker == null:
		jail_spawn_marker = Marker3D.new()
		jail_spawn_marker.name = "JailSpawnMarker"
		jail_spawn_marker.position = Vector3(-4.2, 0.32, -3.2)
		add_child(jail_spawn_marker)

	if not release_spawn_marker_path.is_empty():
		release_spawn_marker = get_node_or_null(release_spawn_marker_path) as Marker3D
	if release_spawn_marker == null:
		release_spawn_marker = Marker3D.new()
		release_spawn_marker.name = "ReleaseSpawnMarker"
		release_spawn_marker.position = Vector3(0.2, 0.32, -3.2)
		add_child(release_spawn_marker)

	if not wanted_spawner_path.is_empty():
		wanted_spawner = get_node_or_null(wanted_spawner_path) as WantedSpawner3D
	if wanted_spawner == null:
		wanted_spawner = get_node_or_null("StationWantedSpawner") as WantedSpawner3D
	if wanted_spawner == null:
		wanted_spawner = WantedSpawner3D.new()
		wanted_spawner.name = "StationWantedSpawner"
		wanted_spawner.position = Vector3(0.0, 0.0, 7.2)
		add_child(wanted_spawner)


func _build_iron_cell_bars_visuals() -> void:
	var jail_cell_node: Node3D = get_node_or_null("JailCell") as Node3D
	if jail_cell_node == null:
		return
	if jail_cell_node.get_node_or_null("IronBarsVisual") != null:
		return

	var bars_root := Node3D.new()
	bars_root.name = "IronBarsVisual"
	jail_cell_node.add_child(bars_root)

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.50, 0.55, 0.62, 1.0)
	steel_mat.metallic = 0.84
	steel_mat.roughness = 0.28

	var bar_height: float = 3.68
	var bar_center_y: float = 0.06 + bar_height * 0.5

	# 1. South cell wall iron bars (x from -6.65 to -1.60 at z = -0.80, spaced 0.32m -> 0.27m open gaps!)
	var x_cursor: float = -6.64
	while x_cursor <= -1.58:
		_add_vertical_iron_bar(bars_root, Vector3(x_cursor, bar_center_y, -0.80), bar_height, steel_mat)
		x_cursor += 0.32

	for rail_y: float in [0.12, 1.85, 3.68]:
		var s_rail := MeshInstance3D.new()
		var s_box := BoxMesh.new()
		s_box.size = Vector3(5.20, 0.07, 0.08)
		s_rail.mesh = s_box
		s_rail.position = Vector3(-4.15, rail_y, -0.80)
		s_rail.material_override = steel_mat
		bars_root.add_child(s_rail)

	# 2. East cell wall iron bars flanking JailCellDoor (x = -1.60, doorway gap z in [-3.85, -2.65])
	var z_north: float = -5.68
	while z_north <= -3.88:
		_add_vertical_iron_bar(bars_root, Vector3(-1.60, bar_center_y, z_north), bar_height, steel_mat)
		z_north += 0.30

	var z_south: float = -2.62
	while z_south <= -0.82:
		_add_vertical_iron_bar(bars_root, Vector3(-1.60, bar_center_y, z_south), bar_height, steel_mat)
		z_south += 0.30

	# Transom bars above the 2.36m cell doorway (z from -3.85 to -2.65, y from 2.42 to 3.74)
	var transom_h: float = 1.32
	var z_transom: float = -3.60
	while z_transom <= -2.85:
		_add_vertical_iron_bar(bars_root, Vector3(-1.60, 2.42 + transom_h * 0.5, z_transom), transom_h, steel_mat)
		z_transom += 0.25

	for erail_y: float in [2.40, 3.68]:
		var e_rail := MeshInstance3D.new()
		var e_box := BoxMesh.new()
		e_box.size = Vector3(0.08, 0.07, 5.05)
		e_rail.mesh = e_box
		e_rail.position = Vector3(-1.60, erail_y, -3.25)
		e_rail.material_override = steel_mat
		bars_root.add_child(e_rail)

	# Prison bench inside JailCell
	var bench_mat := StandardMaterial3D.new()
	bench_mat.albedo_color = Color(0.36, 0.26, 0.17, 1.0)
	bench_mat.roughness = 0.88
	var bench := MeshInstance3D.new()
	bench.name = "CellBenchMesh"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.65, 0.42, 2.2)
	bench.mesh = bm
	bench.position = Vector3(-6.15, 0.27, -3.25)
	bench.material_override = bench_mat
	bars_root.add_child(bench)


func _add_vertical_iron_bar(parent_node: Node3D, pos: Vector3, height: float, mat: Material) -> void:
	var bar := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.025
	cyl.bottom_radius = 0.025
	cyl.height = height
	cyl.radial_segments = 8
	bar.mesh = cyl
	bar.position = pos
	bar.material_override = mat
	parent_node.add_child(bar)


func _register_station_officers() -> void:
	station_officers.clear()
	_collect_officers_recursive(self)
	for officer: NPCBrain3D in station_officers:
		officer.is_station_officer = true
		if not officer.npc_knocked_out.is_connected(_on_officer_ko_wrapper):
			officer.npc_knocked_out.connect(_on_officer_ko_wrapper)
		if not officer.npc_eliminated.is_connected(_on_officer_elim_wrapper):
			officer.npc_eliminated.connect(_on_officer_elim_wrapper)


func _collect_officers_recursive(root_node: Node) -> void:
	for child: Node in root_node.get_children():
		if child is WantedSpawner3D:
			continue
		if child is NPCBrain3D:
			var npc: NPCBrain3D = child as NPCBrain3D
			if npc.role in [NPCBrain3D.NPCRole.POLICE, NPCBrain3D.NPCRole.SWAT, NPCBrain3D.NPCRole.GUARD]:
				station_officers.append(npc)
		_collect_officers_recursive(child)


func _on_officer_ko_wrapper(_npc: NPCBrain3D, _dur: float) -> void:
	_check_if_station_guards_cleared()


func _on_officer_elim_wrapper(_npc: NPCBrain3D, _weapon_id: String) -> void:
	_check_if_station_guards_cleared()


func _check_if_station_guards_cleared() -> void:
	if _guards_cleared_unlocked_once or station_officers.is_empty():
		return
	for officer: NPCBrain3D in station_officers:
		if officer != null and is_instance_valid(officer) and not officer.is_incapacitated():
			return
	_guards_cleared_unlocked_once = true
	station_guards_cleared.emit()
	if jail_cell_door != null and jail_cell_door.is_locked:
		jail_cell_door.unlock_and_open(0, "station_guards_cleared")


func _connect_game_session() -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs == null:
		return
	if gs.has_signal("night_ended"):
		var cb: Callable = Callable(self, "_on_game_session_night_ended")
		if not gs.is_connected("night_ended", cb):
			gs.connect("night_ended", cb)


## Arrest, Jail, Rescue & Night-End Lifecycle

func arrest_player(player: Node) -> Dictionary:
	_ensure_station_nodes()
	if player == null or not is_instance_valid(player):
		return {}

	var peer_id: int = _extract_peer_id(player)

	for drop_fn: String in ["drop_carried_object", "release_carried_heavy_node", "force_drop_heavy", "end_heavy_carry"]:
		if player.has_method(drop_fn):
			var drop_arity: Vector2i = NPCBrain3D.get_cached_method_arity(player, drop_fn)
			if drop_arity.x <= 0:
				player.call(drop_fn)
			elif drop_arity.y >= 1:
				player.call(drop_fn, false)
			break

	var confiscated_pkg: Dictionary = _confiscate_player_gear(peer_id)
	if evidence_table != null:
		evidence_table.store_confiscated_gear(peer_id, confiscated_pkg)

	if jail_cell_door != null and not jail_cell_door.is_broken:
		jail_cell_door.lock_cell_door()

	jailed_peers[peer_id] = player
	var cell_pos: Vector3 = get_jail_cell_position(peer_id)

	if player is CharacterBody3D:
		(player as CharacterBody3D).velocity = Vector3.ZERO
	if player is Node3D:
		(player as Node3D).global_position = cell_pos
	if player.has_method("set_cuffed_in_jail"):
		player.call("set_cuffed_in_jail", cell_pos)

	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_player_arrested.rpc(peer_id, cell_pos)

	player_arrested.emit(peer_id, player, confiscated_pkg)

	if auto_trigger_wipe_when_all_arrested and _is_in_active_heist_night():
		call_deferred("_deferred_evaluate_team_wipe")

	return confiscated_pkg


func is_peer_jailed(peer_id: int) -> bool:
	return jailed_peers.has(peer_id)


func get_jailed_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for k: Variant in jailed_peers.keys():
		ids.append(int(k))
	return ids


func get_jail_cell_position(peer_id: int = 1) -> Vector3:
	var base: Vector3 = jail_spawn_marker.global_position if (jail_spawn_marker != null and jail_spawn_marker.is_inside_tree()) else (_safe_world_pos() + Vector3(-4.2, 0.32, -3.2))
	var offset_idx: int = (maxi(peer_id, 1) - 1) % 4
	var offset: Vector3 = Vector3(float(offset_idx % 2) * 0.85 - 0.4, 0.0, float(offset_idx / 2) * 0.85 - 0.4)
	return base + offset


func get_release_position() -> Vector3:
	if release_spawn_marker != null and release_spawn_marker.is_inside_tree():
		return release_spawn_marker.global_position
	return _safe_world_pos() + Vector3(0.2, 0.32, -3.2)


func unlock_jail_cell(rescuer_peer_id: int = 0, method: String = "rescue") -> void:
	if jail_cell_door != null:
		jail_cell_door.unlock_and_open(rescuer_peer_id, method)
	else:
		on_jail_cell_opened(method, rescuer_peer_id)


func on_jail_cell_opened(method: String = "lockpick", _rescuer_peer_id: int = 0) -> void:
	var freed_ids: Array[int] = get_jailed_peer_ids()
	for pid: int in freed_ids:
		release_player_from_jail(pid, method, true)


func rescue_player(peer_id: int, method: String = "rescue") -> bool:
	if jail_cell_door != null and jail_cell_door.is_locked:
		jail_cell_door.is_locked = false
		jail_cell_door.is_open = true
		jail_cell_door._sync_visuals()
	return release_player_from_jail(peer_id, method, true)


func release_player_from_jail(peer_id: int, method: String = "rescue", move_outside_cell: bool = false) -> bool:
	if not jailed_peers.has(peer_id):
		return false
	var player_ref: Variant = jailed_peers[peer_id]
	jailed_peers.erase(peer_id)

	var player_node: Node = null
	if player_ref is Node and is_instance_valid(player_ref):
		player_node = player_ref as Node
		_uncuff_player_node(player_node, move_outside_cell)

	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_player_released.rpc(peer_id, get_release_position(), move_outside_cell)

	player_rescued_from_jail.emit(peer_id, player_node, method)
	return true


func on_night_ended(reason: String = "morning_0700") -> void:
	var remaining_jailed: Array[int] = get_jailed_peer_ids()
	for pid: int in remaining_jailed:
		release_player_from_jail(pid, reason, false)
	jailed_peers.clear()

	var destroyed_count: int = 0
	if evidence_table != null:
		destroyed_count = evidence_table.destroy_all_unclaimed_gear()
	station_night_concluded.emit(reason, destroyed_count)


func _on_game_session_night_ended(reason: String = "night_end", _was_team_wipe: bool = false) -> void:
	on_night_ended(reason)


## Co-op Arrest & Release RPCs

@rpc("authority", "call_remote", "reliable")
func _rpc_sync_player_arrested(peer_id: int, cell_pos: Vector3) -> void:
	var p_node: Node = _find_player_by_peer_id(peer_id)
	jailed_peers[peer_id] = p_node
	if p_node != null and p_node.has_method("set_cuffed_in_jail"):
		p_node.call("set_cuffed_in_jail", cell_pos)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_player_released(peer_id: int, rel_pos: Vector3, move_outside_cell: bool) -> void:
	jailed_peers.erase(peer_id)
	var p_node: Node = _find_player_by_peer_id(peer_id)
	if p_node != null:
		if move_outside_cell and p_node is Node3D:
			(p_node as Node3D).global_position = rel_pos
		_uncuff_player_node(p_node, false)


func _can_send_rpc() -> bool:
	if not is_inside_tree() or multiplayer == null or multiplayer.multiplayer_peer == null:
		return false
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var nm: Node = get_tree().root.get_node_or_null("NetworkManager")
	if nm != null and "is_online_multiplayer" in nm:
		return bool(nm.get("is_online_multiplayer"))
	return false


## Escalation & Wanted Dispatch Integration

func on_station_attacked(attack_pos: Vector3, _is_lethal: bool = true) -> void:
	var gs: Node = _get_game_session()
	if gs != null:
		if gs.has_method("add_wanted_stars"):
			var ws_arity: Vector2i = NPCBrain3D.get_cached_method_arity(gs, "add_wanted_stars")
			if ws_arity.y >= 2:
				gs.call("add_wanted_stars", 3, 3)
			else:
				gs.call("add_wanted_stars", 3)
		elif gs.has_method("set_wanted_stars"):
			gs.call("set_wanted_stars", 3)
	if wanted_spawner != null:
		wanted_spawner.on_police_incident_reported(attack_pos, 3, true)


func on_police_incident_reported(incident_pos: Vector3, wanted_stars: int, is_lethal: bool = false) -> void:
	if wanted_spawner != null:
		wanted_spawner.on_police_incident_reported(incident_pos, wanted_stars, is_lethal)


## Solo / Full-Team Arrest Wipe Check

func evaluate_team_wipe_now() -> bool:
	if jailed_peers.is_empty() or not is_inside_tree():
		return false
	if not _are_all_team_members_incapacitated_or_jailed():
		return false
	var gs: Node = _get_game_session()
	if gs != null and gs.has_method("trigger_team_wipe"):
		gs.call("trigger_team_wipe")
		return true
	return false


func _deferred_evaluate_team_wipe() -> void:
	if not _is_in_active_heist_night():
		return
	evaluate_team_wipe_now()


func _are_all_team_members_incapacitated_or_jailed() -> bool:
	if not is_inside_tree():
		return false
	var player_nodes: Array[Node] = []
	for g: String in ["players", "player"]:
		for n: Node in get_tree().get_nodes_in_group(g):
			if not player_nodes.has(n):
				player_nodes.append(n)

	if not player_nodes.is_empty():
		for p: Node in player_nodes:
			var pid: int = _extract_peer_id(p)
			if not is_peer_jailed(pid):
				return false
		return true

	var nm: Node = get_tree().root.get_node_or_null("NetworkManager")
	if nm != null and nm.has_method("get_connected_peers"):
		var peers: Variant = nm.call("get_connected_peers")
		if peers is Array:
			var peer_arr: Array = peers as Array
			if peer_arr.is_empty():
				return false
			for p_entry: Variant in peer_arr:
				if not is_peer_jailed(int(p_entry)):
					return false
			return true
	return false


func _find_player_by_peer_id(peer_id: int) -> Node:
	if not is_inside_tree():
		return null
	for g: String in ["players", "player"]:
		for n: Node in get_tree().get_nodes_in_group(g):
			if _extract_peer_id(n) == peer_id:
				return n
	return null


func _uncuff_player_node(player: Node, move_outside_cell: bool) -> void:
	if move_outside_cell and player is Node3D:
		(player as Node3D).global_position = get_release_position()
	for fn_name: String in [
		"release_from_jail",
		"set_released_from_jail",
		"uncuff_from_jail",
		"revive_from_downed",
		"revive",
	]:
		if player.has_method(fn_name):
			var rel_arity: Vector2i = NPCBrain3D.get_cached_method_arity(player, fn_name)
			if rel_arity.x <= 0:
				player.call(fn_name)
				return
	if "is_jailed" in player:
		player.set("is_jailed", false)
	if "is_cuffed" in player:
		player.set("is_cuffed", false)
	if "is_downed" in player:
		player.set("is_downed", false)
	if "current_state" in player:
		player.set("current_state", 0)
	elif "state" in player:
		player.set("state", 0)
	if "hp" in player:
		var max_h: Variant = player.get("max_hp")
		player.set("hp", float(max_h) if max_h != null else 100.0)


func _confiscate_player_gear(peer_id: int) -> Dictionary:
	if not is_inside_tree():
		return {}
	var pps: Node = get_tree().root.get_node_or_null("PlayerProfileStore")
	if pps != null and pps.has_method("confiscate_all_player_gear"):
		var res: Variant = pps.call("confiscate_all_player_gear", peer_id)
		if res is Dictionary:
			return res as Dictionary
	return {}


func _is_in_active_heist_night() -> bool:
	var gs: Node = _get_game_session()
	if gs == null:
		return false
	var flag: Variant = gs.get("is_in_heist_night")
	return bool(flag) if flag != null else false


func _get_game_session() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().root.get_node_or_null("GameSession")


func _safe_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _extract_peer_id(player: Node) -> int:
	if player == null:
		return 1
	var raw_pid: Variant = player.get("peer_id")
	if raw_pid != null and int(raw_pid) > 0:
		return int(raw_pid)
	if player.name.is_valid_int() and player.name.to_int() > 0:
		return player.name.to_int()
	var auth: int = player.get_multiplayer_authority()
	return auth if auth > 0 else 1
