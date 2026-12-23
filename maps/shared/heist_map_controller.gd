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
	Vector3(-1.15, 0.25, 5.85),
	Vector3(1.15, 0.25, 5.85),
	Vector3(3.15, 0.25, 3.85),
	Vector3(-3.15, 0.25, 3.85),
]

@onready var team_van: TeamVan3D = get_node_or_null("TeamVan3D") as TeamVan3D
var _cargo_saved_on_exit: bool = false
var _footprint_exclusions: Array[Rect2] = []
var _last_sky_progress: float = -1.0
var _insider_intel_triggered: bool = false


func _ready() -> void:
	MapArchBuilder.register_tree_exit_cleanup(get_tree())
	add_to_group("heist_map")
	_footprint_exclusions.clear()
	_stamp_scene_house_ids()
	_build_environment_and_architecture()
	_build_district_navigation_region()
	update_sky_for_night_progress(0.0)

	if team_van != null:
		team_van.is_in_hideout = false
		if not team_van.early_retreat_pressed.is_connected(_on_early_retreat_pressed):
			team_van.early_retreat_pressed.connect(_on_early_retreat_pressed)
	_ensure_mobile_van_terminals_ui()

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

	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null and sm.has_signal("settings_changed"):
		var scb: Callable = Callable(self, "_on_settings_changed")
		if not sm.is_connected("settings_changed", scb):
			sm.connect("settings_changed", scb)
	MapArchBuilder.apply_live_scene_graphics(self)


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
		moon.light_color = Color(0.68, 0.82, 1.0).lerp(Color(1.0, 0.78, 0.48), dawn_t)
		moon.light_energy = lerpf(0.78, 1.06, dawn_t)
		moon.rotation_degrees = Vector3(
			lerpf(-52.0, -24.0, dawn_t),
			lerpf(32.0, -42.0, dawn_t),
			0.0
		)

	var dome: Node3D = get_node_or_null("NightCelestialDome") as Node3D
	if dome != null:
		var moon_disc: MeshInstance3D = dome.get_node_or_null("CelestialMoonDisc") as MeshInstance3D
		if moon_disc != null and moon_disc.material_override is StandardMaterial3D:
			(moon_disc.material_override as StandardMaterial3D).albedo_color = Color(0.94, 0.97, 1.0, 1.0).lerp(Color(1.0, 0.84, 0.62, 0.25), dawn_t)
		var sky_fade: float = clampf(1.0 - dawn_t * 1.15, 0.0, 1.0)
		var corona: MeshInstance3D = dome.get_node_or_null("MoonCoronaHalo") as MeshInstance3D
		if corona != null and corona.material_override is ShaderMaterial:
			(corona.material_override as ShaderMaterial).set_shader_parameter("dawn_fade", sky_fade)
		var stars: MultiMeshInstance3D = dome.get_node_or_null("CelestialStarfield") as MultiMeshInstance3D
		if stars != null and stars.material_override is ShaderMaterial:
			(stars.material_override as ShaderMaterial).set_shader_parameter("dawn_fade", sky_fade)


func _exit_tree() -> void:
	var tree: SceneTree = get_tree()
	var gs: Node = AutoloadBridge.get_autoload(tree, "GameSession") if tree != null else null
	if gs != null and gs.has_signal("night_ended"):
		var ncb: Callable = Callable(self, "_on_session_night_ended")
		if gs.is_connected("night_ended", ncb):
			gs.disconnect("night_ended", ncb)
	var nm: Node = AutoloadBridge.get_autoload(tree, "NetworkManager") if tree != null else null
	if nm != null:
		var pcb: Callable = Callable(self, "_on_peers_changed")
		if nm.has_signal("peer_list_changed") and nm.is_connected("peer_list_changed", pcb):
			nm.disconnect("peer_list_changed", pcb)
		var icb: Callable = Callable(self, "_on_player_info_updated")
		if nm.has_signal("player_info_updated") and nm.is_connected("player_info_updated", icb):
			nm.disconnect("player_info_updated", icb)
	var sm: Node = AutoloadBridge.get_autoload(tree, "SettingsManager") if tree != null else null
	if sm != null and sm.has_signal("settings_changed"):
		var scb: Callable = Callable(self, "_on_settings_changed")
		if sm.is_connected("settings_changed", scb):
			sm.disconnect("settings_changed", scb)
	MapArchBuilder.release_world_environments_recursive(self)


func _on_settings_changed(section: String, key: String, _val: Variant) -> void:
	var tree: SceneTree = get_tree()
	var sm: Node = AutoloadBridge.get_autoload(tree, "SettingsManager") if tree != null else null
	if not MapArchBuilder.is_scene_visual_setting(section, key, sm):
		return
	if tree != null and tree.current_scene == self:
		MapArchBuilder.sync_motes_fast_after_manager_pass(self)
	else:
		MapArchBuilder.apply_live_scene_graphics(self)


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


func _ensure_mobile_van_terminals_ui() -> void:
	var term_ui: Node = get_node_or_null("HideoutTerminalsUI")
	if term_ui == null and is_inside_tree() and get_tree() != null:
		term_ui = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term_ui == null:
		var tui_path: String = "res://ui/terminals/hideout_terminals_ui.tscn"
		if ResourceLoader.exists(tui_path):
			var tui_ps: PackedScene = load(tui_path) as PackedScene
			if tui_ps != null:
				term_ui = tui_ps.instantiate()
				if term_ui != null:
					term_ui.name = "HideoutTerminalsUI"
					add_child(term_ui)

	if term_ui != null and team_van != null:
		var drop_marker: Node3D = null
		if team_van.has_method("get_supply_drop_marker"):
			drop_marker = team_van.call("get_supply_drop_marker") as Node3D
		if drop_marker == null:
			for cand_name: String in ["SupplyDropTray", "SupplyTray", "SupplyDropSpawn", "VanSupplySpawn", "VanSupplyDeliverySpawn"]:
				var found_m: Node = team_van.find_child(cand_name, true, false)
				if found_m is Node3D:
					drop_marker = found_m as Node3D
					break
		if drop_marker == null:
			var fallback_m: Marker3D = Marker3D.new()
			fallback_m.name = "VanSupplyDeliverySpawn"
			fallback_m.position = Vector3(-0.62, 1.38, -0.15)
			team_van.add_child(fallback_m)
			drop_marker = fallback_m
		if "delivery_spawn_node" in term_ui:
			term_ui.set("delivery_spawn_node", drop_marker)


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
	if _cargo_saved_on_exit or team_van == null or not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	_cargo_saved_on_exit = true
	if was_team_wipe:
		team_van.on_team_wipe()
	var manifest: Array[Dictionary] = team_van.export_cargo_manifest(false)
	var gs: Node = AutoloadBridge.get_autoload(tree, "GameSession")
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
	_enforce_frame0_light_fade_recursive(inst, 24.0, 8.0)
	return inst


func _enforce_frame0_light_fade_recursive(node: Node, fade_begin: float = 24.0, fade_len: float = 8.0) -> void:
	if node is Light3D:
		MapArchBuilder.configure_light_distance_fade(node as Light3D, fade_begin, fade_len)
	for ch: Node in node.get_children():
		_enforce_frame0_light_fade_recursive(ch, fade_begin, fade_len)


func _spawn_season6_interactable_or_prop(
	parent: Node3D,
	scene_path: String,
	script_path: String,
	fallback_glb: String,
	node_name: String,
	local_pos: Vector3,
	rot_y_deg: float,
	props: Dictionary = {},
	fallback_size: Vector3 = Vector3(0.6, 1.0, 0.6),
	fallback_col: Color = Color(0.26, 0.34, 0.42),
	nav_obstacle_size: Vector3 = Vector3.ZERO
) -> Node3D:
	var inst: Node3D = _spawn_wave5_interactable(parent, scene_path, script_path, node_name, local_pos, rot_y_deg, props, nav_obstacle_size)
	if inst != null:
		return inst
	var prop: Node3D = MapArchBuilder.add_scenic_prop(
		parent,
		node_name,
		local_pos,
		rot_y_deg,
		fallback_glb,
		fallback_size,
		fallback_col,
		nav_obstacle_size.length_squared() > 0.01,
		nav_obstacle_size.length_squared() > 0.01
	)
	if prop != null:
		for k: Variant in props.keys():
			prop.set_meta(str(k), props[k])
	return prop


func _spawn_street_atm_kiosk(arch: Node3D, node_name: String, world_pos: Vector3, rot_y_deg: float) -> Node3D:
	var atm: Node3D = _spawn_season6_interactable_or_prop(
		arch,
		"res://entities/world/street_atm_3d.tscn",
		"res://entities/world/street_atm_3d.gd",
		"res://assets/models/props/street_atm.glb",
		node_name,
		world_pos,
		rot_y_deg,
		{},
		Vector3(0.84, 1.72, 0.62),
		Color(0.14, 0.36, 0.44),
		Vector3(0.92, 1.80, 0.72)
	)
	if atm != null:
		_enforce_frame0_light_fade_recursive(atm, 24.0, 8.0)
	return atm


func _spawn_chop_bay_hydraulic_lift(arch: Node3D, world_pos: Vector3) -> Node3D:
	var lift: Node3D = _spawn_season6_interactable_or_prop(
		self,
		"res://entities/vehicles/hydraulic_car_lift_3d.tscn",
		"res://entities/vehicles/hydraulic_car_lift_3d.gd",
		"res://assets/models/props/hydraulic_car_lift.glb",
		"HydraulicCarLift3D",
		world_pos,
		0.0,
		{},
		Vector3(3.20, 2.38, 4.56),
		Color(0.18, 0.44, 0.68),
		Vector3.ZERO
	)
	if lift != null:
		_enforce_frame0_light_fade_recursive(lift, 26.0, 8.0)
	var bay_lamp: OmniLight3D = OmniLight3D.new()
	bay_lamp.name = "HydraulicLiftBayGlow"
	bay_lamp.position = world_pos + Vector3(0.0, 3.35, 0.0)
	bay_lamp.light_color = Color(0.76, 0.92, 1.0)
	bay_lamp.light_energy = 1.05
	bay_lamp.light_specular = 0.22
	bay_lamp.omni_range = 8.4
	MapArchBuilder.configure_light_distance_fade(bay_lamp, 24.0, 8.0)
	arch.add_child(bay_lamp)
	return lift


func _link_spare_key_to_door(key_node: Node3D, door_node: Node3D, house_id_str: String) -> void:
	if key_node == null or not is_instance_valid(key_node):
		return
	if "house_id" in key_node:
		key_node.set("house_id", house_id_str)
	if door_node == null or not is_instance_valid(door_node):
		return
	if "house_id" in door_node:
		door_node.set("house_id", house_id_str)
	door_node.set_meta("house_id", house_id_str)
	if "linked_door_paths" in key_node and door_node.is_inside_tree() and key_node.is_inside_tree():
		var paths: Array[NodePath] = [key_node.get_path_to(door_node)]
		key_node.set("linked_door_paths", paths)
	for prop_n: String in ["linked_door", "target_door"]:
		if prop_n in key_node:
			key_node.set(prop_n, door_node)
	if key_node.has_method("bind_target_door"):
		key_node.call("bind_target_door", door_node)


func _stamp_scene_house_ids() -> void:
	for ch: Node in get_children():
		if not (ch is Node3D):
			continue
		var cname: String = ch.name
		if (
			cname.begins_with("SuburbanHouse_")
			or cname.begins_with("RichHouse_")
			or cname.begins_with("Mansion_")
		):
			_stamp_house_id_recursive(ch, cname)


func _stamp_house_id_recursive(node: Node, hid: String) -> void:
	node.set_meta("house_id", hid)
	if "house_id" in node:
		var cur_h: String = str(node.get("house_id")).strip_edges()
		if cur_h.is_empty() or cur_h == "house_1" or cur_h == "villa_1":
			node.set("house_id", hid)
	for sub: Node in node.get_children():
		_stamp_house_id_recursive(sub, hid)


func _link_smart_alarm_to_laser(alarm_box: Node3D, laser_node: Node3D, house_id_str: String) -> void:
	if alarm_box == null or not is_instance_valid(alarm_box) or laser_node == null or not is_instance_valid(laser_node):
		return
	if "house_id" in alarm_box:
		alarm_box.set("house_id", house_id_str)
	if "linked_laser_paths" in alarm_box and alarm_box.is_inside_tree() and laser_node.is_inside_tree():
		var existing_paths: Array[NodePath] = []
		var raw_p: Variant = alarm_box.get("linked_laser_paths")
		if raw_p is Array:
			for np_v: Variant in (raw_p as Array):
				if np_v is NodePath:
					existing_paths.append(np_v as NodePath)
		var next_np: NodePath = alarm_box.get_path_to(laser_node)
		if not existing_paths.has(next_np):
			existing_paths.append(next_np)
		alarm_box.set("linked_laser_paths", existing_paths)
	for prop_l: String in ["linked_lasers", "target_lasers"]:
		if prop_l in alarm_box and typeof(alarm_box.get(prop_l)) == TYPE_ARRAY:
			var arr_l: Array = (alarm_box.get(prop_l) as Array).duplicate()
			if not arr_l.has(laser_node):
				arr_l.append(laser_node)
			alarm_box.set(prop_l, arr_l)
	if alarm_box.has_method("bind_laser_tripwire"):
		alarm_box.call("bind_laser_tripwire", laser_node)
	elif alarm_box.has_method("add_linked_laser"):
		alarm_box.call("add_linked_laser", laser_node)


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

	# Spawn NightCelestialDome & DistantNightSkyline AFTER DistrictArchitecture so DistrictWindGrass remains MultiMesh[0] for headless QA!
	MapArchBuilder.add_night_sky_moon_and_stars(self)
	MapArchBuilder.add_distant_night_horizon_ring(self)


func _build_street_spine(arch: Node3D, z_terrain_min: float, road_north_cutoff_z: float, z_max: float) -> void:
	var grass_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("grass_turf.png", Color(0.22, 0.38, 0.24), 0.24, 0.94, 0.0)
	var road_mat: Material = MapArchBuilder.make_wet_asphalt_material(Color(0.24, 0.26, 0.31), 0.28)
	var walk_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.46, 0.49, 0.54), 0.36, 0.86, 0.04)
	var curb_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.56, 0.59, 0.64), 0.50, 0.84, 0.04)
	var plaza_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.36, 0.40, 0.48), 0.32, 0.88, 0.06)
	var line_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.95, 0.78, 0.20), 0.5, 0.1, Color(0.25, 0.18, 0.03), 0.45
	)
	var xwalk_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.95, 0.96, 0.98), 0.46, 0.06, Color(0.22, 0.24, 0.28), 0.34
	)
	var grate_iron_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.11, 0.13, 0.17), 0.36, 0.82)
	var drain_void_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.02, 0.025, 0.035), 0.95, 0.0)

	var terrain_span: float = z_max - z_terrain_min
	var terrain_mid: float = (z_terrain_min + z_max) * 0.5
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(
			arch, "GroundTerrain", Vector3(0.0, -0.3, terrain_mid), Vector3(112.0, 0.6, terrain_span + 28.0), grass_mat, true, false
		),
		"grass"
	)

	var road_span: float = z_max - road_north_cutoff_z
	var road_mid: float = (road_north_cutoff_z + z_max) * 0.5
	# Wave Q3 #336 #4 Fix: Collidable thin surface-tagged road (`asphalt`) & sidewalk (`concrete`, top_y = 0.072m > 0.065m above grass!)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "MainAsphaltRoad", Vector3(0.0, -0.02, road_mid), Vector3(11.0, 0.064, road_span), road_mat, true, false),
		"asphalt"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SidewalkWest", Vector3(-6.6, 0.036, road_mid), Vector3(2.2, 0.072, road_span), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SidewalkEast", Vector3(6.6, 0.036, road_mid), Vector3(2.2, 0.072, road_span), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.add_static_box(arch, "CurbWest", Vector3(-5.55, 0.05, road_mid), Vector3(0.18, 0.10, road_span), curb_mat, false)
	MapArchBuilder.add_static_box(arch, "CurbEast", Vector3(5.55, 0.05, road_mid), Vector3(0.18, 0.10, road_span), curb_mat, false)

	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "StationForecourt", Vector3(0.0, 0.035, road_north_cutoff_z - 1.5), Vector3(15.6, 0.070, 3.2), plaza_mat, true, false),
		"concrete"
	)

	var xw_north_z: float = road_north_cutoff_z + 4.2
	var xw_south_z: float = z_max - 17.5
	# Wave G1/Q1: Painted Zebra Pedestrian Crosswalks & Curbside Cast-Iron Storm Drains (4.8m clear ahead of 7.4m Mobile Command Van!)
	_build_street_crosswalk_and_drains(arch, xw_north_z, xw_south_z, xwalk_mat, grate_iron_mat, drain_void_mat)

	var dash_z: float = road_north_cutoff_z + 3.0
	var dash_idx: int = 0
	while dash_z <= z_max - 4.0:
		if absf(dash_z - xw_north_z) >= 2.7 and absf(dash_z - xw_south_z) >= 2.7:
			MapArchBuilder.add_static_box(
				arch, "RoadDash_%d" % dash_idx, Vector3(0.0, 0.026, dash_z), Vector3(0.20, 0.01, 2.6), line_mat, false
			)
			dash_idx += 1
		dash_z += 5.2

	var lamp_z: float = z_max - 8.0
	var idx: int = 0
	while lamp_z >= road_north_cutoff_z + 2.0:
		var side_x: float = 7.2 if (idx % 2 == 0) else -7.2
		MapArchBuilder.add_street_lamp(arch, "StreetLamp_%d" % idx, Vector3(side_x, 0.0, lamp_z))
		lamp_z -= 16.0
		idx += 1

	# Chop Shop + Season 6 HydraulicCarLift3D unified exclusion rect & flush asphalt apron turnout at x = -10.4 (0 overlap with SidewalkWest/CurbWest/StreetLamp!)
	_footprint_exclusions.append(Rect2(-14.2, z_max - 20.8, 8.9, 17.9))
	var chop_apron_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("asphalt_road.png", Color(0.28, 0.30, 0.35), 0.34, 0.88, 0.04)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "ChopShopDriveApron", Vector3(-10.15, -0.02, z_max - 12.8), Vector3(5.0, 0.06, 14.8), chop_apron_mat, true, false),
		"asphalt"
	)
	_spawn_chop_bay_hydraulic_lift(arch, Vector3(-10.4, 0.0, z_max - 16.8))
	# South Avenue Horizon Extension beyond TeamVan3D (`z = z_max .. z_max + 20m`) so backward street view never drops off abruptly
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SouthHorizonRoad", Vector3(0.0, -0.02, z_max + 10.0), Vector3(11.0, 0.06, 20.0), chop_apron_mat, true, false),
		"asphalt"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SouthHorizonSidewalkW", Vector3(-6.6, 0.035, z_max + 10.0), Vector3(2.2, 0.070, 20.0), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SouthHorizonSidewalkE", Vector3(6.6, 0.035, z_max + 10.0), Vector3(2.2, 0.070, 20.0), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.add_static_box(arch, "SouthRoadblockBarricade", Vector3(0.0, 0.48, z_max + 3.2), Vector3(9.4, 0.96, 0.42), curb_mat, true)

	# Wave G2/Q1: Curbside Interactive Jolt Physics Clutter & Cast-Iron Fire Hydrants (strictly |x| >= 6.35m clear of vehicle lanes, Van doors & ChopShop!)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "StreetConeNorthW", "traffic_cone", Vector3(-6.35, 0.05, road_north_cutoff_z + 1.8), 0.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "StreetConeNorthE", "traffic_cone", Vector3(6.35, 0.05, road_north_cutoff_z + 1.8), 0.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "StreetConeSouthE1", "traffic_cone", Vector3(6.35, 0.05, z_max - 15.5), 12.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "StreetConeSouthE2", "traffic_cone", Vector3(6.35, 0.05, z_max - 20.5), -8.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "StreetClutterBinW", "trash_bin", Vector3(-7.15, 0.05, 17.5), 15.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "StreetClutterBinE", "trash_bin", Vector3(7.15, 0.05, -4.5), -20.0)
	MapArchBuilder.add_scenic_prop(arch, "StreetHydrantW", Vector3(-7.15, 0.05, -18.5), 90.0, "res://assets/models/props/street_hydrant.glb", Vector3(0.36, 0.78, 0.36), Color(0.78, 0.16, 0.14), true, true)
	MapArchBuilder.add_scenic_prop(arch, "StreetHydrantE", Vector3(7.15, 0.05, 22.5), -90.0, "res://assets/models/props/street_hydrant.glb", Vector3(0.36, 0.78, 0.36), Color(0.78, 0.16, 0.14), true, true)
	# Wave Q2: Corner Street Sign Posts + Reflective Curb Bollards (`street_sign_post.glb`, rot_y = 180 deg so -Z front faces +Z oncoming players!)
	MapArchBuilder.add_scenic_prop(arch, "StreetSignNorthW", Vector3(-7.28, 0.05, xw_north_z - 1.6), 180.0, "res://assets/models/props/street_sign_post.glb", Vector3(0.26, 2.46, 0.26), Color(0.14, 0.44, 0.28), true, true)
	MapArchBuilder.add_scenic_prop(arch, "StreetSignNorthE", Vector3(7.28, 0.05, xw_north_z + 1.6), 180.0, "res://assets/models/props/street_sign_post.glb", Vector3(0.26, 2.46, 0.26), Color(0.14, 0.44, 0.28), true, true)
	MapArchBuilder.add_scenic_prop(arch, "StreetSignSouthW", Vector3(-7.28, 0.05, xw_south_z - 1.8), 180.0, "res://assets/models/props/street_sign_post.glb", Vector3(0.26, 2.46, 0.26), Color(0.14, 0.44, 0.28), true, true)
	MapArchBuilder.add_scenic_prop(arch, "StreetSignSouthE", Vector3(7.28, 0.05, xw_south_z + 1.8), 180.0, "res://assets/models/props/street_sign_post.glb", Vector3(0.26, 2.46, 0.26), Color(0.14, 0.44, 0.28), true, true)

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

	var halo_frame_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.22, 0.66, 1.0), 0.36, 0.35, Color(0.18, 0.60, 1.0), 1.35
	)
	var mount_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.14, 0.17, 0.22), 0.5, 0.7)
	MapArchBuilder.add_static_box(p_root, "PoliceSignHaloBack", Vector3(0.0, 3.55, 0.18), Vector3(5.38, 0.74, 0.05), halo_frame_mat, false)
	MapArchBuilder.add_architectural_wall_plaque(
		p_root,
		"PoliceNeonHeader",
		Vector3(0.0, 3.55, 0.24),
		0.0,
		Vector2(5.16, 0.64),
		"POLICE DEPT",
		Color(0.62, 0.90, 1.0),
		0.0066
	)
	var sign_wash: OmniLight3D = OmniLight3D.new()
	sign_wash.name = "PoliceFacadeSignWash"
	sign_wash.position = Vector3(0.0, 3.45, 0.85)
	sign_wash.light_color = Color(0.42, 0.78, 1.0)
	sign_wash.light_energy = 0.85
	sign_wash.light_specular = 0.18
	sign_wash.omni_range = 6.8
	MapArchBuilder.configure_light_distance_fade(sign_wash, 32.0, 10.0)
	p_root.add_child(sign_wash)

	var red_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(1.0, 0.16, 0.18), 0.2, 0.1, Color(1.0, 0.12, 0.14), 2.8)
	var blue_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.48, 1.0), 0.2, 0.1, Color(0.14, 0.44, 1.0), 2.8)

	MapArchBuilder.add_static_box(p_root, "BeaconBaseRed", Vector3(-3.35, 3.52, 0.18), Vector3(0.32, 0.22, 0.16), mount_mat, false)
	MapArchBuilder.add_static_box(p_root, "BeaconLensRed", Vector3(-3.35, 3.52, 0.28), Vector3(0.22, 0.16, 0.12), red_mat, false)
	var r_light: OmniLight3D = OmniLight3D.new()
	r_light.position = Vector3(-3.35, 3.38, 0.55)
	r_light.light_color = Color(1.0, 0.18, 0.20)
	r_light.light_energy = 1.15
	r_light.omni_range = 7.5
	MapArchBuilder.configure_light_distance_fade(r_light, 32.0, 10.0)
	p_root.add_child(r_light)

	MapArchBuilder.add_static_box(p_root, "BeaconBaseBlue", Vector3(3.35, 3.52, 0.18), Vector3(0.32, 0.22, 0.16), mount_mat, false)
	MapArchBuilder.add_static_box(p_root, "BeaconLensBlue", Vector3(3.35, 3.52, 0.28), Vector3(0.22, 0.16, 0.12), blue_mat, false)
	var b_light: OmniLight3D = OmniLight3D.new()
	b_light.position = Vector3(3.35, 3.38, 0.55)
	b_light.light_color = Color(0.20, 0.52, 1.0)
	b_light.light_energy = 1.15
	b_light.omni_range = 7.5
	MapArchBuilder.configure_light_distance_fade(b_light, 32.0, 10.0)
	p_root.add_child(b_light)

	var bol_blue_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.20, 0.54, 0.96), 0.42, 0.28)
	for bx_p: float in [-4.2, 4.2]:
		MapArchBuilder.add_safety_bollard(
			p_root, "PrecinctBollard_%s" % ("W" if bx_p < 0.0 else "E"), Vector3(bx_p, 0.0, 1.15), bol_blue_mat, mount_mat
		)

	MapArchBuilder.add_scenic_prop(p_root, "PrecinctPineW", Vector3(-9.2, 0.0, -1.5), 12.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)
	MapArchBuilder.add_scenic_prop(p_root, "PrecinctPineE", Vector3(9.2, 0.0, -1.5), -18.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)


func _build_suburban_house_shell(
	arch: Node3D,
	house_name: String,
	center: Vector3,
	face_east: bool,
	wall_color: Color,
	drawer_loot: PackedStringArray = PackedStringArray(["debit_card", "gold_ring"]),
	cabinet_loot: PackedStringArray = PackedStringArray(["gold_watch", "cash_bundle"]),
	scene_house_id: String = "",
	spare_key_kind: String = "doormat"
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

	var ceiling_plaster_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.86, 0.83, 0.77), 0.92, 0.0)
	var joist_wood_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("wood_planks.png", Color(0.50, 0.36, 0.24), 0.65, 0.82, 0.03)

	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(h_root, "HouseFloor", Vector3(0.0, 0.018, 0.0), Vector3(10.0, 0.044, 9.0), floor_mat, true, false),
		"wood"
	)
	MapArchBuilder.add_static_box(h_root, "LivingRug", Vector3(front_sign * 1.8, 0.043, 1.8), Vector3(2.8, 0.012, 2.2), rug_mat, false)
	MapArchBuilder.add_static_box(h_root, "HousePlasterCeiling", Vector3(0.0, 3.55, 0.0), Vector3(9.9, 0.04, 8.9), ceiling_plaster_mat, false)
	for jz: float in [-2.2, 2.2]:
		MapArchBuilder.add_static_box(h_root, "HouseCeilingJoist_%s" % ("N" if jz < 0.0 else "S"), Vector3(0.0, 3.49, jz), Vector3(9.7, 0.10, 0.18), joist_wood_mat, false)
	MapArchBuilder.add_static_box(h_root, "HouseRoof", Vector3(0.0, 3.76, 0.0), Vector3(10.4, 0.36, 9.4), roof_mat, true, false)

	MapArchBuilder.add_pitched_gable_roof(
		h_root, "Suburban", 3.80, 11.0, 1.85, 9.9, roof_mat, trim_mat, brick_mat, Vector2(back_dir * 2.8, -2.2)
	)

	MapArchBuilder.add_static_box(h_root, "WallNorth", Vector3(0.0, 1.8, -4.5), Vector3(10.0, 3.6, 0.3), wall_mat, true)
	MapArchBuilder.add_wall_with_window_x(
		h_root, "WallSouthWin", Vector3(0.0, 0.0, 4.5), 10.0, 3.6, 0.3, 0.0, 1.54, 0.24, 1.66, wall_mat
	)
	MapArchBuilder.add_window_frame_trim_x(h_root, "SouthWinTrim", Vector3(0.0, 0.0, 4.5), 0.0, 1.54, 0.24, 1.66, 0.3, trim_mat)
	MapArchBuilder.add_window_curtains_x(
		h_root, "SouthWinCurtains", Vector3(0.0, 0.0, 4.5), 0.0, 1.54, 0.24, 1.66, 0.3, -1.0, Color(0.32, 0.44, 0.56), Color(0.68, 0.52, 0.28)
	)

	if face_east:
		MapArchBuilder.add_static_box(h_root, "WallWest", Vector3(-5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallEastFront", Vector3(5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.10, 2.20, wall_mat)
		MapArchBuilder.add_door_frame_trim_z(h_root, "FrontDoorTrim", Vector3(5.0, 0.0, 0.0), 0.0, 1.10, 2.20, 0.3, trim_mat)
	else:
		MapArchBuilder.add_static_box(h_root, "WallEast", Vector3(5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallWestFront", Vector3(-5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.10, 2.20, wall_mat)
		MapArchBuilder.add_door_frame_trim_z(h_root, "FrontDoorTrim", Vector3(-5.0, 0.0, 0.0), 0.0, 1.10, 2.20, 0.3, trim_mat)

	MapArchBuilder.add_static_box(h_root, "BaseboardNorth", Vector3(0.0, 0.16, -4.66), Vector3(10.2, 0.32, 0.08), stone_mat, false)
	MapArchBuilder.add_static_box(h_root, "InteriorBaseboardN", Vector3(0.0, 0.09, -4.32), Vector3(9.6, 0.18, 0.05), trim_mat, false)
	MapArchBuilder.add_static_box(h_root, "InteriorBaseboardBack", Vector3(back_dir * 4.82, 0.09, 0.0), Vector3(0.05, 0.18, 8.6), trim_mat, false)
	MapArchBuilder.add_static_box(h_root, "EaveSoffitTrimN", Vector3(0.0, 3.60, -4.68), Vector3(10.4, 0.12, 0.12), trim_mat, false)
	MapArchBuilder.add_static_box(h_root, "EaveSoffitTrimS", Vector3(0.0, 3.60, 4.68), Vector3(10.4, 0.12, 0.12), trim_mat, false)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(h_root, "PorchStep", Vector3(front_sign * 5.75, 0.035, 0.0), Vector3(1.4, 0.070, 2.4), stone_mat, true, false),
		"concrete"
	)
	if spare_key_kind != "doormat":
		MapArchBuilder.add_static_box(h_root, "PorchWelcomeMat", Vector3(front_sign * 5.45, 0.073, 0.0), Vector3(0.56, 0.012, 0.92), rug_mat, false)
	MapArchBuilder.add_static_box(h_root, "PorchCanopy", Vector3(front_sign * 5.65, 2.62, 0.0), Vector3(1.2, 0.12, 2.3), trim_mat, false)
	for pz_col: float in [-1.04, 1.04]:
		var col_tag: String = "N" if pz_col < 0.0 else "S"
		MapArchBuilder.add_static_box(h_root, "PorchColumn_%s" % col_tag, Vector3(front_sign * 6.18, 1.31, pz_col), Vector3(0.11, 2.54, 0.11), trim_mat, false)
		MapArchBuilder.add_static_box(h_root, "PorchSideRail_%s" % col_tag, Vector3(front_sign * 5.68, 0.68, pz_col), Vector3(0.94, 0.06, 0.06), trim_mat, false)
		var b_i: int = 0
		for bal_t: float in [-0.28, 0.0, 0.28]:
			MapArchBuilder.add_static_box(h_root, "PorchBaluster_%s_%d" % [col_tag, b_i], Vector3(front_sign * (5.68 + bal_t), 0.36, pz_col), Vector3(0.04, 0.62, 0.04), trim_mat, false)
			b_i += 1
	var sconce_iron_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.18, 0.22), 0.44, 0.76)
	for sc_z: float in [-1.42, 1.42]:
		MapArchBuilder.add_porch_wall_sconce_z(
			h_root,
			"PorchWallSconce_%s" % ("N" if sc_z < 0.0 else "S"),
			Vector3(front_sign * 5.16, 2.18, sc_z),
			front_sign,
			sconce_iron_mat,
			Color(1.0, 0.84, 0.54)
		)
	# Street-facing warm backlit curtained facade windows (clear of HouseBreakerBox at z = -2.4!) + South curtained window warm bounce
	MapArchBuilder.add_backlit_facade_window_z(
		h_root, "FrontBacklitWin_N", Vector3(front_sign * 5.15, 1.58, -3.55), front_sign, 1.12, 1.24, trim_mat, Color(1.0, 0.78, 0.44)
	)
	MapArchBuilder.add_backlit_facade_window_z(
		h_root, "FrontBacklitWin_S", Vector3(front_sign * 5.15, 1.58, 2.95), front_sign, 1.28, 1.24, trim_mat, Color(1.0, 0.80, 0.46)
	)
	var south_win_glow: OmniLight3D = OmniLight3D.new()
	south_win_glow.name = "SouthWindowWarmBounce"
	south_win_glow.position = Vector3(0.0, 1.35, 3.92)
	south_win_glow.light_color = Color(1.0, 0.78, 0.44)
	south_win_glow.light_energy = 0.44
	south_win_glow.light_specular = 0.10
	south_win_glow.omni_range = 4.0
	MapArchBuilder.configure_light_distance_fade(south_win_glow, 24.0, 8.0)
	h_root.add_child(south_win_glow)

	# Front Stone Stepping Walkway & Painted Picket Front-Yard Fence (`|x| = 8.15`, 1.05m clear of GuardDog at `|x| = 9.2`, 3.1m wide open gate!)
	MapArchBuilder.add_stone_walkway_slabs_x(
		h_root, "FrontStoneWalkway", front_sign * 6.45, front_sign * 8.25, 0.0, 1.44, stone_mat, trim_mat
	)
	MapArchBuilder.add_picket_fence_segment_z(h_root, "FrontPicketFenceN", front_sign * 7.85, -4.45, -1.55, trim_mat)
	MapArchBuilder.add_picket_fence_segment_z(h_root, "FrontPicketFenceS", front_sign * 7.85, 1.55, 4.45, trim_mat)

	MapArchBuilder.add_static_box(h_root, "InteriorHalfWall", Vector3(back_dir * 4.05, 0.62, 0.25), Vector3(1.65, 1.24, 0.20), wall_mat, true)
	MapArchBuilder.add_static_box(h_root, "HalfWallCap", Vector3(back_dir * 4.05, 1.26, 0.25), Vector3(1.72, 0.06, 0.26), trim_mat, false)

	MapArchBuilder.add_furniture_prop(
		h_root, "SingleBed", Vector3(back_dir * 3.2, 0.0, -2.6), 0.0, "res://assets/models/props/bed_single.glb", Vector3(1.15, 0.65, 2.05), Color(0.36, 0.44, 0.62)
	)
	# Wave Q2 Lived-In Bedroom Nightstand + Shaded Lamp (`bedside_lamp.glb`, rot_y = 180 deg so -Z front faces +Z South into bedroom!)
	MapArchBuilder.add_furniture_prop(
		h_root, "SuburbanBedsideLamp", Vector3(back_dir * 1.95, 0.0, -3.95), 180.0, "res://assets/models/props/bedside_lamp.glb", Vector3(0.52, 0.62, 0.44), Color(0.46, 0.30, 0.18)
	)
	var bedside_glow: OmniLight3D = OmniLight3D.new()
	bedside_glow.name = "SuburbanBedsideGlow"
	bedside_glow.position = Vector3(back_dir * 1.95, 0.96, -3.82)
	bedside_glow.light_color = Color(1.0, 0.78, 0.42)
	bedside_glow.light_energy = 0.42
	bedside_glow.light_specular = 0.10
	bedside_glow.omni_range = 3.6
	MapArchBuilder.configure_light_distance_fade(bedside_glow, 22.0, 8.0)
	h_root.add_child(bedside_glow)

	MapArchBuilder.add_furniture_prop(
		h_root, "StudyDesk", Vector3(0.2, 0.0, -3.4), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.42, 0.28, 0.16)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "ApplianceCounter", Vector3(back_dir * 2.4, 0.0, 2.2), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.38, 0.26, 0.16)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "SuburbanDiningSet", Vector3(front_sign * 0.35, 0.0, 1.15), 90.0, "res://assets/models/props/dining_table_set.glb", Vector3(1.58, 0.78, 1.04), Color(0.44, 0.29, 0.18)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "SuburbanBookshelf", Vector3(back_dir * 4.58, 0.0, 1.45), -front_sign * 90.0, "res://assets/models/props/bookshelf_tall.glb", Vector3(1.16, 2.02, 0.42), Color(0.40, 0.26, 0.16)
	)
	MapArchBuilder.add_scenic_prop(
		h_root, "SuburbanPottedPlant", Vector3(front_sign * 4.35, 0.0, 2.35), 0.0, "res://assets/models/props/potted_plant.glb", Vector3(0.46, 0.95, 0.46), Color(0.22, 0.50, 0.26), true
	)

	MapArchBuilder.add_furniture_prop(
		h_root, "KitchenFridge", Vector3(back_dir * 4.15, 0.0, 3.55), -front_sign * 90.0, "res://assets/models/props/kitchen_fridge.glb", Vector3(0.86, 1.88, 0.78), Color(0.80, 0.84, 0.88)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "LivingSofa", Vector3(front_sign * 2.35, 0.0, 3.35), 0.0, "res://assets/models/props/sofa_couch.glb", Vector3(1.75, 0.84, 0.82), Color(0.34, 0.46, 0.56)
	)
	MapArchBuilder.add_furniture_prop(
		h_root, "CornerFloorLamp", Vector3(front_sign * 4.15, 0.0, -3.65), 0.0, "res://assets/models/props/floor_lamp.glb", Vector3(0.42, 1.62, 0.42), Color(0.95, 0.82, 0.52)
	)
	MapArchBuilder.add_framed_wall_art(h_root, "NorthWallArt", Vector3(0.2, 2.05, -4.32), 0.0, Vector2(1.25, 0.82), Color(0.24, 0.42, 0.58), Color(0.92, 0.68, 0.32))
	MapArchBuilder.add_framed_wall_art(h_root, "BackWallArt", Vector3(back_dir * 4.82, 2.05, -2.4), front_sign * 90.0, Vector2(1.10, 0.76), Color(0.36, 0.52, 0.38), Color(0.86, 0.78, 0.52))
	MapArchBuilder.add_static_box(h_root, "InteriorChairRailN", Vector3(0.0, 0.96, -4.33), Vector3(9.6, 0.05, 0.03), trim_mat, false)
	MapArchBuilder.spawn_physics_clutter_prop(h_root, "DeskCeramicMug", "ceramic_mug", Vector3(0.76, 0.76, -3.52), 28.0)
	MapArchBuilder.spawn_physics_clutter_prop(h_root, "DeskWineBottle", "glass_bottle", Vector3(-0.42, 0.76, -3.54), -14.0)
	MapArchBuilder.spawn_physics_clutter_prop(h_root, "LoungeCardboardBox", "cardboard_box", Vector3(front_sign * 3.95, 0.02, 3.72), 18.0)

	var warm_lamp: OmniLight3D = OmniLight3D.new()
	warm_lamp.name = "InteriorRoomLight"
	warm_lamp.position = Vector3(front_sign * 2.2, 2.85, -1.2)
	warm_lamp.light_color = Color(1.0, 0.84, 0.56)
	warm_lamp.light_energy = 0.92
	warm_lamp.omni_range = 9.5
	MapArchBuilder.configure_light_distance_fade(warm_lamp, 26.0, 9.0)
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

	var h_breaker: Node3D = _spawn_wave5_interactable(
		h_root,
		"res://entities/interactables/breaker_box_3d.tscn",
		"res://entities/interactables/breaker_box_3d.gd",
		"HouseBreakerBox",
		Vector3(front_sign * 5.18, 1.38, -2.4),
		front_sign * 90.0
	)
	_configure_light_zone_world_aabb(h_breaker, interior_world_aabb)

	var conduit_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.20, 0.24), 0.45, 0.45)
	MapArchBuilder.add_static_box(
		h_root, "HouseDetectorConduit", Vector3(front_sign * 1.6, 3.32, -0.4), Vector3(0.06, 0.52, 0.06), conduit_mat, false
	)
	MapArchBuilder.add_static_box(
		h_root, "HouseDetectorJunction", Vector3(front_sign * 1.6, 3.07, -0.4), Vector3(0.28, 0.04, 0.28), conduit_mat, false
	)
	var h_smoke: Node3D = _spawn_wave5_interactable(
		h_root,
		"res://entities/interactables/smoke_detector_3d.tscn",
		"res://entities/interactables/smoke_detector_3d.gd",
		"SuburbanSmokeDetector",
		Vector3(front_sign * 1.6, 3.05, -0.4),
		0.0,
		{"house_id": house_name, "house_interior_aabb_world": interior_world_aabb}
	)
	_link_smoke_detector_to_breaker(h_smoke, h_breaker)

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
	var eff_sub_id: String = scene_house_id if not scene_house_id.is_empty() else house_name.trim_suffix("_Shell")
	var sub_door: Node3D = get_node_or_null("%s/FrontDoor" % eff_sub_id) as Node3D
	# Season 6: Mailbox MicroCamera3D mount anchor (pinhole -Z lens aimed straight toward house!)
	_spawn_season6_interactable_or_prop(
		h_root,
		"res://entities/security/micro_camera_3d.tscn",
		"res://entities/security/micro_camera_3d.gd",
		"res://assets/models/tools/micro_camera.glb",
		"MailboxMicroCamera",
		Vector3(front_sign * 8.10, 1.16, -1.80),
		front_sign * 90.0,
		{"house_id": eff_sub_id, "is_planted": false},
		Vector3(0.10, 0.08, 0.10),
		Color(0.16, 0.20, 0.26)
	)
	# Season 6: Grounded Hidden Outdoor SpareKeyPickup3D (0.0mm mid-air levitation on porch/mailbox stone plinth!)
	var sk_pos: Vector3 = Vector3(front_sign * 5.48, 0.071, 0.0)
	var sk_label_vi: String = "Thảm chùi chân hiên nhà"
	if spare_key_kind == "mailbox":
		MapArchBuilder.add_static_box(h_root, "MailboxBaseSlab", Vector3(front_sign * 8.04, 0.022, -1.72), Vector3(0.72, 0.044, 0.72), stone_mat, false)
		sk_pos = Vector3(front_sign * 7.88, 0.045, -1.58)
		sk_label_vi = "Bệ đá chân hòm thư cổng"
	elif spare_key_kind == "planter":
		MapArchBuilder.add_scenic_prop(
			h_root, "PorchKeyPlanter", Vector3(front_sign * 5.42, 0.070, 0.76), 0.0,
			"res://assets/models/props/potted_plant.glb", Vector3(0.38, 0.72, 0.38), Color(0.24, 0.52, 0.28), false
		)
		sk_pos = Vector3(front_sign * 5.56, 0.071, 0.52)
		sk_label_vi = "Đáy chậu cây cảnh hiên nhà"
	var sub_key_node: Node3D = _spawn_season6_interactable_or_prop(
		h_root,
		"res://entities/world/spare_key_pickup_3d.tscn",
		"res://entities/world/spare_key_pickup_3d.gd",
		"res://assets/models/loot/spare_key.glb",
		"OutdoorSpareKey",
		sk_pos,
		0.0,
		{"house_id": eff_sub_id, "hiding_spot_kind": spare_key_kind, "hiding_spot_label_vi": sk_label_vi},
		Vector3(0.16, 0.04, 0.18),
		Color(0.92, 0.76, 0.26)
	)
	_link_spare_key_to_door(sub_key_node, sub_door, eff_sub_id)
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
	safe_loot: PackedStringArray = PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"]),
	scene_villa_id: String = "",
	spare_key_kind: String = "planter",
	wire_correct_idx: int = 1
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

	var villa_ceiling_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.89, 0.85, 0.78), 0.92, 0.0)
	var beam_walnut_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("wood_planks.png", Color(0.36, 0.23, 0.15), 0.62, 0.72, 0.06)

	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(v_root, "VillaFloor", Vector3(0.0, 0.018, 0.0), Vector3(13.0, 0.044, 11.0), floor_mat, true, false),
		"wood"
	)
	MapArchBuilder.add_static_box(v_root, "FoyerGrandRug", Vector3(front_sign * 3.1, 0.043, 0.0), Vector3(3.6, 0.012, 4.2), rug_mat, false)
	MapArchBuilder.add_static_box(v_root, "VillaPlasterCeiling", Vector3(0.0, 4.33, 0.0), Vector3(12.9, 0.04, 10.9), villa_ceiling_mat, false)
	MapArchBuilder.add_static_box(v_root, "VillaRoof", Vector3(0.0, 4.55, 0.0), Vector3(13.5, 0.38, 11.5), roof_slate_mat, true, false)
	# Perimeter-only Gold Cornice eaves (0 full-ceiling gold mirror hotspot above chandeliers!)
	MapArchBuilder.add_static_box(v_root, "GoldCornice_N", Vector3(0.0, 4.34, -5.62), Vector3(13.8, 0.14, 0.56), gold_trim, false)
	MapArchBuilder.add_static_box(v_root, "GoldCornice_S", Vector3(0.0, 4.34, 5.62), Vector3(13.8, 0.14, 0.56), gold_trim, false)
	MapArchBuilder.add_static_box(v_root, "GoldCornice_W", Vector3(-6.62, 4.34, 0.0), Vector3(0.56, 0.14, 10.68), gold_trim, false)
	MapArchBuilder.add_static_box(v_root, "GoldCornice_E", Vector3(6.62, 4.34, 0.0), Vector3(0.56, 0.14, 10.68), gold_trim, false)

	MapArchBuilder.add_pitched_gable_roof(
		v_root, "VillaMain", 4.60, 14.0, 2.15, 12.0, roof_slate_mat, gold_trim, stone_brick_mat, Vector2(vault_side * 3.8, -3.0)
	)

	var villa_win_x: float = front_sign * 3.1
	MapArchBuilder.add_static_box(v_root, "WallNorth", Vector3(0.0, 2.2, -5.5), Vector3(13.0, 4.4, 0.34), marble_mat, true)
	MapArchBuilder.add_wall_with_window_x(
		v_root, "WallSouthWin", Vector3(0.0, 0.0, 5.5), 13.0, 4.4, 0.34, villa_win_x, 1.54, 0.24, 1.66, marble_mat
	)
	MapArchBuilder.add_window_frame_trim_x(v_root, "VillaWinTrim", Vector3(0.0, 0.0, 5.5), villa_win_x, 1.54, 0.24, 1.66, 0.34, stone_brick_mat)
	MapArchBuilder.add_window_curtains_x(
		v_root, "VillaWinCurtains", Vector3(0.0, 0.0, 5.5), villa_win_x, 1.54, 0.24, 1.66, 0.34, -1.0, Color(0.50, 0.16, 0.22), Color(0.92, 0.74, 0.24)
	)

	MapArchBuilder.add_wall_with_doorway_z(v_root, "InteriorVaultPartition", Vector3(0.0, 0.0, 0.0), 11.0, 4.4, 0.28, 0.0, 2.4, 2.9, marble_mat)
	MapArchBuilder.add_door_frame_trim_z(v_root, "VaultArchTrim", Vector3(0.0, 0.0, 0.0), 0.0, 2.4, 2.9, 0.28, gold_trim)

	var garage_z: float = -9.2
	if face_east:
		MapArchBuilder.add_static_box(v_root, "WallWestBack", Vector3(-6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallEastEntry", Vector3(6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.10, 2.20, marble_mat)
		MapArchBuilder.add_door_frame_trim_z(v_root, "VillaEntryTrim", Vector3(6.5, 0.0, 0.0), 0.0, 1.10, 2.20, 0.34, gold_trim)
		MapArchBuilder.tag_footstep_surface(
			MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(6.5, -0.02, garage_z), Vector3(14.0, 0.06, 5.6), drive_mat, true, false),
			"asphalt"
		)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(3.2, 3.5, garage_z), Vector3(7.0, 0.26, 6.2), roof_slate_mat, true, false)
		MapArchBuilder.add_static_box(v_root, "GarageBackW", Vector3(-0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageCornerPillar", Vector3(6.45, 1.7, garage_z + 2.85), Vector3(0.42, 3.4, 0.42), stone_brick_mat, true)
	else:
		MapArchBuilder.add_static_box(v_root, "WallEastBack", Vector3(6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallWestEntry", Vector3(-6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.10, 2.20, marble_mat)
		MapArchBuilder.add_door_frame_trim_z(v_root, "VillaEntryTrim", Vector3(-6.5, 0.0, 0.0), 0.0, 1.10, 2.20, 0.34, gold_trim)
		MapArchBuilder.tag_footstep_surface(
			MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(-6.5, -0.02, garage_z), Vector3(14.0, 0.06, 5.6), drive_mat, true, false),
			"asphalt"
		)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(-3.2, 3.5, garage_z), Vector3(7.0, 0.26, 6.2), roof_slate_mat, true, false)
		MapArchBuilder.add_static_box(v_root, "GarageBackE", Vector3(0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(-3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), stone_brick_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageCornerPillar", Vector3(-6.45, 1.7, garage_z + 2.85), Vector3(0.42, 3.4, 0.42), stone_brick_mat, true)

	# Illuminated GT Car Garage Bay Fixture (`0` dark 0-lux garage!)
	var gar_bulb_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(1.0, 0.94, 0.80), 0.30, 0.05, Color(1.0, 0.90, 0.72), 1.45)
	MapArchBuilder.add_static_box(v_root, "GarageLightHousing", Vector3(front_sign * 3.2, 3.34, garage_z), Vector3(0.32, 0.06, 1.45), iron_mat, false)
	MapArchBuilder.add_static_box(v_root, "GarageLightDiffuser", Vector3(front_sign * 3.2, 3.30, garage_z), Vector3(0.22, 0.04, 1.32), gar_bulb_mat, false)
	var gar_light: OmniLight3D = OmniLight3D.new()
	gar_light.name = "GarageWorkLight"
	gar_light.position = Vector3(front_sign * 3.2, 3.05, garage_z)
	gar_light.light_color = Color(1.0, 0.92, 0.76)
	gar_light.light_energy = 1.12
	gar_light.light_specular = 0.32
	gar_light.omni_range = 8.8
	MapArchBuilder.configure_light_distance_fade(gar_light, 28.0, 10.0)
	v_root.add_child(gar_light)

	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(v_root, "EntryPorchSlab", Vector3(front_sign * 7.25, 0.035, 0.0), Vector3(1.5, 0.070, 3.2), stone_brick_mat, true, false),
		"concrete"
	)
	if spare_key_kind != "doormat":
		MapArchBuilder.add_static_box(v_root, "VillaWelcomeMat", Vector3(front_sign * 6.95, 0.073, 0.0), Vector3(0.64, 0.014, 1.15), rug_mat, false)
	# Wave Q3 #334 #4 Fix: Place VillaFoyerPlantN beside front doorway (`z = +1.45`, 5.85m clear of VillaFridge -> 0.00 m^3 overlap!)
	MapArchBuilder.add_scenic_prop(v_root, "VillaFoyerPlantN", Vector3(front_sign * 5.75, 0.0, 1.45), 0.0, "res://assets/models/props/potted_plant.glb", Vector3(0.45, 0.95, 0.45), Color(0.22, 0.50, 0.26), true)
	MapArchBuilder.add_scenic_prop(v_root, "VillaFoyerPlantS", Vector3(front_sign * 5.75, 0.0, 4.65), 0.0, "res://assets/models/props/potted_plant.glb", Vector3(0.45, 0.95, 0.45), Color(0.22, 0.50, 0.26), true)
	# Wave Q3 #334 #4 Fix: Place VillaStudyBookshelf at `vault_side * 0.88` (3.54m clear of VillaCloset at `vault_side * 5.0` -> 0.00 m^3 overlap!)
	MapArchBuilder.add_scenic_prop(v_root, "VillaStudyBookshelf", Vector3(vault_side * 0.88, 0.0, -4.95), 180.0, "res://assets/models/props/bookshelf_tall.glb", Vector3(1.16, 2.02, 0.42), Color(0.36, 0.22, 0.14), true)
	# Against South wall (`z = +4.85`), `rot_y = 0.0` points `-Z` front NORTH into the vault study!
	MapArchBuilder.add_scenic_prop(v_root, "VillaSecurityServer", Vector3(vault_side * 0.95, 0.0, 4.85), 0.0, "res://assets/models/props/server_rack.glb", Vector3(0.76, 1.98, 0.78), Color(0.16, 0.20, 0.26), true)
	MapArchBuilder.add_static_box(v_root, "EntryCanopy", Vector3(front_sign * 7.15, 2.85, 0.0), Vector3(1.3, 0.16, 3.0), marble_mat, false)
	MapArchBuilder.add_static_box(v_root, "VillaBaseboardN", Vector3(0.0, 0.11, -5.30), Vector3(12.6, 0.22, 0.06), gold_trim, false)
	MapArchBuilder.add_static_box(v_root, "VillaBaseboardBack", Vector3(vault_side * 6.30, 0.11, 0.0), Vector3(0.06, 0.22, 10.6), gold_trim, false)
	for vz_col: float in [-1.36, 1.36]:
		var vcol_tag: String = "N" if vz_col < 0.0 else "S"
		MapArchBuilder.add_static_box(v_root, "VillaPorchColBase_%s" % vcol_tag, Vector3(front_sign * 7.68, 0.16, vz_col), Vector3(0.28, 0.28, 0.28), stone_brick_mat, false)
		MapArchBuilder.add_static_box(v_root, "VillaPorchColumn_%s" % vcol_tag, Vector3(front_sign * 7.68, 1.48, vz_col), Vector3(0.18, 2.56, 0.18), marble_mat, false)
		MapArchBuilder.add_static_box(v_root, "VillaPorchColCap_%s" % vcol_tag, Vector3(front_sign * 7.68, 2.74, vz_col), Vector3(0.28, 0.10, 0.28), gold_trim, false)
		MapArchBuilder.add_static_box(v_root, "VillaPorchRail_%s" % vcol_tag, Vector3(front_sign * 7.18, 0.76, vz_col), Vector3(0.92, 0.06, 0.07), iron_mat, false)
	MapArchBuilder.add_box_reflection_probe(
		v_root, "VillaInteriorProbe", Vector3(0.0, 2.2, 0.0), Vector3(13.2, 4.6, 11.2), true, 0.65, Color(0.28, 0.24, 0.22)
	)
	for sz_sconce: float in [-1.58, 1.58]:
		MapArchBuilder.add_porch_wall_sconce_z(
			v_root,
			"VillaPorchSconce_%s" % ("N" if sz_sconce < 0.0 else "S"),
			Vector3(front_sign * 6.68, 2.34, sz_sconce),
			front_sign,
			iron_mat,
			Color(1.0, 0.86, 0.56)
		)
	# Street-facing warm backlit curtained facade windows (clear of VillaBreakerBox at z = -4.25!) + upper foyer transom + South window glow
	MapArchBuilder.add_backlit_facade_window_z(
		v_root, "VillaFrontWin_N", Vector3(front_sign * 6.67, 1.86, -2.80), front_sign, 1.24, 1.48, gold_trim, Color(1.0, 0.82, 0.48)
	)
	MapArchBuilder.add_backlit_facade_window_z(
		v_root, "VillaFrontWin_S", Vector3(front_sign * 6.67, 1.86, 3.20), front_sign, 1.44, 1.48, gold_trim, Color(1.0, 0.80, 0.46)
	)
	MapArchBuilder.add_backlit_facade_window_z(
		v_root, "VillaTransomWin", Vector3(front_sign * 6.67, 3.62, 0.0), front_sign, 1.86, 0.58, gold_trim, Color(1.0, 0.86, 0.56), false
	)
	var v_south_glow: OmniLight3D = OmniLight3D.new()
	v_south_glow.name = "VillaSouthWinWarmBounce"
	v_south_glow.position = Vector3(villa_win_x, 1.42, 4.88)
	v_south_glow.light_color = Color(1.0, 0.80, 0.46)
	v_south_glow.light_energy = 0.46
	v_south_glow.light_specular = 0.10
	v_south_glow.omni_range = 4.2
	MapArchBuilder.configure_light_distance_fade(v_south_glow, 25.0, 8.0)
	v_root.add_child(v_south_glow)

	MapArchBuilder.add_furniture_prop(
		v_root, "ExecutiveVaultDesk", Vector3(vault_side * 4.2, 0.0, 0.0), 90.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.36, 0.22, 0.14)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "VillaStudyDesk", Vector3(vault_side * 2.35, 0.0, -4.45), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.34, 0.21, 0.14)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "MediaConsoleDesk", Vector3(-vault_side * 2.2, 0.0, 3.4), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.32, 0.22, 0.15)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "MasterBed", Vector3(-vault_side * 3.8, 0.0, -3.5), 0.0, "res://assets/models/props/bed_single.glb", Vector3(1.15, 0.65, 2.05), Color(0.52, 0.18, 0.24)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "VillaBedsideLamp", Vector3(front_sign * 2.75, 0.0, -4.95), 180.0, "res://assets/models/props/bedside_lamp.glb", Vector3(0.52, 0.62, 0.44), Color(0.42, 0.26, 0.18)
	)
	var v_bed_glow: OmniLight3D = OmniLight3D.new()
	v_bed_glow.name = "VillaBedsideGlow"
	v_bed_glow.position = Vector3(front_sign * 2.75, 0.98, -4.82)
	v_bed_glow.light_color = Color(1.0, 0.80, 0.44)
	v_bed_glow.light_energy = 0.44
	v_bed_glow.light_specular = 0.10
	v_bed_glow.omni_range = 3.8
	MapArchBuilder.configure_light_distance_fade(v_bed_glow, 22.0, 8.0)
	v_root.add_child(v_bed_glow)

	MapArchBuilder.add_static_box(v_root, "VillaDiningRug", Vector3(front_sign * 1.35, 0.043, -2.35), Vector3(2.15, 0.012, 1.65), rug_mat, false)
	MapArchBuilder.add_furniture_prop(
		v_root, "VillaDiningSet", Vector3(front_sign * 1.35, 0.0, -2.35), 0.0, "res://assets/models/props/dining_table_set.glb", Vector3(1.58, 0.78, 1.04), Color(0.40, 0.25, 0.16)
	)

	MapArchBuilder.add_furniture_prop(
		v_root, "LuxurySofa", Vector3(-vault_side * 4.75, 0.0, 2.6), front_sign * 90.0, "res://assets/models/props/sofa_couch.glb", Vector3(1.85, 0.85, 0.85), Color(0.52, 0.18, 0.22)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "VillaFridge", Vector3(-vault_side * 5.5, 0.0, -4.4), front_sign * 90.0, "res://assets/models/props/kitchen_fridge.glb", Vector3(0.86, 1.88, 0.78), Color(0.24, 0.26, 0.30)
	)
	MapArchBuilder.add_furniture_prop(
		v_root, "VaultFloorLamp", Vector3(vault_side * 5.4, 0.0, 4.3), 0.0, "res://assets/models/props/floor_lamp.glb", Vector3(0.42, 1.65, 0.42), Color(1.0, 0.84, 0.46)
	)
	MapArchBuilder.add_framed_wall_art(v_root, "VaultPainting", Vector3(vault_side * 6.28, 2.35, 0.0), -vault_side * 90.0, Vector2(1.85, 1.15), Color(0.16, 0.22, 0.38), Color(0.95, 0.76, 0.26))
	MapArchBuilder.add_framed_wall_art(v_root, "FoyerPainting", Vector3(-vault_side * 2.5, 2.35, -5.28), 0.0, Vector2(1.65, 1.05), Color(0.42, 0.16, 0.22), Color(0.92, 0.78, 0.38))
	MapArchBuilder.add_static_box(v_root, "VillaCrownMoldingN", Vector3(0.0, 4.28, -5.30), Vector3(12.6, 0.12, 0.08), gold_trim, false)
	MapArchBuilder.spawn_physics_clutter_prop(v_root, "VillaStudyMug", "ceramic_mug", Vector3(vault_side * 2.98, 0.76, -4.68), -22.0)
	MapArchBuilder.spawn_physics_clutter_prop(v_root, "VillaBarBottle", "glass_bottle", Vector3(-vault_side * 2.78, 0.76, 3.55), 16.0)
	MapArchBuilder.spawn_physics_clutter_prop(v_root, "VillaGarageBox", "cardboard_box", Vector3(front_sign * 7.80, 0.02, -5.25), 24.0)

	# Ornate Hanging Crystal Chandeliers (`crystal_chandelier.glb`, 0.92m tall -> y = 3.43m flush under 4.35m ceiling!)
	MapArchBuilder.add_scenic_prop(
		v_root, "VillaFoyerChandelier", Vector3(front_sign * 1.45, 3.43, 0.0), 0.0,
		"res://assets/models/props/crystal_chandelier.glb", Vector3(0.86, 0.92, 0.86), Color(0.96, 0.82, 0.36), false
	)
	var chandelier: OmniLight3D = OmniLight3D.new()
	chandelier.name = "VillaInteriorChandelier"
	chandelier.position = Vector3(front_sign * 1.45, 3.42, 0.0)
	chandelier.light_color = Color(1.0, 0.90, 0.68)
	chandelier.light_energy = 1.24
	chandelier.light_specular = 0.22
	chandelier.omni_range = 12.2
	MapArchBuilder.configure_light_distance_fade(chandelier, 28.0, 10.0)
	v_root.add_child(chandelier)

	MapArchBuilder.add_scenic_prop(
		v_root, "VillaVaultChandelier", Vector3(vault_side * 2.6, 3.43, 0.0), 0.0,
		"res://assets/models/props/crystal_chandelier.glb", Vector3(0.86, 0.92, 0.86), Color(0.96, 0.82, 0.36), false
	)
	var vault_chand_light: OmniLight3D = OmniLight3D.new()
	vault_chand_light.name = "VillaVaultChandelierLight"
	vault_chand_light.position = Vector3(vault_side * 2.6, 3.42, 0.0)
	vault_chand_light.light_color = Color(1.0, 0.88, 0.64)
	vault_chand_light.light_energy = 0.88
	vault_chand_light.light_specular = 0.18
	vault_chand_light.omni_range = 8.8
	MapArchBuilder.configure_light_distance_fade(vault_chand_light, 26.0, 9.0)
	v_root.add_child(vault_chand_light)

	# Wave 5 + Wave C3 Deep Simulation Props: MountedSafe3D, Searchable Drawer & Cabinet, LightSwitch, BreakerBox, AlarmKeypad + Desk PIN Note, ACUnit, & Melee-Reachable Ceiling SmokeDetector3D (`y = 3.15m`)!
	var villa_world_aabb: AABB = AABB(center + Vector3(-6.35, -0.2, -5.35), Vector3(12.7, 4.65, 10.7))

	# Structural foyer walnut & gold-molded ceiling beam + drop-stem (`0` exterior stone-brick texture on interior ceiling!)
	MapArchBuilder.add_static_box(
		v_root, "VillaCeilingBeam", Vector3(front_sign * 2.8, 4.18, 0.0), Vector3(0.38, 0.28, 10.8), beam_walnut_mat, false
	)
	MapArchBuilder.add_static_box(
		v_root, "VillaCeilingBeamGoldTrim", Vector3(front_sign * 2.8, 4.03, 0.0), Vector3(0.42, 0.04, 10.8), gold_trim, false
	)
	MapArchBuilder.add_static_box(
		v_root, "VillaDetectorConduitStem", Vector3(front_sign * 2.8, 3.59, 0.0), Vector3(0.07, 0.84, 0.07), iron_mat, false
	)
	MapArchBuilder.add_static_box(
		v_root, "VillaDetectorJunctionBox", Vector3(front_sign * 2.8, 3.17, 0.0), Vector3(0.30, 0.05, 0.30), iron_mat, false
	)
	var smoke_node: Node3D = _spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/smoke_detector_3d.tscn",
		"res://entities/interactables/smoke_detector_3d.gd",
		"VillaSmokeDetector",
		Vector3(front_sign * 2.8, 3.15, 0.0),
		0.0,
		{"house_id": villa_name, "house_interior_aabb_world": villa_world_aabb}
	)
	if smoke_node == null:
		MapArchBuilder.add_scenic_prop(
			v_root, "VillaSmokeDetector", Vector3(front_sign * 2.8, 3.15, 0.0), 0.0,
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
		-front_sign * 90.0,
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
	_link_smoke_detector_to_breaker(smoke_node, v_breaker)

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

	# Wave C1 + Wave C3: Dual-Beam Rhythmic Vault-Arch LaserTripwire3D, Study-Table Luxury Laptop, & Yard GuardDog3D!
	var v_laser: Node3D = _spawn_wave5_interactable(
		v_root,
		"res://entities/interactables/laser_tripwire_3d.tscn",
		"res://entities/interactables/laser_tripwire_3d.gd",
		"VillaVaultLaser",
		Vector3(0.0, 0.92, 0.0),
		0.0,
		{
			"beam_length": 2.32,
			"span_length": 2.32,
			"dual_beam": true,
			"house_id": villa_name,
			"house_interior_aabb_world": villa_world_aabb,
		}
	)
	_align_laser_tripwire_and_link_breaker(v_laser, true, v_breaker)
	MapArchBuilder.add_laser_hazard_floor_striping(v_root, "VillaVaultLaserHazard", Vector3(0.0, 0.0, 0.0), true, 2.28, 0.48)
	_spawn_world_loot_item(v_root, "VillaLuxuryLaptop", "luxury_laptop", Vector3(vault_side * 2.35, 0.84, -4.45))
	_spawn_villa_yard_guard_dog(
		"GuardDog_%s" % villa_name,
		center + Vector3(front_sign * 8.2, 0.0, 3.6),
		PackedVector3Array([
			center + Vector3(front_sign * 8.2, 0.0, 6.6),
			center + Vector3(front_sign * 8.2, 0.0, -3.2),
		])
	)

	# Estate Wrought-Iron & Stone-Pillar Yard Fence (`|x| = 8.25`, 2.55m clear of GuardDog, 6.6m wide open driveway gate + 3.7m open foyer walkway!)
	MapArchBuilder.add_stone_walkway_slabs_x(
		v_root, "VillaMarbleWalkway", front_sign * 8.0, front_sign * 11.2, 0.0, 1.84, marble_mat, gold_trim
	)
	MapArchBuilder.add_wrought_iron_fence_segment_z(
		v_root, "VillaIronFenceNorth", front_sign * 10.75, -5.65, -1.85, iron_mat, stone_brick_mat, gold_trim
	)
	MapArchBuilder.add_wrought_iron_fence_segment_z(
		v_root, "VillaIronFenceSouth", front_sign * 10.75, 1.85, 5.65, iron_mat, stone_brick_mat, gold_trim
	)
	# Collidable Driveway Gate Pillars (`"nav_wall_obstacle"`) & 90-deg swung-open gate leaves (`6.34m` unobstructed car exit!)
	for gz_gate: float in [-12.35, -5.65]:
		var g_tag: String = "N" if gz_gate < -9.0 else "S"
		MapArchBuilder.add_static_box(v_root, "DriveGatePillar_%s" % g_tag, Vector3(front_sign * 10.75, 0.72, gz_gate), Vector3(0.36, 1.44, 0.36), stone_brick_mat, true, true)
		MapArchBuilder.add_static_box(v_root, "DriveGateCap_%s" % g_tag, Vector3(front_sign * 10.75, 1.48, gz_gate), Vector3(0.42, 0.09, 0.42), gold_trim, false)
		MapArchBuilder.add_static_box(
			v_root, "DriveOpenGateLeaf_%s" % g_tag,
			Vector3(front_sign * 10.05, 0.68, gz_gate + (0.18 if gz_gate < -9.0 else -0.18)),
			Vector3(1.24, 1.12, 0.06),
			iron_mat,
			false
		)

	MapArchBuilder.add_scenic_prop(
		v_root, "VillaMailbox", Vector3(front_sign * 10.95, 0.0, 2.25), -front_sign * 90.0, "res://assets/models/props/street_mailbox.glb", Vector3(0.38, 1.15, 0.38), Color(0.18, 0.20, 0.26), true, true
	)
	var eff_villa_id: String = (
		scene_villa_id
		if not scene_villa_id.is_empty()
		else villa_name.trim_suffix("_East_Shell").trim_suffix("_West_Shell").trim_suffix("_Shell")
	)
	var villa_door: Node3D = (
		get_node_or_null("%s/VillaFrontDoor" % eff_villa_id)
		if get_node_or_null("%s/VillaFrontDoor" % eff_villa_id) != null
		else get_node_or_null("%s/FrontDoor" % eff_villa_id)
	) as Node3D
	# Season 6: Villa Mailbox MicroCamera3D mount anchor (lens aimed straight toward villa foyer & yard!)
	_spawn_season6_interactable_or_prop(
		v_root,
		"res://entities/security/micro_camera_3d.tscn",
		"res://entities/security/micro_camera_3d.gd",
		"res://assets/models/tools/micro_camera.glb",
		"VillaMailboxMicroCamera",
		Vector3(front_sign * 10.95, 1.16, 2.25),
		front_sign * 90.0,
		{"house_id": eff_villa_id, "is_planted": false},
		Vector3(0.10, 0.08, 0.10),
		Color(0.16, 0.20, 0.26)
	)
	# Season 6: Grounded Hidden Outdoor SpareKeyPickup3D on Villa porch slab (0.0mm mid-air levitation!)
	var v_sk_pos: Vector3 = Vector3(front_sign * 6.98, 0.071, 0.0)
	var v_sk_label: String = "Thảm thêu hiên biệt thự"
	if spare_key_kind == "planter":
		MapArchBuilder.add_scenic_prop(
			v_root, "VillaPorchKeyPlanter", Vector3(front_sign * 7.02, 0.070, -1.02), 0.0,
			"res://assets/models/props/potted_plant.glb", Vector3(0.40, 0.76, 0.40), Color(0.22, 0.50, 0.26), false
		)
		v_sk_pos = Vector3(front_sign * 7.18, 0.071, -0.78)
		v_sk_label = "Đáy chậu cảnh hiên biệt thự"
	var villa_key_node: Node3D = _spawn_season6_interactable_or_prop(
		v_root,
		"res://entities/world/spare_key_pickup_3d.tscn",
		"res://entities/world/spare_key_pickup_3d.gd",
		"res://assets/models/loot/spare_key.glb",
		"VillaOutdoorSpareKey",
		v_sk_pos,
		0.0,
		{"house_id": eff_villa_id, "hiding_spot_kind": spare_key_kind, "hiding_spot_label_vi": v_sk_label},
		Vector3(0.16, 0.04, 0.18),
		Color(0.95, 0.80, 0.28)
	)
	_link_spare_key_to_door(villa_key_node, villa_door, eff_villa_id)
	# Season 6: Exterior SmartAlarmBox3D Wire-Cut Sabotage Box (linked ONLY to VillaVaultLaser, NEVER to VillaBreakerBox!)
	var v_smart_alarm: Node3D = _spawn_season6_interactable_or_prop(
		v_root,
		"res://entities/security/smart_alarm_box_3d.tscn",
		"res://entities/security/smart_alarm_box_3d.gd",
		"res://assets/models/props/breaker_box.glb",
		"VillaSmartAlarmBox",
		Vector3(front_sign * 6.70, 1.42, 4.68),
		front_sign * 90.0,
		{"house_id": eff_villa_id, "correct_wire_index": wire_correct_idx},
		Vector3(0.36, 0.48, 0.16),
		Color(0.18, 0.34, 0.46)
	)
	_link_smart_alarm_to_laser(v_smart_alarm, v_laser, eff_villa_id)
	MapArchBuilder.add_scenic_prop(
		v_root, "VillaGardenPine", Vector3(vault_side * 8.4, 0.0, 2.5), 15.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.4, 0.5), Color(0.16, 0.42, 0.22), true, true, 1.15
	)


func _build_suburb_01_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -60.0, -38.0, 54.0)
	_build_police_facade_accents(arch, -46.0)

	_build_suburban_house_shell(
		arch, "SuburbanHouse_01_Shell", Vector3(-16.0, 0.0, 27.0), true, Color(0.46, 0.52, 0.60),
		PackedStringArray(["debit_card", "gold_ring"]), PackedStringArray(["gold_watch", "cash_bundle"]),
		"SuburbanHouse_01", "doormat"
	)
	_build_suburban_house_shell(
		arch, "SuburbanHouse_02_Shell", Vector3(16.0, 0.0, 27.0), false, Color(0.56, 0.48, 0.40),
		PackedStringArray(["arcade_voucher", "gold_ring"]), PackedStringArray(["debit_card", "gold_watch"]),
		"SuburbanHouse_02", "mailbox"
	)
	_build_suburban_house_shell(
		arch, "SuburbanHouse_03_Shell", Vector3(-16.0, 0.0, 8.0), true, Color(0.44, 0.55, 0.48),
		PackedStringArray(["debit_card", "arcade_voucher"]), PackedStringArray(["gold_ring", "cash_bundle"]),
		"SuburbanHouse_03", "planter"
	)

	_build_rich_villa_shell(
		arch, "RichHouse_01_East_Shell", Vector3(19.0, 0.0, 6.0), false, "4826",
		PackedInt32Array([24, 68, 15]), PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"]),
		"RichHouse_01", "planter", 1
	)
	_build_rich_villa_shell(
		arch, "RichHouse_02_West_Shell", Vector3(-19.0, 0.0, -14.0), true, "7391",
		PackedInt32Array([42, 15, 80]), PackedStringArray(["gold_card", "black_card", "cash_bundle"]),
		"RichHouse_02", "doormat", 2
	)

	_spawn_street_atm_kiosk(arch, "StreetATM_SouthEast", Vector3(7.35, 0.05, 34.0), 90.0)
	_spawn_street_atm_kiosk(arch, "StreetATM_MidWest", Vector3(-7.35, 0.05, 19.8), -90.0)
	_spawn_street_atm_kiosk(arch, "StreetATM_NorthEast", Vector3(7.35, 0.05, -10.5), 90.0)

	MapArchBuilder.add_scenic_prop(arch, "LotPine_SW", Vector3(-16.8, 0.0, 39.0), 10.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotOak_SE", Vector3(13.5, 0.0, 38.5), -20.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.20, 0.46, 0.24), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotPine_MidE", Vector3(15.0, 0.0, 18.0), 32.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotOak_NorthE", Vector3(14.5, 0.0, -16.0), -14.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.20, 0.46, 0.24), true, true)
	MapArchBuilder.add_scenic_prop(arch, "LotPine_NorthW", Vector3(-13.0, 0.0, -31.0), 22.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true)

	MapArchBuilder.populate_lawn_grass_multimesh(
		arch, "DistrictWindGrass", Rect2(-26.8, -36.5, 53.6, 85.5), _footprint_exclusions, 1550, 101, 7.9
	)
	MapArchBuilder.populate_firefly_motes_multimesh(
		arch, "DistrictFireflyMotes", Rect2(-26.0, -35.5, 52.0, 82.0), _footprint_exclusions, 160, 1101, 7.9
	)
	_spawn_villa_yard_guard_dog(
		"GuardDog_SuburbWest",
		Vector3(-9.2, 0.0, 23.0),
		PackedVector3Array([Vector3(-9.2, 0.0, 33.4), Vector3(-9.2, 0.0, 13.5)])
	)
	_spawn_villa_yard_guard_dog(
		"GuardDog_SuburbEast",
		Vector3(9.2, 0.0, 26.0),
		PackedVector3Array([Vector3(9.2, 0.0, 33.4), Vector3(9.2, 0.0, 18.5)])
	)
	_spawn_street_police_interceptor("StreetPoliceInterceptor", Vector3(-2.6, 0.05, -28.0), -28.0, 30.0)
	_spawn_street_armored_truck("StreetArmoredTruck", Vector3(2.6, 0.05, 16.0), -26.0, 30.0)


func _build_mansion_district_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -62.0, -39.5, 54.0)
	_build_police_facade_accents(arch, -48.0)

	_build_rich_villa_shell(
		arch, "Mansion_East_A_Shell", Vector3(19.0, 0.0, 22.0), false, "5194",
		PackedInt32Array([30, 75, 12]), PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"]),
		"Mansion_East_A", "planter", 1
	)
	_build_rich_villa_shell(
		arch, "Mansion_West_B_Shell", Vector3(-19.0, 0.0, 18.0), true, "8642",
		PackedInt32Array([18, 64, 36]), PackedStringArray(["black_card", "gold_card", "cash_bundle"]),
		"Mansion_West_B", "doormat", 0
	)
	_build_rich_villa_shell(
		arch, "Mansion_East_C_Shell", Vector3(19.0, 0.0, -8.0), false, "9037",
		PackedInt32Array([55, 20, 88]), PackedStringArray(["black_card", "crypto_wallet", "gold_card"]),
		"Mansion_East_C", "planter", 2
	)

	_spawn_street_atm_kiosk(arch, "StreetATM_BoulevardSE", Vector3(7.35, 0.05, 33.5), 90.0)
	_spawn_street_atm_kiosk(arch, "StreetATM_BoulevardMidW", Vector3(-7.35, 0.05, 2.5), -90.0)
	_spawn_street_atm_kiosk(arch, "StreetATM_BoulevardNE", Vector3(7.35, 0.05, -24.5), 90.0)

	MapArchBuilder.add_scenic_prop(arch, "BoulevardPine1", Vector3(-16.8, 0.0, 35.0), 15.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true, 1.15)
	MapArchBuilder.add_scenic_prop(arch, "BoulevardOak2", Vector3(13.5, 0.0, 36.0), -25.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.20, 0.46, 0.24), true, true, 1.15)
	MapArchBuilder.add_scenic_prop(arch, "BoulevardPine3", Vector3(-14.5, 0.0, -24.0), 40.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.16, 0.42, 0.22), true, true, 1.15)

	MapArchBuilder.populate_lawn_grass_multimesh(
		arch, "DistrictWindGrass", Rect2(-26.8, -37.5, 53.6, 86.5), _footprint_exclusions, 1550, 202, 7.9
	)
	MapArchBuilder.populate_firefly_motes_multimesh(
		arch, "DistrictFireflyMotes", Rect2(-26.0, -36.5, 52.0, 83.0), _footprint_exclusions, 175, 2202, 7.9
	)
	_spawn_street_police_interceptor("StreetPoliceInterceptor", Vector3(-2.6, 0.05, -28.0), -28.0, 30.0)
	_spawn_street_armored_truck("StreetArmoredTruck", Vector3(2.6, 0.05, 16.0), -26.0, 30.0)


func _build_secret_vault_exterior_spine(arch: Node3D) -> void:
	var grass_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("grass_turf.png", Color(0.22, 0.38, 0.24), 0.24, 0.94, 0.0)
	var road_mat: Material = MapArchBuilder.make_wet_asphalt_material(Color(0.24, 0.26, 0.31), 0.28)
	var walk_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.46, 0.49, 0.54), 0.36, 0.86, 0.04)
	var curb_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.56, 0.59, 0.64), 0.50, 0.84, 0.04)
	var plaza_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.36, 0.40, 0.48), 0.32, 0.88, 0.06)
	var line_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.95, 0.78, 0.20), 0.5, 0.1, Color(0.25, 0.18, 0.03), 0.45
	)
	var xwalk_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.95, 0.96, 0.98), 0.46, 0.06, Color(0.22, 0.24, 0.28), 0.34
	)
	var grate_iron_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.11, 0.13, 0.17), 0.36, 0.82)
	var drain_void_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.02, 0.025, 0.035), 0.95, 0.0)

	var z_terrain_min: float = -62.0
	var z_max: float = 52.0
	var terrain_span: float = z_max - z_terrain_min
	var terrain_mid: float = (z_terrain_min + z_max) * 0.5
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(
			arch, "GroundTerrain", Vector3(0.0, -0.3, terrain_mid), Vector3(112.0, 0.6, terrain_span + 28.0), grass_mat, true, false
		),
		"grass"
	)

	# South Approach Boulevard (`z = +18.5 .. +52.0` — strictly outside SecretVaultComplex `z in [-8, +16]`!)
	var s_min: float = 18.5
	var s_span: float = z_max - s_min
	var s_mid: float = (s_min + z_max) * 0.5
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "MainAsphaltRoad", Vector3(0.0, -0.02, s_mid), Vector3(11.0, 0.064, s_span), road_mat, true, false),
		"asphalt"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SidewalkWest", Vector3(-6.6, 0.036, s_mid), Vector3(2.2, 0.072, s_span), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SidewalkEast", Vector3(6.6, 0.036, s_mid), Vector3(2.2, 0.072, s_span), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.add_static_box(arch, "CurbWest", Vector3(-5.55, 0.05, s_mid), Vector3(0.18, 0.10, s_span), curb_mat, false)
	MapArchBuilder.add_static_box(arch, "CurbEast", Vector3(5.55, 0.05, s_mid), Vector3(0.18, 0.10, s_span), curb_mat, false)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "VaultSouthForecourt", Vector3(0.0, 0.035, 21.6), Vector3(29.0, 0.070, 10.6), plaza_mat, true, false),
		"concrete"
	)

	var dash_z: float = 21.0
	var dash_idx: int = 0
	while dash_z <= z_max - 4.0:
		if absf(dash_z - 28.5) >= 2.7 and absf(dash_z - 37.2) >= 2.7:
			MapArchBuilder.add_static_box(
				arch, "RoadDash_%d" % dash_idx, Vector3(0.0, 0.026, dash_z), Vector3(0.20, 0.01, 2.6), line_mat, false
			)
			dash_idx += 1
		dash_z += 5.2

	MapArchBuilder.add_street_lamp(arch, "StreetLamp_SouthW", Vector3(-7.2, 0.0, 38.0))
	MapArchBuilder.add_street_lamp(arch, "StreetLamp_SouthE", Vector3(7.2, 0.0, 31.0))
	MapArchBuilder.add_street_lamp(arch, "StreetLamp_PlazaW", Vector3(-14.6, 0.0, 20.5))
	MapArchBuilder.add_street_lamp(arch, "StreetLamp_PlazaE", Vector3(14.6, 0.0, 20.5))
	_build_street_crosswalk_and_drains(arch, 28.5, 37.2, xwalk_mat, grate_iron_mat, drain_void_mat)
	MapArchBuilder.add_scenic_prop(arch, "VaultStreetSignW", Vector3(-7.28, 0.05, 26.8), 180.0, "res://assets/models/props/street_sign_post.glb", Vector3(0.26, 2.46, 0.26), Color(0.14, 0.44, 0.28), true, true)
	MapArchBuilder.add_scenic_prop(arch, "VaultStreetSignE", Vector3(7.28, 0.05, 39.2), 180.0, "res://assets/models/props/street_sign_post.glb", Vector3(0.26, 2.46, 0.26), Color(0.14, 0.44, 0.28), true, true)

	# North Police Precinct Service Road (`z = -39.5 .. -10.5` — strictly outside SecretVaultComplex!)
	var n_min: float = -39.5
	var n_max: float = -10.5
	var n_span: float = n_max - n_min
	var n_mid: float = (n_min + n_max) * 0.5
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "NorthPrecinctRoad", Vector3(0.0, -0.02, n_mid), Vector3(11.0, 0.064, n_span), road_mat, true, false),
		"asphalt"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "NorthSidewalkWest", Vector3(-6.6, 0.036, n_mid), Vector3(2.2, 0.072, n_span), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "NorthSidewalkEast", Vector3(6.6, 0.036, n_mid), Vector3(2.2, 0.072, n_span), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.add_static_box(arch, "NorthCurbWest", Vector3(-5.55, 0.05, n_mid), Vector3(0.18, 0.10, n_span), curb_mat, false)
	MapArchBuilder.add_static_box(arch, "NorthCurbEast", Vector3(5.55, 0.05, n_mid), Vector3(0.18, 0.10, n_span), curb_mat, false)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "StationForecourt", Vector3(0.0, 0.035, n_min - 1.5), Vector3(15.6, 0.070, 3.2), plaza_mat, true, false),
		"concrete"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "VaultNorthExitPad", Vector3(0.0, 0.035, -9.4), Vector3(9.6, 0.070, 2.2), plaza_mat, true, false),
		"concrete"
	)

	var n_dash_z: float = n_min + 3.0
	while n_dash_z <= n_max - 2.5:
		MapArchBuilder.add_static_box(
			arch, "RoadDash_%d" % dash_idx, Vector3(0.0, 0.026, n_dash_z), Vector3(0.20, 0.01, 2.6), line_mat, false
		)
		n_dash_z += 5.2
		dash_idx += 1

	MapArchBuilder.add_street_lamp(arch, "StreetLamp_NorthW", Vector3(-7.2, 0.0, -16.0))
	MapArchBuilder.add_street_lamp(arch, "StreetLamp_NorthE", Vector3(7.2, 0.0, -30.0))

	_footprint_exclusions.append(Rect2(-14.2, 33.2, 8.9, 17.9))
	_footprint_exclusions.append(Rect2(-15.5, 16.0, 31.0, 11.2))
	var chop_apron_sv: StandardMaterial3D = MapArchBuilder.make_textured_mat("asphalt_road.png", Color(0.28, 0.30, 0.35), 0.34, 0.88, 0.04)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "ChopShopDriveApron", Vector3(-10.15, -0.02, 41.2), Vector3(5.0, 0.06, 14.8), chop_apron_sv, true, false),
		"asphalt"
	)
	_spawn_chop_bay_hydraulic_lift(arch, Vector3(-10.4, 0.0, 37.2))
	_spawn_street_atm_kiosk(arch, "StreetATM_VaultPlazaW", Vector3(-7.35, 0.05, 32.5), -90.0)
	_spawn_street_atm_kiosk(arch, "StreetATM_VaultPlazaE", Vector3(7.35, 0.05, 43.0), 90.0)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SouthHorizonRoad", Vector3(0.0, -0.02, 62.0), Vector3(11.0, 0.06, 20.0), chop_apron_sv, true, false),
		"asphalt"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SouthHorizonSidewalkW", Vector3(-6.6, 0.035, 62.0), Vector3(2.2, 0.070, 20.0), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(arch, "SouthHorizonSidewalkE", Vector3(6.6, 0.035, 62.0), Vector3(2.2, 0.070, 20.0), walk_mat, true, false),
		"concrete"
	)
	MapArchBuilder.add_static_box(arch, "SouthRoadblockBarricade", Vector3(0.0, 0.48, 55.2), Vector3(9.4, 0.96, 0.42), curb_mat, true)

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


func _build_secret_vault_geometry(arch: Node3D) -> void:
	_build_secret_vault_exterior_spine(arch)
	_build_police_facade_accents(arch, -48.0)

	_footprint_exclusions.append(Rect2(-17.0, -9.0, 34.0, 26.0))

	var steel_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.48, 0.53, 0.63), 0.35, 0.68, 0.14)
	var marble_bulkhead_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("plaster_siding.png", Color(0.46, 0.51, 0.60), 0.38, 0.68, 0.12)
	var floor_vault_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.44, 0.49, 0.58), 0.30, 0.72, 0.10)
	var gold_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(1.0, 0.80, 0.18), 0.20, 0.92, Color(0.32, 0.22, 0.03), 0.75
	)

	var vault: Node3D = Node3D.new()
	vault.name = "SecretVaultComplex"
	vault.position = Vector3(0.0, 0.0, 4.0)
	arch.add_child(vault)

	MapArchBuilder.tag_footstep_surface(
		MapArchBuilder.add_static_box(vault, "VaultFloor", Vector3(0.0, 0.036, 0.0), Vector3(31.8, 0.072, 23.8), floor_vault_mat, true, false),
		"concrete"
	)
	MapArchBuilder.add_static_box(vault, "VaultRoof", Vector3(0.0, 5.2, 0.0), Vector3(32.4, 0.5, 24.4), steel_mat, true, false)
	MapArchBuilder.add_static_box(vault, "VaultCornice", Vector3(0.0, 5.52, 0.0), Vector3(32.8, 0.18, 24.8), gold_mat, false)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultSouthFront", Vector3(0.0, 0.0, 12.0), 32.0, 5.0, 0.45, 0.0, 1.10, 2.20, steel_mat)
	MapArchBuilder.add_door_frame_trim_x(vault, "VaultSouthDoorTrim", Vector3(0.0, 0.0, 12.0), 0.0, 1.10, 2.20, 0.45, gold_mat)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultNorthExit", Vector3(0.0, 0.0, -12.0), 32.0, 5.0, 0.45, 0.0, 1.10, 2.20, steel_mat)
	MapArchBuilder.add_door_frame_trim_x(vault, "VaultNorthDoorTrim", Vector3(0.0, 0.0, -12.0), 0.0, 1.10, 2.20, 0.45, gold_mat)
	MapArchBuilder.add_static_box(vault, "VaultWestWall", Vector3(-16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultEastWall", Vector3(16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	# Wave Q3 #334 #5 Fix: Sculpted Collared & Fluted Neoclassical Bullion Columns (0 overlap with blast beams!)
	_build_sculpted_vault_gold_pillar(vault, "VaultGoldPillarL", Vector3(-6.0, 0.0, 0.0), steel_mat, marble_bulkhead_mat)
	_build_sculpted_vault_gold_pillar(vault, "VaultGoldPillarR", Vector3(6.0, 0.0, 0.0), steel_mat, marble_bulkhead_mat)
	_upgrade_vault_lockers_to_steel_cabinets()

	# Full-Width Interior Marble & Gold Security Chokepoint Archways Anchoring VaultLaserSouth & VaultLaserNorth!
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultSecurityBulkheadSouth", Vector3(0.0, 0.0, 9.8), 31.6, 5.0, 0.38, 0.0, 2.80, 3.35, marble_bulkhead_mat)
	MapArchBuilder.add_door_frame_trim_x(vault, "VaultChokeTrimSouth", Vector3(0.0, 0.0, 9.8), 0.0, 2.80, 3.35, 0.38, gold_mat)
	MapArchBuilder.add_static_box(vault, "VaultArchPillarSL", Vector3(-1.52, 1.72, 9.8), Vector3(0.28, 3.44, 0.54), gold_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultArchPillarSR", Vector3(1.52, 1.72, 9.8), Vector3(0.28, 3.44, 0.54), gold_mat, true)

	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultSecurityBulkheadNorth", Vector3(0.0, 0.0, -10.2), 31.6, 5.0, 0.38, 0.0, 2.80, 3.35, marble_bulkhead_mat)
	MapArchBuilder.add_door_frame_trim_x(vault, "VaultChokeTrimNorth", Vector3(0.0, 0.0, -10.2), 0.0, 2.80, 3.35, 0.38, gold_mat)
	MapArchBuilder.add_static_box(vault, "VaultArchPillarNL", Vector3(-1.52, 1.72, -10.2), Vector3(0.28, 3.44, 0.54), gold_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultArchPillarNR", Vector3(1.52, 1.72, -10.2), Vector3(0.28, 3.44, 0.54), gold_mat, true)

	MapArchBuilder.add_architectural_wall_plaque(
		vault, "VaultFasciaSign", Vector3(0.0, 3.65, 12.26), 0.0, Vector2(5.4, 0.56), "FEDERAL BULLION VAULT", Color(1.0, 0.84, 0.28), 0.0062
	)
	for fx_sign: float in [-4.2, 4.2]:
		var fac_spot: SpotLight3D = SpotLight3D.new()
		fac_spot.name = "VaultFacadeSpot_%s" % str(fx_sign)
		fac_spot.position = Vector3(fx_sign, 4.55, 13.4)
		fac_spot.rotation_degrees = Vector3(-52.0, 180.0, 0.0)
		fac_spot.light_color = Color(1.0, 0.88, 0.64)
		fac_spot.light_energy = 1.65
		fac_spot.spot_range = 12.0
		fac_spot.spot_angle = 56.0
		MapArchBuilder.configure_light_distance_fade(fac_spot, 32.0, 10.0)
		vault.add_child(fac_spot)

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
	# Mounted safes placed at local `z = -3.0` (world `z = +1.0`), 6.5m clear of VaultLockerWest/East at world `z = +7.5` (`0.00 m³` AABB overlap!)
	_spawn_wave5_interactable(
		vault, "res://entities/interactables/mounted_safe_3d.tscn", "res://entities/interactables/mounted_safe_3d.gd",
		"VaultMountedSafeWest", Vector3(-15.1, 0.0, -3.0), 90.0,
		{"combo_digits": PackedInt32Array([10, 50, 90]), "contained_item_ids": PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"])},
		Vector3(0.88, 1.05, 0.82)
	)
	_spawn_wave5_interactable(
		vault, "res://entities/interactables/mounted_safe_3d.tscn", "res://entities/interactables/mounted_safe_3d.gd",
		"VaultMountedSafeEast", Vector3(15.1, 0.0, -3.0), -90.0,
		{"combo_digits": PackedInt32Array([77, 33, 11]), "contained_item_ids": PackedStringArray(["black_card", "crypto_wallet", "cash_bundle"])},
		Vector3(0.88, 1.05, 0.82)
	)
	var vb_node: Node3D = _spawn_wave5_interactable(
		vault, "res://entities/interactables/breaker_box_3d.tscn", "res://entities/interactables/breaker_box_3d.gd",
		"VaultBreakerBox", Vector3(-15.72, 1.45, 10.9), 90.0
	)
	_configure_light_zone_world_aabb(vb_node, vault_world_aabb)

	MapArchBuilder.add_static_box(
		vault, "VaultDetectorConduit", Vector3(0.0, 4.06, 1.8), Vector3(0.08, 1.78, 0.08), steel_mat, false
	)
	MapArchBuilder.add_static_box(
		vault, "VaultDetectorJunction", Vector3(0.0, 3.17, 1.8), Vector3(0.32, 0.05, 0.32), gold_mat, false
	)
	var v_smoke: Node3D = _spawn_wave5_interactable(
		vault,
		"res://entities/interactables/smoke_detector_3d.tscn",
		"res://entities/interactables/smoke_detector_3d.gd",
		"VaultSmokeDetector",
		Vector3(0.0, 3.15, 1.8),
		0.0,
		{"house_id": "SecretVaultComplex", "house_interior_aabb_world": vault_world_aabb}
	)
	_link_smoke_detector_to_breaker(v_smoke, vb_node)

	# Wave C3: Dual-Beam Security Archway LaserTripwire3D Barriers & Executive Laptops inside Secret Vault
	var v_laser_s: Node3D = _spawn_wave5_interactable(
		vault,
		"res://entities/interactables/laser_tripwire_3d.tscn",
		"res://entities/interactables/laser_tripwire_3d.gd",
		"VaultLaserSouth",
		Vector3(0.0, 0.92, 9.8),
		0.0,
		{"beam_length": 2.76, "span_length": 2.76, "dual_beam": true, "house_interior_aabb_world": vault_world_aabb}
	)
	_align_laser_tripwire_and_link_breaker(v_laser_s, false, vb_node)
	MapArchBuilder.add_laser_hazard_floor_striping(vault, "VaultLaserHazardSouth", Vector3(0.0, 0.0, 9.8), false, 2.72, 0.62)
	var v_laser_n: Node3D = _spawn_wave5_interactable(
		vault,
		"res://entities/interactables/laser_tripwire_3d.tscn",
		"res://entities/interactables/laser_tripwire_3d.gd",
		"VaultLaserNorth",
		Vector3(0.0, 0.92, -10.2),
		0.0,
		{"beam_length": 2.76, "span_length": 2.76, "dual_beam": true, "house_interior_aabb_world": vault_world_aabb}
	)
	_align_laser_tripwire_and_link_breaker(v_laser_n, false, vb_node)
	MapArchBuilder.add_laser_hazard_floor_striping(vault, "VaultLaserHazardNorth", Vector3(0.0, 0.0, -10.2), false, 2.72, 0.62)
	var vault_smart_alarm: Node3D = _spawn_season6_interactable_or_prop(
		vault,
		"res://entities/security/smart_alarm_box_3d.tscn",
		"res://entities/security/smart_alarm_box_3d.gd",
		"res://assets/models/props/breaker_box.glb",
		"VaultSmartAlarmBox",
		Vector3(2.85, 1.42, 12.26),
		0.0,
		{"house_id": "SecretVaultComplex", "correct_wire_index": 0},
		Vector3(0.36, 0.48, 0.16),
		Color(0.18, 0.34, 0.46)
	)
	_link_smart_alarm_to_laser(vault_smart_alarm, v_laser_s, "SecretVaultComplex")
	_link_smart_alarm_to_laser(vault_smart_alarm, v_laser_n, "SecretVaultComplex")

	# Structural Steel Blast Ribs spaced cleanly at `z in [-7.6, -2.1, +2.1, +7.6]` (`0.00 m^3` overlap with `z = 0.0` VaultGoldPillarL/R, safes & lockers!)
	var blast_rib_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.21, 0.27), 0.46, 0.76)
	var rib_z_list: Array[float] = [-7.6, -2.1, 2.1, 7.6]
	for rib_i: int in range(rib_z_list.size()):
		var rz_b: float = rib_z_list[rib_i]
		MapArchBuilder.add_static_box(vault, "VaultBlastBeamTop_%d" % rib_i, Vector3(0.0, 4.82, rz_b), Vector3(31.4, 0.30, 0.36), blast_rib_mat, false)
		for side_b: float in [-1.0, 1.0]:
			var b_tag: String = "W" if side_b < 0.0 else "E"
			MapArchBuilder.add_static_box(vault, "VaultBlastCol_%s_%d" % [b_tag, rib_i], Vector3(side_b * 15.58, 2.48, rz_b), Vector3(0.36, 4.96, 0.40), blast_rib_mat, false)
			MapArchBuilder.add_static_box(vault, "VaultBlastGusset_%s_%d" % [b_tag, rib_i], Vector3(side_b * 14.95, 4.46, rz_b), Vector3(0.95, 0.40, 0.28), gold_mat, false)

	# Elevated Armored Security Control Overlook Mezzanine (`y = 2.95..4.65m` on West wall, 0 floor/camera obstruction!)
	var booth_glass_mat: Material = MapArchBuilder.make_stylized_glass_material(
		Color(0.12, 0.26, 0.38, 0.30), Color(0.46, 0.86, 1.0, 1.0)
	)
	var booth_screen_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.20, 0.76, 0.94), 0.45, 0.10, Color(0.16, 0.68, 0.90), 1.05
	)
	var booth: Node3D = Node3D.new()
	booth.name = "VaultOverlookBooth"
	booth.position = Vector3(-14.85, 3.05, 0.2)
	vault.add_child(booth)
	MapArchBuilder.add_static_box(booth, "BoothDeckSlab", Vector3(0.0, 0.0, 0.0), Vector3(1.85, 0.18, 4.4), blast_rib_mat, false)
	MapArchBuilder.add_static_box(booth, "BoothKneeWall", Vector3(0.84, 0.38, 0.0), Vector3(0.16, 0.58, 4.4), marble_bulkhead_mat, false)
	MapArchBuilder.add_static_box(booth, "BoothHeaderBeam", Vector3(0.84, 1.48, 0.0), Vector3(0.18, 0.20, 4.4), gold_mat, false)
	var b_glass: MeshInstance3D = MapArchBuilder.add_static_box(booth, "BoothObservationGlass", Vector3(0.84, 1.02, 0.0), Vector3(0.04, 0.76, 4.16), booth_glass_mat, false) as MeshInstance3D
	if b_glass != null:
		b_glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for side_bw: float in [-2.12, 2.12]:
		MapArchBuilder.add_static_box(booth, "BoothEndWall_%s" % ("N" if side_bw < 0.0 else "S"), Vector3(0.0, 0.78, side_bw), Vector3(1.85, 1.42, 0.16), blast_rib_mat, false)
		MapArchBuilder.add_static_box(booth, "BoothCorbel_%s" % ("N" if side_bw < 0.0 else "S"), Vector3(-0.35, -0.32, side_bw * 0.75), Vector3(1.15, 0.46, 0.22), blast_rib_mat, false)
	MapArchBuilder.add_static_box(booth, "BoothConsoleDesk", Vector3(0.28, 0.52, 0.0), Vector3(0.56, 0.46, 3.2), blast_rib_mat, false)
	for m_z: float in [-0.95, 0.0, 0.95]:
		MapArchBuilder.add_static_box(booth, "BoothMonitor_%d" % int((m_z + 2.0) * 10.0), Vector3(0.36, 0.92, m_z), Vector3(0.06, 0.30, 0.62), booth_screen_mat, false)
	_spawn_world_loot_item(vault, "VaultLuxuryLaptopWest", "luxury_laptop", Vector3(-2.8, 0.84, 3.0))
	_spawn_world_loot_item(vault, "VaultLuxuryLaptopEast", "luxury_laptop", Vector3(2.8, 0.84, 3.0))

	# Full 12-fixture vault ceiling lighting grid illuminating center, 4 corners, West/East safe wings, and breaker vestibule!
	var vault_lamp_positions: Array[Vector3] = [
		Vector3(0.0, 4.9, 0.0),
		Vector3(-9.0, 4.9, 0.0),
		Vector3(9.0, 4.9, 0.0),
		Vector3(-12.2, 4.9, -6.8),
		Vector3(12.2, 4.9, -6.8),
		Vector3(-12.2, 4.9, 6.8),
		Vector3(12.2, 4.9, 6.8),
		Vector3(-13.4, 4.9, -2.5),
		Vector3(13.4, 4.9, -2.5),
		Vector3(0.0, 4.9, 10.9),
		Vector3(-12.6, 4.9, 10.9),
		Vector3(0.0, 4.9, -11.1),
	]
	for l_i: int in range(vault_lamp_positions.size()):
		var lp: Vector3 = vault_lamp_positions[l_i]
		MapArchBuilder.add_hanging_industrial_lamp(vault, "VaultSpotlight_%d" % l_i, lp, 0.85, Color(1.0, 0.86, 0.48), 2.45, 16.5, 60.0)

	# Wave G1: Box-Projected Interior ReflectionProbe inside SecretVaultComplex so slate-gunmetal walls, gold pillars & statues gleam!
	MapArchBuilder.add_box_reflection_probe(
		vault, "SecretVaultInteriorProbe", Vector3(0.0, 2.6, 0.0), Vector3(32.2, 5.4, 24.2), true, 0.76, Color(0.24, 0.27, 0.34)
	)
	MapArchBuilder.add_static_box(vault, "VaultBaseboardWest", Vector3(-15.72, 0.12, 0.0), Vector3(0.08, 0.24, 23.6), gold_mat, false)
	MapArchBuilder.add_static_box(vault, "VaultBaseboardEast", Vector3(15.72, 0.12, 0.0), Vector3(0.08, 0.24, 23.6), gold_mat, false)
	# Warm-silver interior hall bounce OmniLight3Ds so SecretVault slate-gunmetal walls & ceiling read crisply with 0 black sky crush (#262 #4)!
	for v_fill_pos: Vector3 in [
		Vector3(-9.0, 3.6, 4.5),
		Vector3(9.0, 3.6, 4.5),
		Vector3(-9.0, 3.6, -4.5),
		Vector3(9.0, 3.6, -4.5),
	]:
		var vf_omni: OmniLight3D = OmniLight3D.new()
		vf_omni.position = v_fill_pos
		vf_omni.light_color = Color(0.86, 0.90, 1.0)
		vf_omni.light_energy = 0.78
		vf_omni.light_specular = 0.24
		vf_omni.omni_range = 19.5
		vf_omni.omni_attenuation = 1.25
		MapArchBuilder.configure_light_distance_fade(vf_omni, 30.0, 10.0)
		vault.add_child(vf_omni)

	MapArchBuilder.populate_lawn_grass_multimesh(
		arch, "DistrictWindGrass", Rect2(-26.8, -37.5, 53.6, 85.0), _footprint_exclusions, 900, 303, 7.9
	)
	MapArchBuilder.populate_firefly_motes_multimesh(
		arch, "DistrictFireflyMotes", Rect2(-26.0, -36.5, 52.0, 82.0), _footprint_exclusions, 135, 3303, 7.9
	)
	MapArchBuilder.populate_ambient_dust_motes_multimesh(
		arch, "VaultGoldDustMotes", AABB(Vector3(-14.2, 0.8, -6.2), Vector3(28.4, 3.8, 20.4)), 72, 7703, Color(1.0, 0.88, 0.56)
	)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "VaultPlazaConeW", "traffic_cone", Vector3(-6.35, 0.05, 20.2), 0.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "VaultPlazaConeE", "traffic_cone", Vector3(6.35, 0.05, 20.2), 0.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch, "VaultStreetBinE", "trash_bin", Vector3(7.15, 0.05, 34.5), -15.0)
	MapArchBuilder.spawn_physics_clutter_prop(vault, "VaultStorageBoxW", "cardboard_box", Vector3(-14.4, 0.04, -5.2), 16.0)
	MapArchBuilder.spawn_physics_clutter_prop(vault, "VaultStorageBoxE", "cardboard_box", Vector3(14.4, 0.04, -5.2), -18.0)
	MapArchBuilder.spawn_physics_clutter_prop(vault, "VaultDeskMugW", "ceramic_mug", Vector3(-3.38, 0.76, 2.75), 30.0)
	_spawn_villa_yard_guard_dog(
		"GuardDog_VaultPlazaWest",
		Vector3(-13.5, 0.0, 26.0),
		PackedVector3Array([Vector3(-13.5, 0.0, 31.5), Vector3(-13.5, 0.0, 20.5)])
	)
	_spawn_villa_yard_guard_dog(
		"GuardDog_VaultPlazaEast",
		Vector3(13.5, 0.0, 26.0),
		PackedVector3Array([Vector3(13.5, 0.0, 31.5), Vector3(13.5, 0.0, 20.5)])
	)
	# Wave Q2 P0 #317 Fix + Data-Vault Server Rows & Floor Cable Trays:
	# North bulkhead server banks (`z = -9.55`, rot_y = 180.0 deg -> `-Z` blinking blades face `+Z` SOUTH into the vault hall!)
	var rack_x_offsets: Array[float] = [14.2, 13.3, 12.4]
	for r_idx: int in range(rack_x_offsets.size()):
		var rx_abs: float = rack_x_offsets[r_idx]
		var suffix_n: String = "" if r_idx == 0 else ("_%d" % (r_idx + 1))
		MapArchBuilder.add_scenic_prop(vault, "VaultServerRackNW%s" % suffix_n, Vector3(-rx_abs, 0.0, -9.55), 180.0, "res://assets/models/props/server_rack.glb", Vector3(0.76, 1.98, 0.78), Color(0.16, 0.20, 0.26), true)
		MapArchBuilder.add_scenic_prop(vault, "VaultServerRackNE%s" % suffix_n, Vector3(rx_abs, 0.0, -9.55), 180.0, "res://assets/models/props/server_rack.glb", Vector3(0.76, 1.98, 0.78), Color(0.16, 0.20, 0.26), true)
	# South bulkhead telemetry server racks (`z = +9.15`, rot_y = 0.0 deg -> `-Z` blinking blades face `-Z` NORTH into the vault hall!)
	MapArchBuilder.add_scenic_prop(vault, "VaultServerRackSW", Vector3(-13.8, 0.0, 9.15), 0.0, "res://assets/models/props/server_rack.glb", Vector3(0.76, 1.98, 0.78), Color(0.16, 0.20, 0.26), true)
	MapArchBuilder.add_scenic_prop(vault, "VaultServerRackSE", Vector3(13.8, 0.0, 9.15), 0.0, "res://assets/models/props/server_rack.glb", Vector3(0.76, 1.98, 0.78), Color(0.16, 0.20, 0.26), true)

	# Flush Floor Cable Trays with Copper Busbars & Soft Cyan Fiber Strip (`collidable = false`, `y = 0.024m`)
	var tray_dark_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.12, 0.14, 0.18), 0.62, 0.68)
	var tray_copper_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.78, 0.46, 0.22), 0.36, 0.84)
	var tray_fiber_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.24, 0.82, 0.96), 0.40, 0.10, Color(0.18, 0.72, 0.92), 0.85)
	for side_ct: float in [-1.0, 1.0]:
		var ct_tag: String = "W" if side_ct < 0.0 else "E"
		MapArchBuilder.add_static_box(vault, "VaultCableTrayN_%s" % ct_tag, Vector3(side_ct * 10.2, 0.024, -8.85), Vector3(8.8, 0.014, 0.34), tray_dark_mat, false)
		MapArchBuilder.add_static_box(vault, "VaultCableCopperN_%s" % ct_tag, Vector3(side_ct * 10.2, 0.032, -8.91), Vector3(8.7, 0.008, 0.05), tray_copper_mat, false)
		MapArchBuilder.add_static_box(vault, "VaultCableFiberN_%s" % ct_tag, Vector3(side_ct * 10.2, 0.032, -8.79), Vector3(8.7, 0.008, 0.04), tray_fiber_mat, false)
		MapArchBuilder.add_static_box(vault, "VaultCableTrayS_%s" % ct_tag, Vector3(side_ct * 10.4, 0.024, 8.55), Vector3(8.0, 0.014, 0.30), tray_dark_mat, false)
		MapArchBuilder.add_static_box(vault, "VaultCableCopperS_%s" % ct_tag, Vector3(side_ct * 10.4, 0.032, 8.55), Vector3(7.9, 0.008, 0.05), tray_copper_mat, false)

	_spawn_street_police_interceptor("StreetPoliceInterceptor", Vector3(-2.6, 0.05, 26.5), 22.8, 35.0)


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

	# Wave Q3 #336 #5 Fix: Exclude TeamVan3D hull footprint (`3.40m x 7.40m` + side margin) from DistrictNavRegion so AI never paths straight through van walls!
	var van_n: Node3D = get_node_or_null("TeamVan3D") as Node3D
	if van_n != null:
		var vp: Vector3 = van_n.global_position
		rects.append(Rect2(vp.x - 2.05, vp.z - 4.05, 4.10, 8.15))

	return rects


func _build_sculpted_vault_gold_pillar(
	vault: Node3D,
	pillar_name: String,
	base_pos: Vector3,
	flute_dark_mat: Material,
	plinth_marble_mat: Material
) -> Node3D:
	var satin_gold_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.88, 0.70, 0.24), 0.32, 0.84, Color(0.22, 0.15, 0.02), 0.28
	)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = pillar_name
	body.position = base_pos
	body.collision_layer = MapArchBuilder.LAYER_WORLD_WALL
	body.collision_mask = 0
	body.add_to_group("nav_wall_obstacle")
	body.set_meta("nav_box_size", Vector3(1.36, 4.95, 1.36))
	vault.add_child(body)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(1.26, 4.95, 1.26)
	cs.shape = box
	cs.position = Vector3(0.0, 2.475, 0.0)
	body.add_child(cs)

	# Stepped dark-marble plinth + gold base collar
	MapArchBuilder.add_static_box(body, "PlinthBase", Vector3(0.0, 0.17, 0.0), Vector3(1.52, 0.22, 1.52), plinth_marble_mat, false)
	MapArchBuilder.add_static_box(body, "PlinthStep", Vector3(0.0, 0.34, 0.0), Vector3(1.36, 0.14, 1.36), satin_gold_mat, false)
	MapArchBuilder.add_static_box(body, "BaseCollar", Vector3(0.0, 0.46, 0.0), Vector3(1.22, 0.10, 1.22), plinth_marble_mat, false)

	# Satin brass-gold architectural shaft + 8 dark-gunmetal fluted relief strips
	MapArchBuilder.add_static_box(body, "PillarShaft", Vector3(0.0, 2.50, 0.0), Vector3(1.06, 4.02, 1.06), satin_gold_mat, false)
	for fl_off: float in [-0.24, 0.24]:
		MapArchBuilder.add_static_box(body, "FluteNS_%d" % int((fl_off + 1.0) * 100.0), Vector3(fl_off, 2.50, 0.0), Vector3(0.11, 3.74, 1.09), flute_dark_mat, false)
		MapArchBuilder.add_static_box(body, "FluteEW_%d" % int((fl_off + 1.0) * 100.0), Vector3(0.0, 2.50, fl_off), Vector3(1.09, 3.74, 0.11), flute_dark_mat, false)

	# Stepped capital necking & abacus crown flush under VaultRoof (`y = 4.95m`)
	MapArchBuilder.add_static_box(body, "CapitalNeck", Vector3(0.0, 4.54, 0.0), Vector3(1.22, 0.10, 1.22), plinth_marble_mat, false)
	MapArchBuilder.add_static_box(body, "CapitalEchinus", Vector3(0.0, 4.68, 0.0), Vector3(1.38, 0.16, 1.38), satin_gold_mat, false)
	MapArchBuilder.add_static_box(body, "CapitalAbacus", Vector3(0.0, 4.86, 0.0), Vector3(1.54, 0.18, 1.54), plinth_marble_mat, false)
	return body


func _upgrade_vault_lockers_to_steel_cabinets() -> void:
	var cab_steel: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.20, 0.26), 0.44, 0.74)
	var door_slate: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.22, 0.27, 0.35), 0.38, 0.78)
	var chrome_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.78, 0.82, 0.88), 0.26, 0.88)
	var led_cyan: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.24, 0.86, 0.98), 0.35, 0.1, Color(0.18, 0.76, 0.94), 1.05)

	for lk_name: String in ["VaultLockerWest", "VaultLockerEast"]:
		var lk: Node3D = get_node_or_null(lk_name) as Node3D
		if lk == null:
			continue
		var vroot: Node3D = lk.get_node_or_null("VisualRoot") as Node3D
		if vroot == null:
			vroot = Node3D.new()
			vroot.name = "VisualRoot"
			lk.add_child(vroot)
		for ch: Node in vroot.get_children():
			if ch is Node3D:
				(ch as Node3D).visible = false
			ch.queue_free()

		var steel_cab: Node3D = Node3D.new()
		steel_cab.name = "VaultSteelSecurityLocker"
		vroot.add_child(steel_cab)
		MapArchBuilder.add_static_box(steel_cab, "Plinth", Vector3(0.0, 0.05, 0.0), Vector3(1.30, 0.10, 0.78), cab_steel, false)
		MapArchBuilder.add_static_box(steel_cab, "CabinetShell", Vector3(0.0, 1.06, -0.02), Vector3(1.28, 1.94, 0.74), cab_steel, false)
		MapArchBuilder.add_static_box(steel_cab, "TopHeader", Vector3(0.0, 2.05, 0.0), Vector3(1.34, 0.07, 0.80), chrome_mat, false)
		for sx: float in [-0.31, 0.31]:
			var s_tag: String = "L" if sx < 0.0 else "R"
			MapArchBuilder.add_static_box(steel_cab, "SteelDoor_%s" % s_tag, Vector3(sx, 1.06, 0.36), Vector3(0.56, 1.84, 0.04), door_slate, false)
			MapArchBuilder.add_static_box(steel_cab, "LatchHandle_%s" % s_tag, Vector3(sx * 0.24, 1.04, 0.395), Vector3(0.035, 0.22, 0.035), chrome_mat, false)
			MapArchBuilder.add_static_box(steel_cab, "StatusPip_%s" % s_tag, Vector3(sx, 1.82, 0.388), Vector3(0.10, 0.024, 0.02), led_cyan, false)
			for lv_i: int in range(4):
				MapArchBuilder.add_static_box(
					steel_cab, "Louver_%s_%d" % [s_tag, lv_i],
					Vector3(sx, 1.46 + float(lv_i) * 0.07, 0.384),
					Vector3(0.36, 0.022, 0.018), cab_steel, false
				)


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
## Uses `insider_ping.gdshader` translucent pulsing cyan-gold Fresnel rim (no opaque solid blocks!).
func trigger_insider_intel_pings(duration_sec: float = 25.0) -> int:
	if not is_inside_tree():
		return 0
	var targets: Array[Node3D] = []
	_collect_insider_intel_targets_recursive(self, targets)
	if targets.is_empty():
		return 0

	var intel_mat: Material = _make_insider_ping_material()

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


static func _make_insider_ping_material() -> ShaderMaterial:
	return MapArchBuilder.make_insider_ping_material()


func _spawn_world_loot_item(parent: Node3D, node_name: String, item_id_str: String, local_pos: Vector3) -> Node3D:
	var item_scene_path: String = "res://entities/items/world_item_3d.tscn"
	if not ResourceLoader.exists(item_scene_path):
		return null
	var ps: PackedScene = load(item_scene_path) as PackedScene
	if ps == null:
		return null
	var wi: Node3D = ps.instantiate() as Node3D
	if wi == null:
		return null
	wi.name = node_name
	wi.position = local_pos
	if "item_id" in wi:
		wi.set("item_id", item_id_str)
	parent.add_child(wi)
	if wi.has_method("setup_from_item_id"):
		wi.call("setup_from_item_id", item_id_str, false)
	return wi


func _spawn_villa_yard_guard_dog(node_name: String, world_pos: Vector3, waypoints: PackedVector3Array) -> Node3D:
	if get_node_or_null(node_name) != null:
		return get_node_or_null(node_name) as Node3D
	var dog_inst: Node3D = null
	for p: String in [
		"res://entities/npc/guard_dog.tscn",
		"res://entities/npc/guard_dog_3d.tscn",
	]:
		if ResourceLoader.exists(p):
			var ps: PackedScene = load(p) as PackedScene
			if ps != null:
				dog_inst = ps.instantiate() as Node3D
				if dog_inst != null:
					break
	if dog_inst == null and ResourceLoader.exists("res://entities/npc/guard_dog_3d.gd"):
		var scr: GDScript = load("res://entities/npc/guard_dog_3d.gd") as GDScript
		if scr != null:
			var obj: Variant = scr.new()
			if obj is Node3D:
				dog_inst = obj as Node3D
	if dog_inst == null:
		return null

	dog_inst.name = node_name
	dog_inst.position = world_pos
	if "patrol_waypoints" in dog_inst:
		dog_inst.set("patrol_waypoints", waypoints)
	if "npc_display_name_vi" in dog_inst:
		dog_inst.set("npc_display_name_vi", "Chó Nghiệp Vụ Canh Sân")
	add_child(dog_inst)
	return dog_inst


func _align_laser_tripwire_and_link_breaker(laser_node: Node3D, span_along_z: bool, breaker_node: Node3D) -> void:
	if laser_node == null or not is_instance_valid(laser_node):
		return
	if breaker_node != null and is_instance_valid(breaker_node):
		for prop_name: String in ["linked_breaker_box", "breaker_box", "linked_breaker"]:
			if prop_name in laser_node:
				laser_node.set(prop_name, breaker_node)
		if laser_node.has_method("bind_breaker_box"):
			laser_node.call("bind_breaker_box", breaker_node)
		elif laser_node.has_method("set_breaker_box"):
			laser_node.call("set_breaker_box", breaker_node)

	var local_span: Vector3 = _detect_local_beam_extents(laser_node)
	if local_span.x > local_span.z * 1.35:
		laser_node.rotation_degrees.y = 90.0 if span_along_z else 0.0
	elif local_span.z > local_span.x * 1.35:
		laser_node.rotation_degrees.y = 0.0 if span_along_z else 90.0


func _detect_local_beam_extents(node: Node) -> Vector3:
	var best: Vector3 = Vector3.ZERO
	for ch: Node in node.get_children():
		if ch is CollisionShape3D and (ch as CollisionShape3D).shape is BoxShape3D:
			var sz: Vector3 = ((ch as CollisionShape3D).shape as BoxShape3D).size
			if maxf(sz.x, sz.z) > maxf(best.x, best.z):
				best = sz
		elif ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null:
			var aabb_sz: Vector3 = (ch as MeshInstance3D).mesh.get_aabb().size
			if maxf(aabb_sz.x, aabb_sz.z) > maxf(best.x, best.z):
				best = aabb_sz
		var sub: Vector3 = _detect_local_beam_extents(ch)
		if maxf(sub.x, sub.z) > maxf(best.x, best.z):
			best = sub
	return best


func _spawn_street_police_interceptor(node_name: String, world_pos: Vector3, z_north: float, z_south: float) -> Node3D:
	if get_node_or_null(node_name) != null:
		return get_node_or_null(node_name) as Node3D
	var cruiser_inst: Node3D = null
	for p: String in [
		"res://entities/npc/police_interceptor.tscn",
		"res://entities/npc/police_interceptor_3d.tscn",
		"res://entities/vehicles/police_interceptor_3d.tscn",
	]:
		if ResourceLoader.exists(p):
			var ps: PackedScene = load(p) as PackedScene
			if ps != null:
				cruiser_inst = ps.instantiate() as Node3D
				if cruiser_inst != null:
					break
	if cruiser_inst == null:
		for sp: String in [
			"res://entities/npc/police_interceptor_3d.gd",
			"res://entities/vehicles/police_interceptor_3d.gd",
		]:
			if ResourceLoader.exists(sp):
				var scr: GDScript = load(sp) as GDScript
				if scr != null:
					var obj: Variant = scr.new()
					if obj is Node3D:
						cruiser_inst = obj as Node3D
						break
	if cruiser_inst == null:
		return null

	cruiser_inst.name = node_name
	cruiser_inst.position = world_pos
	var waypoints: PackedVector3Array = PackedVector3Array([
		Vector3(world_pos.x, world_pos.y, z_north),
		Vector3(world_pos.x, world_pos.y, z_south),
	])
	if "patrol_waypoints" in cruiser_inst:
		cruiser_inst.set("patrol_waypoints", waypoints)
	if "lane_x" in cruiser_inst:
		cruiser_inst.set("lane_x", world_pos.x)
	if "route_start_z" in cruiser_inst:
		cruiser_inst.set("route_start_z", z_north)
	if "route_end_z" in cruiser_inst:
		cruiser_inst.set("route_end_z", z_south)
	if "patrol_min_z" in cruiser_inst:
		cruiser_inst.set("patrol_min_z", minf(z_north, z_south))
	if "patrol_max_z" in cruiser_inst:
		cruiser_inst.set("patrol_max_z", maxf(z_north, z_south))
	if "route_min_z" in cruiser_inst:
		cruiser_inst.set("route_min_z", minf(z_north, z_south))
	if "route_max_z" in cruiser_inst:
		cruiser_inst.set("route_max_z", maxf(z_north, z_south))
	add_child(cruiser_inst)
	return cruiser_inst


func _link_smoke_detector_to_breaker(smoke_node: Node3D, breaker_node: Node3D) -> void:
	if smoke_node == null or not is_instance_valid(smoke_node) or breaker_node == null or not is_instance_valid(breaker_node):
		return
	for prop_name: String in ["linked_breaker_box", "breaker_box", "linked_breaker"]:
		if prop_name in smoke_node:
			smoke_node.set(prop_name, breaker_node)
	if smoke_node.has_method("bind_breaker_box"):
		smoke_node.call("bind_breaker_box", breaker_node)
	elif smoke_node.has_method("set_breaker_box"):
		smoke_node.call("set_breaker_box", breaker_node)

	if breaker_node.has_signal("breaker_toggled"):
		var weak_smoke: WeakRef = weakref(smoke_node)
		breaker_node.connect("breaker_toggled", func(lights_on_now: bool, peer_id: int) -> void:
			if lights_on_now:
				return
			var s_obj: Object = weak_smoke.get_ref()
			if s_obj is Node and is_instance_valid(s_obj):
				var sn: Node = s_obj as Node
				if "is_disabled" in sn and bool(sn.get("is_disabled")):
					return
				if sn.has_method("on_house_breaker_cut"):
					sn.call("on_house_breaker_cut", peer_id)
				elif sn.has_method("disable_detector"):
					sn.call("disable_detector", peer_id, "breaker_box")
		)


func _spawn_street_armored_truck(node_name: String, world_pos: Vector3, z_north: float, z_south: float) -> Node3D:
	if get_node_or_null(node_name) != null:
		return get_node_or_null(node_name) as Node3D
	var truck_inst: Node3D = null
	for p: String in [
		"res://entities/vehicles/armored_truck_3d.tscn",
		"res://entities/vehicles/armored_truck.tscn",
		"res://entities/npc/armored_truck_3d.tscn",
	]:
		if ResourceLoader.exists(p):
			var ps: PackedScene = load(p) as PackedScene
			if ps != null:
				truck_inst = ps.instantiate() as Node3D
				if truck_inst != null:
					break
	if truck_inst == null:
		for sp: String in [
			"res://entities/vehicles/armored_truck_3d.gd",
			"res://entities/npc/armored_truck_3d.gd",
		]:
			if ResourceLoader.exists(sp):
				var scr: GDScript = load(sp) as GDScript
				if scr != null:
					var obj: Variant = scr.new()
					if obj is Node3D:
						truck_inst = obj as Node3D
						break
	if truck_inst == null:
		return null

	truck_inst.name = node_name
	truck_inst.position = world_pos
	var waypoints: PackedVector3Array = PackedVector3Array([
		Vector3(world_pos.x, world_pos.y, z_north),
		Vector3(world_pos.x, world_pos.y, z_south),
	])
	if "patrol_waypoints" in truck_inst:
		truck_inst.set("patrol_waypoints", waypoints)
	if "lane_x" in truck_inst:
		truck_inst.set("lane_x", world_pos.x)
	if "route_start_z" in truck_inst:
		truck_inst.set("route_start_z", z_north)
	if "route_end_z" in truck_inst:
		truck_inst.set("route_end_z", z_south)
	if "route_min_z" in truck_inst:
		truck_inst.set("route_min_z", minf(z_north, z_south))
	if "route_max_z" in truck_inst:
		truck_inst.set("route_max_z", maxf(z_north, z_south))
	if "patrol_min_z" in truck_inst:
		truck_inst.set("patrol_min_z", minf(z_north, z_south))
	if "patrol_max_z" in truck_inst:
		truck_inst.set("patrol_max_z", maxf(z_north, z_south))
	add_child(truck_inst)
	return truck_inst


func _build_street_crosswalk_and_drains(
	arch: Node3D,
	north_crosswalk_z: float,
	south_crosswalk_z: float,
	xwalk_mat: Material,
	grate_iron_mat: Material,
	drain_void_mat: Material
) -> void:
	var cw_idx: int = 0
	for cw_z: float in [north_crosswalk_z, south_crosswalk_z]:
		var cw_root: Node3D = Node3D.new()
		cw_root.name = "PedestrianCrosswalk_%d" % cw_idx
		cw_root.position = Vector3(0.0, 0.030, cw_z)
		arch.add_child(cw_root)
		for s_i: int in range(-4, 5):
			MapArchBuilder.add_static_box(
				cw_root, "ZebraBar_%d" % (s_i + 4), Vector3(float(s_i) * 1.08, 0.0, 0.0), Vector3(0.56, 0.014, 2.40), xwalk_mat, false
			)
		cw_idx += 1

	var dr_idx: int = 0
	var span_mid: float = (north_crosswalk_z + south_crosswalk_z) * 0.5
	for dz: float in [north_crosswalk_z + 3.2, span_mid, south_crosswalk_z - 3.2]:
		for side_sign: float in [-1.0, 1.0]:
			var dr: Node3D = Node3D.new()
			dr.name = "StormDrainGrate_%d" % dr_idx
			dr.position = Vector3(side_sign * 5.08, 0.024, dz)
			arch.add_child(dr)
			MapArchBuilder.add_static_box(dr, "DrainBasin", Vector3(0.0, 0.0, 0.0), Vector3(0.56, 0.008, 0.92), drain_void_mat, false)
			MapArchBuilder.add_static_box(dr, "IronRimW", Vector3(-0.26, 0.004, 0.0), Vector3(0.04, 0.012, 0.94), grate_iron_mat, false)
			MapArchBuilder.add_static_box(dr, "IronRimE", Vector3(0.26, 0.004, 0.0), Vector3(0.04, 0.012, 0.94), grate_iron_mat, false)
			for bar_i: int in range(-3, 4):
				MapArchBuilder.add_static_box(
					dr, "GrateSlat_%d" % (bar_i + 3), Vector3(0.0, 0.005, float(bar_i) * 0.12), Vector3(0.48, 0.010, 0.036), grate_iron_mat, false
				)
			dr_idx += 1

	# Outdoor Street ReflectionProbe along avenue so wet asphalt puddles mirror streetlamps and cruiser lightbars!
	if arch.get_node_or_null("StreetWetAsphaltProbe") == null:
		MapArchBuilder.add_box_reflection_probe(
			arch, "StreetWetAsphaltProbe", Vector3(0.0, 3.2, span_mid), Vector3(24.0, 9.0, absf(south_crosswalk_z - north_crosswalk_z) + 24.0), false, 0.58, Color(0.10, 0.15, 0.26)
		)
