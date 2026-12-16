class_name SpikeStrip3D
extends StaticBody3D

## Deployable Tactical Road Spike Strip ("spike_strip.glb", $140 shop gear "spike_strip").
## Spans across an avenue lane to blow out the ballistic tires of a rolling ArmoredTruck3D!
## Retrievable via [E] before trigger (not is_spent); marks is_spent = true / is_active = false on tire blowout.

signal spike_strip_triggered(vehicle: Node3D, peer_id: int)
signal spike_strip_retrieved(peer_id: int)

const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_VEHICLE_BODY: int = 1 << 6

@export var display_name_vi: String = "Bàn Đinh Chặn Xe"
@export var strip_width_m: float = 2.65

var deployed_by_peer_id: int = 1
var is_active: bool = true
var is_spent: bool = false
var is_triggered: bool:
	get:
		return is_spent

var _spikes_node: Node3D = null
var _trigger_area: Area3D = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("spike_strip")
	add_to_group("interactable")
	add_to_group("pingable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	_ensure_nodes_and_visuals()


static func deploy_at(
	parent_node: Node,
	world_pos: Vector3,
	yaw_rad: float = 0.0,
	by_peer_id: int = 1,
	node_name: String = ""
) -> SpikeStrip3D:
	if parent_node == null or not is_instance_valid(parent_node):
		return null
	var ps: PackedScene = load("res://entities/interactables/spike_strip_3d.tscn") as PackedScene
	var strip: SpikeStrip3D = (ps.instantiate() as SpikeStrip3D) if ps != null else SpikeStrip3D.new()
	if not node_name.is_empty():
		strip.name = node_name
	strip.deployed_by_peer_id = by_peer_id
	parent_node.add_child(strip)
	if strip.is_inside_tree():
		strip.global_position = world_pos
		strip.global_rotation = Vector3(0.0, yaw_rad, 0.0)
	else:
		strip.position = world_pos
		strip.rotation = Vector3(0.0, yaw_rad, 0.0)
	return strip


func get_interaction_prompt(_player: Node = null) -> String:
	if is_spent or not is_active:
		return "%s (Đã nổ lốp xe — Hỏng đinh)" % display_name_vi
	return "[E] Thu hồi %s vào túi" % display_name_vi


func interact(player: Node = null) -> bool:
	if is_spent or not is_active:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Bàn đinh đã bị xe bọc thép cán hỏng, không thể thu hồi!")
		return false

	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_retrieve_strip.rpc_id(1, peer_id)
		return true

	return _authoritative_retrieve(peer_id, player)


func _authoritative_retrieve(peer_id: int, player: Node = null) -> bool:
	if is_spent or not is_active:
		return false
	var ply: Node = player if (player != null and is_instance_valid(player)) else ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("has_hotbar_free_slot") and not bool(pps.call("has_hotbar_free_slot", peer_id)):
		if ply != null and ply.has_method("notify_message"):
			ply.call("notify_message", "Túi Hotbar đã đầy! Không còn chỗ trống để thu hồi Bàn Đinh.")
		return false

	if pps != null and pps.has_method("add_hotbar_item"):
		if int(pps.call("add_hotbar_item", peer_id, "spike_strip")) < 0:
			return false

	is_active = false
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pocket_stash", pos, -1.5, 0.05, true)
	if ply != null:
		if ply.has_method("refresh_from_profile"):
			ply.call("refresh_from_profile")
		if ply.has_method("notify_message"):
			ply.call("notify_message", "Đã thu hồi Bàn Đinh Chặn Xe về túi Hotbar!")

	spike_strip_retrieved.emit(peer_id)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_despawn_retrieved.rpc(peer_id)
	else:
		queue_free()
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_retrieve_strip(requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
	var pid: int = sender if sender > 0 else requester_peer_id
	_authoritative_retrieve(pid)


@rpc("authority", "call_local", "reliable")
func _rpc_despawn_retrieved(peer_id: int) -> void:
	is_active = false
	spike_strip_retrieved.emit(peer_id)
	queue_free()


func _on_trigger_body_entered(body: Node3D) -> void:
	if not is_active or is_spent or body == null or not is_instance_valid(body):
		return
	if not ModelLoaderHelper.is_host_authority(self):
		return
	if body.is_in_group("armored_truck") and body.has_method("on_spike_strip_area_contact"):
		# Defer out of Jolt's Area3D physics signal flush so WantedSpawner3D & escort spawning run cleanly!
		body.call_deferred("on_spike_strip_area_contact", self, deployed_by_peer_id)


func consume_on_vehicle_hit(vehicle: Node3D, by_peer_id: int = -1) -> bool:
	if is_spent or not is_active:
		return false
	var pid: int = by_peer_id if by_peer_id > 0 else deployed_by_peer_id
	is_spent = true
	is_active = false
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "spike_tire_blowout", pos, 2.0, 0.04, true)
	_apply_spent_visual()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_spike_spent.rpc(pid)
	spike_strip_triggered.emit(vehicle, pid)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_spike_spent(by_peer_id: int) -> void:
	is_spent = true
	is_active = false
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "spike_tire_blowout", pos, 2.0, 0.04, false)
	_apply_spent_visual()
	spike_strip_triggered.emit(null, by_peer_id)


func _apply_spent_visual() -> void:
	if _spikes_node != null and is_instance_valid(_spikes_node):
		_spikes_node.scale.y = 0.32
		_spikes_node.rotation_degrees.x = 26.0
	elif visual_root != null:
		visual_root.scale.y = 0.55


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(strip_width_m, 0.14, 0.44)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.07, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/tools/spike_strip.glb"
		])
		if glb != null:
			glb.name = "StripGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

	_spikes_node = visual_root.find_child("HollowSpikes", true, false) as Node3D

	_trigger_area = get_node_or_null("TriggerArea") as Area3D
	if _trigger_area == null:
		_trigger_area = Area3D.new()
		_trigger_area.name = "TriggerArea"
		_trigger_area.collision_layer = 0
		_trigger_area.collision_mask = LAYER_VEHICLE_BODY
		_trigger_area.monitorable = false
		_trigger_area.monitoring = true
		var t_cs := CollisionShape3D.new()
		t_cs.name = "TriggerShape"
		var t_box := BoxShape3D.new()
		t_box.size = Vector3(strip_width_m + 0.35, 0.85, 1.05)
		t_cs.shape = t_box
		t_cs.position = Vector3(0.0, 0.40, 0.0)
		_trigger_area.add_child(t_cs)
		add_child(_trigger_area)
	if not _trigger_area.body_entered.is_connected(_on_trigger_body_entered):
		_trigger_area.body_entered.connect(_on_trigger_body_entered)


func _build_procedural_fallback() -> void:
	var frame := MeshInstance3D.new()
	frame.name = "StripFrame"
	var fm := BoxMesh.new()
	fm.size = Vector3(2.40, 0.04, 0.28)
	frame.mesh = fm
	frame.position = Vector3(0.0, 0.02, 0.0)
	frame.material_override = ModelLoaderHelper.make_flat_material(Color(0.92, 0.72, 0.14), 0.45, 0.45)
	visual_root.add_child(frame)

	var spikes := Node3D.new()
	spikes.name = "HollowSpikes"
	var spike_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.82, 0.86, 0.90), 0.85, 0.25)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.004
	cone.bottom_radius = 0.022
	cone.height = 0.09
	cone.radial_segments = 6
	for i: int in range(11):
		var sp := MeshInstance3D.new()
		sp.mesh = cone
		sp.position = Vector3(-1.10 + float(i) * 0.22, 0.065, 0.0)
		sp.material_override = spike_mat
		spikes.add_child(sp)
	visual_root.add_child(spikes)
