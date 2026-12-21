class_name JailCellDoor3D
extends StaticBody3D

## Locked Police Station JailCell door with open iron prison bars.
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
@export var base_lockpick_noise_radius: float = 4.8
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
	else:
		for ch: Node in _hinge_pivot.get_children():
			ch.queue_free()

	# Build genuine iron prison bars door with visible open gaps!
	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.50, 0.55, 0.62, 1.0)
	steel_mat.metallic = 0.84
	steel_mat.roughness = 0.28

	var lock_mat := StandardMaterial3D.new()
	lock_mat.albedo_color = Color(0.82, 0.64, 0.20, 1.0)
	lock_mat.metallic = 0.88
	lock_mat.roughness = 0.24

	# Top & bottom horizontal rails
	for ry: float in [0.06, 1.15, 2.26]:
		var rail := MeshInstance3D.new()
		var rbox := BoxMesh.new()
		rbox.size = Vector3(1.20, 0.06, 0.07)
		rail.mesh = rbox
		rail.position = Vector3(0.60, ry, 0.0)
		rail.material_override = steel_mat
		_hinge_pivot.add_child(rail)

	# Outer stiles + 4 vertical prison bars with clear ~0.19m open gaps
	var bar_x_positions: Array[float] = [0.04, 0.26, 0.48, 0.72, 0.94, 1.16]
	for i: int in range(bar_x_positions.size()):
		var bar := MeshInstance3D.new()
		bar.name = "DoorBar_%d" % i
		var cyl := CylinderMesh.new()
		var is_stile: bool = (i == 0 or i == bar_x_positions.size() - 1)
		cyl.top_radius = 0.032 if is_stile else 0.022
		cyl.bottom_radius = cyl.top_radius
		cyl.height = 2.28
		cyl.radial_segments = 8
		bar.mesh = cyl
		bar.position = Vector3(bar_x_positions[i], 1.15, 0.0)
		bar.material_override = steel_mat
		_hinge_pivot.add_child(bar)

	# Brass lock box on latch side
	var lock_box := MeshInstance3D.new()
	lock_box.name = "LockPlate"
	var lbm := BoxMesh.new()
	lbm.size = Vector3(0.14, 0.22, 0.11)
	lock_box.mesh = lbm
	lock_box.position = Vector3(1.10, 1.15, 0.0)
	lock_box.material_override = lock_mat
	_hinge_pivot.add_child(lock_box)


func lock_cell_door() -> void:
	if is_broken:
		return
	is_locked = true
	is_open = false
	_sync_visuals()
	_broadcast_door_state()


func unlock_and_open(peer_id: int = 0, method: String = "station_clear") -> void:
	is_locked = false
	is_open = true
	_sync_visuals()
	_play_sfx_3d("door_open", -2.0)
	_broadcast_door_state()
	cell_door_unlocked.emit(peer_id, method)
	if police_station != null and police_station.has_method("on_jail_cell_opened"):
		police_station.call("on_jail_cell_opened", method, peer_id)


func interact(player: Node = null) -> bool:
	if is_broken or player == null:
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
	_play_sfx_3d("door_open", -3.0)
	_broadcast_door_state()
	if is_open and police_station != null and police_station.has_method("on_jail_cell_opened"):
		police_station.call("on_jail_cell_opened", "manual", peer_id)
	return true


func use_utility(player: Node = null) -> bool:
	if is_broken or not is_locked or player == null:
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
	var noise: float = 0.0
	if lv == 0:
		noise = base_lockpick_noise_radius
	elif lv == 1:
		noise = 2.5
	if noise > 0.0:
		_emit_noise(noise, "jail_lockpick", peer_id)

	_play_sfx_3d("lockpick_tick", -2.5)
	if _can_send_rpc() and not multiplayer.is_server():
		_rpc_client_request_unlock.rpc_id(1, peer_id, "lockpick")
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
	_emit_noise(20.0, "jail_crowbar_pry", peer_id)
	_play_sfx_3d("door_smash", -1.5)
	if _can_send_rpc() and not multiplayer.is_server():
		_rpc_client_request_unlock.rpc_id(1, peer_id, "crowbar")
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

	if _can_send_rpc() and not multiplayer.is_server() and not bool(hit_info.get("_from_rpc", false)):
		_rpc_client_weapon_breach_hit.rpc_id(1, weapon_id, peer_id)
		return true

	var dmg: float = max_door_hp / float(hits_needed)
	door_hp = maxf(0.0, door_hp - dmg - 0.01)
	if police_station != null and police_station.has_method("on_station_attacked"):
		police_station.call("on_station_attacked", _safe_world_pos(), false)

	if door_hp <= 0.0:
		is_broken = true
		is_locked = false
		is_open = true
		_play_sfx_3d("door_smash", -1.0)
		_emit_noise(25.0, "jail_door_breach", peer_id)
		_sync_visuals()
		_broadcast_door_state()
		cell_door_broken.emit(peer_id, weapon_id)
		if police_station != null and police_station.has_method("on_jail_cell_opened"):
			police_station.call("on_jail_cell_opened", "weapon_breach", peer_id)
	else:
		_play_sfx_3d("hit_ko_thud", -2.5)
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


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_request_unlock(peer_id: int, method: String) -> void:
	if multiplayer.is_server():
		unlock_and_open(peer_id, method)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_weapon_breach_hit(weapon_id: String, peer_id: int) -> void:
	if multiplayer.is_server():
		take_weapon_hit({"weapon_id": weapon_id, "peer_id": peer_id, "_from_rpc": true})


func _broadcast_door_state() -> void:
	if _can_send_rpc() and multiplayer.is_server():
		_rpc_sync_door_state.rpc(is_locked, is_open, is_broken, door_hp)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_door_state(locked_now: bool, open_now: bool, broken_now: bool, hp_now: float) -> void:
	is_locked = locked_now
	is_open = open_now
	is_broken = broken_now
	door_hp = hp_now
	_sync_visuals()


func _can_send_rpc() -> bool:
	if not is_inside_tree() or multiplayer == null or multiplayer.multiplayer_peer == null:
		return false
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var nm: Node = get_tree().root.get_node_or_null("NetworkManager")
	if nm != null and "is_online_multiplayer" in nm:
		return bool(nm.get("is_online_multiplayer"))
	return false


func _safe_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _play_sfx_3d(sfx_id: String, vol_db: float = -2.0) -> void:
	if not is_inside_tree():
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		sfx.call("play_3d", sfx_id, _safe_world_pos(), vol_db, 0.05, false)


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
		nb.call("emit_noise", _safe_world_pos(), radius, src, peer_id)


func _extract_peer_id(player: Node) -> int:
	if player == null:
		return 1
	var raw_pid: Variant = player.get("peer_id")
	if raw_pid != null and int(raw_pid) > 0:
		return int(raw_pid)
	var auth: int = player.get_multiplayer_authority()
	return auth if auth > 0 else 1
