class_name HidingSpot3D
extends Area3D

const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_ZONE_TRIGGER: int = 1 << 7

signal body_hidden(npc: NPCBrain3D)
signal body_revealed(npc: NPCBrain3D)

@export var spot_name_vi: String = "Bụi Rậm Giấu Xác"
@export var is_closet: bool = false


func _init() -> void:
	collision_layer = LAYER_ZONE_TRIGGER
	collision_mask = LAYER_CARRYABLE_HEAVY
	monitoring = true
	monitorable = true


func _ready() -> void:
	collision_layer = LAYER_ZONE_TRIGGER
	collision_mask = LAYER_CARRYABLE_HEAVY
	add_to_group("hiding_spot")
	add_to_group("corpse_cover")
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)
	_ensure_structure()


func _ensure_structure() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var col := CollisionShape3D.new()
		col.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.8, 1.6, 1.8)
		col.shape = box
		col.position = Vector3(0.0, 0.8, 0.0)
		add_child(col)

	if get_node_or_null("VisualMesh") == null:
		var mesh_inst := MeshInstance3D.new()
		mesh_inst.name = "VisualMesh"
		var mat := StandardMaterial3D.new()
		if is_closet:
			var closet_box := BoxMesh.new()
			closet_box.size = Vector3(1.2, 2.0, 0.9)
			mesh_inst.mesh = closet_box
			mesh_inst.position = Vector3(0.0, 1.0, 0.0)
			mat.albedo_color = Color(0.32, 0.22, 0.14, 1.0)
			mat.roughness = 0.88
		else:
			var bush_sphere := SphereMesh.new()
			bush_sphere.radius = 0.95
			bush_sphere.height = 1.35
			bush_sphere.radial_segments = 8
			bush_sphere.rings = 4
			mesh_inst.mesh = bush_sphere
			mesh_inst.position = Vector3(0.0, 0.55, 0.0)
			mat.albedo_color = Color(0.14, 0.34, 0.16, 1.0)
			mat.roughness = 0.92
		mesh_inst.material_override = mat
		add_child(mesh_inst)


func try_hide_corpse(peer_id: int, npc: NPCBrain3D) -> bool:
	if npc == null or not is_instance_valid(npc):
		return false
	if not npc.is_incapacitated():
		return false
	if not npc.hide_body_in_cover(peer_id, global_position + Vector3(0.0, 0.1, 0.0)):
		return false
	body_hidden.emit(npc)
	return true


func interact(player: Node) -> bool:
	if player == null:
		return false
	var carried: Variant = player.get("carried_object")
	if carried == null:
		carried = player.get("carried_body")
	if carried is NPCBrain3D:
		var pid: int = _extract_peer_id(player)
		if try_hide_corpse(pid, carried as NPCBrain3D):
			if player.has_method("clear_carried_object"):
				player.call("clear_carried_object")
			return true
	return false


func get_interaction_prompt(_player: Node = null) -> String:
	return "[E] Giấu xác vào %s (Cần Khuân Nặng Cấp 1)" % spot_name_vi


func _on_body_entered(body: Node3D) -> void:
	if body is NPCBrain3D:
		var npc: NPCBrain3D = body as NPCBrain3D
		if npc.is_incapacitated() and not npc.is_being_carried:
			npc.set_hidden_in_cover(true)
			body_hidden.emit(npc)


func _on_body_exited(body: Node3D) -> void:
	if body is NPCBrain3D:
		var npc: NPCBrain3D = body as NPCBrain3D
		if npc.is_hidden_in_cover and npc.is_being_carried:
			npc.set_hidden_in_cover(false)
			body_revealed.emit(npc)


func _extract_peer_id(player: Node) -> int:
	var raw_pid: Variant = player.get("peer_id")
	if raw_pid != null and int(raw_pid) > 0:
		return int(raw_pid)
	var auth: int = player.get_multiplayer_authority()
	return auth if auth > 0 else 1
