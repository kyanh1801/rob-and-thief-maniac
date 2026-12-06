class_name PlayerController3D
extends CharacterBody3D

## First-person / conditional Third-person Co-op Heist Player Controller.
## Owns FP Hands viewmodel, 3P Pill-Head Burglar visuals (Mask tint + Armor_Lv1..3),
## Skill-scaled movement & stamina, Two-Handed Heavy Carry (gated by heavy_lift_lv),
## Downed Crawling + Medkit revive, Armor DR (15%/30%/45%), and Jail Handcuff state.

enum State {
	NORMAL = 0,
	CARRYING_HEAVY = 1,
	DRIVING_CAR = 2,
	DOWNED_CRAWLING = 3,
	CUFFED_JAILED = 4,
}

signal state_changed(old_state: int, new_state: int)
signal hp_changed(current_hp: float, max_hp: float)
signal player_downed(peer_id: int)
signal player_revived(peer_id: int)
signal player_jailed(peer_id: int, jail_pos: Vector3)
signal player_released_from_jail(peer_id: int)
signal notification_requested(message: String)
signal camera_mode_changed(is_third_person: bool)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_NPC_HITBOX: int = 1 << 3
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

const BASE_WALK_SPEED: float = 4.6
const BASE_SPRINT_SPEED: float = 7.4
const BASE_CROUCH_SPEED: float = 2.4
const HEAVY_CARRY_WALK_FACTOR: float = 0.78
const DOWNED_CRAWL_SPEED: float = 1.35
const JUMP_VELOCITY: float = 5.4
const MOUSE_SENSITIVITY: float = 0.0024

@export var peer_id: int = 1
@export var max_hp: float = 100.0
@export var hp: float = 100.0
@export var mask_color: Color = Color(0.88, 0.18, 0.22, 1.0)
@export var state: int = State.NORMAL
@export var head_pitch: float = 0.0
@export var armor_tier: int = 0
@export var selected_slot: int = 0
@export var is_crouching: bool = false
@export var is_sprinting: bool = false

var current_hp: float = 100.0
var max_stamina: float = 100.0
var stamina: float = 100.0
var current_stamina: float = 100.0
var is_third_person: bool = false
var is_carrying_heavy: bool = false
var is_jailed: bool = false
var is_ragdolled: bool = false

var hotbar_items: Array[String] = ["", "", "", "", ""]
var _slot_item_metadata: Dictionary = {}

var carried_heavy_node: Node3D = null
var being_carried_by: Node3D = null
var current_vehicle: Node3D = null

var current_prompt_text: String = ""
var last_notification_message: String = ""

var _footstep_noise_timer: float = 0.0
var _gravity: float = 20.0
var _equipped_viewmodel_id: String = "__none__"

@onready var body_collision: CollisionShape3D = get_node_or_null("BodyCollision") as CollisionShape3D
@onready var visual_root_3p: Node3D = get_node_or_null("VisualRoot3P") as Node3D
@onready var head_pivot: Node3D = get_node_or_null("HeadPivot") as Node3D
@onready var fp_camera: Camera3D = get_node_or_null("HeadPivot/FPCamera") as Camera3D
@onready var fp_hands_root: Node3D = get_node_or_null("HeadPivot/FPCamera/FPHandsRoot") as Node3D
@onready var equipped_model_anchor: Node3D = get_node_or_null("HeadPivot/FPCamera/FPHandsRoot/EquippedModelAnchor") as Node3D
@onready var heavy_carry_anchor: Marker3D = get_node_or_null("HeadPivot/FPCamera/HeavyCarryAnchor") as Marker3D
@onready var interaction_ray: RayCast3D = get_node_or_null("HeadPivot/FPCamera/InteractionRay") as RayCast3D
@onready var spring_arm_3p: SpringArm3D = get_node_or_null("SpringArm3P") as SpringArm3D
@onready var tp_camera: Camera3D = get_node_or_null("SpringArm3P/TPCamera") as Camera3D
@onready var weapon_system: WeaponSystem = get_node_or_null("WeaponSystem") as WeaponSystem


func _ready() -> void:
	add_to_group("player")
	add_to_group("players")
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 20.0))

	if name.is_valid_int():
		peer_id = name.to_int()
	set_multiplayer_authority(peer_id)

	_ensure_hierarchy()
	_setup_character_models()
	_connect_profile_signals()
	refresh_from_profile()
	current_hp = hp
	stamina = max_stamina
	current_stamina = stamina

	var vrb: Node = ModelLoaderHelper.get_autoload(self, "VoiceRadioBus")
	if vrb != null and vrb.has_method("register_peer_voice_player_3d"):
		vrb.call("register_peer_voice_player_3d", peer_id, self)

	if is_local_player_authority():
		add_to_group("local_player")
		_apply_camera_mode_visuals()
	else:
		if fp_camera != null:
			fp_camera.current = false
		if tp_camera != null:
			tp_camera.current = false
		if fp_hands_root != null:
			fp_hands_root.visible = false
		if visual_root_3p != null:
			visual_root_3p.visible = true


func _exit_tree() -> void:
	var vrb: Node = ModelLoaderHelper.get_autoload(self, "VoiceRadioBus")
	if vrb != null and vrb.has_method("unregister_peer_voice_player_3d"):
		vrb.call("unregister_peer_voice_player_3d", peer_id)


func is_local_player_authority() -> bool:
	var nm: Node = ModelLoaderHelper.get_autoload(self, "NetworkManager")
	if nm != null and "is_online_multiplayer" in nm and bool(nm.get("is_online_multiplayer")):
		if multiplayer != null and multiplayer.multiplayer_peer != null:
			return get_multiplayer_authority() == multiplayer.get_unique_id()
	return peer_id == 1


func _unhandled_input(event: InputEvent) -> void:
	if not is_local_player_authority():
		return
	if _is_ui_blocking_gameplay_input():
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if state != State.CUFFED_JAILED:
			var mm: InputEventMouseMotion = event as InputEventMouseMotion
			if state != State.DRIVING_CAR:
				rotate_y(-mm.relative.x * MOUSE_SENSITIVITY)
			head_pitch = clampf(head_pitch - mm.relative.y * MOUSE_SENSITIVITY, deg_to_rad(-82.0), deg_to_rad(82.0))
			if head_pivot != null:
				head_pivot.rotation.x = head_pitch
			if spring_arm_3p != null:
				spring_arm_3p.rotation.x = clampf(head_pitch * 0.65, deg_to_rad(-45.0), deg_to_rad(35.0))

	if event.is_action_pressed("toggle_camera"):
		try_toggle_camera()
	elif event.is_action_pressed("interact"):
		try_interact()
	elif event.is_action_pressed("drop_throw"):
		drop_or_throw_active(true)
	elif event.is_action_pressed("use_utility"):
		try_use_utility()
	elif event.is_action_pressed("ping_mark"):
		try_ping_mark()
	elif event.is_action_pressed("primary_attack"):
		try_primary_action()
	elif event.is_action_pressed("aim_secondary"):
		try_secondary_action()
	else:
		_check_hotbar_slot_hotkeys(event)


func _physics_process(delta: float) -> void:
	current_hp = hp
	if being_carried_by != null and is_instance_valid(being_carried_by):
		return

	if state == State.CARRYING_HEAVY:
		if carried_heavy_node == null or not is_instance_valid(carried_heavy_node):
			carried_heavy_node = null
			is_carrying_heavy = false
			_set_state_internal(State.NORMAL)
		else:
			_sync_carried_object_transform()

	var vrb: Node = ModelLoaderHelper.get_autoload(self, "VoiceRadioBus")
	if vrb != null and vrb.has_method("register_peer_voice_player_3d"):
		vrb.call("register_peer_voice_player_3d", peer_id, self)

	if is_local_player_authority():
		_update_voice_speaker_position()
		_update_interaction_prompt_scan()
		_handle_continuous_auto_fire()
		_physics_move_local(delta)
	else:
		if head_pivot != null:
			head_pivot.rotation.x = head_pitch


func _physics_move_local(delta: float) -> void:
	if state == State.DRIVING_CAR:
		# Movement is driven by StealableCar3D; keep camera & state clean.
		if current_vehicle == null or not is_instance_valid(current_vehicle):
			on_exited_vehicle(global_position)
		return

	if state == State.CUFFED_JAILED:
		velocity = Vector3(0.0, velocity.y - _gravity * delta if not is_on_floor() else 0.0, 0.0)
		move_and_slide()
		return

	var input_vec: Vector2 = Vector2.ZERO
	if not _is_ui_blocking_gameplay_input():
		input_vec = Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	var wish_dir: Vector3 = (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	# Stance & crouch
	if state == State.DOWNED_CRAWLING:
		is_crouching = false
		is_sprinting = false
	else:
		is_crouching = (state == State.NORMAL) and Input.is_action_pressed("crouch")

	var wants_sprint: bool = Input.is_action_pressed("sprint") and wish_dir.length_squared() > 0.01 and not is_crouching
	if wants_sprint and _can_sprint_now():
		is_sprinting = true
		stamina = maxf(0.0, stamina - 22.0 * delta)
		if stamina <= 0.0:
			is_sprinting = false
	else:
		is_sprinting = false
		stamina = minf(max_stamina, stamina + 18.0 * delta)
	current_stamina = stamina

	# Target speed scaled by move_speed_lv (+12.5%/lv -> up to +50%)
	var speed_mult: float = get_move_speed_multiplier()
	var target_speed: float = BASE_WALK_SPEED * speed_mult
	if state == State.DOWNED_CRAWLING:
		target_speed = DOWNED_CRAWL_SPEED
	elif is_crouching:
		target_speed = BASE_CROUCH_SPEED * speed_mult
	elif is_sprinting:
		target_speed = BASE_SPRINT_SPEED * speed_mult
		if state == State.CARRYING_HEAVY:
			target_speed *= 0.86
	elif state == State.CARRYING_HEAVY:
		target_speed = BASE_WALK_SPEED * speed_mult * HEAVY_CARRY_WALK_FACTOR

	if wish_dir.length_squared() > 0.001:
		velocity.x = wish_dir.x * target_speed
		velocity.z = wish_dir.z * target_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, 24.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 24.0 * delta)

	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif state == State.NORMAL and not is_crouching and not _is_ui_blocking_gameplay_input() and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_VELOCITY

	move_and_slide()
	_update_head_height(delta)

	# Footstep noise: sprinting emits onto NoiseBus; crouching is completely silent!
	if is_on_floor() and wish_dir.length_squared() > 0.05 and is_sprinting and not is_crouching:
		_footstep_noise_timer -= delta
		if _footstep_noise_timer <= 0.0:
			_footstep_noise_timer = 0.34
			ModelLoaderHelper.emit_world_noise(self, global_position, 12.0, "footstep_sprint", peer_id)


func _can_sprint_now() -> bool:
	if stamina <= 1.0:
		return false
	if state == State.NORMAL:
		return true
	if state == State.CARRYING_HEAVY:
		return can_sprint_while_carrying()
	return false


func _update_head_height(delta: float) -> void:
	if head_pivot == null:
		return
	var target_y: float = 1.52
	if state == State.DOWNED_CRAWLING:
		target_y = 0.48
	elif is_crouching:
		target_y = 0.96
	head_pivot.position.y = lerpf(head_pivot.position.y, target_y, minf(1.0, delta * 12.0))


## Skill & Profile Synchronization

func refresh_from_profile() -> void:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null:
		if pps.has_method("get_armor_tier"):
			armor_tier = int(pps.call("get_armor_tier", peer_id))
		if pps.has_method("get_max_stamina"):
			max_stamina = float(pps.call("get_max_stamina", peer_id, 100.0))
		else:
			max_stamina = 100.0 * (1.0 + 0.25 * float(ModelLoaderHelper.get_skill_level(self, peer_id, "stamina_lv")))
		stamina = minf(stamina, max_stamina)
		current_stamina = stamina
		if pps.has_method("get_hotbar_items"):
			var hb: Variant = pps.call("get_hotbar_items", peer_id)
			if hb is Array:
				hotbar_items.clear()
				for entry in (hb as Array):
					hotbar_items.append(str(entry))
		if pps.has_method("get_selected_hotbar_slot"):
			selected_slot = int(pps.call("get_selected_hotbar_slot", peer_id))

	var nm: Node = ModelLoaderHelper.get_autoload(self, "NetworkManager")
	if nm != null and "player_infos" in nm:
		var infos: Variant = nm.get("player_infos")
		if infos is Dictionary and (infos as Dictionary).has(peer_id):
			var pinfo: Variant = (infos as Dictionary)[peer_id]
			if pinfo is Dictionary and (pinfo as Dictionary).has("mask_color"):
				mask_color = (pinfo as Dictionary)["mask_color"]

	apply_mask_color(mask_color)
	update_armor_visuals(armor_tier)
	_refresh_equipped_viewmodel()


func get_move_speed_multiplier() -> float:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_move_speed_multiplier"):
		return float(pps.call("get_move_speed_multiplier", peer_id))
	var lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "move_speed_lv")
	return 1.0 + 0.125 * float(clampi(lv, 0, 4))


func can_lift_heavy() -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("can_lift_heavy"):
		return bool(pps.call("can_lift_heavy", peer_id))
	return ModelLoaderHelper.get_skill_level(self, peer_id, "heavy_lift_lv") >= 1


func can_sprint_while_carrying() -> bool:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("can_sprint_while_carrying"):
		return bool(pps.call("can_sprint_while_carrying", peer_id))
	return ModelLoaderHelper.get_skill_level(self, peer_id, "heavy_lift_lv") >= 2


func can_use_weapons() -> bool:
	return state == State.NORMAL


func get_equipped_item_id() -> String:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_selected_hotbar_item_id"):
		return str(pps.call("get_selected_hotbar_item_id", peer_id))
	if selected_slot >= 0 and selected_slot < hotbar_items.size():
		return hotbar_items[selected_slot]
	return ""


## Camera Mode (1st-person primary; 3rd-person ONLY allowed when driving or downed/ragdolled!)

func can_use_third_person_camera() -> bool:
	return state == State.DRIVING_CAR or state == State.DOWNED_CRAWLING or is_ragdolled


func try_toggle_camera() -> bool:
	if not can_use_third_person_camera():
		set_camera_third_person(false)
		notify_message("Chỉ đổi góc nhìn thứ ba [V] khi đang lái xe hoặc bị ngã bò lết!")
		return false
	set_camera_third_person(not is_third_person)
	return true


func set_camera_third_person(enable_3p: bool) -> void:
	if enable_3p and not can_use_third_person_camera():
		enable_3p = false
	is_third_person = enable_3p
	_apply_camera_mode_visuals()
	camera_mode_changed.emit(is_third_person)


func _apply_camera_mode_visuals() -> void:
	if not is_local_player_authority():
		if visual_root_3p != null:
			visual_root_3p.visible = true
		if fp_hands_root != null:
			fp_hands_root.visible = false
		return

	if fp_camera != null:
		fp_camera.current = not is_third_person
	if tp_camera != null:
		tp_camera.current = is_third_person
	if fp_hands_root != null:
		fp_hands_root.visible = (not is_third_person) and (state in [State.NORMAL, State.CARRYING_HEAVY])
	if visual_root_3p != null:
		visual_root_3p.visible = is_third_person


## Two-Handed Heavy Carry (Heavy Loot, NPC Corpse/KO, Downed Teammate)

func try_start_heavy_carry(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target) or target == self:
		return false
	if state != State.NORMAL:
		return false

	if not can_lift_heavy():
		notify_message("Cần Skill Khuân Nặng Cấp 1")
		return false

	# Case 1: Heavy WorldItem3D
	if target is WorldItem3D:
		var wi: WorldItem3D = target as WorldItem3D
		if not wi.is_heavy_two_handed or wi.is_being_carried or wi.is_sold_or_consumed:
			return false
		wi.set_carried_state(true, peer_id)
		carried_heavy_node = wi
		is_carrying_heavy = true
		_set_state_internal(State.CARRYING_HEAVY)
		_sync_carried_object_transform()
		return true

	# Case 2: NPCBrain3D corpse or knocked-out / zip-tied body
	if target.has_method("try_pickup_body"):
		if not bool(target.call("try_pickup_body", peer_id, self)):
			return false
		carried_heavy_node = target
		is_carrying_heavy = true
		_set_state_internal(State.CARRYING_HEAVY)
		_sync_carried_object_transform()
		return true

	# Case 3: Downed crawling teammate PlayerController3D
	if target is PlayerController3D:
		var ally: PlayerController3D = target as PlayerController3D
		if not ally.is_downed_crawling() or ally.being_carried_by != null:
			return false
		ally.being_carried_by = self
		ally.collision_layer = 0
		carried_heavy_node = ally
		is_carrying_heavy = true
		_set_state_internal(State.CARRYING_HEAVY)
		_sync_carried_object_transform()
		return true

	return false


func try_lift_heavy(target: Node3D) -> bool:
	return try_start_heavy_carry(target)


func drop_carried_object(throw_forward: bool = false) -> Node3D:
	if carried_heavy_node == null or not is_instance_valid(carried_heavy_node):
		carried_heavy_node = null
		is_carrying_heavy = false
		if state == State.CARRYING_HEAVY:
			_set_state_internal(State.NORMAL)
		return null

	var dropped: Node3D = carried_heavy_node
	carried_heavy_node = null
	is_carrying_heavy = false

	var forward_dir: Vector3 = _get_aim_direction()
	var drop_pos: Vector3 = global_position + Vector3(forward_dir.x, 0.0, forward_dir.z).normalized() * 1.15 + Vector3(0.0, 0.65, 0.0)
	var impulse: Vector3 = forward_dir * (6.2 if throw_forward else 1.8) + Vector3(0.0, 1.6, 0.0)

	if dropped is WorldItem3D:
		var wi: WorldItem3D = dropped as WorldItem3D
		wi.global_position = drop_pos
		wi.arm_throw_or_drop(peer_id, impulse)
	elif dropped.has_method("drop_body"):
		dropped.call("drop_body", drop_pos, impulse, false)
	elif dropped is PlayerController3D:
		var ally: PlayerController3D = dropped as PlayerController3D
		ally.being_carried_by = null
		ally.global_position = drop_pos
		ally._sync_collision_for_state()

	if state == State.CARRYING_HEAVY:
		_set_state_internal(State.NORMAL)
	return dropped


func _sync_carried_object_transform() -> void:
	if carried_heavy_node == null or not is_instance_valid(carried_heavy_node):
		return
	if heavy_carry_anchor != null:
		carried_heavy_node.global_position = heavy_carry_anchor.global_position
		carried_heavy_node.global_rotation = Vector3(0.0, global_rotation.y, 0.0)
	else:
		var fwd: Vector3 = -global_transform.basis.z
		carried_heavy_node.global_position = global_position + Vector3(0.0, 1.25, 0.0) + fwd * 0.85


## Hotbar & Drop / Pickup Helpers

func try_add_world_item_to_hotbar(item: WorldItem3D) -> bool:
	if item == null:
		return false
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("add_hotbar_item"):
		var slot_idx: int = int(pps.call("add_hotbar_item", peer_id, item.item_id))
		if slot_idx >= 0:
			_slot_item_metadata[slot_idx] = item.to_slot_dict()
			refresh_from_profile()
			return true
		notify_message("Túi Hotbar đã đầy! Hãy nâng Skill Túi Đồ hoặc cất bớt đồ lên Xe Tải.")
		return false
	return false


func add_ammo_reserve(ammo_type: String, amount: int) -> void:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("add_ammo"):
		pps.call("add_ammo", peer_id, ammo_type, amount)


func drop_or_throw_active(throw_forward: bool = true) -> bool:
	if state == State.CARRYING_HEAVY:
		return drop_carried_object(throw_forward) != null
	if state != State.NORMAL:
		return false

	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("get_selected_hotbar_slot") or not pps.has_method("remove_hotbar_item_at"):
		return false

	var slot_idx: int = int(pps.call("get_selected_hotbar_slot", peer_id))
	var removed_id: String = str(pps.call("remove_hotbar_item_at", peer_id, slot_idx))
	if removed_id.is_empty():
		return false

	var saved_meta: Dictionary = {}
	if _slot_item_metadata.has(slot_idx):
		saved_meta = (_slot_item_metadata[slot_idx] as Dictionary).duplicate(true)
		_slot_item_metadata.erase(slot_idx)

	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_ps != null and get_parent() != null:
		var wi: WorldItem3D = item_ps.instantiate() as WorldItem3D
		get_parent().add_child(wi)
		var fwd: Vector3 = _get_aim_direction()
		wi.global_position = _get_aim_origin() + fwd * 0.85
		if not saved_meta.is_empty() and str(saved_meta.get("item_id", "")) == removed_id:
			wi.configure_from_slot_dict(saved_meta)
		else:
			wi.setup_from_id(removed_id, false)
		wi.arm_throw_or_drop(peer_id, fwd * (5.5 if throw_forward else 1.5) + Vector3(0.0, 1.5, 0.0))

	refresh_from_profile()
	return true


## Damage, Armor Reduction (15%/30%/45%), Downed Crawling, Medkit Revive, & Jail

func get_armor_damage_reduction() -> float:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("get_armor_tier"):
		armor_tier = int(pps.call("get_armor_tier", peer_id))
	return clampf(float(clampi(armor_tier, 0, 3)) * 0.15, 0.0, 0.45)


func apply_damage(raw_dmg: float, _attacker: Node = null) -> float:
	if raw_dmg <= 0.0 or state == State.CUFFED_JAILED or state == State.DOWNED_CRAWLING:
		return 0.0

	var dr: float = get_armor_damage_reduction()
	var final_dmg: float = maxf(0.0, raw_dmg * (1.0 - dr))
	hp = maxf(0.0, hp - final_dmg)
	current_hp = hp
	hp_changed.emit(hp, max_hp)

	if hp <= 0.0:
		_enter_downed_crawling()

	return final_dmg


func take_damage(raw_dmg: float, attacker: Node = null) -> float:
	return apply_damage(raw_dmg, attacker)


func _enter_downed_crawling() -> void:
	if state == State.CARRYING_HEAVY:
		drop_carried_object(false)
	if state == State.DRIVING_CAR and current_vehicle != null and current_vehicle.has_method("exit_car"):
		current_vehicle.call("exit_car")

	hp = 0.0
	current_hp = 0.0
	is_sprinting = false
	is_crouching = false
	_set_state_internal(State.DOWNED_CRAWLING)
	notify_message("BẠN ĐÃ GỤC! Bò về Xe Tải hoặc dùng Medkit để tự đứng dậy!")
	player_downed.emit(peer_id)


func is_downed() -> bool:
	return state == State.DOWNED_CRAWLING


func is_downed_crawling() -> bool:
	return state == State.DOWNED_CRAWLING


func is_cuffed() -> bool:
	return state == State.CUFFED_JAILED


func try_use_medkit_action() -> bool:
	# 1. If aiming at a downed teammate while standing, revive teammate first!
	var target: Node = _get_raycast_interact_target()
	if target is PlayerController3D and target != self:
		var ally: PlayerController3D = target as PlayerController3D
		if ally.is_downed_crawling():
			return try_revive_ally_with_medkit(ally)

	# 2. Self-revive when DOWNED_CRAWLING (works in BOTH Solo and Co-op!) or heal when injured
	return try_use_medkit_self()


func try_use_medkit_self() -> bool:
	if state == State.CUFFED_JAILED:
		return false
	if state != State.DOWNED_CRAWLING and hp >= max_hp:
		return false

	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "medkit")):
		return false

	pps.call("remove_hotbar_item", peer_id, "medkit")
	refresh_from_profile()

	if state == State.DOWNED_CRAWLING:
		revive_from_downed(65.0)
		notify_message("Đã tự băng bó bằng Medkit và đứng dậy chiến đấu tiếp!")
	else:
		hp = minf(max_hp, hp + 60.0)
		current_hp = hp
		hp_changed.emit(hp, max_hp)
		notify_message("Đã hồi phục máu bằng Medkit!")
	return true


func try_revive_ally_with_medkit(ally: PlayerController3D) -> bool:
	if ally == null or not ally.is_downed_crawling():
		return false
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null or not pps.has_method("has_hotbar_item") or not bool(pps.call("has_hotbar_item", peer_id, "medkit")):
		return false
	pps.call("remove_hotbar_item", peer_id, "medkit")
	refresh_from_profile()
	ally.revive_from_downed(65.0)
	notify_message("Đã cứu đồng đội đứng dậy bằng Medkit!")
	return true


func revive_from_downed(restored_hp: float = 65.0) -> void:
	being_carried_by = null
	hp = clampf(restored_hp, 10.0, max_hp)
	current_hp = hp
	is_jailed = false
	_set_state_internal(State.NORMAL)
	set_camera_third_person(false)
	hp_changed.emit(hp, max_hp)
	player_revived.emit(peer_id)


func set_cuffed_in_jail(jail_pos: Vector3) -> void:
	if state == State.CARRYING_HEAVY:
		drop_carried_object(false)
	if state == State.DRIVING_CAR and current_vehicle != null and current_vehicle.has_method("exit_car"):
		current_vehicle.call("exit_car")

	being_carried_by = null
	is_jailed = true
	hp = maxf(hp, 30.0)
	current_hp = hp
	velocity = Vector3.ZERO
	global_position = jail_pos
	_slot_item_metadata.clear()
	_set_state_internal(State.CUFFED_JAILED)
	set_camera_third_person(false)
	refresh_from_profile()
	notify_message("Bạn đã bị còng tay tống vào Buồng Giam! Đồ đạc nằm ở Bàn Tang Vật bên ngoài.")
	player_jailed.emit(peer_id, jail_pos)


func release_from_jail(release_pos: Vector3 = Vector3.INF) -> void:
	is_jailed = false
	if release_pos != Vector3.INF:
		global_position = release_pos
	hp = maxf(hp, 60.0)
	current_hp = hp
	_set_state_internal(State.NORMAL)
	set_camera_third_person(false)
	notify_message("Đã thoát khỏi Buồng Giam! Hãy ra Bàn Tang Vật nhặt lại trang bị!")
	player_released_from_jail.emit(peer_id)


func on_rescued_from_jail(release_pos: Vector3 = Vector3.INF) -> void:
	release_from_jail(release_pos)


func free_from_jail(release_pos: Vector3 = Vector3.INF) -> void:
	release_from_jail(release_pos)


## Vehicle Enter / Exit Callbacks

func on_entered_vehicle(vehicle: Node3D) -> void:
	if state == State.CARRYING_HEAVY:
		drop_carried_object(false)
	current_vehicle = vehicle
	collision_layer = 0
	velocity = Vector3.ZERO
	_set_state_internal(State.DRIVING_CAR)


func on_exited_vehicle(exit_pos: Vector3) -> void:
	current_vehicle = null
	global_position = exit_pos
	_set_state_internal(State.NORMAL)
	set_camera_third_person(false)


## Interaction, Utility Belt, Combat & Ping Dispatch

func try_interact() -> bool:
	if state == State.CUFFED_JAILED:
		return false

	if state == State.DRIVING_CAR and current_vehicle != null and is_instance_valid(current_vehicle):
		if current_vehicle.has_method("exit_car"):
			current_vehicle.call("exit_car")
			return true

	if state == State.CARRYING_HEAVY:
		# Allow pressing Early Retreat button or pulling Sell Lever even while holding heavy loot,
		# otherwise drop carried item cleanly if nothing interactive is targeted.
		var carry_target: Node = _get_raycast_interact_target()
		if carry_target != null and (carry_target is TeamVan3D or carry_target is SellZoneLever3D):
			if carry_target.has_method("interact"):
				return bool(carry_target.call("interact", self))
		return false

	if state == State.DOWNED_CRAWLING:
		# While downed crawling: can press TeamVan Early Retreat button OR use own Medkit!
		var downed_target: Node = _get_raycast_interact_target()
		if downed_target != null and (downed_target is TeamVan3D or downed_target.is_in_group("team_van") or downed_target.is_in_group("early_retreat_button")):
			if downed_target.has_method("interact"):
				return bool(downed_target.call("interact", self))
		return try_use_medkit_self()

	var target: Node = _get_raycast_interact_target()
	if target == null:
		return false

	# Standing player interacting with a downed teammate: revive with Medkit if held, else lift carry!
	if target is PlayerController3D and target != self:
		var ally: PlayerController3D = target as PlayerController3D
		if ally.is_downed_crawling():
			if try_revive_ally_with_medkit(ally):
				return true
			return try_start_heavy_carry(ally)

	# Standing player interacting with incapacitated NPC body -> lift carry (checks heavy_lift_lv >= 1)!
	if target.is_in_group("npc") and target is Node3D:
		if target.has_method("can_be_carried") and bool(target.call("can_be_carried")):
			return try_start_heavy_carry(target as Node3D)

	if target.has_method("interact"):
		return bool(target.call("interact", self))
	return false


func try_use_utility() -> bool:
	if state != State.NORMAL:
		return false
	var target: Node = _get_raycast_interact_target()
	if target == null:
		return false
	if target.has_method("use_utility"):
		return bool(target.call("use_utility", self))
	return false


func try_ping_mark() -> Node:
	if state in [State.CUFFED_JAILED, State.DRIVING_CAR] or weapon_system == null:
		return null
	return weapon_system.ping_from_ray(_get_aim_origin(), _get_aim_direction(), 75.0, 5.0)


func try_primary_action() -> bool:
	if state == State.DOWNED_CRAWLING:
		if get_equipped_item_id() == "medkit":
			return try_use_medkit_self()
		return false
	if not can_use_weapons() or weapon_system == null:
		return false
	var res: Dictionary = weapon_system.execute_primary_action(get_equipped_item_id(), _get_aim_origin(), _get_aim_direction())
	return bool(res.get("ok", false))


func try_secondary_action() -> bool:
	if not can_use_weapons() or weapon_system == null:
		return false
	return weapon_system.execute_secondary_action(get_equipped_item_id(), _get_aim_origin(), _get_aim_direction())


func _handle_continuous_auto_fire() -> void:
	if not can_use_weapons() or weapon_system == null or _is_ui_blocking_gameplay_input():
		return
	var eq: String = get_equipped_item_id()
	if weapon_system.is_weapon_automatic(eq) and Input.is_action_pressed("primary_attack"):
		weapon_system.execute_primary_action(eq, _get_aim_origin(), _get_aim_direction())


func get_interaction_prompt() -> String:
	return current_prompt_text


func notify_message(message: String) -> void:
	last_notification_message = message
	notification_requested.emit(message)
	if is_inside_tree() and get_tree() != null:
		var hud: Node = get_tree().get_first_node_in_group("hud")
		if hud != null and hud.has_method("show_notification"):
			hud.call("show_notification", message)


## Visual Customization (Mask Tint & Armor_Lv1..3 Nodes)

func set_mask_color(color: Color) -> void:
	apply_mask_color(color)


func apply_mask_color(color: Color) -> void:
	mask_color = color
	if visual_root_3p == null:
		return
	var mask_node: Node = visual_root_3p.find_child("MaskMesh", true, false)
	if mask_node is MeshInstance3D:
		var mi: MeshInstance3D = mask_node as MeshInstance3D
		mi.material_override = ModelLoaderHelper.make_flat_material(color, 0.05, 0.86)


func update_armor_visuals(tier: int) -> void:
	armor_tier = clampi(tier, 0, 3)
	if visual_root_3p == null:
		return
	for lv_idx: int in [1, 2, 3]:
		var armor_node: Node = visual_root_3p.find_child("Armor_Lv%d" % lv_idx, true, false)
		if armor_node is Node3D:
			(armor_node as Node3D).visible = (armor_tier == lv_idx)


func _refresh_equipped_viewmodel() -> void:
	if equipped_model_anchor == null:
		return
	var eq_id: String = get_equipped_item_id()
	if eq_id == _equipped_viewmodel_id:
		return
	_equipped_viewmodel_id = eq_id

	for child in equipped_model_anchor.get_children():
		child.queue_free()

	if eq_id.is_empty() or eq_id == "fists":
		return

	var meta: Dictionary = ModelLoaderHelper.resolve_item_metadata(self, eq_id)
	var paths: Array = meta.get("glb_paths", [])
	var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null(paths)
	if inst != null:
		inst.scale = Vector3(0.65, 0.65, 0.65)
		equipped_model_anchor.add_child(inst)


## Internal Helpers & Node Construction

func _set_state_internal(new_state: int) -> void:
	var old_state: int = state
	state = new_state
	is_jailed = (state == State.CUFFED_JAILED)
	is_carrying_heavy = (state == State.CARRYING_HEAVY)
	_sync_collision_for_state()
	if visual_root_3p != null:
		visual_root_3p.rotation.x = deg_to_rad(-78.0) if state == State.DOWNED_CRAWLING else 0.0
	if not can_use_third_person_camera() and is_third_person:
		set_camera_third_person(false)
	else:
		_apply_camera_mode_visuals()
	if old_state != new_state:
		state_changed.emit(old_state, new_state)


func _sync_collision_for_state() -> void:
	if state == State.DRIVING_CAR or being_carried_by != null:
		collision_layer = 0
		collision_mask = 0
	elif state == State.DOWNED_CRAWLING:
		collision_layer = LAYER_PLAYER_BODY | LAYER_CARRYABLE_HEAVY
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	else:
		collision_layer = LAYER_PLAYER_BODY
		collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY


func _get_aim_origin() -> Vector3:
	if fp_camera != null and fp_camera.is_inside_tree():
		return fp_camera.global_position
	return global_position + Vector3(0.0, 1.5, 0.0)


func _get_aim_direction() -> Vector3:
	if fp_camera != null and fp_camera.is_inside_tree():
		return -fp_camera.global_transform.basis.z
	return -global_transform.basis.z


func _get_raycast_interact_target() -> Node:
	if interaction_ray == null:
		return null
	interaction_ray.force_raycast_update()
	if not interaction_ray.is_colliding():
		return null
	var col: Object = interaction_ray.get_collider()
	if not (col is Node):
		return null
	var n: Node = col as Node
	if n.has_meta("forward_interact_owner"):
		var owner_ref: Variant = n.get_meta("forward_interact_owner")
		if owner_ref is Node and is_instance_valid(owner_ref):
			return owner_ref as Node
	if n.has_method("get_npc_brain"):
		var brain: Variant = n.call("get_npc_brain")
		if brain is Node and is_instance_valid(brain):
			return brain as Node
	return n


func _update_interaction_prompt_scan() -> void:
	if state == State.CUFFED_JAILED:
		current_prompt_text = "Đang bị giam — Chờ đồng đội giải cứu!"
		return
	if state == State.DRIVING_CAR:
		current_prompt_text = "[E] Xuống xe  |  [V] Đổi góc nhìn 1st / 3rd"
		return
	if state == State.CARRYING_HEAVY:
		var carry_tgt: Node = _get_raycast_interact_target()
		if carry_tgt != null and (carry_tgt is TeamVan3D or carry_tgt is SellZoneLever3D) and carry_tgt.has_method("get_interaction_prompt"):
			current_prompt_text = str(carry_tgt.call("get_interaction_prompt"))
		else:
			current_prompt_text = "[G] Thả / Ném vật nặng đang bê"
		return
	if state == State.DOWNED_CRAWLING:
		var dtgt: Node = _get_raycast_interact_target()
		if dtgt != null and dtgt.has_method("get_interaction_prompt") and (dtgt is TeamVan3D or dtgt.is_in_group("team_van")):
			current_prompt_text = str(dtgt.call("get_interaction_prompt"))
		else:
			current_prompt_text = "ĐANG BÒ LẾT — [E] Dùng Medkit tự cứu hoặc bò về Xe Tải!"
		return

	var target: Node = _get_raycast_interact_target()
	if target == null:
		current_prompt_text = ""
		return
	if target is PlayerController3D and target != self and (target as PlayerController3D).is_downed_crawling():
		current_prompt_text = "[E] Cứu đồng đội (Medkit) / Bê đồng đội (Khuân Nặng Cấp 1)"
		return
	if target.has_method("get_interaction_prompt"):
		var mlist: Array[Dictionary] = target.get_method_list()
		for md: Dictionary in mlist:
			if str(md.get("name", "")) == "get_interaction_prompt":
				var argc: int = (md.get("args", []) as Array).size()
				current_prompt_text = str(target.call("get_interaction_prompt", self) if argc >= 1 else target.call("get_interaction_prompt"))
				return
	current_prompt_text = ""


func _check_hotbar_slot_hotkeys(event: InputEvent) -> void:
	var slot_actions: Array[String] = [
		"slot_1", "slot_2", "slot_3", "slot_4", "slot_5",
		"slot_6", "slot_7", "slot_8", "slot_9", "slot_0",
	]
	for i: int in range(slot_actions.size()):
		if InputMap.has_action(slot_actions[i]) and event.is_action_pressed(slot_actions[i]):
			select_hotbar_slot(i)
			return


func select_hotbar_slot(slot_index: int) -> void:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps != null and pps.has_method("set_selected_hotbar_slot"):
		pps.call("set_selected_hotbar_slot", peer_id, slot_index)
		selected_slot = int(pps.call("get_selected_hotbar_slot", peer_id))
	else:
		selected_slot = clampi(slot_index, 0, maxi(hotbar_items.size() - 1, 0))
	_refresh_equipped_viewmodel()


func _update_voice_speaker_position() -> void:
	var vrb: Node = ModelLoaderHelper.get_autoload(self, "VoiceRadioBus")
	if vrb != null and vrb.has_method("set_local_speaker_position"):
		vrb.call("set_local_speaker_position", global_position)


func _is_ui_blocking_gameplay_input() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var term: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term != null and "is_open" in term and bool(term.get("is_open")):
		return true
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and "_chat_open" in hud and bool(hud.get("_chat_open")):
		return true
	return false


func _connect_profile_signals() -> void:
	var pps: Node = ModelLoaderHelper.get_autoload(self, "PlayerProfileStore")
	if pps == null:
		return
	if pps.has_signal("profile_updated"):
		var cb := Callable(self, "_on_profile_updated")
		if not pps.is_connected("profile_updated", cb):
			pps.connect("profile_updated", cb)


func _on_profile_updated(updated_peer_id: int) -> void:
	if updated_peer_id == peer_id:
		refresh_from_profile()


func _ensure_hierarchy() -> void:
	collision_layer = LAYER_PLAYER_BODY
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY

	if body_collision == null:
		body_collision = CollisionShape3D.new()
		body_collision.name = "BodyCollision"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.36
		cap.height = 1.76
		body_collision.shape = cap
		body_collision.position = Vector3(0.0, 0.88, 0.0)
		add_child(body_collision)

	if visual_root_3p == null:
		visual_root_3p = Node3D.new()
		visual_root_3p.name = "VisualRoot3P"
		add_child(visual_root_3p)

	if head_pivot == null:
		head_pivot = Node3D.new()
		head_pivot.name = "HeadPivot"
		head_pivot.position = Vector3(0.0, 1.52, 0.0)
		add_child(head_pivot)

	if fp_camera == null:
		fp_camera = Camera3D.new()
		fp_camera.name = "FPCamera"
		fp_camera.fov = 78.0
		head_pivot.add_child(fp_camera)

	if fp_hands_root == null:
		fp_hands_root = Node3D.new()
		fp_hands_root.name = "FPHandsRoot"
		fp_hands_root.position = Vector3(0.0, -0.26, -0.46)
		fp_camera.add_child(fp_hands_root)

	if equipped_model_anchor == null:
		equipped_model_anchor = Node3D.new()
		equipped_model_anchor.name = "EquippedModelAnchor"
		equipped_model_anchor.position = Vector3(0.24, 0.04, -0.14)
		fp_hands_root.add_child(equipped_model_anchor)

	if heavy_carry_anchor == null:
		heavy_carry_anchor = Marker3D.new()
		heavy_carry_anchor.name = "HeavyCarryAnchor"
		heavy_carry_anchor.position = Vector3(0.0, -0.20, -0.84)
		fp_camera.add_child(heavy_carry_anchor)

	if interaction_ray == null:
		interaction_ray = RayCast3D.new()
		interaction_ray.name = "InteractionRay"
		interaction_ray.target_position = Vector3(0.0, 0.0, -3.1)
		interaction_ray.collide_with_areas = true
		interaction_ray.collide_with_bodies = true
		interaction_ray.collision_mask = (
			LAYER_DOOR_BREAKABLE
			| LAYER_PLAYER_BODY
			| LAYER_NPC_HITBOX
			| LAYER_CARRYABLE_HEAVY
			| LAYER_LOOT_LIGHT
			| LAYER_VEHICLE_BODY
			| LAYER_ZONE_TRIGGER
		)
		fp_camera.add_child(interaction_ray)
	interaction_ray.add_exception(self)

	if spring_arm_3p == null:
		spring_arm_3p = SpringArm3D.new()
		spring_arm_3p.name = "SpringArm3P"
		spring_arm_3p.position = Vector3(0.0, 1.55, 0.0)
		spring_arm_3p.spring_length = 3.6
		spring_arm_3p.collision_mask = LAYER_WORLD_WALL
		add_child(spring_arm_3p)

	if tp_camera == null:
		tp_camera = Camera3D.new()
		tp_camera.name = "TPCamera"
		tp_camera.fov = 74.0
		spring_arm_3p.add_child(tp_camera)

	if weapon_system == null:
		weapon_system = WeaponSystem.new()
		weapon_system.name = "WeaponSystem"
		weapon_system.owner_player = self
		add_child(weapon_system)
	else:
		weapon_system.owner_player = self


func _setup_character_models() -> void:
	# 1. 3rd-person burglar_player.glb (or procedural PillHead + GooglyEyes + Armor_Lv1..3 fallback)
	if visual_root_3p != null and visual_root_3p.get_child_count() == 0:
		var body_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/characters/burglar_player.glb"
		])
		if body_glb != null:
			body_glb.name = "BurglarModel"
			visual_root_3p.add_child(body_glb)
		else:
			_build_procedural_burglar_fallback(visual_root_3p)

	# 2. 1st-person fp_hands.glb (or procedural LeftHand + RightHand fallback)
	if fp_hands_root != null and fp_hands_root.get_node_or_null("HandsModel") == null:
		var hands_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/characters/fp_hands.glb"
		])
		if hands_glb != null:
			hands_glb.name = "HandsModel"
			fp_hands_root.add_child(hands_glb)
		else:
			var fallback_hands := Node3D.new()
			fallback_hands.name = "HandsModel"
			for side_idx: int in [-1, 1]:
				var h := MeshInstance3D.new()
				h.name = "LeftHand" if side_idx < 0 else "RightHand"
				var bm := BoxMesh.new()
				bm.size = Vector3(0.11, 0.08, 0.22)
				h.mesh = bm
				h.position = Vector3(float(side_idx) * 0.24, -0.02, 0.0)
				h.material_override = ModelLoaderHelper.make_flat_material(Color(0.20, 0.22, 0.25), 0.05, 0.9)
				fallback_hands.add_child(h)
			fp_hands_root.add_child(fallback_hands)


func _build_procedural_burglar_fallback(parent_root: Node3D) -> void:
	var torso := MeshInstance3D.new()
	torso.name = "Torso"
	var tm := BoxMesh.new()
	tm.size = Vector3(0.52, 0.68, 0.32)
	torso.mesh = tm
	torso.position = Vector3(0.0, 0.98, 0.0)
	torso.material_override = ModelLoaderHelper.make_flat_material(Color(0.16, 0.17, 0.20), 0.0, 0.9)
	parent_root.add_child(torso)

	var armor_colors: Array[Color] = [
		Color(0.32, 0.36, 0.40),
		Color(0.24, 0.40, 0.58),
		Color(0.18, 0.20, 0.24),
	]
	for lv: int in [1, 2, 3]:
		var arm := MeshInstance3D.new()
		arm.name = "Armor_Lv%d" % lv
		var abm := BoxMesh.new()
		abm.size = Vector3(0.56 + float(lv) * 0.02, 0.50 + float(lv) * 0.04, 0.36 + float(lv) * 0.02)
		arm.mesh = abm
		arm.visible = false
		arm.material_override = ModelLoaderHelper.make_flat_material(armor_colors[lv - 1], 0.55, 0.35)
		torso.add_child(arm)

	var pill_head := MeshInstance3D.new()
	pill_head.name = "PillHead"
	var cm := CapsuleMesh.new()
	cm.radius = 0.19
	cm.height = 0.48
	pill_head.mesh = cm
	pill_head.position = Vector3(0.0, 1.54, 0.0)
	parent_root.add_child(pill_head)

	var mask_mesh := MeshInstance3D.new()
	mask_mesh.name = "MaskMesh"
	mask_mesh.mesh = cm
	pill_head.add_child(mask_mesh)

	for eye_idx: int in [-1, 1]:
		var eye := MeshInstance3D.new()
		eye.name = "LeftGooglyEye" if eye_idx < 0 else "RightGooglyEye"
		var sm := SphereMesh.new()
		sm.radius = 0.055 if eye_idx < 0 else 0.045
		sm.height = sm.radius * 2.0
		eye.mesh = sm
		eye.position = Vector3(float(eye_idx) * 0.08, 0.05, -0.17)
		eye.material_override = ModelLoaderHelper.make_flat_material(Color(0.98, 0.98, 0.98), 0.05, 0.2)
		pill_head.add_child(eye)
