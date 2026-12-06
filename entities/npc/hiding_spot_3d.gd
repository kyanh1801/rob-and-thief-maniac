class_name HidingSpot3D
extends Area3D

const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_ZONE_TRIGGER: int = 1 << 7

const BUSH_GLB_PATH: String = "res://assets/models/props/bush_foliage.glb"
const CLOSET_GLB_PATH: String = "res://assets/models/props/closet_wardrobe.glb"

signal body_hidden(npc: NPCBrain3D)
signal body_revealed(npc: NPCBrain3D)

@export var spot_name_vi: String = "Bụi Rậm Giấu Xác"
@export var is_closet: bool = false:
	set(value):
		var changed: bool = (is_closet != value)
		is_closet = value
		if is_closet and spot_name_vi == "Bụi Rậm Giấu Xác":
			spot_name_vi = "Tủ Áo Gỗ Kín"
		elif not is_closet and spot_name_vi == "Tủ Áo Gỗ Kín":
			spot_name_vi = "Bụi Rậm Giấu Xác"
		if changed and is_inside_tree():
			_rebuild_visuals()


func _init() -> void:
	collision_layer = LAYER_ZONE_TRIGGER
	collision_mask = LAYER_CARRYABLE_HEAVY
	monitoring = true
	monitorable = true


func _ready() -> void:
	collision_layer = LAYER_ZONE_TRIGGER
	collision_mask = LAYER_CARRYABLE_HEAVY
	monitoring = true
	monitorable = true
	add_to_group("hiding_spot")
	add_to_group("corpse_cover")
	add_to_group("corpse_hide_zone")
	add_to_group("interactable")
	if is_closet and spot_name_vi == "Bụi Rậm Giấu Xác":
		spot_name_vi = "Tủ Áo Gỗ Kín"
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)
	_ensure_collider()
	_rebuild_visuals()


func _ensure_collider() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var col := CollisionShape3D.new()
		col.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(2.0, 1.8, 2.0)
		col.shape = box
		col.position = Vector3(0.0, 0.9, 0.0)
		add_child(col)


func _rebuild_visuals() -> void:
	var legacy_mesh: Node = get_node_or_null("VisualMesh")
	if legacy_mesh != null:
		legacy_mesh.queue_free()

	var vroot: Node3D = get_node_or_null("VisualRoot") as Node3D
	if vroot == null:
		vroot = Node3D.new()
		vroot.name = "VisualRoot"
		add_child(vroot)
	else:
		for ch: Node in vroot.get_children():
			ch.queue_free()

	var glb_path: String = CLOSET_GLB_PATH if is_closet else BUSH_GLB_PATH
	if ResourceLoader.exists(glb_path):
		var res: Resource = load(glb_path)
		if res is PackedScene:
			var inst: Node = (res as PackedScene).instantiate()
			if inst is Node3D:
				inst.name = "PropGLB"
				vroot.add_child(inst)
				return

	# Faceted colored matte PBR fallback — NEVER untextured white!
	if is_closet:
		var wood_dark := StandardMaterial3D.new()
		wood_dark.albedo_color = Color(0.34, 0.22, 0.13, 1.0)
		wood_dark.roughness = 0.88
		wood_dark.metallic = 0.04

		var wood_door := StandardMaterial3D.new()
		wood_door.albedo_color = Color(0.42, 0.27, 0.16, 1.0)
		wood_door.roughness = 0.84
		wood_door.metallic = 0.05

		var brass_mat := StandardMaterial3D.new()
		brass_mat.albedo_color = Color(0.85, 0.68, 0.24, 1.0)
		brass_mat.metallic = 0.85
		brass_mat.roughness = 0.28

		var body_mesh := MeshInstance3D.new()
		body_mesh.name = "WardrobeBody"
		var body_box := BoxMesh.new()
		body_box.size = Vector3(1.28, 2.05, 0.82)
		body_mesh.mesh = body_box
		body_mesh.position = Vector3(0.0, 1.025, 0.0)
		body_mesh.material_override = wood_dark
		vroot.add_child(body_mesh)

		for side: float in [-0.30, 0.30]:
			var door_panel := MeshInstance3D.new()
			var dp_box := BoxMesh.new()
			dp_box.size = Vector3(0.56, 1.88, 0.05)
			door_panel.mesh = dp_box
			door_panel.position = Vector3(side, 1.03, 0.42)
			door_panel.material_override = wood_door
			vroot.add_child(door_panel)

			var knob := MeshInstance3D.new()
			var kb_box := BoxMesh.new()
			kb_box.size = Vector3(0.04, 0.14, 0.05)
			knob.mesh = kb_box
			knob.position = Vector3(side * 0.25, 1.05, 0.46)
			knob.material_override = brass_mat
			vroot.add_child(knob)
	else:
		var leaf_dark := StandardMaterial3D.new()
		leaf_dark.albedo_color = Color(0.11, 0.34, 0.15, 1.0)
		leaf_dark.roughness = 0.92
		leaf_dark.metallic = 0.0

		var leaf_mid := StandardMaterial3D.new()
		leaf_mid.albedo_color = Color(0.16, 0.44, 0.19, 1.0)
		leaf_mid.roughness = 0.90
		leaf_mid.metallic = 0.0

		var bush_specs: Array[Dictionary] = [
			{"pos": Vector3(0.0, 0.48, 0.0), "rad": 0.85, "h": 1.05, "mat": leaf_dark},
			{"pos": Vector3(-0.42, 0.38, 0.28), "rad": 0.62, "h": 0.82, "mat": leaf_mid},
			{"pos": Vector3(0.44, 0.40, -0.24), "rad": 0.64, "h": 0.86, "mat": leaf_mid},
			{"pos": Vector3(0.08, 0.74, 0.05), "rad": 0.56, "h": 0.72, "mat": leaf_mid},
		]
		for i: int in range(bush_specs.size()):
			var spec: Dictionary = bush_specs[i]
			var tuft := MeshInstance3D.new()
			tuft.name = "BushTuft_%d" % i
			var sm := SphereMesh.new()
			sm.radius = float(spec["rad"])
			sm.height = float(spec["h"])
			sm.radial_segments = 7
			sm.rings = 3
			tuft.mesh = sm
			tuft.position = spec["pos"] as Vector3
			tuft.material_override = spec["mat"] as StandardMaterial3D
			vroot.add_child(tuft)


func try_hide_corpse(peer_id: int, npc: NPCBrain3D) -> bool:
	if npc == null or not is_instance_valid(npc):
		return false
	if not npc.is_incapacitated():
		return false
	var target_pos: Vector3 = (global_position if is_inside_tree() else position) + Vector3(0.0, 0.12, 0.0)
	if not npc.hide_body_in_cover(peer_id, target_pos):
		return false
	_play_hide_sfx(target_pos)
	body_hidden.emit(npc)
	return true


func interact(player: Node) -> bool:
	if player == null or not is_instance_valid(player):
		return false

	var carried: Node = _resolve_player_carried_node(player)
	if not (carried is NPCBrain3D):
		if player.has_method("notify_message"):
			player.call("notify_message", "Hãy bế xác NPC đang bất tỉnh/khử lại đây để giấu!")
		return false

	var npc: NPCBrain3D = carried as NPCBrain3D
	var pid: int = _extract_peer_id(player)
	if not npc.can_be_carried() and not npc.is_being_carried:
		return false

	# Release player's heavy carry state cleanly first so player returns to State.NORMAL
	_release_from_player_grip(player)

	if try_hide_corpse(pid, npc):
		if player.has_method("notify_message"):
			player.call("notify_message", "Đã giấu xác vào %s!" % spot_name_vi)
		return true
	return false


func get_interaction_prompt(player: Node = null) -> String:
	if player != null:
		var carried: Node = _resolve_player_carried_node(player)
		if carried is NPCBrain3D:
			return "[E] Giấu xác vào %s" % spot_name_vi
	return "[E / G] %s (Bế xác lại gần để phi tang)" % spot_name_vi


func _resolve_player_carried_node(player: Node) -> Node:
	if player.has_method("get_carried_heavy_node"):
		var n: Variant = player.call("get_carried_heavy_node")
		if n is Node and is_instance_valid(n):
			return n as Node
	for prop_name: String in ["carried_heavy_node", "carried_object", "carried_body"]:
		var v: Variant = player.get(prop_name)
		if v is Node and is_instance_valid(v):
			return v as Node
	return null


func _release_from_player_grip(player: Node) -> void:
	for fn_name: String in [
		"release_carried_heavy_node",
		"drop_carried_heavy",
		"clear_carried_object",
	]:
		if player.has_method(fn_name):
			player.call(fn_name)
			return
	if player.has_method("drop_carried_object"):
		player.call("drop_carried_object", false)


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


func _play_hide_sfx(pos: Vector3) -> void:
	if not is_inside_tree():
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		sfx.call("play_3d", "door_open" if is_closet else "item_pickup", pos, -3.0, 0.08, true)


func _extract_peer_id(player: Node) -> int:
	var raw_pid: Variant = player.get("peer_id")
	if raw_pid != null and int(raw_pid) > 0:
		return int(raw_pid)
	var auth: int = player.get_multiplayer_authority()
	return auth if auth > 0 else 1
