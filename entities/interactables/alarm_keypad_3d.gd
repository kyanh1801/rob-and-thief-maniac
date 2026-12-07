class_name AlarmKeypad3D
extends StaticBody3D

## House/Villa security alarm keypad ("alarm_keypad.glb").
## Monitors nearby BreakableDoor3D nodes: opening an armed house door starts a 15.0s grace countdown
## with camera_beep ticks. Disarms with [E] via Hacker Lv1+ OR discovered AlarmCodeNote PIN!

signal alarm_countdown_started(grace_sec: float)
signal alarm_disarmed(peer_id: int, method: String)
signal alarm_tripped(world_pos: Vector3)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var pin_code: String = "4826"
@export var house_id: String = "villa_01"
@export var monitor_radius: float = 12.5
@export var grace_duration_sec: float = 15.0
@export var is_armed: bool = true

var is_countdown_active: bool = false
var countdown_remaining: float = 15.0
var is_alarm_tripped: bool = false
var note_discovered: bool = false

var _monitored_doors: Array[Node3D] = []
var _doors_bound: bool = false
var _beep_timer: float = 0.0
var _led_mesh: MeshInstance3D = null

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("alarm_keypad")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	countdown_remaining = grace_duration_sec
	_ensure_nodes_and_visuals()
	_update_led_visual()
	call_deferred("_discover_nearby_doors")


func _physics_process(delta: float) -> void:
	if not _doors_bound:
		_discover_nearby_doors()

	if not is_armed or is_alarm_tripped:
		return

	if not is_countdown_active and ModelLoaderHelper.is_host_authority(self):
		for d: Node3D in _monitored_doors:
			if d != null and is_instance_valid(d):
				if ("is_open" in d and bool(d.get("is_open"))) or ("is_broken" in d and bool(d.get("is_broken"))):
					start_grace_countdown()
					break

	if is_countdown_active and ModelLoaderHelper.is_host_authority(self):
		advance_countdown(delta)


func get_interaction_prompt(player: Node = null) -> String:
	if not is_armed:
		return "Bảng báo động (Đã tắt an toàn)"
	if is_alarm_tripped:
		return "Bảng báo động (ĐANG HÚ BÁO ĐỘNG!)"
	var can_disarm_now: bool = can_player_disarm(player)
	if is_countdown_active:
		if can_disarm_now:
			return "[E] Nhập mã / Hack tắt Báo Động ngay! (Còn %ds)" % ceili(countdown_remaining)
		return "ĐẾM NGƯỢC BÁO ĐỘNG (%ds) — Tìm Giấy mã PIN trên bàn hoặc cần Hacker C1!" % ceili(countdown_remaining)
	if can_disarm_now:
		return "[E] Tắt hệ thống Báo Động nhà"
	return "Bảng Báo Động (Cần mã PIN trên bàn hoặc Skill Hacker Cấp 1)"


func can_player_disarm(player: Node = null, peer_id_override: int = -1) -> bool:
	var pid: int = peer_id_override
	if pid < 0:
		pid = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if ModelLoaderHelper.get_skill_level(self, pid, "hacker_lv") >= 1:
		return true
	if note_discovered:
		return true
	if player != null and is_instance_valid(player):
		if player.has_meta("read_alarm_note") and bool(player.get_meta("read_alarm_note")):
			return true
		if player.has_meta("known_alarm_pins"):
			var pins: Variant = player.get_meta("known_alarm_pins")
			if pins is Dictionary:
				var pd: Dictionary = pins as Dictionary
				if pd.has(house_id) or pd.has(pin_code) or pd.values().has(pin_code):
					return true
			elif pins is Array and ((pins as Array).has(pin_code) or (pins as Array).has(house_id)):
				return true
	if is_inside_tree() and get_tree() != null:
		for note: Node in get_tree().get_nodes_in_group("alarm_code_note"):
			if note != null and is_instance_valid(note):
				var same_house: bool = true
				if "house_id" in note and not str(note.get("house_id")).is_empty():
					same_house = (str(note.get("house_id")) == house_id)
				elif "pin_code" in note and not str(note.get("pin_code")).is_empty():
					same_house = (str(note.get("pin_code")) == pin_code)
				if same_house and (("note_discovered" in note and bool(note.get("note_discovered"))) or ("is_read" in note and bool(note.get("is_read")))):
					return true
	return false


func mark_pin_note_read(player: Node = null) -> void:
	note_discovered = true
	if player != null and is_instance_valid(player):
		var pins: Dictionary = {}
		if player.has_meta("known_alarm_pins") and player.get_meta("known_alarm_pins") is Dictionary:
			pins = (player.get_meta("known_alarm_pins") as Dictionary).duplicate()
		pins[house_id] = pin_code
		player.set_meta("known_alarm_pins", pins)


func interact(player: Node = null) -> bool:
	if not is_armed:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if can_player_disarm(player, peer_id):
		var method: String = "hacker" if ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv") >= 1 else "pin_code"
		return disarm_alarm(peer_id, method)

	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pos_denied", pos, -2.0, 0.04, false)
	if player != null and player.has_method("notify_message"):
		player.call("notify_message", "Chưa biết mã PIN! Hãy đọc Giấy ghi chú trên bàn hoặc dùng Skill Hacker Cấp 1!")
	return false


func try_disarm_with_pin(peer_id: int, entered_pin: String) -> bool:
	if entered_pin.strip_edges() == pin_code:
		return disarm_alarm(peer_id, "pin_code")
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pos_denied", pos, -2.0, 0.04, false)
	return false


func disarm_alarm(peer_id: int = 1, method: String = "pin_code") -> bool:
	if not is_armed:
		return true
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_disarm.rpc_id(1, peer_id, method)
		return true

	is_armed = false
	is_countdown_active = false
	is_alarm_tripped = false
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "pos_beep", pos, -1.5, 0.03, true)
	_update_led_visual()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_alarm_state.rpc(false, false, false, countdown_remaining, peer_id, method)
	alarm_disarmed.emit(peer_id, method)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_disarm(requester_peer_id: int, method: String) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		disarm_alarm(sender if sender > 0 else requester_peer_id, method)


func start_grace_countdown() -> void:
	if not is_armed or is_countdown_active or is_alarm_tripped:
		return
	is_countdown_active = true
	countdown_remaining = grace_duration_sec
	_beep_timer = 0.05
	_update_led_visual()
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "camera_beep", pos, -2.0, 0.03, true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_alarm_state.rpc(is_armed, true, false, countdown_remaining, 0, "countdown")
	alarm_countdown_started.emit(grace_duration_sec)


func advance_countdown(delta: float) -> void:
	if not is_armed or not is_countdown_active or is_alarm_tripped:
		return
	countdown_remaining = maxf(0.0, countdown_remaining - delta)
	_beep_timer -= delta
	if _beep_timer <= 0.0 and countdown_remaining > 0.0:
		_beep_timer = 0.45 if countdown_remaining <= 4.0 else 1.0
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "camera_beep", pos, -2.5, 0.04, false)
	if countdown_remaining <= 0.0:
		trip_alarm()


func trip_alarm() -> void:
	if not is_armed or is_alarm_tripped:
		return
	is_countdown_active = false
	is_alarm_tripped = true
	countdown_remaining = 0.0
	_update_led_visual()
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.emit_world_noise(self, pos, 28.0, "house_alarm", 0)
	ModelLoaderHelper.play_sfx_3d(self, "police_siren", pos, 0.5, 0.04, true)
	ModelLoaderHelper.add_wanted_stars(self, 1, false)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_alarm_state.rpc(true, false, true, 0.0, 0, "tripped")
	alarm_tripped.emit(pos)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_alarm_state(
	armed_now: bool,
	counting_now: bool,
	tripped_now: bool,
	rem_now: float,
	peer_id: int,
	event_tag: String
) -> void:
	is_armed = armed_now
	is_countdown_active = counting_now
	is_alarm_tripped = tripped_now
	countdown_remaining = rem_now
	_update_led_visual()
	if event_tag == "tripped":
		alarm_tripped.emit(global_position if is_inside_tree() else position)
	elif not armed_now:
		alarm_disarmed.emit(peer_id, event_tag)
	elif counting_now:
		alarm_countdown_started.emit(rem_now)


func register_monitored_door(door: Node3D) -> void:
	if door != null and is_instance_valid(door) and not _monitored_doors.has(door):
		_monitored_doors.append(door)
		if door.has_signal("door_toggled"):
			var cb := Callable(self, "_on_monitored_door_toggled")
			if not door.is_connected("door_toggled", cb):
				door.connect("door_toggled", cb)
		if door.has_signal("door_broken"):
			var cb2 := Callable(self, "_on_monitored_door_broken")
			if not door.is_connected("door_broken", cb2):
				door.connect("door_broken", cb2)


func _on_monitored_door_toggled(is_open_now: bool) -> void:
	if is_open_now and is_armed and not is_countdown_active and not is_alarm_tripped:
		if ModelLoaderHelper.is_host_authority(self):
			start_grace_countdown()


func _on_monitored_door_broken(_peer_id: int, _weapon_id: String) -> void:
	if is_armed and not is_countdown_active and not is_alarm_tripped:
		if ModelLoaderHelper.is_host_authority(self):
			start_grace_countdown()


func _discover_nearby_doors() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	_doors_bound = true
	var my_pos: Vector3 = global_position
	for d: Node in get_tree().get_nodes_in_group("breakable_door"):
		if d is Node3D and is_instance_valid(d) and (d as Node3D).is_inside_tree():
			if (d as Node3D).global_position.distance_to(my_pos) <= monitor_radius:
				register_monitored_door(d as Node3D)


func _update_led_visual() -> void:
	if _led_mesh == null:
		return
	var col := Color(0.20, 0.92, 0.45)
	var em := Color(0.12, 0.65, 0.28)
	if is_alarm_tripped:
		col = Color(1.0, 0.16, 0.16)
		em = Color(1.1, 0.10, 0.10)
	elif is_countdown_active:
		col = Color(1.0, 0.72, 0.18)
		em = Color(0.95, 0.55, 0.10)
	elif is_armed:
		col = Color(0.92, 0.22, 0.22)
		em = Color(0.65, 0.12, 0.12)
	_led_mesh.material_override = ModelLoaderHelper.make_flat_material(col, 0.1, 0.3, em)


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.28, 0.36, 0.12)
		collision_shape.shape = box
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/alarm_keypad.glb",
		])
		if inst != null:
			inst.name = "KeypadGLB"
			visual_root.add_child(inst)
		else:
			var case_mesh := MeshInstance3D.new()
			case_mesh.name = "KeypadCase"
			var cm := BoxMesh.new()
			cm.size = Vector3(0.22, 0.30, 0.05)
			case_mesh.mesh = cm
			case_mesh.material_override = ModelLoaderHelper.make_flat_material(Color(0.15, 0.17, 0.21), 0.45, 0.48)
			visual_root.add_child(case_mesh)

	if visual_root.get_node_or_null("StatusLED") == null:
		_led_mesh = MeshInstance3D.new()
		_led_mesh.name = "StatusLED"
		var lm := BoxMesh.new()
		lm.size = Vector3(0.14, 0.022, 0.02)
		_led_mesh.mesh = lm
		_led_mesh.position = Vector3(0.0, 0.11, 0.03)
		visual_root.add_child(_led_mesh)
	else:
		_led_mesh = visual_root.get_node_or_null("StatusLED") as MeshInstance3D
