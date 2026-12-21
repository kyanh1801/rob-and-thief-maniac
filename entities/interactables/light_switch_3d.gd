class_name LightSwitch3D
extends StaticBody3D

## Wall light switch in group "room_light_controller" controlling interior Light3D nodes
## inside zone_aabb_local and exposing is_point_in_dark_zone(world_pos) -> bool (0.70x AI vision).

signal lights_toggled(lights_on_now: bool, peer_id: int)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var zone_aabb_local: AABB = AABB(Vector3(-5.0, -0.5, -4.5), Vector3(10.0, 4.2, 9.0))
@export var lights_on: bool = true

var _controlled_lights: Array[Light3D] = []
var _saved_energies: Dictionary = {}
var _rocker_node: Node3D = null
var _pip_mesh: MeshInstance3D = null
var _discovered_once: bool = false

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("room_light_controller")
	add_to_group("light_switch")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	_ensure_nodes_and_visuals()
	call_deferred("_initial_discover_and_apply")


func _initial_discover_and_apply() -> void:
	refresh_controlled_lights()
	_apply_light_visuals()


func get_interaction_prompt(_player: Node = null) -> String:
	if not lights_on and is_house_power_cut():
		return "[E] Công tắc đèn phòng (Mất điện — Cầu dao tổng đang cắt)"
	return "[E] Tắt đèn phòng (Ẩn thân trong tối)" if lights_on else "[E] Bật đèn phòng"


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if not lights_on and is_house_power_cut():
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -4.5, 0.06, false)
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Cầu dao tổng đang bị cắt — không có điện!")
		return false
	return toggle_lights(peer_id)


func find_cutting_breaker_box() -> Node:
	if not is_inside_tree() or get_tree() == null:
		return null
	var my_pos: Vector3 = global_position
	var my_parent: Node = get_parent()
	var valid_house_parent: bool = (
		my_parent != null
		and my_parent != get_tree().root
		and my_parent != get_tree().current_scene
		and (
			my_parent.name.ends_with("_Shell")
			or my_parent.name.contains("House")
			or my_parent.name.contains("Villa")
			or my_parent.name.contains("Vault")
		)
	)
	for brk: Node in get_tree().get_nodes_in_group("breaker_box"):
		if brk == null or brk == self or not is_instance_valid(brk) or not (brk is Node3D) or not (brk as Node3D).is_inside_tree():
			continue
		if ModelLoaderHelper.to_bool_safe(brk.get("lights_on"), true):
			continue
		if valid_house_parent and brk.get_parent() == my_parent:
			return brk
		if brk.has_method("get_world_zone_aabb"):
			var b_aabb: AABB = brk.call("get_world_zone_aabb") as AABB
			if b_aabb.grow(1.15).has_point(my_pos):
				return brk
	return null


func is_house_power_cut() -> bool:
	return find_cutting_breaker_box() != null


func get_world_zone_aabb() -> AABB:
	var xf: Transform3D = global_transform if is_inside_tree() else transform
	return xf * zone_aabb_local


func is_point_in_dark_zone(world_pos: Vector3) -> bool:
	if lights_on:
		return false
	return get_world_zone_aabb().has_point(world_pos)


func toggle_lights(peer_id: int = 1) -> bool:
	if not lights_on and is_house_power_cut():
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -4.5, 0.06, false)
		return false
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_toggle_switch.rpc_id(1, peer_id)
		return true
	set_lights_state(not lights_on, peer_id, false)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_toggle_switch(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		toggle_lights(sender if sender > 0 else requester_peer_id)


func set_lights_state(turn_on: bool, peer_id: int = 1, silent: bool = false) -> void:
	if not _discovered_once:
		refresh_controlled_lights()
	if turn_on and is_house_power_cut():
		lights_on = false
		_apply_light_visuals()
		if not silent:
			var dry_pos: Vector3 = global_position if is_inside_tree() else position
			ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", dry_pos, -4.5, 0.06, false)
		return
	lights_on = turn_on
	_apply_light_visuals()
	if not silent:
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -3.0, 0.05, false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_switch_state.rpc(lights_on, peer_id, silent)
	lights_toggled.emit(lights_on, peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_switch_state(turn_on: bool, peer_id: int, silent: bool) -> void:
	if not _discovered_once:
		refresh_controlled_lights()
	lights_on = turn_on
	_apply_light_visuals()
	if not silent:
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -3.0, 0.05, false)
	lights_toggled.emit(lights_on, peer_id)


func refresh_controlled_lights() -> void:
	_discovered_once = true
	_controlled_lights.clear()
	if not is_inside_tree() or get_tree() == null:
		return
	var root_node: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	if root_node == null:
		return
	var world_aabb: AABB = get_world_zone_aabb()
	_collect_interior_lights_recursive(root_node, world_aabb)


func _collect_interior_lights_recursive(node: Node, world_aabb: AABB) -> void:
	if node is OmniLight3D or node is SpotLight3D:
		var l3d: Light3D = node as Light3D
		if _is_eligible_room_light(l3d, world_aabb):
			var iid: int = l3d.get_instance_id()
			if not _saved_energies.has(iid):
				_saved_energies[iid] = l3d.light_energy
			_controlled_lights.append(l3d)
	for ch: Node in node.get_children():
		_collect_interior_lights_recursive(ch, world_aabb)


func _is_eligible_room_light(l3d: Light3D, world_aabb: AABB) -> bool:
	if l3d == null or not l3d.is_inside_tree():
		return false
	var nm_low: String = l3d.name.to_lower()
	if (
		nm_low.contains("porch")
		or nm_low.contains("street")
		or nm_low.contains("flashlight")
		or nm_low.contains("beacon")
		or nm_low.contains("siren")
	):
		return false
	var cur: Node = l3d.get_parent()
	while cur != null:
		if cur.is_in_group("npc") or cur.is_in_group("player") or cur.is_in_group("npc_projectile"):
			return false
		var p_nm: String = cur.name.to_lower()
		if p_nm.contains("porch") or p_nm.contains("streetlamp"):
			return false
		cur = cur.get_parent()
	return world_aabb.has_point(l3d.global_position)


func _apply_light_visuals() -> void:
	if _rocker_node != null:
		_rocker_node.rotation.x = deg_to_rad(-14.0 if lights_on else 14.0)
	if _pip_mesh != null:
		_pip_mesh.material_override = ModelLoaderHelper.make_flat_material(
			Color(0.24, 0.94, 0.52) if lights_on else Color(0.95, 0.30, 0.22),
			0.1,
			0.35,
			Color(0.18, 0.72, 0.36) if lights_on else Color(0.65, 0.14, 0.10)
		)

	for l3d: Light3D in _controlled_lights:
		if l3d != null and is_instance_valid(l3d):
			l3d.visible = lights_on
			if lights_on and _saved_energies.has(l3d.get_instance_id()):
				l3d.light_energy = float(_saved_energies[l3d.get_instance_id()])


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.24, 0.30, 0.12)
		collision_shape.shape = box
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/light_switch.glb",
		])
		if inst != null:
			inst.name = "LightSwitchGLB"
			visual_root.add_child(inst)
		else:
			var plate := MeshInstance3D.new()
			plate.name = "SwitchPlate"
			var pm := BoxMesh.new()
			pm.size = Vector3(0.14, 0.20, 0.03)
			plate.mesh = pm
			plate.material_override = ModelLoaderHelper.make_flat_material(Color(0.90, 0.90, 0.88), 0.1, 0.55)
			visual_root.add_child(plate)

			var rocker := MeshInstance3D.new()
			rocker.name = "RockerToggle"
			var rm := BoxMesh.new()
			rm.size = Vector3(0.05, 0.09, 0.035)
			rocker.mesh = rm
			rocker.position = Vector3(0.0, 0.0, 0.02)
			rocker.material_override = ModelLoaderHelper.make_flat_material(Color(0.82, 0.84, 0.86), 0.15, 0.45)
			visual_root.add_child(rocker)

	_rocker_node = visual_root.find_child("RockerToggle", true, false) as Node3D
	if visual_root.get_node_or_null("StatusPip") == null:
		_pip_mesh = MeshInstance3D.new()
		_pip_mesh.name = "StatusPip"
		var sm := BoxMesh.new()
		sm.size = Vector3(0.024, 0.012, 0.02)
		_pip_mesh.mesh = sm
		_pip_mesh.position = Vector3(0.0, 0.075, 0.022)
		visual_root.add_child(_pip_mesh)
	else:
		_pip_mesh = visual_root.get_node_or_null("StatusPip") as MeshInstance3D
