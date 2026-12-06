class_name HidingCoverZone3D
extends Area3D

## Bush or Interior Closet zone where players with Heavy Lift Lv1+ can stash
## knocked-out, zip-tied, or eliminated NPC bodies so patrols & cameras never spot them.

const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_ZONE_TRIGGER: int = 1 << 7

@export_enum("bush", "closet") var cover_style: String = "bush"
@export var zone_size: Vector3 = Vector3(2.0, 1.8, 2.0)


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


func get_interaction_prompt(_player: Node = null) -> String:
	if cover_style == "closet":
		return "[E] Giấu xác vào Tủ gỗ kín (Cần Khuân Nặng Cấp 1)"
	return "[E] Giấu xác vào Bụi rậm (Cần Khuân Nặng Cấp 1)"


func interact(player: Node = null) -> bool:
	if player == null:
		return false
	var carried: Node3D = null
	if player.has_method("get_carried_heavy_node"):
		var cn: Variant = player.call("get_carried_heavy_node")
		if cn is Node3D:
			carried = cn as Node3D
	elif "carried_heavy_node" in player and player.get("carried_heavy_node") is Node3D:
		carried = player.get("carried_heavy_node") as Node3D

	if carried == null:
		return false

	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1
	if player.has_method("release_carried_heavy_node"):
		player.call("release_carried_heavy_node")
	elif player.has_method("drop_or_throw_active"):
		player.call("drop_or_throw_active", false)

	if carried.has_method("hide_body_in_cover"):
		carried.call("hide_body_in_cover", peer_id, global_position + Vector3(0.0, 0.15, 0.0))
	else:
		carried.global_position = global_position + Vector3(0.0, 0.25, 0.0)
		if "is_hidden_in_cover" in carried:
			carried.set("is_hidden_in_cover", true)
	return true


func _on_body_entered(body: Node3D) -> void:
	if body != null and "is_hidden_in_cover" in body:
		body.set("is_hidden_in_cover", true)


func _on_body_exited(body: Node3D) -> void:
	if body != null and "is_hidden_in_cover" in body:
		if "is_being_carried" in body and bool(body.get("is_being_carried")):
			body.set("is_hidden_in_cover", false)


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

		var glb_path: String = "res://assets/models/props/closet_wardrobe.glb" if cover_style == "closet" else "res://assets/models/props/bush_foliage.glb"
		var glb_inst: Node3D = null
		if ResourceLoader.exists(glb_path):
			var res: Resource = load(glb_path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				if inst is Node3D:
					glb_inst = inst as Node3D

		if glb_inst != null:
			vroot.add_child(glb_inst)
		elif cover_style == "closet":
			var wood_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.34, 0.22, 0.14), 0.85, 0.05)
			MapArchBuilder.add_static_box(vroot, "ClosetCabinet", Vector3(0.0, 1.05, 0.0), Vector3(1.25, 2.1, 0.90), wood_mat, false)
		else:
			var leaf_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.12, 0.38, 0.18), 0.92, 0.0)
			var leaf_hi: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.48, 0.22), 0.90, 0.0)
			MapArchBuilder.add_static_box(vroot, "BushCore", Vector3(0.0, 0.52, 0.0), Vector3(1.6, 1.0, 1.6), leaf_mat, false)
			MapArchBuilder.add_static_box(vroot, "BushTop", Vector3(0.10, 0.90, -0.06), Vector3(1.15, 0.60, 1.15), leaf_hi, false)
