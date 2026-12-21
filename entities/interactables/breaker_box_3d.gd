class_name BreakerBox3D
extends StaticBody3D

## Exterior/garage electrical breaker box ("breaker_box.glb") in group "room_light_controller".
## Pulling the lever cuts interior house lighting across zone_aabb_local AND flips any LightSwitch3D
## inside its AABB off, enabling the 0.70x dark-room AI vision stealth multiplier!

signal breaker_toggled(lights_on_now: bool, peer_id: int)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var zone_aabb_local: AABB = AABB(Vector3(-9.0, -1.0, -9.0), Vector3(18.0, 6.0, 18.0))
@export var lights_on: bool = true

var _controlled_lights: Array[Light3D] = []
var _saved_energies: Dictionary = {}
var _emissive_fixture_mats: Array[StandardMaterial3D] = []
var _saved_fixture_emissions: Dictionary = {}
var _handle_node: Node3D = null
var _discovered_once: bool = false
var _anim_tween: Tween = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("room_light_controller")
	add_to_group("breaker_box")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	_ensure_nodes_and_visuals()
	call_deferred("_initial_discover_and_apply")


func _initial_discover_and_apply() -> void:
	refresh_controlled_lights()
	_apply_breaker_visuals(false)


func get_interaction_prompt(_player: Node = null) -> String:
	return "[E] Dập cầu dao tổng (Cắt điện toàn bộ nhà)" if lights_on else "[E] Đóng cầu dao bật lại điện"


func interact(player: Node = null) -> bool:
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	return toggle_breaker(peer_id)


func get_world_zone_aabb() -> AABB:
	var xf: Transform3D = global_transform if is_inside_tree() else transform
	return xf * zone_aabb_local


func is_point_in_dark_zone(world_pos: Vector3) -> bool:
	if lights_on:
		return false
	return get_world_zone_aabb().has_point(world_pos)


func toggle_breaker(peer_id: int = 1) -> bool:
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_toggle_breaker.rpc_id(1, peer_id)
		return true
	set_lights_state(not lights_on, peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_toggle_breaker(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		toggle_breaker(sender if sender > 0 else requester_peer_id)


func set_lights_state(turn_on: bool, peer_id: int = 1, silent: bool = false) -> void:
	if not _discovered_once:
		refresh_controlled_lights()
	lights_on = turn_on
	if not silent:
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "breaker_thunk", pos, -1.0, 0.04, true)
	_sync_child_light_switches(turn_on, peer_id)
	_apply_breaker_visuals(not silent)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_breaker_state.rpc(lights_on, peer_id, silent)
	breaker_toggled.emit(lights_on, peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_breaker_state(turn_on: bool, peer_id: int, silent: bool = false) -> void:
	if not _discovered_once:
		refresh_controlled_lights()
	lights_on = turn_on
	if not silent:
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "breaker_thunk", pos, -1.0, 0.04, false)
	_sync_child_light_switches(turn_on, peer_id)
	_apply_breaker_visuals(not silent)
	breaker_toggled.emit(lights_on, peer_id)


func _shares_house_shell_with(other: Node) -> bool:
	if other == null or not is_inside_tree() or get_tree() == null:
		return false
	var my_parent: Node = get_parent()
	if (
		my_parent == null
		or my_parent == get_tree().root
		or my_parent == get_tree().current_scene
		or not (
			my_parent.name.ends_with("_Shell")
			or my_parent.name.contains("House")
			or my_parent.name.contains("Villa")
			or my_parent.name.contains("Vault")
		)
	):
		return false
	return my_parent.is_ancestor_of(other)


func _sync_child_light_switches(turn_on: bool, peer_id: int) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var house_aabb: AABB = get_world_zone_aabb().grow(1.15)
	for sw: Node in get_tree().get_nodes_in_group("light_switch"):
		if sw != self and not (sw is BreakerBox3D) and not sw.is_in_group("breaker_box") and sw is Node3D and is_instance_valid(sw) and (sw as Node3D).is_inside_tree():
			if house_aabb.has_point((sw as Node3D).global_position) or _shares_house_shell_with(sw):
				if sw.has_method("set_lights_state"):
					var argc: int = ModelLoaderHelper.get_cached_method_arg_count(sw, "set_lights_state")
					if argc >= 3:
						sw.call("set_lights_state", turn_on, peer_id, true)
					elif argc == 2:
						sw.call("set_lights_state", turn_on, peer_id)
					else:
						sw.call("set_lights_state", turn_on)
	if not turn_on:
		for lt: Node in get_tree().get_nodes_in_group("laser_tripwire"):
			if lt is Node3D and is_instance_valid(lt) and (lt as Node3D).is_inside_tree():
				if house_aabb.has_point((lt as Node3D).global_position) or _shares_house_shell_with(lt):
					if lt.has_method("on_house_breaker_cut"):
						lt.call("on_house_breaker_cut", peer_id)
		for sd: Node in get_tree().get_nodes_in_group("smoke_detector"):
			if sd is Node3D and is_instance_valid(sd) and (sd as Node3D).is_inside_tree():
				if house_aabb.has_point((sd as Node3D).global_position) or _shares_house_shell_with(sd):
					if sd.has_method("on_house_breaker_cut"):
						sd.call("on_house_breaker_cut", peer_id)


func refresh_controlled_lights() -> void:
	_discovered_once = true
	_controlled_lights.clear()
	_emissive_fixture_mats.clear()
	if not is_inside_tree() or get_tree() == null:
		return
	var root_node: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	if root_node == null:
		return
	var world_aabb: AABB = get_world_zone_aabb().grow(1.15)
	_collect_lights_recursive(root_node, world_aabb)


func _collect_lights_recursive(node: Node, world_aabb: AABB) -> void:
	if node is OmniLight3D or node is SpotLight3D:
		var l3d: Light3D = node as Light3D
		if _is_eligible_house_light(l3d, world_aabb):
			var iid: int = l3d.get_instance_id()
			if not _saved_energies.has(iid):
				_saved_energies[iid] = l3d.light_energy
			_controlled_lights.append(l3d)
			_collect_sibling_fixture_emissive_mats(l3d.get_parent())
	for ch: Node in node.get_children():
		_collect_lights_recursive(ch, world_aabb)


func _collect_sibling_fixture_emissive_mats(fixture_parent: Node) -> void:
	if fixture_parent == null:
		return
	var fp_nm: String = fixture_parent.name.to_lower()
	if not (fp_nm.contains("backlitwin") or fp_nm.contains("frontwin") or fp_nm.contains("transomwin") or fp_nm.contains("sconce")):
		return
	for ch: Node in fixture_parent.get_children():
		if ch is MeshInstance3D:
			var mi: MeshInstance3D = ch as MeshInstance3D
			var mat: Material = mi.material_override
			if mat == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				mat = mi.mesh.surface_get_material(0)
			if mat is StandardMaterial3D and (mat as StandardMaterial3D).emission_enabled:
				var smat: StandardMaterial3D = mat as StandardMaterial3D
				var mid: int = smat.get_instance_id()
				if not _saved_fixture_emissions.has(mid):
					_saved_fixture_emissions[mid] = smat.emission_energy_multiplier
				if not _emissive_fixture_mats.has(smat):
					_emissive_fixture_mats.append(smat)


func _is_eligible_house_light(l3d: Light3D, world_aabb: AABB) -> bool:
	if l3d == null or not l3d.is_inside_tree():
		return false
	var nm_low: String = l3d.name.to_lower()
	if (
		nm_low.contains("street")
		or nm_low.contains("flashlight")
		or nm_low.contains("beacon")
		or nm_low.contains("siren")
		or nm_low.contains("headlight")
		or nm_low.contains("taillight")
	):
		return false
	var cur: Node = l3d.get_parent()
	while cur != null:
		if (
			cur.is_in_group("npc")
			or cur.is_in_group("player")
			or cur.is_in_group("npc_projectile")
			or cur.is_in_group("stealable_car")
			or cur.is_in_group("team_van")
			or cur.is_in_group("police_interceptor")
			or cur.is_in_group("armored_truck")
		):
			return false
		var p_nm: String = cur.name.to_lower()
		if p_nm.contains("streetlamp") or p_nm.contains("police"):
			return false
		cur = cur.get_parent()
	if _shares_house_shell_with(l3d):
		return true
	return world_aabb.has_point(l3d.global_position)


func _apply_breaker_visuals(animate: bool) -> void:
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()
	var target_ang: float = deg_to_rad(-28.0 if lights_on else 48.0)
	if _handle_node != null:
		if animate and is_inside_tree():
			_anim_tween = create_tween()
			_anim_tween.tween_property(_handle_node, "rotation:x", target_ang, 0.16)
		else:
			_handle_node.rotation.x = target_ang

	for l3d: Light3D in _controlled_lights:
		if l3d != null and is_instance_valid(l3d):
			l3d.visible = lights_on
			if lights_on and _saved_energies.has(l3d.get_instance_id()):
				l3d.light_energy = float(_saved_energies[l3d.get_instance_id()])
	for smat: StandardMaterial3D in _emissive_fixture_mats:
		if smat != null and is_instance_valid(smat):
			var mid: int = smat.get_instance_id()
			var base_em: float = float(_saved_fixture_emissions.get(mid, 1.0))
			smat.emission_energy_multiplier = base_em if lights_on else 0.04


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.46, 0.62, 0.24)
		collision_shape.shape = box
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/breaker_box.glb",
		])
		if inst != null:
			inst.name = "BreakerGLB"
			visual_root.add_child(inst)
		else:
			var body := MeshInstance3D.new()
			body.name = "BoxBody"
			var bm := BoxMesh.new()
			bm.size = Vector3(0.40, 0.56, 0.16)
			body.mesh = bm
			body.material_override = ModelLoaderHelper.make_flat_material(Color(0.32, 0.35, 0.39), 0.65, 0.42)
			visual_root.add_child(body)

			var stripe := MeshInstance3D.new()
			stripe.name = "HazardStripe"
			var sm := BoxMesh.new()
			sm.size = Vector3(0.32, 0.05, 0.015)
			stripe.mesh = sm
			stripe.position = Vector3(0.0, 0.18, 0.085)
			stripe.material_override = ModelLoaderHelper.make_flat_material(Color(0.95, 0.78, 0.14), 0.2, 0.5)
			visual_root.add_child(stripe)

			var h_pivot := Node3D.new()
			h_pivot.name = "BreakerHandle"
			h_pivot.position = Vector3(0.18, 0.02, 0.05)
			visual_root.add_child(h_pivot)

			var lever_stick := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.04, 0.20, 0.04)
			lever_stick.mesh = lm
			lever_stick.position = Vector3(0.0, 0.08, 0.04)
			lever_stick.material_override = ModelLoaderHelper.make_flat_material(Color(0.88, 0.22, 0.18), 0.3, 0.45)
			h_pivot.add_child(lever_stick)

	_handle_node = visual_root.find_child("BreakerHandle", true, false) as Node3D
