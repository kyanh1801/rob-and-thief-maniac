class_name ACUnit3D
extends StaticBody3D

## Backyard outdoor HVAC condenser ("ac_outdoor_unit.glb") with continuously spinning FanBlades.
## Interacting [E] with "ac_sleep_gas" in Hotbar consumes 1 canister, fills house_interior_aabb_world
## with translucent cyan sleep mist for 12.0s, knocks out indoor Civilians/Guards for 60.0s,
## and applies gradual sleep-gas exposure to any player lingering inside!

signal sleep_gas_deployed(peer_id: int, duration_sec: float)
signal sleep_gas_cleared()

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var house_interior_aabb_world: AABB = AABB()
@export var house_interior_aabb_local: AABB = AABB(Vector3(-8.0, -0.3, -8.0), Vector3(12.0, 3.8, 12.0))
@export var gas_duration_sec: float = 12.0
@export var npc_sleep_duration_sec: float = 60.0

var is_gas_active: bool = false
var gas_remaining_sec: float = 0.0

var _fan_blades_node: Node3D = null
var _mist_root: Node3D = null
var _mist_puffs: Array[MeshInstance3D] = []
var _mist_phase: float = 0.0

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("ac_unit")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	_ensure_nodes_and_visuals()


func _process(delta: float) -> void:
	if _fan_blades_node != null:
		var fan_spd: float = 11.5 if is_gas_active else 5.2
		_fan_blades_node.rotation.z = fmod(_fan_blades_node.rotation.z + delta * fan_spd, TAU)

	if is_gas_active and not _mist_puffs.is_empty():
		_mist_phase += delta * 1.8
		var fade: float = clampf(gas_remaining_sec / 2.0, 0.0, 1.0)
		for i: int in range(_mist_puffs.size()):
			var puff: MeshInstance3D = _mist_puffs[i]
			if puff != null and is_instance_valid(puff):
				puff.position.y = 0.85 + 0.25 * sin(_mist_phase + float(i) * 1.1)
				puff.rotation.y = _mist_phase * 0.25 + float(i) * 0.7
				puff.scale = Vector3.ONE * (0.90 + 0.15 * sin(_mist_phase * 0.8 + float(i))) * maxf(fade, 0.15)


func _physics_process(delta: float) -> void:
	if is_gas_active:
		step_gas(delta)


func get_effective_interior_aabb() -> AABB:
	if house_interior_aabb_world.size.length_squared() > 0.01:
		return house_interior_aabb_world
	var xf: Transform3D = global_transform if is_inside_tree() else transform
	return xf * house_interior_aabb_local


func get_interaction_prompt(player: Node = null) -> String:
	if is_gas_active:
		return "Cục nóng Điều hòa (Đang bơm Khí Mê: còn %ds — Cẩn thận khi vào nhà!)" % ceili(gas_remaining_sec)
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("has_hotbar_item") and bool(pps.call("has_hotbar_item", peer_id, "ac_sleep_gas")):
		return "[E] Bơm Bình Khí Mê vào Điều Hòa (Ru ngủ cả nhà 60s)"
	return "Cục nóng Điều hòa (Cần mua Bình Khí Mê Điều Hòa tại Căn cứ)"


func interact(player: Node = null) -> bool:
	if is_gas_active:
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Điều hòa đang bơm khí mê vào trong nhà!")
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var ok: bool = try_inject_sleep_gas(peer_id, true)
	if not ok and player != null and player.has_method("notify_message"):
		player.call("notify_message", "Cần có Bình Khí Mê Điều Hòa trong túi Hotbar!")
	elif ok and player != null and player.has_method("refresh_from_profile"):
		player.call("refresh_from_profile")
	return ok


func try_inject_sleep_gas(peer_id: int = 1, consume_from_hotbar: bool = true) -> bool:
	if is_gas_active:
		return false
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if consume_from_hotbar:
		if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "ac_sleep_gas")):
			return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_inject_gas.rpc_id(1, peer_id, consume_from_hotbar)
		return true

	if consume_from_hotbar and pps != null and pps.has_method("remove_hotbar_item"):
		if not bool(pps.call("remove_hotbar_item", peer_id, "ac_sleep_gas")):
			return false

	_activate_gas_local(peer_id)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_gas_state.rpc(true, gas_duration_sec, peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_inject_gas(requester_peer_id: int, consume_from_hotbar: bool) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		try_inject_sleep_gas(sender if sender > 0 else requester_peer_id, consume_from_hotbar)


func _activate_gas_local(peer_id: int) -> void:
	is_gas_active = true
	gas_remaining_sec = gas_duration_sec
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "gas_hiss", pos, 0.0, 0.04, false)
	ModelLoaderHelper.record_heist_stat(self, "ac_gas_used", 1.0)
	_spawn_gas_mist_visuals()
	_apply_gas_to_occupants(0.0, true)
	sleep_gas_deployed.emit(peer_id, gas_duration_sec)


func step_gas(delta: float) -> void:
	if not is_gas_active:
		return
	_apply_gas_to_occupants(delta, false)
	gas_remaining_sec = maxf(0.0, gas_remaining_sec - delta)
	if gas_remaining_sec <= 0.0:
		_clear_gas_local()
		if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
			_rpc_sync_gas_state.rpc(false, 0.0, 0)


func _apply_gas_to_occupants(delta: float, initial_burst: bool) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var zone: AABB = get_effective_interior_aabb()

	if ModelLoaderHelper.is_host_authority(self):
		var detector_zone: AABB = zone.grow(0.45)
		for det: Node in get_tree().get_nodes_in_group("smoke_detector"):
			if det is Node3D and is_instance_valid(det) and (det as Node3D).is_inside_tree():
				if detector_zone.has_point((det as Node3D).global_position) and det.has_method("on_gas_detected_in_zone"):
					det.call("on_gas_detected_in_zone", 0)

		for npc: Node in get_tree().get_nodes_in_group("npc"):
			if npc is Node3D and is_instance_valid(npc) and (npc as Node3D).is_inside_tree():
				var npos: Vector3 = (npc as Node3D).global_position + Vector3(0.0, 0.6, 0.0)
				if zone.has_point(npos) and npc.has_method("apply_ac_sleep_gas"):
					npc.call("apply_ac_sleep_gas", npc_sleep_duration_sec)

	if delta > 0.0 or initial_burst:
		for ply: Node in get_tree().get_nodes_in_group("players"):
			if ply is Node3D and is_instance_valid(ply) and (ply as Node3D).is_inside_tree():
				var ppos: Vector3 = (ply as Node3D).global_position + Vector3(0.0, 0.8, 0.0)
				if zone.has_point(ppos) and ply.has_method("apply_sleep_gas_exposure"):
					ply.call("apply_sleep_gas_exposure", maxf(delta, 0.016))


func _clear_gas_local() -> void:
	is_gas_active = false
	gas_remaining_sec = 0.0
	_mist_puffs.clear()
	if _mist_root != null and is_instance_valid(_mist_root):
		_mist_root.queue_free()
	_mist_root = null
	sleep_gas_cleared.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_gas_state(active_now: bool, rem_sec: float, peer_id: int) -> void:
	if active_now:
		is_gas_active = true
		gas_remaining_sec = rem_sec
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "gas_hiss", pos, 0.0, 0.04, false)
		_spawn_gas_mist_visuals()
		sleep_gas_deployed.emit(peer_id, rem_sec)
	else:
		_clear_gas_local()


func _spawn_gas_mist_visuals() -> void:
	if _mist_root != null and is_instance_valid(_mist_root):
		_mist_root.queue_free()
	_mist_puffs.clear()
	if not is_inside_tree():
		return

	_mist_root = Node3D.new()
	_mist_root.name = "SleepGasMist"
	_mist_root.top_level = true
	add_child(_mist_root)

	var zone: AABB = get_effective_interior_aabb()
	var center: Vector3 = zone.position + zone.size * 0.5
	_mist_root.global_position = Vector3(center.x, zone.position.y, center.z)

	var mist_mat := StandardMaterial3D.new()
	mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mist_mat.albedo_color = Color(0.28, 0.90, 0.96, 0.22)

	var puff_mesh := BoxMesh.new()
	puff_mesh.size = Vector3(
		clampf(zone.size.x * 0.28, 1.1, 2.4),
		1.15,
		clampf(zone.size.z * 0.28, 1.1, 2.4)
	)

	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.9, 0.0),
		Vector3(-zone.size.x * 0.24, 0.8, -zone.size.z * 0.22),
		Vector3(zone.size.x * 0.24, 0.85, -zone.size.z * 0.20),
		Vector3(-zone.size.x * 0.22, 0.9, zone.size.z * 0.22),
		Vector3(zone.size.x * 0.22, 0.8, zone.size.z * 0.24),
	]
	for off: Vector3 in offsets:
		var mi := MeshInstance3D.new()
		mi.mesh = puff_mesh
		mi.material_override = mist_mat
		mi.position = off
		_mist_root.add_child(mi)
		_mist_puffs.append(mi)


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.92, 0.72, 0.44)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.36, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/ac_outdoor_unit.glb",
		])
		if inst != null:
			inst.name = "ACUnitGLB"
			visual_root.add_child(inst)
		else:
			var body := MeshInstance3D.new()
			body.name = "ACBody"
			var bm := BoxMesh.new()
			bm.size = Vector3(0.88, 0.68, 0.38)
			body.mesh = bm
			body.position = Vector3(0.0, 0.34, 0.0)
			body.material_override = ModelLoaderHelper.make_flat_material(Color(0.76, 0.79, 0.82), 0.35, 0.58)
			visual_root.add_child(body)

			var fan := Node3D.new()
			fan.name = "FanBlades"
			fan.position = Vector3(-0.14, 0.35, 0.20)
			visual_root.add_child(fan)
			for b_idx: int in range(3):
				var blade := MeshInstance3D.new()
				var blm := BoxMesh.new()
				blm.size = Vector3(0.07, 0.38, 0.015)
				blade.mesh = blm
				blade.rotation.z = float(b_idx) * (PI / 3.0)
				blade.material_override = ModelLoaderHelper.make_flat_material(Color(0.20, 0.22, 0.26), 0.5, 0.45)
				fan.add_child(blade)

	_fan_blades_node = visual_root.find_child("FanBlades", true, false) as Node3D
