class_name BreakableDoor3D
extends StaticBody3D

## Lockable wooden door supporting Lockpick (Lv0=4.8m, Lv1=+50% speed & 2.5m, Lv2=0.0m silent),
## Crowbar noisy pry, weapon breaching (Hammer/Axe 1 hit, Katana 2 hits), Co-op RPC sync, and SFX.

signal door_unlocked(peer_id: int, method: String)
signal door_broken(peer_id: int, weapon_id: String)
signal door_toggled(is_open_now: bool)

const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_MASK_DEFAULT: int = (1 << 0) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 5)

const WEAPON_DOOR_HITS: Dictionary = {
	"hammer": 1,
	"axe": 1,
	"barrett_50cal": 1,
	"katana": 2,
	"crowbar": 2,
	"ak47": 3,
}

@export var is_locked: bool = true
@export var is_open: bool = false
@export var is_broken: bool = false
@export var base_lockpick_duration: float = 3.0
@export var base_lockpick_noise_radius: float = 4.8
@export var max_door_hp: float = 100.0

var door_hp: float = 100.0
var last_lockpick_noise_emitted: float = 0.0
var last_lockpick_duration_used: float = 0.0

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var hinge_pivot: Node3D = get_node_or_null("HingePivot") as Node3D
@onready var door_mesh: MeshInstance3D = get_node_or_null("HingePivot/DoorMesh") as MeshInstance3D


func _ready() -> void:
	add_to_group("breakable_door")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_MASK_DEFAULT
	door_hp = max_door_hp
	_ensure_visual_nodes()
	_sync_door_state_visuals()


func get_lockpick_speed_multiplier(lockpick_lv: int) -> float:
	if lockpick_lv >= 1:
		return 1.5
	return 1.0


func get_lockpick_duration(lockpick_lv: int) -> float:
	var speed_mult: float = get_lockpick_speed_multiplier(lockpick_lv)
	return base_lockpick_duration / speed_mult


func get_lockpick_noise_radius(lockpick_lv: int) -> float:
	if lockpick_lv >= 2:
		return 0.0
	if lockpick_lv == 1:
		return 2.5
	return base_lockpick_noise_radius


func get_effective_lockpick_duration(peer_id: int = 1) -> float:
	var lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "lockpick_lv")
	return get_lockpick_duration(lv)


func get_effective_lockpick_noise(peer_id: int = 1) -> float:
	var lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "lockpick_lv")
	return get_lockpick_noise_radius(lv)


func get_interaction_prompt(player: Node = null) -> String:
	if is_broken:
		return ""
	if is_locked:
		if player != null and player.has_method("get_equipped_item_id"):
			var eq: String = str(player.call("get_equipped_item_id"))
			if eq == "crowbar":
				return "[E] Cạy tung khóa bằng Xà beng (Ồn)"
		return "[F / E] Cạy khóa (Tốn 1 Kẹp khóa)"
	return "[E] Đóng cửa" if is_open else "[E] Mở cửa"


func interact(player: Node) -> bool:
	if is_broken:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if is_locked:
		if player != null and player.has_method("get_equipped_item_id"):
			if str(player.call("get_equipped_item_id")) == "crowbar":
				return try_pry_with_crowbar(peer_id)
		var res: Dictionary = try_lockpick(peer_id)
		if not bool(res.get("ok", false)) and player != null and player.has_method("notify_message"):
			player.call("notify_message", str(res.get("reason", "Cửa đang khóa - Cần Kẹp cạy khóa")))
		return bool(res.get("ok", false))
	toggle_open()
	return true


func use_utility(player: Node) -> bool:
	if is_broken or not is_locked:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var res: Dictionary = try_lockpick(peer_id)
	if not bool(res.get("ok", false)) and player != null and player.has_method("notify_message"):
		player.call("notify_message", str(res.get("reason", "Không có Kẹp cạy khóa!")))
	return bool(res.get("ok", false))


func try_lockpick(peer_id: int = 1) -> Dictionary:
	if is_broken or not is_locked:
		return {"ok": false, "reason": "Cửa đã mở khóa"}

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		if ModelLoaderHelper.get_lockpick_count(self, peer_id) <= 0:
			return {"ok": false, "reason": "Hết Kẹp cạy khóa!"}
		_rpc_request_lockpick.rpc_id(1, peer_id)
		return {"ok": true, "duration": get_effective_lockpick_duration(peer_id), "noise_radius": get_effective_lockpick_noise(peer_id)}

	if not ModelLoaderHelper.consume_lockpick(self, peer_id):
		return {"ok": false, "reason": "Hết Kẹp cạy khóa!"}

	var lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "lockpick_lv")
	var duration: float = get_lockpick_duration(lv)
	var noise: float = get_lockpick_noise_radius(lv)
	last_lockpick_duration_used = duration
	last_lockpick_noise_emitted = noise

	if noise > 0.0:
		ModelLoaderHelper.emit_world_noise(self, global_position, noise, "lockpick", peer_id)
	ModelLoaderHelper.play_sfx_3d(self, "lockpick_tick", global_position, -2.0, 0.06, false)
	ModelLoaderHelper.play_sfx_3d(self, "door_open", global_position, -1.0, 0.05, false)

	is_locked = false
	is_open = true
	_sync_door_state_visuals()
	_broadcast_door_state("lockpick", peer_id, "")
	door_unlocked.emit(peer_id, "lockpick")
	door_toggled.emit(is_open)
	return {
		"ok": true,
		"duration": duration,
		"noise_radius": noise,
		"lockpick_lv": lv,
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_lockpick(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		try_lockpick(sender if sender > 0 else requester_peer_id)


func try_pry_with_crowbar(peer_id: int = 1) -> bool:
	if is_broken:
		return false
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_pry.rpc_id(1, peer_id)
		return true

	is_locked = false
	is_open = true
	ModelLoaderHelper.emit_world_noise(self, global_position, 20.0, "crowbar_pry", peer_id)
	ModelLoaderHelper.play_sfx_3d(self, "door_smash", global_position, 0.0, 0.06, false)
	_sync_door_state_visuals()
	_broadcast_door_state("crowbar", peer_id, "crowbar")
	door_unlocked.emit(peer_id, "crowbar")
	door_toggled.emit(is_open)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_pry(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		try_pry_with_crowbar(sender if sender > 0 else requester_peer_id)


func toggle_open() -> void:
	if is_broken or is_locked:
		return
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_toggle.rpc_id(1)
		return
	is_open = not is_open
	ModelLoaderHelper.play_sfx_3d(self, "door_open", global_position, -2.0, 0.06, false)
	_sync_door_state_visuals()
	_broadcast_door_state("toggle", 1, "")
	door_toggled.emit(is_open)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_toggle() -> void:
	if ModelLoaderHelper.is_host_authority(self):
		toggle_open()


func take_weapon_hit(hit_info: Dictionary) -> bool:
	if is_broken:
		return false

	var weapon_id: String = str(hit_info.get("weapon_id", ""))
	var hits_needed: int = int(hit_info.get("door_hits_to_break", -1))
	if hits_needed < 0:
		hits_needed = int(WEAPON_DOOR_HITS.get(weapon_id, 0))
	if hits_needed <= 0:
		return false

	var peer_id: int = int(hit_info.get("attacker_peer_id", 1))
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_weapon_hit.rpc_id(1, weapon_id, hits_needed, peer_id)
		return true

	_apply_authoritative_door_hit(weapon_id, hits_needed, peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_weapon_hit(weapon_id: String, hits_needed: int, peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		_apply_authoritative_door_hit(weapon_id, hits_needed, peer_id)


func _apply_authoritative_door_hit(weapon_id: String, hits_needed: int, peer_id: int) -> void:
	if is_broken or hits_needed <= 0:
		return
	var dmg: float = max_door_hp / float(hits_needed)
	door_hp = maxf(0.0, door_hp - dmg - 0.01)

	if door_hp <= 0.0:
		_break_door(peer_id, weapon_id)
	else:
		ModelLoaderHelper.emit_world_noise(self, global_position, 14.0, "door_hit", peer_id)
		ModelLoaderHelper.play_sfx_3d(self, "hit_ko_thud", global_position, 0.0, 0.08, false)
		_broadcast_door_state("hit", peer_id, weapon_id)


func _break_door(peer_id: int, weapon_id: String) -> void:
	is_broken = true
	is_locked = false
	is_open = true
	door_hp = 0.0
	ModelLoaderHelper.emit_world_noise(self, global_position, 22.0, "door_break", peer_id)
	ModelLoaderHelper.play_sfx_3d(self, "door_smash", global_position, 1.5, 0.05, false)
	_sync_door_state_visuals()
	_broadcast_door_state("broken", peer_id, weapon_id)
	door_broken.emit(peer_id, weapon_id)


func _broadcast_door_state(event_kind: String, peer_id: int, weapon_id: String) -> void:
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_door_state.rpc(is_locked, is_open, is_broken, door_hp, event_kind, peer_id, weapon_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_door_state(
	locked_now: bool,
	open_now: bool,
	broken_now: bool,
	hp_now: float,
	event_kind: String,
	peer_id: int,
	weapon_id: String
) -> void:
	is_locked = locked_now
	is_open = open_now
	is_broken = broken_now
	door_hp = hp_now
	_sync_door_state_visuals()
	if event_kind == "broken":
		ModelLoaderHelper.play_sfx_3d(self, "door_smash", global_position, 1.5, 0.05, false)
		door_broken.emit(peer_id, weapon_id)
	elif event_kind in ["lockpick", "crowbar", "toggle"]:
		ModelLoaderHelper.play_sfx_3d(self, "door_open", global_position, -2.0, 0.06, false)
		door_toggled.emit(is_open)


func _ensure_visual_nodes() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.1, 2.2, 0.12)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 1.1, 0.0)
		add_child(collision_shape)
	if hinge_pivot == null:
		hinge_pivot = Node3D.new()
		hinge_pivot.name = "HingePivot"
		hinge_pivot.position = Vector3(-0.55, 0.0, 0.0)
		add_child(hinge_pivot)
	if door_mesh == null:
		door_mesh = MeshInstance3D.new()
		door_mesh.name = "DoorMesh"
		var bm := BoxMesh.new()
		bm.size = Vector3(1.1, 2.2, 0.10)
		door_mesh.mesh = bm
		door_mesh.position = Vector3(0.55, 1.1, 0.0)
		door_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.46, 0.30, 0.16), 0.05, 0.88)
		hinge_pivot.add_child(door_mesh)


func _sync_door_state_visuals() -> void:
	if collision_shape != null:
		collision_shape.disabled = is_open or is_broken
	if is_broken:
		collision_layer = 0
	else:
		collision_layer = LAYER_DOOR_BREAKABLE

	if hinge_pivot != null:
		if is_broken:
			hinge_pivot.visible = false
		else:
			hinge_pivot.visible = true
			hinge_pivot.rotation.y = deg_to_rad(-92.0) if is_open else 0.0
