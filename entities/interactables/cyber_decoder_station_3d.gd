class_name CyberDecoderStation3D
extends StaticBody3D

## Hideout Cyber-Decoder Workbench ("cyber_decoder_station.glb").
## Opens MinigameManager.open_cyber_decoder_minigame(self, peer_id) on live [E],
## and via complete_decode_from_minigame(peer_id) batch-boosts all eligible electronics/cards
## (GameRegistry.is_decodable_electronics_item) on pad (<= 2.8m), carried, in Hotbar, and in TacticalDuffle by 1.35x!

signal items_decoded(decoded_count: int, bonus_value_added: int, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var search_radius: float = 2.8
@export var boost_multiplier: float = 1.35
@export var display_name_vi: String = "Trạm Giải Mã Điện Tử"

var total_items_decoded: int = 0
var last_decoded_count: int = 0
var last_decoded_bonus_value: int = 0
var _decoding_in_flight: bool = false

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var pad_marker: Marker3D = get_node_or_null("InductionPadMarker") as Marker3D


func _ready() -> void:
	add_to_group("cyber_decoder_station")
	add_to_group("decoder_station")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes_and_visuals()


func find_nearby_decodable_world_items(player: Node = null) -> Array[WorldItem3D]:
	var found: Array[WorldItem3D] = []
	if player != null and is_instance_valid(player):
		for prop_name: String in ["carried_light_item", "carried_light_node", "carried_heavy_node", "carried_object"]:
			if prop_name in player:
				var c_var: Variant = player.get(prop_name)
				if c_var is WorldItem3D and is_instance_valid(c_var):
					var c_wi: WorldItem3D = c_var as WorldItem3D
					if not c_wi.is_sold_or_consumed and _is_world_item_eligible_for_decode(c_wi) and not found.has(c_wi):
						found.append(c_wi)

	if not is_inside_tree() or get_tree() == null:
		return found

	var origin: Vector3 = global_position
	for node: Node in get_tree().get_nodes_in_group("world_item"):
		if not (node is WorldItem3D) or not is_instance_valid(node):
			continue
		var wi: WorldItem3D = node as WorldItem3D
		if not wi.is_inside_tree() or wi.is_sold_or_consumed or found.has(wi):
			continue
		if wi.global_position.distance_to(origin) <= search_radius:
			if _is_world_item_eligible_for_decode(wi):
				found.append(wi)
	return found


func _is_world_item_eligible_for_decode(wi: WorldItem3D) -> bool:
	if wi == null or not is_instance_valid(wi) or wi.is_sold_or_consumed:
		return false
	if ModelLoaderHelper.is_duffle_bag_item(wi.item_id) and wi.has_duffle_payload():
		for entry: Dictionary in wi.get_duffle_payload():
			var eid: String = str(entry.get("item_id", ""))
			if ModelLoaderHelper.is_decodable_electronics_item(self, eid) and not bool(entry.get("is_decoded_boosted", false)):
				return true
		return false
	if not wi.is_stolen_loot or wi.is_decoded_boosted:
		return false
	return ModelLoaderHelper.is_decodable_electronics_item(self, wi.item_id)


func count_eligible_items(peer_id: int = 1, player: Node = null) -> int:
	var ply: Node = player if (player != null and is_instance_valid(player)) else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var count: int = 0
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	var carried_counted_in_pps: bool = false

	if pps != null and pps.has_method("count_undecoded_peer_electronics"):
		count += int(pps.call("count_undecoded_peer_electronics", peer_id))
		if pps.has_method("get_carried_item_meta"):
			var cm: Dictionary = pps.call("get_carried_item_meta", peer_id) as Dictionary
			var cid: String = str(cm.get("item_id", ""))
			if not cid.is_empty() and ModelLoaderHelper.is_decodable_electronics_item(self, cid) and not bool(cm.get("is_decoded_boosted", false)):
				carried_counted_in_pps = true
	elif pps != null:
		if pps.has_method("get_hotbar_items"):
			var hb: Variant = pps.call("get_hotbar_items", peer_id)
			if hb is Array:
				for idx: int in range((hb as Array).size()):
					var sid: String = str((hb as Array)[idx])
					if ModelLoaderHelper.is_decodable_electronics_item(self, sid):
						var already_b: bool = (
							pps.has_method("is_hotbar_slot_decoded_boosted")
							and bool(pps.call("is_hotbar_slot_decoded_boosted", peer_id, idx))
						)
						if not already_b:
							count += 1
		for d_entry: Dictionary in ModelLoaderHelper.get_duffle_items(self, peer_id):
			var did: String = str(d_entry.get("item_id", ""))
			if ModelLoaderHelper.is_decodable_electronics_item(self, did) and not bool(d_entry.get("is_decoded_boosted", false)):
				count += 1

	var carried_wi: WorldItem3D = null
	if ply != null and "carried_light_item" in ply and ply.get("carried_light_item") is WorldItem3D:
		carried_wi = ply.get("carried_light_item") as WorldItem3D

	for wi: WorldItem3D in find_nearby_decodable_world_items(ply):
		if wi == carried_wi and carried_counted_in_pps:
			continue
		if ModelLoaderHelper.is_duffle_bag_item(wi.item_id) and wi.has_duffle_payload():
			for p_entry: Dictionary in wi.get_duffle_payload():
				var pid_str: String = str(p_entry.get("item_id", ""))
				if ModelLoaderHelper.is_decodable_electronics_item(self, pid_str) and not bool(p_entry.get("is_decoded_boosted", false)):
					count += 1
		else:
			count += 1
	return count


func get_eligible_item_count(peer_id: int = 1, player: Node = null) -> int:
	return count_eligible_items(peer_id, player)


func count_decodable_items(peer_id: int = 1, player: Node = null) -> int:
	return count_eligible_items(peer_id, player)


func get_interaction_prompt(player: Node = null) -> String:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var cnt: int = count_eligible_items(peer_id, player)
	if cnt > 0:
		return "[E] Giải mã %d thiết bị / thẻ từ (Tăng x1.35 giá trị sạch)" % cnt
	return "%s (Đặt Laptop/Thẻ/Ví Crypto lại gần hoặc giữ trong túi để giải mã x1.35)" % display_name_vi


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var cnt: int = count_eligible_items(peer_id, player)
	if cnt <= 0:
		ModelLoaderHelper.play_sfx_ui(self, "ui_click", -5.0)
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Không có thẻ từ / thiết bị điện tử nào cần giải mã (x1.35)!")
		return false

	var is_live: bool = (
		player != null
		and ("_is_live_input_interaction" in player)
		and bool(player.get("_is_live_input_interaction"))
	)
	if is_live and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_decoder_minigame_on_host(mg, peer_id):
			return true

	var res: Dictionary = decode_all_eligible_items(peer_id, player)
	return int(res.get("total_boosted", 0)) > 0


func _open_decoder_minigame_on_host(mg: Node, peer_id: int) -> bool:
	var on_done := func() -> void:
		if not _decoding_in_flight and count_eligible_items(peer_id) > 0:
			complete_decode_from_minigame(peer_id)

	for fn_name: String in [
		"open_cyber_decoder_minigame",
		"open_decoder_circuit_minigame",
		"open_decoder_minigame",
		"start_cyber_decoder_minigame",
	]:
		if mg.has_method(fn_name):
			var args_meta: Array = _get_method_args_meta(mg, fn_name)
			if args_meta.size() >= 3:
				mg.call(fn_name, self, peer_id, on_done)
			elif args_meta.size() == 2:
				mg.call(fn_name, self, peer_id)
			elif args_meta.size() == 1:
				mg.call(fn_name, self)
			else:
				mg.call(fn_name)
			return true
	return false


func complete_decode_from_minigame(peer_id: int = 1) -> bool:
	_decoding_in_flight = true
	var res: Dictionary = decode_all_eligible_items(peer_id)
	_decoding_in_flight = false
	return int(res.get("total_boosted", 0)) > 0


func batch_decode_electronics(peer_id: int = 1) -> Dictionary:
	return decode_all_eligible_items(peer_id)


func decode_all_eligible_items(peer_id: int = 1, player: Node = null) -> Dictionary:
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		var preview_cnt: int = count_eligible_items(peer_id, player)
		_rpc_request_decode_all.rpc_id(1, peer_id)
		_play_decode_fx()
		return {"ok": preview_cnt > 0, "total_boosted": preview_cnt, "bonus_value_added": 0}

	var ply: Node = player if (player != null and is_instance_valid(player)) else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var boosted_total: int = 0
	var bonus_added: int = 0

	# 1. Boost Hotbar + Duffle + Profile Carried Metadata via PlayerProfileStore
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("decode_all_peer_electronics"):
		var pps_res: Dictionary = pps.call("decode_all_peer_electronics", peer_id) as Dictionary
		boosted_total += int(pps_res.get("total_boosted", 0))
		bonus_added += int(pps_res.get("bonus_value_added", 0))
	elif pps != null:
		# Fallback duffle boost if standalone
		var d_items: Array[Dictionary] = ModelLoaderHelper.get_duffle_items(self, peer_id)
		var d_changed: bool = false
		for i: int in range(d_items.size()):
			var de: Dictionary = d_items[i]
			var did: String = str(de.get("item_id", ""))
			if ModelLoaderHelper.is_decodable_electronics_item(self, did) and not bool(de.get("is_decoded_boosted", false)):
				var pre_v: int = ModelLoaderHelper.compute_slot_dict_effective_value(self, de)
				de["is_decoded_boosted"] = true
				var post_v: int = ModelLoaderHelper.compute_slot_dict_effective_value(self, de)
				de["effective_value"] = post_v
				d_items[i] = de
				boosted_total += 1
				bonus_added += maxi(0, post_v - pre_v)
				d_changed = true
		if d_changed and pps.has_method("set_duffle_items"):
			pps.call("set_duffle_items", peer_id, d_items)

	# Sync PlayerController3D local _slot_item_metadata cache so dropping a hotbar item preserves is_decoded_boosted!
	if ply != null and "_slot_item_metadata" in ply:
		var slot_cache: Variant = ply.get("_slot_item_metadata")
		if slot_cache is Dictionary:
			var sc_dict: Dictionary = slot_cache as Dictionary
			for k: Variant in sc_dict.keys():
				var entry_v: Variant = sc_dict[k]
				if entry_v is Dictionary:
					var ed: Dictionary = entry_v as Dictionary
					var eid: String = str(ed.get("item_id", ""))
					if ModelLoaderHelper.is_decodable_electronics_item(self, eid):
						ed["is_decoded_boosted"] = true
						ed["effective_value"] = ModelLoaderHelper.compute_slot_dict_effective_value(self, ed)
						sc_dict[k] = ed

	# 2. Boost physical WorldItem3Ds on/near InductionPad (<= 2.8m) & carried in hands (including thrown Duffle payloads!)
	for wi: WorldItem3D in find_nearby_decodable_world_items(ply):
		if ModelLoaderHelper.is_duffle_bag_item(wi.item_id) and wi.has_duffle_payload():
			var bag_items: Array[Dictionary] = wi.get_duffle_payload()
			var bag_changed: bool = false
			for b_i: int in range(bag_items.size()):
				var be: Dictionary = bag_items[b_i]
				var bid: String = str(be.get("item_id", ""))
				if ModelLoaderHelper.is_decodable_electronics_item(self, bid) and not bool(be.get("is_decoded_boosted", false)):
					var b_pre: int = ModelLoaderHelper.compute_slot_dict_effective_value(self, be)
					be["is_decoded_boosted"] = true
					var b_post: int = ModelLoaderHelper.compute_slot_dict_effective_value(self, be)
					be["effective_value"] = b_post
					bag_items[b_i] = be
					boosted_total += 1
					bonus_added += maxi(0, b_post - b_pre)
					bag_changed = true
			if bag_changed:
				wi.set_duffle_payload(bag_items)
		elif not wi.is_decoded_boosted:
			var w_pre: int = wi.get_effective_value()
			if wi.apply_decoded_boost(peer_id):
				var w_post: int = wi.get_effective_value()
				boosted_total += 1
				bonus_added += maxi(0, w_post - w_pre)

	if boosted_total <= 0:
		return {"ok": false, "total_boosted": 0, "bonus_value_added": 0}

	total_items_decoded += boosted_total
	last_decoded_count = boosted_total
	last_decoded_bonus_value = bonus_added
	_play_decode_fx()

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_decode_fx.rpc(boosted_total, bonus_added, peer_id)

	if ply != null and ply.has_method("notify_message"):
		ply.call("notify_message", "Đã giải mã sạch %d thiết bị/thẻ từ (x1.35 giá trị • +$%d)!" % [boosted_total, bonus_added])

	items_decoded.emit(boosted_total, bonus_added, peer_id)
	return {
		"ok": true,
		"total_boosted": boosted_total,
		"bonus_value_added": bonus_added,
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_decode_all(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	decode_all_eligible_items(pid)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_decode_fx(decoded_cnt: int, bonus_added: int, peer_id: int) -> void:
	total_items_decoded += decoded_cnt
	last_decoded_count = decoded_cnt
	last_decoded_bonus_value = bonus_added
	_play_decode_fx()
	items_decoded.emit(decoded_cnt, bonus_added, peer_id)


func _play_decode_fx() -> void:
	var pos: Vector3 = global_position + Vector3(0.0, 0.94, 0.0)
	if pad_marker != null and pad_marker.is_inside_tree():
		pos = pad_marker.global_position
	ModelLoaderHelper.play_sfx_3d(self, "decoder_lock", pos, 0.0, 0.04, true)
	if is_inside_tree():
		var burst := _DecoderCyanSparkBurst3D.new()
		burst.top_level = true
		add_child(burst)
		burst.global_position = pos


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.42, 0.96, 0.78)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.48, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if pad_marker == null:
		pad_marker = Marker3D.new()
		pad_marker.name = "InductionPadMarker"
		pad_marker.position = Vector3(0.0, 0.88, -0.06)
		add_child(pad_marker)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/cyber_decoder_station.glb"
		])
		if glb != null:
			glb.name = "CyberDecoderGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

	if get_node_or_null("DecoderLampLight") == null:
		var lamp := OmniLight3D.new()
		lamp.name = "DecoderLampLight"
		lamp.position = Vector3(0.0, 1.32, -0.08)
		lamp.light_color = Color(0.22, 0.92, 0.78)
		lamp.light_energy = 0.58
		lamp.omni_range = 3.2
		lamp.shadow_enabled = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 22.0
		lamp.distance_fade_length = 8.0
		add_child(lamp)


func _build_procedural_fallback() -> void:
	var frame_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.16, 0.19, 0.24), 0.68, 0.40)
	var pad_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.10, 0.42, 0.46), 0.25, 0.55, Color(0.05, 0.28, 0.30)
	)
	var screen_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.12, 0.56, 0.52), 0.15, 0.45, Color(0.08, 0.36, 0.34)
	)

	var desk := MeshInstance3D.new()
	desk.name = "DecoderDesk"
	var dm := BoxMesh.new()
	dm.size = Vector3(1.36, 0.84, 0.72)
	desk.mesh = dm
	desk.position = Vector3(0.0, 0.42, 0.0)
	desk.material_override = frame_mat
	visual_root.add_child(desk)

	var pad := MeshInstance3D.new()
	pad.name = "InductionPad"
	var pm := BoxMesh.new()
	pm.size = Vector3(0.62, 0.03, 0.40)
	pad.mesh = pm
	pad.position = Vector3(-0.22, 0.855, -0.08)
	pad.material_override = pad_mat
	visual_root.add_child(pad)

	var rig := MeshInstance3D.new()
	rig.name = "OscilloscopeRig"
	var rm := BoxMesh.new()
	rm.size = Vector3(0.46, 0.34, 0.28)
	rig.mesh = rm
	rig.position = Vector3(0.34, 1.01, 0.10)
	rig.material_override = screen_mat
	visual_root.add_child(rig)


func _get_method_args_meta(obj: Object, method_name: String) -> Array:
	return ModelLoaderHelper.get_cached_method_args_meta(obj, method_name)


class _DecoderCyanSparkBurst3D extends Node3D:
	var _elapsed: float = 0.0
	var _cubes: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.24, 0.96, 0.82, 0.95)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.034, 0.034, 0.034)
		for dir_v: Vector3 in [
			Vector3(0.7, 1.5, 0.6),
			Vector3(-0.7, 1.4, 0.5),
			Vector3(0.5, 1.6, -0.6),
			Vector3(-0.6, 1.3, -0.5),
			Vector3(0.0, 1.8, 0.7),
			Vector3(0.8, 1.3, -0.2),
		]:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.material_override = mat
			add_child(mi)
			_cubes.append(mi)
			_vels.append(dir_v * 1.85)

	func _process(delta: float) -> void:
		_elapsed += delta
		var fade: float = clampf(1.0 - (_elapsed / 0.34), 0.1, 1.0)
		for i: int in range(_cubes.size()):
			_vels[i].y -= 7.5 * delta
			_cubes[i].position += _vels[i] * delta
			_cubes[i].scale = Vector3.ONE * fade
		if _elapsed >= 0.34:
			queue_free()
