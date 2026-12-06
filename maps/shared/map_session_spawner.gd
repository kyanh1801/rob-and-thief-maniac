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

	# In automated SceneTree headless unit tests where scenes are mounted ad-hoc on root
	# (current_scene == null in headless display), skip auto-spawning players unless requested.
	var is_headless_adhoc: bool = (
		DisplayServer.get_name() == "headless"
		and tree.current_scene == null
	)
	if is_headless_adhoc:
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
	if nm != null and "connected_peers" in nm:
		var raw_peers: Variant = nm.get("connected_peers")
		if typeof(raw_peers) == TYPE_ARRAY and (raw_peers as Array).size() > 0:
			peers.clear()
			for p_entry: Variant in (raw_peers as Array):
				peers.append(int(p_entry))

	for idx: int in range(peers.size()):
		var pid: int = peers[idx]
		var existing_name: String = "Player_%d" % pid
		if players_holder.get_node_or_null(existing_name) != null:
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
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	return spawned


static func spawn_world_loot_item(
	parent: Node3D,
	node_name: String,
	item_id: String,
	local_pos: Vector3,
	is_stolen: bool = true,
	brought_pre_heist: bool = false
) -> Node3D:
	var item_path: String = "res://entities/items/world_item_3d.tscn"
	if not ResourceLoader.exists(item_path):
		return null
	var ps: PackedScene = load(item_path) as PackedScene
	if ps == null:
		return null
	var wi: Node3D = ps.instantiate() as Node3D
	if wi == null:
		return null
	wi.name = node_name
	parent.add_child(wi)
	wi.position = local_pos
	if wi.has_method("setup_from_item_id"):
		wi.call("setup_from_item_id", item_id, brought_pre_heist, 1 if is_stolen else 0)
	else:
		wi.set("item_id", item_id)
		wi.set("is_stolen_loot", is_stolen)
		wi.set("brought_before_heist", brought_pre_heist)
	return wi
