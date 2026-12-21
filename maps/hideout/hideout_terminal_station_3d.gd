class_name HideoutTerminalStation3D
extends StaticBody3D

## Physical diegetic Computer Terminal / Skill Locker Rack / Heist Plan Board inside Hideout.
## Uses sculpted `.glb` station models (`shop_computer_desk.glb`, `skill_locker_rack.glb`, `heist_plan_board.glb`)
## with zero floating billboard signs — identified naturally via silhouette, warm spotlight, and crosshair prompt!

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export_range(0, 2) var station_tab: int = 0
@export var station_title_vi: String = "CỬA HÀNG TRANG BỊ"
@export var prompt_text_vi: String = "[E] Mở Cửa Hàng Vũ Khí & Trang Bị"
@export var screen_color: Color = Color(0.22, 0.78, 1.0, 1.0)


func _ready() -> void:
	add_to_group("interactable")
	add_to_group("hideout_terminal_station")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 1
	_build_station_visuals()


func get_interaction_prompt(_player: Node = null) -> String:
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager") if is_inside_tree() else null
	if sm != null and sm.has_method("get_action_key_label"):
		var k_lbl: String = str(sm.call("get_action_key_label", "interact")).strip_edges()
		if not k_lbl.is_empty() and k_lbl != "?" and prompt_text_vi.begins_with("[E] "):
			return "[%s] %s" % [k_lbl, prompt_text_vi.trim_prefix("[E] ")]
	return prompt_text_vi


func interact(_player: Node = null) -> bool:
	var term_ui: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term_ui != null and term_ui.has_method("open_terminal"):
		term_ui.call("open_terminal", station_tab)
		return true
	return false


func _get_station_glb_path() -> String:
	match station_tab:
		0:
			return "res://assets/models/props/shop_computer_desk.glb"
		1:
			return "res://assets/models/props/skill_locker_rack.glb"
		_:
			return "res://assets/models/props/heist_plan_board.glb"


func _build_station_visuals() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(1.75, 2.0, 0.95)
		cs.shape = box
		cs.position = Vector3(0.0, 1.0, 0.0)
		add_child(cs)

	if get_node_or_null("VisualRoot") == null:
		var vroot: Node3D = Node3D.new()
		vroot.name = "VisualRoot"
		add_child(vroot)

		var glb_path: String = _get_station_glb_path()
		var loaded_model: Node3D = null
		if ResourceLoader.exists(glb_path):
			var res: Resource = load(glb_path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				if inst is Node3D:
					loaded_model = inst as Node3D

		if loaded_model != null:
			loaded_model.name = "StationPropGLB"
			# All station .glbs (`shop_computer_desk`, `skill_locker_rack`, `heist_plan_board`) face -Z; rotate 180 deg so screens/maps face +Z into Hideout!
			loaded_model.rotation_degrees.y = 180.0
			vroot.add_child(loaded_model)
		else:
			_build_diegetic_fallback(vroot)

		# Subtle warm desk/board accent glow light (no floating text billboard!)
		var accent_omni: OmniLight3D = OmniLight3D.new()
		accent_omni.name = "StationAccentLight"
		accent_omni.position = Vector3(0.0, 1.55, 0.45)
		accent_omni.light_color = screen_color.lerp(Color(1.0, 0.92, 0.78), 0.45)
		accent_omni.light_energy = 0.75
		accent_omni.omni_range = 3.8
		MapArchBuilder.configure_light_distance_fade(accent_omni, 22.0, 8.0)
		vroot.add_child(accent_omni)
		MapArchBuilder.apply_visibility_range_recursive(vroot, 36.0)


func _build_diegetic_fallback(vroot: Node3D) -> void:
	var wood_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("wood_planks.png", Color(0.38, 0.26, 0.17), 0.9, 0.82, 0.05)
	var steel_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.20, 0.23, 0.28), 0.52, 0.68)
	var glow_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(screen_color, 0.25, 0.15, screen_color, 1.35)

	if station_tab == 0:
		# Retro CRT Monitor + Keyboard + Tower on Wooden Workbench
		MapArchBuilder.add_static_box(vroot, "DeskTop", Vector3(0.0, 0.76, 0.0), Vector3(1.62, 0.08, 0.82), wood_mat, false)
		for lx: float in [-0.72, 0.72]:
			for lz: float in [-0.34, 0.34]:
				MapArchBuilder.add_static_box(vroot, "Leg_%s_%s" % [str(lx), str(lz)], Vector3(lx, 0.36, lz), Vector3(0.08, 0.72, 0.08), steel_mat, false)
		var beige_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.76, 0.73, 0.66), 0.72, 0.08)
		MapArchBuilder.add_static_box(vroot, "CRTBody", Vector3(-0.15, 1.08, -0.08), Vector3(0.56, 0.48, 0.46), beige_mat, false)
		MapArchBuilder.add_static_box(vroot, "CRTScreen", Vector3(-0.15, 1.09, 0.16), Vector3(0.46, 0.36, 0.03), glow_mat, false)
		MapArchBuilder.add_static_box(vroot, "Keyboard", Vector3(-0.15, 0.82, 0.24), Vector3(0.48, 0.04, 0.18), beige_mat, false)
		MapArchBuilder.add_static_box(vroot, "PCTower", Vector3(0.46, 1.02, -0.06), Vector3(0.24, 0.46, 0.48), steel_mat, false)
	elif station_tab == 1:
		# Industrial Skill Pegboard & Locker Rack
		MapArchBuilder.add_static_box(vroot, "RackFrame", Vector3(0.0, 1.05, -0.18), Vector3(1.65, 2.05, 0.36), steel_mat, false)
		MapArchBuilder.add_static_box(vroot, "PegboardBack", Vector3(0.0, 1.25, 0.01), Vector3(1.48, 1.35, 0.04), wood_mat, false)
		MapArchBuilder.add_static_box(vroot, "AccentStrip", Vector3(0.0, 1.98, 0.02), Vector3(1.52, 0.07, 0.04), glow_mat, false)
	else:
		# Heist Blueprint Corkboard Table & Easel
		var cork_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.56, 0.40, 0.24), 0.90, 0.02)
		var paper_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.92, 0.90, 0.84), 0.85, 0.02)
		MapArchBuilder.add_static_box(vroot, "PlanTable", Vector3(0.0, 0.74, 0.08), Vector3(1.60, 0.08, 0.78), wood_mat, false)
		MapArchBuilder.add_static_box(vroot, "CorkBoard", Vector3(0.0, 1.42, -0.22), Vector3(1.56, 0.98, 0.08), wood_mat, false)
		MapArchBuilder.add_static_box(vroot, "CorkSurface", Vector3(0.0, 1.42, -0.17), Vector3(1.44, 0.86, 0.03), cork_mat, false)
		MapArchBuilder.add_static_box(vroot, "MapCardA", Vector3(-0.38, 1.46, -0.14), Vector3(0.42, 0.34, 0.02), paper_mat, false)
		MapArchBuilder.add_static_box(vroot, "MapCardB", Vector3(0.28, 1.38, -0.14), Vector3(0.48, 0.38, 0.02), paper_mat, false)
		MapArchBuilder.add_static_box(vroot, "StatusStrip", Vector3(0.0, 1.88, -0.14), Vector3(1.42, 0.05, 0.02), glow_mat, false)
