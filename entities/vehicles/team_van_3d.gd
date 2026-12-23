class_name TeamVan3D
extends StaticBody3D

## Hero Walk-In Mobile Heist Command Van (~3.40m W x 7.40m L x 3.45m H + 17.88 deg rear ramp).
## Features a 100% solid 6-sided Jolt hull (FloorCollision, RearRampCollision, RoofCollision,
## LeftWallCollision, RightWallCollision, CabBulkheadCollision, RearHeaderCollision, CabCollision),
## built-in interactive VanCommandDesk ([E] Field Shop, 8-Skill Tree & Van Upgrades),
## interior SupplyTray with authoritative ENet Co-op RPC delivery, opposite-wall VanLootRack,
## flush non-billboard CargoTallyBoard, warm industrial LED ceiling light rails, and EarlyRetreatButton.

signal early_retreat_pressed(peer_id: int)
signal team_wipe_cargo_processed(deleted_stolen_count: int, preserved_count: int)
signal command_desk_opened(peer_id: int, tab_index: int)
signal supply_tray_item_delivered(item_id: String, spawned_item: WorldItem3D, buyer_peer_id: int)
signal van_overwatch_drone_launched(drone: Node3D, peer_id: int)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_CARRYABLE_HEAVY: int = 1 << 4
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6
const LAYER_ZONE_TRIGGER: int = 1 << 7

const RAMP_SLOPE_RAD: float = 0.312042
const DEFAULT_TRUNK_UNLOAD_RADIUS: float = 6.5

@export var cargo_extents: Vector3 = Vector3(3.08, 2.46, 5.10)
@export var is_in_hideout: bool = false

var _tracked_cargo_items: Array[WorldItem3D] = []
var _van_cargo_spawn_seq: int = 0
var _van_supply_spawn_seq: int = 0
var _susp_heave: float = 0.0
var _susp_heave_vel: float = 0.0
var _susp_pitch: float = 0.0
var _susp_pitch_vel: float = 0.0
var _susp_roll: float = 0.0
var _susp_roll_vel: float = 0.0
var _idle_phase: float = 0.0
var _tally_refresh_accum: float = 0.0
var _cargo_rescan_accum: float = 0.0
var _supply_pulse_timer: float = 0.0
var _cargo_dirty: bool = true
var _cached_tally_summary: Dictionary = {
	"stolen_count": 0,
	"stolen_value": 0,
	"gear_count": 0,
	"total_count": 0,
}
var _last_header_txt: String = ""
var _last_body_txt: String = ""
var _last_desk_txt: String = ""

var _tally_header_label: Label3D = null
var _tally_body_label: Label3D = null
var _desk_telemetry_label: Label3D = null
var _roof_radar_spinner: Node3D = null
var _armored_shelf_strip_a: MeshInstance3D = null
var _armored_shelf_strip_b: MeshInstance3D = null
var _armored_lockbox_node: Node3D = null
var _rear_flood_root: Node3D = null
var _supply_tray_light: OmniLight3D = null
var _fallback_terminal_ui: CanvasLayer = null

@onready var cargo_area: Area3D = get_node_or_null("CargoArea") as Area3D
@onready var retreat_button_body: StaticBody3D = get_node_or_null("EarlyRetreatButton") as StaticBody3D
@onready var command_desk_body: StaticBody3D = get_node_or_null("VanCommandDesk") as StaticBody3D
@onready var supply_tray_marker: Marker3D = get_node_or_null("SupplyTray") as Marker3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


class VanCommandDeskBody3D:
	extends StaticBody3D

	var van_owner: TeamVan3D = null

	func _ready() -> void:
		add_to_group("interactable")
		add_to_group("van_command_desk")
		collision_layer = LAYER_DOOR_BREAKABLE
		collision_mask = LAYER_WORLD_WALL
		set_meta("surface_type", "metal")
		set_meta("footstep_surface", "metal")

	func get_interaction_prompt(_player: Node = null) -> String:
		if van_owner != null and van_owner.is_in_hideout:
			return "[E] Mở Bàn Chỉ Huy Xe Tải (Mua Sắm Tiếp Tế, Kỹ Năng & Nâng Cấp Xe)  |  [F] Nâng Cấp Xe Tải"
		return "[E] Bàn Chỉ Huy Dã Chiến (Mua Trang Bị Tiếp Tế, Kỹ Năng & Nâng Cấp Xe)  |  [F] Nâng Cấp Xe Tải"

	func interact(player: Node = null) -> bool:
		if van_owner != null and is_instance_valid(van_owner):
			return van_owner.open_command_desk(player, 0)
		return false

	func use_utility(player: Node = null) -> bool:
		if van_owner != null and is_instance_valid(van_owner):
			return van_owner.open_command_desk(player, 4)
		return false


class VanDroneDockBody3D:
	extends StaticBody3D

	var van_owner: TeamVan3D = null

	func _ready() -> void:
		add_to_group("interactable")
		add_to_group("van_drone_dock")
		collision_layer = LAYER_DOOR_BREAKABLE
		collision_mask = LAYER_WORLD_WALL

	func get_interaction_prompt(_player: Node = null) -> String:
		if van_owner != null and van_owner.is_in_hideout:
			return "Bệ Phóng Drone Trinh Sát Xe Tải (Chỉ kích hoạt khi vào Bản đồ Phi vụ)"
		return "[E] Phóng Drone Trinh Sát Trên Nóc Xe Tải (Overwatch 58m — Quét Lịch Trình & Dây Báo Động)"

	func interact(player: Node = null) -> bool:
		if van_owner != null and is_instance_valid(van_owner):
			return van_owner.launch_van_overwatch_drone(player) != null
		return false


class EarlyRetreatConsoleBody3D:
	extends StaticBody3D

	var van_owner: TeamVan3D = null

	func _ready() -> void:
		add_to_group("interactable")
		add_to_group("early_retreat_button")
		collision_layer = LAYER_DOOR_BREAKABLE
		collision_mask = LAYER_WORLD_WALL

	func get_interaction_prompt(player: Node = null) -> String:
		if van_owner != null and is_instance_valid(van_owner):
			return van_owner.get_retreat_console_prompt(player)
		return "[E] Bảng Rút Lui: Khởi hành về Căn cứ ngay lập tức!"

	func interact(player: Node = null) -> bool:
		if van_owner != null and is_instance_valid(van_owner):
			return van_owner.press_early_retreat(player)
		return false

	func use_utility(player: Node = null) -> bool:
		if van_owner != null and is_instance_valid(van_owner):
			return van_owner.use_utility(player)
		return false


func _ready() -> void:
	add_to_group("team_van")
	add_to_group("nav_wall_obstacle")
	add_to_group("metal_surface")
	set_meta("surface_type", "metal")
	set_meta("footstep_surface", "metal")
	collision_layer = LAYER_VEHICLE_BODY
	collision_mask = LAYER_WORLD_WALL | LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT
	_ensure_nodes()
	if cargo_area != null:
		if not cargo_area.body_entered.is_connected(_on_cargo_body_entered):
			cargo_area.body_entered.connect(_on_cargo_body_entered)
		if not cargo_area.body_exited.is_connected(_on_cargo_body_exited):
			cargo_area.body_exited.connect(_on_cargo_body_exited)
	_connect_session_signals()
	_refresh_van_upgrade_visuals()
	refresh_cargo_tally_board()


func _exit_tree() -> void:
	if _fallback_terminal_ui != null and is_instance_valid(_fallback_terminal_ui):
		_fallback_terminal_ui.queue_free()
		_fallback_terminal_ui = null


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return

	if visual_root != null:
		var susp_settled: bool = (
			absf(_susp_heave) < 0.00015
			and absf(_susp_heave_vel) < 0.0004
			and absf(_susp_pitch) < 0.00015
			and absf(_susp_pitch_vel) < 0.0004
			and absf(_susp_roll) < 0.00015
			and absf(_susp_roll_vel) < 0.0004
		)
		if susp_settled:
			_susp_heave = 0.0
			_susp_heave_vel = 0.0
			_susp_pitch = 0.0
			_susp_pitch_vel = 0.0
			_susp_roll = 0.0
			_susp_roll_vel = 0.0
		else:
			_susp_heave_vel += ((-_susp_heave) * 96.0 - _susp_heave_vel * 13.5) * dt
			_susp_heave = clampf(_susp_heave + _susp_heave_vel * dt, -0.07, 0.04)

			_susp_pitch_vel += ((-_susp_pitch) * 88.0 - _susp_pitch_vel * 12.8) * dt
			_susp_pitch = clampf(_susp_pitch + _susp_pitch_vel * dt, -deg_to_rad(2.5), deg_to_rad(3.0))

			_susp_roll_vel += ((-_susp_roll) * 88.0 - _susp_roll_vel * 12.8) * dt
			_susp_roll = clampf(_susp_roll + _susp_roll_vel * dt, -deg_to_rad(2.5), deg_to_rad(2.5))

		if not is_in_hideout or not susp_settled:
			var idle_y: float = 0.0
			var idle_roll: float = 0.0
			if not is_in_hideout:
				_idle_phase = fmod(_idle_phase + dt * 32.0, TAU)
				idle_y = sin(_idle_phase) * 0.0014
				idle_roll = cos(_idle_phase * 0.5) * deg_to_rad(0.06)
			visual_root.position.y = _susp_heave + idle_y
			visual_root.rotation = Vector3(_susp_pitch, 0.0, _susp_roll + idle_roll)

	if _roof_radar_spinner != null and _roof_radar_spinner.visible:
		_roof_radar_spinner.rotation.y = fmod(_roof_radar_spinner.rotation.y + dt * 1.85, TAU)

	if _supply_pulse_timer > 0.0:
		_supply_pulse_timer = maxf(0.0, _supply_pulse_timer - dt)
		if _supply_tray_light != null:
			_supply_tray_light.light_energy = 0.26 + 0.65 * (_supply_pulse_timer / 1.1)

	_tally_refresh_accum += dt
	_cargo_rescan_accum += dt
	if _tally_refresh_accum >= 0.40:
		_tally_refresh_accum = 0.0
		var need_cargo_scan: bool = _cargo_dirty or _cargo_rescan_accum >= 1.20
		if need_cargo_scan:
			_cargo_rescan_accum = 0.0
		_refresh_cargo_tally_board_internal(need_cargo_scan)


func trigger_cargo_load_jolt(item_mass: float = 12.0, lateral_x: float = 0.0) -> void:
	var weight_t: float = clampf(item_mass / 36.0, 0.08, 1.35)
	_susp_heave_vel -= 0.14 + 0.36 * weight_t
	_susp_pitch_vel += 0.16 + 0.42 * weight_t
	_susp_roll_vel -= clampf(lateral_x, -1.0, 1.0) * 0.22 * weight_t


func get_suspension_state() -> Dictionary:
	return {
		"pitch_rad": _susp_pitch,
		"roll_rad": _susp_roll,
		"heave_m": _susp_heave,
	}


func get_effective_trunk_unload_radius() -> float:
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_van_trunk_unload_radius"):
		return maxf(DEFAULT_TRUNK_UNLOAD_RADIUS, float(gs.call("get_van_trunk_unload_radius")))
	return DEFAULT_TRUNK_UNLOAD_RADIUS


func get_supply_tray_node() -> Marker3D:
	if supply_tray_marker != null and is_instance_valid(supply_tray_marker):
		return supply_tray_marker
	supply_tray_marker = get_node_or_null("SupplyTray") as Marker3D
	return supply_tray_marker


func get_supply_tray_world_pos() -> Vector3:
	var marker: Marker3D = get_supply_tray_node()
	if marker != null and marker.is_inside_tree():
		return marker.global_position
	if is_inside_tree():
		return to_global(Vector3(-1.12, 1.38, 0.43))
	return position + Vector3(-1.12, 1.38, 0.43)


func get_command_desk_node() -> StaticBody3D:
	return command_desk_body


func open_command_desk(player: Node = null, tab_idx: int = 0) -> bool:
	if player != null and "state" in player and int(player.get("state")) == 4:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var term_ui: Node = _resolve_or_create_terminals_ui()
	if term_ui == null:
		return false

	ModelLoaderHelper.play_sfx_3d(self, "van_terminal_boot", get_supply_tray_world_pos(), -2.0, 0.04, false)
	if term_ui.has_method("open_van_command_terminal"):
		term_ui.call("open_van_command_terminal", self, tab_idx, get_supply_tray_node())
	elif term_ui.has_method("open_terminal"):
		if "delivery_spawn_node" in term_ui:
			term_ui.set("delivery_spawn_node", get_supply_tray_node())
		if "spawn_to_van_tray" in term_ui:
			term_ui.set("spawn_to_van_tray", true)
		term_ui.call("open_terminal", clampi(tab_idx, 0, 3))
	else:
		return false

	command_desk_opened.emit(peer_id, tab_idx)
	return true


func _resolve_or_create_terminals_ui() -> Node:
	if not is_inside_tree() or get_tree() == null:
		return null
	var existing: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if existing != null and is_instance_valid(existing):
		return existing
	if _fallback_terminal_ui != null and is_instance_valid(_fallback_terminal_ui):
		return _fallback_terminal_ui
	var path: String = "res://ui/terminals/hideout_terminals_ui.tscn"
	if not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return null
	var inst: CanvasLayer = ps.instantiate() as CanvasLayer
	if inst == null:
		return null
	var host_parent: Node = get_parent() if get_parent() != null else get_tree().root
	host_parent.add_child(inst)
	_fallback_terminal_ui = inst
	return inst


func request_supply_tray_delivery(item_id: String, buyer_peer_id: int = 1) -> bool:
	if item_id.strip_edges().is_empty():
		return false
	if ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree():
		if ModelLoaderHelper.is_host_authority(self):
			_host_execute_van_supply_drop(item_id, buyer_peer_id, true)
		else:
			_rpc_request_van_supply_drop.rpc_id(1, item_id, buyer_peer_id)
		return true
	_host_execute_van_supply_drop(item_id, buyer_peer_id, false)
	return true


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_van_supply_drop(item_id: String, buyer_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var sender: int = multiplayer.get_remote_sender_id() if (is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()) else buyer_peer_id
	var resolved_buyer: int = sender if sender > 0 else buyer_peer_id
	_host_execute_van_supply_drop(item_id, resolved_buyer, true)


func _host_execute_van_supply_drop(item_id: String, buyer_peer_id: int, broadcast_rpc: bool) -> void:
	_van_supply_spawn_seq += 1
	var det_name: String = "VanSupplyItem_%d_%d" % [buyer_peer_id, _van_supply_spawn_seq]
	# Wave Q3 (#336 #6): Clean flat 2x3 horizontal grid across right tabletop/SupplyDropTray (0 Jenga stacking!)
	var slot_idx: int = (_van_supply_spawn_seq - 1) % 6
	var col_idx: int = slot_idx % 2
	var row_idx: int = slot_idx / 2
	var stack_tier: int = ((_van_supply_spawn_seq - 1) / 6) % 2
	var local_offset: Vector3 = Vector3(
		-1.23 + float(col_idx) * 0.20,
		1.46 + float(stack_tier) * 0.16,
		0.19 + float(row_idx) * 0.22
	)
	if broadcast_rpc and ModelLoaderHelper.is_online_multiplayer(self) and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_van_supply_item.rpc(det_name, item_id, local_offset, buyer_peer_id)
	else:
		_spawn_van_supply_item_local(det_name, item_id, local_offset, buyer_peer_id)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_van_supply_item(det_name: String, item_id: String, local_offset: Vector3, buyer_peer_id: int) -> void:
	_spawn_van_supply_item_local(det_name, item_id, local_offset, buyer_peer_id)


func _spawn_van_supply_item_local(det_name: String, item_id: String, local_offset: Vector3, buyer_peer_id: int) -> WorldItem3D:
	var parent_target: Node = get_parent() if get_parent() != null else self
	if parent_target == null:
		return null
	var existing: Node = parent_target.get_node_or_null(det_name)
	if existing is WorldItem3D:
		return existing as WorldItem3D

	var item_scene: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_scene == null:
		return null
	var wi: WorldItem3D = item_scene.instantiate() as WorldItem3D
	if wi == null:
		return null

	wi.name = det_name
	wi.set_multiplayer_authority(1)
	if wi.has_method("setup_from_item_id"):
		wi.call("setup_from_item_id", item_id, true, 0)
	elif wi.has_method("setup_from_id"):
		wi.call("setup_from_id", item_id, true)
	wi.is_stolen_loot = false
	wi.brought_before_heist = true

	parent_target.add_child(wi, true)
	var world_pos: Vector3 = to_global(local_offset) if is_inside_tree() else (position + local_offset)
	wi.global_position = world_pos
	wi.linear_velocity = Vector3.ZERO
	wi.angular_velocity = Vector3.ZERO
	register_cargo_item(wi)
	trigger_cargo_load_jolt(wi.mass, local_offset.x)
	_supply_pulse_timer = 1.1
	ModelLoaderHelper.play_sfx_3d(self, "supply_drop_chime", world_pos, -1.5, 0.04, false)
	refresh_cargo_tally_board()
	supply_tray_item_delivered.emit(item_id, wi, buyer_peer_id)
	return wi


func apply_van_upgrade(_upgrade_id: String, _new_level: int) -> void:
	_refresh_van_upgrade_visuals()
	refresh_cargo_tally_board()


func _get_cargo_utility_prompt_suffix(player: Node = null) -> String:
	var radius: float = get_effective_trunk_unload_radius()
	if player != null and player.has_method("get_duffle_count") and int(player.call("get_duffle_count")) > 0:
		return "[F] Xả Túi Duffle (%d món)" % int(player.call("get_duffle_count"))
	if _has_nearby_loaded_car_trunk(radius):
		return "[F] Chuyển đồ cốp xe hơi sang Xe Tải"
	return ""


func get_retreat_console_prompt(player: Node = null) -> String:
	var util_txt: String = _get_cargo_utility_prompt_suffix(player)
	var extra_f: String = ("  |  " + util_txt) if not util_txt.is_empty() else ""
	if is_in_hideout:
		return "Bảng Điều Khiển Xe Tải Chỉ Huy (Chọn Bản đồ trên Bàn Chỉ Huy để xuất phát)" + extra_f
	return "[E] Bảng Rút Lui: Khởi hành về Căn cứ ngay lập tức!" + extra_f


func get_interaction_prompt(player: Node = null) -> String:
	# Wave Q3 (#336 #1): Aiming at the van floor/walls/tabletop NEVER prompts [E] Early Retreat!
	return _get_cargo_utility_prompt_suffix(player)


func interact(_player: Node = null) -> bool:
	# Wave Q3 (#336 #1): ONLY EarlyRetreatButton triggers Early Retreat — missing a pickup on the van floor/desk NEVER aborts the heist!
	return false


func use_utility(player: Node = null) -> bool:
	var did_any: bool = false
	var radius: float = get_effective_trunk_unload_radius()
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if player != null and player.has_method("get_duffle_count") and int(player.call("get_duffle_count")) > 0:
		if player.has_method("dump_duffle_items"):
			var dumped: Array = player.call("dump_duffle_items", self) as Array
			if not dumped.is_empty():
				did_any = true
	var unloaded_cnt: int = unload_nearby_car_trunks(radius, peer_id)
	if unloaded_cnt > 0:
		did_any = true
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Đã chuyển %d món đồ từ cốp xe hơi sang khoang Xe Tải Chỉ Huy!" % unloaded_cnt)
	if did_any:
		refresh_cargo_tally_board()
	return did_any


func press_early_retreat_button(player: Node = null) -> bool:
	return press_early_retreat(player)


func launch_van_overwatch_drone(player: Node) -> Node3D:
	if player == null or not is_instance_valid(player):
		return null
	if is_in_hideout:
		if player.has_method("notify_message"):
			player.call("notify_message", "Bệ Phóng Drone Trên Nóc Xe Tải chỉ cất cánh khi đang trong phi vụ đêm!")
		return null
	if not player.has_method("launch_recon_drone"):
		return null
	var roof_launch_pos: Vector3 = to_global(Vector3(0.0, 3.88, -0.45)) if is_inside_tree() else (position + Vector3(0.0, 3.88, -0.45))
	var launch_yaw: float = (global_rotation.y + PI) if is_inside_tree() else (rotation.y + PI)
	var drone_v: Variant = player.call("launch_recon_drone", true, roof_launch_pos, launch_yaw)
	if drone_v is Node3D and is_instance_valid(drone_v):
		var pid: int = int(player.get("peer_id")) if ("peer_id" in player) else 1
		van_overwatch_drone_launched.emit(drone_v as Node3D, pid)
		return drone_v as Node3D
	return null


func trigger_early_retreat() -> bool:
	return press_early_retreat(null)


func interact_retreat_button(player: Node = null) -> bool:
	return press_early_retreat(player)


func press_early_retreat(player: Node = null) -> bool:
	if is_in_hideout:
		return false
	if player != null and "state" in player:
		if int(player.get("state")) == 4:
			return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_early_retreat.rpc_id(1, peer_id)
		return true

	# Auto-transfer any nearby StealableCar3D trunk loot into the getaway van before retreating!
	unload_nearby_car_trunks(get_effective_trunk_unload_radius(), peer_id)

	ModelLoaderHelper.play_sfx_3d(self, "ui_click", global_position, 0.0, 0.04, true)
	ModelLoaderHelper.play_sfx_3d(self, "car_engine", global_position, -1.5, 0.05, true)
	early_retreat_pressed.emit(peer_id)
	ModelLoaderHelper.trigger_early_retreat(self)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_early_retreat(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		var ply: Node3D = ModelLoaderHelper.find_player_by_peer_id(self, sender if sender > 0 else requester_peer_id)
		press_early_retreat(ply)


func register_cargo_item(item: WorldItem3D) -> void:
	if item != null and not _tracked_cargo_items.has(item):
		_tracked_cargo_items.append(item)
		_apply_armored_shelf_condition_restore(item)
		refresh_cargo_tally_board()


func _apply_armored_shelf_condition_restore(item: WorldItem3D) -> void:
	if item == null or not is_instance_valid(item):
		return
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs == null or not gs.has_method("get_van_cargo_condition_restore_pct"):
		return
	var restore_pct: float = float(gs.call("get_van_cargo_condition_restore_pct"))
	if restore_pct <= 0.01:
		return
	if item.has_meta("van_shelf_restored") and bool(item.get_meta("van_shelf_restored")):
		return
	if item.condition_pct < 99.9:
		item.condition_pct = clampf(item.condition_pct + restore_pct, 25.0, 100.0)
	item.set_meta("van_shelf_restored", true)


func mark_current_cargo_as_pre_heist() -> int:
	var items: Array[WorldItem3D] = get_cargo_items()
	var count: int = 0
	for item: WorldItem3D in items:
		if item != null and is_instance_valid(item):
			item.brought_before_heist = true
			count += 1
	refresh_cargo_tally_board()
	return count


func get_cargo_items() -> Array[WorldItem3D]:
	var found: Array[WorldItem3D] = []

	for t_item: WorldItem3D in _tracked_cargo_items:
		if t_item != null and is_instance_valid(t_item) and not t_item.is_sold_or_consumed:
			if not found.has(t_item):
				found.append(t_item)

	if cargo_area != null and cargo_area.monitoring:
		for body: Node3D in cargo_area.get_overlapping_bodies():
			if body is WorldItem3D:
				var wi: WorldItem3D = body as WorldItem3D
				if not wi.is_sold_or_consumed and not found.has(wi):
					found.append(wi)

	if is_inside_tree() and get_tree() != null:
		for node: Node in get_tree().get_nodes_in_group("world_item"):
			if node is WorldItem3D:
				var wi2: WorldItem3D = node as WorldItem3D
				if not wi2.is_sold_or_consumed and not found.has(wi2) and _is_point_inside_cargo(wi2.global_position):
					found.append(wi2)

	return found


func get_cargo_tally_summary() -> Dictionary:
	var stolen_count: int = 0
	var stolen_value: int = 0
	var gear_count: int = 0
	var reg: Node = ModelLoaderHelper.get_autoload(self, "GameRegistry")

	for item: WorldItem3D in get_cargo_items():
		if item == null or not is_instance_valid(item) or item.is_sold_or_consumed:
			continue
		if item.has_method("has_duffle_payload") and bool(item.call("has_duffle_payload")):
			var payload: Array = item.call("get_duffle_payload") as Array
			for p_var: Variant in payload:
				if p_var is Dictionary:
					var pd: Dictionary = p_var as Dictionary
					var pid: String = String(pd.get("item_id", ""))
					var p_cond: float = clampf(float(pd.get("condition_pct", 100.0)), 25.0, 100.0)
					var p_boost: bool = bool(pd.get("is_decoded_boosted", false))
					stolen_count += 1
					if reg != null and reg.has_method("compute_effective_loot_value"):
						stolen_value += int(reg.call("compute_effective_loot_value", pid, p_cond, p_boost))
					else:
						stolen_value += 100
			gear_count += 1
			continue

		if item.is_stolen_loot:
			stolen_count += 1
			if item.has_method("get_effective_value"):
				stolen_value += int(item.call("get_effective_value"))
			elif reg != null and reg.has_method("compute_effective_loot_value"):
				stolen_value += int(reg.call("compute_effective_loot_value", item.item_id, item.condition_pct, item.is_decoded_boosted))
			else:
				stolen_value += maxi(item.loot_value, 0)
		else:
			gear_count += 1

	return {
		"stolen_count": stolen_count,
		"stolen_value": stolen_value,
		"gear_count": gear_count,
		"total_count": stolen_count + gear_count,
	}


func refresh_cargo_tally_board() -> void:
	_cargo_dirty = true
	_refresh_cargo_tally_board_internal(true)


func _refresh_cargo_tally_board_internal(rescan_cargo: bool) -> void:
	if _tally_body_label == null and _desk_telemetry_label == null:
		return
	if rescan_cargo or _cargo_dirty:
		_cached_tally_summary = get_cargo_tally_summary()
		_cargo_dirty = false
	var summary: Dictionary = _cached_tally_summary
	var stolen_cnt: int = int(summary.get("stolen_count", 0))
	var stolen_val: int = int(summary.get("stolen_value", 0))
	var gear_cnt: int = int(summary.get("gear_count", 0))

	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	var q_prog: int = 0
	var q_targ: int = 650
	var upg_tot: int = 0
	var stars: int = 0
	var clock_txt: String = "CAN CU"
	var contract_txt: String = "TU DO"
	if gs != null:
		if "current_quota_progress" in gs:
			q_prog = int(gs.get("current_quota_progress"))
		if "current_quota_target" in gs:
			q_targ = int(gs.get("current_quota_target"))
		if gs.has_method("get_total_van_upgrade_levels"):
			upg_tot = int(gs.call("get_total_van_upgrade_levels"))
		if "wanted_stars" in gs:
			stars = int(gs.get("wanted_stars"))
		if not is_in_hideout and gs.has_method("get_formatted_clock"):
			clock_txt = String(gs.call("get_formatted_clock"))
		if "active_bounty_contract_id" in gs:
			var cid: String = String(gs.get("active_bounty_contract_id")).strip_edges()
			if not cid.is_empty():
				if gs.has_method("get_bounty_contract_def"):
					var cdef: Dictionary = gs.call("get_bounty_contract_def", cid) as Dictionary
					contract_txt = String(cdef.get("short_title_vi", cid)).to_upper()
				else:
					contract_txt = "DA KY"

	var wanted_txt: String = ("%d SAO" % stars) if stars > 0 else "0 SAO"
	if _tally_header_label != null:
		var new_header: String = "XE TAI CHI HUY  |  %s  |  TRUY NA: %s" % [clock_txt, wanted_txt]
		if new_header != _last_header_txt:
			_last_header_txt = new_header
			_tally_header_label.text = new_header
	if _tally_body_label != null:
		var new_body: String = (
			"CHIEN LOI PHAM: %d MON ($%d)  |  TIEP TE: %d MON\nHOP DONG: %s  |  QUOTA: $%d/$%d  |  XE: %d/6"
			% [stolen_cnt, stolen_val, gear_cnt, contract_txt, q_prog, q_targ, upg_tot]
		)
		if new_body != _last_body_txt:
			_last_body_txt = new_body
			_tally_body_label.text = new_body
	if _desk_telemetry_label != null:
		var new_desk: String = (
			"OPS [%s]\nHANG: %d ($%d)\nQUOTA: $%d/$%d"
			% [clock_txt, stolen_cnt, stolen_val, q_prog, q_targ]
		)
		if new_desk != _last_desk_txt:
			_last_desk_txt = new_desk
			_desk_telemetry_label.text = new_desk


func on_team_wipe() -> Dictionary:
	var cargo_items: Array[WorldItem3D] = get_cargo_items()
	var deleted_stolen_count: int = 0
	var preserved_count: int = 0

	var protected_slots: int = 0
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_van_wipe_protected_slots"):
		protected_slots = maxi(0, int(gs.call("get_van_wipe_protected_slots")))

	var best_protected_item: WorldItem3D = null
	var best_protected_val: int = -1
	if protected_slots > 0:
		for candidate: WorldItem3D in cargo_items:
			if candidate == null or not is_instance_valid(candidate) or candidate.is_sold_or_consumed:
				continue
			if candidate.is_stolen_loot and not candidate.brought_before_heist:
				var cval: int = candidate.get_effective_value() if candidate.has_method("get_effective_value") else candidate.loot_value
				if cval > best_protected_val:
					best_protected_val = cval
					best_protected_item = candidate

	for item: WorldItem3D in cargo_items:
		if item == null or not is_instance_valid(item) or item.is_sold_or_consumed:
			continue

		if item.is_stolen_loot and not item.brought_before_heist and item != best_protected_item:
			_tracked_cargo_items.erase(item)
			item.consume_and_despawn_authoritative(1, false)
			deleted_stolen_count += 1
		else:
			preserved_count += 1

	refresh_cargo_tally_board()
	team_wipe_cargo_processed.emit(deleted_stolen_count, preserved_count)
	return {
		"deleted_stolen_count": deleted_stolen_count,
		"preserved_count": preserved_count,
	}


func export_cargo_manifest(mark_brought_before_heist: bool = false) -> Array[Dictionary]:
	var manifest: Array[Dictionary] = []
	for item: WorldItem3D in get_cargo_items():
		if item == null or not is_instance_valid(item) or item.is_sold_or_consumed:
			continue
		if mark_brought_before_heist:
			item.brought_before_heist = true
		manifest.append(item.to_slot_dict())
	return manifest


func spawn_cargo_from_manifest(manifest: Array, sync_to_clients: bool = false) -> Array[WorldItem3D]:
	var spawned: Array[WorldItem3D] = []
	var item_scene: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_scene == null:
		return spawned
	var parent_target: Node = get_parent() if get_parent() != null else self

	var idx: int = 0
	for entry: Variant in manifest:
		if not (entry is Dictionary):
			continue
		var wi: WorldItem3D = item_scene.instantiate() as WorldItem3D
		if wi == null:
			continue
		_van_cargo_spawn_seq += 1
		wi.name = "VanCargoItem_%d" % _van_cargo_spawn_seq
		parent_target.add_child(wi)
		var col: int = idx % 2
		var row: int = (idx / 2) % 4
		var tier: int = idx / 8
		var local_slot: Vector3 = Vector3(
			-0.22 + float(col) * 0.48,
			0.74 + float(tier) * 0.46,
			-0.85 + float(row) * 0.62
		)
		var wpos: Vector3 = to_global(local_slot) if is_inside_tree() else (global_position + local_slot)
		wi.global_position = wpos
		wi.configure_from_slot_dict(entry as Dictionary)
		register_cargo_item(wi)
		spawned.append(wi)
		trigger_cargo_load_jolt(wi.mass, local_slot.x)
		if sync_to_clients and ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
			_rpc_client_spawn_van_cargo_item.rpc(wi.name, entry as Dictionary, wpos)
		idx += 1
	refresh_cargo_tally_board()
	return spawned


@rpc("authority", "call_remote", "reliable")
func _rpc_client_spawn_van_cargo_item(node_name: String, entry_dict: Dictionary, world_pos: Vector3) -> void:
	var parent_target: Node = get_parent() if get_parent() != null else self
	if parent_target == null or parent_target.get_node_or_null(node_name) != null:
		return
	var item_scene: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_scene == null:
		return
	var wi: WorldItem3D = item_scene.instantiate() as WorldItem3D
	if wi == null:
		return
	wi.name = node_name
	parent_target.add_child(wi)
	wi.global_position = world_pos
	wi.configure_from_slot_dict(entry_dict)
	register_cargo_item(wi)


func _is_point_inside_cargo(world_pos: Vector3) -> bool:
	var center_node: Node3D = cargo_area if cargo_area != null else self
	var local_pos: Vector3 = center_node.to_local(world_pos)
	var half: Vector3 = cargo_extents * 0.5 + Vector3(0.24, 0.35, 0.24)
	return (
		absf(local_pos.x) <= half.x
		and absf(local_pos.y) <= half.y
		and absf(local_pos.z) <= half.z
	)


func _on_cargo_body_entered(body: Node3D) -> void:
	if body is WorldItem3D:
		var wi: WorldItem3D = body as WorldItem3D
		if ModelLoaderHelper.is_host_authority(self) and ModelLoaderHelper.is_duffle_bag_item(wi.item_id):
			if wi.has_method("has_duffle_payload") and bool(wi.call("has_duffle_payload")):
				unpack_duffle_world_item_into_cargo(wi)
		if not _tracked_cargo_items.has(wi):
			_tracked_cargo_items.append(wi)
			_apply_armored_shelf_condition_restore(wi)
			var lat_x: float = to_local(wi.global_position).x if (is_inside_tree() and wi.is_inside_tree()) else 0.0
			trigger_cargo_load_jolt(wi.mass, lat_x)
			refresh_cargo_tally_board()


func unpack_duffle_world_item_into_cargo(bag_wi: WorldItem3D) -> Array[WorldItem3D]:
	var spawned: Array[WorldItem3D] = []
	if bag_wi == null or not is_instance_valid(bag_wi):
		return spawned
	if not bag_wi.has_method("has_duffle_payload") or not bool(bag_wi.call("has_duffle_payload")):
		return spawned
	var payload: Array = bag_wi.call("get_duffle_payload") as Array
	if payload.is_empty():
		return spawned
	bag_wi.call("set_duffle_payload", [])
	bag_wi.brought_before_heist = true
	bag_wi.is_stolen_loot = false
	spawned = spawn_cargo_from_manifest(payload, true)
	ModelLoaderHelper.play_sfx_3d(self, "duffle_zip", global_position, 0.0, 0.05, true)
	refresh_cargo_tally_board()
	return spawned


func _has_nearby_loaded_car_trunk(max_dist: float = 6.5) -> bool:
	var eff_dist: float = maxf(max_dist, get_effective_trunk_unload_radius())
	if not is_inside_tree() or get_tree() == null:
		return false
	for c_node: Node in get_tree().get_nodes_in_group("stealable_car"):
		if c_node is Node3D and is_instance_valid(c_node) and (c_node as Node3D).is_inside_tree():
			if global_position.distance_to((c_node as Node3D).global_position) <= eff_dist:
				if c_node.has_method("get_trunk_loot_count") and int(c_node.call("get_trunk_loot_count")) > 0:
					return true
	return false


func unload_car_trunk(car: Node, peer_id: int = 1) -> Array[WorldItem3D]:
	var spawned: Array[WorldItem3D] = []
	if car == null or not is_instance_valid(car) or not car.has_method("clear_trunk_loot"):
		return spawned
	var limit_dist: float = maxf(6.55, get_effective_trunk_unload_radius() + 0.05)
	if car is Node3D and is_inside_tree() and (car as Node3D).is_inside_tree():
		if global_position.distance_to((car as Node3D).global_position) > limit_dist:
			return spawned
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_unload_car_trunk.rpc_id(1, car.get_path(), peer_id)
		return spawned
	var taken: Array = car.call("clear_trunk_loot", peer_id) as Array
	if taken.is_empty():
		return spawned
	spawned = spawn_cargo_from_manifest(taken, true)
	ModelLoaderHelper.play_sfx_3d(self, "item_pickup", global_position, 0.0, 0.05, true)
	refresh_cargo_tally_board()
	return spawned


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_unload_car_trunk(car_path: NodePath, requester_peer_id: int) -> void:
	if not ModelLoaderHelper.is_host_authority(self):
		return
	var car_node: Node = get_node_or_null(car_path)
	if car_node != null:
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		unload_car_trunk(car_node, sender if sender > 0 else requester_peer_id)


func unload_nearby_car_trunks(max_dist: float = 6.5, peer_id: int = 1) -> int:
	if not is_inside_tree() or get_tree() == null:
		return 0
	var eff_dist: float = maxf(max_dist, get_effective_trunk_unload_radius())
	var total_unloaded: int = 0
	for c_node: Node in get_tree().get_nodes_in_group("stealable_car"):
		if c_node is Node3D and is_instance_valid(c_node) and (c_node as Node3D).is_inside_tree():
			if global_position.distance_to((c_node as Node3D).global_position) <= eff_dist:
				if c_node.has_method("get_trunk_loot_count") and int(c_node.call("get_trunk_loot_count")) > 0:
					var sp: Array[WorldItem3D] = unload_car_trunk(c_node, peer_id)
					total_unloaded += sp.size()
	return total_unloaded


func _on_cargo_body_exited(body: Node3D) -> void:
	if body is WorldItem3D:
		_tracked_cargo_items.erase(body as WorldItem3D)
		refresh_cargo_tally_board()


func _connect_session_signals() -> void:
	var session: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if session == null:
		return
	if session.has_signal("team_wiped"):
		var cb: Callable = Callable(self, "_on_session_team_wiped")
		if not session.is_connected("team_wiped", cb):
			session.connect("team_wiped", cb)
	if session.has_signal("van_upgraded"):
		var ucb: Callable = Callable(self, "_on_session_van_upgraded")
		if not session.is_connected("van_upgraded", ucb):
			session.connect("van_upgraded", ucb)
	if session.has_signal("quota_updated"):
		var qcb: Callable = Callable(self, "_on_session_quota_updated")
		if not session.is_connected("quota_updated", qcb):
			session.connect("quota_updated", qcb)
	if session.has_signal("wanted_stars_changed"):
		var wcb: Callable = Callable(self, "_on_session_wanted_changed")
		if not session.is_connected("wanted_stars_changed", wcb):
			session.connect("wanted_stars_changed", wcb)


func _on_session_team_wiped() -> void:
	on_team_wipe()


func _on_session_van_upgraded(_upgrade_id: String, _new_level: int, _peer_id: int) -> void:
	_refresh_van_upgrade_visuals()
	refresh_cargo_tally_board()


func _on_session_quota_updated(_prog: int, _targ: int) -> void:
	refresh_cargo_tally_board()


func _on_session_wanted_changed(_stars: int) -> void:
	refresh_cargo_tally_board()


func _refresh_van_upgrade_visuals() -> void:
	var shelves_lv: int = 0
	var radar_lv: int = 0
	var extract_lv: int = 0
	var gs: Node = ModelLoaderHelper.get_autoload(self, "GameSession")
	if gs != null and gs.has_method("get_van_upgrade_level"):
		shelves_lv = int(gs.call("get_van_upgrade_level", "armored_cargo_shelves"))
		radar_lv = int(gs.call("get_van_upgrade_level", "field_scanner_radar"))
		extract_lv = int(gs.call("get_van_upgrade_level", "quick_extract_booster"))

	if _roof_radar_spinner != null:
		_roof_radar_spinner.visible = (radar_lv >= 1)
	if _armored_shelf_strip_a != null:
		_armored_shelf_strip_a.visible = (shelves_lv >= 1)
	if _armored_shelf_strip_b != null:
		_armored_shelf_strip_b.visible = (shelves_lv >= 1)
	if _armored_lockbox_node != null:
		_armored_lockbox_node.visible = (shelves_lv >= 2)
	if _rear_flood_root != null:
		_rear_flood_root.visible = (extract_lv >= 2)


func _ensure_box_collider(node_name: String, box_size: Vector3, local_pos: Vector3, rot_rad: Vector3 = Vector3.ZERO) -> CollisionShape3D:
	var cs: CollisionShape3D = get_node_or_null(node_name) as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = node_name
		add_child(cs)
	var bshape: BoxShape3D = cs.shape as BoxShape3D
	if bshape == null:
		bshape = BoxShape3D.new()
		cs.shape = bshape
	bshape.size = box_size
	cs.position = local_pos
	cs.rotation = rot_rad
	return cs


func _make_mesh_box(parent_node: Node3D, node_name: String, box_size: Vector3, local_pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var bm: BoxMesh = BoxMesh.new()
	bm.size = box_size
	mi.mesh = bm
	mi.position = local_pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	parent_node.add_child(mi)
	return mi


func _compute_visual_mesh_aabb(root_node: Node3D) -> AABB:
	var has_any: bool = false
	var merged: AABB = AABB()
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch: Node in cur.get_children():
			stack.append(ch)
		if cur is MeshInstance3D:
			var mi: MeshInstance3D = cur as MeshInstance3D
			if mi.mesh != null:
				var local_xf: Transform3D = Transform3D.IDENTITY
				var walk: Node = mi
				while walk != null and walk != root_node:
					if walk is Node3D:
						local_xf = (walk as Node3D).transform * local_xf
					walk = walk.get_parent()
				var box: AABB = local_xf * mi.mesh.get_aabb()
				if not has_any:
					merged = box
					has_any = true
				else:
					merged = merged.merge(box)
	return merged


func _ensure_nodes() -> void:
	# 1. Complete 6-sided solid Jolt hull + walkable 17.88-deg rear tailgate ramp + front cab
	_ensure_box_collider("FloorCollision", Vector3(3.36, 0.50, 5.30), Vector3(0.0, 0.25, 1.05))
	_ensure_box_collider("RearRampCollision", Vector3(2.84, 0.10, 1.72), Vector3(0.0, 0.2024, 4.4596), Vector3(RAMP_SLOPE_RAD, 0.0, 0.0))
	_ensure_box_collider("RoofCollision", Vector3(3.40, 0.24, 5.45), Vector3(0.0, 3.20, 0.975))
	_ensure_box_collider("LeftWallCollision", Vector3(0.14, 2.60, 5.45), Vector3(-1.63, 1.80, 0.975))
	_ensure_box_collider("RightWallCollision", Vector3(0.14, 2.60, 5.45), Vector3(1.63, 1.80, 0.975))
	_ensure_box_collider("CabBulkheadCollision", Vector3(3.40, 2.60, 0.16), Vector3(0.0, 1.80, -1.68))
	_ensure_box_collider("RearHeaderCollision", Vector3(3.40, 0.48, 0.18), Vector3(0.0, 3.06, 3.61))
	_ensure_box_collider("CabCollision", Vector3(3.26, 2.55, 1.84), Vector3(0.0, 1.38, -2.68))
	_ensure_box_collider("DeskTabletopCollision", Vector3(0.72, 0.848, 1.92), Vector3(-1.16, 0.924, -0.15))
	_ensure_box_collider("LootRackCollision", Vector3(0.62, 1.86, 2.18), Vector3(1.24, 1.43, 0.25))

	# 2. Expanded walk-in CargoArea spanning shelving bay & SupplyTray
	if cargo_area == null:
		cargo_area = Area3D.new()
		cargo_area.name = "CargoArea"
		add_child(cargo_area)
	cargo_area.position = Vector3(0.0, 1.75, 1.02)
	cargo_area.collision_layer = LAYER_ZONE_TRIGGER
	cargo_area.collision_mask = LAYER_CARRYABLE_HEAVY | LAYER_LOOT_LIGHT
	cargo_area.monitoring = true
	cargo_area.monitorable = true

	var ccs: CollisionShape3D = cargo_area.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if ccs == null:
		ccs = CollisionShape3D.new()
		ccs.name = "CollisionShape3D"
		cargo_area.add_child(ccs)
	var cbox2: BoxShape3D = ccs.shape as BoxShape3D
	if cbox2 == null:
		cbox2 = BoxShape3D.new()
		ccs.shape = cbox2
	cbox2.size = cargo_extents

	# 3. SupplyTray & SupplyDropTray markers centered directly over VanCommandDesk's yellow SupplyDropTray (-1.12, 1.38, 0.43)
	if supply_tray_marker == null:
		supply_tray_marker = Marker3D.new()
		supply_tray_marker.name = "SupplyTray"
		add_child(supply_tray_marker)
	supply_tray_marker.position = Vector3(-1.12, 1.38, 0.43)

	var drop_alias: Marker3D = get_node_or_null("SupplyDropTray") as Marker3D
	if drop_alias == null:
		drop_alias = Marker3D.new()
		drop_alias.name = "SupplyDropTray"
		add_child(drop_alias)
	drop_alias.position = Vector3(-1.12, 1.38, 0.43)

	# 4. VisualRoot + Hero Walk-In team_van.glb (with full walk-in multi-panel fallback if GLB < 2.9m wide)
	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	var legacy_fb: Node = visual_root.get_node_or_null("FallbackVanBody")
	if legacy_fb is Node3D:
		(legacy_fb as Node3D).visible = false

	var use_walkin_fallback_hull: bool = true
	var existing_glb: Node3D = visual_root.get_node_or_null("TeamVanGLB") as Node3D
	if existing_glb == null:
		var glb_inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/team_van.glb",
			"res://assets/models/loot_vehicles_props/team_van.glb",
		])
		if glb_inst != null:
			glb_inst.name = "TeamVanGLB"
			visual_root.add_child(glb_inst)
			existing_glb = glb_inst

	if existing_glb != null:
		var van_aabb: AABB = _compute_visual_mesh_aabb(existing_glb)
		if van_aabb.size.x >= 2.85 and van_aabb.size.z >= 6.40:
			existing_glb.visible = true
			use_walkin_fallback_hull = false
		else:
			existing_glb.visible = false
			use_walkin_fallback_hull = true

	if use_walkin_fallback_hull:
		_build_walkin_fallback_hull(visual_root)

	# 5. Built-in Interactive VanCommandDesk (Left Wall)
	if command_desk_body != null and not (command_desk_body is VanCommandDeskBody3D):
		command_desk_body.free()
		command_desk_body = null
	if command_desk_body == null:
		var desk_inst: VanCommandDeskBody3D = VanCommandDeskBody3D.new()
		desk_inst.name = "VanCommandDesk"
		desk_inst.position = Vector3(-1.16, 0.50, -0.15)
		add_child(desk_inst)
		command_desk_body = desk_inst
	(command_desk_body as VanCommandDeskBody3D).van_owner = self
	command_desk_body.position = Vector3(-1.16, 0.50, -0.15)

	var dcs: CollisionShape3D = command_desk_body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if dcs == null:
		dcs = CollisionShape3D.new()
		dcs.name = "CollisionShape3D"
		command_desk_body.add_child(dcs)
	var dbox: BoxShape3D = dcs.shape as BoxShape3D
	if dbox == null:
		dbox = BoxShape3D.new()
		dcs.shape = dbox
	dbox.size = Vector3(0.72, 0.848, 1.92)
	dcs.position = Vector3(0.0, 0.424, 0.0)

	var mcs: CollisionShape3D = command_desk_body.get_node_or_null("MonitorsCollisionShape") as CollisionShape3D
	if mcs == null:
		mcs = CollisionShape3D.new()
		mcs.name = "MonitorsCollisionShape"
		command_desk_body.add_child(mcs)
	var mbox: BoxShape3D = mcs.shape as BoxShape3D
	if mbox == null:
		mbox = BoxShape3D.new()
		mcs.shape = mbox
	mbox.size = Vector3(0.24, 0.52, 1.24)
	mcs.position = Vector3(-0.22, 1.11, -0.30)

	# 5b. Dedicated VanDroneDock on forward-left console corner so players can launch Overwatch Drone without disturbing VanCommandDesk [E]/[F]!
	var drone_dock: VanDroneDockBody3D = get_node_or_null("VanDroneDock") as VanDroneDockBody3D
	if drone_dock == null:
		drone_dock = VanDroneDockBody3D.new()
		drone_dock.name = "VanDroneDock"
		add_child(drone_dock)
	drone_dock.van_owner = self
	drone_dock.position = Vector3(-0.98, 1.44, -1.24)
	var dd_cs: CollisionShape3D = drone_dock.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if dd_cs == null:
		dd_cs = CollisionShape3D.new()
		dd_cs.name = "CollisionShape3D"
		var dd_box := BoxShape3D.new()
		dd_box.size = Vector3(0.34, 0.22, 0.34)
		dd_cs.shape = dd_box
		drone_dock.add_child(dd_cs)
	if drone_dock.get_node_or_null("DockVisual") == null:
		var dvis := Node3D.new()
		dvis.name = "DockVisual"
		drone_dock.add_child(dvis)
		var pad_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
			Color(0.18, 0.86, 0.96), 0.30, 0.28, Color(0.06, 0.42, 0.52)
		)
		_make_mesh_box(dvis, "DroneDockPad", Vector3(0.28, 0.04, 0.28), Vector3.ZERO, pad_mat)

	# 6. Rich Walk-In Interior Dressing (Command Desk, Pegboard, Padded Loot Rack, Diegetic CargoTallyBoard, LEDs & Upgrades)
	_build_mobile_ops_interior(visual_root, use_walkin_fallback_hull)

	# 7. Right Rear Frame EarlyRetreatButton Console ([E] Extract ONLY here, [F] Dump Duffle / Unload Trunk)
	if retreat_button_body != null and not (retreat_button_body is EarlyRetreatConsoleBody3D):
		retreat_button_body.free()
		retreat_button_body = null
	if retreat_button_body == null:
		var rbtn_inst: EarlyRetreatConsoleBody3D = EarlyRetreatConsoleBody3D.new()
		rbtn_inst.name = "EarlyRetreatButton"
		add_child(rbtn_inst)
		retreat_button_body = rbtn_inst
	(retreat_button_body as EarlyRetreatConsoleBody3D).van_owner = self
	retreat_button_body.position = Vector3(1.44, 1.52, 3.36)
	retreat_button_body.collision_layer = LAYER_DOOR_BREAKABLE
	retreat_button_body.collision_mask = 1
	retreat_button_body.add_to_group("interactable")
	retreat_button_body.add_to_group("early_retreat_button")

	var bcs: CollisionShape3D = retreat_button_body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if bcs == null:
		bcs = CollisionShape3D.new()
		bcs.name = "CollisionShape3D"
		retreat_button_body.add_child(bcs)
	var bbox: BoxShape3D = bcs.shape as BoxShape3D
	if bbox == null:
		bbox = BoxShape3D.new()
		bcs.shape = bbox
	bbox.size = Vector3(0.32, 0.52, 0.48)

	if retreat_button_body.get_node_or_null("ConsoleVisual") == null:
		var old_btn: Node = retreat_button_body.get_node_or_null("ButtonMesh")
		if old_btn != null:
			old_btn.queue_free()
		var cvis: Node3D = Node3D.new()
		cvis.name = "ConsoleVisual"
		retreat_button_body.add_child(cvis)
		var glb_has_retreat_box: bool = (
			not use_walkin_fallback_hull
			and existing_glb != null
			and existing_glb.find_child("RetreatButtonBox", true, false) != null
		)
		if not glb_has_retreat_box:
			var housing_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.15, 0.18, 0.22), 0.42, 0.72)
			var hazard_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.90, 0.70, 0.14), 0.55, 0.18)
			var btn_green_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
				Color(0.16, 0.90, 0.44), 0.25, 0.20, Color(0.10, 0.58, 0.26)
			)
			var btn_amber_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
				Color(0.96, 0.68, 0.18), 0.30, 0.20, Color(0.55, 0.34, 0.06)
			)
			_make_mesh_box(cvis, "BackPlate", Vector3(0.06, 0.46, 0.40), Vector3(0.06, 0.0, 0.0), hazard_mat)
			_make_mesh_box(cvis, "ConsoleBox", Vector3(0.14, 0.38, 0.34), Vector3(0.0, 0.0, 0.0), housing_mat)
			_make_mesh_box(cvis, "ExtractButton", Vector3(0.06, 0.14, 0.22), Vector3(-0.08, 0.07, 0.0), btn_green_mat)
			_make_mesh_box(cvis, "CargoTransferSwitch", Vector3(0.05, 0.08, 0.20), Vector3(-0.08, -0.09, 0.0), btn_amber_mat)
		var r_lbl: Label3D = Label3D.new()
		r_lbl.name = "RetreatConsoleStencil"
		r_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		r_lbl.shaded = false
		r_lbl.double_sided = false
		r_lbl.no_depth_test = false
		r_lbl.pixel_size = 0.0011
		r_lbl.font_size = 34
		r_lbl.modulate = Color(0.88, 0.98, 0.92, 1.0)
		r_lbl.outline_size = 5
		r_lbl.outline_modulate = Color(0.03, 0.06, 0.05, 0.96)
		r_lbl.text = "RUT LUI [E]\nCHUYEN DO [F]"
		r_lbl.position = Vector3(-0.095, 0.28, 0.0)
		r_lbl.rotation_degrees = Vector3(0.0, -90.0, 0.0)
		cvis.add_child(r_lbl)


func _build_walkin_fallback_hull(vroot: Node3D) -> void:
	if vroot.get_node_or_null("WalkInHullFallback") != null:
		return
	var hull: Node3D = Node3D.new()
	hull.name = "WalkInHullFallback"
	vroot.add_child(hull)

	var navy_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.13, 0.19, 0.28), 0.38, 0.58)
	var slate_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.18, 0.21, 0.26), 0.56, 0.64)
	var deck_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.22, 0.25, 0.29), 0.62, 0.55)
	var hazard_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.88, 0.68, 0.14), 0.55, 0.18)
	var tire_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.09, 0.10, 0.11), 0.85, 0.08)
	var glass_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.10, 0.16, 0.22), 0.18, 0.35)
	var lamp_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(1.0, 0.96, 0.84), 0.20, 0.10, Color(0.85, 0.80, 0.62))

	_make_mesh_box(hull, "DeckSlab", Vector3(3.36, 0.36, 5.30), Vector3(0.0, 0.32, 1.05), deck_mat)
	_make_mesh_box(hull, "RearRampMesh", Vector3(2.84, 0.09, 1.66), Vector3(0.0, 0.21, 4.46), deck_mat, Vector3(17.88, 0.0, 0.0))
	_make_mesh_box(hull, "RampHazardEdgeL", Vector3(0.10, 0.10, 1.66), Vector3(-1.38, 0.22, 4.46), hazard_mat, Vector3(17.88, 0.0, 0.0))
	_make_mesh_box(hull, "RampHazardEdgeR", Vector3(0.10, 0.10, 1.66), Vector3(1.38, 0.22, 4.46), hazard_mat, Vector3(17.88, 0.0, 0.0))
	_make_mesh_box(hull, "RoofSlab", Vector3(3.40, 0.22, 5.45), Vector3(0.0, 3.19, 0.975), navy_mat)
	_make_mesh_box(hull, "LeftWallPanel", Vector3(0.14, 2.60, 5.45), Vector3(-1.63, 1.80, 0.975), navy_mat)
	_make_mesh_box(hull, "RightWallPanel", Vector3(0.14, 2.60, 5.45), Vector3(1.63, 1.80, 0.975), navy_mat)
	_make_mesh_box(hull, "CabBulkheadPanel", Vector3(3.38, 2.60, 0.15), Vector3(0.0, 1.80, -1.68), slate_mat)
	_make_mesh_box(hull, "RearHeaderPanel", Vector3(3.40, 0.48, 0.18), Vector3(0.0, 3.06, 3.61), navy_mat)
	_make_mesh_box(hull, "FrontCabBody", Vector3(3.22, 2.25, 1.84), Vector3(0.0, 1.48, -2.68), navy_mat)
	_make_mesh_box(hull, "FrontWindshield", Vector3(2.74, 0.78, 0.08), Vector3(0.0, 1.98, -3.58), glass_mat, Vector3(16.0, 0.0, 0.0))
	_make_mesh_box(hull, "FrontBumper", Vector3(3.34, 0.28, 0.22), Vector3(0.0, 0.46, -3.62), slate_mat)
	_make_mesh_box(hull, "HeadlightL", Vector3(0.42, 0.20, 0.06), Vector3(-1.16, 0.88, -3.62), lamp_mat)
	_make_mesh_box(hull, "HeadlightR", Vector3(0.42, 0.20, 0.06), Vector3(1.16, 0.88, -3.62), lamp_mat)
	_make_mesh_box(hull, "RoofACUnit", Vector3(1.18, 0.22, 1.42), Vector3(0.0, 3.38, 1.15), slate_mat)
	_make_mesh_box(hull, "BarnDoorOpenL", Vector3(0.08, 2.30, 1.38), Vector3(-2.02, 1.66, 4.18), navy_mat, Vector3(0.0, -25.0, 0.0))
	_make_mesh_box(hull, "BarnDoorOpenR", Vector3(0.08, 2.30, 1.38), Vector3(2.02, 1.66, 4.18), navy_mat, Vector3(0.0, 25.0, 0.0))

	for wheel_spec: Dictionary in [
		{"n": "WheelFL", "p": Vector3(-1.54, 0.46, -2.55)},
		{"n": "WheelFR", "p": Vector3(1.54, 0.46, -2.55)},
		{"n": "WheelRL", "p": Vector3(-1.54, 0.46, 2.05)},
		{"n": "WheelRR", "p": Vector3(1.54, 0.46, 2.05)},
	]:
		var wmi: MeshInstance3D = MeshInstance3D.new()
		wmi.name = String(wheel_spec["n"])
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 0.46
		cyl.bottom_radius = 0.46
		cyl.height = 0.34
		cyl.radial_segments = 16
		wmi.mesh = cyl
		wmi.position = wheel_spec["p"] as Vector3
		wmi.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		wmi.material_override = tire_mat
		hull.add_child(wmi)


func _build_mobile_ops_interior(vroot: Node3D, use_walkin_fallback_hull: bool = false) -> void:
	if vroot.get_node_or_null("MobileOpsInterior") != null:
		return
	var ops_root: Node3D = Node3D.new()
	ops_root.name = "MobileOpsInterior"
	vroot.add_child(ops_root)

	var dark_steel: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.16, 0.19, 0.23), 0.46, 0.72)
	var brushed_steel: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.38, 0.42, 0.48), 0.36, 0.78)
	var olive_pad: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.22, 0.29, 0.23), 0.78, 0.10)
	var desk_top_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.22, 0.24, 0.28), 0.50, 0.42)
	var screen_cyan: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.08, 0.34, 0.46), 0.72, 0.06, Color(0.06, 0.36, 0.50)
	)
	var screen_emerald_matte: StandardMaterial3D = StandardMaterial3D.new()
	screen_emerald_matte.albedo_color = Color(0.04, 0.13, 0.10, 1.0)
	screen_emerald_matte.roughness = 0.88
	screen_emerald_matte.metallic = 0.04
	screen_emerald_matte.metallic_specular = 0.08
	screen_emerald_matte.emission_enabled = true
	screen_emerald_matte.emission = Color(0.03, 0.14, 0.09, 1.0)
	screen_emerald_matte.emission_energy_multiplier = 0.85

	var screen_amber: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.32, 0.22, 0.06), 0.72, 0.06, Color(0.46, 0.30, 0.06)
	)
	var tray_rim_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.16, 0.72, 0.44), 0.68, 0.18, Color(0.06, 0.34, 0.18)
	)
	var led_warm_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(1.0, 0.94, 0.82), 0.45, 0.06, Color(0.82, 0.74, 0.56)
	)
	var gold_armor_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.96, 0.74, 0.20), 0.38, 0.55, Color(0.54, 0.38, 0.06)
	)

	# A. Left Wall — Tactical Command Workbench + Triple Monitors + Radio + Wall Tool Pegboard + Supply Drop Tray
	# Wave Q2 (#317 #1): All -Z-fronted GLBs on the left wall use rot_y = -90.0 deg (-PI * 0.5) to face +X into the aisle!
	var desk_root: Node3D = Node3D.new()
	desk_root.name = "VanCommandDeskVisual"
	desk_root.position = Vector3(-1.16, 0.50, -0.15)
	ops_root.add_child(desk_root)

	var desk_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
		"res://assets/models/props/van_command_desk.glb",
	])
	if desk_glb != null:
		desk_glb.name = "VanCommandDeskGLB"
		desk_glb.rotation_degrees = Vector3(0.0, -90.0, 0.0)
		desk_root.add_child(desk_glb)
	else:
		_make_mesh_box(desk_root, "DeskTop", Vector3(0.70, 0.06, 1.90), Vector3(0.0, 0.80, 0.0), desk_top_mat)
		_make_mesh_box(desk_root, "DeskLegFront", Vector3(0.66, 0.78, 0.08), Vector3(0.0, 0.39, -0.88), dark_steel)
		_make_mesh_box(desk_root, "DeskLegRear", Vector3(0.66, 0.78, 0.08), Vector3(0.0, 0.39, 0.88), dark_steel)
		_make_mesh_box(desk_root, "UnderDeskServer", Vector3(0.46, 0.54, 0.44), Vector3(-0.06, 0.28, -0.52), dark_steel)
		_make_mesh_box(desk_root, "MainMonitorFrame", Vector3(0.05, 0.38, 0.56), Vector3(-0.20, 1.08, -0.22), dark_steel)
		_make_mesh_box(desk_root, "MainMonitorScreen", Vector3(0.02, 0.32, 0.50), Vector3(-0.17, 1.08, -0.22), screen_cyan)
		_make_mesh_box(desk_root, "LeftMonitorFrame", Vector3(0.05, 0.32, 0.40), Vector3(-0.14, 1.05, -0.70), dark_steel, Vector3(0.0, 18.0, 0.0))
		_make_mesh_box(desk_root, "LeftMonitorScreen", Vector3(0.02, 0.26, 0.34), Vector3(-0.11, 1.05, -0.69), screen_amber, Vector3(0.0, 18.0, 0.0))
		_make_mesh_box(desk_root, "TacticalKeyboard", Vector3(0.18, 0.025, 0.42), Vector3(0.12, 0.84, -0.22), brushed_steel)
		_make_mesh_box(desk_root, "FieldRadioUnit", Vector3(0.22, 0.14, 0.26), Vector3(-0.12, 0.90, 0.20), dark_steel)
		_make_mesh_box(desk_root, "SupplyTrayPad", Vector3(0.48, 0.03, 0.56), Vector3(0.04, 0.835, 0.58), dark_steel)
		_make_mesh_box(desk_root, "SupplyTrayGlowBorder", Vector3(0.52, 0.035, 0.60), Vector3(0.04, 0.83, 0.58), tray_rim_mat)

	# Wave Q3 (#334 #6): Matte dark-navy screen backing plate behind DeskTelemetryReadout for crisp contrast!
	var desk_lcd_backing: StandardMaterial3D = StandardMaterial3D.new()
	desk_lcd_backing.albedo_color = Color(0.02, 0.05, 0.10, 1.0)
	desk_lcd_backing.roughness = 0.92
	desk_lcd_backing.metallic = 0.0
	desk_lcd_backing.metallic_specular = 0.04
	desk_lcd_backing.emission_enabled = true
	desk_lcd_backing.emission = Color(0.01, 0.04, 0.08, 1.0)
	desk_lcd_backing.emission_energy_multiplier = 0.65
	_make_mesh_box(desk_root, "DeskTelemetryBackdrop", Vector3(0.008, 0.20, 0.34), Vector3(-0.163, 1.14, -0.24), desk_lcd_backing, Vector3(0.0, 0.0, 5.0))

	_desk_telemetry_label = Label3D.new()
	_desk_telemetry_label.name = "DeskTelemetryReadout"
	_desk_telemetry_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_desk_telemetry_label.shaded = false
	_desk_telemetry_label.double_sided = false
	_desk_telemetry_label.pixel_size = 0.00108
	_desk_telemetry_label.font_size = 30
	_desk_telemetry_label.modulate = Color(0.64, 0.98, 1.0, 1.0)
	_desk_telemetry_label.outline_size = 6
	_desk_telemetry_label.outline_modulate = Color(0.01, 0.04, 0.08, 0.98)
	_desk_telemetry_label.text = "OPS [CAN CU]\nHANG: 0 ($0)"
	_desk_telemetry_label.position = Vector3(-0.152, 1.14, -0.24)
	_desk_telemetry_label.rotation_degrees = Vector3(0.0, 90.0, 5.0)
	desk_root.add_child(_desk_telemetry_label)

	var peg_root: Node3D = Node3D.new()
	peg_root.name = "WallToolPegboardVisual"
	peg_root.position = Vector3(-1.545, 1.88, -0.15)
	ops_root.add_child(peg_root)
	var peg_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
		"res://assets/models/props/wall_tool_pegboard.glb",
	])
	if peg_glb != null:
		peg_glb.name = "WallToolPegboardGLB"
		peg_glb.rotation_degrees = Vector3(0.0, -90.0, 0.0)
		peg_root.add_child(peg_glb)
	else:
		_make_mesh_box(peg_root, "PegboardBack", Vector3(0.04, 0.76, 1.56), Vector3(0.02, 0.38, 0.0), dark_steel)
		_make_mesh_box(peg_root, "PegboardTrimTop", Vector3(0.06, 0.04, 1.60), Vector3(0.03, 0.76, 0.0), brushed_steel)
		_make_mesh_box(peg_root, "MountedBlueprint", Vector3(0.02, 0.38, 0.52), Vector3(0.05, 0.42, 0.44), screen_cyan)
		_make_mesh_box(peg_root, "MountedCrowbarBar", Vector3(0.04, 0.06, 0.58), Vector3(0.06, 0.52, -0.34), ModelLoaderHelper.make_flat_material(Color(0.80, 0.20, 0.18), 0.45, 0.55))
		_make_mesh_box(peg_root, "MountedWrenchBar", Vector3(0.04, 0.05, 0.42), Vector3(0.06, 0.28, -0.34), brushed_steel)

	# B. Opposite Right Wall — Heavy-Duty Padded Loot Shelving & Gear Locker
	# Wave Q2 (#317 #1): Right-wall -Z-fronted GLB uses rot_y = +90.0 deg (+PI * 0.5) so open shelves & locker face -X into the aisle!
	var rack_root: Node3D = Node3D.new()
	rack_root.name = "VanLootRackVisual"
	rack_root.position = Vector3(1.22, 0.50, 0.25)
	ops_root.add_child(rack_root)
	var rack_glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
		"res://assets/models/props/van_loot_rack.glb",
	])
	if rack_glb != null:
		rack_glb.name = "VanLootRackGLB"
		rack_glb.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		rack_root.add_child(rack_glb)
	else:
		for post_z: float in [-1.04, 0.0, 1.04]:
			for post_x: float in [-0.28, 0.28]:
				_make_mesh_box(rack_root, "Post_%s_%s" % [str(post_x), str(post_z)], Vector3(0.06, 1.88, 0.06), Vector3(post_x, 0.94, post_z), dark_steel)
		for shelf_y: float in [0.18, 0.86, 1.52]:
			_make_mesh_box(rack_root, "ShelfDeck_%s" % str(shelf_y), Vector3(0.64, 0.05, 2.18), Vector3(0.0, shelf_y, 0.0), dark_steel)
			_make_mesh_box(rack_root, "ShelfPad_%s" % str(shelf_y), Vector3(0.58, 0.03, 2.10), Vector3(-0.02, shelf_y + 0.035, 0.0), olive_pad)
		_make_mesh_box(rack_root, "TacticalPelicanCaseA", Vector3(0.44, 0.24, 0.52), Vector3(0.02, 0.34, -0.62), olive_pad)
		_make_mesh_box(rack_root, "TacticalPelicanCaseB", Vector3(0.40, 0.22, 0.46), Vector3(0.02, 0.33, 0.58), brushed_steel)

	_armored_shelf_strip_a = _make_mesh_box(rack_root, "ArmoredGoldTrimLower", Vector3(0.035, 0.035, 1.32), Vector3(-0.31, 0.76, -0.38), gold_armor_mat)
	_armored_shelf_strip_b = _make_mesh_box(rack_root, "ArmoredGoldTrimUpper", Vector3(0.035, 0.035, 1.32), Vector3(-0.31, 1.36, -0.38), gold_armor_mat)
	_armored_lockbox_node = Node3D.new()
	_armored_lockbox_node.name = "ArmoredWipeSafeLockbox"
	rack_root.add_child(_armored_lockbox_node)
	_make_mesh_box(_armored_lockbox_node, "LockboxBody", Vector3(0.42, 0.34, 0.48), Vector3(-0.04, 0.94, -0.18), brushed_steel)
	_make_mesh_box(_armored_lockbox_node, "LockboxSealLED", Vector3(0.03, 0.07, 0.32), Vector3(-0.26, 0.96, -0.18), gold_armor_mat)

	# C. Flush Wall-Mounted Matte CargoTallyBoard Centered Clear of VanLootRack (#317 #4 — 0 Glare, 0 Floating Billboards!)
	var tally_root: Node3D = Node3D.new()
	tally_root.name = "CargoTallyBoard"
	tally_root.position = Vector3(-0.10, 2.22, -1.585)
	ops_root.add_child(tally_root)
	var matte_bezel: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.13, 0.16, 0.20), 0.76, 0.24)
	_make_mesh_box(tally_root, "TallyBezel", Vector3(1.72, 0.76, 0.048), Vector3.ZERO, matte_bezel)
	_make_mesh_box(tally_root, "TallyScreenGlass", Vector3(1.62, 0.66, 0.030), Vector3(0.0, 0.0, 0.016), screen_emerald_matte)
	_make_mesh_box(tally_root, "TallyAccentBar", Vector3(1.62, 0.030, 0.034), Vector3(0.0, 0.28, 0.020), tray_rim_mat)

	_tally_header_label = Label3D.new()
	_tally_header_label.name = "CargoTallyHeaderLabel"
	_tally_header_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_tally_header_label.shaded = false
	_tally_header_label.double_sided = false
	_tally_header_label.pixel_size = 0.00168
	_tally_header_label.font_size = 38
	_tally_header_label.modulate = Color(0.46, 0.98, 0.68, 1.0)
	_tally_header_label.outline_size = 6
	_tally_header_label.outline_modulate = Color(0.02, 0.08, 0.05, 0.98)
	_tally_header_label.text = "XE TAI CHI HUY  |  CAN CU  |  TRUY NA: 0 SAO"
	_tally_header_label.position = Vector3(0.0, 0.15, 0.038)
	tally_root.add_child(_tally_header_label)

	_tally_body_label = Label3D.new()
	_tally_body_label.name = "CargoTallyBodyLabel"
	_tally_body_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_tally_body_label.shaded = false
	_tally_body_label.double_sided = false
	_tally_body_label.pixel_size = 0.00158
	_tally_body_label.font_size = 32
	_tally_body_label.line_spacing = 7.0
	_tally_body_label.modulate = Color(0.92, 0.98, 0.94, 1.0)
	_tally_body_label.outline_size = 6
	_tally_body_label.outline_modulate = Color(0.02, 0.06, 0.04, 0.98)
	_tally_body_label.text = "CHIEN LOI PHAM: 0 MON ($0)  |  TIEP TE: 0 MON\nHOP DONG: TU DO  |  QUOTA: $0/$650  |  XE: 0/6"
	_tally_body_label.position = Vector3(0.0, -0.10, 0.038)
	tally_root.add_child(_tally_body_label)

	# D. Overhead Warm Industrial LED Ceiling Light Strips & Low-Specular Interior Lights (#317 #4: specular <= 0.12)
	var light_root: Node3D = Node3D.new()
	light_root.name = "InteriorLEDLighting"
	ops_root.add_child(light_root)
	if use_walkin_fallback_hull:
		_make_mesh_box(light_root, "CeilingLEDStripL", Vector3(0.10, 0.035, 4.40), Vector3(-0.72, 3.05, 0.95), led_warm_mat)
		_make_mesh_box(light_root, "CeilingLEDStripR", Vector3(0.10, 0.035, 4.40), Vector3(0.72, 3.05, 0.95), led_warm_mat)

	for lz: float in [-0.25, 2.05]:
		var ceiling_omni: OmniLight3D = OmniLight3D.new()
		ceiling_omni.name = "VanInteriorOmni_%d" % int(roundf((lz + 2.0) * 10.0))
		ceiling_omni.position = Vector3(0.0, 2.84, lz)
		ceiling_omni.light_color = Color(1.0, 0.93, 0.80)
		ceiling_omni.light_energy = 0.80
		ceiling_omni.light_specular = 0.12
		ceiling_omni.omni_range = 4.6
		ceiling_omni.shadow_enabled = false
		ceiling_omni.distance_fade_enabled = true
		ceiling_omni.distance_fade_begin = 24.0
		ceiling_omni.distance_fade_length = 8.0
		light_root.add_child(ceiling_omni)

	var desk_glow: OmniLight3D = OmniLight3D.new()
	desk_glow.name = "CommandDeskOmni"
	desk_glow.position = Vector3(-0.62, 1.84, -0.22)
	desk_glow.light_color = Color(0.36, 0.86, 1.0)
	desk_glow.light_energy = 0.32
	desk_glow.light_specular = 0.08
	desk_glow.omni_range = 2.4
	desk_glow.shadow_enabled = false
	desk_glow.distance_fade_enabled = true
	desk_glow.distance_fade_begin = 20.0
	desk_glow.distance_fade_length = 7.0
	light_root.add_child(desk_glow)

	_supply_tray_light = OmniLight3D.new()
	_supply_tray_light.name = "SupplyTrayOmni"
	_supply_tray_light.position = Vector3(-0.68, 1.72, 0.43)
	_supply_tray_light.light_color = Color(0.28, 0.94, 0.58)
	_supply_tray_light.light_energy = 0.26
	_supply_tray_light.light_specular = 0.08
	_supply_tray_light.omni_range = 1.8
	_supply_tray_light.shadow_enabled = false
	_supply_tray_light.distance_fade_enabled = true
	_supply_tray_light.distance_fade_begin = 20.0
	_supply_tray_light.distance_fade_length = 7.0
	light_root.add_child(_supply_tray_light)

	# E. Upgradeable Roof Radar Dish & Rear Tactical Ramp Work Floodlights
	var radar_base: Node3D = Node3D.new()
	radar_base.name = "RoofRadarBase"
	radar_base.position = Vector3(0.0, 3.32, -0.45)
	ops_root.add_child(radar_base)
	_make_mesh_box(radar_base, "RadarPedestal", Vector3(0.36, 0.12, 0.36), Vector3(0.0, 0.06, 0.0), dark_steel)
	_roof_radar_spinner = Node3D.new()
	_roof_radar_spinner.name = "RoofRadarSpinner"
	_roof_radar_spinner.position = Vector3(0.0, 0.16, 0.0)
	radar_base.add_child(_roof_radar_spinner)
	_make_mesh_box(_roof_radar_spinner, "RadarBar", Vector3(0.96, 0.09, 0.14), Vector3(0.0, 0.08, 0.0), brushed_steel)
	_make_mesh_box(_roof_radar_spinner, "RadarBeacon", Vector3(0.14, 0.08, 0.16), Vector3(0.0, 0.15, 0.0), screen_cyan)

	_rear_flood_root = Node3D.new()
	_rear_flood_root.name = "RearWorkFloodlights"
	_rear_flood_root.position = Vector3(0.0, 2.94, 3.69)
	ops_root.add_child(_rear_flood_root)
	_make_mesh_box(_rear_flood_root, "FloodLampL", Vector3(0.28, 0.12, 0.08), Vector3(-1.12, 0.0, 0.02), led_warm_mat)
	_make_mesh_box(_rear_flood_root, "FloodLampR", Vector3(0.28, 0.12, 0.08), Vector3(1.12, 0.0, 0.02), led_warm_mat)
	var ramp_spot: OmniLight3D = OmniLight3D.new()
	ramp_spot.name = "RearRampWorkLight"
	ramp_spot.position = Vector3(0.0, -0.35, 0.85)
	ramp_spot.light_color = Color(1.0, 0.94, 0.82)
	ramp_spot.light_energy = 0.85
	ramp_spot.light_specular = 0.20
	ramp_spot.omni_range = 6.2
	ramp_spot.shadow_enabled = false
	ramp_spot.distance_fade_enabled = true
	ramp_spot.distance_fade_begin = 26.0
	ramp_spot.distance_fade_length = 9.0
	_rear_flood_root.add_child(ramp_spot)
