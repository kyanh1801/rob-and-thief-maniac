class_name EvidenceTable3D
extends StaticBody3D

## Interactive Evidence Table right outside the Police Station JailCell.
## Stores confiscated player gear bundles on arrest; restores 100% of gear if rescued
## during the night, or permanently destroys unclaimed bundles at night end / 07:00!

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_ZONE_TRIGGER: int = 1 << 7

signal confiscated_bundle_stored(peer_id: int, package_data: Dictionary)
signal confiscated_gear_recovered(peer_id: int, package_data: Dictionary)
signal unclaimed_gear_destroyed(destroyed_peer_ids: Array[int])

@export var table_model_glb_path: String = "res://assets/models/props/evidence_table.glb"

var confiscated_bundles: Dictionary = {}
var police_station: Node = null

var _bundle_visual_root: Node3D = null
var _bundle_label: Label3D = null


func _init() -> void:
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_LOOT_LIGHT | LAYER_ZONE_TRIGGER
	collision_mask = LAYER_WORLD_WALL


func _ready() -> void:
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_LOOT_LIGHT | LAYER_ZONE_TRIGGER
	collision_mask = LAYER_WORLD_WALL
	add_to_group("evidence_table")
	add_to_group("interactable")
	_ensure_visuals()
	_connect_game_session()
	_refresh_bundle_visuals()


func _connect_game_session() -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_tree().root.get_node_or_null("GameSession")
	if gs != null and gs.has_signal("night_ended"):
		var cb: Callable = Callable(self, "_on_game_session_night_ended")
		if not gs.is_connected("night_ended", cb):
			gs.connect("night_ended", cb)


func _ensure_visuals() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var col := CollisionShape3D.new()
		col.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.8, 0.9, 0.95)
		col.shape = box
		col.position = Vector3(0.0, 0.45, 0.0)
		add_child(col)

	var table_vis: Node3D = get_node_or_null("TableVisualRoot") as Node3D
	if table_vis == null:
		table_vis = Node3D.new()
		table_vis.name = "TableVisualRoot"
		add_child(table_vis)

	if table_vis.get_child_count() == 0:
		var loaded: bool = false
		if not table_model_glb_path.is_empty() and ResourceLoader.exists(table_model_glb_path):
			var res: Resource = load(table_model_glb_path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				if inst is Node3D:
					inst.name = "EvidenceTableGLB"
					table_vis.add_child(inst)
					loaded = true
		if not loaded:
			var top_mesh := MeshInstance3D.new()
			top_mesh.name = "TableTop"
			var top_box := BoxMesh.new()
			top_box.size = Vector3(1.8, 0.10, 0.95)
			top_mesh.mesh = top_box
			top_mesh.position = Vector3(0.0, 0.85, 0.0)
			var wood_mat := StandardMaterial3D.new()
			wood_mat.albedo_color = Color(0.42, 0.29, 0.18, 1.0)
			wood_mat.roughness = 0.84
			top_mesh.material_override = wood_mat
			table_vis.add_child(top_mesh)

			var leg_mat := StandardMaterial3D.new()
			leg_mat.albedo_color = Color(0.24, 0.27, 0.31, 1.0)
			leg_mat.metallic = 0.75
			leg_mat.roughness = 0.35
			for lx: float in [-0.78, 0.78]:
				for lz: float in [-0.36, 0.36]:
					var leg := MeshInstance3D.new()
					var leg_box := BoxMesh.new()
					leg_box.size = Vector3(0.09, 0.80, 0.09)
					leg.mesh = leg_box
					leg.position = Vector3(lx, 0.40, lz)
					leg.material_override = leg_mat
					table_vis.add_child(leg)

	_bundle_visual_root = get_node_or_null("ConfiscatedBundleRoot") as Node3D
	if _bundle_visual_root == null:
		_bundle_visual_root = Node3D.new()
		_bundle_visual_root.name = "ConfiscatedBundleRoot"
		_bundle_visual_root.position = Vector3(0.0, 0.92, 0.0)
		add_child(_bundle_visual_root)

		var crate := MeshInstance3D.new()
		crate.name = "BundleCrateMesh"
		var crate_box := BoxMesh.new()
		crate_box.size = Vector3(0.76, 0.34, 0.50)
		crate.mesh = crate_box
		crate.position = Vector3(0.0, 0.17, 0.0)
		var crate_mat := StandardMaterial3D.new()
		crate_mat.albedo_color = Color(0.88, 0.62, 0.14, 1.0)
		crate_mat.metallic = 0.35
		crate_mat.roughness = 0.45
		crate_mat.emission_enabled = true
		crate_mat.emission = Color(0.85, 0.50, 0.08, 1.0)
		crate_mat.emission_energy_multiplier = 0.35
		crate.material_override = crate_mat
		_bundle_visual_root.add_child(crate)

		_bundle_label = Label3D.new()
		_bundle_label.name = "BundleLabel"
		_bundle_label.position = Vector3(0.0, 0.54, 0.0)
		_bundle_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_bundle_label.font_size = 24
		_bundle_label.outline_size = 7
		_bundle_label.modulate = Color(1.0, 0.86, 0.25, 1.0)
		_bundle_label.text = "[E] NHẶT LẠI TANG VẬT BỊ TỊCH THU"
		_bundle_visual_root.add_child(_bundle_label)
	else:
		_bundle_label = _bundle_visual_root.get_node_or_null("BundleLabel") as Label3D


func store_confiscated_gear(peer_id: int, pkg: Dictionary) -> void:
	if pkg.is_empty():
		return
	var merged: Dictionary = pkg.duplicate(true)
	if confiscated_bundles.has(peer_id):
		merged = _merge_packages(confiscated_bundles[peer_id] as Dictionary, merged)
	confiscated_bundles[peer_id] = merged
	_refresh_bundle_visuals()
	_broadcast_bundles_if_host()
	confiscated_bundle_stored.emit(peer_id, merged.duplicate(true))


func add_confiscated_bundle(peer_id: int, pkg: Dictionary) -> void:
	store_confiscated_gear(peer_id, pkg)


func has_confiscated_gear(peer_id: int = -1) -> bool:
	if peer_id < 0:
		return not confiscated_bundles.is_empty()
	return confiscated_bundles.has(peer_id)


func has_bundle_for_peer(peer_id: int) -> bool:
	return confiscated_bundles.has(peer_id)


func get_confiscated_bundle(peer_id: int) -> Dictionary:
	if not confiscated_bundles.has(peer_id):
		return {}
	return (confiscated_bundles[peer_id] as Dictionary).duplicate(true)


func get_confiscated_bundle_count() -> int:
	return confiscated_bundles.size()


func interact(player: Node = null) -> bool:
	if player == null:
		return false
	var peer_id: int = _extract_peer_id(player)
	return recover_gear_for_peer(peer_id, player)


func recover_gear_for_peer(peer_id: int, player: Node = null) -> bool:
	if police_station != null and police_station.has_method("is_peer_jailed"):
		if bool(police_station.call("is_peer_jailed", peer_id)):
			if player != null and player.has_method("notify_message"):
				player.call("notify_message", "Bạn vẫn đang bị nhốt trong buồng giam!")
			return false

	if not confiscated_bundles.has(peer_id):
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Không có tang vật của bạn trên bàn.")
		return false

	if _can_send_rpc() and not multiplayer.is_server():
		_rpc_client_request_recover.rpc_id(1, peer_id)

	var pkg: Dictionary = (confiscated_bundles[peer_id] as Dictionary).duplicate(true)
	confiscated_bundles.erase(peer_id)

	var pps: Node = _get_profile_store()
	if pps != null and pps.has_method("restore_confiscated_gear"):
		pps.call("restore_confiscated_gear", peer_id, pkg)

	_play_pickup_sfx()
	if player != null:
		for refresh_fn: String in ["refresh_from_profile", "on_gear_restored", "refresh_equipment_from_profile", "sync_from_profile"]:
			if player.has_method(refresh_fn):
				player.call(refresh_fn)
				break
		if player.has_method("notify_message"):
			player.call("notify_message", "Đã thu hồi 100% vũ khí, giáp & công cụ trên Bàn Tang Vật!")

	_refresh_bundle_visuals()
	_broadcast_bundles_if_host()
	confiscated_gear_recovered.emit(peer_id, pkg)
	return true


func claim_confiscated_gear(peer_id: int, player: Node = null) -> bool:
	return recover_gear_for_peer(peer_id, player)


func destroy_all_unclaimed_gear() -> int:
	var destroyed_ids: Array[int] = []
	for k: Variant in confiscated_bundles.keys():
		destroyed_ids.append(int(k))
	var count: int = destroyed_ids.size()
	confiscated_bundles.clear()
	_refresh_bundle_visuals()
	_broadcast_bundles_if_host()
	if count > 0:
		unclaimed_gear_destroyed.emit(destroyed_ids)
	return count


func destroy_unclaimed_bundles() -> int:
	return destroy_all_unclaimed_gear()


func on_night_ended(_reason: String = "night_end") -> void:
	destroy_all_unclaimed_gear()


func _on_game_session_night_ended(reason: String = "night_end", _was_wipe: bool = false) -> void:
	on_night_ended(reason)


func get_interaction_prompt(player: Node = null) -> String:
	if confiscated_bundles.is_empty():
		return "Bàn Tang Vật (Trống)"
	if player != null:
		var pid: int = _extract_peer_id(player)
		if confiscated_bundles.has(pid):
			return "[E] Lấy lại 100% Trang bị & Vũ khí bị tịch thu"
	return "Bàn Tang Vật (Có đồ bị tịch thu của đồng đội)"


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_request_recover(peer_id: int) -> void:
	if multiplayer.is_server():
		recover_gear_for_peer(peer_id, null)


func _broadcast_bundles_if_host() -> void:
	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_bundles.rpc(confiscated_bundles.duplicate(true))


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_bundles(synced_bundles: Dictionary) -> void:
	confiscated_bundles = synced_bundles.duplicate(true)
	_refresh_bundle_visuals()


func _can_send_rpc() -> bool:
	if not is_inside_tree() or multiplayer == null or multiplayer.multiplayer_peer == null:
		return false
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var nm: Node = get_tree().root.get_node_or_null("NetworkManager")
	if nm != null and "is_online_multiplayer" in nm:
		return bool(nm.get("is_online_multiplayer"))
	return false


func _play_pickup_sfx() -> void:
	if not is_inside_tree():
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		var p: Vector3 = global_position if is_inside_tree() else position
		sfx.call("play_3d", "item_pickup", p, -2.0, 0.05, false)


func _refresh_bundle_visuals() -> void:
	if _bundle_visual_root == null:
		return
	var has_any: bool = not confiscated_bundles.is_empty()
	_bundle_visual_root.visible = has_any
	if has_any and _bundle_label != null:
		_bundle_label.text = "[E] TANG VẬT BỊ TỊCH THU (%d gói)" % confiscated_bundles.size()


func _merge_packages(old_pkg: Dictionary, new_pkg: Dictionary) -> Dictionary:
	var out: Dictionary = old_pkg.duplicate(true)
	out["armor_tier"] = maxi(int(old_pkg.get("armor_tier", 0)), int(new_pkg.get("armor_tier", 0)))
	out["lockpick_count"] = int(old_pkg.get("lockpick_count", 0)) + int(new_pkg.get("lockpick_count", 0))
	out["ziptie_count"] = int(old_pkg.get("ziptie_count", 0)) + int(new_pkg.get("ziptie_count", 0))
	out["has_glass_cutter"] = bool(old_pkg.get("has_glass_cutter", false)) or bool(new_pkg.get("has_glass_cutter", false))
	out["has_stethoscope"] = bool(old_pkg.get("has_stethoscope", false)) or bool(new_pkg.get("has_stethoscope", false))

	var merged_ammo: Dictionary = (old_pkg.get("ammo_reserve", {}) as Dictionary).duplicate(true)
	var new_ammo: Dictionary = new_pkg.get("ammo_reserve", {}) as Dictionary
	for ak: Variant in new_ammo.keys():
		var a_str: String = String(ak)
		merged_ammo[a_str] = int(merged_ammo.get(a_str, 0)) + int(new_ammo[ak])
	out["ammo_reserve"] = merged_ammo

	var merged_mag: Dictionary = (old_pkg.get("magazine_ammo", {}) as Dictionary).duplicate(true)
	var new_mag: Dictionary = new_pkg.get("magazine_ammo", {}) as Dictionary
	for mk: Variant in new_mag.keys():
		var m_str: String = String(mk)
		merged_mag[m_str] = int(merged_mag.get(m_str, 0)) + int(new_mag[mk])
	out["magazine_ammo"] = merged_mag

	var combined_hotbar: Array[String] = []
	for entry: Variant in (old_pkg.get("hotbar_items", []) as Array):
		var s: String = String(entry)
		if not s.is_empty():
			combined_hotbar.append(s)
	for entry2: Variant in (new_pkg.get("hotbar_items", []) as Array):
		var s2: String = String(entry2)
		if not s2.is_empty():
			combined_hotbar.append(s2)
	out["hotbar_items"] = combined_hotbar
	return out


func _get_profile_store() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().root.get_node_or_null("PlayerProfileStore")


func _extract_peer_id(player: Node) -> int:
	var raw_pid: Variant = player.get("peer_id")
	if raw_pid != null and int(raw_pid) > 0:
		return int(raw_pid)
	if player.name.is_valid_int() and player.name.to_int() > 0:
		return player.name.to_int()
	var auth: int = player.get_multiplayer_authority()
	return auth if auth > 0 else 1
