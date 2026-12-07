extends StaticBody3D

## Flush non-billboard sticky/desk PIN code note (`group "alarm_code_note"`).
## Zero floating billboards, zero emojis — lies flat on a desk/table inside Rich Villas!

const LAYER_DOOR_BREAKABLE: int = 1 << 1

var house_id: String = "villa_01"
var pin_code: String = "4826"
var note_discovered: bool = false
var is_read: bool = false
var linked_keypad: Node = null


func _ready() -> void:
	add_to_group("alarm_code_note")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = 0
	_build_visuals()


func setup_note(p_house_id: String, p_pin: String, p_keypad: Node = null) -> void:
	house_id = p_house_id
	pin_code = p_pin
	linked_keypad = p_keypad
	if is_inside_tree():
		var lbl: Label3D = get_node_or_null("NoteText3D") as Label3D
		if lbl != null:
			lbl.text = "PIN: %s" % pin_code


func _build_visuals() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(0.36, 0.08, 0.28)
		cs.shape = box
		cs.position = Vector3(0.0, 0.03, 0.0)
		add_child(cs)

	if get_node_or_null("PaperSheet") == null:
		var paper_mi: MeshInstance3D = MeshInstance3D.new()
		paper_mi.name = "PaperSheet"
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(0.28, 0.012, 0.20)
		paper_mi.mesh = bm
		paper_mi.position = Vector3(0.0, 0.008, 0.0)
		paper_mi.material_override = MapArchBuilder.make_flat_mat(Color(0.96, 0.88, 0.56), 0.88, 0.0)
		add_child(paper_mi)

	if get_node_or_null("NoteText3D") == null:
		var lbl: Label3D = Label3D.new()
		lbl.name = "NoteText3D"
		lbl.position = Vector3(0.0, 0.017, 0.0)
		lbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		lbl.text = "PIN: %s" % pin_code
		lbl.modulate = Color(0.10, 0.12, 0.18, 1.0)
		lbl.outline_size = 0
		lbl.font_size = 28
		lbl.pixel_size = 0.0024
		lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		add_child(lbl)


func get_interaction_prompt(_player: Node = null) -> String:
	if note_discovered:
		return "Giấy ghi chú mã báo động: PIN %s (Đã lưu)" % pin_code
	return "[E] Đọc giấy ghi chú mã báo động (PIN: %s)" % pin_code


func interact(player: Node = null) -> bool:
	_apply_note_discovered_local(player)

	if _is_online_multiplayer():
		if multiplayer.is_server():
			_rpc_sync_note_discovered.rpc()
		else:
			_rpc_request_discover_note.rpc_id(1)

	AutoloadBridge.play_ui_click(get_tree())
	if get_tree() != null:
		get_tree().call_group("hud", "show_toast", "Đã lưu mã PIN Báo Động: %s" % pin_code, false)
	return true


func _is_online_multiplayer() -> bool:
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return false
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _apply_note_discovered_local(player: Node = null) -> void:
	note_discovered = true
	is_read = true
	if linked_keypad != null and is_instance_valid(linked_keypad):
		if linked_keypad.has_method("mark_pin_note_read"):
			linked_keypad.call("mark_pin_note_read", player)
		elif "note_discovered" in linked_keypad:
			linked_keypad.set("note_discovered", true)

	if is_inside_tree() and get_tree() != null:
		for kp: Node in get_tree().get_nodes_in_group("alarm_keypad"):
			if kp != null and is_instance_valid(kp):
				var matches_house: bool = ("house_id" in kp and str(kp.get("house_id")) == house_id)
				var matches_pin: bool = ("pin_code" in kp and str(kp.get("pin_code")) == pin_code)
				if matches_house or matches_pin:
					if kp.has_method("mark_pin_note_read"):
						kp.call("mark_pin_note_read", player)
					elif "note_discovered" in kp:
						kp.set("note_discovered", true)
		for p_node: Node in get_tree().get_nodes_in_group("player"):
			if p_node != null and is_instance_valid(p_node):
				_store_pin_on_player(p_node)

	if player != null and is_instance_valid(player):
		_store_pin_on_player(player)


func _store_pin_on_player(p_node: Node) -> void:
	var pins: Dictionary = {}
	if p_node.has_meta("known_alarm_pins") and p_node.get_meta("known_alarm_pins") is Dictionary:
		pins = (p_node.get_meta("known_alarm_pins") as Dictionary).duplicate()
	pins[house_id] = pin_code
	p_node.set_meta("known_alarm_pins", pins)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_discover_note() -> void:
	if multiplayer != null and multiplayer.is_server():
		_apply_note_discovered_local(null)
		_rpc_sync_note_discovered.rpc()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_note_discovered() -> void:
	var was_known: bool = note_discovered
	_apply_note_discovered_local(null)
	if not was_known and get_tree() != null:
		get_tree().call_group("hud", "show_toast", "Đồng đội đã tìm thấy mã PIN Báo Động: %s" % pin_code, false)
