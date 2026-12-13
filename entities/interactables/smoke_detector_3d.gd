class_name SmokeDetector3D
extends StaticBody3D

## Ceiling Smoke / Gas Sensor ("smoke_detector.glb") mounted inside Rich Villas.
## If ACUnit3D injects ac_sleep_gas into a house whose interior AABB contains an active (not is_disabled)
## SmokeDetector3D, it chirps ("smoke_chirp") for 3.0s and trips a 26m "smoke_alarm" noise + +1 Wanted Star
## UNLESS disabled beforehand via [E] or WeaponSystem Hacker Deck raycast!

signal detector_disabled(peer_id: int, method: String)
signal detector_chirping_started(grace_sec: float)
signal smoke_alarm_tripped(world_pos: Vector3)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var alarm_delay_sec: float = 3.0
@export var alarm_noise_radius: float = 26.0
@export var is_disabled: bool = false

var is_chirping: bool = false
var chirp_timer: float = 3.0
var has_tripped_alarm: bool = false

var _chirp_beep_accum: float = 0.0
var _blink_accum: float = 0.0
var _led_mesh: MeshInstance3D = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("smoke_detector")
	add_to_group("pingable")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	chirp_timer = alarm_delay_sec
	_ensure_nodes_and_visuals()
	_refresh_led_visual(true)


func _process(delta: float) -> void:
	if is_disabled:
		return
	_blink_accum += delta
	if has_tripped_alarm:
		var pulse_alarm: bool = fmod(_blink_accum, 0.28) < 0.14
		_refresh_led_visual(pulse_alarm)
	elif is_chirping:
		var pulse_chirp: bool = fmod(_blink_accum, 0.44) < 0.22
		_refresh_led_visual(pulse_chirp)
	else:
		var pulse_idle: bool = fmod(_blink_accum, 2.4) < 0.18
		_refresh_led_visual(pulse_idle)


func _physics_process(delta: float) -> void:
	if is_chirping and not is_disabled and not has_tripped_alarm:
		if ModelLoaderHelper.is_host_authority(self):
			step_detector(delta)


func get_interaction_prompt(_player: Node = null) -> String:
	if is_disabled:
		return "Đầu Báo Khói Trần Nhà (Đã vô hiệu hóa an toàn)"
	if has_tripped_alarm:
		return "Đầu Báo Khói Trần Nhà (ĐANG HÚ BÁO ĐỘNG KHÍ MÊ!)"
	if is_chirping:
		return "[E] Tháo pin Đầu Báo Khói NGAY! (Báo động sau %ds)" % maxi(ceili(chirp_timer), 1)
	return "[E] Tháo pin vô hiệu hóa Đầu Báo Khói (Chống lộ Khí Mê AC)"


func interact(player: Node = null) -> bool:
	if is_disabled:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var ok: bool = disable_detector(peer_id, "manual")
	if ok and player != null and player.has_method("notify_message"):
		player.call("notify_message", "Đã tháo pin vô hiệu hóa Đầu Báo Khói Trần Nhà!")
	return ok


func hack_disable(peer_id: int = 1, _hacker_lv: int = 1) -> bool:
	if _hacker_lv < 1:
		return false
	return disable_detector(peer_id, "hacker_deck")


func disable_detector(peer_id: int = 1, method: String = "manual") -> bool:
	if is_disabled:
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_disable_detector.rpc_id(1, peer_id, method)
		return true

	is_disabled = true
	is_chirping = false
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -2.0, 0.05, false)
	_refresh_led_visual(false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_detector_state.rpc(true, false, false, chirp_timer, peer_id, method)
	detector_disabled.emit(peer_id, method)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_disable_detector(requester_peer_id: int, method: String) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		disable_detector(sender if sender > 0 else requester_peer_id, method)


func on_gas_detected_in_zone(_by_peer_id: int = 0) -> bool:
	if is_disabled or is_chirping or has_tripped_alarm:
		return false
	is_chirping = true
	chirp_timer = maxf(alarm_delay_sec, 0.1)
	_chirp_beep_accum = 0.0
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "smoke_chirp", pos, 0.0, 0.03, true)
	_refresh_led_visual(true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_detector_state.rpc(false, true, false, chirp_timer, 0, "gas_chirp")
	detector_chirping_started.emit(chirp_timer)
	return true


func step_detector(delta: float) -> bool:
	if is_disabled or not is_chirping or has_tripped_alarm:
		return false
	var dt: float = maxf(delta, 0.0)
	if dt <= 0.0:
		return false

	chirp_timer = maxf(0.0, chirp_timer - dt)
	_chirp_beep_accum += dt
	var pos: Vector3 = global_position if is_inside_tree() else position
	if chirp_timer > 0.0:
		if _chirp_beep_accum >= 0.90:
			_chirp_beep_accum = 0.0
			ModelLoaderHelper.play_sfx_3d(self, "smoke_chirp", pos, 0.0, 0.04, false)
		return false

	# 3.0s elapsed without crew disabling the ceiling smoke detector -> trip loud smoke alarm!
	is_chirping = false
	has_tripped_alarm = true
	ModelLoaderHelper.play_sfx_3d(self, "smoke_chirp", pos, 2.0, 0.02, true)
	ModelLoaderHelper.play_sfx_3d(self, "police_siren", pos, -1.0, 0.04, true)
	ModelLoaderHelper.emit_world_noise(self, pos, alarm_noise_radius, "smoke_alarm", 0)
	ModelLoaderHelper.add_wanted_stars(self, 1, false)
	_refresh_led_visual(true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_detector_state.rpc(false, false, true, 0.0, 0, "tripped")
	smoke_alarm_tripped.emit(pos)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_detector_state(
	disabled_now: bool,
	chirping_now: bool,
	tripped_now: bool,
	rem_sec: float,
	peer_id: int,
	event_tag: String
) -> void:
	is_disabled = disabled_now
	is_chirping = chirping_now
	has_tripped_alarm = tripped_now
	chirp_timer = rem_sec
	var pos: Vector3 = global_position if is_inside_tree() else position
	if event_tag == "gas_chirp":
		ModelLoaderHelper.play_sfx_3d(self, "smoke_chirp", pos, 0.0, 0.03, false)
		detector_chirping_started.emit(rem_sec)
	elif event_tag == "tripped":
		ModelLoaderHelper.play_sfx_3d(self, "smoke_chirp", pos, 2.0, 0.02, false)
		smoke_alarm_tripped.emit(pos)
	elif disabled_now:
		ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -2.0, 0.05, false)
		detector_disabled.emit(peer_id, event_tag)
	_refresh_led_visual(not is_disabled)


func _refresh_led_visual(lit: bool) -> void:
	if _led_mesh == null:
		return
	if is_disabled or not lit:
		_led_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.14, 0.16, 0.18), 0.2, 0.5)
	elif has_tripped_alarm:
		_led_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(1.0, 0.14, 0.14), 0.1, 0.25, Color(1.8, 0.15, 0.12))
	elif is_chirping:
		_led_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(1.0, 0.72, 0.14), 0.1, 0.25, Color(1.6, 0.92, 0.16))
	else:
		_led_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.95, 0.18, 0.18), 0.1, 0.3, Color(0.9, 0.12, 0.12))


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.56, 0.38, 0.56)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, -0.10, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/smoke_detector.glb"
		])
		if glb != null:
			glb.name = "DetectorGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

	_led_mesh = visual_root.find_child("StatusLED", true, false) as MeshInstance3D
	if _led_mesh == null:
		_led_mesh = MeshInstance3D.new()
		_led_mesh.name = "StatusLED"
		var sm := SphereMesh.new()
		sm.radius = 0.022
		sm.height = 0.044
		_led_mesh.mesh = sm
		_led_mesh.position = Vector3(0.06, -0.075, 0.0)
		visual_root.add_child(_led_mesh)


func _build_procedural_fallback() -> void:
	var disc := MeshInstance3D.new()
	disc.name = "DetectorDisc"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.14
	cyl.bottom_radius = 0.12
	cyl.height = 0.065
	cyl.radial_segments = 12
	disc.mesh = cyl
	disc.position = Vector3(0.0, -0.032, 0.0)
	disc.material_override = ModelLoaderHelper.make_flat_material(Color(0.90, 0.92, 0.95), 0.1, 0.45)
	visual_root.add_child(disc)
