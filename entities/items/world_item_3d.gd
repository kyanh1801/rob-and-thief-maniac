class_name WorldItem3D
extends RigidBody3D

## Physical 3D item in the world supporting Light loot, Shop weapons/consumables,
## Utility belt items, Special Map clues, and Heavy Two-Handed loot.

signal item_picked_up(item_id: String, peer_id: int)
signal item_impact_noise_emitted(world_pos: Vector3, radius: float)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6

@export var item_id: String = "gold_ring"
@export var display_name_vi: String = ""
@export var base_value: int = -1
@export var is_stolen_loot: bool = true
@export var override_stolen_flag: bool = false
@export var is_heavy_two_handed: bool = false
@export var utility_type: String = ""
@export var special_clue_id: String = ""
@export var stack_count: int = 1
@export var brought_before_heist: bool = false

var is_being_carried: bool = false
var carrier_peer_id: int = 0
var is_sold_or_consumed: bool = false

var _prev_linear_velocity: Vector3 = Vector3.ZERO
var _spawn_grace_timer: float = 0.25
var _impact_cooldown: float = 0.0
var _armed_drop_noise: bool = false

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var fallback_mesh: MeshInstance3D = get_node_or_null("VisualRoot/FallbackMesh") as MeshInstance3D


func _ready() -> void:
	add_to_group("world_item")
	add_to_group("interactable")
	contact_monitor = true
	max_contacts_reported = 4
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	_ensure_child_nodes()
	_apply_item_metadata()


func _physics_process(delta: float) -> void:
	if _spawn_grace_timer > 0.0:
		_spawn_grace_timer = maxf(0.0, _spawn_grace_timer - delta)
	if _impact_cooldown > 0.0:
		_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	if not freeze and not is_being_carried:
		_prev_linear_velocity = linear_velocity


func setup_from_id(p_item_id: String, p_brought_before_heist: bool = false) -> void:
	setup_from_item_id(p_item_id, p_brought_before_heist)


func configure(p_item_id: String, p_brought_before_heist: bool = false) -> void:
	setup_from_item_id(p_item_id, p_brought_before_heist)


func setup_from_item_id(
	p_item_id: String,
	p_brought_before_heist: bool = false,
	p_force_stolen_flag: int = -1
) -> void:
	item_id = p_item_id
	brought_before_heist = p_brought_before_heist
	display_name_vi = ""
	base_value = -1
	utility_type = ""
	special_clue_id = ""
	if p_force_stolen_flag >= 0:
		override_stolen_flag = true
		is_stolen_loot = (p_force_stolen_flag > 0)
	else:
		override_stolen_flag = false
	if is_inside_tree():
		_ensure_child_nodes()
	_apply_item_metadata()


func configure_from_slot_dict(slot_data: Dictionary) -> void:
	item_id = str(slot_data.get("item_id", item_id))
	brought_before_heist = bool(slot_data.get("brought_before_heist", brought_before_heist))
	stack_count = maxi(1, int(slot_data.get("count", 1)))
	if slot_data.has("is_stolen_loot"):
		override_stolen_flag = true
		is_stolen_loot = bool(slot_data["is_stolen_loot"])
	if slot_data.has("base_value") and int(slot_data["base_value"]) >= 0:
		base_value = int(slot_data["base_value"])
	if slot_data.has("special_clue_id") and not str(slot_data["special_clue_id"]).is_empty():
		special_clue_id = str(slot_data["special_clue_id"])
	if is_inside_tree():
		_ensure_child_nodes()
	_apply_item_metadata()


func to_slot_dict() -> Dictionary:
	return {
		"item_id": item_id,
		"display_name_vi": display_name_vi,
		"base_value": get_effective_value(),
		"is_stolen_loot": is_stolen_loot,
		"brought_before_heist": brought_before_heist,
		"special_clue_id": special_clue_id,
		"count": stack_count,
	}


func get_effective_value() -> int:
	return maxi(0, base_value)


func get_interaction_prompt() -> String:
	var label: String = display_name_vi if not display_name_vi.is_empty() else item_id
	if is_heavy_two_handed:
		return "[E] Bê %s (Vật nặng 2 tay)" % label
	return "[E] Nhặt %s" % label


func interact(player: Node) -> bool:
	return try_pickup_or_carry(player)


func try_pickup_or_carry(player: Node) -> bool:
	if is_sold_or_consumed or is_being_carried or player == null:
		return false

	# Register clue automatically whenever picked up as well as when sold!
	if is_heavy_two_handed:
		if player.has_method("try_start_heavy_carry"):
			return bool(player.call("try_start_heavy_carry", self))
		return false

	var peer_id: int = int(player.get("peer_id")) if "peer_id" in player else 1

	# Utility belt items do not occupy main hotbar slots
	if utility_type in ["lockpick", "ziptie", "glass_cutter"]:
		if ModelLoaderHelper.add_utility_item(self, peer_id, utility_type, stack_count):
			is_sold_or_consumed = true
			item_picked_up.emit(item_id, peer_id)
			queue_free()
			return true

	# Ammo packs replenish player's weapon system reserve directly
	if item_id in ["ammo_pistol", "ammo_rifle", "ammo_50bmg"]:
		if player.has_method("add_ammo_reserve"):
			var added_ammo: int = 12
			if item_id == "ammo_rifle":
				added_ammo = 30
			elif item_id == "ammo_50bmg":
				added_ammo = 5
			player.call("add_ammo_reserve", item_id, added_ammo * stack_count)
			is_sold_or_consumed = true
			item_picked_up.emit(item_id, peer_id)
			queue_free()
			return true

	# Light loot, clues, weapons, medkit, walkie-talkie, hacker_deck -> Hotbar
	if player.has_method("try_add_world_item_to_hotbar"):
		var ok: bool = bool(player.call("try_add_world_item_to_hotbar", self))
		if ok:
			if not special_clue_id.is_empty():
				ModelLoaderHelper.register_special_clue(self, special_clue_id)
			is_sold_or_consumed = true
			item_picked_up.emit(item_id, peer_id)
			queue_free()
			return true

	return false


func set_carried_state(carried: bool, by_peer_id: int = 0) -> void:
	is_being_carried = carried
	if carried:
		carrier_peer_id = by_peer_id
		freeze = true
		collision_layer = 0
		collision_mask = 0
	else:
		freeze = false
		_armed_drop_noise = true
		_spawn_grace_timer = 0.0
		_apply_physics_layers()


func arm_throw_or_drop(by_peer_id: int, impulse: Vector3) -> void:
	set_carried_state(false, by_peer_id)
	carrier_peer_id = by_peer_id
	_prev_linear_velocity = impulse
	apply_central_impulse(impulse)


func emit_manual_drop_impact(impact_speed: float = 6.0) -> float:
	var radius: float = _compute_impact_noise_radius(impact_speed)
	if radius > 0.0:
		ModelLoaderHelper.emit_world_noise(self, global_position, radius, "item_impact", carrier_peer_id)
		item_impact_noise_emitted.emit(global_position, radius)
	return radius


func _on_body_entered(_body: Node) -> void:
	if is_being_carried or is_sold_or_consumed:
		return
	if _spawn_grace_timer > 0.0 and not _armed_drop_noise:
		return
	if _impact_cooldown > 0.0:
		return

	var speed: float = maxf(linear_velocity.length(), _prev_linear_velocity.length())
	if _armed_drop_noise and speed < 3.0:
		speed = 4.5 if is_heavy_two_handed else 3.0
	if speed < 2.2:
		return

	var radius: float = _compute_impact_noise_radius(speed)
	if radius > 0.0:
		_impact_cooldown = 0.25
		_armed_drop_noise = false
		ModelLoaderHelper.emit_world_noise(self, global_position, radius, "item_impact", carrier_peer_id)
		item_impact_noise_emitted.emit(global_position, radius)


func _compute_impact_noise_radius(speed: float) -> float:
	if speed < 2.0:
		return 0.0
	if is_heavy_two_handed:
		return clampf(speed * 3.2, 10.0, 28.0)
	return clampf(speed * 1.4, 3.5, 12.0)


func _ensure_child_nodes() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.3, 0.25, 0.3)
		collision_shape.shape = box
		add_child(collision_shape)
	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)
	if fallback_mesh == null:
		fallback_mesh = MeshInstance3D.new()
		fallback_mesh.name = "FallbackMesh"
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3, 0.25, 0.3)
		fallback_mesh.mesh = bm
		visual_root.add_child(fallback_mesh)


func _apply_item_metadata() -> void:
	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, item_id)
	if display_name_vi.is_empty():
		display_name_vi = str(meta.get("display_name_vi", item_id))
	if base_value < 0:
		base_value = int(meta.get("base_value", 50))
	if not override_stolen_flag:
		is_stolen_loot = bool(meta.get("is_stolen_loot", false))
	is_heavy_two_handed = bool(meta.get("is_heavy", is_heavy_two_handed))
	if utility_type.is_empty():
		utility_type = str(meta.get("utility_type", ""))
	if special_clue_id.is_empty():
		special_clue_id = str(meta.get("special_clue_id", ""))
		if special_clue_id.is_empty() and item_id.begins_with("secret_dossier_"):
			special_clue_id = item_id

	if is_heavy_two_handed:
		add_to_group("heavy_carryable")
		mass = 42.0 if item_id == "heavy_safe" else 22.0
	else:
		if is_in_group("heavy_carryable"):
			remove_from_group("heavy_carryable")
		mass = 1.2

	if is_stolen_loot:
		add_to_group("stolen_loot")
	elif is_in_group("stolen_loot"):
		remove_from_group("stolen_loot")

	if not is_being_carried:
		_apply_physics_layers()

	_rebuild_visuals(meta)


func _apply_physics_layers() -> void:
	if is_heavy_two_handed:
		collision_layer = LAYER_CARRYABLE_HEAVY
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_CARRYABLE_HEAVY | LAYER_VEHICLE_BODY
	else:
		collision_layer = LAYER_LOOT_LIGHT
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_LOOT_LIGHT | LAYER_VEHICLE_BODY


func _rebuild_visuals(meta: Dictionary) -> void:
	if collision_shape == null or visual_root == null:
		return
	var box_size: Vector3 = meta.get("size", Vector3(0.3, 0.25, 0.3))
	var new_box := BoxShape3D.new()
	new_box.size = box_size
	collision_shape.shape = new_box

	# Clear any previously instantiated glb model
	for child in visual_root.get_children():
		if child != fallback_mesh:
			child.queue_free()

	var glb_paths: Array = meta.get("glb_paths", [])
	var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(glb_paths)
	if glb_inst != null:
		glb_inst.name = "ModelGLB"
		visual_root.add_child(glb_inst)
		if fallback_mesh != null:
			fallback_mesh.visible = false
	elif fallback_mesh != null:
		var bm := BoxMesh.new()
		bm.size = box_size
		fallback_mesh.mesh = bm
		var col: Color = meta.get("color", Color(0.8, 0.8, 0.8))
		var is_gold: bool = item_id in ["gold_ring", "gold_watch", "gold_statue"]
		fallback_mesh.material_override = ModelLoaderHelper.make_flat_material(
			col,
			0.92 if is_gold else 0.18,
			0.20 if is_gold else 0.82
		)
		fallback_mesh.visible = true
