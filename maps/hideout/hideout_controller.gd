class_name HideoutController
extends Node3D

## Daytime Hideout Warehouse Controller (Map 0).
## Wave 3 "Indie Craft" Overhaul: brick walls with concrete pilasters, steel roof trusses,
## warm hanging industrial SpotLight3D pools, diegetic `.glb` station models, pallets/crates,
## triplanar concrete/wood/rug textures, SSAO + soft shadows, and ZERO floating billboards!

const SPAWN_POSITIONS: Array[Vector3] = [
	Vector3(-2.0, 0.2, 5.5),
	Vector3(0.0, 0.2, 5.5),
	Vector3(2.0, 0.2, 5.5),
	Vector3(0.0, 0.2, 7.4),
]

@onready var team_van: TeamVan3D = $TeamVan3D as TeamVan3D
@onready var sell_zone_lever: SellZoneLever3D = $SellZoneLever3D as SellZoneLever3D
@onready var terminals_ui: HideoutTerminalsUI = $HideoutTerminalsUI as HideoutTerminalsUI
@onready var delivery_spawn: Marker3D = $ShopDeliverySpawn as Marker3D


func _ready() -> void:
	MapArchBuilder.register_tree_exit_cleanup(get_tree())
	add_to_group("hideout_map")
	_build_hideout_architecture()

	if team_van != null:
		team_van.is_in_hideout = true

	if terminals_ui != null:
		terminals_ui.delivery_spawn_node = delivery_spawn
		if not terminals_ui.heist_map_launched.is_connected(_on_heist_map_launching):
			terminals_ui.heist_map_launched.connect(_on_heist_map_launching)

	_restore_van_cargo_from_session()
	MapSessionSpawner.spawn_players_if_live_session(self, SPAWN_POSITIONS)

	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null:
		if nm.has_signal("peer_list_changed"):
			var cb: Callable = Callable(self, "_on_peers_changed")
			if not nm.is_connected("peer_list_changed", cb):
				nm.connect("peer_list_changed", cb)
		if nm.has_signal("player_info_updated"):
			var icb: Callable = Callable(self, "_on_player_info_updated")
			if not nm.is_connected("player_info_updated", icb):
				nm.connect("player_info_updated", icb)


func _exit_tree() -> void:
	MapArchBuilder.release_world_environments_recursive(self)


func _on_peers_changed(_peers: Array) -> void:
	MapSessionSpawner.spawn_players_if_live_session(self, SPAWN_POSITIONS)


func _on_player_info_updated(_peer_id: int, _info: Dictionary) -> void:
	MapSessionSpawner.spawn_players_if_live_session(self, SPAWN_POSITIONS)


func _on_heist_map_launching(_map_id: String) -> void:
	if team_van == null:
		return
	var manifest: Array[Dictionary] = team_van.export_cargo_manifest(true)
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null:
		gs.set_meta("van_cargo_manifest", manifest)
		if gs.has_method("set_van_cargo_manifest"):
			gs.call("set_van_cargo_manifest", manifest)


func _restore_van_cargo_from_session() -> void:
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
		if manifest.size() > 0 and gs.has_method("set_van_cargo_manifest"):
			var empty_manifest: Array[Dictionary] = []
			gs.call("set_van_cargo_manifest", empty_manifest)
	if manifest.is_empty() and gs.has_meta("van_cargo_manifest"):
		var meta_var: Variant = gs.get_meta("van_cargo_manifest")
		if typeof(meta_var) == TYPE_ARRAY:
			manifest = meta_var
		gs.set_meta("van_cargo_manifest", [])

	if manifest.size() > 0:
		team_van.spawn_cargo_from_manifest(manifest)


func _build_hideout_architecture() -> void:
	if get_node_or_null("DaytimeWorldEnvironment") == null:
		MapArchBuilder.create_daytime_hideout_environment(self)

	var arch_root: Node3D = Node3D.new()
	arch_root.name = "HideoutArchitecture"
	add_child(arch_root)

	var floor_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.56, 0.58, 0.62), 0.28, 0.88, 0.04)
	var wall_brick_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("brick_wall.png", Color(0.74, 0.56, 0.48), 0.36, 0.88, 0.02)
	var pillar_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("concrete_floor.png", Color(0.46, 0.48, 0.52), 0.45, 0.86, 0.06)
	var steel_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.17, 0.20, 0.24), 0.50, 0.72)
	var roof_deck_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("roof_shingles.png", Color(0.28, 0.31, 0.36), 0.35, 0.84, 0.18)
	var wood_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("wood_planks.png", Color(0.66, 0.48, 0.33), 0.55, 0.82, 0.04)
	var rug_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("fabric_rug.png", Color(0.62, 0.24, 0.22), 0.65, 0.92, 0.0)
	var bay_stripe_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.92, 0.72, 0.16), 0.65, 0.12)
	var bay_fill_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("asphalt_road.png", Color(0.32, 0.35, 0.40), 0.40, 0.88, 0.05)

	# Warehouse Concrete Slab & Perimeter Brick Walls
	MapArchBuilder.add_static_box(arch_root, "MainFloor", Vector3(0.0, -0.25, 0.0), Vector3(28.0, 0.5, 22.0), floor_mat)
	MapArchBuilder.add_static_box(arch_root, "NorthWall", Vector3(0.0, 3.0, -11.0), Vector3(28.0, 6.0, 0.5), wall_brick_mat)
	MapArchBuilder.add_static_box(arch_root, "SouthWall", Vector3(0.0, 3.0, 11.0), Vector3(28.0, 6.0, 0.5), wall_brick_mat)
	MapArchBuilder.add_static_box(arch_root, "WestWall", Vector3(-14.0, 3.0, 0.0), Vector3(0.5, 6.0, 22.0), wall_brick_mat)
	MapArchBuilder.add_wall_with_doorway_z(
		arch_root, "EastGarageWall", Vector3(14.0, 0.0, 0.0), 22.0, 6.0, 0.5, -1.5, 6.0, 4.2, wall_brick_mat
	)
	MapArchBuilder.add_door_frame_trim_z(arch_root, "GarageDoorTrim", Vector3(14.0, 0.0, 0.0), -1.5, 6.0, 4.2, 0.5, steel_mat)

	# Concrete Wall Dado Baseboards & Structural Pilasters (breaks up flat walls!)
	MapArchBuilder.add_static_box(arch_root, "DadoNorth", Vector3(0.0, 0.45, -10.68), Vector3(27.6, 0.90, 0.14), pillar_mat, false)
	MapArchBuilder.add_static_box(arch_root, "DadoSouth", Vector3(0.0, 0.45, 10.68), Vector3(27.6, 0.90, 0.14), pillar_mat, false)
	MapArchBuilder.add_static_box(arch_root, "DadoWest", Vector3(-13.68, 0.45, 0.0), Vector3(0.14, 0.90, 21.6), pillar_mat, false)

	for px: float in [-11.5, -3.0, 3.0, 11.5]:
		MapArchBuilder.add_static_box(arch_root, "PilasterN_%s" % str(px), Vector3(px, 3.0, -10.62), Vector3(0.52, 6.0, 0.28), pillar_mat, false)
		MapArchBuilder.add_static_box(arch_root, "PilasterS_%s" % str(px), Vector3(px, 3.0, 10.62), Vector3(0.52, 6.0, 0.28), pillar_mat, false)
	for pz: float in [-6.5, 0.0, 6.5]:
		MapArchBuilder.add_static_box(arch_root, "PilasterW_%s" % str(pz), Vector3(-13.62, 3.0, pz), Vector3(0.28, 6.0, 0.52), pillar_mat, false)

	# Mounted Non-Billboard Industrial Stencil Plaques flush on the North, West, and South Walls
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueShop", Vector3(-5.8, 2.72, -10.71), 0.0, Vector2(2.4, 0.42), "CỬA HÀNG VŨ KHÍ", Color(1.0, 0.84, 0.28)
	)
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueSkills", Vector3(0.0, 2.72, -10.71), 0.0, Vector2(2.4, 0.42), "NÂNG CẤP KỸ NĂNG", Color(0.36, 0.86, 1.0)
	)
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueMaps", Vector3(5.8, 2.72, -10.71), 0.0, Vector2(2.4, 0.42), "BẢN ĐỒ PHI VỤ", Color(0.36, 0.96, 0.58)
	)
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueRepairBench", Vector3(-13.71, 2.55, -3.4), 90.0, Vector2(2.75, 0.42), "BÀN HÀN PHỤC HỒI ĐỒ", Color(1.0, 0.80, 0.28)
	)
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueVoucherArcade", Vector3(-13.71, 2.55, 3.2), 90.0, Vector2(2.85, 0.42), "MÁY QUAY VÉ ĐẶC QUYỀN", Color(0.36, 0.96, 0.68)
	)
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueHideoutBed", Vector3(5.25, 2.55, 10.71), 180.0, Vector2(3.15, 0.42), "GIƯỜNG TẦNG (+MÁU TỐI ĐA)", Color(1.0, 0.56, 0.58)
	)
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueHideoutConditioning", Vector3(9.30, 2.55, 10.71), 180.0, Vector2(2.95, 0.42), "TRẠM THỂ LỰC (+STAMINA)", Color(0.36, 0.88, 1.0)
	)
	MapArchBuilder.add_architectural_wall_plaque(
		arch_root, "PlaqueCyberDecoder", Vector3(0.0, 2.55, 10.71), 180.0, Vector2(3.55, 0.42), "TRẠM GIẢI MÃ ĐIỆN TỬ (x1.35)", Color(0.30, 0.96, 0.88)
	)

	# Sunny Exterior Courtyard, Chain-Link Fence & Daylight Industrial District Skyline Beyond Garage Door (#245 #5, #262 #4, #283!)
	var yard_road_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("asphalt_road.png", Color(0.86, 0.88, 0.92), 0.34, 0.84, 0.0, Color.BLACK, 1.0, 0.50)
	# Dry daytime courtyard tarmac: uniform roughness = 0.84 + warm charcoal albedo + sky bounce fill so shaded asphalt never crushes to #0A0B0D or forms patchy spots!
	yard_road_mat.roughness_texture = null
	yard_road_mat.roughness = 0.84
	yard_road_mat.metallic = 0.0
	yard_road_mat.metallic_specular = 0.24
	var yard_grass_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("grass_turf.png", Color(0.36, 0.60, 0.32), 0.35, 0.94, 0.0)
	var galv_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.62, 0.66, 0.72), 0.38, 0.78)
	var mesh_fence_mat: StandardMaterial3D = StandardMaterial3D.new()
	mesh_fence_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_fence_mat.albedo_color = Color(0.70, 0.75, 0.82, 0.12)
	mesh_fence_mat.roughness = 0.48
	mesh_fence_mat.metallic = 0.65

	MapArchBuilder.add_static_box(arch_root, "SunnyCourtyard", Vector3(19.0, -0.25, -1.5), Vector3(10.0, 0.5, 12.0), yard_road_mat)
	var yard_fill: OmniLight3D = OmniLight3D.new()
	yard_fill.name = "CourtyardDaylightFill"
	yard_fill.position = Vector3(18.5, 4.2, -1.5)
	yard_fill.light_color = Color(0.92, 0.95, 1.0)
	yard_fill.light_energy = 0.68
	yard_fill.light_specular = 0.12
	yard_fill.omni_range = 16.5
	arch_root.add_child(yard_fill)
	MapArchBuilder.add_static_box(arch_root, "CourtyardLawnN", Vector3(19.2, -0.22, -10.5), Vector3(9.6, 0.5, 6.0), yard_grass_mat, false)
	MapArchBuilder.add_static_box(arch_root, "CourtyardLawnS", Vector3(19.2, -0.22, 7.5), Vector3(9.6, 0.5, 6.0), yard_grass_mat, false)
	MapArchBuilder.add_static_box(arch_root, "CourtyardFenceN", Vector3(19.0, 1.1, -7.5), Vector3(10.0, 2.2, 0.35), steel_mat)
	MapArchBuilder.add_static_box(arch_root, "CourtyardFenceS", Vector3(19.0, 1.1, 4.5), Vector3(10.0, 2.2, 0.35), steel_mat)
	# Collidable invisible boundary + see-through galvanized chain-link fence at x = 24.0m
	var gate_body: StaticBody3D = StaticBody3D.new()
	gate_body.name = "CourtyardGateE"
	gate_body.position = Vector3(24.0, 1.1, -1.5)
	gate_body.collision_layer = 1
	gate_body.collision_mask = 0
	var gate_cs: CollisionShape3D = CollisionShape3D.new()
	var gate_box: BoxShape3D = BoxShape3D.new()
	gate_box.size = Vector3(0.35, 2.2, 12.0)
	gate_cs.shape = gate_box
	gate_body.add_child(gate_cs)
	arch_root.add_child(gate_body)
	MapArchBuilder.add_static_box(arch_root, "ChainLinkTopRailE", Vector3(24.0, 2.18, -1.5), Vector3(0.07, 0.07, 12.0), galv_mat, false)
	MapArchBuilder.add_static_box(arch_root, "ChainLinkMidRailE", Vector3(24.0, 1.12, -1.5), Vector3(0.05, 0.05, 12.0), galv_mat, false)
	MapArchBuilder.add_static_box(arch_root, "ChainLinkBotRailE", Vector3(24.0, 0.10, -1.5), Vector3(0.06, 0.06, 12.0), galv_mat, false)
	MapArchBuilder.add_static_box(arch_root, "ChainLinkScreenE", Vector3(24.0, 1.10, -1.5), Vector3(0.015, 2.10, 11.9), mesh_fence_mat, false)
	for fz_p: float in [-7.4, -4.4, -1.5, 1.4, 4.4]:
		MapArchBuilder.add_static_box(arch_root, "ChainLinkPost_%d" % int(roundf((fz_p + 8.0) * 10.0)), Vector3(24.0, 1.12, fz_p), Vector3(0.09, 2.24, 0.09), galv_mat, false)
	var wire_idx: int = 0
	var wz: float = -6.8
	while wz <= 3.9:
		MapArchBuilder.add_static_box(arch_root, "ChainWireV_%d" % wire_idx, Vector3(24.0, 1.12, wz), Vector3(0.022, 2.08, 0.022), galv_mat, false)
		wz += 0.95
		wire_idx += 1

	for bz_bol: float in [-4.7, 1.7]:
		var b_tag: String = "N" if bz_bol < -1.5 else "S"
		MapArchBuilder.add_static_box(arch_root, "GarageBollard_%s" % b_tag, Vector3(14.65, 0.46, bz_bol), Vector3(0.18, 0.92, 0.18), bay_stripe_mat, false)

	# Sunlit Distant Industrial Yard, Corrugated Shipping Containers & Brick Warehouse Skyline (`x = 24..58m`)
	var backdrop: Node3D = Node3D.new()
	backdrop.name = "HideoutEastBackdrop"
	arch_root.add_child(backdrop)
	var dist_brick_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("brick_wall.png", Color(0.76, 0.56, 0.46), 0.34, 0.86, 0.02)
	var dist_plaster_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("plaster_siding.png", Color(0.78, 0.80, 0.82), 0.36, 0.84, 0.02)
	var cont_rust_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.68, 0.30, 0.20), 0.64, 0.26)
	var cont_rust_rib_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.54, 0.22, 0.15), 0.68, 0.28)
	var cont_blue_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.20, 0.42, 0.66), 0.62, 0.28)
	var cont_blue_rib_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.15, 0.32, 0.52), 0.66, 0.30)
	var cont_olive_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.30, 0.46, 0.32), 0.64, 0.24)
	var cont_olive_rib_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.22, 0.36, 0.24), 0.68, 0.26)

	MapArchBuilder.add_static_box(backdrop, "ExteriorIndustrialLot", Vector3(41.5, -0.26, -1.5), Vector3(35.0, 0.5, 42.0), yard_road_mat, false)
	MapArchBuilder.add_static_box(backdrop, "ExteriorVergeN", Vector3(41.5, -0.23, -18.5), Vector3(36.0, 0.5, 10.0), yard_grass_mat, false)
	MapArchBuilder.add_static_box(backdrop, "ExteriorVergeS", Vector3(41.5, -0.23, 15.5), Vector3(36.0, 0.5, 10.0), yard_grass_mat, false)
	_build_corrugated_shipping_container(backdrop, "ShippingContainerRust", Vector3(30.5, 1.30, -6.2), true, cont_rust_mat, cont_rust_rib_mat, galv_mat)
	_build_corrugated_shipping_container(backdrop, "ShippingContainerBlue", Vector3(30.5, 3.92, -6.2), true, cont_blue_mat, cont_blue_rib_mat, galv_mat)
	_build_corrugated_shipping_container(backdrop, "ShippingContainerOlive", Vector3(33.2, 1.30, 4.4), false, cont_olive_mat, cont_olive_rib_mat, galv_mat)
	MapArchBuilder.add_static_box(backdrop, "DistantWarehouseCenter", Vector3(48.0, 4.2, -1.5), Vector3(9.5, 8.4, 22.0), dist_brick_mat, false)
	MapArchBuilder.add_static_box(backdrop, "DistantRoofCorniceC", Vector3(43.1, 8.35, -1.5), Vector3(0.45, 0.34, 22.4), pillar_mat, false)
	MapArchBuilder.add_static_box(backdrop, "DistantWarehouseNorth", Vector3(46.0, 3.4, -16.5), Vector3(8.5, 6.8, 11.0), dist_plaster_mat, false)
	MapArchBuilder.add_static_box(backdrop, "DistantWarehouseSouth", Vector3(46.5, 3.6, 13.5), Vector3(8.8, 7.2, 11.5), dist_plaster_mat, false)
	MapArchBuilder.add_scenic_prop(backdrop, "BackdropPineN", Vector3(28.5, 0.0, -11.5), 14.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.18, 0.46, 0.24), false, false, 1.25)
	MapArchBuilder.add_scenic_prop(backdrop, "BackdropOakS", Vector3(29.0, 0.0, 8.8), -22.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.22, 0.50, 0.24), false, false, 1.25)
	MapArchBuilder.add_scenic_prop(backdrop, "BackdropOakMid", Vector3(37.5, 0.0, -1.2), 32.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.22, 0.50, 0.24), false, false, 1.30)

	MapArchBuilder.add_scenic_prop(arch_root, "YardPineN", Vector3(21.5, 0.0, -9.8), 18.0, "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.18, 0.46, 0.24), false)
	MapArchBuilder.add_scenic_prop(arch_root, "YardOakS", Vector3(21.0, 0.0, 6.8), -25.0, "res://assets/models/props/oak_tree.glb", Vector3(0.5, 2.2, 0.5), Color(0.22, 0.50, 0.24), false)
	# Strictly bound CourtyardWindGrass to x in [14.8, 23.4] (West of fence & ExteriorIndustrialLot) and exclude SunnyCourtyard (#262 #4)!
	var hideout_lawn_exclusions: Array[Rect2] = [Rect2(13.5, -7.9, 10.8, 12.8)]
	MapArchBuilder.populate_lawn_grass_multimesh(
		arch_root, "CourtyardWindGrass", Rect2(14.8, -13.0, 8.6, 23.0), hideout_lawn_exclusions, 200, 501, 0.0
	)

	# Warehouse Roof Decking (Fresnel Clerestory Skylight Strip in Center) & Steel Roof Trusses
	MapArchBuilder.add_static_box(arch_root, "RoofNorth", Vector3(0.0, 6.1, -7.2), Vector3(28.4, 0.32, 8.0), roof_deck_mat, true, false)
	MapArchBuilder.add_static_box(arch_root, "RoofSouth", Vector3(0.0, 6.1, 7.2), Vector3(28.4, 0.32, 8.0), roof_deck_mat, true, false)
	var skylight_glass_mat: Material = MapArchBuilder.make_stylized_glass_material(
		Color(0.22, 0.42, 0.62, 0.22), Color(0.72, 0.90, 1.00, 1.0)
	)
	var skylight_pane: MeshInstance3D = MapArchBuilder.add_static_box(
		arch_root, "ClerestorySkylightGlass", Vector3(0.0, 6.16, 0.0), Vector3(28.0, 0.04, 6.36), skylight_glass_mat, false
	) as MeshInstance3D
	if skylight_pane != null:
		skylight_pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mx: float in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		var mullion: MeshInstance3D = MapArchBuilder.add_static_box(
			arch_root, "SkylightMullion_%s" % str(mx), Vector3(mx, 6.17, 0.0), Vector3(0.10, 0.08, 6.40), steel_mat, false
		) as MeshInstance3D
		if mullion != null:
			mullion.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	for tx: float in [-9.0, -3.0, 3.0, 9.0]:
		var t_node: Node3D = Node3D.new()
		t_node.name = "SteelTruss_%s" % str(tx)
		t_node.position = Vector3(tx, 5.55, 0.0)
		arch_root.add_child(t_node)
		MapArchBuilder.add_static_box(t_node, "BottomChord", Vector3.ZERO, Vector3(0.24, 0.22, 21.8), steel_mat, false)
		MapArchBuilder.add_static_box(t_node, "TopChord", Vector3(0.0, 0.48, 0.0), Vector3(0.24, 0.18, 21.8), steel_mat, false)
		for sz: float in [-8.0, -4.0, 0.0, 4.0, 8.0]:
			MapArchBuilder.add_static_box(t_node, "WebPost_%s" % str(sz), Vector3(0.0, 0.24, sz), Vector3(0.16, 0.46, 0.16), steel_mat, false)

	# Painted Garage Bay Apron, Lounge Rug & Shop Delivery Workbench
	MapArchBuilder.add_static_box(arch_root, "GarageBayPad", Vector3(7.6, 0.012, -1.5), Vector3(4.6, 0.02, 7.6), bay_fill_mat, false)
	MapArchBuilder.add_static_box(arch_root, "GarageStripeW", Vector3(5.3, 0.02, -1.5), Vector3(0.16, 0.02, 7.6), bay_stripe_mat, false)
	MapArchBuilder.add_static_box(arch_root, "GarageStripeE", Vector3(9.9, 0.02, -1.5), Vector3(0.16, 0.02, 7.6), bay_stripe_mat, false)
	MapArchBuilder.add_static_box(arch_root, "BriefingRug", Vector3(0.0, 0.015, -4.8), Vector3(7.2, 0.02, 3.6), rug_mat, false)

	# Shop Delivery Tray Workbench at (-9.8, 0, -7.6)
	MapArchBuilder.add_static_box(arch_root, "ShopDeliveryTable", Vector3(-9.8, 0.45, -7.6), Vector3(1.85, 0.90, 1.12), wood_mat, true)
	MapArchBuilder.add_static_box(arch_root, "DeliveryTrayRim", Vector3(-9.8, 0.92, -7.6), Vector3(1.90, 0.05, 1.16), steel_mat, false)

	# Diegetic Warehouse Props in Unused Corners (Crates, Sofa Lounge, Floor Lamp)
	MapArchBuilder.add_static_box(arch_root, "StorageCrateA", Vector3(-12.4, 0.55, -9.2), Vector3(1.3, 1.1, 1.3), wood_mat, true)
	MapArchBuilder.add_static_box(arch_root, "StorageCrateB", Vector3(-12.5, 1.45, -9.3), Vector3(0.95, 0.75, 0.95), wood_mat, true)
	MapArchBuilder.add_static_box(arch_root, "StorageCrateC", Vector3(-12.3, 0.50, 8.6), Vector3(1.4, 1.0, 1.2), wood_mat, true)
	MapArchBuilder.add_scenic_prop(arch_root, "HideoutLoungeSofa", Vector3(-7.9, 0.0, 9.35), 0.0, "res://assets/models/props/sofa_couch.glb", Vector3(1.9, 0.85, 0.88), Color(0.46, 0.22, 0.20), true)
	MapArchBuilder.add_scenic_prop(arch_root, "HideoutFridge", Vector3(-10.45, 0.0, 9.55), 0.0, "res://assets/models/props/kitchen_fridge.glb", Vector3(0.85, 1.85, 0.82), Color(0.78, 0.82, 0.86), true)
	MapArchBuilder.add_scenic_prop(arch_root, "HideoutFloorLamp", Vector3(-6.1, 0.0, 9.35), 0.0, "res://assets/models/props/floor_lamp.glb", Vector3(0.42, 1.65, 0.42), Color(0.95, 0.80, 0.50), true)
	MapArchBuilder.add_static_box(arch_root, "LoungeCoffeeTable", Vector3(-7.9, 0.24, 8.15), Vector3(1.10, 0.48, 0.56), wood_mat, true)
	MapArchBuilder.add_framed_wall_art(arch_root, "HideoutBlueprintArt", Vector3(-7.9, 2.15, 10.68), 180.0, Vector2(1.65, 0.96), Color(0.14, 0.30, 0.52), Color(0.92, 0.78, 0.34))

	# Wave G2: Subtle Golden Sunbeam Dust Motes Under Clerestory Skylight & Interactive Jolt Physics Clutter!
	MapArchBuilder.populate_ambient_dust_motes_multimesh(
		arch_root, "HideoutSunbeamMotes", AABB(Vector3(-11.0, 0.8, -3.2), Vector3(22.0, 4.6, 6.4)), 85, 5109, Color(1.0, 0.93, 0.76)
	)
	MapArchBuilder.spawn_physics_clutter_prop(arch_root, "HideoutBoxNW", "cardboard_box", Vector3(-10.85, 0.02, -9.35), 14.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch_root, "HideoutBoxSW", "cardboard_box", Vector3(-11.45, 0.02, 7.15), -22.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch_root, "HideoutGarageConeN", "traffic_cone", Vector3(12.85, 0.02, -4.95), 0.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch_root, "HideoutGarageConeS", "traffic_cone", Vector3(12.85, 0.02, 1.95), 0.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch_root, "HideoutLoungeMug", "ceramic_mug", Vector3(-8.15, 0.49, 8.15), 25.0)
	MapArchBuilder.spawn_physics_clutter_prop(arch_root, "HideoutLoungeBottle", "glass_bottle", Vector3(-7.62, 0.49, 8.12), -15.0)

	# Warm Hanging Industrial SpotLight3D Fixtures Casting Real Light Pools!
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampShop", Vector3(-6.5, 5.5, -7.2), 1.15, Color(1.0, 0.90, 0.72), 2.3, 13.0, 54.0)
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampCenter", Vector3(0.0, 5.5, -6.8), 1.15, Color(1.0, 0.92, 0.78), 2.3, 13.0, 54.0)
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampMapBoard", Vector3(5.8, 5.5, -7.2), 1.15, Color(1.0, 0.92, 0.78), 2.2, 13.0, 54.0)
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampSellBay", Vector3(-7.4, 5.5, 0.5), 1.25, Color(1.0, 0.86, 0.62), 2.4, 14.0, 56.0)
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampVanBay", Vector3(7.6, 5.5, -1.5), 1.15, Color(0.96, 0.94, 0.86), 2.4, 15.0, 58.0)
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampWestStations", Vector3(-11.4, 5.5, -0.1), 1.20, Color(1.0, 0.88, 0.66), 2.1, 13.0, 54.0)
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampSouthQuarters", Vector3(7.25, 5.5, 8.2), 1.20, Color(0.96, 0.92, 0.82), 2.1, 13.0, 54.0)
	MapArchBuilder.add_hanging_industrial_lamp(arch_root, "LampCyberDecoder", Vector3(0.0, 5.5, 8.2), 1.20, Color(0.84, 0.96, 0.98), 2.1, 13.0, 54.0)

	# Wave G1: Box-Projected Interior Warehouse ReflectionProbe so brushed steel, vehicle paint, & workbenches gleam naturally!
	MapArchBuilder.add_box_reflection_probe(
		arch_root, "HideoutWarehouseProbe", Vector3(0.0, 3.0, 0.0), Vector3(28.4, 6.4, 22.4), true, 0.68, Color(0.46, 0.42, 0.36)
	)

	_spawn_hideout_meta_stations()


func _spawn_hideout_meta_stations() -> void:
	_spawn_single_hideout_station(
		"RepairWorkbench3D",
		"res://entities/interactables/repair_workbench_3d.tscn",
		"res://entities/interactables/repair_workbench_3d.gd",
		"res://assets/models/props/repair_workbench.glb",
		Vector3(-12.2, 0.0, -3.4),
		-90.0,
		{},
		Vector3(1.5, 0.95, 0.85),
		Color(0.38, 0.30, 0.22)
	)
	_spawn_single_hideout_station(
		"VoucherArcade3D",
		"res://entities/interactables/voucher_arcade_3d.tscn",
		"res://entities/interactables/voucher_arcade_3d.gd",
		"res://assets/models/props/voucher_arcade.glb",
		Vector3(-12.2, 0.0, 3.2),
		-90.0,
		{},
		Vector3(0.95, 1.85, 0.85),
		Color(0.18, 0.28, 0.42)
	)
	_spawn_single_hideout_station(
		"HideoutBedStation",
		"res://entities/interactables/hideout_furniture_station_3d.tscn",
		"res://entities/interactables/hideout_furniture_station_3d.gd",
		"res://assets/models/props/hideout_bunk_bed.glb",
		Vector3(5.25, 0.0, 9.2),
		180.0,
		{"upgrade_type": "bed", "upgrade_id": "bed", "station_id": "bed"},
		Vector3(2.0, 1.55, 1.05),
		Color(0.42, 0.28, 0.24)
	)
	_spawn_single_hideout_station(
		"HideoutConditioningStation",
		"res://entities/interactables/hideout_furniture_station_3d.tscn",
		"res://entities/interactables/hideout_furniture_station_3d.gd",
		"res://assets/models/props/hideout_ac_trainer.glb",
		Vector3(9.30, 0.0, 9.2),
		0.0,
		{"upgrade_type": "conditioning", "upgrade_id": "conditioning", "station_id": "conditioning"},
		Vector3(1.45, 1.65, 0.95),
		Color(0.24, 0.36, 0.46)
	)
	_spawn_single_hideout_station(
		"CyberDecoderStation3D",
		"res://entities/interactables/cyber_decoder_station_3d.tscn",
		"res://entities/interactables/cyber_decoder_station_3d.gd",
		"res://assets/models/props/cyber_decoder_station.glb",
		Vector3(0.0, 0.0, 9.2),
		0.0,
		{},
		Vector3(1.45, 0.95, 0.85),
		Color(0.14, 0.32, 0.36)
	)


func _spawn_single_hideout_station(
	node_name: String,
	scene_path: String,
	script_path: String,
	fallback_glb: String,
	pos: Vector3,
	rot_y_deg: float,
	props: Dictionary,
	fallback_size: Vector3,
	fallback_col: Color
) -> Node3D:
	var existing: Node3D = get_node_or_null(node_name) as Node3D
	if existing != null:
		return existing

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

	if inst != null:
		inst.name = node_name
		inst.position = pos
		inst.rotation_degrees.y = rot_y_deg
		for k: Variant in props.keys():
			var pk: String = str(k)
			if pk in inst:
				inst.set(pk, props[k])
		add_child(inst)
		return inst

	return MapArchBuilder.add_scenic_prop(self, node_name, pos, rot_y_deg, fallback_glb, fallback_size, fallback_col, true, false)


func _build_corrugated_shipping_container(
	parent: Node3D,
	node_name: String,
	center_pos: Vector3,
	along_z: bool,
	body_mat: Material,
	rib_mat: Material,
	hardware_mat: Material
) -> Node3D:
	var c_root: Node3D = Node3D.new()
	c_root.name = node_name
	c_root.position = center_pos
	if not along_z:
		c_root.rotation_degrees.y = 90.0
	parent.add_child(c_root)

	MapArchBuilder.add_static_box(c_root, "ContainerCore", Vector3.ZERO, Vector3(2.44, 2.58, 6.06), body_mat, false)
	MapArchBuilder.add_static_box(c_root, "TopFrameRail", Vector3(0.0, 1.28, 0.0), Vector3(2.50, 0.08, 6.12), rib_mat, false)
	MapArchBuilder.add_static_box(c_root, "BottomFrameRail", Vector3(0.0, -1.28, 0.0), Vector3(2.50, 0.08, 6.12), rib_mat, false)
	for sx: float in [-1.22, 1.22]:
		for sz: float in [-3.02, 3.02]:
			MapArchBuilder.add_static_box(
				c_root,
				"CornerPost_%s_%s" % ["W" if sx < 0.0 else "E", "N" if sz < 0.0 else "S"],
				Vector3(sx, 0.0, sz),
				Vector3(0.10, 2.62, 0.10),
				rib_mat,
				false
			)
	# Vertical corrugated steel ribs along both long sides + end-door vertical locking rods
	for r_i: int in range(-6, 7):
		var rz: float = float(r_i) * 0.42
		MapArchBuilder.add_static_box(c_root, "RibW_%d" % (r_i + 6), Vector3(-1.235, 0.0, rz), Vector3(0.04, 2.36, 0.16), rib_mat, false)
		MapArchBuilder.add_static_box(c_root, "RibE_%d" % (r_i + 6), Vector3(1.235, 0.0, rz), Vector3(0.04, 2.36, 0.16), rib_mat, false)
	for rod_x: float in [-0.45, 0.45]:
		MapArchBuilder.add_static_box(
			c_root, "DoorLockRod_%s" % ("L" if rod_x < 0.0 else "R"), Vector3(rod_x, 0.0, -3.05), Vector3(0.045, 2.40, 0.045), hardware_mat, false
		)
	return c_root
