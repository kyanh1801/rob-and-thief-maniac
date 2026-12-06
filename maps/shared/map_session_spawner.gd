class_name MapSessionSpawner
extends RefCounted


static func spawn_players_if_live_session(
	map_root: Node3D,
	spawn_positions: Array[Vector3]
) -> Array[Node3D]:
	var spawned: Array[Node3D] = []
	if map_root == null or not map_root.is_inside_tree():
		return spawned
	var tree: SceneTree = map_root.get_tree()
	if tree == null:
		return spawned

	var nm: Node = tree.root.get_node_or_null("NetworkManager") if tree.root != null else null
	var is_online: bool = (nm != null and "is_online_multiplayer" in nm and bool(nm.get("is_online_multiplayer")))

	# Always spawn players in real windowed play, scene-tree transitions, OR online ENet Co-op!
	# Only skip when offline unit tests mount a map ad-hoc onto root in headless SceneTree mode.
	var is_offline_headless_adhoc: bool = (
		DisplayServer.get_name() == "headless"
		and tree.current_scene == null
		and not is_online
	)
	if is_offline_headless_adhoc:
		return spawned

	return spawn_players_now(map_root, spawn_positions)


static func spawn_players_now(
	map_root: Node3D,
	spawn_positions: Array[Vector3]
) -> Array[Node3D]:
	var spawned: Array[Node3D] = []
	var player_path: String = "res://entities/player/player_3d.tscn"
	if not ResourceLoader.exists(player_path):
		return spawned
	var player_ps: PackedScene = load(player_path) as PackedScene
	if player_ps == null:
		return spawned

	var players_holder: Node3D = map_root.get_node_or_null("PlayersContainer") as Node3D
	if players_holder == null:
		players_holder = Node3D.new()
		players_holder.name = "PlayersContainer"
		map_root.add_child(players_holder)

	var tree: SceneTree = map_root.get_tree()
	var peers: Array[int] = [1]
	var nm: Node = tree.root.get_node_or_null("NetworkManager") if (tree != null and tree.root != null) else null
	if nm != null:
		if nm.has_method("get_connected_peers"):
			var cp: Variant = nm.call("get_connected_peers")
			if typeof(cp) == TYPE_ARRAY and (cp as Array).size() > 0:
				peers.clear()
				for p_entry: Variant in (cp as Array):
					peers.append(int(p_entry))
		elif "connected_peers" in nm:
			var raw_peers: Variant = nm.get("connected_peers")
			if typeof(raw_peers) == TYPE_ARRAY and (raw_peers as Array).size() > 0:
				peers.clear()
				for p_entry2: Variant in (raw_peers as Array):
					peers.append(int(p_entry2))

	# Despawn disconnected peers cleanly
	for existing_child: Node in players_holder.get_children():
		if existing_child.name.begins_with("Player_"):
			var suffix: String = existing_child.name.trim_prefix("Player_")
			if suffix.is_valid_int() and not peers.has(suffix.to_int()):
				existing_child.queue_free()

	for idx: int in range(peers.size()):
		var pid: int = peers[idx]
		var existing_name: String = "Player_%d" % pid
		var existing_node: Node3D = players_holder.get_node_or_null(existing_name) as Node3D
		if existing_node != null:
			if nm != null and nm.has_method("get_player_mask_color") and existing_node.has_method("set_mask_color"):
				existing_node.call("set_mask_color", nm.call("get_player_mask_color", pid))
			spawned.append(existing_node)
			continue

		var ply: Node3D = player_ps.instantiate() as Node3D
		if ply == null:
			continue
		ply.name = existing_name
		if "peer_id" in ply:
			ply.set("peer_id", pid)
		ply.set_multiplayer_authority(pid)
		players_holder.add_child(ply)
		var spawn_pt: Vector3 = spawn_positions[idx % spawn_positions.size()] if spawn_positions.size() > 0 else Vector3(0.0, 1.0, 0.0)
		ply.global_position = map_root.to_global(spawn_pt)
		if nm != null and nm.has_method("get_player_mask_color") and ply.has_method("set_mask_color"):
			ply.call("set_mask_color", nm.call("get_player_mask_color", pid))
		spawned.append(ply)

	if DisplayServer.get_name() != "headless":
		var term: Node = tree.get_first_node_in_group("hideout_terminals_ui") if tree != null else null
		var pause: Node = tree.get_first_node_in_group("pause_menu") if tree != null else null
		var any_open: bool = (
			(term != null and "is_open" in term and bool(term.get("is_open")))
			or (pause != null and "is_open" in pause and bool(pause.get("is_open")))
		)
		if not any_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	return spawned
