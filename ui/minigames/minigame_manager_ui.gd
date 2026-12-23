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
const PickpocketScript: GDScript = preload("res://ui/minigames/pickpocket_minigame_ui.gd")
const StreetAtmScript: GDScript = preload("res://ui/minigames/street_atm_minigame_ui.gd")
const SmartAlarmWireScript: GDScript = preload("res://ui/minigames/smart_alarm_wire_minigame_ui.gd")

var is_open: bool = false
var active_minigame_id: String = ""

var lockpick_ui: PanelContainer = null
var safe_crack_ui: PanelContainer = null
var hotwire_ui: PanelContainer = null
var pos_swiper_ui: PanelContainer = null
var repair_bench_ui: PanelContainer = null
var glass_cut_ui: PanelContainer = null
var cyber_decoder_ui: PanelContainer = null
var pickpocket_ui: PanelContainer = null
var street_atm_ui: PanelContainer = null
var smart_alarm_wire_ui: PanelContainer = null

var _dimmer: ColorRect = null
var _center: CenterContainer = null
var _pending_on_complete: Callable = Callable()
var _pending_on_cancel: Callable = Callable()
var _result_close_timer: float = 0.0
var _result_close_succeeded: bool = false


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

	pickpocket_ui = PickpocketScript.new()
	pickpocket_ui.name = "PickpocketMinigameUI"
	pickpocket_ui.visible = false
	pickpocket_ui.connect("pickpocket_completed", _on_pickpocket_completed)
	pickpocket_ui.connect("pickpocket_failed", _on_pickpocket_failed)
	pickpocket_ui.connect("pickpocket_canceled", _on_any_canceled)
	_center.add_child(pickpocket_ui)

	street_atm_ui = StreetAtmScript.new()
	street_atm_ui.name = "StreetAtmMinigameUI"
	street_atm_ui.visible = false
	street_atm_ui.connect("atm_skim_completed", _on_street_atm_completed)
	street_atm_ui.connect("atm_skim_failed", _on_street_atm_failed)
	street_atm_ui.connect("atm_skim_canceled", _on_any_canceled)
	_center.add_child(street_atm_ui)

	smart_alarm_wire_ui = SmartAlarmWireScript.new()
	smart_alarm_wire_ui.name = "SmartAlarmWireMinigameUI"
	smart_alarm_wire_ui.visible = false
	smart_alarm_wire_ui.connect("smart_alarm_wire_cut", _on_smart_alarm_wire_cut)
	smart_alarm_wire_ui.connect("smart_alarm_wire_canceled", _on_any_canceled)
	_center.add_child(smart_alarm_wire_ui)


func _get_all_minigame_panels() -> Array[Control]:
	return [
		lockpick_ui,
		safe_crack_ui,
		hotwire_ui,
		pos_swiper_ui,
		repair_bench_ui,
		glass_cut_ui,
		cyber_decoder_ui,
		pickpocket_ui,
		street_atm_ui,
		smart_alarm_wire_ui,
	]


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
		"pickpocket":
			return pickpocket_ui
		"street_atm":
			return street_atm_ui
		"smart_alarm_wire":
			return smart_alarm_wire_ui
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
		if kc == KEY_ENTER or kc == KEY_KP_ENTER or kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE]:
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
			elif kc == KEY_ENTER or kc == KEY_KP_ENTER or kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE]:
				get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _result_close_timer > 0.0:
		_result_close_timer -= delta
		if _result_close_timer <= 0.0:
			_result_close_timer = 0.0
			close_all_minigames(_result_close_succeeded)


func _finish_or_schedule_result_hold(succeeded: bool) -> void:
	var active_ctrl: Control = get_active_minigame_control()
	if active_ctrl != null and active_ctrl.has_method("is_holding_result_feedback") and bool(active_ctrl.call("is_holding_result_feedback")):
		_result_close_succeeded = succeeded
		_result_close_timer = 0.35
		return
	close_all_minigames(succeeded)


static func _get_method_arg_count_for_obj(obj: Object, method_name: String) -> int:
	if obj == null:
		return -1
	for md: Dictionary in obj.get_method_list():
		if str(md.get("name", "")) == method_name:
			return (md.get("args", []) as Array).size()
	return -1


func _activate_modal(id: String, on_complete: Callable, on_cancel: Callable) -> void:
	_result_close_timer = 0.0
	if get_tree() != null:
		var hud_n: Node = get_tree().get_first_node_in_group("hud")
		if hud_n != null and "_chat_open" in hud_n and bool(hud_n.get("_chat_open")) and hud_n.has_method("_set_chat_focus"):
			hud_n.call("_set_chat_focus", false)
	if get_viewport() != null:
		get_viewport().gui_release_focus()
	for c: Control in _get_all_minigame_panels():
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
	_result_close_timer = 0.0
	var prev_id: String = active_minigame_id
	for c: Control in _get_all_minigame_panels():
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
	if _result_close_timer > 0.0:
		close_all_minigames(_result_close_succeeded)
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


func open_pickpocket_minigame(
	target_npc: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	var ply: Node = _find_peer_player(peer_id)
	if ply != null and "_pickpocket_session_resolved" in ply:
		ply.set("_pickpocket_session_resolved", false)
	_activate_modal("pickpocket", on_complete, on_cancel)
	pickpocket_ui.call("open_session", target_npc, peer_id)
	return pickpocket_ui


func start_pickpocket_minigame(
	target_npc: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_pickpocket_minigame(target_npc, peer_id, on_complete, on_cancel)


func open_pickpocket(
	target_npc: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_pickpocket_minigame(target_npc, peer_id, on_complete, on_cancel)


func open_street_atm_minigame(
	target_atm: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("street_atm", on_complete, on_cancel)
	var persisted_strikes: int = 0
	if target_atm != null and is_instance_valid(target_atm) and "skim_fail_strikes" in target_atm:
		persisted_strikes = int(target_atm.get("skim_fail_strikes"))
	street_atm_ui.call("open_session", target_atm, peer_id, persisted_strikes)
	return street_atm_ui


func open_atm_skimmer_minigame(
	target_atm: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_street_atm_minigame(target_atm, peer_id, on_complete, on_cancel)


func start_street_atm_minigame(
	target_atm: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_street_atm_minigame(target_atm, peer_id, on_complete, on_cancel)


func open_smart_alarm_wire_minigame(
	target_box: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	_activate_modal("smart_alarm_wire", on_complete, on_cancel)
	smart_alarm_wire_ui.call("open_session", target_box, peer_id)
	return smart_alarm_wire_ui


func open_wire_cut_minigame(
	target_box: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_smart_alarm_wire_minigame(target_box, peer_id, on_complete, on_cancel)


func open_smart_alarm_minigame(
	target_box: Object = null,
	peer_id: int = 1,
	on_complete: Callable = Callable(),
	on_cancel: Callable = Callable()
) -> Control:
	return open_smart_alarm_wire_minigame(target_box, peer_id, on_complete, on_cancel)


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


func _find_peer_player(peer_id: int) -> Node:
	if get_tree() == null:
		return null
	for n: Node in get_tree().get_nodes_in_group("players"):
		if n != null and is_instance_valid(n) and "peer_id" in n and int(n.get("peer_id")) == peer_id:
			return n
	return null


func _on_pickpocket_completed(target_npc: Object, peer_id: int) -> void:
	if active_minigame_id != "pickpocket":
		return
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	_finish_or_schedule_result_hold(true)
	if cb.is_valid():
		_invoke_callback_safe(cb, peer_id, target_npc)
		return
	var ply: Node = _find_peer_player(peer_id)
	if ply != null:
		if ply.has_method("complete_pickpocket_on_target"):
			ply.call("complete_pickpocket_on_target", target_npc)
			return
		elif ply.has_method("complete_pickpocket_from_minigame"):
			ply.call("complete_pickpocket_from_minigame", peer_id)
			return
	if target_npc != null and is_instance_valid(target_npc):
		if target_npc.has_method("complete_pickpocket_from_minigame"):
			target_npc.call("complete_pickpocket_from_minigame", peer_id)
		elif target_npc.has_method("complete_pickpocket"):
			target_npc.call("complete_pickpocket", peer_id)


func _on_pickpocket_failed(target_npc: Object, peer_id: int) -> void:
	if active_minigame_id != "pickpocket":
		return
	var cb: Callable = _pending_on_cancel
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	var fail_reason: String = "missed_sweet_spot"
	if pickpocket_ui != null and "last_failure_reason_code" in pickpocket_ui:
		var raw_r: String = str(pickpocket_ui.get("last_failure_reason_code")).strip_edges()
		if not raw_r.is_empty():
			fail_reason = raw_r
	_finish_or_schedule_result_hold(false)
	if cb.is_valid():
		_invoke_callback_safe(cb, peer_id, target_npc)
		return
	var ply: Node = _find_peer_player(peer_id)
	if ply != null:
		if ply.has_method("fail_pickpocket_on_target"):
			var argc_fail: int = _get_method_arg_count_for_obj(ply, "fail_pickpocket_on_target")
			if argc_fail >= 2:
				ply.call("fail_pickpocket_on_target", target_npc, fail_reason)
			else:
				ply.call("fail_pickpocket_on_target", target_npc)
			return
		elif ply.has_method("fail_pickpocket_from_minigame"):
			ply.call("fail_pickpocket_from_minigame", peer_id)
			return
	if target_npc != null and is_instance_valid(target_npc):
		if target_npc.has_method("fail_pickpocket_from_minigame"):
			target_npc.call("fail_pickpocket_from_minigame", peer_id)
		elif target_npc.has_method("on_pickpocket_failed"):
			target_npc.call("on_pickpocket_failed", peer_id)


func _on_street_atm_completed(target_atm: Object, peer_id: int) -> void:
	if active_minigame_id != "street_atm":
		return
	var cb: Callable = _pending_on_complete
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	_finish_or_schedule_result_hold(true)
	if cb.is_valid():
		_invoke_callback_safe(cb, peer_id, target_atm)
		return
	if target_atm != null and is_instance_valid(target_atm):
		if target_atm.has_method("complete_atm_skim_from_minigame"):
			target_atm.call("complete_atm_skim_from_minigame", peer_id)
		elif target_atm.has_method("complete_atm_skim"):
			target_atm.call("complete_atm_skim", peer_id)


func _on_street_atm_failed(target_atm: Object, peer_id: int) -> void:
	if active_minigame_id != "street_atm":
		return
	var cb: Callable = _pending_on_cancel
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	_finish_or_schedule_result_hold(false)
	if cb.is_valid():
		_invoke_callback_safe(cb, peer_id, target_atm)
		return
	if target_atm != null and is_instance_valid(target_atm):
		if target_atm.has_method("fail_atm_skim_from_minigame"):
			target_atm.call("fail_atm_skim_from_minigame", peer_id)
		elif target_atm.has_method("on_atm_skim_failed"):
			target_atm.call("on_atm_skim_failed", peer_id)


func _on_smart_alarm_wire_cut(target_box: Object, wire_idx: int, is_correct: bool, peer_id: int) -> void:
	if active_minigame_id != "smart_alarm_wire":
		return
	var cb_ok: Callable = _pending_on_complete
	var cb_fail: Callable = _pending_on_cancel
	_pending_on_complete = Callable()
	_pending_on_cancel = Callable()
	_finish_or_schedule_result_hold(is_correct)
	if target_box != null and is_instance_valid(target_box):
		if target_box.has_method("cut_alarm_wire"):
			target_box.call("cut_alarm_wire", wire_idx, peer_id)
		elif target_box.has_method("complete_wire_cut_from_minigame"):
			target_box.call("complete_wire_cut_from_minigame", wire_idx, peer_id)
	var chosen_cb: Callable = cb_ok if is_correct else cb_fail
	if chosen_cb.is_valid():
		var argc: int = chosen_cb.get_argument_count()
		if argc >= 2:
			chosen_cb.call(wire_idx, is_correct)
		elif argc == 1:
			chosen_cb.call(wire_idx)
		else:
			chosen_cb.call()
