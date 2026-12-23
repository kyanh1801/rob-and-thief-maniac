class_name SmartAlarmBox3D
extends StaticBody3D

## Season 6 Pkg 4: Smart Alarm 3-Wire Sabotage Box.
## Cutting correct_wire_index (0=Đỏ, 1=Xanh Lam, 2=Vàng) permanently disables linked/villa
## LaserTripwire3D security grids WITHOUT flipping BreakerBox3D (house lights stay ON, so guards
## never walk out to investigate a tripped breaker!).
## Cutting the wrong wire triggers a 24m siren + +1 Wanted Star!

signal alarm_box_disarmed(house_id: String, disabled_laser_count: int, peer_id: int)
signal alarm_box_tripped(house_id: String, wrong_wire_index: int, peer_id: int)
signal safe_wire_revealed(house_id: String, correct_wire_index: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const WIRE_NAMES_VI: Array[String] = ["Đỏ", "Xanh Lam", "Vàng"]
const WIRE_COLORS: Array[Color] = [
	Color(0.95, 0.22, 0.22),
	Color(0.22, 0.58, 0.98),
	Color(0.98, 0.84, 0.20),
]

@export var house_id: String = "villa_1"
@export var correct_wire_index: int = 1
@export var is_wire_revealed: bool = false
@export var linked_laser_paths: Array[NodePath] = []
@export var auto_link_radius_m: float = 24.0

var revealed_by_intel: bool:
	get:
		return is_safe_wire_known()
	set(v):
		is_wire_revealed = v

var is_disarmed: bool = false
var has_tripped_tamper: bool = false

var _visual_root: Node3D = null
var _status_light: OmniLight3D = null
var _wire_meshes: Array[MeshInstance3D] = []


func _ready() -> void:
	add_to_group("smart_alarm_box")
	add_to_group("interactable")
	add_to_group("pingable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	correct_wire_index = clampi(correct_wire_index, 0, 2)
	_ensure_nodes()
	_update_visual_leds()


func get_correct_wire_name_vi() -> String:
	var idx: int = clampi(correct_wire_index, 0, WIRE_NAMES_VI.size() - 1)
	return WIRE_NAMES_VI[idx]


func is_safe_wire_known() -> bool:
	if is_wire_revealed:
		return true
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and not house_id.is_empty():
		if gs.has_method("is_house_intel_revealed") and bool(gs.call("is_house_intel_revealed", house_id)):
			return true
	return false


func reveal_correct_wire(peer_id: int = 1) -> void:
	var changed: bool = not is_wire_revealed
	is_wire_revealed = true
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("reveal_house_intel") and not house_id.is_empty():
		gs.call("reveal_house_intel", house_id, {
			"safe_wire_index": clampi(correct_wire_index, 0, 2),
			"safe_wire_name_vi": get_correct_wire_name_vi(),
			"revealed_by_peer_id": peer_id,
		})
	if changed:
		safe_wire_revealed.emit(house_id, clampi(correct_wire_index, 0, 2))


func get_interaction_prompt(_player: Node = null) -> String:
	if is_disarmed:
		return "Hộp Báo Động Thông Minh (Đã cắt dây vô hiệu hóa Laser — Đèn nhà vẫn sáng)"
	if is_safe_wire_known():
		return "[E] Cắt dây Hộp Báo Động Laser [TÌNH BÁO: Cắt dây %s]" % get_correct_wire_name_vi()
	return "[E] Cắt dây Hộp Báo Động Laser (3 dây — Dùng Drone / Camera Siêu Nhỏ để soi dây chuẩn)"


func interact(player: Node = null) -> bool:
	if is_disarmed:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var is_live: bool = (player != null and "_is_live_input_interaction" in player and bool(player.get("_is_live_input_interaction")))
	if is_live and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_wire_minigame_on_host(mg, peer_id):
			return true

	# Programmatic / headless fallback: if intel revealed or hacker_lv >= 2, cuts the known safe wire!
	var chosen_idx: int = clampi(correct_wire_index, 0, 2) if (
		is_safe_wire_known() or ModelLoaderHelper.get_skill_level(self, peer_id, "hacker_lv") >= 2
	) else 0
	var res: Dictionary = cut_alarm_wire(chosen_idx, peer_id, player)
	return bool(res.get("ok", false))


func _open_wire_minigame_on_host(mg: Node, peer_id: int) -> bool:
	for fn_name: String in ["open_smart_alarm_wire_minigame", "open_wire_cut_minigame", "open_smart_alarm_minigame"]:
		if mg.has_method(fn_name):
			var argc: int = ModelLoaderHelper.get_cached_method_arg_count(mg, fn_name)
			if argc >= 2:
				mg.call(fn_name, self, peer_id)
			elif argc == 1:
				mg.call(fn_name, self)
			else:
				mg.call(fn_name)
			return true
	return false


func complete_wire_cut_from_minigame(wire_idx: int, peer_id: int = 1) -> Dictionary:
	var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, peer_id)
	return cut_alarm_wire(wire_idx, peer_id, ply)


func cut_alarm_wire(wire_idx: int, peer_id: int = 1, player: Node = null) -> Dictionary:
	if is_disarmed:
		return {"ok": false, "already_disarmed": true}

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_cut_wire.rpc_id(1, wire_idx, peer_id)
		return {"ok": wire_idx == clampi(correct_wire_index, 0, 2), "pending_rpc": true}

	var safe_idx: int = clampi(correct_wire_index, 0, 2)
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "wire_snip", pos, -0.5, 0.04, true)

	if wire_idx >= 0 and wire_idx < _wire_meshes.size() and _wire_meshes[wire_idx] != null:
		_wire_meshes[wire_idx].visible = false

	if wire_idx == safe_idx:
		is_disarmed = true
		var disabled_cnt: int = _disable_linked_laser_grids(peer_id)
		_update_visual_leds()
		if player != null and player.has_method("notify_message"):
			player.call(
				"notify_message",
				"Đã cắt chuẩn dây %s — Đã tắt %d Hàng Rào Laser mà không sập điện nhà!" % [get_correct_wire_name_vi(), disabled_cnt]
			)
		if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
			_rpc_sync_alarm_box_state.rpc(true, has_tripped_tamper, wire_idx, peer_id)
		alarm_box_disarmed.emit(house_id, disabled_cnt, peer_id)
		return {
			"ok": true,
			"disarmed": true,
			"disabled_lasers": disabled_cnt,
			"chosen_wire": wire_idx,
		}

	# Wrong wire snipped -> 24m tamper siren + +1 Wanted Star!
	has_tripped_tamper = true
	_update_visual_leds()
	ModelLoaderHelper.play_sfx_3d(self, "security_alarm", pos, 0.5, 0.04, true)
	ModelLoaderHelper.emit_world_noise(self, pos, 24.0, "smart_alarm_tamper", peer_id)
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("add_wanted_stars"):
		gs.call("add_wanted_stars", 1, "smart_alarm_tamper")

	if player != null and player.has_method("notify_message"):
		player.call("notify_message", "CẮT NHẦM DÂY BÁO ĐỘNG! Còi hú vang dội (+1 Sao Truy Nã)!")

	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_alarm_box_state.rpc(false, true, wire_idx, peer_id)
	alarm_box_tripped.emit(house_id, wire_idx, peer_id)
	return {
		"ok": false,
		"disarmed": false,
		"tripped_alarm": true,
		"chosen_wire": wire_idx,
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_cut_wire(wire_idx: int, requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var pid: int = sender if sender > 0 else requester_peer_id
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, pid)
		cut_alarm_wire(wire_idx, pid, ply)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_alarm_box_state(disarmed_now: bool, tripped_now: bool, cut_idx: int, peer_id: int) -> void:
	is_disarmed = disarmed_now
	has_tripped_tamper = tripped_now
	if cut_idx >= 0 and cut_idx < _wire_meshes.size() and _wire_meshes[cut_idx] != null:
		_wire_meshes[cut_idx].visible = false
	if disarmed_now:
		_disable_linked_laser_grids(peer_id)
	_update_visual_leds()


func _disable_linked_laser_grids(peer_id: int) -> int:
	var targets: Array[Node] = []
	for lp: NodePath in linked_laser_paths:
		if lp.is_empty():
			continue
		var ln: Node = get_node_or_null(lp)
		if ln != null and is_instance_valid(ln) and not targets.has(ln):
			targets.append(ln)

	if is_inside_tree() and get_tree() != null:
		var my_pos: Vector3 = global_position
		for l_node: Node in get_tree().get_nodes_in_group("laser_tripwire"):
			if l_node == null or not is_instance_valid(l_node) or targets.has(l_node):
				continue
			var same_house: bool = (
				not house_id.is_empty()
				and (
					("house_id" in l_node and str(l_node.get("house_id")) == house_id)
					or (l_node.has_meta("house_id") and str(l_node.get_meta("house_id")) == house_id)
				)
			)
			var in_radius: bool = (
				linked_laser_paths.is_empty()
				and l_node is Node3D
				and (l_node as Node3D).is_inside_tree()
				and my_pos.distance_to((l_node as Node3D).global_position) <= auto_link_radius_m
			)
			if same_house or in_radius:
				targets.append(l_node)

	var count_disabled: int = 0
	for t: Node in targets:
		# Explicitly disables LaserTripwire3D ONLY — NEVER touches BreakerBox3D.lights_on!
		if t.has_method("disable_tripwire"):
			if bool(t.call("disable_tripwire", peer_id, "smart_alarm_wire")):
				count_disabled += 1
			elif "is_disabled" in t and bool(t.get("is_disabled")):
				count_disabled += 1
		elif "is_disabled" in t:
			t.set("is_disabled", true)
			count_disabled += 1
	return count_disabled


func _update_visual_leds() -> void:
	if _status_light == null or not is_instance_valid(_status_light):
		return
	if is_disarmed:
		_status_light.light_color = Color(0.22, 0.94, 0.56)
		_status_light.light_energy = 0.28
	elif has_tripped_tamper:
		_status_light.light_color = Color(1.0, 0.18, 0.18)
		_status_light.light_energy = 0.75
	else:
		_status_light.light_color = Color(0.98, 0.62, 0.16)
		_status_light.light_energy = 0.36


func _ensure_nodes() -> void:
	var cs: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		add_child(cs)
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.44, 0.56, 0.22)
	cs.shape = bshape

	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _visual_root.get_child_count() == 0:
		var box_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.16, 0.19, 0.24), 0.62, 0.38)
		var back_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.08, 0.10, 0.13), 0.35, 0.62)

		var housing := MeshInstance3D.new()
		housing.name = "AlarmHousing"
		var hbm := BoxMesh.new()
		hbm.size = Vector3(0.38, 0.48, 0.14)
		housing.mesh = hbm
		housing.material_override = box_mat
		_visual_root.add_child(housing)

		var recess := MeshInstance3D.new()
		recess.name = "WireBayRecess"
		var rbm := BoxMesh.new()
		rbm.size = Vector3(0.30, 0.32, 0.03)
		recess.mesh = rbm
		recess.position = Vector3(0.0, -0.02, 0.065)
		recess.material_override = back_mat
		_visual_root.add_child(recess)

		_wire_meshes.clear()
		for i: int in range(3):
			var w_mesh := MeshInstance3D.new()
			w_mesh.name = "AlarmWire_%d" % i
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.014
			cyl.bottom_radius = 0.014
			cyl.height = 0.26
			cyl.radial_segments = 8
			w_mesh.mesh = cyl
			w_mesh.position = Vector3(-0.08 + float(i) * 0.08, -0.02, 0.082)
			var wcol: Color = WIRE_COLORS[i]
			w_mesh.material_override = ModelLoaderHelper.make_flat_material(wcol, 0.20, 0.36, wcol * 0.35)
			_visual_root.add_child(w_mesh)
			_wire_meshes.append(w_mesh)

		# Frame-0 distance_fade_enabled OmniLight3D before add_child!
		_status_light = OmniLight3D.new()
		_status_light.name = "SmartAlarmStatusLight"
		_status_light.position = Vector3(0.0, 0.20, 0.16)
		_status_light.light_color = Color(0.98, 0.62, 0.16)
		_status_light.light_energy = 0.36
		_status_light.light_specular = 0.10
		_status_light.omni_range = 2.4
		_status_light.shadow_enabled = false
		_status_light.distance_fade_enabled = true
		_status_light.distance_fade_begin = 20.0
		_status_light.distance_fade_length = 6.0
		_visual_root.add_child(_status_light)
