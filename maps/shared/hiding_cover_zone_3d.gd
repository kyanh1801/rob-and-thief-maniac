class_name HidingCoverZone3D
extends Area3D

## Bush or Interior Closet zone where players with Heavy Lift Lv1+ can stash
## knocked-out, zip-tied, or eliminated NPC bodies so patrols & cameras never spot them!

const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_ZONE_TRIGGER: int = 1 << 7

@export_enum("bush", "closet") var cover_style: String = "bush"
@export var zone_size: Vector3 = Vector3(2.2, 1.8, 2.2)


func _ready() -> void:
	add_to_group("hiding_spot")
	add_to_group("corpse_hide_zone")
	collision_layer = LAYER_ZONE_TRIGGER
	collision_mask = LAYER_CARRYABLE_HEAVY | (1 << 2) | (1 << 3)
	monitoring = true
	monitorable = true
	_build_visuals_and_trigger()
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)


func _physics_process(_delta: float) -> void:
	# Keep any NPC ragdoll resting inside the cover bounds marked hidden
	if not is_inside_tree() or get_tree() == null:
		return
	for node: Node in get_tree().get_nodes_in_group("npc"):
		if not (node is Node3D):
			continue
		var npc: Node3D = node as Node3D
		if "is_being_carried" in npc and bool(npc.get("is_being_carried")):
			continue
		if _is_point_inside(npc.global_position):
			if "is_hidden_in_cover" in npc and not bool(npc.get("is_hidden_in_cover")):
				npc.set("is_hidden_in_cover", true)


func get_interaction_prompt(_player: Node = null) -> String:
	if cover_style == "closet":
		return "[G / E] Tủ gỗ kín — Thả xác NPC vào đây để phi tang"
	return "[G / E] Bụi rậm — Thả xác NPC vào đây để giấu kín"


func interact(player: Node = null) -> bool:
	if player == null:
		return false
	for prop: String in ["carried_heavy_node", "carried_body", "carried_object"]:
		if prop in player and player.get(prop) != null:
			var carried: Variant = player.get(prop)
			if carried is Node3D:
				var c3d: Node3D = carried as Node3D
				if player.has_method("drop_carried_heavy"):
					player.call("drop_carried_heavy")
				elif player.has_method("release_heavy_carry"):
					player.call("release_heavy_carry")
				c3d.global_position = global_position + Vector3(0.0, 0.35, 0.0)
				if "is_hidden_in_cover" in c3d:
					c3d.set("is_hidden_in_cover", true)
				return true
	return false


func _on_body_entered(body: Node3D) -> void:
	if body != null and "is_hidden_in_cover" in body:
		body.set("is_hidden_in_cover", true)


func _on_body_exited(body: Node3D) -> void:
	if body != null and "is_hidden_in_cover" in body:
		body.set("is_hidden_in_cover", false)


func _is_point_inside(world_pos: Vector3) -> bool:
	var lp: Vector3 = to_local(world_pos)
	var half: Vector3 = zone_size * 0.5 + Vector3(0.25, 0.5, 0.25)
	return absf(lp.x) <= half.x and lp.y >= -0.4 and lp.y <= zone_size.y + 0.5 and absf(lp.z) <= half.z


func _build_visuals_and_trigger() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = zone_size
		cs.shape = shape
		cs.position = Vector3(0.0, zone_size.y * 0.5, 0.0)
		add_child(cs)

	if get_node_or_null("VisualMesh") == null:
		var vroot: Node3D = Node3D.new()
		vroot.name = "VisualMesh"
		add_child(vroot)
		if cover_style == "closet":
			var wood_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.34, 0.22, 0.14), 0.85, 0.05)
			MapArchBuilder.add_static_box(vroot, "ClosetBack", Vector3(0.0, 1.1, -0.45), Vector3(1.4, 2.2, 0.1), wood_mat, false)
			MapArchBuilder.add_static_box(vroot, "ClosetLeft", Vector3(-0.68, 1.1, 0.0), Vector3(0.08, 2.2, 0.95), wood_mat, false)
			MapArchBuilder.add_static_box(vroot, "ClosetRight", Vector3(0.68, 1.1, 0.0), Vector3(0.08, 2.2, 0.95), wood_mat, false)
			MapArchBuilder.add_static_box(vroot, "ClosetTop", Vector3(0.0, 2.2, 0.0), Vector3(1.44, 0.1, 0.98), wood_mat, false)
		else:
			var leaf_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.11, 0.36, 0.18), 0.92, 0.0)
			var leaf_hi: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.46, 0.22), 0.90, 0.0)
			MapArchBuilder.add_static_box(vroot, "BushCore", Vector3(0.0, 0.55, 0.0), Vector3(zone_size.x * 0.9, 1.1, zone_size.z * 0.9), leaf_mat, false)
			MapArchBuilder.add_static_box(vroot, "BushTop", Vector3(0.12, 0.95, -0.08), Vector3(zone_size.x * 0.65, 0.65, zone_size.z * 0.65), leaf_hi, false)
