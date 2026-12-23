class_name GameHUD
extends CanvasLayer

## Sleek Minimalist "Indie Premium" HUD (Wave 3 Overhaul):
## - Zero emoji clutter & zero verbose debug status text
## - 4-tick Crosshair Hitmarker (`show_hitmarker`), Directional Damage Arc (`on_local_player_damaged`),
##   and continuous pulsing red peripheral vignette when `hp <= 35.0`
## - Hidden 0-Star Wanted box; pulsing red/blue siren badge at 1..3 Stars
## - Auto-fading Co-op Chat (invisible when idle, fades messages cleanly after 6s, input only on `[Enter]`)
## - Tactile light-loot prompt (`[G] Ném / Thả  |  [B] Cất vào túi`) and heavy-carry readout

const ARMOR_DR_TABLE: Array[int] = [0, 15, 30, 45]
const CHAT_IDLE_FADE_SECONDS: float = 6.0
const DroneOverwatchHudScript: GDScript = preload("res://ui/hud/drone_overwatch_hud.gd")


class _BlackBayVectorBadge extends Control:
	var multiplier: float = 1.0
	var is_prompt_badge: bool = false

	func _init(for_prompt: bool = false) -> void:
		is_prompt_badge = for_prompt
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		if is_prompt_badge:
			custom_minimum_size = Vector2(18.0, 14.0)
			size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			size_flags_vertical = Control.SIZE_SHRINK_CENTER
		else:
			set_anchors_preset(Control.PRESET_FULL_RECT)

	func set_multiplier(mult: float) -> void:
		var active_now: bool = mult > 1.01
		if visible != active_now or absf(multiplier - mult) > 0.005:
			multiplier = mult
			visible = active_now
			queue_redraw()

	func _draw() -> void:
		if multiplier <= 1.01:
			return
		var env_w: float = 15.0 if is_prompt_badge else 12.0
		var env_h: float = 10.0 if is_prompt_badge else 8.0
		var pos: Vector2 = (
			Vector2(maxf((size.x - env_w) * 0.5, 1.0), maxf((size.y - env_h) * 0.5, 1.0))
			if is_prompt_badge
			else Vector2(maxf(size.x - env_w - 3.0, 2.0), 3.0)
		)
		var r: Rect2 = Rect2(pos, Vector2(env_w, env_h))
		draw_rect(r, Color(0.03, 0.24, 0.16, 0.96), true)
		draw_rect(r, Color(0.20, 0.98, 0.64, 0.98), false, 1.3)
		var tl: Vector2 = pos + Vector2(1.0, 1.2)
		var tr: Vector2 = pos + Vector2(env_w - 1.0, 1.2)
		var apex: Vector2 = pos + Vector2(env_w * 0.5, env_h * 0.58)
		draw_line(tl, apex, Color(0.44, 1.0, 0.80, 0.98), 1.2, true)
		draw_line(tr, apex, Color(0.44, 1.0, 0.80, 0.98), 1.2, true)

@onready var root_control: Control = $RootControl
@onready var damage_flash_root: Control = $DamageFlashOverlay
@onready var combat_fx_drawer: Control = $RootControl/DirectionalHitIndicator
@onready var minigame_manager: Control = $MinigameManager
@onready var night_summary_modal: Control = $NightSummaryModal
@onready var pause_menu: CanvasLayer = $PauseMenu as CanvasLayer

@onready var wanted_card: PanelContainer = $RootControl/TopCenterAnchor/WantedCard
@onready var stars_label: Label = $RootControl/TopCenterAnchor/WantedCard/VBox/StarsLabel
@onready var wanted_sub_label: Label = $RootControl/TopCenterAnchor/WantedCard/VBox/WantedSubLabel
@onready var wanted_cooldown_bar: ProgressBar = $RootControl/TopCenterAnchor/WantedCard/VBox/WantedCooldownBar

@onready var suspicion_card: PanelContainer = $RootControl/SuspicionCard
@onready var suspicion_label: Label = $RootControl/SuspicionCard/VBox/SuspicionLabel
@onready var suspicion_bar: ProgressBar = $RootControl/SuspicionCard/VBox/SuspicionBar
@onready var gas_warn_card: PanelContainer = $RootControl/GasWarnBanner
@onready var gas_warn_label: Label = $RootControl/GasWarnBanner/GasWarnLabel

@onready var economy_card: PanelContainer = $RootControl/TopRightCard
@onready var clock_label: Label = $RootControl/TopRightCard/VBox/ClockRow/ClockLabel
@onready var day_mode_label: Label = $RootControl/TopRightCard/VBox/ClockRow/DayModeLabel
@onready var quota_label: Label = $RootControl/TopRightCard/VBox/QuotaLabel
@onready var quota_bar: ProgressBar = $RootControl/TopRightCard/VBox/QuotaBar
@onready var wallet_cut_label: Label = $RootControl/TopRightCard/VBox/WalletCutLabel
@onready var daily_perk_chip: PanelContainer = $RootControl/TopRightCard/VBox/DailyPerkChip
@onready var daily_perk_label: Label = $RootControl/TopRightCard/VBox/DailyPerkChip/DailyPerkLabel

@onready var status_card: PanelContainer = $RootControl/BottomLeftCard
@onready var stance_label: Label = $RootControl/BottomLeftCard/VBox/StanceLabel
@onready var ammo_label: Label = $RootControl/BottomLeftCard/VBox/AmmoLabel
@onready var condition_label: Label = $RootControl/BottomLeftCard/VBox/ConditionLabel
@onready var duffle_label: Label = $RootControl/BottomLeftCard/VBox/DuffleLabel
@onready var hp_label: Label = $RootControl/BottomLeftCard/VBox/HpRow/HpLabel
@onready var hp_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/HpRow/HpBar
@onready var armor_label: Label = $RootControl/BottomLeftCard/VBox/ArmorRow/ArmorLabel
@onready var armor_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/ArmorRow/ArmorBar
@onready var stamina_label: Label = $RootControl/BottomLeftCard/VBox/StaminaRow/StaminaLabel
@onready var stamina_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/StaminaRow/StaminaBar
@onready var mic_label: Label = $RootControl/BottomLeftCard/VBox/MicRow/MicLabel
@onready var mic_bar: ProgressBar = $RootControl/BottomLeftCard/VBox/MicRow/MicBar

@onready var mic_warn_card: PanelContainer = $RootControl/MicWarnBanner
@onready var mic_warn_label: Label = $RootControl/MicWarnBanner/MicWarnLabel

@onready var hotbar_card: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard
@onready var hotbar_slots_row: HBoxContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/HotbarSlotsRow
@onready var util_lockpick_panel: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilLockpick
@onready var util_lockpick_label: Label = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilLockpick/Label
@onready var util_ziptie_panel: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilZiptie
@onready var util_ziptie_label: Label = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilZiptie/Label
@onready var util_glass_panel: PanelContainer = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilGlassCutter
@onready var util_glass_label: Label = $RootControl/BottomCenterAnchor/HotbarBarCard/HBox/UtilityRow/UtilGlassCutter/Label

@onready var prompt_card: PanelContainer = $RootControl/CenterOverlay/PromptCard
@onready var prompt_label: Label = $RootControl/CenterOverlay/PromptCard/VBox/PromptMainLabel
@onready var sub_hints_label: Label = $RootControl/CenterOverlay/PromptCard/VBox/PromptHintsLabel
@onready var toast_card: PanelContainer = $RootControl/CenterOverlay/ToastCard
@onready var toast_label: Label = $RootControl/CenterOverlay/ToastCard/ToastLabel
@onready var carry_obscure_rect: ColorRect = $RootControl/CarryObscureBanner

@onready var chat_card: PanelContainer = $RootControl/BottomRightChatCard
@onready var chat_title: Label = $RootControl/BottomRightChatCard/VBox/ChatTitle
@onready var chat_log: RichTextLabel = $RootControl/BottomRightChatCard/VBox/ChatLog
@onready var chat_input_row: HBoxContainer = $RootControl/BottomRightChatCard/VBox/ChatInputRow
@onready var chat_input: LineEdit = $RootControl/BottomRightChatCard/VBox/ChatInputRow/ChatInput
@onready var btn_send_chat: Button = $RootControl/BottomRightChatCard/VBox/ChatInputRow/BtnSendChat
@onready var fps_overlay_card: PanelContainer = (
	get_node_or_null("FpsOverlayLayer/FpsOverlayCard")
	if get_node_or_null("FpsOverlayLayer/FpsOverlayCard") != null
	else get_node_or_null("RootControl/FpsOverlayCard")
) as PanelContainer
@onready var fps_label: Label = (
	get_node_or_null("FpsOverlayLayer/FpsOverlayCard/FpsLabel")
	if get_node_or_null("FpsOverlayLayer/FpsOverlayCard/FpsLabel") != null
	else get_node_or_null("RootControl/FpsOverlayCard/FpsLabel")
) as Label

static var _cached_method_arity: Dictionary = {}

var _slot_panels: Array[PanelContainer] = []
var _slot_labels: Array[Label] = []
var _slot_bb_badges: Array[Control] = []
var _slot_selected_cache: Array[int] = []
var _built_slot_count: int = 0
var drone_overwatch_hud: Control = null
var _drone_state_override: Dictionary = {}
var _prompt_bb_badge: Control = null
var _external_prompt_override: String = ""
var _external_prompt_timer: float = 0.0
var _toast_timer: float = 0.0
var _chat_open: bool = false
var _chat_visual_open_state: int = -1
var _chat_empty_style: StyleBoxEmpty = null
var _chat_fade_timer: float = 0.0
var is_pause_menu_open: bool = false
var _flash_accum: float = 0.0
var _damage_flash_alpha: float = 0.0
var _last_tracked_hp: float = -1.0
var _bound_player_ref: Node = null
var _player_lookup_accum: float = 0.50
var _hideout_lookup_accum: float = 0.60
var _cached_in_hideout: bool = false
var _suspicion_scan_accum: float = 0.20
var _suspicion_style_bucket: int = -1
var _mic_bar_style_mode: int = -1
var _glass_cutter_style_state: int = -1
var _daily_perk_cached_sig: String = "__init__"
var _fps_refresh_accum: float = 0.30
var _smoothed_frame_ms: float = 16.67
var _show_fps_overlay_cached: bool = false
var _settings_bound: bool = false
var _key_tag_cache: Dictionary = {}
var _last_dir_hit_msec: int = -1000
var _cached_evading: bool = false
var _cached_evade_rem: float = 0.0
var _cached_evade_tot: float = 0.0
var _prompt_style_mode: int = -1


func _ready() -> void:
	add_to_group("hud")
	_apply_styles()
	_rebuild_hotbar_slots(5)
	wanted_card.visible = false
	suspicion_card.visible = false
	gas_warn_card.visible = false
	condition_label.visible = false
	if duffle_label != null:
		duffle_label.visible = false
	if daily_perk_chip != null:
		daily_perk_chip.visible = false
	toast_card.visible = false
	mic_warn_card.visible = false
	carry_obscure_rect.visible = false
	damage_flash_root.visible = false
	if fps_overlay_card != null:
		fps_overlay_card.visible = false
	if root_control != null and drone_overwatch_hud == null:
		drone_overwatch_hud = DroneOverwatchHudScript.new()
		drone_overwatch_hud.name = "DroneOverwatchHUD"
		root_control.add_child(drone_overwatch_hud)
		root_control.move_child(drone_overwatch_hud, 0)
	if prompt_card != null and prompt_label != null and _prompt_bb_badge == null:
		var prompt_vbox: Node = prompt_label.get_parent()
		var prompt_row: HBoxContainer = HBoxContainer.new()
		prompt_row.name = "PromptMainRow"
		prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
		prompt_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		prompt_row.add_theme_constant_override("separation", 6)
		prompt_vbox.add_child(prompt_row)
		prompt_vbox.move_child(prompt_row, 0)
		_prompt_bb_badge = _BlackBayVectorBadge.new(true)
		_prompt_bb_badge.name = "PromptBlackBayBadge"
		prompt_row.add_child(_prompt_bb_badge)
		prompt_vbox.remove_child(prompt_label)
		prompt_row.add_child(prompt_label)
	_apply_chat_visual_state()

	chat_input.text_submitted.connect(_on_chat_submitted)
	btn_send_chat.pressed.connect(func() -> void: _on_chat_submitted(chat_input.text))
	if pause_menu != null and pause_menu.has_signal("pause_toggled"):
		pause_menu.connect("pause_toggled", func(opened: bool) -> void: is_pause_menu_open = opened)
	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null and nm.has_signal("chat_message_received"):
		nm.connect("chat_message_received", _on_network_chat_received)
	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	if vrb != null and vrb.has_signal("mic_mute_changed"):
		vrb.connect("mic_mute_changed", _on_mic_mute_changed)
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs != null and gs.has_signal("wanted_evasion_updated"):
		gs.connect("wanted_evasion_updated", _on_wanted_evasion_updated)
	_try_bind_settings_manager()
	_refresh_hideout_flag()


func _apply_styles() -> void:
	var sleek_bg: Color = Color(0.05, 0.08, 0.13, 0.82)
	var sleek_border: Color = Color(0.88, 0.93, 1.0, 0.84)
	UIThemeBuilder.style_panel(wanted_card, Color(0.08, 0.05, 0.09, 0.88), UIThemeBuilder.ACCENT_RED, 2, 7, 6)
	UIThemeBuilder.style_panel(suspicion_card, Color(0.06, 0.07, 0.11, 0.86), UIThemeBuilder.ACCENT_GOLD, 1, 7, 5)
	UIThemeBuilder.style_panel(gas_warn_card, Color(0.04, 0.14, 0.19, 0.90), UIThemeBuilder.ACCENT_CYAN, 2, 7, 5)
	UIThemeBuilder.style_panel(economy_card, sleek_bg, sleek_border, 1, 7, 7)
	if daily_perk_chip != null:
		UIThemeBuilder.style_panel(daily_perk_chip, Color(0.12, 0.16, 0.10, 0.92), UIThemeBuilder.ACCENT_GOLD, 1, 5, 4)
	UIThemeBuilder.style_panel(status_card, sleek_bg, sleek_border, 1, 7, 7)
	UIThemeBuilder.style_panel(hotbar_card, sleek_bg, sleek_border, 1, 7, 6)
	UIThemeBuilder.style_panel(mic_warn_card, Color(0.24, 0.05, 0.06, 0.92), UIThemeBuilder.ACCENT_RED, 2, 6, 5)
	UIThemeBuilder.style_panel(prompt_card, Color(0.04, 0.07, 0.12, 0.86), sleek_border, 1, 7, 6)
	UIThemeBuilder.style_panel(toast_card, Color(0.08, 0.09, 0.14, 0.90), UIThemeBuilder.ACCENT_GOLD, 1, 7, 7)
	if fps_overlay_card != null:
		UIThemeBuilder.style_panel(fps_overlay_card, Color(0.04, 0.07, 0.11, 0.84), Color(0.36, 0.88, 0.68, 0.80), 1, 6, 4)

	UIThemeBuilder.style_panel(util_lockpick_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.ACCENT_GOLD, 1, 5, 4)
	UIThemeBuilder.style_panel(util_ziptie_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.ACCENT_CYAN, 1, 5, 4)
	UIThemeBuilder.style_panel(util_glass_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 5, 4)

	UIThemeBuilder.style_progress_bar(quota_bar, UIThemeBuilder.ACCENT_GOLD)
	UIThemeBuilder.style_progress_bar(wanted_cooldown_bar, UIThemeBuilder.ACCENT_CYAN)
	UIThemeBuilder.style_progress_bar(suspicion_bar, UIThemeBuilder.ACCENT_GOLD)
	UIThemeBuilder.style_progress_bar(hp_bar, UIThemeBuilder.ACCENT_RED)
	UIThemeBuilder.style_progress_bar(armor_bar, UIThemeBuilder.ACCENT_CYAN)
	UIThemeBuilder.style_progress_bar(stamina_bar, UIThemeBuilder.ACCENT_GREEN)
	UIThemeBuilder.style_progress_bar(mic_bar, UIThemeBuilder.ACCENT_GREEN)

	UIThemeBuilder.style_line_edit(chat_input, 12)
	UIThemeBuilder.style_button(btn_send_chat, UIThemeBuilder.BORDER_WHITE, UIThemeBuilder.BG_HEADER, 12)


func _unhandled_input(event: InputEvent) -> void:
	if InputMap.has_action("pause_menu") and event.is_action_pressed("pause_menu"):
		_handle_escape_or_pause()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			var kc: Key = key_ev.keycode if key_ev.keycode != KEY_NONE else key_ev.physical_keycode
			if kc == KEY_ESCAPE:
				_handle_escape_or_pause()
				get_viewport().set_input_as_handled()
				return
			if kc == KEY_ENTER or kc == KEY_KP_ENTER:
				if not _chat_open and not _is_any_blocking_modal_active():
					_set_chat_focus(true)
					get_viewport().set_input_as_handled()
					return


func _is_any_blocking_modal_active() -> bool:
	var mg_open: bool = minigame_manager != null and minigame_manager.has_method("is_minigame_active") and bool(minigame_manager.call("is_minigame_active"))
	var sum_open: bool = night_summary_modal != null and "is_open" in night_summary_modal and bool(night_summary_modal.get("is_open"))
	return _is_terminal_open() or is_pause_open() or _is_settings_open() or mg_open or sum_open or is_drone_overwatch_active()


func _handle_escape_or_pause() -> void:
	if pause_menu != null and pause_menu.has_method("is_settings_open") and bool(pause_menu.call("is_settings_open")):
		if pause_menu.has_method("is_settings_capturing_keybind") and bool(pause_menu.call("is_settings_capturing_keybind")):
			pause_menu.call("cancel_settings_keybind_capture")
			return
		pause_menu.call("close_settings_menu")
		return
	var standalone_settings: Node = _find_open_standalone_settings_ui()
	if standalone_settings != null:
		var is_rebind_now: bool = (
			(standalone_settings.has_method("is_rebinding") and bool(standalone_settings.call("is_rebinding")))
			or ("rebinding_action" in standalone_settings and not str(standalone_settings.get("rebinding_action")).is_empty())
			or ("_rebinding_action" in standalone_settings and not str(standalone_settings.get("_rebinding_action")).is_empty())
			or ("is_rebinding" in standalone_settings and bool(standalone_settings.get("is_rebinding")))
		)
		if standalone_settings.has_method("cancel_rebind") and is_rebind_now:
			standalone_settings.call("cancel_rebind")
			return
		if standalone_settings.has_method("close_settings"):
			standalone_settings.call("close_settings")
		elif standalone_settings.has_method("close"):
			standalone_settings.call("close")
		else:
			if "is_open" in standalone_settings:
				standalone_settings.set("is_open", false)
			if standalone_settings is CanvasItem:
				(standalone_settings as CanvasItem).visible = false
		return
	if minigame_manager != null and minigame_manager.has_method("is_minigame_active") and bool(minigame_manager.call("is_minigame_active")):
		minigame_manager.call("cancel_active_minigame")
		return
	if night_summary_modal != null and "is_open" in night_summary_modal and bool(night_summary_modal.get("is_open")):
		night_summary_modal.call("close_summary")
		return
	if _chat_open:
		_set_chat_focus(false)
		return
	var term: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term != null and "is_open" in term and bool(term.get("is_open")):
		if term.has_method("close_terminal"):
			term.call("close_terminal")
		return
	if is_drone_overwatch_active():
		_request_exit_active_drone()
		return
	toggle_pause_menu()


func _find_open_standalone_settings_ui() -> Node:
	if get_tree() == null:
		return null
	for s_node: Node in get_tree().get_nodes_in_group("settings_ui"):
		if s_node == null or not is_instance_valid(s_node):
			continue
		if "is_open" in s_node and bool(s_node.get("is_open")):
			return s_node
		if s_node is CanvasLayer:
			var cl: CanvasLayer = s_node as CanvasLayer
			if cl.visible:
				var rc: Node = cl.get_node_or_null("RootControl")
				if rc is CanvasItem:
					if (rc as CanvasItem).visible:
						return s_node
				else:
					return s_node
		elif s_node is CanvasItem and (s_node as CanvasItem).visible:
			return s_node
	return null


func _is_settings_open() -> bool:
	if pause_menu != null and pause_menu.has_method("is_settings_open") and bool(pause_menu.call("is_settings_open")):
		return true
	return _find_open_standalone_settings_ui() != null


func toggle_pause_menu() -> void:
	if pause_menu != null and pause_menu.has_method("toggle_pause_menu"):
		pause_menu.call("toggle_pause_menu")
		is_pause_menu_open = is_pause_open()


func open_pause_menu() -> void:
	if pause_menu != null and pause_menu.has_method("open_pause_menu"):
		pause_menu.call("open_pause_menu")
		is_pause_menu_open = true


func close_pause_menu() -> void:
	if pause_menu != null and pause_menu.has_method("close_pause_menu"):
		pause_menu.call("close_pause_menu")
		is_pause_menu_open = false


func is_pause_open() -> bool:
	return pause_menu != null and "is_open" in pause_menu and bool(pause_menu.get("is_open"))


func _on_mic_mute_changed(muted_now: bool) -> void:
	AutoloadBridge.play_ui_click(get_tree())
	var m_tag: String = _get_action_key_tag("toggle_mic_mute", "M")
	show_toast(("Đã TẮT Microphone [%s]" % m_tag) if muted_now else ("Đã BẬT Microphone [%s]" % m_tag), muted_now)


func _is_terminal_open() -> bool:
	var term: Node = get_tree().get_first_node_in_group("hideout_terminals_ui")
	if term != null and "is_open" in term:
		return bool(term.get("is_open"))
	return false


func _set_chat_focus(open_chat: bool) -> void:
	_chat_open = open_chat
	if open_chat:
		_chat_fade_timer = CHAT_IDLE_FADE_SECONDS
		_apply_chat_visual_state()
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		chat_input.grab_focus()
	else:
		chat_input.release_focus()
		_apply_chat_visual_state()
		var mg_open: bool = minigame_manager != null and minigame_manager.has_method("is_minigame_active") and bool(minigame_manager.call("is_minigame_active"))
		var sum_open: bool = night_summary_modal != null and "is_open" in night_summary_modal and bool(night_summary_modal.get("is_open"))
		if not _is_terminal_open() and not is_pause_open() and not _is_settings_open() and not mg_open and not sum_open:
			if DisplayServer.get_name() != "headless":
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _apply_chat_visual_state() -> void:
	if chat_card == null:
		return
	var want_state: int = 1 if _chat_open else 0
	if want_state != _chat_visual_open_state:
		_chat_visual_open_state = want_state
		if _chat_open:
			UIThemeBuilder.style_panel(chat_card, Color(0.04, 0.06, 0.10, 0.86), UIThemeBuilder.BORDER_MUTED, 1, 6, 6)
			chat_card.mouse_filter = Control.MOUSE_FILTER_STOP
			chat_title.visible = true
			chat_input_row.visible = true
		else:
			if _chat_empty_style == null:
				_chat_empty_style = StyleBoxEmpty.new()
			chat_card.add_theme_stylebox_override("panel", _chat_empty_style)
			chat_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chat_title.visible = false
			chat_input_row.visible = false

	if _chat_open:
		chat_card.modulate.a = 1.0
	else:
		if _chat_fade_timer <= 0.0:
			chat_card.modulate.a = 0.0
		elif _chat_fade_timer < 1.25:
			chat_card.modulate.a = clampf(_chat_fade_timer / 1.25, 0.0, 1.0)
		else:
			chat_card.modulate.a = 1.0


static func _set_label_if_changed(lbl: Label, new_text: String) -> void:
	if lbl != null and lbl.text != new_text:
		lbl.text = new_text


static func _get_cached_method_arg_count(obj: Object, method_name: String) -> int:
	if obj == null:
		return -1
	var scr: Variant = obj.get_script()
	var key_id: int = (scr as Resource).get_instance_id() if scr is Resource else obj.get_instance_id()
	var cache_key: String = "%d:%s" % [key_id, method_name]
	if _cached_method_arity.has(cache_key):
		return int(_cached_method_arity[cache_key])
	var found_argc: int = -1
	for md: Dictionary in obj.get_method_list():
		if str(md.get("name", "")) == method_name:
			found_argc = (md.get("args", []) as Array).size()
			break
	_cached_method_arity[cache_key] = found_argc
	return found_argc


func _try_bind_settings_manager() -> void:
	if _settings_bound or get_tree() == null:
		return
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm == null:
		return
	_settings_bound = true
	_refresh_settings_flags_from_manager(sm)
	if sm.has_signal("settings_changed"):
		var cb: Callable = Callable(self, "_on_settings_changed")
		if not sm.is_connected("settings_changed", cb):
			sm.connect("settings_changed", cb)


func _on_settings_changed(section: String, _key: String, _val: Variant) -> void:
	if section == "controls" or section == "keybinds" or section == "all":
		_key_tag_cache.clear()
		if is_drone_overwatch_active() and not _drone_state_override.is_empty():
			set_drone_overwatch_state(_drone_state_override)
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	_refresh_settings_flags_from_manager(sm)


func _refresh_settings_flags_from_manager(sm: Node) -> void:
	var show_fps: bool = false
	if sm != null:
		if "show_fps_overlay" in sm:
			show_fps = bool(sm.get("show_fps_overlay"))
		elif sm.has_method("get_setting"):
			show_fps = bool(sm.call("get_setting", "graphics", "show_fps_overlay"))
		elif sm.has_method("is_fps_overlay_enabled"):
			show_fps = bool(sm.call("is_fps_overlay_enabled"))
	_show_fps_overlay_cached = show_fps
	if fps_overlay_card != null:
		fps_overlay_card.visible = show_fps
		if show_fps:
			_fps_refresh_accum = 1.0


func _get_action_key_tag(action_name: String, fallback_key: String) -> String:
	if _key_tag_cache.has(action_name):
		return str(_key_tag_cache[action_name])
	var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
	if sm != null and sm.has_method("get_action_key_label"):
		var lbl_s: String = str(sm.call("get_action_key_label", action_name)).strip_edges()
		if not lbl_s.is_empty() and lbl_s != "?":
			lbl_s = lbl_s.trim_prefix("[").trim_suffix("]")
			_key_tag_cache[action_name] = lbl_s
			return lbl_s
	if InputMap.has_action(action_name):
		for ev: InputEvent in InputMap.action_get_events(action_name):
			if ev is InputEventKey:
				var kev: InputEventKey = ev as InputEventKey
				var kc: Key = kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode
				if kc != KEY_NONE:
					var ks: String = OS.get_keycode_string(kc).strip_edges().to_upper()
					if not ks.is_empty():
						_key_tag_cache[action_name] = ks
						return ks
	_key_tag_cache[action_name] = fallback_key
	return fallback_key


func _get_movement_keys_tag() -> String:
	var kw: String = _get_action_key_tag("move_forward", "W")
	var ka: String = _get_action_key_tag("move_left", "A")
	var ks: String = _get_action_key_tag("move_back", "S")
	var kd: String = _get_action_key_tag("move_right", "D")
	if kw == "W" and ka == "A" and ks == "S" and kd == "D":
		return "WASD"
	return "%s/%s/%s/%s" % [kw, ka, ks, kd]


func _refresh_hideout_flag() -> void:
	_cached_in_hideout = (get_tree() != null and get_tree().get_first_node_in_group("hideout_map") != null)


func is_fps_overlay_visible() -> bool:
	return fps_overlay_card != null and fps_overlay_card.is_visible_in_tree()


func get_fps_overlay_text() -> String:
	return fps_label.text if fps_label != null else ""


func _update_fps_overlay(delta: float) -> void:
	if not _settings_bound:
		_try_bind_settings_manager()
	else:
		var sm: Node = AutoloadBridge.get_autoload(get_tree(), "SettingsManager")
		if sm != null and "show_fps_overlay" in sm:
			var want_fps: bool = bool(sm.get("show_fps_overlay"))
			if want_fps != _show_fps_overlay_cached:
				_show_fps_overlay_cached = want_fps
				if fps_overlay_card != null:
					fps_overlay_card.visible = want_fps
					if want_fps:
						_fps_refresh_accum = 1.0

	if delta > 0.0001 and delta < 0.5:
		_smoothed_frame_ms = lerpf(_smoothed_frame_ms, delta * 1000.0, 0.16)

	if fps_overlay_card == null or fps_label == null or not _show_fps_overlay_cached:
		return
	fps_overlay_card.visible = true
	_fps_refresh_accum += delta
	if _fps_refresh_accum < 0.25:
		return
	_fps_refresh_accum = 0.0
	var fps_val: int = int(Engine.get_frames_per_second())
	if fps_val <= 0 and _smoothed_frame_ms > 0.05:
		fps_val = maxi(roundi(1000.0 / _smoothed_frame_ms), 1)
	_set_label_if_changed(fps_label, "FPS: %d  |  %.1f ms" % [fps_val, _smoothed_frame_ms])
	var col: Color = UIThemeBuilder.ACCENT_GREEN if fps_val >= 55 else (UIThemeBuilder.ACCENT_GOLD if fps_val >= 30 else UIThemeBuilder.ACCENT_RED)
	fps_label.add_theme_color_override("font_color", col)


func _process(delta: float) -> void:
	_flash_accum += delta
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_card.visible = false
	if _external_prompt_timer > 0.0:
		_external_prompt_timer -= delta
		if _external_prompt_timer <= 0.0:
			_external_prompt_override = ""

	if not _chat_open and _chat_fade_timer > 0.0:
		_chat_fade_timer = maxf(0.0, _chat_fade_timer - delta)
	_apply_chat_visual_state()

	_hideout_lookup_accum += delta
	if _hideout_lookup_accum >= 0.50:
		_hideout_lookup_accum = 0.0
		_refresh_hideout_flag()

	is_pause_menu_open = is_pause_open()
	var mg_blocking: bool = minigame_manager != null and minigame_manager.has_method("is_minigame_active") and bool(minigame_manager.call("is_minigame_active"))
	var sum_blocking: bool = night_summary_modal != null and "is_open" in night_summary_modal and bool(night_summary_modal.get("is_open"))
	var modal_blocking: bool = _is_terminal_open() or is_pause_menu_open or _is_settings_open() or mg_blocking or sum_blocking
	if modal_blocking and _chat_open:
		_set_chat_focus(false)
	root_control.visible = not modal_blocking

	_update_fps_overlay(delta)

	var peer_id: int = AutoloadBridge.get_local_peer_id(get_tree())
	_player_lookup_accum += delta
	var local_player: Node = _bound_player_ref
	if local_player == null or not is_instance_valid(local_player) or not local_player.is_inside_tree() or _player_lookup_accum >= 0.25:
		_player_lookup_accum = 0.0
		local_player = _find_local_player(peer_id)
		_bind_local_player_signals(local_player)

	_update_wanted_stars(delta)
	_update_clock_and_economy(peer_id)
	_update_player_vitals_and_mic(delta, peer_id, local_player)
	_update_hotbar_and_utilities(peer_id, local_player)
	_update_drone_overwatch(local_player)
	_update_contextual_prompts(local_player)
	_update_combat_reticle(local_player)


func is_drone_overwatch_active() -> bool:
	return drone_overwatch_hud != null and "is_drone_active" in drone_overwatch_hud and bool(drone_overwatch_hud.get("is_drone_active"))


func _get_economy_card_bottom_y() -> float:
	if economy_card != null:
		return maxf(122.0, economy_card.position.y + economy_card.size.y)
	return 122.0


func _apply_drone_state_to_hud(d_state: Dictionary) -> void:
	if drone_overwatch_hud == null or not drone_overwatch_hud.has_method("apply_drone_state"):
		return
	drone_overwatch_hud.call(
		"apply_drone_state",
		d_state,
		_get_movement_keys_tag(),
		_get_action_key_tag("reload", "R"),
		_get_action_key_tag("jump", "SPACE"),
		_get_action_key_tag("crouch", "CTRL"),
		_get_action_key_tag("interact", "E"),
		_get_economy_card_bottom_y()
	)
	_sync_on_foot_hud_for_drone_mode()


func _sync_on_foot_hud_for_drone_mode() -> void:
	var drone_active: bool = is_drone_overwatch_active()
	if status_card != null:
		status_card.visible = not drone_active
	if hotbar_card != null:
		hotbar_card.visible = not drone_active
	if drone_active:
		if prompt_card != null:
			prompt_card.visible = false
		if combat_fx_drawer != null and combat_fx_drawer.has_method("set_interactable_focus"):
			combat_fx_drawer.call("set_interactable_focus", false, false)
		if _chat_open:
			_set_chat_focus(false)


func set_drone_overwatch_state(state: Dictionary) -> void:
	_drone_state_override = state.duplicate()
	_apply_drone_state_to_hud(_drone_state_override)


func get_drone_overwatch_snapshot() -> Dictionary:
	if drone_overwatch_hud == null:
		return {"active": false}
	return {
		"active": is_drone_overwatch_active(),
		"battery_ratio": float(drone_overwatch_hud.get("battery_ratio")),
		"signal_ratio": float(drone_overwatch_hud.get("signal_ratio")),
		"distance_m": float(drone_overwatch_hud.get("distance_m")),
		"max_range_m": float(drone_overwatch_hud.get("max_range_m")),
		"chirp_ready": bool(drone_overwatch_hud.get("chirp_ready")),
		"tagged_count": int(drone_overwatch_hud.get("tagged_count")),
		"intel_card_text": str(drone_overwatch_hud.get("intel_card_text")),
		"routine_summary_text": str(drone_overwatch_hud.get("routine_summary_text")) if ("routine_summary_text" in drone_overwatch_hud) else "",
		"spotted_warning": bool(drone_overwatch_hud.get("spotted_warning")),
	}


func _request_exit_active_drone() -> void:
	_drone_state_override.clear()
	if _bound_player_ref != null and is_instance_valid(_bound_player_ref):
		for m_name: String in ["exit_recon_drone", "recall_recon_drone", "stop_piloting_drone", "exit_drone"]:
			if _bound_player_ref.has_method(m_name):
				_bound_player_ref.call(m_name)
				break
	if get_tree() != null:
		for dr: Node in get_tree().get_nodes_in_group("recon_drone"):
			if dr != null and is_instance_valid(dr):
				for dm: String in ["exit_drone_control", "recall_drone", "deactivate_drone"]:
					if dr.has_method(dm):
						dr.call(dm)
						break
	_apply_drone_state_to_hud({"active": false})


func _update_drone_overwatch(local_player: Node) -> void:
	if drone_overwatch_hud == null or not drone_overwatch_hud.has_method("apply_drone_state"):
		return
	if not root_control.visible:
		_apply_drone_state_to_hud({"active": false})
		return

	var d_state: Dictionary = {}
	if not _drone_state_override.is_empty():
		d_state = _drone_state_override
	elif local_player != null and is_instance_valid(local_player):
		if local_player.has_method("get_recon_drone_hud_state"):
			var raw_d: Variant = local_player.call("get_recon_drone_hud_state")
			if raw_d is Dictionary:
				d_state = raw_d as Dictionary
		elif local_player.has_method("get_drone_hud_state"):
			var raw_d2: Variant = local_player.call("get_drone_hud_state")
			if raw_d2 is Dictionary:
				d_state = raw_d2 as Dictionary
		elif "is_piloting_recon_drone" in local_player and bool(local_player.get("is_piloting_recon_drone")):
			d_state = {"active": true}

	if d_state.is_empty() and get_tree() != null:
		for dr: Node in get_tree().get_nodes_in_group("recon_drone"):
			if dr != null and is_instance_valid(dr):
				if dr.has_method("get_hud_state"):
					var ds: Variant = dr.call("get_hud_state")
					if ds is Dictionary and bool((ds as Dictionary).get("active", false)):
						d_state = ds as Dictionary
						break
				elif "is_piloting_local" in dr and bool(dr.get("is_piloting_local")):
					d_state = {"active": true}
					break

	_apply_drone_state_to_hud(d_state if not d_state.is_empty() else {"active": false})


func get_item_blackbay_multiplier(item_id: String) -> float:
	if item_id.is_empty() or get_tree() == null:
		return 1.0
	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if reg != null:
		if reg.has_method("get_weapon") and reg.call("get_weapon", item_id) != null:
			return 1.0
		if reg.has_method("get_item"):
			var idef: Variant = reg.call("get_item", item_id)
			if idef != null and "is_stolen_loot" in idef and not bool(idef.get("is_stolen_loot")):
				return 1.0
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	if gs == null:
		return 1.0
	if gs.has_method("get_blackbay_multiplier_for_item"):
		var mult_v: float = float(gs.call("get_blackbay_multiplier_for_item", item_id))
		if mult_v > 1.01:
			return mult_v
	if gs.has_method("is_blackbay_target_item") and bool(gs.call("is_blackbay_target_item", item_id)):
		return 1.85
	return 1.0


func has_hotbar_blackbay_badge(slot_index: int = -1) -> bool:
	if slot_index >= 0 and slot_index < _slot_bb_badges.size():
		return _slot_bb_badges[slot_index].visible
	for b: Control in _slot_bb_badges:
		if b != null and b.visible:
			return true
	return false


func _update_combat_reticle(local_player: Node) -> void:
	if combat_fx_drawer == null:
		return
	if local_player == null or not is_instance_valid(local_player) or not root_control.visible or is_drone_overwatch_active():
		if combat_fx_drawer.has_method("reset_combat_reticle_state"):
			combat_fx_drawer.call("reset_combat_reticle_state")
		return
	if "state" in local_player and typeof(local_player.get("state")) == TYPE_INT and int(local_player.get("state")) != 0:
		if combat_fx_drawer.has_method("reset_combat_reticle_state"):
			combat_fx_drawer.call("reset_combat_reticle_state")
		return
	if local_player.has_method("get_combat_reticle_state") and combat_fx_drawer.has_method("set_combat_reticle_state"):
		var raw_state: Variant = local_player.call("get_combat_reticle_state")
		if raw_state is Dictionary:
			var ret_dict: Dictionary = (raw_state as Dictionary).duplicate()
			# Defense-in-depth #1 (#415 #5): Never flash 100% Heavy Halo when player stamina < heavy swing cost (18.0)
			var has_stam_prop: bool = ("current_stamina" in local_player) or ("stamina" in local_player)
			if has_stam_prop:
				var cur_stam: float = float(local_player.get("current_stamina")) if ("current_stamina" in local_player) else float(local_player.get("stamina"))
				var heavy_cost: float = 18.0
				if "HEAVY_MELEE_STAMINA_COST" in local_player:
					heavy_cost = float(local_player.get("HEAVY_MELEE_STAMINA_COST"))
				elif "HEAVY_SWING_STAMINA_COST" in local_player:
					heavy_cost = float(local_player.get("HEAVY_SWING_STAMINA_COST"))
				if cur_stam + 0.01 < heavy_cost:
					ret_dict["low_stamina_for_heavy"] = true
					ret_dict["is_heavy_ready"] = false
					ret_dict["heavy_charge_ratio"] = minf(float(ret_dict.get("heavy_charge_ratio", 0.0)), 0.62)

			# Defense-in-depth #2 (#415 #1): Show crimson backstab ambush fangs ONLY on truly unaware targets
			if bool(ret_dict.get("target_is_backstab", false)) and "_cached_reticle_probe" in local_player:
				var probe_v: Variant = local_player.get("_cached_reticle_probe")
				if probe_v is Dictionary:
					var tb_v: Variant = (probe_v as Dictionary).get("target_brain", null)
					if typeof(tb_v) == TYPE_OBJECT and is_instance_valid(tb_v):
						var tb: Object = tb_v as Object
						if "state" in tb and int(tb.get("state")) in [4, 5, 6, 7, 8]:
							ret_dict["target_is_backstab"] = false
						elif "current_target_player" in tb:
							var ctp_v: Variant = tb.get("current_target_player")
							if typeof(ctp_v) == TYPE_OBJECT and is_instance_valid(ctp_v):
								ret_dict["target_is_backstab"] = false
						if bool(ret_dict.get("target_is_backstab", false)) and "immune_to_cheap_melee_ko" in tb and bool(tb.get("immune_to_cheap_melee_ko")):
							var eq_wid: String = String(ret_dict.get("weapon_id", ""))
							if eq_wid in ["fists", "bat", "pan", "crowbar"]:
								ret_dict["target_is_backstab"] = false

			combat_fx_drawer.call("set_combat_reticle_state", ret_dict)
			return
	if combat_fx_drawer.has_method("reset_combat_reticle_state"):
		combat_fx_drawer.call("reset_combat_reticle_state")


func _bind_local_player_signals(local_player: Node) -> void:
	if local_player == _bound_player_ref:
		return
	_bound_player_ref = local_player
	if local_player == null or not is_instance_valid(local_player):
		return
	if local_player.has_signal("player_damaged_directional"):
		var cb: Callable = Callable(self, "_on_player_damaged_directional_signal")
		if not local_player.is_connected("player_damaged_directional", cb):
			local_player.connect("player_damaged_directional", cb)
	if local_player.has_signal("shove_hit_confirmed"):
		var sh_cb: Callable = Callable(self, "_on_player_shove_hit_confirmed")
		if not local_player.is_connected("shove_hit_confirmed", sh_cb):
			local_player.connect("shove_hit_confirmed", sh_cb)


func _on_player_shove_hit_confirmed(_target: Variant = null, _from_behind: Variant = false) -> void:
	show_shove_hitmarker()


func _on_player_damaged_directional_signal(
	final_dmg: float,
	current_hp: float,
	max_hp: float,
	hit_angle_rad: float,
	has_direction: bool
) -> void:
	on_local_player_damaged(final_dmg, current_hp, max_hp, hit_angle_rad, has_direction)


## Called by `PlayerController3D` on damage (direct group call or `player_damaged_directional` signal).
func on_local_player_damaged(
	final_dmg: float,
	current_hp: float = -1.0,
	_max_hp: float = 100.0,
	hit_angle_rad: float = 0.0,
	has_direction: bool = true
) -> void:
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_dir_hit_msec < 12:
		return
	_last_dir_hit_msec = now_ms

	var spike: float = clampf(0.38 + final_dmg * 0.015, 0.42, 0.86)
	trigger_damage_flash(spike)
	if current_hp >= 0.0:
		_last_tracked_hp = current_hp
	if combat_fx_drawer != null and combat_fx_drawer.has_method("push_directional_hit"):
		combat_fx_drawer.call("push_directional_hit", hit_angle_rad, clampf(0.55 + final_dmg * 0.018, 0.55, 1.0), has_direction)


## Called by `WeaponSystem` / `PlayerController3D` whenever a melee swing, shove, backstab, or shot connects.
## Supports 1-arg tier string/dict, classic 3-arg `(is_headshot, is_kill_or_ko, was_blocked)`, or 4..6-arg tiered calls.
func show_hitmarker(
	is_headshot: Variant = false,
	is_kill_or_ko: bool = false,
	was_blocked: bool = false,
	is_backstab_or_tier: Variant = false,
	is_shove: bool = false,
	tier_override: String = ""
) -> void:
	if combat_fx_drawer == null or not combat_fx_drawer.has_method("trigger_hitmarker"):
		return
	var eff_backstab: Variant = is_backstab_or_tier
	var eff_shove: bool = is_shove
	var eff_tier: String = tier_override
	if (
		typeof(is_headshot) == TYPE_BOOL
		and typeof(eff_backstab) == TYPE_BOOL
		and not bool(eff_backstab)
		and not eff_shove
		and eff_tier.is_empty()
		and _bound_player_ref != null
		and is_instance_valid(_bound_player_ref)
	):
		var ws: Node = _bound_player_ref.get_node_or_null("WeaponSystem")
		if ws != null and "last_hitmarker_state" in ws:
			var lhs_v: Variant = ws.get("last_hitmarker_state")
			if lhs_v is Dictionary:
				var lhs: Dictionary = lhs_v as Dictionary
				if lhs.has("tier") and not String(lhs["tier"]).is_empty():
					eff_tier = String(lhs["tier"])
				elif lhs.has("hit_tier") and not String(lhs["hit_tier"]).is_empty():
					eff_tier = String(lhs["hit_tier"])
				if bool(lhs.get("is_backstab", lhs.get("backstab", false))):
					eff_backstab = true
				if bool(lhs.get("is_shove", lhs.get("shove", false))):
					eff_shove = true
	combat_fx_drawer.call("trigger_hitmarker", is_headshot, is_kill_or_ko, was_blocked, eff_backstab, eff_shove, eff_tier)


func show_combat_hitmarker(
	tier_name: String,
	is_headshot: bool = false,
	is_kill_or_ko: bool = false,
	was_blocked: bool = false,
	_extra0: Variant = null,
	_extra1: Variant = null
) -> void:
	if combat_fx_drawer == null:
		return
	var clean_t: String = tier_name.strip_edges()
	if was_blocked and combat_fx_drawer.has_method("trigger_tiered_hitmarker"):
		combat_fx_drawer.call("trigger_tiered_hitmarker", "armor_deflect", is_headshot, is_kill_or_ko, true)
	elif not clean_t.is_empty() and combat_fx_drawer.has_method("trigger_tiered_hitmarker"):
		combat_fx_drawer.call("trigger_tiered_hitmarker", clean_t, is_headshot, is_kill_or_ko, was_blocked)
	elif combat_fx_drawer.has_method("trigger_hitmarker"):
		combat_fx_drawer.call("trigger_hitmarker", is_headshot, is_kill_or_ko, was_blocked)


func show_shove_hitmarker() -> void:
	show_combat_hitmarker("shove")


func get_active_hitmarker_tier() -> String:
	if combat_fx_drawer != null and combat_fx_drawer.has_method("get_active_hitmarker_tier"):
		return String(combat_fx_drawer.call("get_active_hitmarker_tier"))
	return ""


func get_last_hitmarker_tier() -> String:
	if combat_fx_drawer != null and combat_fx_drawer.has_method("get_last_hitmarker_tier"):
		return String(combat_fx_drawer.call("get_last_hitmarker_tier"))
	return ""


func get_combat_reticle_snapshot() -> Dictionary:
	if combat_fx_drawer != null and combat_fx_drawer.has_method("get_combat_reticle_state"):
		return combat_fx_drawer.call("get_combat_reticle_state") as Dictionary
	return {}


func trigger_damage_flash(intensity: float = 0.62) -> void:
	_damage_flash_alpha = clampf(maxf(_damage_flash_alpha, intensity), 0.0, 0.88)
	damage_flash_root.visible = true
	damage_flash_root.modulate.a = _damage_flash_alpha


func _find_local_player(peer_id: int) -> Node:
	var candidates: Array[Node] = get_tree().get_nodes_in_group("players")
	for node: Node in candidates:
		if node == null or not is_instance_valid(node):
			continue
		if "peer_id" in node and int(node.get("peer_id")) == peer_id:
			return node
		if node.get_multiplayer_authority() == peer_id:
			return node
	if candidates.size() == 1:
		return candidates[0]
	return get_tree().get_first_node_in_group("local_player")


func _on_wanted_evasion_updated(_stars: int, is_evading: bool, remaining_sec: float, total_sec: float) -> void:
	_cached_evading = is_evading
	_cached_evade_rem = remaining_sec
	_cached_evade_tot = total_sec


func _update_wanted_stars(delta: float = 0.016) -> void:
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var stars: int = 0
	var is_evading: bool = _cached_evading
	var rem_sec: float = _cached_evade_rem
	var tot_sec: float = _cached_evade_tot

	if gs != null:
		if gs.has_method("get_wanted_stars"):
			stars = int(gs.call("get_wanted_stars"))
		elif "wanted_stars" in gs:
			stars = int(gs.get("wanted_stars"))
		if "is_wanted_evading" in gs:
			is_evading = bool(gs.get("is_wanted_evading"))
		if "wanted_cooldown_remaining" in gs:
			rem_sec = float(gs.get("wanted_cooldown_remaining"))
		if "wanted_cooldown_total" in gs:
			tot_sec = float(gs.get("wanted_cooldown_total"))
	stars = clampi(stars, 0, 3)

	_update_suspicion_meter(stars, delta)

	if stars <= 0:
		wanted_card.visible = false
		wanted_cooldown_bar.visible = false
		return

	wanted_card.visible = true
	var star_text: String = ""
	for i: int in range(3):
		star_text += "★ " if i < stars else "☆ "
	_set_label_if_changed(stars_label, star_text.strip_edges())

	if is_evading and rem_sec > 0.0:
		var evade_mix: float = 0.5 + 0.5 * sin(_flash_accum * 4.2)
		var evade_border: Color = UIThemeBuilder.ACCENT_CYAN.lerp(UIThemeBuilder.ACCENT_GOLD, evade_mix * 0.45)
		UIThemeBuilder.style_panel(wanted_card, Color(0.05, 0.09, 0.13, 0.88), evade_border, 2, 6, 6)
		stars_label.modulate = UIThemeBuilder.ACCENT_GOLD
		_set_label_if_changed(wanted_sub_label, "ĐANG CẮT ĐUÔI — XÓA TRUY NÃ SAU %ds" % maxi(ceili(rem_sec), 1))
		wanted_sub_label.modulate = UIThemeBuilder.ACCENT_CYAN
		wanted_cooldown_bar.visible = true
		var safe_tot: float = maxf(tot_sec, maxf(rem_sec, 1.0))
		wanted_cooldown_bar.max_value = safe_tot
		wanted_cooldown_bar.value = clampf(rem_sec, 0.0, safe_tot)
		return

	wanted_cooldown_bar.visible = false
	var siren_mix: float = 0.5 + 0.5 * sin(_flash_accum * (5.5 + float(stars) * 2.0))
	var siren_border: Color = Color(1.0, 0.20, 0.24, 0.95).lerp(Color(0.24, 0.56, 1.0, 0.95), siren_mix)
	UIThemeBuilder.style_panel(wanted_card, Color(0.08, 0.05, 0.10, 0.88), siren_border, 2, 6, 6)
	stars_label.modulate = UIThemeBuilder.ACCENT_GOLD if stars == 1 else (Color(1.0, 0.54, 0.22, 1.0) if stars == 2 else siren_border.lightened(0.20))
	_set_label_if_changed(wanted_sub_label, "TRUY NÃ CẤP %d — HÃY KHUẤT TẦM MẮT CẢNH SÁT!" % stars)
	wanted_sub_label.modulate = UIThemeBuilder.ACCENT_GOLD if stars == 1 else Color(1.0, 0.40, 0.38, 1.0)


func _update_suspicion_meter(wanted_stars: int, delta: float = 0.016) -> void:
	if suspicion_card == null:
		return
	if wanted_stars > 0:
		suspicion_card.visible = false
		_suspicion_style_bucket = -1
		return

	_suspicion_scan_accum += delta
	if _suspicion_scan_accum < 0.066 and delta < 0.045:
		return
	_suspicion_scan_accum = 0.0

	var peak_susp: float = 0.0
	for node: Node in get_tree().get_nodes_in_group("npc"):
		if node == null or not is_instance_valid(node):
			continue
		if node.has_method("is_incapacitated") and bool(node.call("is_incapacitated")):
			continue
		var s_val: float = 0.0
		if node.has_method("get_suspicion_ratio"):
			s_val = float(node.call("get_suspicion_ratio"))
		elif "suspicion_level" in node:
			s_val = float(node.get("suspicion_level"))
		if s_val > peak_susp:
			peak_susp = s_val

	if peak_susp > 0.08 and peak_susp < 1.0:
		suspicion_card.visible = true
		var pct: int = clampi(roundi(peak_susp * 100.0), 1, 99)
		var bucket: int = pct / 5
		var warn_col: Color = UIThemeBuilder.ACCENT_GOLD.lerp(Color(1.0, 0.32, 0.18, 1.0), clampf((peak_susp - 0.35) / 0.65, 0.0, 1.0))
		_set_label_if_changed(suspicion_label, "? PHÁT HIỆN: %d%%" % pct)
		suspicion_label.modulate = warn_col
		suspicion_bar.max_value = 100.0
		suspicion_bar.value = float(pct)
		if bucket != _suspicion_style_bucket:
			_suspicion_style_bucket = bucket
			UIThemeBuilder.style_panel(suspicion_card, Color(0.06, 0.07, 0.11, 0.86), warn_col, 1, 6, 5)
			UIThemeBuilder.style_progress_bar(suspicion_bar, warn_col)
	else:
		suspicion_card.visible = false
		_suspicion_style_bucket = -1


func _update_clock_and_economy(peer_id: int) -> void:
	var gs: Node = AutoloadBridge.get_autoload(get_tree(), "GameSession")
	var clock_str: String = "BAN NGÀY — CĂN CỨ"
	var day_num: int = 1
	var quota_cur: int = 0
	var quota_target: int = 650
	var hardcore: bool = AutoloadBridge.is_hardcore_mode(get_tree())

	if gs != null:
		var in_night: bool = false
		if "is_in_heist_night" in gs:
			in_night = bool(gs.get("is_in_heist_night"))
		elif "is_heist_active" in gs:
			in_night = bool(gs.get("is_heist_active"))
		if in_night and not _cached_in_hideout and gs.has_method("get_formatted_clock"):
			clock_str = "ĐÊM %s -> 07:00" % str(gs.call("get_formatted_clock"))
		if "current_day_in_cycle" in gs:
			day_num = clampi(int(gs.get("current_day_in_cycle")), 1, 3)
		elif "current_day" in gs:
			day_num = clampi(int(gs.get("current_day")), 1, 3)
		if "current_quota_progress" in gs:
			quota_cur = int(gs.get("current_quota_progress"))
		if "current_quota_target" in gs:
			quota_target = maxi(int(gs.get("current_quota_target")), 1)
		elif gs.has_method("refresh_quota_target"):
			quota_target = maxi(int(gs.call("refresh_quota_target")), 1)

	_set_label_if_changed(clock_label, clock_str)
	var mode_tag: String = "HARDCORE" if hardcore else "THƯỜNG"
	_set_label_if_changed(day_mode_label, "Ngày %d/3 [%s]" % [day_num, mode_tag])
	day_mode_label.modulate = UIThemeBuilder.ACCENT_RED if hardcore else UIThemeBuilder.ACCENT_CYAN

	_set_label_if_changed(quota_label, "Quota Nhóm: $%d / $%d" % [quota_cur, quota_target])
	quota_bar.max_value = float(maxi(quota_target, 1))
	quota_bar.value = float(clampi(quota_cur, 0, quota_target))

	var wallet: int = AutoloadBridge.get_wallet_cash(get_tree(), peer_id)
	var cut_pct: int = AutoloadBridge.get_cut_percent_display(get_tree(), peer_id)
	_set_label_if_changed(wallet_cut_label, "Ví Riêng: $%d  |  Hoa Hồng: %d%%" % [wallet, cut_pct])
	_update_daily_perk_chip(gs)


func _update_daily_perk_chip(gs: Node) -> void:
	if daily_perk_chip == null or daily_perk_label == null:
		return
	var perk_id: String = ""
	var has_intel: bool = false
	var cid_sig: String = ""
	if gs != null:
		if "active_daily_perk" in gs:
			perk_id = str(gs.get("active_daily_perk")).strip_edges()
		if "has_insider_intel" in gs:
			has_intel = bool(gs.get("has_insider_intel"))
		if "active_bounty_contract_id" in gs:
			cid_sig = str(gs.get("active_bounty_contract_id")).strip_edges()
		elif "active_bounty_contract" in gs and gs.get("active_bounty_contract") is Dictionary:
			cid_sig = str((gs.get("active_bounty_contract") as Dictionary).get("id", "")).strip_edges()

	var cur_sig: String = "%s|%d|%s" % [perk_id, 1 if has_intel else 0, cid_sig]
	if cur_sig == _daily_perk_cached_sig:
		return
	_daily_perk_cached_sig = cur_sig

	var contract_line: String = _resolve_active_contract_badge_text(gs)

	var perk_parts: Array[String] = []
	var accent_col: Color = UIThemeBuilder.ACCENT_GOLD
	match perk_id:
		"police_bribe_shield":
			perk_parts.append("ĐẶC QUYỀN: BÙA HỐI LỘ (-1 Sao)" if has_intel else "ĐẶC QUYỀN: BÙA HỐI LỘ (Chặn 1 Sao)")
			accent_col = UIThemeBuilder.ACCENT_GOLD
		"ghost_soles":
			perk_parts.append("ĐẶC QUYỀN: GIÀY MA (-50% Ồn)" if has_intel else "ĐẶC QUYỀN: GIÀY MA (-50% Tiếng Chân)")
			accent_col = UIThemeBuilder.ACCENT_CYAN
		"golden_fence":
			perk_parts.append("ĐẶC QUYỀN: ĐẦU NẬU (+$90)" if has_intel else "ĐẶC QUYỀN: ĐẦU NẬU VÀNG (+$90 Thưởng)")
			accent_col = UIThemeBuilder.ACCENT_GREEN
		_:
			if not perk_id.is_empty():
				perk_parts.append("ĐẶC QUYỀN: %s" % perk_id.to_upper())

	if has_intel:
		perk_parts.append("MẬT BÁO 25S" if not perk_parts.is_empty() else "MẬT BÁO NỘI GIÁN: SOI KÉT 25S")
		if perk_id.is_empty():
			accent_col = UIThemeBuilder.ACCENT_CYAN

	var lines: Array[String] = []
	if not contract_line.is_empty():
		lines.append(contract_line)
		if perk_parts.is_empty():
			accent_col = UIThemeBuilder.ACCENT_GOLD
	if not perk_parts.is_empty():
		lines.append(" | ".join(perk_parts))

	if lines.is_empty():
		daily_perk_chip.visible = false
		daily_perk_label.text = ""
	else:
		daily_perk_chip.visible = true
		daily_perk_label.text = "\n".join(lines)
		daily_perk_label.add_theme_color_override("font_color", accent_col)
		UIThemeBuilder.style_panel(daily_perk_chip, Color(0.08, 0.13, 0.16, 0.92), accent_col, 1, 4, 4)


func _resolve_active_contract_badge_text(gs: Node) -> String:
	if gs == null:
		return ""
	var cid: String = ""
	if "active_bounty_contract_id" in gs:
		cid = str(gs.get("active_bounty_contract_id")).strip_edges()
	elif "active_bounty_contract" in gs and gs.get("active_bounty_contract") is Dictionary:
		cid = str((gs.get("active_bounty_contract") as Dictionary).get("id", "")).strip_edges()
	if cid.is_empty():
		return ""

	var short_t: String = ""
	var reward: int = 0
	if gs.has_method("get_available_bounty_contracts"):
		var raw_v: Variant = gs.call("get_available_bounty_contracts")
		if raw_v is Array:
			for e_v: Variant in (raw_v as Array):
				if e_v is Dictionary and str((e_v as Dictionary).get("id", "")) == cid:
					short_t = str((e_v as Dictionary).get("short_title_vi", ""))
					reward = int((e_v as Dictionary).get("reward_bonus", 0))
					break
	if short_t.is_empty():
		match cid:
			"contract_ghost_electronics":
				short_t = "Tin Tặc Êm"
				reward = 220
			"contract_kennel_laser":
				short_t = "Khắc Chế Chó/Laser"
				reward = 260
			"contract_kingpin_stake":
				short_t = "Cược Trùm"
				reward = 420
			"contract_armored_ambush":
				short_t = "Chặn Xe Vàng"
				reward = 280
			_:
				short_t = cid
	return ("HĐ: %s (+$%d)" % [short_t, reward]) if reward > 0 else ("HĐ: %s" % short_t)


func get_active_perk_display_text() -> String:
	return daily_perk_label.text if (daily_perk_chip != null and daily_perk_chip.visible and daily_perk_label != null) else ""


func get_duffle_display_text() -> String:
	return duffle_label.text if (duffle_label != null and duffle_label.visible) else ""


func _is_player_hidden_in_spot(local_player: Node) -> bool:
	if local_player == null:
		return false
	if "is_hidden_in_spot" in local_player and typeof(local_player.get("is_hidden_in_spot")) == TYPE_BOOL:
		return bool(local_player.get("is_hidden_in_spot"))
	return false


func _is_player_carrying_light_loot(local_player: Node) -> bool:
	if local_player == null:
		return false
	if local_player.has_method("is_carrying_light_loot") and bool(local_player.call("is_carrying_light_loot")):
		return true
	if "is_carrying_light" in local_player and typeof(local_player.get("is_carrying_light")) == TYPE_BOOL and bool(local_player.get("is_carrying_light")):
		return true
	if "carried_light_node" in local_player:
		var cln: Variant = local_player.get("carried_light_node")
		if typeof(cln) == TYPE_OBJECT and is_instance_valid(cln):
			return true
	if "carried_light_item" in local_player:
		var cli: Variant = local_player.get("carried_light_item")
		if typeof(cli) == TYPE_OBJECT and is_instance_valid(cli):
			return true
	if "state" in local_player and typeof(local_player.get("state")) == TYPE_INT and int(local_player.get("state")) == 5:
		return true
	return false


func _update_player_vitals_and_mic(delta: float, peer_id: int, local_player: Node) -> void:
	var hp_cur: float = 100.0
	var hp_max: float = 100.0
	var stam_cur: float = 100.0
	var stam_max: float = 100.0 + 25.0 * float(AutoloadBridge.get_skill_level(get_tree(), peer_id, "stamina_lv"))
	var special_stance: String = ""

	if local_player != null:
		if "current_hp" in local_player:
			hp_cur = float(local_player.get("current_hp"))
		elif "hp" in local_player:
			hp_cur = float(local_player.get("hp"))
		if "max_hp" in local_player:
			hp_max = maxf(float(local_player.get("max_hp")), 1.0)
		if "current_stamina" in local_player:
			stam_cur = float(local_player.get("current_stamina"))
		elif "stamina" in local_player:
			stam_cur = float(local_player.get("stamina"))
		if "max_stamina" in local_player:
			stam_max = maxf(float(local_player.get("max_stamina")), 1.0)

		if _last_tracked_hp > 0.0 and hp_cur < _last_tracked_hp - 0.5:
			trigger_damage_flash(0.65)
			if combat_fx_drawer != null and combat_fx_drawer.has_method("push_directional_hit"):
				var now_ms2: int = Time.get_ticks_msec()
				if now_ms2 - _last_dir_hit_msec >= 25:
					_last_dir_hit_msec = now_ms2
					combat_fx_drawer.call("push_directional_hit", 0.0, 0.55, false)
		_last_tracked_hp = hp_cur

		special_stance = _derive_compact_stance_badge(local_player)
	else:
		_last_tracked_hp = -1.0

	# Decay instant hit flash + layer continuous pulsing red peripheral vignette when hp <= 35.0!
	if _damage_flash_alpha > 0.0:
		_damage_flash_alpha = maxf(0.0, _damage_flash_alpha - delta * 1.45)

	var low_hp_alpha: float = 0.0
	if local_player != null and hp_cur > 0.0 and hp_cur <= 35.0:
		var severity: float = clampf(1.0 - (hp_cur / 35.0), 0.28, 1.0)
		var beat_wave: float = pow(absf(sin(_flash_accum * 3.3)), 1.6)
		low_hp_alpha = (0.20 + 0.42 * beat_wave) * severity

	var combined_vignette: float = clampf(maxf(_damage_flash_alpha, low_hp_alpha), 0.0, 0.88)
	if combined_vignette > 0.01:
		damage_flash_root.visible = true
		damage_flash_root.modulate.a = combined_vignette
	else:
		damage_flash_root.visible = false

	carry_obscure_rect.visible = false
	if special_stance.is_empty():
		stance_label.visible = false
	else:
		stance_label.visible = true
		_set_label_if_changed(stance_label, special_stance)

	_update_ammo_readout(peer_id, local_player)
	_update_fragile_condition_and_gas_warning(local_player)
	_update_duffle_readout(peer_id)

	hp_bar.max_value = hp_max
	hp_bar.value = clampf(hp_cur, 0.0, hp_max)
	_set_label_if_changed(hp_label, "Máu: %d/%d" % [roundi(hp_cur), roundi(hp_max)])

	var armor_tier: int = clampi(AutoloadBridge.get_armor_tier(get_tree(), peer_id), 0, 3)
	var armor_dr: int = ARMOR_DR_TABLE[armor_tier]
	armor_bar.max_value = 45.0
	armor_bar.value = float(armor_dr)
	_set_label_if_changed(armor_label, "Giáp C%d (%d%%)" % [armor_tier, armor_dr])

	stamina_bar.max_value = stam_max
	stamina_bar.value = clampf(stam_cur, 0.0, stam_max)
	_set_label_if_changed(stamina_label, "Thể lực: %d/%d" % [roundi(stam_cur), roundi(stam_max)])

	var vrb: Node = AutoloadBridge.get_autoload(get_tree(), "VoiceRadioBus")
	var mic_norm: float = 0.0
	var radio_active: bool = Input.is_action_pressed("push_to_radio")
	var is_loud: bool = false
	var is_muted: bool = false
	if vrb != null:
		if "is_mic_muted" in vrb and typeof(vrb.get("is_mic_muted")) == TYPE_BOOL:
			is_muted = bool(vrb.get("is_mic_muted"))
		if not is_muted:
			if "current_mic_normalized" in vrb:
				mic_norm = clampf(float(vrb.get("current_mic_normalized")), 0.0, 1.0)
			elif vrb.has_method("get_mic_level_normalized"):
				mic_norm = clampf(float(vrb.call("get_mic_level_normalized")), 0.0, 1.0)
			if "is_speaking_loudly" in vrb:
				is_loud = bool(vrb.get("is_speaking_loudly"))
			else:
				is_loud = mic_norm >= 0.55
		if "is_radio_transmitting" in vrb:
			radio_active = bool(vrb.get("is_radio_transmitting"))

	var mic_key: String = _get_action_key_tag("toggle_mic_mute", "M")
	var radio_key: String = _get_action_key_tag("push_to_radio", "T")
	mic_bar.max_value = 100.0
	if is_muted:
		mic_bar.value = 0.0
		_set_label_if_changed(mic_label, "Mic: TẮT [%s]" % mic_key)
		mic_label.modulate = UIThemeBuilder.TEXT_SECONDARY
		if _mic_bar_style_mode != 0:
			_mic_bar_style_mode = 0
			UIThemeBuilder.style_progress_bar(mic_bar, UIThemeBuilder.BORDER_MUTED)
		mic_warn_card.visible = false
	else:
		mic_bar.value = mic_norm * 100.0
		var radio_txt: String = (" [%s]" % radio_key) if radio_active else ""
		_set_label_if_changed(mic_label, "Mic: %d%%%s [%s]" % [roundi(mic_norm * 100.0), radio_txt, mic_key])
		mic_label.modulate = UIThemeBuilder.ACCENT_RED if is_loud else UIThemeBuilder.TEXT_PRIMARY
		if is_loud:
			if _mic_bar_style_mode != 2:
				_mic_bar_style_mode = 2
				UIThemeBuilder.style_progress_bar(mic_bar, UIThemeBuilder.ACCENT_RED)
			mic_warn_card.visible = true
			_set_label_if_changed(mic_warn_label, "CẢNH BÁO: TIẾNG MIC LỚN! NPC NGHE THẤY! ([%s] Tắt Mic)" % mic_key)
		else:
			if _mic_bar_style_mode != 1:
				_mic_bar_style_mode = 1
				UIThemeBuilder.style_progress_bar(mic_bar, UIThemeBuilder.ACCENT_GREEN)
			mic_warn_card.visible = false


func _update_fragile_condition_and_gas_warning(local_player: Node) -> void:
	# 1. AC Sleep Gas Exposure Warning Banner (`gas_exposure_meter > 0.05`)
	var gas_meter: float = 0.0
	var is_gassed: bool = false
	if local_player != null:
		if "gas_exposure_meter" in local_player:
			gas_meter = clampf(float(local_player.get("gas_exposure_meter")), 0.0, 1.0)
		if "is_sleep_gassed" in local_player and typeof(local_player.get("is_sleep_gassed")) == TYPE_BOOL:
			is_gassed = bool(local_player.get("is_sleep_gassed"))

	if is_gassed or gas_meter > 0.05:
		gas_warn_card.visible = true
		if is_gassed:
			gas_warn_label.text = "BỊ NGẤT DO KHÍ MÊ ĐIỀU HÒA — ĐANG HỒI TỈNH..."
			gas_warn_label.modulate = UIThemeBuilder.ACCENT_RED
		else:
			gas_warn_label.text = "CẢNH BÁO KHÍ MÊ ĐIỀU HÒA: %d%% — RỜI PHÒNG NGAY!" % clampi(roundi(gas_meter * 100.0), 1, 100)
			gas_warn_label.modulate = UIThemeBuilder.ACCENT_RED if gas_meter >= 0.65 else UIThemeBuilder.ACCENT_CYAN
	else:
		gas_warn_card.visible = false

	# 2. Fragile / Dented Carried Loot Condition Badge (`ĐỘ MỚI: 85%`)
	var active_loot: Object = null
	if local_player != null and is_instance_valid(local_player):
		for prop_name: String in ["carried_heavy_node", "carried_object", "carried_light_node", "carried_light_item"]:
			if prop_name in local_player:
				var candidate: Variant = local_player.get(prop_name)
				if typeof(candidate) == TYPE_OBJECT and is_instance_valid(candidate):
					active_loot = candidate
					break

	var show_cond: bool = false
	var cond_pct: float = 100.0
	if active_loot != null and "condition_pct" in active_loot:
		cond_pct = clampf(float(active_loot.get("condition_pct")), 0.0, 100.0)
		var fragile_flag: bool = bool(active_loot.get("is_fragile")) if ("is_fragile" in active_loot) else false
		show_cond = fragile_flag or (cond_pct < 99.5)
	elif local_player != null and "carried_item_condition_pct" in local_player:
		cond_pct = clampf(float(local_player.get("carried_item_condition_pct")), 0.0, 100.0)
		show_cond = cond_pct < 99.5

	if show_cond:
		condition_label.visible = true
		var cond_int: int = clampi(roundi(cond_pct), 1, 100)
		condition_label.text = "ĐỘ MỚI: %d%%" % cond_int
		if cond_int >= 90:
			condition_label.modulate = UIThemeBuilder.ACCENT_GREEN
		elif cond_int >= 60:
			condition_label.modulate = UIThemeBuilder.ACCENT_GOLD
		else:
			condition_label.modulate = UIThemeBuilder.ACCENT_RED
	else:
		condition_label.visible = false


func _update_ammo_readout(peer_id: int, local_player: Node) -> void:
	ammo_label.modulate = Color.WHITE
	if local_player != null:
		var carrying_flag: bool = (
			"is_carrying_heavy" in local_player
			and typeof(local_player.get("is_carrying_heavy")) == TYPE_BOOL
			and bool(local_player.get("is_carrying_heavy"))
		)
		var pst: int = int(local_player.get("state")) if ("state" in local_player and typeof(local_player.get("state")) == TYPE_INT) else 0
		var carried_bb_tag: String = _get_carried_loot_blackbay_tag(local_player)
		if pst == 1 or carrying_flag:
			var g_tag_h: String = _get_action_key_tag("drop_throw", "G")
			var heavy_txt: String = "Hai tay đang bê vật nặng ([%s] Thả / Ném)%s" % [g_tag_h, carried_bb_tag]
			_set_label_if_changed(ammo_label, heavy_txt)
			ammo_label.add_theme_color_override("font_color", Color(0.24, 0.98, 0.66) if not carried_bb_tag.is_empty() else UIThemeBuilder.ACCENT_GOLD)
			return
		elif _is_player_carrying_light_loot(local_player):
			var g_tag_l: String = _get_action_key_tag("drop_throw", "G")
			var b_tag_l: String = _get_action_key_tag("pocket_item", "B")
			var light_txt: String = "Đang cầm vật nhẹ ([%s] Ném | [%s] Cất túi)%s" % [g_tag_l, b_tag_l, carried_bb_tag]
			_set_label_if_changed(ammo_label, light_txt)
			ammo_label.add_theme_color_override("font_color", Color(0.24, 0.98, 0.66) if not carried_bb_tag.is_empty() else UIThemeBuilder.ACCENT_GOLD)
			return
		elif pst == 2:
			var v_tag_d: String = _get_action_key_tag("toggle_camera", "V")
			var e_tag_d: String = _get_action_key_tag("interact", "E")
			_set_label_if_changed(ammo_label, "Đang cầm lái xe ([%s] Góc nhìn | [%s] Xuống)" % [v_tag_d, e_tag_d])
			ammo_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
			return
		elif pst == 3:
			var e_tag_c: String = _get_action_key_tag("interact", "E")
			_set_label_if_changed(ammo_label, "Đang bò lết ([%s] Tự băng Medkit / Bò ra Xe)" % e_tag_c)
			ammo_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_RED)
			return
		elif pst == 4:
			_set_label_if_changed(ammo_label, "Đang bị còng trong buồng giam (Chờ cứu)")
			ammo_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_RED)
			return

	var eq_id: String = ""
	if local_player != null and local_player.has_method("get_equipped_item_id"):
		eq_id = str(local_player.call("get_equipped_item_id"))
	else:
		var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
		if pps != null and pps.has_method("get_selected_hotbar_item_id"):
			eq_id = str(pps.call("get_selected_hotbar_item_id", peer_id))

	if eq_id.is_empty():
		eq_id = "fists"

	ammo_label.modulate = Color.WHITE
	var reload_tag: String = _get_action_key_tag("reload", "R")
	var info: Dictionary = _query_firearm_ammo(peer_id, local_player, eq_id)
	if bool(info.get("is_ranged", false)):
		var mag_c: int = int(info.get("mag", 0))
		var mag_max: int = int(info.get("mag_size", 0))
		var res_c: int = int(info.get("reserve", 0))
		if mag_c <= 0 and res_c > 0:
			_set_label_if_changed(ammo_label, "Đạn: %d/%d | Dự trữ: %d  [%s Nạp]" % [mag_c, mag_max, res_c, reload_tag])
			ammo_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GOLD)
		elif mag_c <= 0 and res_c <= 0:
			_set_label_if_changed(ammo_label, "Đạn: 0/%d | Dự trữ: 0  [HẾT ĐẠN]" % mag_max)
			ammo_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_RED)
		else:
			_set_label_if_changed(ammo_label, "Đạn: %d/%d | Dự trữ: %d  ([%s] Nạp)" % [mag_c, mag_max, res_c, reload_tag])
			ammo_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_CYAN)
	else:
		var item_title: String = _resolve_item_short_name(eq_id)
		_set_label_if_changed(ammo_label, "Trang bị: %s" % item_title)
		ammo_label.add_theme_color_override("font_color", UIThemeBuilder.TEXT_SECONDARY)


func _query_firearm_ammo(peer_id: int, local_player: Node, weapon_id: String) -> Dictionary:
	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if reg == null or not reg.has_method("get_weapon"):
		return {"is_ranged": false}
	var wdef: Variant = reg.call("get_weapon", weapon_id)
	if wdef == null or not ("is_ranged" in wdef) or not bool(wdef.get("is_ranged")):
		return {"is_ranged": false}

	var ammo_type: String = str(wdef.get("ammo_type"))
	var mag_size: int = int(wdef.get("mag_size"))
	var mag_cur: int = -1
	var reserve_cur: int = 0

	if local_player != null:
		var ws: Node = local_player.get_node_or_null("WeaponSystem")
		if ws != null:
			if ws.has_method("get_current_magazine_ammo"):
				mag_cur = int(ws.call("get_current_magazine_ammo", weapon_id))
			elif ws.has_method("get_magazine_ammo"):
				var argc_ws: int = _get_cached_method_arg_count(ws, "get_magazine_ammo")
				if argc_ws >= 2:
					mag_cur = int(ws.call("get_magazine_ammo", peer_id, weapon_id))
				elif argc_ws == 1:
					mag_cur = int(ws.call("get_magazine_ammo", weapon_id))
			elif "magazine_ammo" in ws and typeof(ws.get("magazine_ammo")) == TYPE_DICTIONARY:
				var md: Dictionary = ws.get("magazine_ammo")
				if md.has(weapon_id):
					mag_cur = int(md[weapon_id])

	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
	if pps != null:
		if mag_cur < 0:
			if pps.has_method("get_magazine_ammo"):
				mag_cur = int(pps.call("get_magazine_ammo", peer_id, weapon_id))
			elif pps.has_method("get_profile"):
				var prof: Variant = pps.call("get_profile", peer_id)
				if typeof(prof) == TYPE_DICTIONARY and (prof as Dictionary).has("magazine_ammo"):
					var pmd: Variant = (prof as Dictionary)["magazine_ammo"]
					if typeof(pmd) == TYPE_DICTIONARY and (pmd as Dictionary).has(weapon_id):
						mag_cur = int((pmd as Dictionary)[weapon_id])
		if pps.has_method("get_ammo"):
			reserve_cur = int(pps.call("get_ammo", peer_id, ammo_type))

	if mag_cur < 0:
		mag_cur = 0
	return {
		"is_ranged": true,
		"mag": mag_cur,
		"mag_size": mag_size,
		"reserve": reserve_cur,
	}


## Returns an empty string during normal standing walk (no verbose debug clutter!),
## and only surfaces meaningful stealth/downed/jailed state badges!
func _derive_compact_stance_badge(player: Node) -> String:
	if _is_player_hidden_in_spot(player):
		return "ĐANG ẨN NẤP KÍN (Khuất tầm nhìn)"
	if "is_jailed" in player and typeof(player.get("is_jailed")) == TYPE_BOOL and bool(player.get("is_jailed")):
		return "BỊ CÒNG TAY TRONG ĐỒN"
	var v_tag: String = _get_action_key_tag("toggle_camera", "V")
	if player.has_method("is_downed") and bool(player.call("is_downed")):
		return "BỊ GỤC — Đang bò lết ([%s] Góc nhìn)" % v_tag
	if "state" in player and typeof(player.get("state")) == TYPE_INT:
		var st: int = int(player.get("state"))
		if st == 4:
			return "BỊ CÒNG TAY TRONG ĐỒN"
		if st == 3:
			return "BỊ GỤC — Đang bò lết ([%s] Góc nhìn)" % v_tag
		if st == 2:
			return "Đang lái xe ([%s] Đổi góc nhìn)" % v_tag
	if "is_crouching" in player and typeof(player.get("is_crouching")) == TYPE_BOOL and bool(player.get("is_crouching")):
		return "Đang ngồi rón rén"
	if "is_sprinting" in player and typeof(player.get("is_sprinting")) == TYPE_BOOL and bool(player.get("is_sprinting")):
		return "Đang chạy nước rút"
	return ""


func _get_carried_loot_blackbay_tag(local_player: Node) -> String:
	if local_player == null or not is_instance_valid(local_player):
		return ""
	for prop_name: String in ["carried_heavy_node", "carried_object", "carried_light_node", "carried_light_item"]:
		if prop_name in local_player:
			var cand: Variant = local_player.get(prop_name)
			if typeof(cand) == TYPE_OBJECT and is_instance_valid(cand):
				var obj: Object = cand as Object
				if "item_id" in obj:
					var mult: float = get_item_blackbay_multiplier(str(obj.get("item_id")))
					if mult > 1.01:
						return "  [BLACKBAY x%.2f]" % mult
	return ""


func _rebuild_hotbar_slots(slot_count: int) -> void:
	if _built_slot_count == slot_count:
		return
	_built_slot_count = slot_count
	for child: Node in hotbar_slots_row.get_children():
		child.queue_free()
	_slot_panels.clear()
	_slot_labels.clear()
	_slot_bb_badges.clear()
	_slot_selected_cache.clear()
	_glass_cutter_style_state = -1

	var slot_w: float = 66.0 if slot_count <= 6 else (60.0 if slot_count <= 8 else 54.0)
	for i: int in range(slot_count):
		var key_num: int = (i + 1) % 10
		var slot_panel: PanelContainer = PanelContainer.new()
		slot_panel.custom_minimum_size = Vector2(slot_w, 50.0)
		UIThemeBuilder.style_panel(slot_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 4, 3)
		var slot_overlay_holder: Control = Control.new()
		slot_overlay_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot_overlay_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_overlay_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var lbl: Label = Label.new()
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.text = "[%d]\nTrống" % key_num
		slot_overlay_holder.add_child(lbl)
		var bb_badge: _BlackBayVectorBadge = _BlackBayVectorBadge.new(false)
		bb_badge.name = "BlackBayVectorBadge"
		slot_overlay_holder.add_child(bb_badge)
		slot_panel.add_child(slot_overlay_holder)
		hotbar_slots_row.add_child(slot_panel)
		_slot_panels.append(slot_panel)
		_slot_labels.append(lbl)
		_slot_bb_badges.append(bb_badge)
		_slot_selected_cache.append(-1)


func _update_hotbar_and_utilities(peer_id: int, local_player: Node) -> void:
	var max_slots: int = AutoloadBridge.get_hotbar_max_slots(get_tree(), peer_id)
	_rebuild_hotbar_slots(max_slots)

	var active_idx: int = 0
	var items_arr: Array = []

	if local_player != null:
		if "selected_slot" in local_player:
			active_idx = int(local_player.get("selected_slot"))
		elif "active_slot_index" in local_player:
			active_idx = int(local_player.get("active_slot_index"))
		if "hotbar_items" in local_player and typeof(local_player.get("hotbar_items")) == TYPE_ARRAY:
			items_arr = local_player.get("hotbar_items")
		elif "hotbar" in local_player and typeof(local_player.get("hotbar")) == TYPE_ARRAY:
			items_arr = local_player.get("hotbar")

	if items_arr.is_empty():
		var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
		if pps != null and pps.has_method("get_hotbar_items"):
			var raw_hb: Variant = pps.call("get_hotbar_items", peer_id)
			if typeof(raw_hb) == TYPE_ARRAY:
				items_arr = raw_hb

	for i: int in range(_built_slot_count):
		var key_num: int = (i + 1) % 10
		var is_sel: bool = (i == active_idx)
		var item_name: String = "Trống"
		var raw_id: String = ""
		if i < items_arr.size() and items_arr[i] != null:
			if typeof(items_arr[i]) == TYPE_STRING:
				raw_id = str(items_arr[i])
			elif items_arr[i] is Dictionary:
				var id_d: Dictionary = items_arr[i] as Dictionary
				raw_id = str(id_d.get("item_id", id_d.get("id", "")))
			item_name = _resolve_item_short_name(items_arr[i])
		var bb_mult: float = 1.0
		if not raw_id.is_empty():
			var finfo: Dictionary = _query_firearm_ammo(peer_id, local_player, raw_id)
			if bool(finfo.get("is_ranged", false)):
				item_name = "%s\n%d/%d" % [item_name, int(finfo["mag"]), int(finfo["reserve"])]
			else:
				bb_mult = get_item_blackbay_multiplier(raw_id)
				if bb_mult > 1.01:
					item_name = "%s\n[BB x%.2f]" % [item_name, bb_mult]

		if i < _slot_bb_badges.size() and _slot_bb_badges[i] != null:
			(_slot_bb_badges[i] as _BlackBayVectorBadge).set_multiplier(bb_mult)

		var next_slot_txt: String = "[%d] %s" % [key_num, item_name] if item_name == "Trống" else "[%d]\n%s" % [key_num, item_name]
		_set_label_if_changed(_slot_labels[i], next_slot_txt)
		var is_bb_slot: bool = bb_mult > 1.01
		var sel_flag: int = (3 if is_bb_slot else 1) if is_sel else (2 if is_bb_slot else 0)
		if i < _slot_selected_cache.size() and _slot_selected_cache[i] != sel_flag:
			_slot_selected_cache[i] = sel_flag
			if is_sel:
				UIThemeBuilder.style_panel(
					_slot_panels[i],
					Color(0.08, 0.24, 0.16, 0.96) if is_bb_slot else Color(0.20, 0.24, 0.14, 0.96),
					Color(0.22, 0.98, 0.64) if is_bb_slot else UIThemeBuilder.ACCENT_GOLD,
					2,
					4,
					3
				)
				_slot_labels[i].modulate = Color(0.32, 1.0, 0.72) if is_bb_slot else UIThemeBuilder.ACCENT_GOLD
			elif is_bb_slot:
				UIThemeBuilder.style_panel(
					_slot_panels[i],
					Color(0.05, 0.16, 0.12, 0.94),
					Color(0.20, 0.92, 0.60),
					2,
					4,
					3
				)
				_slot_labels[i].modulate = Color(0.38, 0.98, 0.74)
			else:
				UIThemeBuilder.style_panel(
					_slot_panels[i],
					UIThemeBuilder.BG_CARD,
					UIThemeBuilder.BORDER_MUTED,
					1,
					4,
					3
				)
				_slot_labels[i].modulate = UIThemeBuilder.TEXT_PRIMARY

	var utils: Dictionary = AutoloadBridge.get_utility_counts(get_tree(), peer_id)
	var lp_count: int = int(utils["lockpick_count"])
	var zt_count: int = int(utils["ziptie_count"])
	var has_cutter: bool = bool(utils["has_glass_cutter"])

	_set_label_if_changed(util_lockpick_label, "Kẹp khóa\nx%d" % lp_count)
	_set_label_if_changed(util_ziptie_label, "Dây rút\nx%d" % zt_count)
	var cutter_state: int = 1 if has_cutter else 0
	if cutter_state != _glass_cutter_style_state:
		_glass_cutter_style_state = cutter_state
		if has_cutter:
			_set_label_if_changed(util_glass_label, "Cắt kính\nĐã có")
			util_glass_label.modulate = UIThemeBuilder.ACCENT_GREEN
			UIThemeBuilder.style_panel(util_glass_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.ACCENT_GREEN, 2, 5, 4)
		else:
			_set_label_if_changed(util_glass_label, "Cắt kính\nChưa có")
			util_glass_label.modulate = UIThemeBuilder.TEXT_SECONDARY
			UIThemeBuilder.style_panel(util_glass_panel, UIThemeBuilder.BG_CARD, UIThemeBuilder.BORDER_MUTED, 1, 5, 4)


func _update_duffle_readout(peer_id: int) -> void:
	if duffle_label == null:
		return
	var pps: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
	var owns_duffle: bool = _peer_owns_tactical_duffle(pps, peer_id)
	var items_cnt: int = 0
	var total_val: int = 0
	if pps != null:
		if pps.has_method("get_duffle_items"):
			var arr_v: Variant = pps.call("get_duffle_items", peer_id)
			if arr_v is Array:
				items_cnt = (arr_v as Array).size()
		if pps.has_method("get_duffle_total_value"):
			total_val = int(pps.call("get_duffle_total_value", peer_id))

	if owns_duffle or items_cnt > 0:
		duffle_label.visible = true
		duffle_label.text = ("TÚI DUFFLE: %d/4 ($%d)" % [items_cnt, total_val]) if total_val > 0 else ("TÚI DUFFLE: %d/4 MÓN" % items_cnt)
		duffle_label.add_theme_color_override("font_color", UIThemeBuilder.ACCENT_GREEN if items_cnt > 0 else UIThemeBuilder.ACCENT_GOLD)
	else:
		duffle_label.visible = false


func _peer_owns_tactical_duffle(pps: Node, peer_id: int) -> bool:
	if pps == null:
		return false
	if pps.has_method("has_hotbar_item"):
		if bool(pps.call("has_hotbar_item", peer_id, "tactical_duffle")):
			return true
	if pps.has_method("get_hotbar_items"):
		var raw_hb: Variant = pps.call("get_hotbar_items", peer_id)
		if raw_hb is Array:
			for sl: Variant in (raw_hb as Array):
				if typeof(sl) == TYPE_STRING and str(sl) == "tactical_duffle":
					return true
				elif sl is Dictionary and str((sl as Dictionary).get("item_id", "")) == "tactical_duffle":
					return true
	return false


func _resolve_item_short_name(entry: Variant) -> String:
	var item_id: String = ""
	if typeof(entry) == TYPE_STRING:
		item_id = str(entry)
	elif typeof(entry) == TYPE_DICTIONARY:
		var d: Dictionary = entry
		if d.has("display_name_vi"):
			return str(d["display_name_vi"])
		if d.has("id"):
			item_id = str(d["id"])
		elif d.has("item_id"):
			item_id = str(d["item_id"])
	if item_id.is_empty():
		return "Trống"

	var compact_names: Dictionary = {
		"fists": "Tay Không",
		"bat": "Gậy Bóng",
		"pan": "Chảo Gang",
		"crowbar": "Xà Beng",
		"hammer": "Búa Tạ",
		"knife": "Dao Găm",
		"axe": "Rìu Chiến",
		"katana": "Katana",
		"silenced_pistol": "Lục Êm",
		"ak47": "AK-47",
		"barrett_50cal": "Barrett",
		"medkit": "Medkit",
		"walkie_talkie": "Bộ Đàm",
		"hacker_deck": "Hacker",
		"ac_sleep_gas": "Khí Mê AC",
		"blowtorch": "Đèn Khò",
		"stethoscope": "Ống Nghe",
		"gold_ring": "Nhẫn Vàng",
		"gold_watch": "Đồng Hồ",
		"debit_card": "Thẻ Nội Địa",
		"bank_card": "Thẻ NH",
		"gold_card": "Thẻ Vàng",
		"black_card": "Thẻ Đen",
		"cash_bundle": "Cọc Tiền",
		"crypto_wallet": "Ví Crypto",
		"tactical_duffle": "Túi Duffle",
		"decoy_lure": "Đồng Hồ Dụ",
		"sleep_meat": "Bả Thịt Mê",
		"arcade_voucher": "Vé Arcade",
		"luxury_laptop": "Laptop VIP",
		"spike_strip": "Bàn Đinh",
		"bullion_crate": "Hòm Vàng",
		"recon_drone": "Drone Trinh Sát",
		"signal_cloner": "Máy Sao Khóa",
		"signal_hijacker": "Máy Sao Khóa",
		"micro_camera": "Cam Mini",
		"car_v8_engine": "Động Cơ V8",
		"car_turbo_kit": "Bộ Turbo",
		"car_ecu_module": "Hộp ECU",
		"car_alloy_wheels": "Mâm Đúc",
		"atm_cash_cassette": "Hộc Tiền ATM",
		"spare_key": "Chìa Khóa Phụ",
		"secret_dossier_1": "Hồ Sơ #1",
		"secret_dossier_2": "Hồ Sơ #2",
		"secret_dossier_3": "Hồ Sơ #3",
	}
	if compact_names.has(item_id):
		return str(compact_names[item_id])

	var reg: Node = AutoloadBridge.get_autoload(get_tree(), "GameRegistry")
	if reg != null and reg.has_method("get_item"):
		var idef: Variant = reg.call("get_item", item_id)
		if idef != null and "display_name_vi" in idef:
			return str(idef.get("display_name_vi"))
	return item_id


func _update_contextual_prompts(local_player: Node) -> void:
	if is_drone_overwatch_active():
		if prompt_card != null:
			prompt_card.visible = false
		if _prompt_bb_badge != null:
			(_prompt_bb_badge as _BlackBayVectorBadge).set_multiplier(1.0)
		if combat_fx_drawer != null and combat_fx_drawer.has_method("set_interactable_focus"):
			combat_fx_drawer.call("set_interactable_focus", false, false)
		return

	var prompt_str: String = _external_prompt_override
	var has_direct_interact_target: bool = not prompt_str.is_empty()
	if prompt_str.is_empty() and _is_player_hidden_in_spot(local_player):
		var e_hide_tag: String = _get_action_key_tag("interact", "E")
		var move_hide_tag: String = _get_movement_keys_tag()
		prompt_str = "[%s] / [%s] Chui ra khỏi chỗ nấp" % [e_hide_tag, move_hide_tag]

	if prompt_str.is_empty() and local_player != null:
		var ray_prompt: String = ""
		if local_player.has_method("get_interaction_prompt"):
			ray_prompt = str(local_player.call("get_interaction_prompt"))
		elif "current_prompt_text" in local_player:
			ray_prompt = str(local_player.get("current_prompt_text"))
		elif "interaction_prompt" in local_player:
			ray_prompt = str(local_player.get("interaction_prompt"))
		if not ray_prompt.is_empty():
			prompt_str = ray_prompt
			has_direct_interact_target = true

	if _cached_in_hideout and prompt_str.contains("Cầu Nâng Thủy Lực Căn Cứ"):
		prompt_str = "Cầu Nâng Kiểm Tra Xe (Chỉ rã xe ăn trộm tại Bãi Rã Xe trên bản đồ đêm)"

	if prompt_str.is_empty() and _is_player_carrying_light_loot(local_player):
		var pps_p: Node = AutoloadBridge.get_autoload(get_tree(), "PlayerProfileStore")
		var pid_p: int = AutoloadBridge.get_local_peer_id(get_tree())
		var drop_tag: String = _get_action_key_tag("drop_throw", "G")
		var pocket_tag: String = _get_action_key_tag("pocket_item", "B")
		var util_tag: String = _get_action_key_tag("use_utility", "F")
		if _peer_owns_tactical_duffle(pps_p, pid_p):
			prompt_str = "[%s] Ném / Thả  |  [%s] Cất vào túi  |  [%s] Nhét Túi Duffle" % [drop_tag, pocket_tag, util_tag]
		else:
			prompt_str = "[%s] Ném / Thả  |  [%s] Cất vào túi" % [drop_tag, pocket_tag]

	var is_tech_target: bool = has_direct_interact_target and (
		prompt_str.contains("Máy Tính")
		or prompt_str.contains("Chỉ Huy")
		or prompt_str.contains("Cửa Hàng")
		or prompt_str.contains("Bảng")
		or prompt_str.contains("Trạm")
		or prompt_str.contains("Mật Mã")
		or prompt_str.contains("Cầu Dao")
		or prompt_str.contains("Camera")
		or prompt_str.contains("Lái")
	)
	if combat_fx_drawer != null and combat_fx_drawer.has_method("set_interactable_focus"):
		combat_fx_drawer.call("set_interactable_focus", has_direct_interact_target and root_control.visible, is_tech_target)

	var is_blackbay_prompt: bool = prompt_str.contains("BLACKBAY")
	if not is_blackbay_prompt and local_player != null:
		var carried_bb: String = _get_carried_loot_blackbay_tag(local_player)
		if not carried_bb.is_empty():
			is_blackbay_prompt = true
			if not prompt_str.is_empty() and not prompt_str.contains("[BLACKBAY"):
				prompt_str += carried_bb

	if _prompt_bb_badge != null:
		(_prompt_bb_badge as _BlackBayVectorBadge).set_multiplier(1.85 if (is_blackbay_prompt and not prompt_str.is_empty()) else 1.0)

	if not prompt_str.is_empty():
		var desired_mode: int = 3 if is_blackbay_prompt else (2 if is_tech_target else (1 if has_direct_interact_target else 0))
		if desired_mode != _prompt_style_mode:
			_prompt_style_mode = desired_mode
			var p_border: Color = (
				Color(0.20, 0.96, 0.64)
				if desired_mode == 3
				else (UIThemeBuilder.ACCENT_CYAN if desired_mode == 2 else (UIThemeBuilder.ACCENT_GOLD if desired_mode == 1 else Color(0.88, 0.93, 1.0, 0.84)))
			)
			var p_bg: Color = Color(0.03, 0.13, 0.10, 0.92) if desired_mode == 3 else Color(0.04, 0.07, 0.12, 0.88)
			UIThemeBuilder.style_panel(prompt_card, p_bg, p_border, 2 if desired_mode == 3 else 1, 7, 6)
		prompt_card.visible = true
		_set_label_if_changed(prompt_label, prompt_str)
		prompt_label.add_theme_color_override(
			"font_color",
			Color(0.32, 1.0, 0.72) if is_blackbay_prompt else (UIThemeBuilder.ACCENT_CYAN if is_tech_target else UIThemeBuilder.ACCENT_GOLD)
		)
		sub_hints_label.visible = not (prompt_str.contains("Cất vào túi") or prompt_str.contains("Chui ra khỏi chỗ nấp"))
	else:
		prompt_card.visible = false

	var f_hint: String = _get_action_key_tag("use_utility", "F")
	var q_hint: String = _get_action_key_tag("ping_mark", "Q")
	_set_label_if_changed(sub_hints_label, "[%s] Phụ trợ  |  [%s] Đánh dấu  |  [ESC] Tạm dừng" % [f_hint, q_hint])


func get_hud_panel_rects() -> Dictionary:
	var out: Dictionary = {
		"bottom_left": status_card.get_global_rect(),
		"hotbar": hotbar_card.get_global_rect(),
		"bottom_right_chat": chat_card.get_global_rect(),
		"top_center_wanted": wanted_card.get_global_rect(),
		"top_center_suspicion": suspicion_card.get_global_rect(),
		"top_right_economy": economy_card.get_global_rect(),
	}
	if fps_overlay_card != null and fps_overlay_card.visible:
		out["top_left_fps"] = fps_overlay_card.get_global_rect()
	return out


func set_interaction_prompt(text: String, hold_sec: float = 0.25) -> void:
	_external_prompt_override = text
	_external_prompt_timer = hold_sec


func show_toast(message: String, is_warning: bool = false) -> void:
	if toast_card == null or toast_label == null:
		return
	toast_label.text = message
	var is_positive_ack: bool = (
		not is_warning
		and (message.begins_with("✓") or message.begins_with("Đã ") or message.contains("100%") or message.contains("Cốp xe"))
	)
	var border_col: Color = UIThemeBuilder.ACCENT_RED if is_warning else (UIThemeBuilder.ACCENT_GREEN if is_positive_ack else UIThemeBuilder.ACCENT_GOLD)
	UIThemeBuilder.style_panel(toast_card, Color(0.08, 0.10, 0.16, 0.92), border_col, 1, 6, 7)
	toast_label.modulate = border_col
	toast_card.visible = true
	_toast_timer = 3.0


func show_notification(message: String) -> void:
	var low: String = message.to_lower()
	var is_warn: bool = (
		low.contains("cần ")
		or low.contains("chưa ")
		or low.contains("không ")
		or low.contains("hết ")
		or low.contains("đầy")
		or low.contains("khóa")
		or low.contains("báo động")
		or low.contains("cảnh báo")
		or low.contains("lỗi")
	)
	if message.begins_with("✓") or message.begins_with("Đã ") or message.contains("+$"):
		is_warn = false
	show_toast(message, is_warn)


func post_system_chat(text: String) -> void:
	if chat_log != null:
		chat_log.append_text("[color=#ffd147]%s[/color]\n" % text)
		_chat_fade_timer = CHAT_IDLE_FADE_SECONDS
		_apply_chat_visual_state()


func _on_chat_submitted(raw_text: String) -> void:
	var clean: String = raw_text.strip_edges()
	chat_input.text = ""
	_set_chat_focus(false)
	if clean.is_empty():
		return

	var nm: Node = AutoloadBridge.get_autoload(get_tree(), "NetworkManager")
	if nm != null and nm.has_method("send_chat_message"):
		nm.call("send_chat_message", clean.left(140))
		return

	var sender_name: String = "Trộm #%d" % AutoloadBridge.get_local_peer_id(get_tree())
	_append_chat_message(sender_name, clean.left(140))


func _on_network_chat_received(_sender_peer_id: int, sender_name: String, message: String) -> void:
	_append_chat_message(sender_name, message)


@rpc("any_peer", "call_local", "reliable")
func _rpc_broadcast_chat(sender: String, msg: String) -> void:
	_append_chat_message(sender, msg)


func _append_chat_message(sender: String, msg: String) -> void:
	if chat_log == null:
		return
	var safe_sender: String = sender.replace("[", "(").replace("]", ")")
	var safe_msg: String = msg.replace("[", "(").replace("]", ")")
	chat_log.append_text("[b][color=#47d1ff]%s:[/color][/b] %s\n" % [safe_sender, safe_msg])
	_chat_fade_timer = CHAT_IDLE_FADE_SECONDS
	_apply_chat_visual_state()
