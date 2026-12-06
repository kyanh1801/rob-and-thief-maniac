class_name HeistMapController
extends Node3D

## Nighttime Heist Map Controller supporting:
## - "suburb_01" (Map 1: Khu Ngoại Ô Nhỏ — 3 Suburban Houses + 2 Rich Houses + Police Station)
## - "mansion_district" (Map 2: Khu Biệt Thự Cao Cấp — Quota Milestone 1 + $800)
## - "secret_vault" (Special Map: Kho Bạc Ngầm Bí Mật — 3/3 Secret Dossiers)

@export_enum("suburb_01", "mansion_district", "secret_vault") var map_preset: String = "suburb_01"

const SPAWN_OFFSETS_FROM_VAN: Array[Vector3] = [
	Vector3(3.4, 0.25, -0.8),
	Vector3(3.4, 0.25, 1.4),
	Vector3(5.0, 0.25, -0.8),
	Vector3(5.0, 0.25, 1.4),
]

@onready var team_van: TeamVan3D = get_node_or_null("TeamVan3D") as TeamVan3D
var _cargo_saved_on_exit: bool = false


func _ready() -> void:
	add_to_group("heist_map")
	_build_environment_and_architecture()
	_build_district_navigation_region()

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


func _build_environment_and_architecture() -> void:
	if get_node_or_null("NightWorldEnvironment") == null:
		var fog_d: float = 0.010 if map_preset != "secret_vault" else 0.013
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


## Builds ground terrain (`z_terrain_min..z_max`) and ends asphalt road & yellow dashed lane markings
## strictly at `road_north_cutoff_z = -38.0` BEFORE the Police Station courtyard!
func _build_street_spine(arch: Node3D, z_terrain_min: float, road_north_cutoff_z: float, z_max: float) -> void:
	var grass_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.08, 0.14, 0.09), 0.95, 0.0)
	var road_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.11, 0.12, 0.15), 0.90, 0.05)
	var walk_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.24, 0.26, 0.30), 0.88, 0.05)
	var plaza_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.18, 0.23), 0.90, 0.06)
	var line_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.95, 0.78, 0.20), 0.5, 0.1, Color(0.25, 0.18, 0.03), 0.5
	)

	var terrain_span: float = z_max - z_terrain_min
	var terrain_mid: float = (z_terrain_min + z_max) * 0.5
	MapArchBuilder.add_static_box(
		arch, "GroundTerrain", Vector3(0.0, -0.3, terrain_mid), Vector3(104.0, 0.6, terrain_span + 24.0), grass_mat, true, false
	)

	var road_span: float = z_max - road_north_cutoff_z
	var road_mid: float = (road_north_cutoff_z + z_max) * 0.5
	MapArchBuilder.add_static_box(arch, "MainAsphaltRoad", Vector3(0.0, 0.01, road_mid), Vector3(11.0, 0.02, road_span), road_mat, false)
	MapArchBuilder.add_static_box(arch, "SidewalkWest", Vector3(-6.6, 0.02, road_mid), Vector3(2.2, 0.04, road_span), walk_mat, false)
	MapArchBuilder.add_static_box(arch, "SidewalkEast", Vector3(6.6, 0.02, road_mid), Vector3(2.2, 0.04, road_span), walk_mat, false)

	# Stone forecourt apron between road end (z=-38) and Police Station front wall (z=-40.2)
	MapArchBuilder.add_static_box(arch, "StationForecourt", Vector3(0.0, 0.01, road_north_cutoff_z - 1.5), Vector3(15.4, 0.02, 3.0), plaza_mat, false)

	# Dashed yellow center stripes strictly between road_north_cutoff_z + 2.5 and z_max - 4.0
	var dash_z: float = road_north_cutoff_z + 3.0
	var dash_idx: int = 0
	while dash_z <= z_max - 4.0:
		MapArchBuilder.add_static_box(
			arch, "RoadDash_%d" % dash_idx, Vector3(0.0, 0.024, dash_z), Vector3(0.20, 0.01, 2.6), line_mat, false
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


## Builds a furnished 10m x 9m suburban house shell with 1.55m window (`y = 0.35..1.90m`),
## walk-over sill ramps, Bed (`bed_single.glb`), and 2 Desks (`wood_desk.glb`, top `y = 0.75m`).
func _build_suburban_house_shell(
	arch: Node3D,
	house_name: String,
	center: Vector3,
	face_east: bool,
	wall_color: Color
) -> void:
	var h_root: Node3D = Node3D.new()
	h_root.name = house_name
	h_root.position = center
	arch.add_child(h_root)

	var wall_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(wall_color, 0.88, 0.03)
	var floor_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.32, 0.25, 0.19), 0.85, 0.05)
	var roof_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.20, 0.14, 0.14), 0.90, 0.05)

	MapArchBuilder.add_static_box(h_root, "HouseFloor", Vector3(0.0, 0.02, 0.0), Vector3(10.0, 0.04, 9.0), floor_mat, false)
	MapArchBuilder.add_static_box(h_root, "HouseRoof", Vector3(0.0, 3.75, 0.0), Vector3(10.6, 0.3, 9.6), roof_mat, true, false)
	MapArchBuilder.add_static_box(h_root, "WallNorth", Vector3(0.0, 1.8, -4.5), Vector3(10.0, 3.6, 0.3), wall_mat, true)

	# South wall with 1.66m tall window opening (y = 0.24m..1.90m, width 1.54m) + step ramps!
	MapArchBuilder.add_wall_with_window_x(
		h_root, "WallSouthWin", Vector3(0.0, 0.0, 4.5), 10.0, 3.6, 0.3, 0.0, 1.54, 0.24, 1.66, wall_mat
	)

	var back_dir: float = -1.0 if face_east else 1.0
	if face_east:
		MapArchBuilder.add_static_box(h_root, "WallWest", Vector3(-5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallEastFront", Vector3(5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.32, 2.28, wall_mat)
	else:
		MapArchBuilder.add_static_box(h_root, "WallEast", Vector3(5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallWestFront", Vector3(-5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.32, 2.28, wall_mat)

	# Interior Furniture: Bed near sleeping civilian + 2 Wooden Desks (tabletop at y = 0.75m)
	MapArchBuilder.add_furniture_prop(
		h_root,
		"SingleBed",
		Vector3(back_dir * 3.2, 0.0, -2.6),
		0.0,
		"res://assets/models/props/bed_single.glb",
		Vector3(1.15, 0.65, 2.05),
		Color(0.36, 0.44, 0.62)
	)
	MapArchBuilder.add_furniture_prop(
		h_root,
		"StudyDesk",
		Vector3(0.2, 0.0, -3.4),
		0.0,
		"res://assets/models/props/wood_desk.glb",
		Vector3(1.42, 0.75, 0.74),
		Color(0.42, 0.28, 0.16)
	)
	MapArchBuilder.add_furniture_prop(
		h_root,
		"ApplianceCounter",
		Vector3(back_dir * 2.4, 0.0, 2.2),
		0.0,
		"res://assets/models/props/wood_desk.glb",
		Vector3(1.42, 0.75, 0.74),
		Color(0.38, 0.26, 0.16)
	)

	var warm_lamp: OmniLight3D = OmniLight3D.new()
	warm_lamp.position = Vector3(0.0, 3.1, 0.0)
	warm_lamp.light_color = Color(1.0, 0.85, 0.62)
	warm_lamp.light_energy = 0.85
	warm_lamp.omni_range = 9.5
	h_root.add_child(warm_lamp)


## Builds a furnished 13m x 11m High-Risk Rich Villa + Open Garage Bay with outer corner pillar!
func _build_rich_villa_shell(
	arch: Node3D,
	villa_name: String,
	center: Vector3,
	face_east: bool,
	title_vi: String
) -> void:
	var v_root: Node3D = Node3D.new()
	v_root.name = villa_name
	v_root.position = center
	arch.add_child(v_root)

	var marble_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.76, 0.74, 0.70), 0.65, 0.12)
	var gold_trim: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.96, 0.78, 0.22), 0.25, 0.88, Color(0.30, 0.20, 0.04), 0.6
	)
	var floor_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.20, 0.26), 0.45, 0.25)
	var drive_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.17, 0.20), 0.85, 0.05)

	MapArchBuilder.add_static_box(v_root, "VillaFloor", Vector3(0.0, 0.02, 0.0), Vector3(13.0, 0.04, 11.0), floor_mat, false)
	MapArchBuilder.add_static_box(v_root, "VillaRoof", Vector3(0.0, 4.55, 0.0), Vector3(13.6, 0.32, 11.6), marble_mat, true, false)
	MapArchBuilder.add_static_box(v_root, "GoldCornice", Vector3(0.0, 4.35, 0.0), Vector3(13.8, 0.14, 11.8), gold_trim, false)

	MapArchBuilder.add_static_box(v_root, "WallNorth", Vector3(0.0, 2.2, -5.5), Vector3(13.0, 4.4, 0.34), marble_mat, true)
	# South wall with 1.66m tall window opening (y = 0.24m..1.90m, width 1.54m) + step ramps!
	MapArchBuilder.add_wall_with_window_x(
		v_root, "WallSouthWin", Vector3(0.0, 0.0, 5.5), 13.0, 4.4, 0.34, 0.0, 1.54, 0.24, 1.66, marble_mat
	)

	MapArchBuilder.add_wall_with_doorway_z(v_root, "InteriorVaultPartition", Vector3(0.0, 0.0, 0.0), 11.0, 4.4, 0.28, 0.0, 2.4, 2.9, marble_mat)

	var garage_z: float = -9.2
	var vault_side: float = -1.0 if face_east else 1.0
	if face_east:
		MapArchBuilder.add_static_box(v_root, "WallWestBack", Vector3(-6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallEastEntry", Vector3(6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.34, 2.30, marble_mat)
		MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(6.5, 0.015, garage_z), Vector3(14.0, 0.03, 5.6), drive_mat, false)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(3.2, 3.5, garage_z), Vector3(7.0, 0.28, 6.2), marble_mat, true, false)
		MapArchBuilder.add_static_box(v_root, "GarageBackW", Vector3(-0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageCornerPillar", Vector3(6.45, 1.7, garage_z + 2.85), Vector3(0.38, 3.4, 0.38), marble_mat, true)
		MapArchBuilder.add_label_3d(v_root, "RichVillaSign", Vector3(6.5, 5.3, 0.0), title_vi, Color(1.0, 0.82, 0.24), 0.0080, 36)
	else:
		MapArchBuilder.add_static_box(v_root, "WallEastBack", Vector3(6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallWestEntry", Vector3(-6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.34, 2.30, marble_mat)
		MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(-6.5, 0.015, garage_z), Vector3(14.0, 0.03, 5.6), drive_mat, false)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(-3.2, 3.5, garage_z), Vector3(7.0, 0.28, 6.2), marble_mat, true, false)
		MapArchBuilder.add_static_box(v_root, "GarageBackE", Vector3(0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(-3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageCornerPillar", Vector3(-6.45, 1.7, garage_z + 2.85), Vector3(0.38, 3.4, 0.38), marble_mat, true)
		MapArchBuilder.add_label_3d(v_root, "RichVillaSign", Vector3(-6.5, 5.3, 0.0), title_vi, Color(1.0, 0.82, 0.24), 0.0080, 36)

	# Villa Interior Furniture: Executive Desk in vault wing + Media Console in foyer + Master Bed
	MapArchBuilder.add_furniture_prop(
		v_root,
		"ExecutiveVaultDesk",
		Vector3(vault_side * 4.2, 0.0, 0.0),
		90.0,
		"res://assets/models/props/wood_desk.glb",
		Vector3(1.42, 0.75, 0.74),
		Color(0.36, 0.22, 0.14)
	)
	MapArchBuilder.add_furniture_prop(
		v_root,
		"MediaConsoleDesk",
		Vector3(-vault_side * 2.2, 0.0, 3.4),
		0.0,
		"res://assets/models/props/wood_desk.glb",
		Vector3(1.42, 0.75, 0.74),
		Color(0.32, 0.22, 0.15)
	)
	MapArchBuilder.add_furniture_prop(
		v_root,
		"MasterBed",
		Vector3(-vault_side * 3.8, 0.0, -3.5),
		0.0,
		"res://assets/models/props/bed_single.glb",
		Vector3(1.15, 0.65, 2.05),
		Color(0.52, 0.18, 0.24)
	)

	var chandelier: OmniLight3D = OmniLight3D.new()
	chandelier.position = Vector3(0.0, 3.8, 0.0)
	chandelier.light_color = Color(1.0, 0.90, 0.68)
	chandelier.light_energy = 1.35
	chandelier.omni_range = 13.0
	v_root.add_child(chandelier)


func _build_suburb_01_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -60.0, -38.0, 54.0)

	MapArchBuilder.add_label_3d(
		arch,
		"VanStartSign",
		Vector3(0.0, 3.5, 45.0),
		"🚐 XE TẢI ĐỘI — NÚT ĐẶC BIỆT RÚT LUI SỚM\nChất đồ vào thùng sau & bấm Nút Xanh bên hông xe để về Căn cứ!",
		Color(0.32, 0.96, 0.56),
		0.0076,
		34
	)
	MapArchBuilder.add_label_3d(
		arch,
		"ChopShopSign",
		Vector3(-7.5, 3.2, 45.0),
		"🚗 ĐIỂM THU MUA XE ĂN TRỘM\n(Cần Trộm Xe Cấp 1 — Lái xe từ Gara Nhà Giàu vào bán ngay!)",
		Color(0.25, 0.88, 1.0),
		0.0076,
		34
	)

	_build_suburban_house_shell(arch, "SuburbanHouse_01_Shell", Vector3(-16.0, 0.0, 27.0), true, Color(0.46, 0.52, 0.60))
	_build_suburban_house_shell(arch, "SuburbanHouse_02_Shell", Vector3(16.0, 0.0, 27.0), false, Color(0.56, 0.48, 0.40))
	_build_suburban_house_shell(arch, "SuburbanHouse_03_Shell", Vector3(-16.0, 0.0, 8.0), true, Color(0.44, 0.55, 0.48))

	_build_rich_villa_shell(
		arch,
		"RichHouse_01_East_Shell",
		Vector3(19.0, 0.0, 6.0),
		false,
		"💎 NHÀ GIÀU #1 (BẢO VỆ, CAMERA, XE SANG & HỒ SƠ MẬT #1)"
	)
	_build_rich_villa_shell(
		arch,
		"RichHouse_02_West_Shell",
		Vector3(-19.0, 0.0, -14.0),
		true,
		"💎 NHÀ GIÀU #2 (KÉT SẮT, TƯỢNG VÀNG, VÍ CRYPTO & GARA XE)"
	)

	MapArchBuilder.add_label_3d(
		arch,
		"PoliceStationDistrictSign",
		Vector3(0.0, 5.2, -40.2),
		"🚓 ĐỒN CẢNH SÁT KHU VỰC (BUỒNG GIAM & BÀN TANG VẬT)",
		Color(0.42, 0.76, 1.0),
		0.0082,
		38
	)


func _build_mansion_district_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -62.0, -39.5, 54.0)
	MapArchBuilder.add_label_3d(
		arch,
		"DistrictBanner",
		Vector3(0.0, 4.2, 38.0),
		"🏛 KHU BIỆT THỰ CAO CẤP (MAP 2)\nAn ninh dày đặc — Chứa Hồ Sơ Mật #2 & #3 cùng dàn siêu xe!",
		Color(1.0, 0.84, 0.25),
		0.0082,
		36
	)
	_build_rich_villa_shell(
		arch, "Mansion_East_A_Shell", Vector3(19.0, 0.0, 22.0), false, "💎 BIỆT THỰ ĐÔNG NAM (HỒ SƠ MẬT #2)"
	)
	_build_rich_villa_shell(
		arch, "Mansion_West_B_Shell", Vector3(-19.0, 0.0, 18.0), true, "💎 BIỆT THỰ TÂY NAM (KÉT SẮT ĐÔI & XE SANG)"
	)
	_build_rich_villa_shell(
		arch, "Mansion_East_C_Shell", Vector3(19.0, 0.0, -8.0), false, "💎 DINH THỰ CHỦ NGÂN HÀNG (HỒ SƠ MẬT #3)"
	)
	MapArchBuilder.add_label_3d(
		arch,
		"MansionPoliceSign",
		Vector3(0.0, 5.2, -42.2),
		"🚓 ĐỒN CẢNH SÁT KHU BIỆT THỰ",
		Color(0.42, 0.76, 1.0),
		0.0082,
		38
	)


func _build_secret_vault_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -62.0, -39.5, 52.0)

	var steel_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.22, 0.28), 0.42, 0.78)
	var gold_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(1.0, 0.80, 0.18), 0.18, 0.95, Color(0.4, 0.28, 0.04), 0.9
	)

	var vault: Node3D = Node3D.new()
	vault.name = "SecretVaultComplex"
	vault.position = Vector3(0.0, 0.0, 4.0)
	arch.add_child(vault)

	MapArchBuilder.add_static_box(vault, "VaultRoof", Vector3(0.0, 5.2, 0.0), Vector3(32.0, 0.5, 24.0), steel_mat, true, false)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultSouthFront", Vector3(0.0, 0.0, 12.0), 32.0, 5.0, 0.45, 0.0, 1.4, 2.3, steel_mat)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultNorthExit", Vector3(0.0, 0.0, -12.0), 32.0, 5.0, 0.45, 0.0, 1.4, 2.3, steel_mat)
	MapArchBuilder.add_static_box(vault, "VaultWestWall", Vector3(-16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultEastWall", Vector3(16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultGoldPillarL", Vector3(-6.0, 2.5, 0.0), Vector3(1.2, 5.0, 1.2), gold_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultGoldPillarR", Vector3(6.0, 2.5, 0.0), Vector3(1.2, 5.0, 1.2), gold_mat, true)

	# Vault Display Desks holding Crypto Wallets, Bank Cards & Gold Watches off the floor!
	MapArchBuilder.add_furniture_prop(
		vault, "VaultTableWest", Vector3(-2.8, 0.0, 3.0), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.24, 0.28, 0.35)
	)
	MapArchBuilder.add_furniture_prop(
		vault, "VaultTableEast", Vector3(2.8, 0.0, 3.0), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.24, 0.28, 0.35)
	)
	MapArchBuilder.add_furniture_prop(
		vault, "VaultTableCenter", Vector3(0.0, 0.0, 5.2), 0.0, "res://assets/models/props/wood_desk.glb", Vector3(1.42, 0.75, 0.74), Color(0.24, 0.28, 0.35)
	)

	for lp: Vector3 in [Vector3(0.0, 4.3, 0.0), Vector3(-9.0, 4.3, 0.0), Vector3(9.0, 4.3, 0.0)]:
		var vlight: OmniLight3D = OmniLight3D.new()
		vlight.position = lp
		vlight.light_color = Color(1.0, 0.84, 0.35)
		vlight.light_energy = 1.55
		vlight.omni_range = 16.0
		vault.add_child(vlight)

	MapArchBuilder.add_label_3d(
		vault,
		"VaultSign",
		Vector3(0.0, 6.2, 12.5),
		"👑 KHO BẠC NGẦM BÍ MẬT (MAP ĐẶC BIỆT)\nKho vàng tối mật mở từ 3 Hồ Sơ Mật — Cẩn thận SWAT & Camera!",
		Color(1.0, 0.84, 0.22),
		0.0086,
		38
	)


## Generates a synchronous, stitched walkable NavigationRegion3D (`NavigationMesh`) covering
## streets, sidewalks, yards, Police Station lobby, and straight through doorways into houses!
func _build_district_navigation_region() -> void:
	if get_node_or_null("DistrictNavRegion") != null:
		return

	var blocked_rects: Array[Rect2] = _collect_nav_obstacle_rects()
	var x_min: float = -26.5
	var z_min: float = -52.5
	var step: float = 0.5
	var cols: int = 106 # -26.5 .. +26.5
	var rows: int = 204 # -52.5 .. +49.5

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

	# Merge horizontally contiguous walkable runs per row into quads for ultra-compact NavMesh!
	var verts: PackedVector3Array = PackedVector3Array()
	var nav_mesh: NavigationMesh = NavigationMesh.new()
	nav_mesh.agent_radius = 0.32
	nav_mesh.agent_height = 1.75

	# Shared grid vertex cache ((cols + 1) * (rows + 1)) -> -1 if unused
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

	# 1. All tagged architectural walls & furniture props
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

	# 2. PoliceStation static wall CollisionShape3Ds at waist height (excluding floors & ceilings)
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
