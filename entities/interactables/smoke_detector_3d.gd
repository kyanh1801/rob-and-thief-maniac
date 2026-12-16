class_name SmokeDetector3D
extends StaticBody3D

## Ceiling Smoke / Gas Sensor ("smoke_detector.glb") mounted inside Rich Villas.
## If ACUnit3D injects ac_sleep_gas into a house whose interior AABB contains an active (not is_disabled)
## SmokeDetector3D, it chirps ("smoke_chirp") for 3.0s and trips a 26m "smoke_alarm" noise ("smoke_chirp_alarm") + +1 Wanted Star
## UNLESS disabled via house BreakerBox3D power cut, Hacker Deck Lv1 raycast/[E], or melee/firearm smash!

signal detector_disabled(peer_id: int, method: String)
signal detector_chirping_started(grace_sec: float)
signal smoke_alarm_tripped(world_pos: Vector3)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var alarm_delay_sec: float = 3.0
@export var alarm_noise_radius: float = 26.0
@export var smash_noise_radius: float = 9.5
@export var is_disabled: bool = false

var linked_breaker_box: Node = null
var is_power_cut: bool = false
var disabled_method: String = ""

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
	call_deferred("_initial_breaker_sync")


func _initial_breaker_sync() -> void:
	_connect_all_breakers()
	refresh_breaker_power_state()


func bind_breaker_box(breaker_node: Node) -> void:
	linked_breaker_box = breaker_node
	if breaker_node != null and is_instance_valid(breaker_node):
		if breaker_node.has_signal("breaker_toggled"):
			var cb := Callable(self, "_on_linked_breaker_toggled")
			if not breaker_node.is_connected("breaker_toggled", cb):
				breaker_node.connect("breaker_toggled", cb)
		if "lights_on" in breaker_node and not bool(breaker_node.get("lights_on")):
			on_house_breaker_cut(1)


func set_breaker_box(breaker_node: Node) -> void:
	bind_breaker_box(breaker_node)


func _on_linked_breaker_toggled(lights_on_now: bool, peer_id: int) -> void:
	if not lights_on_now and not is_disabled:
		on_house_breaker_cut(peer_id)


func _connect_all_breakers() -> void:
	if linked_breaker_box != null and is_instance_valid(linked_breaker_box):
		bind_breaker_box(linked_breaker_box)
	if not is_inside_tree() or get_tree() == null:
		return
	for b_node: Node in get_tree().get_nodes_in_group("breaker_box"):
		if b_node != null and is_instance_valid(b_node) and b_node.has_signal("breaker_toggled"):
			var cb := Callable(self, "_on_any_breaker_toggled").bind(b_node)
			if not b_node.is_connected("breaker_toggled", cb):
				b_node.connect("breaker_toggled", cb)


func _on_any_breaker_toggled(lights_on_now: bool, peer_id: int, breaker_node: Node) -> void:
	if is_disabled or lights_on_now or breaker_node == null or not is_instance_valid(breaker_node):
		return
	if breaker_node == linked_breaker_box:
		on_house_breaker_cut(peer_id)
		return
	var pos: Vector3 = global_position if is_inside_tree() else position
	if breaker_node.has_method("get_world_zone_aabb"):
		var aabb: AABB = breaker_node.call("get_world_zone_aabb") as AABB
		if aabb.has_point(pos):
			on_house_breaker_cut(peer_id)


func refresh_breaker_power_state() -> bool:
	if is_disabled:
		return true
	if linked_breaker_box != null and is_instance_valid(linked_breaker_box):
		if "lights_on" in linked_breaker_box and not bool(linked_breaker_box.get("lights_on")):
			return on_house_breaker_cut(1)
	if not is_inside_tree() or get_tree() == null:
		return false
	var pos: Vector3 = global_position
	for b_node: Node in get_tree().get_nodes_in_group("breaker_box"):
		if b_node == null or not is_instance_valid(b_node):
			continue
		if b_node.has_method("is_point_in_dark_zone") and bool(b_node.call("is_point_in_dark_zone", pos)):
			return on_house_breaker_cut(1)
	return false


func on_house_breaker_cut(peer_id: int = 1) -> bool:
	is_power_cut = true
	return disable_detector(peer_id, "breaker_box")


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
	if not is_disabled:
		if refresh_breaker_power_state():
			return
	if is_chirping and not is_disabled and not has_tripped_alarm:
		if ModelLoaderHelper.is_host_authority(self):
			step_detector(delta)


func get_interaction_prompt(player: Node = null) -> String:
	if is_disabled:
		return "Đầu Báo Khói Trần Nhà (Đã vô hiệu hóa an toàn)"
	if has_tripped_alarm:
		return "Đầu Báo Khói Trần Nhà (ĐANG HÚ BÁO ĐỘNG KHÍ MÊ!)"
	var eq_id: String = ""
	if player != null and player.has_method("get_equipped_item_id"):
		eq_id = str(player.call("get_equipped_item_id"))
	if eq_id == "hacker_deck":
		if is_chirping:
			return "[LMB / E] Hack tắt Đầu Báo Khói NGAY! (Còn %ds)" % maxi(ceili(chirp_timer), 1)
		return "[LMB / E] Hack vô hiệu hóa Đầu Báo Khói (Hacker Cấp 1)"
	if is_chirping:
		return "Đầu Báo Khói ĐANG BÁO KHÍ MÊ (%ds) — Dập Cầu Dao, Hack hoặc Đập Vỡ!" % maxi(ceili(chirp_timer), 1)
	return "Đầu Báo Khói Trần Nhà (Dập Cầu Dao Tổng / Máy Tính Hacker / Đập vỡ)"


func interact(player: Node = null) -> bool:
	if is_disabled:
		return false
	if refresh_breaker_power_state():
		return true

	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var eq_id: String = ""
	if player != null and player.has_method("get_equipped_item_id"):
		eq_id = str(player.call("get_equipped_item_id"))

	if eq_id == "hacker_deck":
		var h_lv: int = ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv")
		if h_lv >= 1 and hack_disable(peer_id, h_lv):
			if player != null and player.has_method("notify_message"):
				player.call("notify_message", "Đã hack vô hiệu hóa Đầu Báo Khói Trần Nhà!")
			return true
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Cần Skill Công Nghệ Cao (Hacker) Cấp 1 để hack Đầu Báo Khói!")
		return false

	# Bare-hand 1-button [E] disarm is strictly forbidden — require tactical counterplay!
	ModelLoaderHelper.play_sfx_ui(self, "ui_click", -5.0)
	if player != null and player.has_method("notify_message"):
		player.call(
			"notify_message",
			"Không thể tháo Đầu Báo Khói bằng tay không — Hãy dập Cầu Dao Tổng, dùng Máy Tính Hacker (Lv1) hoặc vũ khí đập vỡ!"
		)
	return false


func take_weapon_hit(hit_info: Dictionary) -> Dictionary:
	var weapon_id: String = str(hit_info.get("weapon_id", "fists"))
	if weapon_id == "fists" or weapon_id.is_empty():
		return {"ok": false, "disabled": is_disabled, "reason": "bare_hands"}
	if is_disabled:
		return {"ok": false, "disabled": true, "already_disabled": true}

	var attacker_pid: int = int(hit_info.get("attacker_peer_id", hit_info.get("peer_id", 1)))
	var pos: Vector3 = global_position if is_inside_tree() else position
	var ok: bool = disable_detector(attacker_pid, "weapon_smash")
	if ok:
		ModelLoaderHelper.play_sfx_3d(self, "glass_break", pos, -2.5, 0.08, true)
		var n_rad: float = maxf(smash_noise_radius, float(hit_info.get("noise_radius", 4.0)))
		ModelLoaderHelper.emit_world_noise(self, pos, n_rad, "detector_smash", attacker_pid)
		var att: Variant = hit_info.get("attacker")
		if att is Node and (att as Node).has_method("notify_message"):
			(att as Node).call("notify_message", "Đã đập vỡ Đầu Báo Khói Trần Nhà!")
	return {"ok": ok, "disabled": is_disabled, "method": "weapon_smash"}


func hack_disable(peer_id: int = 1, _hacker_lv: int = 1) -> bool:
	if _hacker_lv < 1:
		return false
	return disable_detector(peer_id, "hacker_deck")


func disable_detector(peer_id: int = 1, method: String = "hacker_deck") -> bool:
	if is_disabled:
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_disable_detector.rpc_id(1, peer_id, method)
		return true

	is_disabled = true
	is_chirping = false
	disabled_method = method
	if method == "breaker_box":
		is_power_cut = true
	ModelLoaderHelper.record_tactical_counterplay(self, "smoke_disable")
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "light_switch_click", pos, -2.0, 0.05, false)
	_refresh_led_visual(false)
	if visual_root != null and method == "weapon_smash":
		visual_root.rotation_degrees.z = 16.0
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_detector_state.rpc(true, false, false, chirp_timer, peer_id, method)
	detector_disabled.emit(peer_id, method)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_disable_detector(requester_peer_id: int, method: String) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		disable_detector(sender if sender > 0 else requester_peer_id, method)


func on_gas_detected_in_zone(_by_peer_id: int = 0) -> bool:
	if refresh_breaker_power_state():
		return false
	if is_disabled or is_chirping or has_tripped_alarm:
		return false
	is_chirping = true
	chirp_timer = maxf(alarm_delay_sec, 0.1)
	_chirp_beep_accum = 0.0
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "smoke_chirp", pos, 0.0, 0.03, true)
	_refresh_led_visual(true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_detector_state.rpc(false, true, false, chirp_timer, 0, "gas_chirp")
	detector_chirping_started.emit(chirp_timer)
	return true


func step_detector(delta: float) -> bool:
	if is_disabled or not is_chirping or has_tripped_alarm:
		return false
	if refresh_breaker_power_state():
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

	# 3.0s elapsed without crew disabling the ceiling smoke detector -> trip dedicated smoke_chirp_alarm!
	is_chirping = false
	has_tripped_alarm = true
	var alarm_sfx_id: String = (
		"smoke_chirp_alarm"
		if ResourceLoader.exists("res://assets/audio/sfx/smoke_chirp_alarm.wav") or FileAccess.file_exists("res://assets/audio/sfx/smoke_chirp_alarm.wav")
		else "smoke_chirp"
	)
	ModelLoaderHelper.play_sfx_3d(self, alarm_sfx_id, pos, 2.0, 0.02, true)
	ModelLoaderHelper.emit_world_noise(self, pos, alarm_noise_radius, "smoke_alarm", 0)
	ModelLoaderHelper.add_wanted_stars(self, 1, false)
	_refresh_led_visual(true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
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
		var alarm_sfx_id: String = (
			"smoke_chirp_alarm"
			if ResourceLoader.exists("res://assets/audio/sfx/smoke_chirp_alarm.wav") or FileAccess.file_exists("res://assets/audio/sfx/smoke_chirp_alarm.wav")
			else "smoke_chirp"
		)
		ModelLoaderHelper.play_sfx_3d(self, alarm_sfx_id, pos, 2.0, 0.02, false)
		smoke_alarm_tripped.emit(pos)
	elif disabled_now:
		disabled_method = event_tag
		if event_tag == "breaker_box":
			is_power_cut = true
		if visual_root != null and event_tag == "weapon_smash":
			visual_root.rotation_degrees.z = 16.0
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
