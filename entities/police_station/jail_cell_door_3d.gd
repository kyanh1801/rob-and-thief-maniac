class_name JailCellDoor3D
extends StaticBody3D

## Locked Police Station JailCell door.
## Unlockable from OUTSIDE by free teammates via Lockpick, Crowbar pry, weapon breach,
## or automatically when all Police Station guards are incapacitated!

const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_MASK_DEFAULT: int = (1 << 0) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 5)

const WEAPON_BREACH_HITS: Dictionary = {
	"hammer": 2,
	"axe": 2,
	"barrett_50cal": 1,
	"katana": 3,
	"crowbar": 2,
	"ak47": 4,
}

signal cell_door_unlocked(peer_id: int, method: String)
signal cell_door_broken(peer_id: int, weapon_id: String)

@export var is_locked: bool = true
@export var is_open: bool = false
@export var is_broken: bool = false
@export var base_lockpick_duration: float = 3.5
@export var base_lockpick_noise_radius: float = 10.0
@export var max_door_hp: float = 100.0

var door_hp: float = 100.0
var police_station: Node = null

var _collision_shape: CollisionShape3D = null
var _hinge_pivot: Node3D = null


func _init() -> void:
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_MASK_DEFAULT


func _ready() -> void:
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_MASK_DEFAULT
	door_hp = max_door_hp
	add_to_group("jail_cell_door")
	add_to_group("breakable_door")
	add_to_group("interactable")
	_ensure_structure()
	_sync_visuals()


func _ensure_structure() -> void:
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.2, 2.3, 0.14)
		_collision_shape.shape = box
		_collision_shape.position = Vector3(0.0, 1.15, 0.0)
		add_child(_collision_shape)

	_hinge_pivot = get_node_or_null("HingePivot") as Node3D
	if _hinge_pivot == null:
		_hinge_pivot = Node3D.new()
		_hinge_pivot.name = "HingePivot"
		_hinge_pivot.position = Vector3(-0.6, 0.0, 0.0)
		add_child(_hinge_pivot)

		var frame_mat := StandardMaterial3D.new()
		frame_mat.albedo_color = Color(0.24, 0.27, 0.32, 1.0)
		frame_mat.metallic = 0.85
		frame_mat.roughness = 0.30

		var bar_door := MeshInstance3D.new()
		bar_door.name = "JailBarsMesh"
		var dm := BoxMesh.new()
		dm.size = Vector3(1.2, 2.3, 0.10)
		bar_door.mesh = dm
		bar_door.position = Vector3(0.6, 1.15, 0.0)
		bar_door.material_override = frame_mat
		_hinge_pivot.add_child(bar_door)


func lock_cell_door() -> void:
	if is_broken:
		return
	is_locked = true
	is_open = false
	_sync_visuals()


func unlock_and_open(peer_id: int = 0, method: String = "station_clear") -> void:
	is_locked = false
	is_open = true
	_sync_visuals()
	cell_door_unlocked.emit(peer_id, method)
	if police_station != null and police_station.has_method("on_jail_cell_opened"):
		police_station.call("on_jail_cell_opened", method, peer_id)


func interact(player: Node) -> bool:
	if is_broken:
		return false
	var peer_id: int = _extract_peer_id(player)
	if _is_peer_jailed(peer_id):
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Cửa buồng giam khóa từ bên ngoài! Cần đồng đội giải cứu.")
		return false

	if is_locked:
		if player != null and player.has_method("get_equipped_item_id"):
			if String(player.call("get_equipped_item_id")) == "crowbar":
				return try_pry_with_crowbar(peer_id)
		var res: Dictionary = try_lockpick(peer_id)
		if not bool(res.get("ok", false)) and player != null and player.has_method("notify_message"):
			player.call("notify_message", String(res.get("reason", "Cần Kẹp cạy khóa để mở buồng giam!")))
		return bool(res.get("ok", false))

	is_open = not is_open
	_sync_visuals()
	if is_open and police_station != null and police_station.has_method("on_jail_cell_opened"):
		police_station.call("on_jail_cell_opened", "manual", peer_id)
	return true


func use_utility(player: Node) -> bool:
	if is_broken or not is_locked:
		return false
	var peer_id: int = _extract_peer_id(player)
	if _is_peer_jailed(peer_id):
		return false
	var res: Dictionary = try_lockpick(peer_id)
	return bool(res.get("ok", false))


func try_lockpick(peer_id: int = 1) -> Dictionary:
	if is_broken or not is_locked:
		return {"ok": false, "reason": "Buồng giam đã mở"}
	if _is_peer_jailed(peer_id):
		return {"ok": false, "reason": "Không thể tự cạy khóa từ bên trong khi đang bị còng tay!"}
	if not _consume_lockpick(peer_id):
		return {"ok": false, "reason": "Hết Kẹp cạy khóa!"}

	var lv: int = _get_lockpick_lv(peer_id)
	var speed_mult: float = 1.5 if lv >= 1 else 1.0
	var duration: float = base_lockpick_duration / speed_mult
	var noise: float = 0.0 if lv >= 2 else (base_lockpick_noise_radius * (0.7 if lv == 1 else 1.0))
	if noise > 0.0:
		_emit_noise(noise, "jail_lockpick", peer_id)

	unlock_and_open(peer_id, "lockpick")
	return {
		"ok": true,
		"duration": duration,
		"noise_radius": noise,
		"lockpick_lv": lv,
	}


func try_pry_with_crowbar(peer_id: int = 1) -> bool:
	if is_broken or _is_peer_jailed(peer_id):
		return false
	_emit_noise(22.0, "jail_crowbar_pry", peer_id)
	unlock_and_open(peer_id, "crowbar")
	return true


func take_weapon_hit(hit_info: Dictionary) -> bool:
	if is_broken:
		return false
	var weapon_id: String = String(hit_info.get("weapon_id", ""))
	var hits_needed: int = int(WEAPON_BREACH_HITS.get(weapon_id, 0))
	if hits_needed <= 0:
		return false

	var peer_id: int = int(hit_info.get("attacker_peer_id", hit_info.get("peer_id", 1)))
	if _is_peer_jailed(peer_id):
		return false

	var dmg: float = max_door_hp / float(hits_needed)
	door_hp = maxf(0.0, door_hp - dmg - 0.01)
	if police_station != null and police_station.has_method("on_station_attacked"):
		police_station.call("on_station_attacked", global_position, false)

	if door_hp <= 0.0:
		is_broken = true
		is_locked = false
		is_open = true
		_emit_noise(25.0, "jail_door_breach", peer_id)
		_sync_visuals()
		cell_door_broken.emit(peer_id, weapon_id)
		if police_station != null and police_station.has_method("on_jail_cell_opened"):
			police_station.call("on_jail_cell_opened", "weapon_breach", peer_id)
	else:
		_emit_noise(16.0, "jail_door_hit", peer_id)
	return true


func get_interaction_prompt(player: Node = null) -> String:
	if is_broken:
		return "Cửa Buồng Giam (Đã phá bung)"
	if player != null and _is_peer_jailed(_extract_peer_id(player)):
		return "Đang bị giam — Chờ đồng đội cạy khóa hoặc hạ cảnh sát trực!"
	if is_locked:
		return "[F / E] Cạy khóa Buồng Giam giải cứu đồng đội"
	return "[E] Đóng cửa buồng giam" if is_open else "[E] Mở cửa buồng giam"


func _sync_visuals() -> void:
	if _collision_shape != null:
		_collision_shape.disabled = is_open or is_broken
	collision_layer = 0 if is_broken else LAYER_DOOR_BREAKABLE
	if _hinge_pivot != null:
		if is_broken:
			_hinge_pivot.visible = false
		else:
			_hinge_pivot.visible = true
			_hinge_pivot.rotation.y = deg_to_rad(-95.0) if is_open else 0.0


func _is_peer_jailed(peer_id: int) -> bool:
	if police_station != null and police_station.has_method("is_peer_jailed"):
		return bool(police_station.call("is_peer_jailed", peer_id))
	return false


func _consume_lockpick(peer_id: int) -> bool:
	if not is_inside_tree():
		return false
	var pps: Node = get_tree().root.get_node_or_null("PlayerProfileStore")
	if pps != null and pps.has_method("consume_lockpick"):
		return bool(pps.call("consume_lockpick", peer_id))
	return false


func _get_lockpick_lv(peer_id: int) -> int:
	if not is_inside_tree():
		return 0
	var pps: Node = get_tree().root.get_node_or_null("PlayerProfileStore")
	if pps != null and pps.has_method("get_skill_level"):
		return int(pps.call("get_skill_level", peer_id, "lockpick_lv"))
	return 0


func _emit_noise(radius: float, src: String, peer_id: int) -> void:
	if not is_inside_tree():
		return
	var nb: Node = get_tree().root.get_node_or_null("NoiseBus")
	if nb != null and nb.has_method("emit_noise"):
		nb.call("emit_noise", global_position, radius, src, peer_id)


func _extract_peer_id(player: Node) -> int:
	if player == null:
		return 1
	var raw_pid: Variant = player.get("peer_id")
	if raw_pid != null and int(raw_pid) > 0:
		return int(raw_pid)
	var auth: int = player.get_multiplayer_authority()
	return auth if auth > 0 else 1
