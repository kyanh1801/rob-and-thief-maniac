class_name AutoloadBridge
extends RefCounted


static func get_autoload(tree: SceneTree, node_name: String) -> Node:
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(node_name)


static func play_ui_click(tree: SceneTree, vol_db: float = -4.0) -> void:
	play_sfx_ui(tree, "ui_click", vol_db)


static func play_sfx_ui(tree: SceneTree, sfx_id: String, vol_db: float = -3.0) -> void:
	var sfx: Node = get_autoload(tree, "SfxManager")
	if sfx != null and sfx.has_method("play_ui"):
		sfx.call("play_ui", sfx_id, vol_db)


static func has_stethoscope(tree: SceneTree, peer_id: int) -> bool:
	var pps: Node = get_autoload(tree, "PlayerProfileStore")
	if pps != null and pps.has_method("get_has_stethoscope"):
		return bool(pps.call("get_has_stethoscope", peer_id))
	return false


static func process_loot_sale(tree: SceneTree, amount: int) -> void:
	if amount <= 0 or tree == null:
		return
	var gs: Node = get_autoload(tree, "GameSession")
	if gs == null:
		return
	if is_host_authority(tree):
		if gs.has_method("process_loot_sale"):
			gs.call("process_loot_sale", amount)
	elif gs.has_method("_rpc_request_loot_sale"):
		gs.call("rpc_id", 1, "_rpc_request_loot_sale", amount)
	elif gs.has_method("process_loot_sale"):
		gs.call("process_loot_sale", amount)


static var _is_quitting: bool = false


const _CORE_AUTOLOAD_NAMES: Array[String] = [
	"GameRegistry",
	"SfxManager",
	"NoiseBus",
	"VoiceRadioBus",
	"PlayerProfileStore",
	"NetworkManager",
	"GameSession",
	"SettingsManager",
]


static func safe_quit_game(tree: SceneTree) -> void:
	if tree == null or _is_quitting:
		return
	_is_quitting = true
	var vrb: Node = get_autoload(tree, "VoiceRadioBus")
	if vrb != null and vrb.has_method("safe_shutdown_audio"):
		vrb.call("safe_shutdown_audio")
	var sfx: Node = get_autoload(tree, "SfxManager")
	if sfx != null and sfx.has_method("safe_shutdown_sfx"):
		sfx.call("safe_shutdown_sfx")
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm != null and nm.has_method("disconnect_network"):
		nm.call("disconnect_network")
	# Queue-free active 3D/UI scenes before RenderingDevice teardown so D3D12 flushes SkyRD/ReflectionAtlas/Texture RIDs cleanly!
	if tree.root != null:
		MapArchBuilder.release_world_environments_recursive(tree.root)
		for ch: Node in tree.root.get_children():
			if ch != null and is_instance_valid(ch) and not (String(ch.name) in _CORE_AUTOLOAD_NAMES):
				ch.queue_free()
	await tree.process_frame
	await tree.process_frame
	MapArchBuilder.clear_static_gpu_caches()
	await tree.process_frame
	# Defer quit so any awaiting caller coroutine unwinds & drops local PackedScene/Material refs before RenderingDevice::finalize()!
	tree.call_deferred("quit", 0)


static func set_world_labels_visible(tree: SceneTree, vis: bool) -> void:
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group("world_label_3d"):
		if node is Node3D:
			(node as Node3D).visible = vis


static func open_settings_ui(host_parent: Node, initial_tab: int = 0) -> Node:
	if host_parent == null or not is_instance_valid(host_parent):
		return null
	var tree: SceneTree = host_parent.get_tree() if host_parent.is_inside_tree() else null
	var existing: Node = null
	if tree != null:
		existing = tree.get_first_node_in_group("settings_ui")
	if existing == null or not is_instance_valid(existing):
		var scene_path: String = "res://ui/shared/settings_ui.tscn"
		if ResourceLoader.exists(scene_path):
			var ps: PackedScene = load(scene_path) as PackedScene
			if ps != null:
				existing = ps.instantiate()
		if existing == null:
			return null
		host_parent.add_child(existing)
	if existing.has_method("open_settings"):
		existing.call("open_settings", initial_tab)
	return existing


static func _node_flag_is_true(n: Node, prop_or_method: String) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n.has_method(prop_or_method):
		var r: Variant = n.call(prop_or_method)
		return bool(r) if typeof(r) == TYPE_BOOL else false
	if prop_or_method in n:
		var v: Variant = n.get(prop_or_method)
		return bool(v) if typeof(v) == TYPE_BOOL else false
	return false


static func is_any_blocking_modal_open(tree: SceneTree, ignore_node: Node = null) -> bool:
	if tree == null:
		return false
	if tree.current_scene != null and tree.current_scene != ignore_node:
		var cs_name: String = String(tree.current_scene.name)
		if cs_name == "MainMenu" or tree.current_scene.is_in_group("main_menu"):
			return true
	for grp: String in [
		"settings_ui",
		"pause_menu",
		"pause_menu_ui",
		"hideout_terminals_ui",
		"minigame_overlay_host",
		"night_summary_ui",
	]:
		for n: Node in tree.get_nodes_in_group(grp):
			if n == null or not is_instance_valid(n) or n == ignore_node:
				continue
			if _node_flag_is_true(n, "is_open") or _node_flag_is_true(n, "is_minigame_active") or _node_flag_is_true(n, "is_rebinding"):
				return true
	for hud_n: Node in tree.get_nodes_in_group("hud"):
		if hud_n != null and is_instance_valid(hud_n) and hud_n != ignore_node:
			if _node_flag_is_true(hud_n, "_chat_open"):
				return true
	return false


static func is_any_ui_modal_open(tree: SceneTree, ignore_node: Node = null) -> bool:
	return is_any_blocking_modal_open(tree, ignore_node)


static func get_local_peer_id(tree: SceneTree) -> int:
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm != null and nm.has_method("get_local_peer_id"):
		return int(nm.call("get_local_peer_id"))
	if tree != null and tree.get_multiplayer() != null and tree.get_multiplayer().has_multiplayer_peer():
		var uid: int = tree.get_multiplayer().get_unique_id()
		if uid > 0:
			return uid
	return 1


static func is_host_authority(tree: SceneTree) -> bool:
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm != null and nm.has_method("is_host"):
		return bool(nm.call("is_host"))
	if tree == null or tree.get_multiplayer() == null:
		return true
	if not tree.get_multiplayer().has_multiplayer_peer():
		return true
	return tree.get_multiplayer().is_server()


static func set_hardcore_mode(tree: SceneTree, hardcore: bool) -> void:
	var gs: Node = get_autoload(tree, "GameSession")
	if gs == null:
		return
	var mode_int: int = 1 if hardcore else 0
	if gs.has_method("set_game_mode"):
		gs.call("set_game_mode", mode_int)
	elif "game_mode" in gs:
		gs.set("game_mode", mode_int)


static func is_hardcore_mode(tree: SceneTree) -> bool:
	var gs: Node = get_autoload(tree, "GameSession")
	if gs == null:
		return false
	if gs.has_method("is_hardcore_mode"):
		return bool(gs.call("is_hardcore_mode"))
	if "game_mode" in gs:
		return int(gs.get("game_mode")) == 1
	return false


static func set_local_player_customization(tree: SceneTree, player_name: String, mask_color: Color) -> void:
	var peer_id: int = get_local_peer_id(tree)
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm != null:
		if nm.has_method("set_player_name"):
			nm.call("set_player_name", peer_id, player_name)
		if nm.has_method("set_player_mask_color"):
			nm.call("set_player_mask_color", peer_id, mask_color)


static func start_solo_session(
	tree: SceneTree,
	hardcore: bool,
	player_name: String = "Siêu Trộm",
	mask_color: Color = Color(0.88, 0.20, 0.24, 1.0)
) -> bool:
	var mode_int: int = 1 if hardcore else 0
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm != null and nm.has_method("start_solo_game"):
		nm.call("start_solo_game", player_name, mask_color)
	var gs: Node = get_autoload(tree, "GameSession")
	if gs != null and gs.has_method("start_new_campaign"):
		gs.call("start_new_campaign", mode_int, true)
		return true
	return transition_to_map(tree, "hideout", "res://maps/hideout/hideout_map.tscn")


static func host_coop_session(
	tree: SceneTree,
	port: int,
	hardcore: bool,
	player_name: String = "Chủ Phòng",
	mask_color: Color = Color(0.88, 0.20, 0.24, 1.0)
) -> bool:
	var mode_int: int = 1 if hardcore else 0
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm != null and nm.has_method("host_game"):
		var err: int = int(nm.call("host_game", port, 4, player_name, mask_color))
		if err != OK:
			return false
	var gs: Node = get_autoload(tree, "GameSession")
	if gs != null and gs.has_method("start_new_campaign"):
		gs.call("start_new_campaign", mode_int, true)
		return true
	return transition_to_map(tree, "hideout", "res://maps/hideout/hideout_map.tscn")


static func join_coop_session(
	tree: SceneTree,
	ip: String,
	port: int,
	player_name: String = "Đồng Đội",
	mask_color: Color = Color(0.16, 0.78, 0.62, 1.0)
) -> bool:
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm == null:
		return false
	if nm.has_method("join_game"):
		var err: int = int(nm.call("join_game", ip, port, player_name, mask_color))
		return err == OK
	return false


static func transition_to_map(tree: SceneTree, map_id: String, fallback_scene_path: String) -> bool:
	if tree == null:
		return false
	var gs: Node = get_autoload(tree, "GameSession")
	if map_id != "hideout" and gs != null and gs.has_method("start_heist_night"):
		if bool(gs.call("start_heist_night", map_id)):
			return true
	var nm: Node = get_autoload(tree, "NetworkManager")
	if nm != null and nm.has_method("request_change_map"):
		if bool(nm.call("request_change_map", map_id)):
			return true
	if ResourceLoader.exists(fallback_scene_path):
		return tree.change_scene_to_file(fallback_scene_path) == OK
	return false


static func get_wallet_cash(tree: SceneTree, peer_id: int) -> int:
	var pps: Node = get_autoload(tree, "PlayerProfileStore")
	if pps != null and pps.has_method("get_wallet_cash"):
		return int(pps.call("get_wallet_cash", peer_id))
	return 0


static func get_cut_percent_display(tree: SceneTree, peer_id: int) -> int:
	var pps: Node = get_autoload(tree, "PlayerProfileStore")
	if pps != null and pps.has_method("get_cut_percent"):
		var raw: float = float(pps.call("get_cut_percent", peer_id))
		if raw <= 1.0:
			return roundi(raw * 100.0)
		return roundi(raw)
	var lv: int = get_skill_level(tree, peer_id, "cut_bonus_lv")
	return mini(20 + lv * 5, 40)


static func get_skill_level(tree: SceneTree, peer_id: int, skill_key: String) -> int:
	var pps: Node = get_autoload(tree, "PlayerProfileStore")
	if pps != null and pps.has_method("get_skill_level"):
		return int(pps.call("get_skill_level", peer_id, skill_key))
	return 0


static func get_armor_tier(tree: SceneTree, peer_id: int) -> int:
	var pps: Node = get_autoload(tree, "PlayerProfileStore")
	if pps != null and pps.has_method("get_armor_tier"):
		return int(pps.call("get_armor_tier", peer_id))
	return 0


static func get_hotbar_max_slots(tree: SceneTree, peer_id: int) -> int:
	var pps: Node = get_autoload(tree, "PlayerProfileStore")
	if pps != null and pps.has_method("get_max_hotbar_slots"):
		return clampi(int(pps.call("get_max_hotbar_slots", peer_id)), 5, 10)
	return clampi(5 + get_skill_level(tree, peer_id, "hotbar_slots_lv"), 5, 10)


static func get_utility_counts(tree: SceneTree, peer_id: int) -> Dictionary:
	var out: Dictionary = {
		"lockpick_count": 0,
		"ziptie_count": 0,
		"has_glass_cutter": false,
		"has_stethoscope": false,
	}
	var pps: Node = get_autoload(tree, "PlayerProfileStore")
	if pps == null:
		return out
	if pps.has_method("get_lockpick_count"):
		out["lockpick_count"] = int(pps.call("get_lockpick_count", peer_id))
	if pps.has_method("get_ziptie_count"):
		out["ziptie_count"] = int(pps.call("get_ziptie_count", peer_id))
	if pps.has_method("get_has_glass_cutter"):
		out["has_glass_cutter"] = bool(pps.call("get_has_glass_cutter", peer_id))
	if pps.has_method("get_has_stethoscope"):
		out["has_stethoscope"] = bool(pps.call("get_has_stethoscope", peer_id))
	return out
