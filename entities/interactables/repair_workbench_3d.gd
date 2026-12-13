class_name RepairWorkbench3D
extends StaticBody3D

## Hideout Fragile Loot Repair Workbench ("repair_workbench.glb").
## Restores dented fragile WorldItem3D loot (condition_pct < 100%) back to 100.0% full sale value!
## Live [E] opens open_repair_minigame on minigame_overlay_host; programmatic calls repair synchronously.

signal item_repaired(item: Node3D, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var search_radius: float = 2.35
@export var display_name_vi: String = "Bàn Hàn Phục Hồi Đồ Vỡ"

var last_repaired_item: WorldItem3D = null
var total_items_repaired: int = 0
var _pending_minigame_item: WeakRef = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var cradle_marker: Marker3D = get_node_or_null("CradleMarker") as Marker3D


func _ready() -> void:
	add_to_group("repair_workbench")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes_and_visuals()


func find_nearest_damaged_item(player: Node = null) -> WorldItem3D:
	return find_repairable_item(player)


func find_repairable_item(player: Node = null) -> WorldItem3D:
	if player != null and is_instance_valid(player):
		for prop_name: String in ["carried_heavy_node", "carried_object", "carried_light_item", "carried_light_node"]:
			if prop_name in player:
				var candidate: Variant = player.get(prop_name)
				if candidate is WorldItem3D and is_instance_valid(candidate):
					var c_wi: WorldItem3D = candidate as WorldItem3D
					if not c_wi.is_sold_or_consumed and c_wi.condition_pct < 99.95:
						return c_wi

	if not is_inside_tree() or get_tree() == null:
		return null

	var origin: Vector3 = global_position
	var best_item: WorldItem3D = null
	var best_score: float = INF
	for node: Node in get_tree().get_nodes_in_group("world_item"):
		if not (node is WorldItem3D) or not is_instance_valid(node):
			continue
		var wi: WorldItem3D = node as WorldItem3D
		if not wi.is_inside_tree() or wi.is_sold_or_consumed or wi.condition_pct >= 99.95:
			continue
		var dist: float = wi.global_position.distance_to(origin)
		if dist <= search_radius:
			var score: float = dist + (wi.condition_pct * 0.01)
			if score < best_score:
				best_score = score
				best_item = wi
	return best_item


func get_interaction_prompt(player: Node = null) -> String:
	var target: WorldItem3D = find_repairable_item(player)
	if target != null:
		var lbl: String = target.display_name_vi if not target.display_name_vi.is_empty() else target.item_id
		return "[E] Hàn phục hồi %s (%d%% -> 100%% giá gốc)" % [lbl, clampi(roundi(target.condition_pct), 1, 99)]
	return "%s (Bê hoặc đặt đồ bị móp lại gần để phục hồi 100%%)" % display_name_vi


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var target: WorldItem3D = find_repairable_item(player)
	if target == null:
		ModelLoaderHelper.play_sfx_ui(self, "ui_click", -5.0)
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Không có món đồ bị móp/vỡ nào quanh Bàn Hàn Phục Hồi!")
		return false

	var is_live: bool = (
		player != null
		and ("_is_live_input_interaction" in player)
		and bool(player.get("_is_live_input_interaction"))
	)
	if is_live and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_repair_minigame_on_host(mg, target, peer_id):
			return true

	return repair_item(target, peer_id) >= 99.95


func _open_repair_minigame_on_host(mg: Node, target_item: WorldItem3D, peer_id: int) -> bool:
	_pending_minigame_item = weakref(target_item)
	var weak_item: WeakRef = weakref(target_item)
	var on_done := func() -> void:
		var wi_obj: Object = weak_item.get_ref()
		if wi_obj is WorldItem3D and is_instance_valid(wi_obj):
			repair_item(wi_obj as WorldItem3D, peer_id)

	for fn_name: String in ["open_repair_minigame", "open_repair_bench_minigame", "start_repair_minigame"]:
		if mg.has_method(fn_name):
			var args_meta: Array = _get_method_args_meta(mg, fn_name)
			var first_obj: Object = target_item
			if not args_meta.is_empty():
				var a0_name: String = String((args_meta[0] as Dictionary).get("name", "")).to_lower()
				if a0_name.contains("bench") or a0_name.contains("station") or a0_name.contains("workbench"):
					first_obj = self
			if args_meta.size() >= 3:
				var a1_type: int = int((args_meta[1] as Dictionary).get("type", 0))
				var a1_name: String = String((args_meta[1] as Dictionary).get("name", "")).to_lower()
				if a1_type == TYPE_INT or a1_name.contains("peer"):
					mg.call(fn_name, first_obj, peer_id, on_done)
				else:
					mg.call(fn_name, self, target_item, peer_id)
			elif args_meta.size() == 2:
				mg.call(fn_name, first_obj, peer_id)
			elif args_meta.size() == 1:
				mg.call(fn_name, first_obj)
			else:
				mg.call(fn_name)
			return true
	return false


func complete_repair_from_minigame(peer_id: int = 1, item_override: Object = null) -> bool:
	if item_override is WorldItem3D and is_instance_valid(item_override):
		return repair_item(item_override as WorldItem3D, peer_id) >= 99.95
	if _pending_minigame_item != null:
		var ref: Object = _pending_minigame_item.get_ref()
		if ref is WorldItem3D and is_instance_valid(ref):
			return repair_item(ref as WorldItem3D, peer_id) >= 99.95
	return repair_nearest_damaged_item(peer_id)


func repair_nearest_damaged_item(peer_id: int = 1, player: Node = null) -> bool:
	var ply: Node = player if player != null else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var target: WorldItem3D = find_repairable_item(ply)
	if target == null:
		return false
	return repair_item(target, peer_id) >= 99.95


func repair_item(target: WorldItem3D, peer_id: int = 1) -> float:
	if target == null or not is_instance_valid(target) or target.is_sold_or_consumed:
		return 0.0

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_repair_item.rpc_id(1, target.get_path(), peer_id)
		target.condition_pct = 100.0
		_play_repair_fx(target)
		return 100.0

	if target.has_method("restore_full_condition"):
		target.call("restore_full_condition", peer_id)
	else:
		target.condition_pct = 100.0

	last_repaired_item = target
	total_items_repaired += 1
	_play_repair_fx(target)

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_repair_fx.rpc(target.get_path(), peer_id)

	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	if ply != null and ply.has_method("notify_message"):
		var lbl: String = target.display_name_vi if not target.display_name_vi.is_empty() else target.item_id
		ply.call("notify_message", "Đã hàn phục hồi %s lên 100%% Độ Mới!" % lbl)

	item_repaired.emit(target, peer_id)
	return target.condition_pct


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_repair_item(item_path: NodePath, requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	var node: Node = get_node_or_null(item_path)
	if node is WorldItem3D:
		repair_item(node as WorldItem3D, pid)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_repair_fx(item_path: NodePath, peer_id: int) -> void:
	var node: Node = get_node_or_null(item_path)
	if node is WorldItem3D:
		var wi: WorldItem3D = node as WorldItem3D
		wi.condition_pct = 100.0
		last_repaired_item = wi
		total_items_repaired += 1
		_play_repair_fx(wi)
		item_repaired.emit(wi, peer_id)


func _play_repair_fx(target: Node3D) -> void:
	var pos: Vector3 = global_position + Vector3(0.0, 0.92, 0.0)
	if target != null and is_instance_valid(target) and target.is_inside_tree():
		pos = target.global_position + Vector3(0.0, 0.18, 0.0)
	elif cradle_marker != null and cradle_marker.is_inside_tree():
		pos = cradle_marker.global_position
	ModelLoaderHelper.play_sfx_3d(self, "wrench_repair", pos, -0.5, 0.05, true)
	if is_inside_tree():
		var burst := _RepairGoldSparkBurst3D.new()
		burst.top_level = true
		add_child(burst)
		burst.global_position = pos


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.48, 0.96, 0.80)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.48, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if cradle_marker == null:
		cradle_marker = Marker3D.new()
		cradle_marker.name = "CradleMarker"
		cradle_marker.position = Vector3(0.0, 0.86, 0.06)
		add_child(cradle_marker)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/repair_workbench.glb"
		])
		if glb != null:
			glb.name = "WorkbenchGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

	if get_node_or_null("WorkLampLight") == null:
		var lamp := OmniLight3D.new()
		lamp.name = "WorkLampLight"
		lamp.position = Vector3(0.28, 1.38, 0.16)
		lamp.light_color = Color(1.0, 0.84, 0.46)
		lamp.light_energy = 0.85
		lamp.omni_range = 3.6
		add_child(lamp)


func _build_procedural_fallback() -> void:
	var steel_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.20, 0.23, 0.28), 0.65, 0.42)
	var wood_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.46, 0.30, 0.17), 0.05, 0.82)
	var pad_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.14, 0.46, 0.36), 0.10, 0.72)

	var frame := MeshInstance3D.new()
	frame.name = "BenchFrame"
	var fm := BoxMesh.new()
	fm.size = Vector3(1.42, 0.80, 0.74)
	frame.mesh = fm
	frame.position = Vector3(0.0, 0.40, 0.0)
	frame.material_override = steel_mat
	visual_root.add_child(frame)

	var top_plank := MeshInstance3D.new()
	top_plank.name = "BenchTop"
	var tm := BoxMesh.new()
	tm.size = Vector3(1.48, 0.06, 0.78)
	top_plank.mesh = tm
	top_plank.position = Vector3(0.0, 0.83, 0.0)
	top_plank.material_override = wood_mat
	visual_root.add_child(top_plank)

	var pad := MeshInstance3D.new()
	pad.name = "ItemCradlePad"
	var pm := BoxMesh.new()
	pm.size = Vector3(0.68, 0.025, 0.44)
	pad.mesh = pm
	pad.position = Vector3(0.0, 0.87, 0.05)
	pad.material_override = pad_mat
	visual_root.add_child(pad)


func _get_method_args_meta(obj: Object, method_name: String) -> Array:
	for md: Dictionary in obj.get_method_list():
		if String(md.get("name", "")) == method_name:
			return md.get("args", []) as Array
	return []


class _RepairGoldSparkBurst3D extends Node3D:
	var _elapsed: float = 0.0
	var _cubes: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.86, 0.28, 0.96)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.036, 0.036, 0.036)
		for dir_v: Vector3 in [
			Vector3(0.8, 1.4, 0.6),
			Vector3(-0.8, 1.5, 0.5),
			Vector3(0.5, 1.6, -0.7),
			Vector3(-0.6, 1.3, -0.6),
			Vector3(0.0, 1.8, 0.8),
			Vector3(0.9, 1.2, -0.2),
		]:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.material_override = mat
			add_child(mi)
			_cubes.append(mi)
			_vels.append(dir_v * 1.9)

	func _process(delta: float) -> void:
		_elapsed += delta
		var fade: float = clampf(1.0 - (_elapsed / 0.34), 0.1, 1.0)
		for i: int in range(_cubes.size()):
			_vels[i].y -= 8.5 * delta
			_cubes[i].position += _vels[i] * delta
			_cubes[i].scale = Vector3.ONE * fade
		if _elapsed >= 0.34:
			queue_free()
