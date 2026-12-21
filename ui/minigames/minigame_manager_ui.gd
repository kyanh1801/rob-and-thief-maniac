extends Control

## Central Tactile Minigame Host (`group "minigame_overlay_host"` inside `ui/hud/hud.tscn`).
## Hosts Lockpick, Safe Crack dB, Car Hotwire, and Blackbox POS Card Swiper modals.
## Hidden (`visible = false`, `MOUSE_FILTER_IGNORE`) by default so 1280x720 HUD tests see 0 extra UI!

signal minigame_opened(minigame_id: String)
signal minigame_closed(minigame_id: String, succeeded: bool)

const LockpickScript: GDScript = preload("res://ui/minigames/lockpick_minigame_ui.gd")
const SafeCrackScript: GDScript = preload("res://ui/minigames/safe_crack_minigame_ui.gd")
const HotwireScript: GDScript = preload("res://ui/minigames/hotwire_minigame_ui.gd")
const PosSwiperScript: GDScript = preload("res://ui/minigames/pos_card_swiper_ui.gd")
const RepairBenchScript: GDScript = preload("res://ui/minigames/repair_bench_minigame_ui.gd")
const GlassCutScript: GDScript = preload("res://ui/minigames/glass_cut_minigame_ui.gd")
const CyberDecoderScript: GDScript = preload("res://ui/minigames/cyber_decoder_minigame_ui.gd")

var is_open: bool = false
var active_minigame_id: String = ""

var lockpick_ui: PanelContainer = null
var safe_crack_ui: PanelContainer = null
var hotwire_ui: PanelContainer = null
var pos_swiper_ui: PanelContainer = null
var repair_bench_ui: PanelContainer = null
var glass_cut_ui: PanelContainer = null
var cyber_decoder_ui: PanelContainer = null

var _dimmer: ColorRect = null
var _center: CenterContainer = null
var _pending_on_complete: Callable = Callable()
var _pending_on_cancel: Callable = Callable()


func _ready() -> void:
	add_to_group("minigame_overlay_host")
	add_to_group("minigame_manager")
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_children()


func _build_children() -> void:
	_dimmer = ColorRect.new()
	_dimmer.name = "Dimmer"
	_dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dimmer.color = Color(0.01, 0.02, 0.04, 0.78)
	_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dimmer)

	_center = CenterContainer.new()
	_center.name = "CenterModalAnchor"
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_center)

	lockpick_ui = LockpickScript.new()
	lockpick_ui.name = "LockpickMinigameUI"
	lockpick_ui.visible = false
	lockpick_ui.connect("lockpick_completed", _on_lockpick_completed)
	lockpick_ui.connect("lockpick_canceled", _on_any_canceled)
	_center.add_child(lockpick_ui)

	safe_crack_ui = SafeCrackScript.new()
	safe_crack_ui.name = "SafeCrackMinigameUI"
	safe_crack_ui.visible = false
	safe_crack_ui.connect("safe_crack_completed", _on_safe_crack_completed)
	safe_crack_ui.connect("safe_crack_canceled", _on_any_canceled)
	_center.add_child(safe_crack_ui)

	hotwire_ui = HotwireScript.new()
	hotwire_ui.name = "HotwireMinigameUI"
	hotwire_ui.visible = false
	hotwire_ui.connect("hotwire_completed", _on_hotwire_completed)
	hotwire_ui.connect("hotwire_canceled", _on_any_canceled)
	_center.add_child(hotwire_ui)

	pos_swiper_ui = PosSwiperScript.new()
	pos_swiper_ui.name = "PosCardSwiperUI"
	pos_swiper_ui.visible = false
	pos_swiper_ui.connect("pos_transaction_finished", _on_pos_finished)
	pos_swiper_ui.connect("pos_canceled", _on_any_canceled)
	_center.add_child(pos_swiper_ui)

	repair_bench_ui = RepairBenchScript.new()
	repair_bench_ui.name = "RepairBenchMinigameUI"
	repair_bench_ui.visible = false
	repair_bench_ui.connect("repair_completed", _on_repair_completed)
	repair_bench_ui.connect("repair_canceled", _on_any_canceled)
	_center.add_child(repair_bench_ui)

	glass_cut_ui = GlassCutScript.new()
	glass_cut_ui.name = "GlassCutMinigameUI"
	glass_cut_ui.visible = false
	glass_cut_ui.connect("glass_cut_completed", _on_glass_cut_completed)
	glass_cut_ui.connect("glass_cut_canceled", _on_any_canceled)
	_center.add_child(glass_cut_ui)

	cyber_decoder_ui = CyberDecoderScript.new()
	cyber_decoder_ui.name = "CyberDecoderMinigameUI"
	cyber_decoder_ui.visible = false
	cyber_decoder_ui.connect("cyber_decode_completed", _on_cyber_decode_completed)
	cyber_decoder_ui.connect("cyber_decode_canceled", _on_any_canceled)
	_center.add_child(cyber_decoder_ui)


func is_minigame_active() -> bool:
	return is_open and visible


func get_active_minigame_control() -> Control:
	match active_minigame_id:
		"lockpick":
			return lockpick_ui
		"safe_crack":
			return safe_crack_ui
		"hotwire":
			return hotwire_ui
		"pos_swiper":
			return pos_swiper_ui
		"repair":
			return repair_bench_ui
		"glass_cut":
			return glass_cut_ui
		"cyber_decoder":
			return cyber_decoder_ui
	return null


func _is_pause_or_settings_open_above() -> bool:
	if get_tree() == null:
		return false
	for grp: String in ["settings_ui", "pause_menu"]:
		for n: Node in get_tree().get_nodes_in_group(grp):
			if n != null and is_instance_valid(n) and "is_open" in n and bool(n.get("is_open")):
				return true
	return false


func _input(event: InputEvent) -> void:
	if not is_minigame_active() or not (event is InputEventKey):
		return
	if _is_pause_or_settings_open_above():
		return
	var active_ctrl: Control = get_active_minigame_control()
	if active_ctrl != null and active_ctrl.has_method("handle_key_input"):
		if bool(active_ctrl.call("handle_key_input", event)):
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return
	var kev: InputEventKey = event as InputEventKey
	if kev.pressed and not kev.echo:
		var kc: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
		if kc == KEY_ESCAPE:
			cancel_active_minigame()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER:
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
			return


func _unhandled_input(event: InputEvent) -> void:
	if not is_minigame_active() or _is_pause_or_settings_open_above():
		return
	var active_ctrl: Control = get_active_minigame_control()
	if active_ctrl != null and active_ctrl.has_method("handle_key_input"):
		if bool(active_ctrl.call("handle_key_input", event)):
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		var kc: Key = kev.keycode if kev.keycode != KEY_NONE else kev.physical_keycode
		if kev.pressed and not kev.echo:
			if kc == KEY_ESCAPE:
				cancel_active_minigame()
				get_viewport().set_input_as_handled()
			elif kc == KEY_ENTER or kc == KEY_KP_ENTER:
				get_viewport().set_input_as_handled()


func _activate_modal(id: String, on_complete: Callable, on_cancel: Callable) -> void:
	if get_tree() != null:
		var hud_n: Node = get_tree().get_first_node_in_group("hud")
		if hud_n != null and "_chat_open" in hud_n and bool(hud_n.get("_chat_open")) and hud_n.has_method("_set_chat_focus"):
			hud_n.call("_set_chat_focus", false)
	if get_viewport() != null:
		get_viewport().gui_release_focus()
	for c: Control in [lockpick_ui, safe_crack_ui, hotwire_ui, pos_swiper_ui, repair_bench_ui, glass_cut_ui, cyber_decoder_ui]:
		if c != null:
			c.visible = false
	active_minigame_id = id
	_pending_on_complete = on_complete
	_pending_on_cancel = on_cancel
	is_open = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	minigame_opened.emit(id)


func close_all_minigames(succeeded: bool = false) -> void:
	var prev_id: String = active_minigame_id
	for c: Control in [lockpick_ui, safe_crack_ui, hotwire_ui, pos_swiper_ui, repair_bench_ui, glass_cut_ui, cyber_decoder_ui]:
		if c != null:
			c.visible = false
	is_open = false
	visible = false
	active_minigame_id = ""
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if DisplayServer.get_name() != "headless" and not _is_other_blocking_modal_open():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not prev_id.is_empty():
		minigame_closed.emit(prev_id, succeeded)


func _is_other_blocking_modal_open() -> bool:
	if get_tree() == null:
		return false
	for grp: String in ["settings_ui", "pause_menu", "hideout_terminals_ui", "night_summary_ui"]:
		for n: Node in get_tree().get_nodes_in_group(grp):
			if n == null or n == self or not is_instance_valid(n):
				continue
			if "is_open" in n and bool(n.get("is_open")):
				return true
			if n is CanvasItem and (n as CanvasItem).visible and not ("is_open" in n):
				return true
	var hud_n: Node = get_tree().get_first_node_in_group("hud")
	if hud_n != null and "_chat_open" in hud_n and bool(hud_n.get("_chat_open")):
		return true
	return false


static func _invoke_callback_safe(cb: Callable, arg0: Variant = null, arg1: Variant = null) -> void:
	if not cb.is_valid():
		return
	var argc: int = cb.get_argument_count()
	if argc >= 2:
		cb.call(arg0, arg1)
	elif argc == 1:
		cb.call(arg0)
	else:
		cb.call()


func cancel_active_minigame() -> void:
	if not is_minigame_active():
		return
	var cb: Callable = _pending_on_cancel
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(false)
	_invoke_callback_safe(cb, false)


# --- Public Launchers & Aliases for Gameplay Entities & Headless Tests ---

func open_lockpick_minigame(
	target_door: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("lockpick", on_complete, on_cancel)
	lockpick_ui.call("open_session", target_door, peer_id)
	return lockpick_ui


func start_lockpick_minigame(
	target_door: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_lockpick_minigame(target_door, peer_id, on_complete, on_cancel)


func open_safe_crack_minigame(
	target_safe: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("safe_crack", on_complete, on_cancel)
	safe_crack_ui.call("open_session", target_safe, peer_id)
	return safe_crack_ui


func open_safe_crack(
	target_safe: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_safe_crack_minigame(target_safe, peer_id, on_complete, on_cancel)


func open_hotwire_minigame(
	target_car: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("hotwire", on_complete, on_cancel)
	hotwire_ui.call("open_session", target_car, peer_id)
	return hotwire_ui


func open_hotwire(
	target_car: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_hotwire_minigame(target_car, peer_id, on_complete, on_cancel)


var _pending_pos_world_item: Object = null


func open_pos_card_swiper(
	card_or_target: Variant = "bank_card",
	peer_id: int = 1,
	slot_index: int = -1,
	hidden_balance_override: int = -1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("pos_swiper", on_complete, on_cancel)
	_pending_pos_world_item = null
	var resolved_card_id: String = "bank_card"
	if card_or_target is Object and is_instance_valid(card_or_target):
		var obj: Object = card_or_target as Object
		if "item_id" in obj:
			resolved_card_id = str(obj.get("item_id"))
			_pending_pos_world_item = obj
	elif typeof(card_or_target) == TYPE_STRING:
		resolved_card_id = String(card_or_target)
	var auto_econ: bool = not on_complete.is_valid()
	if pos_swiper_ui != null and pos_swiper_ui.has_method("open_pos_session"):
		pos_swiper_ui.call("open_pos_session", resolved_card_id, peer_id, slot_index, hidden_balance_override, auto_econ)
	return pos_swiper_ui


func open_pos_swiper(
	card_or_target: Variant = "bank_card",
	peer_id: int = 1,
	slot_index: int = -1,
	hidden_balance_override: int = -1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_pos_card_swiper(card_or_target, peer_id, slot_index, hidden_balance_override, on_complete, on_cancel)


func open_repair_minigame(
	target_bench_or_item: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("repair", on_complete, on_cancel)
	repair_bench_ui.call("open_session", target_bench_or_item, peer_id)
	return repair_bench_ui


func open_repair_bench_minigame(
	target_bench_or_item: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_repair_minigame(target_bench_or_item, peer_id, on_complete, on_cancel)


func start_repair_minigame(
	target_bench_or_item: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_repair_minigame(target_bench_or_item, peer_id, on_complete, on_cancel)


func open_glass_cut_minigame(
	target_glass: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("glass_cut", on_complete, on_cancel)
	glass_cut_ui.call("open_session", target_glass, peer_id)
	return glass_cut_ui


func open_glass_cutter_minigame(
	target_glass: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_glass_cut_minigame(target_glass, peer_id, on_complete, on_cancel)


func start_glass_cut_minigame(
	target_glass: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_glass_cut_minigame(target_glass, peer_id, on_complete, on_cancel)


func open_cyber_decoder_minigame(
	target_station: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("cyber_decoder", on_complete, on_cancel)
	cyber_decoder_ui.call("open_session", target_station, peer_id)
	return cyber_decoder_ui


func open_decoder_minigame(
	target_station: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_cyber_decoder_minigame(target_station, peer_id, on_complete, on_cancel)


func start_cyber_decoder_minigame(
	target_station: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_cyber_decoder_minigame(target_station, peer_id, on_complete, on_cancel)


# --- Internal Completion Handlers ---

func _on_lockpick_completed(target_door: Object, peer_id: int) -> void:
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(true)
	if cb.is_valid():
		_invoke_callback_safe(cb, peer_id, target_door)
		return
	if target_door != null and is_instance_valid(target_door):
		if target_door.has_method("complete_lockpick_from_minigame"):
			target_door.call("complete_lockpick_from_minigame", peer_id)
		elif target_door.has_method("try_lockpick"):
			target_door.call("try_lockpick", peer_id)


func _on_safe_crack_completed(target_safe: Object, peer_id: int) -> void:
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(true)
	if cb.is_valid():
		_invoke_callback_safe(cb, peer_id, target_safe)


func _on_hotwire_completed(target_car: Object, peer_id: int) -> void:
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(true)
	if cb.is_valid():
		_invoke_callback_safe(cb, peer_id, target_car)
		return
	if target_car != null and is_instance_valid(target_car):
		if target_car.has_method("complete_hotwire_from_minigame"):
			target_car.call("complete_hotwire_from_minigame", peer_id)
		elif "is_hotwired" in target_car:
			target_car.set("is_hotwired", true)


func _on_pos_finished(success: bool, charged_amount: int, _card_id: String, peer_id: int) -> void:
	if _pending_pos_world_item != null and is_instance_valid(_pending_pos_world_item):
		if _pending_pos_world_item.has_method("consume_and_despawn_authoritative"):
			_pending_pos_world_item.call("consume_and_despawn_authoritative", peer_id, false)
	_pending_pos_world_item = null
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(success)
	if cb.is_valid():
		var argc: int = cb.get_argument_count()
		if argc >= 2:
			cb.call(success, charged_amount)
		elif argc == 1:
			cb.call(charged_amount)
		else:
			cb.call()


func _on_any_canceled(_arg0: Variant = null, _arg1: Variant = null) -> void:
	cancel_active_minigame()


func _on_repair_completed(target_obj: Object, peer_id: int) -> void:
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(true)
	if cb.is_valid():
		if cb.get_argument_count() >= 1:
			cb.call(peer_id)
		else:
			cb.call()
		return
	if target_obj != null and is_instance_valid(target_obj):
		if target_obj.has_method("complete_repair_from_minigame"):
			target_obj.call("complete_repair_from_minigame", peer_id)
		elif target_obj.has_method("repair_nearest_damaged_item"):
			target_obj.call("repair_nearest_damaged_item", peer_id)
		elif target_obj.has_method("set_condition_pct"):
			target_obj.call("set_condition_pct", 100.0)
		elif "condition_pct" in target_obj:
			target_obj.set("condition_pct", 100.0)


func _on_glass_cut_completed(target_glass: Object, peer_id: int) -> void:
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(true)
	if cb.is_valid():
		if cb.get_argument_count() >= 1:
			cb.call(peer_id)
		else:
			cb.call()
		return
	if target_glass != null and is_instance_valid(target_glass):
		if target_glass.has_method("complete_glass_cut_from_minigame"):
			target_glass.call("complete_glass_cut_from_minigame", peer_id)
		elif target_glass.has_method("try_cut_glass"):
			target_glass.call("try_cut_glass", peer_id)
		elif target_glass.has_method("cut_silently"):
			target_glass.call("cut_silently", peer_id)


func _on_cyber_decode_completed(target_station: Object, peer_id: int) -> void:
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	close_all_minigames(true)
	if cb.is_valid():
		if cb.get_argument_count() >= 1:
			cb.call(peer_id)
		else:
			cb.call()
		return
	if target_station != null and is_instance_valid(target_station):
		if target_station.has_method("complete_decode_from_minigame"):
			target_station.call("complete_decode_from_minigame", peer_id)
		elif target_station.has_method("decode_all_eligible_items"):
			target_station.call("decode_all_eligible_items", peer_id)
