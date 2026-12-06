class_name HideoutController
extends Node3D

## Daytime Hideout Map Controller (Map 0).
## Completely separate daytime indoor/garage facility with TeamVan3D, SellZoneLever3D,
## spaced Shop/Skill/Map Terminals (0 label overlap), and live Co-op multi-player spawning.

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

	var floor_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.24, 0.26, 0.30), 0.90, 0.04)
	var wall_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.44, 0.33, 0.27), 0.90, 0.02)
	var beam_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.18, 0.20, 0.24), 0.65, 0.55)
	var bay_stripe_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.20, 0.48, 0.72), 0.78, 0.15)
	var table_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.32, 0.24, 0.18), 0.85, 0.06)

	MapArchBuilder.add_static_box(arch_root, "MainFloor", Vector3(0.0, -0.25, 0.0), Vector3(28.0, 0.5, 22.0), floor_mat)

	MapArchBuilder.add_static_box(arch_root, "NorthWall", Vector3(0.0, 3.0, -11.0), Vector3(28.0, 6.0, 0.5), wall_mat)
	MapArchBuilder.add_static_box(arch_root, "SouthWall", Vector3(0.0, 3.0, 11.0), Vector3(28.0, 6.0, 0.5), wall_mat)
	MapArchBuilder.add_static_box(arch_root, "WestWall", Vector3(-14.0, 3.0, 0.0), Vector3(0.5, 6.0, 22.0), wall_mat)
	MapArchBuilder.add_wall_with_doorway_z(
		arch_root, "EastGarageWall", Vector3(14.0, 0.0, 0.0), 22.0, 6.0, 0.5, -1.5, 6.0, 4.2, wall_mat
	)

	var yard_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.34, 0.37, 0.40), 0.90, 0.02)
	MapArchBuilder.add_static_box(arch_root, "SunnyCourtyard", Vector3(19.0, -0.25, -1.5), Vector3(10.0, 0.5, 12.0), yard_mat)
	MapArchBuilder.add_static_box(arch_root, "CourtyardFenceN", Vector3(19.0, 1.2, -7.5), Vector3(10.0, 2.4, 0.4), beam_mat)
	MapArchBuilder.add_static_box(arch_root, "CourtyardFenceS", Vector3(19.0, 1.2, 4.5), Vector3(10.0, 2.4, 0.4), beam_mat)
	MapArchBuilder.add_static_box(arch_root, "CourtyardGateE", Vector3(24.0, 1.2, -1.5), Vector3(0.4, 2.4, 12.0), beam_mat)

	MapArchBuilder.add_static_box(arch_root, "RoofNorth", Vector3(0.0, 6.1, -8.0), Vector3(28.4, 0.35, 6.5), beam_mat)
	MapArchBuilder.add_static_box(arch_root, "RoofSouth", Vector3(0.0, 6.1, 8.0), Vector3(28.4, 0.35, 6.5), beam_mat)
	MapArchBuilder.add_static_box(arch_root, "RoofBeamA", Vector3(-6.0, 5.85, 0.0), Vector3(0.45, 0.35, 22.0), beam_mat)
	MapArchBuilder.add_static_box(arch_root, "RoofBeamB", Vector3(6.0, 5.85, 0.0), Vector3(0.45, 0.35, 22.0), beam_mat)

	MapArchBuilder.add_static_box(arch_root, "GarageBayOutline", Vector3(7.6, 0.015, -1.5), Vector3(4.2, 0.03, 7.2), bay_stripe_mat, false)

	# Shop Delivery Tray Table cleanly separated at x = -9.8 so zero labels collide!
	MapArchBuilder.add_static_box(arch_root, "ShopDeliveryTable", Vector3(-9.8, 0.45, -7.6), Vector3(1.8, 0.9, 1.1), table_mat, true)
	MapArchBuilder.add_label_3d(
		arch_root,
		"DeliverySign",
		Vector3(-9.8, 1.65, -7.6),
		"📦 BÀN NHẬN ĐỒ SHOP",
		Color(0.45, 0.92, 1.0),
		0.0065,
		30
	)

	MapArchBuilder.add_label_3d(
		arch_root,
		"SellZoneSign",
		Vector3(-7.4, 3.2, 0.5),
		"💰 KHU BÁN ĐỒ ĂN TRỘM + CẦN GẠT\n(100% Quota + 20%..40% Ví riêng)",
		Color(1.0, 0.85, 0.22),
		0.0072,
		34
	)
	MapArchBuilder.add_label_3d(
		arch_root,
		"GarageVanSign",
		Vector3(7.6, 3.5, -1.5),
		"🚐 GARA XE TẢI ĐỘI (TEAM VAN)\nChất sẵn đồ hợp pháp trước phi vụ!",
		Color(0.35, 0.95, 0.58),
		0.0072,
		34
	)

	for lp: Vector3 in [Vector3(-6.5, 4.6, -2.0), Vector3(0.0, 4.8, -7.5), Vector3(7.6, 4.6, -1.5)]:
		var light: OmniLight3D = OmniLight3D.new()
		light.position = lp
		light.light_color = Color(1.0, 0.92, 0.78)
		light.light_energy = 1.05
		light.omni_range = 15.0
		arch_root.add_child(light)
