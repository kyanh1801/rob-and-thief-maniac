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
	if nm != null and nm.has_signal("peer_list_changed"):
		var pcb: Callable = Callable(self, "_on_peers_changed")
		if not nm.is_connected("peer_list_changed", pcb):
			nm.connect("peer_list_changed", pcb)


func _on_peers_changed(_peers: Array) -> void:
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
		var fog_d: float = 0.010 if map_preset != "secret_vault" else 0.015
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


func _build_street_spine(arch: Node3D, z_min: float, z_max: float) -> void:
	var grass_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.08, 0.14, 0.09), 0.95, 0.0)
	var road_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.11, 0.12, 0.15), 0.90, 0.05)
	var walk_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.24, 0.26, 0.30), 0.88, 0.05)
	var line_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.95, 0.78, 0.20), 0.5, 0.1, Color(0.35, 0.25, 0.04), 0.8
	)

	var span_z: float = z_max - z_min
	var mid_z: float = (z_min + z_max) * 0.5
	MapArchBuilder.add_static_box(arch, "GroundTerrain", Vector3(0.0, -0.3, mid_z), Vector3(104.0, 0.6, span_z + 24.0), grass_mat)
	MapArchBuilder.add_static_box(arch, "MainAsphaltRoad", Vector3(0.0, 0.01, mid_z), Vector3(11.0, 0.02, span_z), road_mat, false)
	MapArchBuilder.add_static_box(arch, "SidewalkWest", Vector3(-6.6, 0.02, mid_z), Vector3(2.2, 0.04, span_z), walk_mat, false)
	MapArchBuilder.add_static_box(arch, "SidewalkEast", Vector3(6.6, 0.02, mid_z), Vector3(2.2, 0.04, span_z), walk_mat, false)
	MapArchBuilder.add_static_box(arch, "CenterRoadStripe", Vector3(0.0, 0.025, mid_z), Vector3(0.22, 0.01, span_z - 8.0), line_mat, false)

	var lamp_z: float = z_max - 8.0
	var idx: int = 0
	while lamp_z >= z_min + 8.0:
		var side_x: float = -7.2 if (idx % 2 == 0) else 7.2
		MapArchBuilder.add_street_lamp(arch, "StreetLamp_%d" % idx, Vector3(side_x, 0.0, lamp_z))
		lamp_z -= 16.0
		idx += 1


## Builds a 10m x 9m regular suburban house shell with exact front doorway (`BreakableDoor3D`)
## and south cuttable window (`CuttableGlass3D`) openings on Layer 1 (`World_Wall`).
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
	MapArchBuilder.add_static_box(h_root, "HouseRoof", Vector3(0.0, 3.75, 0.0), Vector3(10.6, 0.3, 9.6), roof_mat, true)

	# North solid wall
	MapArchBuilder.add_static_box(h_root, "WallNorth", Vector3(0.0, 1.8, -4.5), Vector3(10.0, 3.6, 0.3), wall_mat, true)

	# South wall with CuttableGlass3D window cutout (width 1.44m, sill 0.44m, height 1.44m -> center y=1.16)
	var south_left_w: float = 5.0 - 0.72
	MapArchBuilder.add_static_box(h_root, "WallSouth_L", Vector3(-5.0 + south_left_w * 0.5, 1.8, 4.5), Vector3(south_left_w, 3.6, 0.3), wall_mat, true)
	MapArchBuilder.add_static_box(h_root, "WallSouth_R", Vector3(0.72 + south_left_w * 0.5, 1.8, 4.5), Vector3(south_left_w, 3.6, 0.3), wall_mat, true)
	MapArchBuilder.add_static_box(h_root, "WallSouth_Sill", Vector3(0.0, 0.22, 4.5), Vector3(1.44, 0.44, 0.3), wall_mat, true)
	MapArchBuilder.add_static_box(h_root, "WallSouth_Top", Vector3(0.0, 2.74, 4.5), Vector3(1.44, 1.72, 0.3), wall_mat, true)

	if face_east:
		# West back solid wall, East front doorway at local z=0
		MapArchBuilder.add_static_box(h_root, "WallWest", Vector3(-5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallEastFront", Vector3(5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.24, 2.26, wall_mat)
	else:
		MapArchBuilder.add_static_box(h_root, "WallEast", Vector3(5.0, 1.8, 0.0), Vector3(0.3, 3.6, 9.0), wall_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(h_root, "WallWestFront", Vector3(-5.0, 0.0, 0.0), 9.0, 3.6, 0.3, 0.0, 1.24, 2.26, wall_mat)

	var warm_lamp: OmniLight3D = OmniLight3D.new()
	warm_lamp.position = Vector3(0.0, 3.1, 0.0)
	warm_lamp.light_color = Color(1.0, 0.85, 0.62)
	warm_lamp.light_energy = 0.75
	warm_lamp.omni_range = 9.0
	h_root.add_child(warm_lamp)


## Builds a 13m x 11m High-Risk Rich Villa + attached Open Garage Bay (`6m x 7m`) facing the street!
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
		Color(0.96, 0.78, 0.22), 0.25, 0.88, Color(0.35, 0.25, 0.05), 0.9
	)
	var floor_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.20, 0.26), 0.45, 0.25)
	var drive_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.17, 0.20), 0.85, 0.05)

	# Villa main floor & roof (13m x 11m, height 4.4m)
	MapArchBuilder.add_static_box(v_root, "VillaFloor", Vector3(0.0, 0.02, 0.0), Vector3(13.0, 0.04, 11.0), floor_mat, false)
	MapArchBuilder.add_static_box(v_root, "VillaRoof", Vector3(0.0, 4.55, 0.0), Vector3(13.6, 0.32, 11.6), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "GoldCornice", Vector3(0.0, 4.35, 0.0), Vector3(13.8, 0.14, 11.8), gold_trim, false)

	# North wall solid, South wall with CuttableGlass3D window cutout at local x=0, z=+5.5
	MapArchBuilder.add_static_box(v_root, "WallNorth", Vector3(0.0, 2.2, -5.5), Vector3(13.0, 4.4, 0.34), marble_mat, true)
	var s_side: float = 6.5 - 0.72
	MapArchBuilder.add_static_box(v_root, "WallSouth_L", Vector3(-6.5 + s_side * 0.5, 2.2, 5.5), Vector3(s_side, 4.4, 0.34), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "WallSouth_R", Vector3(0.72 + s_side * 0.5, 2.2, 5.5), Vector3(s_side, 4.4, 0.34), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "WallSouth_Sill", Vector3(0.0, 0.22, 5.5), Vector3(1.44, 0.44, 0.34), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "WallSouth_Top", Vector3(0.0, 3.14, 5.5), Vector3(1.44, 2.52, 0.34), marble_mat, true)

	# Interior vault divider wall with open arch so Barrett can also snipe through outer/inner walls!
	MapArchBuilder.add_wall_with_doorway_z(v_root, "InteriorVaultPartition", Vector3(0.0, 0.0, 0.0), 11.0, 4.4, 0.28, 0.0, 2.2, 2.8, marble_mat)

	var garage_z: float = -9.2
	if face_east:
		MapArchBuilder.add_static_box(v_root, "WallWestBack", Vector3(-6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallEastEntry", Vector3(6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.26, 2.28, marble_mat)
		# Open Garage Bay on North side facing East toward street
		MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(6.5, 0.015, garage_z), Vector3(14.0, 0.03, 5.6), drive_mat, false)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(3.2, 3.5, garage_z), Vector3(7.0, 0.28, 6.2), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageBackW", Vector3(-0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), marble_mat, true)
		MapArchBuilder.add_label_3d(v_root, "RichVillaSign", Vector3(6.5, 5.3, 0.0), title_vi, Color(1.0, 0.82, 0.24), 0.0082, 38)
	else:
		MapArchBuilder.add_static_box(v_root, "WallEastBack", Vector3(6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
		MapArchBuilder.add_wall_with_doorway_z(v_root, "WallWestEntry", Vector3(-6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.26, 2.28, marble_mat)
		# Open Garage Bay on North side facing West toward street
		MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(-6.5, 0.015, garage_z), Vector3(14.0, 0.03, 5.6), drive_mat, false)
		MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(-3.2, 3.5, garage_z), Vector3(7.0, 0.28, 6.2), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageBackE", Vector3(0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), marble_mat, true)
		MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(-3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), marble_mat, true)
		MapArchBuilder.add_label_3d(v_root, "RichVillaSign", Vector3(-6.5, 5.3, 0.0), title_vi, Color(1.0, 0.82, 0.24), 0.0082, 38)

	var chandelier: OmniLight3D = OmniLight3D.new()
	chandelier.position = Vector3(0.0, 3.8, 0.0)
	chandelier.light_color = Color(1.0, 0.90, 0.68)
	chandelier.light_energy = 1.25
	chandelier.omni_range = 12.0
	v_root.add_child(chandelier)


func _build_suburb_01_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -58.0, 54.0)

	# Extraction & Chop Shop labels at Street Start
	MapArchBuilder.add_label_3d(
		arch,
		"VanStartSign",
		Vector3(0.0, 3.5, 45.0),
		"🚐 XE TẢI ĐỘI — NÚT ĐẶC BIỆT RÚT LUI SỚM\nChất đồ vào thùng sau & bấm Nút Xanh bên hông xe để về Căn cứ bất cứ lúc nào!",
		Color(0.32, 0.96, 0.56),
		0.0078,
		34
	)
	MapArchBuilder.add_label_3d(
		arch,
		"ChopShopSign",
		Vector3(-7.5, 3.2, 45.0),
		"🚗 ĐIỂM THU MUA XE ĂN TRỘM\n(Cần Skill Trộm Xe Cấp 1 — Lái xe từ Gara Nhà Giàu vào đây bán ngay!)",
		Color(0.25, 0.88, 1.0),
		0.0078,
		34
	)

	# 3 Regular Suburban Houses
	_build_suburban_house_shell(arch, "SuburbanHouse_01_Shell", Vector3(-16.0, 0.0, 27.0), true, Color(0.46, 0.52, 0.60))
	_build_suburban_house_shell(arch, "SuburbanHouse_02_Shell", Vector3(16.0, 0.0, 27.0), false, Color(0.56, 0.48, 0.40))
	_build_suburban_house_shell(arch, "SuburbanHouse_03_Shell", Vector3(-16.0, 0.0, 8.0), true, Color(0.44, 0.55, 0.48))

	# 2 High-Risk Rich Houses right in Map 1!
	_build_rich_villa_shell(
		arch,
		"RichHouse_01_East_Shell",
		Vector3(19.0, 0.0, 6.0),
		false,
		"💎 NHÀ GIÀU #1 (CÓ BẢO VỆ, CAMERA, XE SANG & HỒ SƠ MẬT #1)"
	)
	_build_rich_villa_shell_east_signed(
		arch,
		"RichHouse_02_West_Shell",
		Vector3(-19.0, 0.0, -14.0),
		"💎 NHÀ GIÀU #2 (KÉT SẮT, TƯỢNG VÀNG, VÍ CRYPTO & GARA XE)"
	)

	# Police Station Header Sign at Street End
	MapArchBuilder.add_label_3d(
		arch,
		"PoliceStationSign",
		Vector3(0.0, 5.4, -40.0),
		"🚓 ĐỒN CẢNH SÁT KHU VỰC\n(Buồng Giam đồng đội bị còng tay + Bàn Tang Vật bên ngoài)",
		Color(0.38, 0.72, 1.0),
		0.0088,
		40
	)


func _build_rich_villa_shell_east_signed(arch: Node3D, villa_name: String, center: Vector3, title_vi: String) -> void:
	var v_root: Node3D = Node3D.new()
	v_root.name = villa_name
	v_root.position = center
	arch.add_child(v_root)

	var marble_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.74, 0.72, 0.78), 0.65, 0.12)
	var gold_trim: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(0.96, 0.78, 0.22), 0.25, 0.88, Color(0.35, 0.25, 0.05), 0.9
	)
	var floor_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.20, 0.26), 0.45, 0.25)
	var drive_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.16, 0.17, 0.20), 0.85, 0.05)

	MapArchBuilder.add_static_box(v_root, "VillaFloor", Vector3(0.0, 0.02, 0.0), Vector3(13.0, 0.04, 11.0), floor_mat, false)
	MapArchBuilder.add_static_box(v_root, "VillaRoof", Vector3(0.0, 4.55, 0.0), Vector3(13.6, 0.32, 11.6), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "GoldCornice", Vector3(0.0, 4.35, 0.0), Vector3(13.8, 0.14, 11.8), gold_trim, false)

	MapArchBuilder.add_static_box(v_root, "WallNorth", Vector3(0.0, 2.2, -5.5), Vector3(13.0, 4.4, 0.34), marble_mat, true)
	var s_side: float = 6.5 - 0.72
	MapArchBuilder.add_static_box(v_root, "WallSouth_L", Vector3(-6.5 + s_side * 0.5, 2.2, 5.5), Vector3(s_side, 4.4, 0.34), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "WallSouth_R", Vector3(0.72 + s_side * 0.5, 2.2, 5.5), Vector3(s_side, 4.4, 0.34), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "WallSouth_Sill", Vector3(0.0, 0.22, 5.5), Vector3(1.44, 0.44, 0.34), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "WallSouth_Top", Vector3(0.0, 3.14, 5.5), Vector3(1.44, 2.52, 0.34), marble_mat, true)

	MapArchBuilder.add_wall_with_doorway_z(v_root, "InteriorVaultPartition", Vector3(0.0, 0.0, 0.0), 11.0, 4.4, 0.28, 0.0, 2.2, 2.8, marble_mat)
	MapArchBuilder.add_static_box(v_root, "WallWestBack", Vector3(-6.5, 2.2, 0.0), Vector3(0.34, 4.4, 11.0), marble_mat, true)
	MapArchBuilder.add_wall_with_doorway_z(v_root, "WallEastEntry", Vector3(6.5, 0.0, 0.0), 11.0, 4.4, 0.34, 0.0, 1.26, 2.28, marble_mat)

	var garage_z: float = -9.2
	MapArchBuilder.add_static_box(v_root, "GarageDriveway", Vector3(6.5, 0.015, garage_z), Vector3(14.0, 0.03, 5.6), drive_mat, false)
	MapArchBuilder.add_static_box(v_root, "GarageRoof", Vector3(3.2, 3.5, garage_z), Vector3(7.0, 0.28, 6.2), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "GarageBackW", Vector3(-0.2, 1.7, garage_z), Vector3(0.3, 3.4, 6.2), marble_mat, true)
	MapArchBuilder.add_static_box(v_root, "GarageNorthW", Vector3(3.2, 1.7, garage_z - 3.0), Vector3(7.0, 3.4, 0.3), marble_mat, true)
	MapArchBuilder.add_label_3d(v_root, "RichVillaSign", Vector3(6.5, 5.3, 0.0), title_vi, Color(1.0, 0.82, 0.24), 0.0082, 38)

	var chandelier: OmniLight3D = OmniLight3D.new()
	chandelier.position = Vector3(0.0, 3.8, 0.0)
	chandelier.light_color = Color(1.0, 0.90, 0.68)
	chandelier.light_energy = 1.25
	chandelier.omni_range = 12.0
	v_root.add_child(chandelier)


func _build_mansion_district_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -62.0, 54.0)
	MapArchBuilder.add_label_3d(
		arch,
		"DistrictBanner",
		Vector3(0.0, 4.2, 38.0),
		"🏛 KHU BIỆT THỰ CAO CẤP (MAP 2)\nAn ninh dày đặc — Chứa Hồ Sơ Mật #2 & #3 cùng dàn siêu xe!",
		Color(1.0, 0.84, 0.25),
		0.0085,
		38
	)
	_build_rich_villa_shell(
		arch, "Mansion_East_A_Shell", Vector3(19.0, 0.0, 22.0), false, "💎 BIỆT THỰ ĐÔNG NAM (HỒ SƠ MẬT #2)"
	)
	_build_rich_villa_shell_east_signed(
		arch, "Mansion_West_B_Shell", Vector3(-19.0, 0.0, 18.0), "💎 BIỆT THỰ TÂY NAM (KÉT SẮT ĐÔI & XE SANG)"
	)
	_build_rich_villa_shell(
		arch, "Mansion_East_C_Shell", Vector3(19.0, 0.0, -8.0), false, "💎 DINH THỰ CHỦ NGÂN HÀNG (HỒ SƠ MẬT #3)"
	)
	MapArchBuilder.add_label_3d(
		arch,
		"MansionPoliceSign",
		Vector3(0.0, 5.4, -42.0),
		"🚓 ĐỒN CẢNH SÁT KHU BIỆT THỰ",
		Color(0.38, 0.72, 1.0),
		0.0088,
		40
	)


func _build_secret_vault_geometry(arch: Node3D) -> void:
	_build_street_spine(arch, -62.0, 52.0)

	var steel_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.22, 0.28), 0.42, 0.78)
	var gold_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(
		Color(1.0, 0.80, 0.18), 0.18, 0.95, Color(0.5, 0.35, 0.05), 1.2
	)

	# Central Underground/Fortified Vault Complex at (0, 0, 5) with East & West armored wings
	var vault: Node3D = Node3D.new()
	vault.name = "SecretVaultComplex"
	vault.position = Vector3(0.0, 0.0, 4.0)
	arch.add_child(vault)

	MapArchBuilder.add_static_box(vault, "VaultRoof", Vector3(0.0, 5.2, 0.0), Vector3(32.0, 0.5, 24.0), steel_mat, true)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultSouthFront", Vector3(0.0, 0.0, 12.0), 32.0, 5.0, 0.45, 0.0, 1.3, 2.3, steel_mat)
	MapArchBuilder.add_wall_with_doorway_x(vault, "VaultNorthExit", Vector3(0.0, 0.0, -12.0), 32.0, 5.0, 0.45, 0.0, 1.3, 2.3, steel_mat)
	MapArchBuilder.add_static_box(vault, "VaultWestWall", Vector3(-16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultEastWall", Vector3(16.0, 2.5, 0.0), Vector3(0.45, 5.0, 24.0), steel_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultGoldPillarL", Vector3(-6.0, 2.5, 0.0), Vector3(1.2, 5.0, 1.2), gold_mat, true)
	MapArchBuilder.add_static_box(vault, "VaultGoldPillarR", Vector3(6.0, 2.5, 0.0), Vector3(1.2, 5.0, 1.2), gold_mat, true)

	for lp: Vector3 in [Vector3(0.0, 4.3, 0.0), Vector3(-9.0, 4.3, 0.0), Vector3(9.0, 4.3, 0.0)]:
		var vlight: OmniLight3D = OmniLight3D.new()
		vlight.position = lp
		vlight.light_color = Color(1.0, 0.84, 0.35)
		vlight.light_energy = 1.65
		vlight.omni_range = 16.0
		vault.add_child(vlight)

	MapArchBuilder.add_label_3d(
		vault,
		"VaultSign",
		Vector3(0.0, 6.2, 12.5),
		"👑 KHO BẠC NGẦM BÍ MẬT (MAP ĐẶC BIỆT)\nKho vàng tối mật mở từ 3 Hồ Sơ Mật — Cẩn thận SWAT & Camera!",
		Color(1.0, 0.84, 0.22),
		0.009,
		40
	)
