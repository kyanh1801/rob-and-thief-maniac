class_name HeistMapController
extends Node3D

## Nighttime Heist Map Controller supporting:
## - "suburb_01" (Map 1: Khu Ngoại Ô Nhỏ — 3 Suburban Houses + 2 Rich Houses + Police Station)
## - "mansion_district" (Map 2: Khu Biệt Thự Cao Cấp — Quota Milestone 1 + $800)
## - "secret_vault" (Special Map: Kho Bạc Ngầm Bí Mật — 3/3 Secret Dossiers)
## Wave 5 Deep Simulation & Anti-Slop Polish:
## - SearchableContainer3D (`drawer_desk` & `kitchen_cabinet`), MountedSafe3D, LightSwitch3D,
##   BreakerBox3D, AlarmKeypad3D + flush non-billboard AlarmCodeNote, and outdoor ACUnit3D
## - GPU `MultiMeshInstance3D` swaying wind grass (`grass_tuft.glb` + `wind_grass.gdshader`)
## - Dynamic Night-to-Dawn sky progression (`21:00 -> 07:00`, `update_sky_for_night_progress`)

const AlarmNoteScript: GDScript = preload("res://maps/shared/alarm_code_note_3d.gd")

@export_enum("suburb_01", "mansion_district", "secret_vault") var map_preset: String = "suburb_01"

const SPAWN_OFFSETS_FROM_VAN: Array[Vector3] = [
	Vector3(3.4, 0.25, -0.8),
	Vector3(3.4, 0.25, 1.4),
	Vector3(5.0, 0.25, -0.8),
	Vector3(5.0, 0.25, 1.4),
]

@onready var team_van: TeamVan3D = get_node_or_null("TeamVan3D") as TeamVan3D
var _cargo_saved_on_exit: bool = false
var _footprint_exclusions: Array[Rect2] = []
var _last_sky_progress: float = -1.0
var _insider_intel_triggered: bool = false


func _ready() -> void:
	add_to_group("heist_map")
	_footprint_exclusions.clear()
	_build_environment_and_architecture()
	_build_district_navigation_region()
	update_sky_for_night_progress(0.0)

	if team_van != null:
		team_van.is_in_hideout = false
		if not team_van.early_retreat_pressed.is_connected(_on_early_retreat_pressed):
			team_van.early_retreat_pressed.connect(_on_early_retreat_pressed)

	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null and gs.has_signal("night_ended"):
		var cb: Callable = Callable(self, "_on_session_night_ended")
		if not gs.is_connected("night_ended", cb):
			gs.connect("night_ended", cb)

	_restore_pre_heist_van_cargo()
	_spawn_players_near_van()
	call_deferred("_check_and_trigger_insider_intel")

	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null:
		if nm.has_signal("peer_list_changed"):
			var pcb: Callable = Callable(self, "_on_peers_changed")
			if not nm.is_connected("peer_list_changed", pcb):
				nm.connect("peer_list_changed", pcb)
		if nm.has_signal("player_info_updated"):
			var icb: Callable = Callable(self, "_on_player_info_updated")
			if not nm.is_connected("player_info_updated", icb):
				nm.connect("player_info_updated", icb)


func _process(_delta: float) -> void:
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs == null or not ("night_elapsed_seconds" in gs):
		return
	var elapsed: float = float(gs.get("night_elapsed_seconds"))
	var dur: float = 660.0
	if "night_duration_seconds" in gs and float(gs.get("night_duration_seconds")) > 10.0:
		dur = float(gs.get("night_duration_seconds"))
	var prog: float = clampf(elapsed / dur, 0.0, 1.0)
	if absf(prog - _last_sky_progress) >= 0.004:
		update_sky_for_night_progress(prog)


## Smoothly transitions NightWorldEnvironment & CrispMoonLight from starry midnight blue (`0.0..0.72`)
## into a warm golden-amber dawn (`0.72..1.0` / `04:15 -> 07:00`)!
func update_sky_for_night_progress(progress_0_to_1: float) -> void:
	var p: float = clampf(progress_0_to_1, 0.0, 1.0)
	_last_sky_progress = p

	var dawn_t: float = 0.0
	if p > 0.72:
		dawn_t = smoothstep(0.72, 1.0, p)

	var env_node: WorldEnvironment = get_node_or_null("NightWorldEnvironment") as WorldEnvironment
	if env_node != null and env_node.environment != null:
		var env: Environment = env_node.environment
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sm: ProceduralSkyMaterial = env.sky.sky_material as ProceduralSkyMaterial
			sm.sky_top_color = Color(0.02, 0.04, 0.10).lerp(Color(0.18, 0.34, 0.62), dawn_t)
			sm.sky_horizon_color = Color(0.06, 0.11, 0.22).lerp(Color(0.98, 0.60, 0.32), dawn_t)
			sm.ground_bottom_color = Color(0.01, 0.02, 0.04).lerp(Color(0.14, 0.12, 0.12), dawn_t)
			sm.ground_horizon_color = Color(0.04, 0.07, 0.14).lerp(Color(0.52, 0.34, 0.24), dawn_t)

		env.ambient_light_color = Color(0.18, 0.24, 0.38).lerp(Color(0.62, 0.50, 0.44), dawn_t)
		env.ambient_light_energy = lerpf(0.54, 0.74, dawn_t)
		var base_fog: float = 0.009 if map_preset != "secret_vault" else 0.011
		env.fog_light_color = Color(0.05, 0.09, 0.18).lerp(Color(0.62, 0.40, 0.26), dawn_t)
		env.fog_density = lerpf(base_fog, base_fog * 0.72, dawn_t)

	var moon: DirectionalLight3D = get_node_or_null("CrispMoonLight") as DirectionalLight3D
	if moon != null:
		moon.light_color = Color(0.66, 0.80, 1.0).lerp(Color(1.0, 0.78, 0.48), dawn_t)
		moon.light_energy = lerpf(0.76, 1.06, dawn_t)
		moon.rotation_degrees = Vector3(
			lerpf(-52.0, -24.0, dawn_t),
			lerpf(32.0, -42.0, dawn_t),
			0.0
		)


func _on_peers_changed(_peers: Array) -> void:
	_spawn_players_near_van()


func _on_player_info_updated(_peer_id: int, _info: Dictionary) -> void:
	_spawn_players_near_van()


func _spawn_players_near_van() -> void:
	var van_pos: Vector3 = team_van.position if team_van != null else Vector3(0.0, 0.0, 45.0)
	var pts: Array[Vector3] = []
	for off: Vector3 in SPAWN_OFFSETS_FROM_VAN:
		pts.append(van_pos + off)
	MapSessionSpawner.spawn_players_if_live_session(self, pts)


func _restore_pre_heist_van_cargo() -> void:
	if team_van == null:
		return
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs == null:
		return
	var manifest: Array = []
	if gs.has_method("get_van_cargo_manifest"):
		var m_var: Variant = gs.call("get_van_cargo_manifest")
		if typeof(m_var) == TYPE_ARRAY:
			manifest = m_var
	if manifest.is_empty() and gs.has_meta("van_cargo_manifest"):
		var meta_var: Variant = gs.get_meta("van_cargo_manifest")
		if typeof(meta_var) == TYPE_ARRAY:
			manifest = meta_var
	if manifest.size() > 0:
		team_van.spawn_cargo_from_manifest(manifest)


func _on_early_retreat_pressed(_peer_id: int) -> void:
	_persist_van_cargo_to_session(false)


func _on_session_night_ended(_reason: String, was_team_wipe: bool) -> void:
	_persist_van_cargo_to_session(was_team_wipe)


func _persist_van_cargo_to_session(was_team_wipe: bool) -> void:
	if _cargo_saved_on_exit or team_van == null:
		return
	_cargo_saved_on_exit = true
	if was_team_wipe:
		team_van.on_team_wipe()
	var manifest: Array[Dictionary] = team_van.export_cargo_manifest(false)
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null:
		if gs.has_method("set_van_cargo_manifest"):
			gs.call("set_van_cargo_manifest", manifest)
		gs.set_meta("van_cargo_manifest", manifest)


func _spawn_wave5_interactable(
	parent: Node3D,
	scene_path: String,
	script_path: String,
	node_name: String,
	local_pos: Vector3,
	rot_y_deg: float,
	props: Dictionary = {},
	nav_obstacle_size: Vector3 = Vector3.ZERO
) -> Node3D:
	var inst: Node3D = null
	if ResourceLoader.exists(scene_path):
		var ps: PackedScene = load(scene_path) as PackedScene
		if ps != null:
			inst = ps.instantiate() as Node3D
	if inst == null and ResourceLoader.exists(script_path):
		var scr: GDScript = load(script_path) as GDScript
		if scr != null:
			var obj: Variant = scr.new()
			if obj is Node3D:
				inst = obj as Node3D
	if inst == null:
		return null

	inst.name = node_name
	inst.position = local_pos
	inst.rotation_degrees.y = rot_y_deg
	for k: Variant in props.keys():
		var prop_key: String = str(k)
		if prop_key in inst:
			inst.set(prop_key, props[k])
	if nav_obstacle_size.length_squared() > 0.01:
		inst.add_to_group("nav_wall_obstacle")
		inst.set_meta("nav_box_size", nav_obstacle_size)
	parent.add_child(inst)
	return inst


func _configure_light_zone_world_aabb(ctrl_node: Node3D, world_aabb: AABB) -> void:
	if ctrl_node == null or not is_instance_valid(ctrl_node):
		return
	if "zone_aabb_local" in ctrl_node:
		var local_box: AABB = ctrl_node.global_transform.affine_inverse() * world_aabb
		ctrl_node.set("zone_aabb_local", local_box)


func _build_environment_and_architecture() -> void:
	if get_node_or_null("NightWorldEnvironment") == null:
		var fog_d: float = 0.009 if map_preset != "secret_vault" else 0.011
		MapArchBuilder.create_night_heist_environment(self, fog_d)

	var arch: Node3D = Node3D.new()
	arch.name = "DistrictArchitecture"
	add_child(arch)

	match map_preset:
		"suburb_01":
			_build_suburb_01_geometry(arch)
		"mansion_district":
			_build_mansion_district_geometry(arch)
		"secret_vault":
			_build_secret_vault_geometry(arch)


func _build_street_spine(arch: Node3D, z_terrain_min: float, road_north_cutoff_z: float, z_max: float) -> void:
	var grass_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("grass_turf.png", Color(0.22, 0.38, 0.24), 0.24, 0.94, 0.0)
	var road_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("asphalt_road.png", Color(0.26, 0.28, 0.33), 0.30, 0.88, 0.04)
	var walk_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.46, 0.49, 0.54), 0.36, 0.86, 0.04)
	var curb_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.56, 0.59, 0.64), 0.50, 0.84, 0.04)
	var plaza_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.36, 0.40, 0.48), 0.32, 0.88, 0.06)
	var line_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.95, 0.78, 0.20), 0.5, 0.1, Color(0.25, 0.18, 0.03), 0.45
	)

	var terrain_span: float = z_max - z_terrain_min
	var terrain_mid: float = (z_terrain_min + z_max) * 0.5
	MapArchBuilder.add_static_box(
		arch, "GroundTerrain", Vector3(0.0, -0.3, terrain_mid), Vector3(112.0, 0.6, terrain_span + 28.0), grass_mat, true, false
	)

	var road_span: float = z_max - road_north_cutoff_z
	var road_mid: float = (road_north_cutoff_z + z_max) * 0.5
	MapArchBuilder.add_static_box(arch, "MainAsphaltRoad", Vector3(0.0, 0.01, road_mid), Vector3(11.0, 0.02, road_span), road_mat, false)
	MapArchBuilder.add_static_box(arch, "SidewalkWest", Vector3(-6.6, 0.025, road_mid), Vector3(2.2, 0.05, road_span), walk_mat, false)
	MapArchBuilder.add_static_box(arch, "SidewalkEast", Vector3(6.6, 0.025, road_mid), Vector3(2.2, 0.05, road_span), walk_mat, false)
	MapArchBuilder.add_static_box(arch, "CurbWest", Vector3(-5.55, 0.05, road_mid), Vector3(0.18, 0.10, road_span), curb_mat, false)
	MapArchBuilder.add_static_box(arch, "CurbEast", Vector3(5.55, 0.05, road_mid), Vector3(0.18, 0.10, road_span), curb_mat, false)

	MapArchBuilder.add_static_box(arch, "StationForecourt", Vector3(0.0, 0.015, road_north_cutoff_z - 1.5), Vector3(15.6, 0.03, 3.2), plaza_mat, false)

	var dash_z: float = road_north_cutoff_z + 3.0
	var dash_idx: int = 0
	while dash_z <= z_max - 4.0:
		MapArchBuilder.add_static_box(
			arch, "RoadDash_%d" % dash_idx, Vector3(0.0, 0.026, dash_z), Vector3(0.20, 0.01, 2.6), line_mat, false
		)
		dash_z += 5.2
		dash_idx += 1

	var lamp_z: float = z_max - 8.0
	var idx: int = 0
	while lamp_z >= road_north_cutoff_z + 2.0:
		var side_x: float = -7.2 if (idx % 2 == 0) else 7.2
		MapArchBuilder.add_street_lamp(arch, "StreetLamp_%d" % idx, Vector3(side_x, 0.0, lamp_z))
		lamp_z -= 16.0
		idx += 1

	# Chop Shop exclusion rect near van start
	_footprint_exclusions.append(Rect2(-12.5, z_max - 14.0, 9.0, 11.0))

	var tree_z: float = z_max - 4.0
	var t_idx: int = 0
	while tree_z >= z_terrain_min + 6.0:
		var is_pine: bool = (t_idx % 2 == 0)
		var g_left: String = "res://assets/models/props/pine_tree.glb" if is_pine else "res://assets/models/props/oak_tree.glb"
		var g_right: String = "res://assets/models/props/oak_tree.glb" if is_pine else "res://assets/models/props/pine_tree.glb"
		var s_val: float = 1.05 + float(t_idx % 3) * 0.14
		MapArchBuilder.add_scenic_prop(
			arch, "PerimeterTreeW_%d" % t_idx, Vector3(-28.5 - float(t_idx % 3) * 1.8, 0.0, tree_z), float(t_idx * 37), g_left, Vector3(0.5, 2.4, 0.5), Color(0.16, 0.42, 0.22), false, false, s_val
		)
		MapArchBuilder.add_scenic_prop(
			arch, "PerimeterTreeE_%d" % t_idx, Vector3(28.5 + float((t_idx + 1) % 3) * 1.8, 0.0, tree_z - 3.0), float(t_idx * 53), g_right, Vector3(0.5, 2.4, 0.5), Color(0.18, 0.44, 0.22), false, false, s_val
		)
		tree_z -= 13.5
		t_idx += 1


func _build_police_facade_accents(arch: Node3D, station_center_z: float) -> void:
	_footprint_exclusions.append(Rect2(-8.5, station_center_z - 7.0, 17.0, 15.0))
	var front_z: float = station_center_z + 6.0
	var p_root: Node3D = Node3D.new()
	p_root.name = "PolicePrecinctFacade"
	p_root.position = Vector3(0.0, 0.0, front_z)
	arch.add_child(p_root)

	MapArchBuilder.add_architectural_wall_plaque(
		p_root,
		"PoliceNeonHeader",
		Vector3(0.0, 3.55, 0.22),
		0.0,
		Vector2(3.6, 0.58),
		"POLICE",
		Color(0.52, 0.86, 1.0),
		0.0068
	)

	var red_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(1.0, 0.16, 0.18), 0.2, 0.1, Color(1.0, 0.12, 0.14), 2.8)
	var blue_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.48, 1.0), 0.2, 0.1, Color(0.14, 0.44, 1.0), 2.8)
	var mount_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.14, 0.17, 0.22), 0.5, 0.7)

	MapArchBuilder.add_static_box(p_root, "BeaconBaseRed", Vector3(-2.5, 3.45, 0.18), Vector3(0.32, 0.22, 0.16), mount_mat, false)
	MapArchBuilder.add_static_box(p_root, "BeaconLensRed", Vector3(-2.5, 3.45, 0.28), Vector3(0.22, 0.16, 0.12), red_mat, false)
	var r_light: OmniLight3D = OmniLight3D.new()
	r_light.position = Vector3(-2.5, 3.35, 0.55)
	r_light.light_color = Color(1.0, 0.18, 0.20)
	r_light.light_energy = 1.15
	r_light.omni_range = 7.5
	p_root.add_child(r_light)

	MapArchBuilder.add_static_box(p_root, "BeaconBaseBlue", Vector3(2.5, 3.45, 0.18), Vector3(0.32, 0.22, 0.16), mount_mat, false)
	MapArchBuilder.add_static_box(p_root, "BeaconLensBlue", Vector3(2.5, 3.45, 0.28), Vector3(0.22, 0.16, 0.12), blue_mat, false)
	var b_light: OmniLight3D = OmniLight3D.new()
	b_light.position = Vector3(2.5, 3.35, 0.55)
	b_light.light_color = Color(0.20, 0.52, 1.0)
	b_light.light_energy = 1.15
	b_light.omni_range = 7.5
	p_root.add_child(b_light)

	MapArchBuilder.add_scenic_prop(p_root, "PrecinctPineW", Vector3(-9.2, 0.0, -1.5), 12.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)
	MapArchBuilder.add_scenic_prop(p_root, "PrecinctPineE", Vector3(9.2, 0.0, -1.5), -18.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)


func _build_suburban_house_shell(
	arch: Node3D,
	house_name: String,
	center: Vector3,
	face_east: bool,
	wall_color: Color,
	drawer_loot: PackedStringArray = PackedStringArray(["debit_card", "gold_ring"]),
	cabinet_loot: PackedStringArray = PackedStringArray(["gold_watch", "cash_bundle"])
) -> void:
	_footprint_exclusions.append(Rect2(center.x - 6.8, center.z - 5.8, 13.6, 11.6))

	var h_root: Node3D = Node3D.new()
	h_root.name = house_name
	h_root.position = center
	arch.add_child(h_root)

	var front_sign: float = 1.0 if face_east else -1.0
	var back_dir: float = -front_sign

	var wall_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("plaster_siding.png", wall_color.lightened(0.14), 0.45, 0.86, 0.02)
	var floor_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("wood_planks.png", Color(0.62, 0.46, 0.32), 0.55, 0.82, 0.04)
	var roof_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("roof_shingles.png", Color(0.34, 0.22, 0.20), 0.42, 0.88, 0.03)
	var brick_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("brick_wall.png", Color(0.68, 0.38, 0.32), 0.55, 0.88, 0.02)
	var trim_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("wood_planks.png", Color(0.86, 0.84, 0.78), 0.80, 0.78, 0.04)
	var rug_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("fabric_rug.png", Color(0.56, 0.28, 0.24), 0.75, 0.92, 0.0)
	var stone_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.52, 0.54, 0.58), 0.55, 0.86, 0.04)

	MapArchBuilder.add_static_box(h_root, "HouseFloor", Vector3(0.0, 0.02, 0.0), Vector3(10.0, 0.04, 9.0), floor_mat, false)
	MapArchBuilder.add_static_box(h_root, "LivingRug", Vector3(front_sign * 1.8, 0.032, 1.8), Vector3(2.8, 0.015, 2.2), rug_mat, false)
	MapArchBuilder.add_static_box(h_root, "HouseRoof", Vector3(0.0, 3.68, 0.0), Vector3(10.4, 0.24, 9.4), roof_mat, true, false)

	MapArchBuilder.add_pitched_gable_roof(
		h_root, "Suburban", 3.80, 11.0, 1.85, 9.9, roof_mat, trim_mat, brick_mat, Vector2(back_dir * 2.8, -2.2)
	)

	MapArchBuilder.add_static_box(h_root, "WallNorth", Vector3(0.0, 1.8, -4.5), Vector3(10.0, 3.6, 0.3), wall_mat, true)
	MapArchBuilder.add_wall_with_window_x(
		h_root, "WallSouthWin", Vector3(0.0, 0.0, 4.5), 10.0, 3.6, 0.3, 0.0, 1.54, 0.24, 1.66, wall_mat
	)
	MapArchBuilder.add_window_frame_trim_x(h_root, "SouthWinTrim", Vector3(0.0, 0.0, 4.5), 0.0, 1.54, 0.24, 1.66, 0.3, trim_mat)

	if face_east:
		MapArchBuilder.add_static_box(h_root, "WallWest", Vector3(-5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallEastFront", Vector3(5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.32, 2.28, wall_mat)
		MapArchBuilder.add_door_frame_trim_z(h_root, "FrontDoorTrim", Vector3(5.0, 0.0, 0.0), 0.0, 1.32, 2.28, 0.3, trim_mat)
	else:
		MapArchBuilder.add_static_box(h_root, "WallEast", Vector3(5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallWestFront", Vector3(-5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.32, 2.28, wall_mat)
		MapArchBuilder.add_door_frame_trim_z(h_root, "FrontDoorTrim", Vector3(-5.0, 0.0, 0.0), 0.0, 1.32, 2.28, 0.3, trim_mat)

	MapArchBuilder.add_static_box(h_root, "BaseboardNorth", Vector3(0.0, 0.16, -4.66), Vector3(10.2, 0.32, 0.08), stone_mat, false)
	MapArchBuilder.add_static_box(h_root, "PorchStep", Vector3(front_sign * 5.75, 0.025, 0.0), Vector3(1.4, 0.05, 2.4), stone_mat, false)
	MapArchBuilder.add_static_box(h_root, "PorchCanopy", Vector3(front_sign * 5.65, 2.62, 0.0), Vector3(1.2, 0.12, 2.3), trim_mat, false)
	var lantern_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(1.0, 0.86, 0.56), 0.25, 0.1, Color(1.0, 0.80, 0.42), 2.2)
	MapArchBuilder.add_static_box(h_root, "PorchLanternBulb", Vector3(front_sign * 5.22, 2.35, 1.05), Vector3(0.14, 0.22, 0.14), lantern_mat, false)
	var porch_light: OmniLight3D = OmniLight3D.new()
	porch_light.position = Vector3(front_sign * 5.55, 2.30, 1.05)
	porch_light.light_color = Color(1.0, 0.84, 0.56)
	porch_light.light_energy = 0.72
	porch_light.omni_range = 5.8
	h_root.add_child(porch_light)

	MapArchBuilder.add_static_box(h_root, "InteriorHalfWall", Vector3(back_dir * 4.05, 0.62, 0.25), Vector3(1.65, 1.24, 0.20), wall_mat, true)
	MapArchBuilder.add_static_box(h_root, "HalfWallCap", Vector3(back_dir * 4.05, 1.26, 0.25), Vector3(1.72, 0.06, 0.26), trim_mat, false)

	MapArchBuilder.add_furniture_prop(
		h_root, "SingleBed", Vector3(back_dir * 3.2, 0.0, -2.6), 0.0, "res://assets/models/props/bed_single.glb", Vector3(1.15, 0.65, 2.05), Color(0.36, 0.44, 0.62)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "StudyDesk", Vector3(0.2, 0.0, -3.4), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.42, 0.28, 0.16)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "ApplianceCounter", Vector3(back_dir * 2.4, 0.0, 2.2), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.38, 0.26, 0.16)
	)

	MapArchBuilder.add_furniture_prop(
		h_root, "KitchenFridge", Vector3(back_dir * 4.15, 0.0, 3.55), front_sign * 90.0, "res://assets/models/props/kitchen_fridge.glb", Vector3(0.84, 1.82, 0.80), Color(0.80, 0.84, 0.88)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "LivingSofa", Vector3(front_sign * 2.35, 0.0, 2.85), 180.0, "res://assets/models/props/sofa_couch.glb", Vector3(1.75, 0.84, 0.82), Color(0.34, 0.46, 0.56)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "CornerFloorLamp", Vector3(front_sign * 4.15, 0.0, -3.65), 0.0, "res://assets/models/props/floor_lamp.glb", Vector3(0.42, 1.62, 0.42), Color(0.95, 0.82, 0.52)
	)
	MapArchBuilder.add_framed_wall_art(h_root, "NorthWallArt", Vector3(0.2, 2.05, -4.32), 0.0, Vector2(1.25, 0.82), Color(0.24, 0.42, 0.58), Color(0.92, 0.68, 0.32))
	MapArchBuilder.add_framed_wall_art(h_root, "BackWallArt", Vector3(back_dir * 4.82, 2.05, -2.4), front_sign * 90.0, Vector2(1.10, 0.76), Color(0.36, 0.52, 0.38), Color(0.86, 0.78, 0.52))

	var warm_lamp: OmniLight3D = OmniLight3D.new()
	warm_lamp.name = "InteriorRoomLight"
	warm_lamp.position = Vector3(front_sign * 2.2, 2.85, -1.2)
	warm_lamp.light_color = Color(1.0, 0.84, 0.56)
	warm_lamp.light_energy = 0.92
	warm_lamp.omni_range = 9.5
	h_root.add_child(warm_lamp)

	# Wave 5 Deep Simulation Props: Searchable Drawer Desk, Kitchen Cabinet, Room Light Switch, & Backyard AC Unit!
	var interior_world_aabb: AABB = AABB(center + Vector3(-4.85, -0.2, -4.35), Vector3(9.7, 3.8, 8.7))
	_spawn_wave5_interactable(
		h_root,
		"res://entities/interactables/searchable_container_3d.tscn",
		"res://entities/interactables/searchable_container_3d.gd",
		"HallDrawerDesk",
		Vector3(front_sign * 4.25, 0.0, -1.85),
		-front_sign * 90.0,
		{"container_style": "drawer_desk", "contained_item_ids": drawer_loot},
		Vector3(1.25, 0.82, 0.68)
	)
	_spawn_wave5_interactable(
		h_root,
		"res://entities/interactables/searchable_container_3d.tscn",
		"res://entities/interactables/searchable_container_3d.gd",
		"KitchenCabinet",
		Vector3(back_dir * 2.25, 0.0, 3.82),
		180.0,
		{"container_style": "kitchen_cabinet", "contained_item_ids": cabinet_loot},
		Vector3(1.28, 0.92, 0.65)
	)
	var sw_node: Node3D = _spawn_wave5_interactable(
		h_root,
		"res://entities/interactables/light_switch_3d.tscn",
		"res://entities/interactables/light_switch_3d.gd",
		"RoomLightSwitch",
		Vector3(front_sign * 4.82, 1.32, 0.95),
		-front_sign * 90.0
	)
	_configure_light_zone_world_aabb(sw_node, interior_world_aabb)

	_spawn_wave5_interactable(
		h_root,
		"res://entities/interactables/ac_unit_3d.tscn",
		"res://entities/interactables/ac_unit_3d.gd",
		"BackyardACUnit",
		Vector3(back_dir * 2.1, 0.0, -5.05),
		180.0,
		{"house_interior_aabb_world": interior_world_aabb},
		Vector3(0.95, 0.85, 0.52)
	)

	MapArchBuilder.add_scenic_prop(
		h_root, "StreetMailbox", Vector3(front_sign * 8.1, 0.0, -1.8), -front_sign * 90.0, "res://assets/models/props/street_mailbox.glb", Vector3(0.38, 1.15, 0.38), Color(0.22, 0.38, 0.68), true, true
	)
	MapArchBuilder.add_scenic_prop(
		h_root, "YardTrashBin", Vector3(front_sign * 5.55, 0.0, -3.7), 0.0, "res://assets/models/props/trash_bin.glb", Vector3(0.52, 0.95, 0.52), Color(0.24, 0.32, 0.26), true, true
	)
	MapArchBuilder.add_scenic_prop(
		h_root, "BackyardOak", Vector3(back_dir * 7.6, 0.0, -2.8), 25.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.20, 0.46, 0.24), true, true
	)
	for pf_i: int in range(5):
		var fx: float = -3.8 + float(pf_i) * 1.9
		MapArchBuilder.add_static_box(h_root, "PicketPostN_%d" % pf_i, Vector3(fx, 0.42, -5.8), Vector3(0.12, 0.84, 0.12), trim_mat, false)
	MapArchBuilder.add_static_box(h_root, "PicketRailN", Vector3(0.0, 0.55, -5.8), Vector3(7.8, 0.08, 0.06), trim_mat, false)


func _build_rich_villa_shell(
	arch: Node3D,
	villa_name: String,
	center: Vector3,
	face_east: bool,
	pin_code: String = "4826",
	safe_combo: PackedInt32Array = PackedInt32Array([24, 68, 15]),
	safe_loot: PackedStringArray = PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"])
) -> void:
	_footprint_exclusions.append(Rect2(center.x - 8.2, center.z - 13.0, 16.4, 19.6))

	var v_root: Node3D = Node3D.new()
	v_root.name = villa_name
	v_root.position = center
	arch.add_child(v_root)

	var front_sign: float = 1.0 if face_east else -1.0
	var vault_side: float = -front_sign

	var marble_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("plaster_siding.png", Color(0.84, 0.81, 0.76), 0.40, 0.68, 0.08)
	var stone_brick_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("brick_wall.png", Color(0.62, 0.58, 0.54), 0.46, 0.82, 0.05)
	var roof_slate_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("roof_shingles.png", Color(0.20, 0.24, 0.32), 0.38, 0.82, 0.10)
	var gold_trim: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.96, 0.78, 0.22), 0.28, 0.86, Color(0.24, 0.16, 0.03), 0.45
	)
	var floor_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("wood_planks.png", Color(0.42, 0.30, 0.22), 0.48, 0.55, 0.12)
	var rug_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("fabric_rug.png", Color(0.64, 0.18, 0.24), 0.68, 0.90, 0.02)
	var drive_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("asphalt_road.png", Color(0.28, 0.30, 0.35), 0.34, 0.86, 0.05)
	var iron_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.14, 0.16, 0.20), 0.42, 0.78)

	MapArchBuilder.add_static_box(v_root, "VillaFloor", Vector3(0.0, 0.02, 0.0), Vector3(13.0, 0.04, 11.0), floor_mat, false)
	MapArchBuilder.add_static_box(v_root, "FoyerGrandRug", Vector3(front_sign * 3.1, 0.032, 0.0), Vector3(3.6, 0.015, 4.2), rug_mat, false)
	MapArchBuilder.add_static_box(v_root, "VillaRoof", Vector3(0.0, 4.48, 0.0), Vector3(13.5, 0.26, 11.5), roof_slate_mat, true, false)
	MapArchBuilder.add_static_box(v_root, "GoldCornice", Vector3(0.0, 4.34, 0.0), Vector3(13.8, 0.14, 11.8), gold_trim, false)

	MapArchBuilder.add_pitched_gable_roof(
		v_root, "VillaMain", 4.60, 14.0, 2.15, 12.0, roof_slate_mat, gold_trim, stone_brick_mat, Vector2(vault_side * 3.8, -3.0)
	)

	MapArchBuilder.add_static_box(v_root, "WallNorth", Vector3(0.0, 2.2, -5.5), Vector3(13.0, 4.4, 0.34), marble_mat, true)
	MapArchBuilder.add_wall_with_window_x(
		v_root, "WallSouthWin", Vector3(0.0, 0.0, 5.5), 13.0, 4.4, 0.34, 0.0, 1.54, 0.24, 1.66, marble_mat
	)
	MapArchBuilder.add_window_frame_trim_x(v_root, "VillaWinTrim", Vector3(0.0, 0.0, 5.5), 0.0, 1.54, 0.24, 1.66, 0.34, stone_brick_mat)

	MapArchBuilder.add_wall_with_doorway_z(v_root, "InteriorVaultPartition", Vector3(0.0, 0.0, 0.0), 11.0, 4.4, 0.28, 0.0, 2.4, 2.9, marble_mat)
	MapArchBuilder.add_door_frame_trim_z(v_root, "VaultArchTrim", Vector3(0.0, 0.0, 0.0), 0.0, 2.4, 2.9, 0.28, gold_trim)

	var garage_z: float = -9.2
	if face_east:
		MapArchBuilder.add_static_box(v_root, "WallWestBack", Vector3(-6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallEastEntry", Vector3(6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.34, 2.30, marble_mat)
		MapArchBuilder.add_door_frame_trim_z(v_root, "VillaEntryTrim", Vector3(6.5, 0.0, 0.0), 0.0, 1.34, 2.30, 0.34, gold_trim)
		MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(6.5, 0.015, garage_z), Vector3(14.0, 0.03, 5.6), drive_mat, false)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(3.2, 3.5, garage_z), Vector3(7.0, 0.26, 6.2), roof_slate_mat, true, false)
		MapArchBuilder.add_static_box(v_root, "GarageBackW", Vector3(-0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageCornerPillar", Vector3(6.45, 1.7, garage_z + 2.85), Vector3(0.42, 3.4, 0.42), stone_brick_mat, true)
	else:
		MapArchBuilder.add_static_box(v_root, "WallEastBack", Vector3(6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallWestEntry", Vector3(-6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.34, 2.30, marble_mat)
		MapArchBuilder.add_door_frame_trim_z(v_root, "VillaEntryTrim", Vector3(-6.5, 0.0, 0.0), 0.0, 1.34, 2.30, 0.34, gold_trim)
		MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(-6.5, 0.015, garage_z), Vector3(14.0, 0.03, 5.6), drive_mat, false)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(-3.2, 3.5, garage_z), Vector3(7.0, 0.26, 6.2), roof_slate_mat, true, false)
		MapArchBuilder.add_static_box(v_root, "GarageBackE", Vector3(0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(-3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageCornerPillar", Vector3(-6.45, 1.7, garage_z + 2.85), Vector3(0.42, 3.4, 0.42), stone_brick_mat, true)

	MapArchBuilder.add_static_box(v_root, "EntryPorchSlab", Vector3(front_sign * 7.25, 0.025, 0.0), Vector3(1.5, 0.05, 3.2), stone_brick_mat, false)
	MapArchBuilder.add_static_box(v_root, "EntryCanopy", Vector3(front_sign * 7.15, 2.85, 0.0), Vector3(1.3, 0.16, 3.0), marble_mat, false)
	for sz_sconce: float in [-1.45, 1.45]:
		var sc_light: OmniLight3D = OmniLight3D.new()
		sc_light.position = Vector3(front_sign * 6.95, 2.45, sz_sconce)
		sc_light.light_color = Color(1.0, 0.86, 0.58)
		sc_light.light_energy = 0.65
		sc_light.omni_range = 5.5
		v_root.add_child(sc_light)

	MapArchBuilder.add_furniture_prop(
		v_root, "ExecutiveVaultDesk", Vector3(vault_side * 4.2, 0.0, 0.0), 90.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.36, 0.22, 0.14)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "MediaConsoleDesk", Vector3(-vault_side * 2.2, 0.0, 3.4), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.32, 0.22, 0.15)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "MasterBed", Vector3(-vault_side * 3.8, 0.0, -3.5), 0.0, "res://assets/models/props/bed_single.glb", Vector3(1.15, 0.65, 2.05), Color(0.52, 0.18, 0.24)
	)

	MapArchBuilder.add_furniture_prop(
		v_root, "LuxurySofa", Vector3(-vault_side * 4.75, 0.0, 2.6), front_sign * 90.0, "res://assets/models/props/sofa_couch.glb", Vector3(1.85, 0.85, 0.85), Color(0.52, 0.18, 0.22)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "VillaFridge", Vector3(-vault_side * 5.5, 0.0, -4.4), front_sign * 90.0, "res://assets/models/props/kitchen_fridge.glb", Vector3(0.85, 1.85, 0.82), Color(0.24, 0.26, 0.30)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "VaultFloorLamp", Vector3(vault_side * 5.4, 0.0, 4.3), 0.0, "res://assets/models/props/floor_lamp.glb", Vector3(0.42, 1.65, 0.42), Color(1.0, 0.84, 0.46)
	)
	MapArchBuilder.add_framed_wall_art(v_root, "VaultPainting", Vector3(vault_side * 6.28, 2.35, 0.0), -vault_side * 90.0, Vector2(1.85, 1.15), Color(0.16, 0.22, 0.38), Color(0.95, 0.76, 0.26))
	MapArchBuilder.add_framed_wall_art(v_root, "FoyerPainting", Vector3(-vault_side * 2.5, 2.35, -5.28), 0.0, Vector2(1.65, 1.05), Color(0.42, 0.16, 0.22), Color(0.92, 0.78, 0.38))

	var chandelier: OmniLight3D = OmniLight3D.new()
	chandelier.name = "VillaInteriorChandelier"
	chandelier.position = Vector3(0.0, 3.8, 0.0)
	chandelier.light_color = Color(1.0, 0.90, 0.68)
	chandelier.light_energy = 1.28
	chandelier.omni_range = 12.2
	v_root.add_child(chandelier)

	# Wave 5 + Round 1 Deep Simulation Props: MountedSafe3D, Searchable Drawer & Cabinet, LightSwitch, BreakerBox, AlarmKeypad + Desk PIN Note, ACUnit, & Ceiling SmokeDetector3D!
	var villa_world_aabb: AABB = AABB(center + Vector3(-6.35, -0.2, -5.35), Vector3(12.7, 4.65, 10.7))

	# Structural foyer ceiling beam (`y = 4.00..4.36m` flush under VillaRoof) so SmokeDetector3D is flush-mounted & reachable!
	MapArchBuilder.add_static_box(
		v_root, "VillaCeilingBeam", Vector3(front_sign * 2.8, 4.18, 0.0), Vector3(0.44, 0.36, 10.8), stone_brick_mat, false
	)
	var smoke_node: Node3D = _spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/smoke_detector_3d.tscn",
		"res://entities/interactables/smoke_detector_3d.gd",
		"VillaSmokeDetector",
		Vector3(front_sign * 2.8, 3.98, 0.0),
		0.0,
		{"house_id": villa_name, "house_interior_aabb_world": villa_world_aabb}
	)
	if smoke_node == null:
		MapArchBuilder.add_scenic_prop(
			v_root, "VillaSmokeDetector", Vector3(front_sign * 2.8, 3.98, 0.0), 0.0,
			"res://assets/models/props/smoke_detector.glb", Vector3(0.28, 0.10, 0.28), Color(0.88, 0.90, 0.94), false, false
		)

	_spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/mounted_safe_3d.tscn",
		"res://entities/interactables/mounted_safe_3d.gd",
		"VillaMountedSafe",
		Vector3(vault_side * 5.65, 0.0, -1.65),
		-vault_side * 90.0,
		{"combo_digits": safe_combo, "contained_item_ids": safe_loot},
		Vector3(0.88, 1.05, 0.82)
	)
	_spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/searchable_container_3d.tscn",
		"res://entities/interactables/searchable_container_3d.gd",
		"VillaDrawerDesk",
		Vector3(-vault_side * 1.65, 0.0, -4.65),
		0.0,
		{"container_style": "drawer_desk", "contained_item_ids": PackedStringArray(["gold_card", "arcade_voucher"])},
		Vector3(1.28, 0.82, 0.68)
	)
	_spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/searchable_container_3d.tscn",
		"res://entities/interactables/searchable_container_3d.gd",
		"VillaKitchenCabinet",
		Vector3(-vault_side * 5.65, 0.0, -2.25),
		front_sign * 90.0,
		{"container_style": "kitchen_cabinet", "contained_item_ids": PackedStringArray(["gold_ring", "debit_card"])},
		Vector3(1.28, 0.92, 0.65)
	)

	var v_switch: Node3D = _spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/light_switch_3d.tscn",
		"res://entities/interactables/light_switch_3d.gd",
		"VillaLightSwitch",
		Vector3(front_sign * 6.28, 1.35, -1.15),
		-front_sign * 90.0
	)
	_configure_light_zone_world_aabb(v_switch, villa_world_aabb)

	var v_breaker: Node3D = _spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/breaker_box_3d.tscn",
		"res://entities/interactables/breaker_box_3d.gd",
		"VillaBreakerBox",
		Vector3(front_sign * 6.70, 1.45, -4.25),
		front_sign * 90.0
	)
	_configure_light_zone_world_aabb(v_breaker, villa_world_aabb)

	var v_keypad: Node3D = _spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/alarm_keypad_3d.tscn",
		"res://entities/interactables/alarm_keypad_3d.gd",
		"VillaAlarmKeypad",
		Vector3(front_sign * 6.28, 1.42, 1.18),
		-front_sign * 90.0,
		{"pin_code": pin_code, "house_id": villa_name, "monitor_radius": 9.5}
	)

	# Flush Non-Billboard Desk AlarmCodeNote lying flat on VillaDrawerDesk tabletop (`y = 0.77m`)!
	var pin_note: StaticBody3D = AlarmNoteScript.new()
	pin_note.name = "AlarmCodeNote"
	pin_note.position = Vector3(-vault_side * 1.65, 0.77, -4.65)
	v_root.add_child(pin_note)
	pin_note.call("setup_note", villa_name, pin_code, v_keypad)

	_spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/ac_unit_3d.tscn",
		"res://entities/interactables/ac_unit_3d.gd",
		"VillaACUnit",
		Vector3(vault_side * 3.2, 0.0, -6.10),
		180.0,
		{"house_interior_aabb_world": villa_world_aabb},
		Vector3(0.95, 0.85, 0.52)
	)

	for fz: float in [2.6, 4.8]:
		MapArchBuilder.add_static_box(v_root, "WroughtPost_%s" % str(fz), Vector3(front_sign * 8.6, 0.65, fz), Vector3(0.28, 1.3, 0.28), stone_brick_mat, false)
	MapArchBuilder.add_static_box(v_root, "WroughtRail", Vector3(front_sign * 8.6, 0.95, 3.7), Vector3(0.08, 0.12, 2.2), iron_mat, false)
	MapArchBuilder.add_scenic_prop(
		v_root, "VillaMailbox", Vector3(front_sign * 9.8, 0.0, 2.4), -front_sign * 90.0, "res://assets/models/props/street_mailbox.glb", Vector3(0.38, 1.15, 0.38), Color(0.18, 0.20, 0.26), true, true
	)
	MapArchBuilder.add_scenic_prop(
		v_root, "VillaGardenPine", Vector3(vault_side * 8.4, 0.0, 2.5), 15.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.4, 0.5), Color(0.16, 0.42, 0.22), true, true, 1.15
	)


func _build_suburb_01_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -60.0, -38.0, 54.0)
	_build_police_facade_accents(arch, -46.0)

	_build_suburban_house_shell(
		arch, "SuburbanHouse_01_Shell", Vector3(-16.0, 0.0, 27.0), true, Color(0.46, 0.52, 0.60),
		PackedStringArray(["debit_card", "gold_ring"]), PackedStringArray(["gold_watch", "cash_bundle"])
	)
	_build_suburban_house_shell(
		arch, "SuburbanHouse_02_Shell", Vector3(16.0, 0.0, 27.0), false, Color(0.56, 0.48, 0.40),
		PackedStringArray(["arcade_voucher", "gold_ring"]), PackedStringArray(["debit_card", "gold_watch"])
	)
	_build_suburban_house_shell(
		arch, "SuburbanHouse_03_Shell", Vector3(-16.0, 0.0, 8.0), true, Color(0.44, 0.55, 0.48),
		PackedStringArray(["debit_card", "arcade_voucher"]), PackedStringArray(["gold_ring", "cash_bundle"])
	)

	_build_rich_villa_shell(
		arch, "RichHouse_01_East_Shell", Vector3(19.0, 0.0, 6.0), false, "4826",
		PackedInt32Array([24, 68, 15]), PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"])
	)
	_build_rich_villa_shell(
		arch, "RichHouse_02_West_Shell", Vector3(-19.0, 0.0, -14.0), true, "7391",
		PackedInt32Array([42, 15, 80]), PackedStringArray(["gold_card", "black_card", "cash_bundle"])
	)

	MapArchBuilder.add_scenic_prop(arch, "LotPine_SW", Vector3(-13.5, 0.0, 39.0), 10.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotOak_SE", Vector3(13.5, 0.0, 38.5), -20.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.20, 0.46, 0.24), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotPine_MidE", Vector3(15.0, 0.0, 18.0), 32.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotOak_NorthE", Vector3(14.5, 0.0, -16.0), -14.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.20, 0.46, 0.24), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotPine_NorthW", Vector3(-13.0, 0.0, -31.0), 22.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)

	MapArchBuilder.populate_lawn_grass_multimesh(
		arch, "DistrictWindGrass", Rect2(-26.8, -36.5, 53.6, 85.5), _footprint_exclusions, 1550, 101, 7.9
	)


func _build_mansion_district_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -62.0, -39.5, 54.0)
	_build_police_facade_accents(arch, -48.0)

	_build_rich_villa_shell(
		arch, "Mansion_East_A_Shell", Vector3(19.0, 0.0, 22.0), false, "5194",
		PackedInt32Array([30, 75, 12]), PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"])
	)
	_build_rich_villa_shell(
		arch, "Mansion_West_B_Shell", Vector3(-19.0, 0.0, 18.0), true, "8642",
		PackedInt32Array([18, 64, 36]), PackedStringArray(["black_card", "gold_card", "cash_bundle"])
	)
	_build_rich_villa_shell(
		arch, "Mansion_East_C_Shell", Vector3(19.0, 0.0, -8.0), false, "9037",
		PackedInt32Array([55, 20, 88]), PackedStringArray(["black_card", "crypto_wallet", "gold_card"])
	)

	MapArchBuilder.add_scenic_prop(arch, "BoulevardPine1", Vector3(-13.5, 0.0, 35.0), 15.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true, 1.15)
	MapArchBuilder.add_scenic_prop(arch, "BoulevardOak2", Vector3(13.5, 0.0, 36.0), -25.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.20, 0.46, 0.24), true, true, 1.15)
	MapArchBuilder.add_scenic_prop(arch, "BoulevardPine3", Vector3(-14.5, 0.0, -24.0), 40.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true, 1.15)

	MapArchBuilder.populate_lawn_grass_multimesh(
		arch, "DistrictWindGrass", Rect2(-26.8, -37.5, 53.6, 86.5), _footprint_exclusions, 1550, 202, 7.9
	)


func _build_secret_vault_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -62.0, -39.5, 52.0)
	_build_police_facade_accents(arch, -48.0)

	_footprint_exclusions.append(Rect2(-17.0, -9.0, 34.0, 26.0))

	var steel_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.24, 0.28, 0.35), 0.35, 0.45, 0.72)
	var floor_vault_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.32, 0.35, 0.42), 0.30, 0.55, 0.28)
	var gold_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(1.0, 0.80, 0.18), 0.20, 0.92, Color(0.32, 0.22, 0.03), 0.75
	)

	var vault: Node3D = Node3D.new()
	vault.name = "SecretVaultComplex"
	vault.position = Vector3(0.0, 0.0, 4.0)
	arch.add_child(vault)

	MapArchBuilder.add_static_box(vault, "VaultFloor", Vector3(0.0, 0.02, 0.0), Vector3(31.8, 0.04, 23.8), floor_vault_mat, false)
	MapArchBuilder.add_static_box(vault, "VaultRoof", Vector3(0.0, 5.2, 0.0), Vector3(32.4, 0.5, 24.4), steel_mat, true, false)
	MapArchBuilder.add_static_box(vault, "VaultCornice", Vector3(0.0, 5.52, 0.0), Vector3(32.8, 0.18, 24.8), gold_mat, false)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultSouthFront", Vector3(0.0, 0.0, 12.0), 32.0, 5.0, 0.45, 0.0, 1.4, 2.3, steel_mat)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultNorthExit", Vector3(0.0, 0.0, -12.0), 32.0, 5.0, 0.45, 0.0, 1.4, 2.3, steel_mat)
	MapArchBuilder.add_static_box(vault, "VaultWestWall", Vector3(-16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultEastWall", Vector3(16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultGoldPillarL", Vector3(-6.0, 2.5, 0.0), Vector3(1.2, 5.0, 1.2), gold_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultGoldPillarR", Vector3(6.0, 2.5, 0.0), Vector3(1.2, 5.0, 1.2), gold_mat, true)

	MapArchBuilder.add_architectural_wall_plaque(
		vault, "VaultFasciaSign", Vector3(0.0, 3.65, 12.26), 0.0, Vector2(5.4, 0.56), "FEDERAL BULLION VAULT", Color(1.0, 0.84, 0.28), 0.0062
	)

	MapArchBuilder.add_furniture_prop(
		vault, "VaultTableWest", Vector3(-2.8, 0.0, 3.0), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.24, 0.28, 0.35)
	)
	MapArchBuilder.add_furniture_prop(
		vault, "VaultTableEast", Vector3(2.8, 0.0, 3.0), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.24, 0.28, 0.35)
	)
	MapArchBuilder.add_furniture_prop(
		vault, "VaultTableCenter", Vector3(0.0, 0.0, 5.2), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.24, 0.28, 0.35)
	)

	var vault_world_aabb: AABB = AABB(Vector3(-15.7, -0.2, -7.7), Vector3(31.4, 5.2, 23.4))
	_spawn_wave5_interactable(
		vault, "res://entities/interactables/mounted_safe_3d.tscn", "res://entities/interactables/mounted_safe_3d.gd",
		"VaultMountedSafeWest", Vector3(-14.9, 0.0, 0.0), 90.0,
		{"combo_digits": PackedInt32Array([10, 50, 90]), "contained_item_ids": PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"])},
		Vector3(0.88, 1.05, 0.82)
	)
	_spawn_wave5_interactable(
		vault, "res://entities/interactables/mounted_safe_3d.tscn", "res://entities/interactables/mounted_safe_3d.gd",
		"VaultMountedSafeEast", Vector3(14.9, 0.0, 0.0), -90.0,
		{"combo_digits": PackedInt32Array([77, 33, 11]), "contained_item_ids": PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"])},
		Vector3(0.88, 1.05, 0.82)
	)
	var vb_node: Node3D = _spawn_wave5_interactable(
		vault, "res://entities/interactables/breaker_box_3d.tscn", "res://entities/interactables/breaker_box_3d.gd",
		"VaultBreakerBox", Vector3(-16.25, 1.45, 9.0), -90.0
	)
	_configure_light_zone_world_aabb(vb_node, vault_world_aabb)

	for lp: Vector3 in [Vector3(0.0, 4.9, 0.0), Vector3(-9.0, 4.9, 0.0), Vector3(9.0, 4.9, 0.0)]:
		MapArchBuilder.add_hanging_industrial_lamp(vault, "VaultSpotlight_%s" % str(lp.x), lp, 0.85, Color(1.0, 0.86, 0.48), 2.5, 16.0, 58.0)

	MapArchBuilder.populate_lawn_grass_multimesh(
		arch, "DistrictWindGrass", Rect2(-26.8, -37.5, 53.6, 85.0), _footprint_exclusions, 900, 303, 7.9
	)


func _build_district_navigation_region() -> void:
	if get_node_or_null("DistrictNavRegion") != null:
		return

	var blocked_rects: Array[Rect2] = _collect_nav_obstacle_rects()
	var x_min: float = -26.5
	var z_min: float = -52.5
	var step: float = 0.5
	var cols: int = 106
	var rows: int = 204

	var walkable: PackedByteArray = PackedByteArray()
	walkable.resize(cols * rows)
	for r: int in range(rows):
		var cz: float = z_min + (float(r) + 0.5) * step
		for c: int in range(cols):
			var cx: float = x_min + (float(c) + 0.5) * step
			var pt: Vector2 = Vector2(cx, cz)
			var is_blocked: bool = false
			for rect: Rect2 in blocked_rects:
				if rect.has_point(pt):
					is_blocked = true
					break
			walkable[r * cols + c] = 0 if is_blocked else 1

	var verts: PackedVector3Array = PackedVector3Array()
	var nav_mesh: NavigationMesh = NavigationMesh.new()
	nav_mesh.agent_radius = 0.32
	nav_mesh.agent_height = 1.75

	var v_Cols: int = cols + 1
	var vert_index_map: PackedInt32Array = PackedInt32Array()
	vert_index_map.resize(v_Cols * (rows + 1))
	vert_index_map.fill(-1)
	var polys: Array[PackedInt32Array] = []

	for r: int in range(rows):
		for c: int in range(cols):
			if walkable[r * cols + c] == 0:
				continue
			var idx00: int = _get_or_create_nav_vert(vert_index_map, verts, v_Cols, c, r, x_min, z_min, step)
			var idx10: int = _get_or_create_nav_vert(vert_index_map, verts, v_Cols, c + 1, r, x_min, z_min, step)
			var idx11: int = _get_or_create_nav_vert(vert_index_map, verts, v_Cols, c + 1, r + 1, x_min, z_min, step)
			var idx01: int = _get_or_create_nav_vert(vert_index_map, verts, v_Cols, c, r + 1, x_min, z_min, step)
			polys.append(PackedInt32Array([idx00, idx01, idx11, idx10]))

	nav_mesh.set_vertices(verts)
	for poly: PackedInt32Array in polys:
		nav_mesh.add_polygon(poly)
	var nav_region: NavigationRegion3D = NavigationRegion3D.new()
	nav_region.name = "DistrictNavRegion"
	nav_region.navigation_mesh = nav_mesh
	add_child(nav_region)


func _get_or_create_nav_vert(
	index_map: PackedInt32Array,
	verts: PackedVector3Array,
	v_cols: int,
	gx: int,
	gz: int,
	x_min: float,
	z_min: float,
	step: float
) -> int:
	var key: int = gz * v_cols + gx
	var existing: int = index_map[key]
	if existing >= 0:
		return existing
	var new_idx: int = verts.size()
	verts.append(Vector3(x_min + float(gx) * step, 0.05, z_min + float(gz) * step))
	index_map[key] = new_idx
	return new_idx


func _collect_nav_obstacle_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var margin: float = 0.16

	if is_inside_tree() and get_tree() != null:
		for obs: Node in get_tree().get_nodes_in_group("nav_wall_obstacle"):
			if not (obs is Node3D) or not is_ancestor_of(obs):
				continue
			var n3d: Node3D = obs as Node3D
			var bsize: Vector3 = n3d.get_meta("nav_box_size", Vector3.ONE) as Vector3
			var gpos: Vector3 = n3d.global_position
			var rot_y: float = absf(fmod(absf(n3d.global_rotation_degrees.y), 180.0))
			var sx: float = bsize.z if (rot_y > 45.0 and rot_y < 135.0) else bsize.x
			var sz: float = bsize.x if (rot_y > 45.0 and rot_y < 135.0) else bsize.z
			rects.append(Rect2(
				gpos.x - sx * 0.5 - margin,
				gpos.z - sz * 0.5 - margin,
				sx + margin * 2.0,
				sz + margin * 2.0
			))

	var pd: Node3D = get_node_or_null("PoliceStation") as Node3D
	if pd != null:
		_collect_static_wall_shapes_recursive(pd, rects, margin)

	return rects


func _collect_static_wall_shapes_recursive(node: Node, out_rects: Array[Rect2], margin: float) -> void:
	if node is StaticBody3D:
		var sb: StaticBody3D = node as StaticBody3D
		if (sb.collision_layer & 1) != 0:
			for child: Node in sb.get_children():
				if child is CollisionShape3D:
					var cs: CollisionShape3D = child as CollisionShape3D
					if cs.shape is BoxShape3D and not cs.disabled:
						var box: BoxShape3D = cs.shape as BoxShape3D
						var cpos: Vector3 = cs.global_position
						var top_y: float = cpos.y + box.size.y * 0.5
						var bot_y: float = cpos.y - box.size.y * 0.5
						if box.size.y >= 0.5 and bot_y < 1.5 and top_y > 0.4:
							out_rects.append(Rect2(
								cpos.x - box.size.x * 0.5 - margin,
								cpos.z - box.size.z * 0.5 - margin,
								box.size.x + margin * 2.0,
								box.size.z + margin * 2.0
							))
	for ch: Node in node.get_children():
		_collect_static_wall_shapes_recursive(ch, out_rects, margin)


func _check_and_trigger_insider_intel() -> void:
	if _insider_intel_triggered or not is_inside_tree():
		return
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null and "has_insider_intel" in gs and bool(gs.get("has_insider_intel")):
		_insider_intel_triggered = true
		var pinged: int = trigger_insider_intel_pings(25.0)
		if pinged > 0 and get_tree() != null:
			get_tree().call_group(
				"hud",
				"show_toast",
				"MẬT BÁO NỘI GIÁN: Đã lộ %d vị trí Két Sắt & Hồ Sơ Mật xuyên tường (25s)!" % pinged,
				false
			)


## Highlights all MountedSafe3D, heavy_safe, and secret_dossier_* locations through walls for `duration_sec` (25s)!
func trigger_insider_intel_pings(duration_sec: float = 25.0) -> int:
	if not is_inside_tree():
		return 0
	var targets: Array[Node3D] = []
	_collect_insider_intel_targets_recursive(self, targets)
	if targets.is_empty():
		return 0

	var intel_mat: StandardMaterial3D = StandardMaterial3D.new()
	intel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	intel_mat.no_depth_test = true
	intel_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	intel_mat.albedo_color = Color(0.24, 0.96, 0.86, 0.62)
	intel_mat.grow = true
	intel_mat.grow_amount = 0.034

	for tgt: Node3D in targets:
		if tgt == null or not is_instance_valid(tgt):
			continue
		tgt.set_meta("ping_highlight_active", true)
		tgt.set_meta("insider_intel_pinged", true)
		if "is_pinged" in tgt:
			tgt.set("is_pinged", true)
		_apply_material_overlay_recursive(tgt, intel_mat)
		if tgt.get_node_or_null("PingHighlight") == null:
			var mk: Node3D = Node3D.new()
			mk.name = "PingHighlight"
			tgt.add_child(mk)

		var weak_t: WeakRef = weakref(tgt)
		get_tree().create_timer(maxf(duration_sec, 0.1)).timeout.connect(func() -> void:
			var ref_obj: Object = weak_t.get_ref()
			if ref_obj is Node3D and is_instance_valid(ref_obj):
				var n3: Node3D = ref_obj as Node3D
				n3.set_meta("ping_highlight_active", false)
				n3.set_meta("insider_intel_pinged", false)
				if "is_pinged" in n3:
					n3.set("is_pinged", false)
				_apply_material_overlay_recursive(n3, null)
				var mk_old: Node = n3.get_node_or_null("PingHighlight")
				if mk_old != null:
					mk_old.queue_free()
		)

	AutoloadBridge.play_sfx_ui(get_tree(), "ping_mark", -2.5)
	return targets.size()


func _collect_insider_intel_targets_recursive(node: Node, out_targets: Array[Node3D]) -> void:
	if node is Node3D:
		var n3: Node3D = node as Node3D
		var is_target: bool = false
		if n3.is_in_group("mounted_safe") or n3.name.contains("MountedSafe"):
			is_target = true
		elif "item_id" in n3:
			var iid: String = str(n3.get("item_id"))
			if iid.begins_with("secret_dossier") or iid == "heavy_safe":
				is_target = true
		if is_target and not out_targets.has(n3):
			out_targets.append(n3)
	for ch: Node in node.get_children():
		_collect_insider_intel_targets_recursive(ch, out_targets)


func _apply_material_overlay_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_overlay = mat
	for ch: Node in node.get_children():
		_apply_material_overlay_recursive(ch, mat)
