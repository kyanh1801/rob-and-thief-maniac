class_name HideoutTerminalStation3D
extends StaticBody3D

## Physical interactive Computer Terminal / Skill Board / Map Unlock Board inside Hideout.

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export_range(0, 2) var station_tab: int = 0
@export var station_title_vi: String = "MÁY TÍNH CỬA HÀNG"
@export var prompt_text_vi: String = "[E] Mở Cửa Hàng Vũ Khí & Trang Bị"
@export var screen_color: Color = Color(0.22, 0.78, 1.0, 1.0)


func _ready() -> void:
	add_to_group("interactable")
	add_to_group("hideout_terminal_station")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 1
	_build_station_visuals()


func get_interaction_prompt(_player: Node = null) -> String:
	return prompt_text_vi


func interact(_player: Node = null) -> bool:
	var term_ui: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term_ui != null and term_ui.has_method("open_terminal"):
		term_ui.call("open_terminal", station_tab)
		return true
	return false


func _build_station_visuals() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(1.7, 2.0, 0.9)
		cs.shape = box
		cs.position = Vector3(0.0, 1.0, 0.0)
		add_child(cs)

	if get_node_or_null("VisualRoot") == null:
		var vroot: Node3D = Node3D.new()
		vroot.name = "VisualRoot"
		add_child(vroot)

		var desk_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(Color(0.20, 0.23, 0.29), 0.7, 0.4)
		var screen_mat: StandardMaterial3D = MapArchBuilder.make_flat_mat(screen_color, 0.2, 0.2, screen_color, 1.8)

		MapArchBuilder.add_static_box(vroot, "DeskBase", Vector3(0.0, 0.5, 0.0), Vector3(1.6, 1.0, 0.8), desk_mat, false)
		MapArchBuilder.add_static_box(vroot, "BoardFrame", Vector3(0.0, 1.48, -0.22), Vector3(1.5, 0.95, 0.14), desk_mat, false)
		MapArchBuilder.add_static_box(vroot, "GlowScreen", Vector3(0.0, 1.48, -0.14), Vector3(1.34, 0.78, 0.04), screen_mat, false)
		MapArchBuilder.add_label_3d(vroot, "HeaderSign", Vector3(0.0, 2.25, 0.0), station_title_vi, screen_color, 0.008, 38)
