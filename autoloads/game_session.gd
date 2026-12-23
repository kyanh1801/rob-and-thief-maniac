extends Node

# GameSession Autoload ("*res://autoloads/game_session.gd")
# Orchestrates the 3-day Quota cycle (Cycle 1 base = $650), +25% co-op quota scaling,
# loot sale distribution (100% to shared Quota + 20%..40% personal wallet cut),
# Normal Mode Cycle-Start Snapshot vs Hardcore 100% wipe, 21:00->07:00 night clock (~660s),
# early retreat, team wipe, map unlock contribution pool, special map clue tracking,
# 0..3 Wanted Stars, and full Co-op session + van_cargo_manifest synchronization.

signal quota_updated(current_progress: int, target_quota: int)
signal loot_sold(sale_amount: int, payouts_by_peer: Dictionary)
signal day_changed(day_in_cycle: int, cycle_index: int)
signal quota_cycle_passed(new_cycle_index: int, highest_milestone: int)
signal quota_cycle_rewound(cycle_index: int)
signal hardcore_wiped()
signal game_mode_changed(new_mode: int)
signal heist_started(map_id: String)
signal night_clock_updated(formatted_time: String, elapsed_sec: float, duration_sec: float)
signal night_hour_chime(in_game_hour: int)
signal night_ended(reason: String, was_team_wipe: bool)
signal night_summary_ready(summary: Dictionary)
signal team_wiped()
signal wanted_stars_changed(stars: int)
signal wanted_evasion_updated(stars: int, is_evading: bool, remaining_sec: float, total_sec: float)
signal swat_dispatched()
signal map_unlock_contributed(map_id: String, current_pooled: int, unlock_cost: int)
signal map_unlocked(map_id: String)
signal clue_collected(clue_id: String, total_clues: int)
signal hideout_furniture_upgraded(upgrade_id: String, new_level: int, peer_id: int)
signal daily_perk_changed(perk_id: String, used_voucher: bool, peer_id: int)
signal insider_intel_changed(is_active: bool)
signal police_bribe_shield_triggered()
signal bounty_contract_changed(contract_id: String, peer_id: int)
signal tactical_counterplay_recorded(kind: String, total_count: int)
signal armored_truck_breached_recorded(total_count: int)
signal van_upgraded(upgrade_id: String, new_level: int, peer_id: int)
signal blackbay_orders_updated(orders: Array[Dictionary])
signal blackbay_order_fulfilled(order_id: String, item_id: String, payout: int, peer_id: int)
signal hideout_stash_updated(stash_items: Array[Dictionary])
signal spare_key_collected(house_id: String, peer_id: int)
signal house_intel_revealed(house_id: String, intel_data: Dictionary)

enum GameMode {
	NORMAL = 0,
	HARDCORE = 1,
}

const DAYS_PER_CYCLE: int = 3
const BASE_CYCLE_QUOTAS: Array[int] = [650, 1050, 1550, 2200, 3000]
const COOP_EXTRA_PLAYER_QUOTA_BONUS: float = 0.25
const NIGHT_DURATION_REAL_SECONDS: float = 660.0
const MAX_WANTED_STARS: int = 3
const HIDEOUT_BED_COSTS: Array[int] = [180, 320]
const HIDEOUT_CONDITIONING_COSTS: Array[int] = [190, 340]
const VAN_ARMORED_SHELVES_COSTS: Array[int] = [160, 280]
const VAN_FIELD_RADAR_COSTS: Array[int] = [175, 310]
const VAN_QUICK_EXTRACT_COSTS: Array[int] = [150, 270]
const VOUCHER_ARCADE_SPIN_COST: int = 120
const INSIDER_INTEL_COST: int = 80
const DAILY_PERK_IDS: Array[String] = [
	"police_bribe_shield",
	"ghost_soles",
	"golden_fence",
]
const MAX_HIDEOUT_STASH_SLOTS: int = 8
const BLACKBAY_ORDER_COUNT: int = 4
const PURE_GHOST_BONUS_PCT: float = 0.30
const BLACKBAY_CAR_PART_POOL: Array[Dictionary] = [
	{"item_id": "car_v8_engine", "client_vi": "Xưởng Độ Ngầm V8-Apex", "mult": 1.95},
	{"item_id": "car_turbo_kit", "client_vi": "Tay Đua Đêm Đường Đèo", "mult": 1.90},
	{"item_id": "car_ecu_module", "client_vi": "Chợ Đen Chip Xe Sang", "mult": 1.85},
	{"item_id": "car_alloy_wheels", "client_vi": "Gara Mâm Đúc Bến Cảng", "mult": 1.80},
]
const BLACKBAY_VALUABLE_POOL: Array[Dictionary] = [
	{"item_id": "gold_watch", "client_vi": "Nhà Sưu Tập Geneva", "mult": 1.80},
	{"item_id": "luxury_laptop", "client_vi": "Nhóm Môi Giới Dữ Liệu", "mult": 1.85},
	{"item_id": "crypto_wallet", "client_vi": "Sàn Rửa Tiền Lạnh", "mult": 1.95},
	{"item_id": "atm_cash_cassette", "client_vi": "Đầu Nậu Rửa Tiền Mặt", "mult": 1.85},
	{"item_id": "gold_card", "client_vi": " Đường Dây POS Hải Ngoại", "mult": 1.80},
	{"item_id": "black_card", "client_vi": "Trùm Tín Dụng Đen", "mult": 2.00},
	{"item_id": "flat_tv", "client_vi": "Kho Điện Máy Chợ Trời", "mult": 1.75},
	{"item_id": "heavy_safe", "client_vi": "Thợ Cắt Két Phế Liệu", "mult": 1.90},
	{"item_id": "gold_statue", "client_vi": "Phòng Tranh Ngầm Quốc Tế", "mult": 2.00},
	{"item_id": "gold_ring", "client_vi": "Tiệm Kim Hoàn Không Giấy", "mult": 1.75},
]

var game_mode: int = GameMode.NORMAL
var current_cycle_index: int = 0
var highest_quota_milestone_reached: int = 0
var current_day_in_cycle: int = 1
var base_quota_target: int = 650
var current_quota_target: int = 650
var current_quota_progress: int = 0

var is_in_heist_night: bool = false
var active_heist_map_id: String = "hideout"
var night_elapsed_seconds: float = 0.0
var wanted_stars: int = 0
var is_wanted_evading: bool = false
var wanted_cooldown_remaining: float = 0.0
var wanted_cooldown_total: float = 0.0

var unlocked_maps: Dictionary = {
	"hideout": true,
	"suburb_01": true,
}
var map_unlock_contributions: Dictionary = {}
var collected_clues: Dictionary = {}
var van_cargo_manifest: Array[Dictionary] = []

var current_night_stats: Dictionary = {}
var last_night_summary: Dictionary = {}
var has_pending_night_summary: bool = false

var hideout_bed_lv: int = 0
var hideout_conditioning_lv: int = 0
var van_armored_shelves_lv: int = 0
var van_field_radar_lv: int = 0
var van_quick_extract_lv: int = 0
var active_daily_perk: String = ""
var police_bribe_shield_used: bool = false
var has_insider_intel: bool = false
var active_bounty_contract_id: String = ""
var active_bounty_stake_peer_id: int = 1
var active_bounty_stake_escrowed: int = 0
var blackbay_orders: Array[Dictionary] = []
var hideout_stash_items: Array[Dictionary] = []
var collected_house_spare_keys: Dictionary = {}
var collected_car_key_fobs: Dictionary = {}
var revealed_house_intel: Dictionary = {}

var _cycle_start_snapshot: Dictionary = {}
var _clock_broadcast_accum: float = 0.0
var _evasion_broadcast_accum: float = 0.0
var _applying_stealth_bonus_sale: bool = false
var _arcade_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _completed_heist_nights_in_campaign: int = 0
var _pre_heist_smuggled_stolen_counts: Dictionary = {}
var _blackbay_rotation_counter: int = 0


func _init() -> void:
	_arcade_rng.randomize()
	_reset_unlocked_maps_default()
	current_night_stats = _make_fresh_night_stats("suburb_01")
	base_quota_target = get_base_quota_for_cycle(0)
	current_quota_target = compute_target_quota(base_quota_target, 1)
	rotate_blackbay_orders(101)


func _ready() -> void:
	if NetworkManager != null:
		NetworkManager.peer_list_changed.connect(_on_peer_list_changed)
	if NoiseBus != null and not NoiseBus.noise_emitted.is_connected(_on_noise_bus_emitted):
		NoiseBus.noise_emitted.connect(_on_noise_bus_emitted)
	refresh_quota_target()
	save_cycle_start_snapshot()


func _on_noise_bus_emitted(
	_world_pos: Vector3,
	_radius: float,
	source_type: String,
	_source_peer_id: int
) -> void:
	if not is_in_heist_night:
		return
	if NetworkManager != null and not NetworkManager.is_host():
		return
	var s_low: String = source_type.strip_edges().to_lower()
	if s_low in [
		"door_break",
		"door_broken",
		"crowbar_pry",
		"door_crowbar_pry",
		"glass_shatter",
		"window_shatter",
		"atm_loud_pry",
	]:
		record_violence_or_destruction("door_broken", 1)


func _process(delta: float) -> void:
	if not is_in_heist_night:
		return
	if NetworkManager != null and not NetworkManager.is_host():
		return
	advance_night_clock(delta)
	if is_in_heist_night:
		advance_wanted_evasion(delta)


func _on_peer_list_changed(_peers: Array[int]) -> void:
	refresh_quota_target()
	_sync_state_if_host()


func _reset_unlocked_maps_default() -> void:
	unlocked_maps = {
		"hideout": true,
		"suburb_01": true,
	}
	if GameRegistry != null:
		for m_def: MapDef in GameRegistry.get_all_maps():
			if m_def.unlocked_by_default or m_def.is_hideout:
				unlocked_maps[m_def.id] = true


# --- Mode & Campaign Setup ---

func set_game_mode(mode: int) -> void:
	game_mode = GameMode.HARDCORE if mode == GameMode.HARDCORE else GameMode.NORMAL
	game_mode_changed.emit(game_mode)
	_sync_state_if_host()


func is_hardcore_mode() -> bool:
	return game_mode == GameMode.HARDCORE


func start_new_campaign(
	mode: int = GameMode.NORMAL,
	transition_to_hideout: bool = false
) -> void:
	game_mode = GameMode.HARDCORE if mode == GameMode.HARDCORE else GameMode.NORMAL
	current_cycle_index = 0
	highest_quota_milestone_reached = 0
	current_day_in_cycle = 1
	current_quota_progress = 0
	is_in_heist_night = false
	active_heist_map_id = "hideout"
	night_elapsed_seconds = 0.0
	wanted_stars = 0
	is_wanted_evading = false
	wanted_cooldown_remaining = 0.0
	wanted_cooldown_total = 0.0
	_reset_unlocked_maps_default()
	map_unlock_contributions.clear()
	collected_clues.clear()
	van_cargo_manifest.clear()
	current_night_stats = _make_fresh_night_stats("suburb_01")
	last_night_summary = {}
	has_pending_night_summary = false
	hideout_bed_lv = 0
	hideout_conditioning_lv = 0
	van_armored_shelves_lv = 0
	van_field_radar_lv = 0
	van_quick_extract_lv = 0
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false
	active_bounty_contract_id = ""
	active_bounty_stake_peer_id = 1
	active_bounty_stake_escrowed = 0
	hideout_stash_items.clear()
	collected_house_spare_keys.clear()
	collected_car_key_fobs.clear()
	revealed_house_intel.clear()
	_blackbay_rotation_counter = 0
	rotate_blackbay_orders(101)
	_completed_heist_nights_in_campaign = 0
	_pre_heist_smuggled_stolen_counts.clear()

	if PlayerProfileStore != null:
		PlayerProfileStore.reset_all_profiles()

	base_quota_target = get_base_quota_for_cycle(0)
	refresh_quota_target()
	save_cycle_start_snapshot()

	game_mode_changed.emit(game_mode)
	day_changed.emit(current_day_in_cycle, current_cycle_index)
	wanted_stars_changed.emit(wanted_stars)
	wanted_evasion_updated.emit(0, false, 0.0, 0.0)
	hideout_stash_updated.emit(get_hideout_stash_items())
	_sync_state_if_host()

	if transition_to_hideout and NetworkManager != null:
		NetworkManager.request_change_map("hideout")


# --- Quota Math & Loot Sales ---

func get_base_quota_for_cycle(cycle_idx: int) -> int:
	if cycle_idx < 0:
		return BASE_CYCLE_QUOTAS[0]
	if cycle_idx < BASE_CYCLE_QUOTAS.size():
		return BASE_CYCLE_QUOTAS[cycle_idx]
	var extra_cycles: int = cycle_idx - (BASE_CYCLE_QUOTAS.size() - 1)
	return BASE_CYCLE_QUOTAS[BASE_CYCLE_QUOTAS.size() - 1] + extra_cycles * 900


func compute_target_quota(base_quota: int, player_count: int) -> int:
	var extra_players: int = maxi(player_count - 1, 0)
	var multiplier: float = 1.0 + COOP_EXTRA_PLAYER_QUOTA_BONUS * float(extra_players)
	return roundi(float(maxi(base_quota, 0)) * multiplier)


func refresh_quota_target() -> int:
	var p_count: int = 1
	if NetworkManager != null:
		p_count = NetworkManager.get_player_count()
	base_quota_target = get_base_quota_for_cycle(current_cycle_index)
	current_quota_target = compute_target_quota(base_quota_target, p_count)
	quota_updated.emit(current_quota_progress, current_quota_target)
	return current_quota_target


func can_sell_item(item_id: String) -> bool:
	return GameRegistry.is_stolen_loot(item_id)


func process_loot_sale(amount: int) -> Dictionary:
	if amount <= 0:
		return {"sold_value": 0, "quota_progress": current_quota_progress, "payouts": {}}
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_loot_sale.rpc_id(1, amount)
		return {"sold_value": amount, "quota_progress": current_quota_progress, "payouts": {}}

	current_quota_progress += amount
	if is_in_heist_night and not _applying_stealth_bonus_sale:
		record_heist_stat("loot_sold_or_secured_value", float(amount))
		record_heist_stat("items_stolen_count", 1.0)
	var payouts: Dictionary = {}
	var peers: Array[int] = [1]
	if NetworkManager != null:
		peers = NetworkManager.get_connected_peers()

	for pid: int in peers:
		var cut_pct: float = 0.20
		if PlayerProfileStore != null:
			cut_pct = PlayerProfileStore.get_cut_percent(pid)
		var payout: int = roundi(float(amount) * cut_pct)
		if PlayerProfileStore != null:
			PlayerProfileStore.add_wallet_cash(pid, payout)
		payouts[pid] = payout

	quota_updated.emit(current_quota_progress, current_quota_target)
	loot_sold.emit(amount, payouts.duplicate())
	_sync_state_if_host()
	return {
		"sold_value": amount,
		"quota_progress": current_quota_progress,
		"payouts": payouts,
	}


func process_loot_batch_sale(total_loot_value: int) -> Dictionary:
	return process_loot_sale(total_loot_value)


func sell_stolen_item_ids(item_ids: Array[String]) -> int:
	if NetworkManager != null and not NetworkManager.is_host():
		var est_val: int = 0
		for item_id: String in item_ids:
			var d: ItemDef = GameRegistry.get_item(item_id)
			if d != null and d.is_stolen_loot:
				est_val += maxi(d.base_value, 0)
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_sell_item_ids.rpc_id(1, item_ids)
		return est_val

	var total_val: int = 0
	for item_id: String in item_ids:
		var def: ItemDef = GameRegistry.get_item(item_id)
		if def == null or not def.is_stolen_loot:
			continue
		if not def.special_clue_tag.is_empty():
			register_collected_clue(def.special_clue_tag)
		total_val += maxi(def.base_value, 0)
	if total_val > 0:
		process_loot_sale(total_val)
	return total_val


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_loot_sale(amount: int) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		process_loot_sale(amount)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_sell_item_ids(item_ids: Array) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var typed_ids: Array[String] = []
	for x: Variant in item_ids:
		typed_ids.append(String(x))
	sell_stolen_item_ids(typed_ids)


# --- Normal Mode Cycle-Start Snapshot vs Hardcore 100% Full Wipe ---

func save_cycle_start_snapshot() -> void:
	var profiles_snap: Dictionary = {}
	if PlayerProfileStore != null:
		profiles_snap = PlayerProfileStore.export_all_profiles_snapshot()
	_cycle_start_snapshot = {
		"cycle_index": current_cycle_index,
		"highest_quota_milestone_reached": highest_quota_milestone_reached,
		"base_quota_target": base_quota_target,
		"unlocked_maps": unlocked_maps.duplicate(true),
		"map_unlock_contributions": map_unlock_contributions.duplicate(true),
		"collected_clues": collected_clues.duplicate(true),
		"van_cargo_manifest": van_cargo_manifest.duplicate(true),
		"hideout_bed_lv": hideout_bed_lv,
		"hideout_conditioning_lv": hideout_conditioning_lv,
		"van_armored_shelves_lv": van_armored_shelves_lv,
		"van_field_radar_lv": van_field_radar_lv,
		"van_quick_extract_lv": van_quick_extract_lv,
		"hideout_stash_items": hideout_stash_items.duplicate(true),
		"blackbay_orders": blackbay_orders.duplicate(true),
		"profiles_snapshot": profiles_snap,
	}


func get_cycle_start_snapshot() -> Dictionary:
	return _cycle_start_snapshot.duplicate(true)


func rewind_to_cycle_start_snapshot() -> void:
	if _cycle_start_snapshot.is_empty():
		save_cycle_start_snapshot()

	current_cycle_index = int(_cycle_start_snapshot.get("cycle_index", current_cycle_index))
	highest_quota_milestone_reached = int(
		_cycle_start_snapshot.get("highest_quota_milestone_reached", highest_quota_milestone_reached)
	)
	current_day_in_cycle = 1
	current_quota_progress = 0
	is_in_heist_night = false
	wanted_stars = 0
	is_wanted_evading = false
	wanted_cooldown_remaining = 0.0
	wanted_cooldown_total = 0.0
	night_elapsed_seconds = 0.0

	unlocked_maps = (_cycle_start_snapshot.get("unlocked_maps", unlocked_maps) as Dictionary).duplicate(true)
	map_unlock_contributions = (
		_cycle_start_snapshot.get("map_unlock_contributions", {}) as Dictionary
	).duplicate(true)
	collected_clues = (_cycle_start_snapshot.get("collected_clues", {}) as Dictionary).duplicate(true)
	hideout_bed_lv = clampi(int(_cycle_start_snapshot.get("hideout_bed_lv", 0)), 0, 2)
	hideout_conditioning_lv = clampi(int(_cycle_start_snapshot.get("hideout_conditioning_lv", 0)), 0, 2)
	van_armored_shelves_lv = clampi(int(_cycle_start_snapshot.get("van_armored_shelves_lv", 0)), 0, 2)
	van_field_radar_lv = clampi(int(_cycle_start_snapshot.get("van_field_radar_lv", 0)), 0, 2)
	van_quick_extract_lv = clampi(int(_cycle_start_snapshot.get("van_quick_extract_lv", 0)), 0, 2)
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false
	active_bounty_contract_id = ""
	active_bounty_stake_peer_id = 1
	active_bounty_stake_escrowed = 0
	_completed_heist_nights_in_campaign = 0
	_pre_heist_smuggled_stolen_counts.clear()

	var saved_van: Array = _cycle_start_snapshot.get("van_cargo_manifest", []) as Array
	var typed_van: Array[Dictionary] = []
	for entry: Variant in saved_van:
		if entry is Dictionary:
			typed_van.append((entry as Dictionary).duplicate(true))
	van_cargo_manifest = typed_van

	var saved_stash: Array = _cycle_start_snapshot.get("hideout_stash_items", []) as Array
	var typed_stash: Array[Dictionary] = []
	for s_entry: Variant in saved_stash:
		if s_entry is Dictionary and typed_stash.size() < MAX_HIDEOUT_STASH_SLOTS:
			var norm_s: Dictionary = _normalize_stash_entry_dict(s_entry as Dictionary)
			if not norm_s.is_empty():
				typed_stash.append(norm_s)
	hideout_stash_items = typed_stash
	collected_house_spare_keys.clear()
	collected_car_key_fobs.clear()
	revealed_house_intel.clear()
	rotate_blackbay_orders()

	if PlayerProfileStore != null:
		var prof_snap: Dictionary = _cycle_start_snapshot.get("profiles_snapshot", {}) as Dictionary
		PlayerProfileStore.restore_all_profiles_snapshot(prof_snap)

	refresh_quota_target()
	day_changed.emit(current_day_in_cycle, current_cycle_index)
	wanted_stars_changed.emit(wanted_stars)
	wanted_evasion_updated.emit(0, false, 0.0, 0.0)
	hideout_stash_updated.emit(get_hideout_stash_items())
	quota_cycle_rewound.emit(current_cycle_index)
	_sync_state_if_host()


func perform_hardcore_full_wipe() -> void:
	current_cycle_index = 0
	highest_quota_milestone_reached = 0
	current_day_in_cycle = 1
	current_quota_progress = 0
	is_in_heist_night = false
	active_heist_map_id = "hideout"
	night_elapsed_seconds = 0.0
	wanted_stars = 0
	is_wanted_evading = false
	wanted_cooldown_remaining = 0.0
	wanted_cooldown_total = 0.0
	_reset_unlocked_maps_default()
	map_unlock_contributions.clear()
	collected_clues.clear()
	van_cargo_manifest.clear()
	current_night_stats = _make_fresh_night_stats("suburb_01")
	last_night_summary = {}
	has_pending_night_summary = false
	hideout_bed_lv = 0
	hideout_conditioning_lv = 0
	van_armored_shelves_lv = 0
	van_field_radar_lv = 0
	van_quick_extract_lv = 0
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false
	active_bounty_contract_id = ""
	active_bounty_stake_peer_id = 1
	active_bounty_stake_escrowed = 0
	hideout_stash_items.clear()
	collected_house_spare_keys.clear()
	collected_car_key_fobs.clear()
	revealed_house_intel.clear()
	_blackbay_rotation_counter = 0
	rotate_blackbay_orders(101)
	_completed_heist_nights_in_campaign = 0
	_pre_heist_smuggled_stolen_counts.clear()

	if PlayerProfileStore != null:
		PlayerProfileStore.reset_all_profiles()

	refresh_quota_target()
	save_cycle_start_snapshot()
	day_changed.emit(current_day_in_cycle, current_cycle_index)
	wanted_stars_changed.emit(wanted_stars)
	wanted_evasion_updated.emit(0, false, 0.0, 0.0)
	hideout_stash_updated.emit(get_hideout_stash_items())
	hardcore_wiped.emit()
	_sync_state_if_host()


func complete_day_and_evaluate_quota() -> String:
	if current_day_in_cycle < DAYS_PER_CYCLE:
		current_day_in_cycle += 1
		rotate_blackbay_orders()
		day_changed.emit(current_day_in_cycle, current_cycle_index)
		_sync_state_if_host()
		return "next_day"

	if current_quota_progress >= current_quota_target:
		highest_quota_milestone_reached = maxi(highest_quota_milestone_reached, current_cycle_index + 1)
		current_cycle_index += 1
		current_day_in_cycle = 1
		current_quota_progress = 0
		rotate_blackbay_orders()
		refresh_quota_target()
		save_cycle_start_snapshot()
		day_changed.emit(current_day_in_cycle, current_cycle_index)
		quota_cycle_passed.emit(current_cycle_index, highest_quota_milestone_reached)
		_sync_state_if_host()
		return "quota_passed"

	if game_mode == GameMode.HARDCORE:
		perform_hardcore_full_wipe()
		return "hardcore_wiped"

	rewind_to_cycle_start_snapshot()
	return "normal_rewound"


# --- Night Clock (21:00 -> 07:00 ~660s), Early Retreat & Team Wipe ---

func start_heist_night(map_id: String = "suburb_01") -> bool:
	var map_def: MapDef = GameRegistry.get_map(map_id)
	if map_def == null or map_def.is_hideout:
		return false
	if not is_map_unlocked(map_id):
		return false
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_start_heist_night.rpc_id(1, map_id)
		return true

	mark_all_van_cargo_pre_heist()
	var tree_pre: SceneTree = _get_active_scene_tree()
	var launching_from_hideout_scene: bool = (
		tree_pre != null and not tree_pre.get_nodes_in_group("hideout_map").is_empty()
	)
	_pre_heist_smuggled_stolen_counts.clear()
	if PlayerProfileStore != null and (_completed_heist_nights_in_campaign > 0 or launching_from_hideout_scene):
		PlayerProfileStore.mark_all_peer_loot_pre_heist()
		_snapshot_pre_heist_smuggled_stolen_items()

	is_in_heist_night = true
	active_heist_map_id = map_id
	night_elapsed_seconds = 0.0
	_clock_broadcast_accum = 0.0
	collected_house_spare_keys.clear()
	collected_car_key_fobs.clear()
	revealed_house_intel.clear()
	current_night_stats = _make_fresh_night_stats(map_id)
	has_pending_night_summary = false
	if van_field_radar_lv >= 2 and not has_insider_intel:
		has_insider_intel = true
		insider_intel_changed.emit(true)
	set_wanted_stars(0)

	heist_started.emit(map_id)
	night_clock_updated.emit(get_formatted_clock(), night_elapsed_seconds, NIGHT_DURATION_REAL_SECONDS)
	_sync_state_if_host()

	if NetworkManager != null and NetworkManager.is_host():
		NetworkManager.request_change_map(map_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_start_heist_night(map_id: String) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		start_heist_night(map_id)


func advance_night_clock(delta_sec: float) -> void:
	if not is_in_heist_night or delta_sec <= 0.0:
		return
	var prev_hour_idx: int = _get_night_hour_index_from_elapsed(night_elapsed_seconds)
	night_elapsed_seconds = minf(night_elapsed_seconds + delta_sec, NIGHT_DURATION_REAL_SECONDS)
	var new_hour_idx: int = _get_night_hour_index_from_elapsed(night_elapsed_seconds)
	_clock_broadcast_accum += delta_sec
	var clock_str: String = get_formatted_clock()
	night_clock_updated.emit(clock_str, night_elapsed_seconds, NIGHT_DURATION_REAL_SECONDS)
	_emit_crossed_hour_chimes(prev_hour_idx, new_hour_idx)

	if _clock_broadcast_accum >= 1.0:
		_clock_broadcast_accum = 0.0
		_broadcast_clock_if_host()

	if is_in_heist_night and night_elapsed_seconds >= NIGHT_DURATION_REAL_SECONDS:
		trigger_morning_auto_return()


func _get_night_hour_index_from_elapsed(elapsed_sec: float) -> int:
	var progress: float = clampf(elapsed_sec / NIGHT_DURATION_REAL_SECONDS, 0.0, 1.0)
	if progress >= 1.0:
		return 10
	var total_minutes: int = int(floor(progress * 600.0 + 0.0001))
	return clampi(total_minutes / 60, 0, 10)


func _emit_crossed_hour_chimes(prev_hour_idx: int, new_hour_idx: int) -> void:
	var start_idx: int = clampi(prev_hour_idx, 0, 10)
	var end_idx: int = mini(clampi(new_hour_idx, 0, 10), 9)
	if end_idx <= start_idx:
		return
	for idx: int in range(start_idx + 1, end_idx + 1):
		var chime_hour: int = (21 + idx) % 24
		night_hour_chime.emit(chime_hour)


func get_current_night_hour() -> int:
	var hour_idx: int = _get_night_hour_index_from_elapsed(night_elapsed_seconds)
	return (21 + hour_idx) % 24


func get_formatted_clock() -> String:
	var progress: float = clampf(night_elapsed_seconds / NIGHT_DURATION_REAL_SECONDS, 0.0, 1.0)
	var total_minutes: int = int(floor(progress * 600.0 + 0.0001))
	var hour_24: int = (21 + (total_minutes / 60)) % 24
	var minute_60: int = total_minutes % 60
	if progress >= 1.0:
		hour_24 = 7
		minute_60 = 0
	return "%02d:%02d" % [hour_24, minute_60]


func get_night_progress_ratio() -> float:
	return clampf(night_elapsed_seconds / NIGHT_DURATION_REAL_SECONDS, 0.0, 1.0)


func trigger_early_retreat() -> void:
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_early_retreat.rpc_id(1)
		return
	_finish_heist_and_return_to_hideout("early_retreat", false)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_early_retreat() -> void:
	if NetworkManager != null and NetworkManager.is_host():
		trigger_early_retreat()


func trigger_morning_auto_return() -> void:
	if NetworkManager != null and not NetworkManager.is_host():
		return
	_finish_heist_and_return_to_hideout("morning_0700", false)


func trigger_team_wipe() -> void:
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_team_wipe.rpc_id(1)
		return
	wipe_stolen_van_cargo_manifest()
	if PlayerProfileStore != null:
		var wipe_peers: Array[int] = [1]
		if NetworkManager != null:
			wipe_peers = NetworkManager.get_connected_peers()
		for w_pid: int in wipe_peers:
			PlayerProfileStore.clear_duffle_items(w_pid)
			PlayerProfileStore.clear_carried_item_meta(w_pid)
	if is_inside_tree():
		get_tree().call_group("team_van", "on_team_wipe")
	team_wiped.emit()
	_finish_heist_and_return_to_hideout("team_wipe", true)


func on_team_wipe() -> void:
	trigger_team_wipe()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_team_wipe() -> void:
	if NetworkManager != null and NetworkManager.is_host():
		trigger_team_wipe()


func end_heist_night(reason: String = "early_retreat", was_team_wipe: bool = false) -> Dictionary:
	_finish_heist_and_return_to_hideout(reason, was_team_wipe)
	return last_night_summary.duplicate(true)


func _finish_heist_and_return_to_hideout(reason: String, was_team_wipe: bool) -> void:
	var completed_map_id: String = active_heist_map_id
	is_in_heist_night = false
	active_heist_map_id = "hideout"
	set_wanted_stars(0)

	if is_inside_tree():
		get_tree().call_group("police_station", "on_night_ended", reason)
		get_tree().call_group("evidence_table", "on_night_ended", reason)

	_finalize_night_summary(completed_map_id, reason, was_team_wipe)
	_completed_heist_nights_in_campaign += 1
	if not was_team_wipe:
		mark_all_van_cargo_pre_heist()
		_stamp_live_van_cargo_counted_prior_night()
		if PlayerProfileStore != null:
			PlayerProfileStore.mark_all_peer_loot_pre_heist()

	var had_perk: bool = not active_daily_perk.is_empty()
	var had_intel: bool = has_insider_intel
	var had_contract: bool = not active_bounty_contract_id.is_empty()
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false
	active_bounty_contract_id = ""
	active_bounty_stake_peer_id = 1
	active_bounty_stake_escrowed = 0
	collected_house_spare_keys.clear()
	collected_car_key_fobs.clear()
	revealed_house_intel.clear()
	if had_perk:
		daily_perk_changed.emit("", false, 1)
	if had_intel:
		insider_intel_changed.emit(false)
	if had_contract:
		bounty_contract_changed.emit("", 1)

	night_ended.emit(reason, was_team_wipe)
	complete_day_and_evaluate_quota()
	last_night_summary["quota_progress"] = current_quota_progress
	last_night_summary["quota_target"] = current_quota_target
	night_summary_ready.emit(last_night_summary.duplicate(true))
	_broadcast_night_summary_if_host()

	if NetworkManager != null and NetworkManager.is_host():
		NetworkManager.request_change_map("hideout")


# --- Dark-Room Vision Helper & Night Summary Telemetry ---

func get_vision_light_multiplier_at(world_pos: Vector3) -> float:
	var tree: SceneTree = _get_active_scene_tree()
	if tree == null:
		return 1.0
	for node: Node in tree.get_nodes_in_group("room_light_controller"):
		if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if node.has_method("is_point_in_dark_zone") and bool(node.call("is_point_in_dark_zone", world_pos)):
			return 0.70
	return 1.0


func _make_fresh_night_stats(map_id: String = "suburb_01") -> Dictionary:
	return {
		"map_id": map_id,
		"loot_sold_or_secured_value": 0,
		"items_stolen_count": 0,
		"times_spotted": 0,
		"max_wanted_stars": 0,
		"doors_lockpicked": 0,
		"safes_cracked": 0,
		"ac_gas_used": 0,
		"tactical_counterplays": 0,
		"tactical_counterplay_kinds": [],
		"armored_trucks_breached": 0,
		"npcs_knocked_out": 0,
		"npcs_eliminated": 0,
		"doors_broken": 0,
		"pickpockets_succeeded": 0,
		"atms_skimmed": 0,
		"cars_stripped": 0,
		"condition_sum": 0.0,
		"condition_count": 0,
	}


func record_armored_truck_breached(amount: int = 1) -> int:
	var step_amt: int = maxi(amount, 1)
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_record_armored_truck_breached.rpc_id(1, step_amt)
		return get_armored_trucks_breached_count() + step_amt
	if current_night_stats.is_empty():
		current_night_stats = _make_fresh_night_stats(active_heist_map_id)
	var next_cnt: int = maxi(int(current_night_stats.get("armored_trucks_breached", 0)) + step_amt, 1)
	current_night_stats["armored_trucks_breached"] = next_cnt
	armored_truck_breached_recorded.emit(next_cnt)
	return next_cnt


@rpc("any_peer", "call_remote", "reliable")
func _rpc_record_armored_truck_breached(amount: int) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		record_armored_truck_breached(amount)


func get_armored_trucks_breached_count() -> int:
	return maxi(int(current_night_stats.get("armored_trucks_breached", 0)), 0)


func record_tactical_counterplay(kind: String = "generic") -> int:
	var clean_kind: String = kind.strip_edges() if not kind.strip_edges().is_empty() else "generic"
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_record_tactical_counterplay.rpc_id(1, clean_kind)
		return get_tactical_counterplay_count() + 1
	if current_night_stats.is_empty():
		current_night_stats = _make_fresh_night_stats(active_heist_map_id)
	var next_cnt: int = maxi(int(current_night_stats.get("tactical_counterplays", 0)) + 1, 1)
	current_night_stats["tactical_counterplays"] = next_cnt
	var kinds_arr: Array = (
		current_night_stats.get("tactical_counterplay_kinds", []) as Array
		if current_night_stats.get("tactical_counterplay_kinds") is Array
		else []
	)
	kinds_arr.append(clean_kind)
	current_night_stats["tactical_counterplay_kinds"] = kinds_arr
	tactical_counterplay_recorded.emit(clean_kind, next_cnt)
	return next_cnt


@rpc("any_peer", "call_remote", "reliable")
func _rpc_record_tactical_counterplay(kind: String) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		record_tactical_counterplay(kind)


func get_tactical_counterplay_count() -> int:
	return maxi(int(current_night_stats.get("tactical_counterplays", 0)), 0)


func _normalize_heist_stat_key(stat_key: String) -> String:
	var k: String = stat_key.strip_edges()
	if k in ["npc_ko", "knockout", "dog_ko", "npc_knocked_out"]:
		return "npcs_knocked_out"
	if k in ["npc_killed", "kill", "lethal", "eliminate", "npc_eliminated"]:
		return "npcs_eliminated"
	if k in ["door_broken", "window_shattered", "loud_pry", "breakable_door_broken"]:
		return "doors_broken"
	if k in ["pickpocket", "pickpocket_succeeded", "pickpockets_completed"]:
		return "pickpockets_succeeded"
	if k in ["atm_skimmed", "street_atm_skimmed", "atm_skims_completed"]:
		return "atms_skimmed"
	if k in ["car_stripped", "chop_shop_stripped", "car_strips_completed"]:
		return "cars_stripped"
	return k


func record_violence_or_destruction(kind: String, amount: int = 1) -> void:
	var norm_key: String = _normalize_heist_stat_key(kind)
	if norm_key.is_empty():
		return
	record_heist_stat(norm_key, float(maxi(amount, 1)))


func is_current_night_pure_ghost_eligible() -> bool:
	if current_night_stats.is_empty():
		return true
	return (
		int(current_night_stats.get("times_spotted", 0)) == 0
		and int(current_night_stats.get("max_wanted_stars", 0)) == 0
		and int(current_night_stats.get("npcs_knocked_out", 0)) == 0
		and int(current_night_stats.get("npcs_eliminated", 0)) == 0
		and int(current_night_stats.get("doors_broken", 0)) == 0
		and int(current_night_stats.get("armored_trucks_breached", 0)) == 0
	)


func record_heist_stat(stat_key: String, delta_amount: float = 1.0) -> void:
	var norm_key: String = _normalize_heist_stat_key(stat_key)
	if norm_key.is_empty():
		return
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_record_heist_stat.rpc_id(1, norm_key, delta_amount)
		return
	if current_night_stats.is_empty():
		current_night_stats = _make_fresh_night_stats(active_heist_map_id)
	if norm_key == "condition_sum":
		current_night_stats["condition_sum"] = maxf(
			float(current_night_stats.get("condition_sum", 0.0)) + delta_amount,
			0.0
		)
	elif norm_key == "max_wanted_stars":
		current_night_stats["max_wanted_stars"] = maxi(
			int(current_night_stats.get("max_wanted_stars", 0)),
			int(round(delta_amount))
		)
	else:
		current_night_stats[norm_key] = maxi(
			int(current_night_stats.get(norm_key, 0)) + int(round(delta_amount)),
			0
		)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_record_heist_stat(stat_key: String, delta_amount: float) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		record_heist_stat(stat_key, delta_amount)


func record_item_condition_sample(cond_pct: float) -> void:
	var clamped_cond: float = clampf(cond_pct, 0.0, 100.0)
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_record_condition_sample.rpc_id(1, clamped_cond)
		return
	if current_night_stats.is_empty():
		current_night_stats = _make_fresh_night_stats(active_heist_map_id)
	current_night_stats["condition_sum"] = float(current_night_stats.get("condition_sum", 0.0)) + clamped_cond
	current_night_stats["condition_count"] = int(current_night_stats.get("condition_count", 0)) + 1


@rpc("any_peer", "call_remote", "reliable")
func _rpc_record_condition_sample(cond_pct: float) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		record_item_condition_sample(cond_pct)


func compute_star_rating(summary: Dictionary) -> String:
	if bool(summary.get("was_team_wipe", false)):
		return "F"
	var spotted: int = int(summary.get("times_spotted", 0))
	var max_stars: int = int(summary.get("max_wanted_stars", 0))
	var avg_cond: float = float(summary.get("avg_condition_pct", 100.0))
	var items_cnt: int = int(summary.get("items_stolen_count", 0))
	var loot_val: int = int(summary.get("loot_sold_or_secured_value", 0))

	if items_cnt <= 0 and loot_val <= 0:
		if spotted == 0 and max_stars == 0:
			return "B"
		return "C"
	if spotted == 0 and max_stars == 0 and avg_cond >= 90.0:
		return "S"
	if spotted <= 1 and max_stars <= 1 and avg_cond >= 75.0:
		return "A"
	if max_stars <= 2 and avg_cond >= 50.0:
		return "B"
	return "C"


func _snapshot_pre_heist_smuggled_stolen_items() -> void:
	_pre_heist_smuggled_stolen_counts.clear()
	if PlayerProfileStore != null:
		var peers: Array[int] = [1]
		if NetworkManager != null:
			peers = NetworkManager.get_connected_peers()
		for pid: int in peers:
			for s_id: String in PlayerProfileStore.get_hotbar_items(pid):
				if not s_id.is_empty() and GameRegistry.is_stolen_loot(s_id):
					_pre_heist_smuggled_stolen_counts[s_id] = int(_pre_heist_smuggled_stolen_counts.get(s_id, 0)) + 1
			for d_entry: Dictionary in PlayerProfileStore.get_duffle_items(pid):
				var d_id: String = String(d_entry.get("item_id", ""))
				if not d_id.is_empty() and GameRegistry.is_stolen_loot(d_id):
					_pre_heist_smuggled_stolen_counts[d_id] = int(_pre_heist_smuggled_stolen_counts.get(d_id, 0)) + 1
	for v_entry: Dictionary in van_cargo_manifest:
		var v_id: String = String(v_entry.get("item_id", ""))
		if not v_id.is_empty() and GameRegistry.is_stolen_loot(v_id):
			_pre_heist_smuggled_stolen_counts[v_id] = int(_pre_heist_smuggled_stolen_counts.get(v_id, 0)) + 1


func _collect_unsold_extracted_stolen_loot() -> Dictionary:
	var extra_items: int = 0
	var extra_value: int = 0
	var extra_cond_sum: float = 0.0
	var extra_cond_count: int = 0
	var seen_instance_ids: Dictionary = {}
	var found_live_heist_van: bool = false
	var flagged_prior_counts: Dictionary = {}
	var unflagged_entries: Array[Dictionary] = []

	var tree: SceneTree = _get_active_scene_tree()
	if tree != null:
		for van_node: Node in tree.get_nodes_in_group("team_van"):
			if van_node == null or not is_instance_valid(van_node) or van_node.is_queued_for_deletion():
				continue
			if "is_in_hideout" in van_node and bool(van_node.get("is_in_hideout")):
				continue
			if not van_node.has_method("get_cargo_items"):
				continue
			found_live_heist_van = true
			var cargo_list: Array = van_node.call("get_cargo_items") as Array
			for item_var: Variant in cargo_list:
				if not (item_var is Object):
					continue
				var item_obj: Object = item_var as Object
				if item_obj == null or not is_instance_valid(item_obj):
					continue
				if item_obj is Node and (item_obj as Node).is_queued_for_deletion():
					continue
				var inst_id: int = item_obj.get_instance_id()
				if seen_instance_ids.has(inst_id):
					continue
				if "is_sold_or_consumed" in item_obj and bool(item_obj.get("is_sold_or_consumed")):
					continue
				var item_id_str: String = String(item_obj.get("item_id")) if "item_id" in item_obj else ""
				var pre_heist: bool = (
					("brought_before_heist" in item_obj and bool(item_obj.get("brought_before_heist")))
					or ("prior_night_extracted" in item_obj and bool(item_obj.get("prior_night_extracted")))
					or ("stashed_from_prior_night" in item_obj and bool(item_obj.get("stashed_from_prior_night")))
					or (item_obj.has_meta("prior_night_extracted") and bool(item_obj.get_meta("prior_night_extracted")))
					or (item_obj.has_meta("stashed_from_prior_night") and bool(item_obj.get_meta("stashed_from_prior_night")))
				)
				var counted_prior_night: bool = (
					item_obj.has_meta("counted_in_prior_night")
					and bool(item_obj.get_meta("counted_in_prior_night"))
				)
				var bag_payload: Array = []
				if "carried_duffle_payload" in item_obj and item_obj.get("carried_duffle_payload") is Array:
					bag_payload = item_obj.get("carried_duffle_payload") as Array
				elif item_obj.has_meta("carried_duffle_payload") and item_obj.get_meta("carried_duffle_payload") is Array:
					bag_payload = item_obj.get_meta("carried_duffle_payload") as Array
				if not bag_payload.is_empty():
					seen_instance_ids[inst_id] = true
					for p_var: Variant in bag_payload:
						if not (p_var is Dictionary):
							continue
						var p_dict: Dictionary = p_var as Dictionary
						var p_id: String = String(p_dict.get("item_id", ""))
						if p_id.is_empty() or not GameRegistry.is_stolen_loot(p_id):
							continue
						var p_prior: bool = (
							counted_prior_night
							or bool(p_dict.get("brought_before_heist", false))
							or bool(p_dict.get("prior_night_extracted", false))
							or bool(p_dict.get("stashed_from_prior_night", false))
						)
						if p_prior:
							flagged_prior_counts[p_id] = int(flagged_prior_counts.get(p_id, 0)) + 1
							continue
						var p_cond: float = clampf(float(p_dict.get("condition_pct", 100.0)), 25.0, 100.0)
						var p_boosted: bool = bool(p_dict.get("is_decoded_boosted", false))
						unflagged_entries.append({
							"item_id": p_id,
							"val": GameRegistry.compute_effective_loot_value(p_id, p_cond, p_boosted),
							"cond": p_cond,
						})
					continue

				var is_stolen: bool = (
					bool(item_obj.get("is_stolen_loot"))
					if "is_stolen_loot" in item_obj
					else GameRegistry.is_stolen_loot(item_id_str)
				)
				if not is_stolen:
					continue
				seen_instance_ids[inst_id] = true
				if pre_heist or counted_prior_night:
					flagged_prior_counts[item_id_str] = int(flagged_prior_counts.get(item_id_str, 0)) + 1
					continue

				var cond_pct: float = 100.0
				if "condition_pct" in item_obj:
					cond_pct = clampf(float(item_obj.get("condition_pct")), 25.0, 100.0)
				var is_boosted_obj: bool = (
					bool(item_obj.get("is_decoded_boosted"))
					if "is_decoded_boosted" in item_obj
					else false
				)
				var eff_val: int = 0
				if item_obj.has_method("get_effective_value"):
					eff_val = maxi(int(item_obj.call("get_effective_value")), 0)
				else:
					eff_val = GameRegistry.compute_effective_loot_value(item_id_str, cond_pct, is_boosted_obj)
				unflagged_entries.append({
					"item_id": item_id_str,
					"val": eff_val,
					"cond": cond_pct,
				})

	if not found_live_heist_van and not van_cargo_manifest.is_empty():
		for entry: Dictionary in van_cargo_manifest:
			var m_item_id: String = String(entry.get("item_id", ""))
			var m_pre_heist: bool = (
				bool(entry.get("brought_before_heist", false))
				or bool(entry.get("prior_night_extracted", false))
				or bool(entry.get("stashed_from_prior_night", false))
			)
			var m_stolen: bool = bool(entry.get("is_stolen_loot", GameRegistry.is_stolen_loot(m_item_id)))
			if not m_stolen:
				continue
			if m_pre_heist:
				flagged_prior_counts[m_item_id] = int(flagged_prior_counts.get(m_item_id, 0)) + 1
				continue
			var m_cond: float = clampf(float(entry.get("condition_pct", 100.0)), 25.0, 100.0)
			var m_boosted: bool = bool(entry.get("is_decoded_boosted", false))
			var m_val: int = 0
			if entry.has("effective_value"):
				m_val = maxi(int(entry.get("effective_value", 0)), 0)
			else:
				m_val = GameRegistry.compute_effective_loot_value(m_item_id, m_cond, m_boosted)
			unflagged_entries.append({
				"item_id": m_item_id,
				"val": m_val,
				"cond": m_cond,
			})

	if PlayerProfileStore != null:
		var peers: Array[int] = [1]
		if NetworkManager != null:
			peers = NetworkManager.get_connected_peers()
		for pid: int in peers:
			var hb_items: Array[String] = PlayerProfileStore.get_hotbar_items(pid)
			for slot_idx: int in range(hb_items.size()):
				var slot_id: String = hb_items[slot_idx]
				if slot_id.is_empty() or not GameRegistry.is_stolen_loot(slot_id):
					continue
				var slot_meta: Dictionary = PlayerProfileStore.get_hotbar_slot_meta(pid, slot_idx)
				if (
					bool(slot_meta.get("brought_before_heist", false))
					or bool(slot_meta.get("prior_night_extracted", false))
					or bool(slot_meta.get("stashed_from_prior_night", false))
				):
					flagged_prior_counts[slot_id] = int(flagged_prior_counts.get(slot_id, 0)) + 1
					continue
				var hb_cond: float = clampf(float(slot_meta.get("condition_pct", 100.0)), 25.0, 100.0)
				var hb_boosted: bool = bool(slot_meta.get("is_decoded_boosted", false))
				var hb_val: int = GameRegistry.compute_effective_loot_value(slot_id, hb_cond, hb_boosted)
				unflagged_entries.append({
					"item_id": slot_id,
					"val": hb_val,
					"cond": hb_cond,
				})
			var duffle_list: Array[Dictionary] = PlayerProfileStore.get_duffle_items(pid)
			for d_entry: Dictionary in duffle_list:
				var d_id: String = String(d_entry.get("item_id", ""))
				if d_id.is_empty() or not GameRegistry.is_stolen_loot(d_id):
					continue
				if (
					bool(d_entry.get("brought_before_heist", false))
					or bool(d_entry.get("prior_night_extracted", false))
					or bool(d_entry.get("stashed_from_prior_night", false))
				):
					flagged_prior_counts[d_id] = int(flagged_prior_counts.get(d_id, 0)) + 1
					continue
				var d_cond: float = clampf(float(d_entry.get("condition_pct", 100.0)), 25.0, 100.0)
				var d_boosted: bool = bool(d_entry.get("is_decoded_boosted", false))
				var d_val: int = GameRegistry.compute_effective_loot_value(d_id, d_cond, d_boosted)
				unflagged_entries.append({
					"item_id": d_id,
					"val": d_val,
					"cond": d_cond,
				})

	var laundered_debt_by_id: Dictionary = {}
	for sm_key: Variant in _pre_heist_smuggled_stolen_counts.keys():
		var sm_id: String = String(sm_key)
		var entered_cnt: int = int(_pre_heist_smuggled_stolen_counts[sm_key])
		var still_flagged: int = int(flagged_prior_counts.get(sm_id, 0))
		var missing_flagged: int = maxi(entered_cnt - still_flagged, 0)
		if missing_flagged > 0:
			laundered_debt_by_id[sm_id] = missing_flagged

	for u_entry: Dictionary in unflagged_entries:
		var u_id: String = String(u_entry.get("item_id", ""))
		var debt: int = int(laundered_debt_by_id.get(u_id, 0))
		if debt > 0:
			laundered_debt_by_id[u_id] = debt - 1
			continue
		extra_items += 1
		extra_value += int(u_entry.get("val", 0))
		extra_cond_sum += float(u_entry.get("cond", 100.0))
		extra_cond_count += 1

	return {
		"items_count": extra_items,
		"loot_value": extra_value,
		"cond_sum": extra_cond_sum,
		"cond_count": extra_cond_count,
	}


func _finalize_night_summary(completed_map_id: String, reason: String, was_team_wipe: bool) -> void:
	if current_night_stats.is_empty():
		current_night_stats = _make_fresh_night_stats(completed_map_id)

	var cond_cnt: int = int(current_night_stats.get("condition_count", 0))
	var cond_sum: float = float(current_night_stats.get("condition_sum", 0.0))
	var items_cnt: int = int(current_night_stats.get("items_stolen_count", 0))
	var loot_val: int = int(current_night_stats.get("loot_sold_or_secured_value", 0))

	if not was_team_wipe:
		var extracted: Dictionary = _collect_unsold_extracted_stolen_loot()
		items_cnt += int(extracted.get("items_count", 0))
		loot_val += int(extracted.get("loot_value", 0))
		cond_sum += float(extracted.get("cond_sum", 0.0))
		cond_cnt += int(extracted.get("cond_count", 0))
	else:
		items_cnt = 0

	var avg_cond: float = 100.0
	if cond_cnt > 0:
		avg_cond = clampf(cond_sum / float(cond_cnt), 0.0, 100.0)

	var spotted_cnt: int = int(current_night_stats.get("times_spotted", 0))
	var max_stars_cnt: int = int(current_night_stats.get("max_wanted_stars", 0))
	var tactical_cnt: int = int(current_night_stats.get("tactical_counterplays", 0))
	var trucks_breached_cnt: int = int(current_night_stats.get("armored_trucks_breached", 0))
	var npcs_ko_cnt: int = int(current_night_stats.get("npcs_knocked_out", 0))
	var npcs_elim_cnt: int = int(current_night_stats.get("npcs_eliminated", 0))
	var doors_broken_cnt: int = int(current_night_stats.get("doors_broken", 0))
	var pickpockets_cnt: int = int(current_night_stats.get("pickpockets_succeeded", 0))
	var atms_skimmed_cnt: int = int(current_night_stats.get("atms_skimmed", 0))
	var cars_stripped_cnt: int = int(current_night_stats.get("cars_stripped", 0))

	var summary: Dictionary = {
		"map_id": String(current_night_stats.get("map_id", completed_map_id)),
		"reason": reason,
		"was_team_wipe": was_team_wipe,
		"day_in_cycle": current_day_in_cycle,
		"cycle_index": current_cycle_index,
		"loot_sold_or_secured_value": loot_val,
		"items_stolen_count": items_cnt,
		"times_spotted": spotted_cnt,
		"max_wanted_stars": max_stars_cnt,
		"doors_lockpicked": int(current_night_stats.get("doors_lockpicked", 0)),
		"safes_cracked": int(current_night_stats.get("safes_cracked", 0)),
		"ac_gas_used": int(current_night_stats.get("ac_gas_used", 0)),
		"tactical_counterplays": tactical_cnt,
		"armored_trucks_breached": trucks_breached_cnt,
		"npcs_knocked_out": npcs_ko_cnt,
		"npcs_eliminated": npcs_elim_cnt,
		"doors_broken": doors_broken_cnt,
		"pickpockets_succeeded": pickpockets_cnt,
		"atms_skimmed": atms_skimmed_cnt,
		"cars_stripped": cars_stripped_cnt,
		"avg_condition_pct": avg_cond,
		"is_pure_ghost": false,
		"pure_ghost_achieved": false,
		"pure_ghost_bonus": 0,
		"pure_ghost_bonus_pct": 0.0,
		"perk_bonus": 0,
		"stealth_bonus": 0,
		"van_upgrade_bonus": 0,
		"bounty_contract_id": active_bounty_contract_id,
		"active_contract_id": active_bounty_contract_id,
		"bounty_contract_title_vi": "",
		"bounty_contract_short_title_vi": "",
		"bounty_contract_completed": false,
		"contract_completed": false,
		"bounty_reward_bonus": 0,
		"contract_bonus": 0,
		"contract_stake_cost": 0,
		"contract_stake_refunded": 0,
		"contract_stake_forfeited": 0,
		"quota_progress": current_quota_progress,
		"quota_target": current_quota_target,
	}
	var rating: String = compute_star_rating(summary)
	summary["star_rating"] = rating

	var stealth_bonus: int = 0
	var pure_ghost_bonus: int = 0
	var perk_bonus: int = 0
	var zero_violence: bool = (
		npcs_ko_cnt == 0
		and npcs_elim_cnt == 0
		and doors_broken_cnt == 0
		and trucks_breached_cnt == 0
	)
	var is_pure_ghost: bool = (
		not was_team_wipe
		and reason != "morning_0700"
		and items_cnt > 0
		and loot_val > 0
		and rating == "S"
		and spotted_cnt == 0
		and max_stars_cnt == 0
		and zero_violence
	)
	# Award stealth bonus ONLY on proactive extraction (not morning_0700 timeout and not team_wipe)
	# with items_stolen_count > 0. Pure Ghost (+30%) REPLACES the lower flat $80 0-star bonus
	# whenever 30% exceeds $80 (zero double-compounding!) while preserving $80 floor on small hauls.
	if not was_team_wipe and reason != "morning_0700" and items_cnt > 0:
		if is_pure_ghost:
			pure_ghost_bonus = maxi(80, roundi(float(loot_val) * PURE_GHOST_BONUS_PCT))
			stealth_bonus = pure_ghost_bonus
		elif rating == "S":
			stealth_bonus = 80
		elif rating == "A":
			stealth_bonus = 40
		if active_daily_perk == "golden_fence" and (rating == "S" or rating == "A"):
			perk_bonus = 90
			stealth_bonus += perk_bonus
	summary["is_pure_ghost"] = is_pure_ghost
	summary["pure_ghost_achieved"] = is_pure_ghost
	summary["pure_ghost_bonus"] = pure_ghost_bonus
	summary["pure_ghost_bonus_pct"] = PURE_GHOST_BONUS_PCT if is_pure_ghost else 0.0
	summary["perk_bonus"] = perk_bonus
	summary["daily_perk_used"] = active_daily_perk
	if stealth_bonus > 0:
		_applying_stealth_bonus_sale = true
		process_loot_sale(stealth_bonus)
		_applying_stealth_bonus_sale = false
	summary["stealth_bonus"] = stealth_bonus

	# Wave Q3 (#336 #6): Separate van_upgrade_bonus cleanly from stealth_bonus, and keep
	# armored_cargo_shelves (+8%/+15%) active on morning_0700 safe extractions as well!
	var van_upgrade_bonus: int = 0
	if not was_team_wipe and items_cnt > 0:
		if van_armored_shelves_lv > 0 and loot_val > 0:
			van_upgrade_bonus += roundi(float(loot_val) * get_van_cargo_secured_bonus_pct())
		if van_quick_extract_lv > 0 and reason != "morning_0700":
			van_upgrade_bonus += get_van_quick_extract_bonus_cash()
	if van_upgrade_bonus > 0:
		_applying_stealth_bonus_sale = true
		process_loot_sale(van_upgrade_bonus)
		_applying_stealth_bonus_sale = false
	summary["van_upgrade_bonus"] = van_upgrade_bonus

	if not active_bounty_contract_id.is_empty():
		var c_def: Dictionary = get_bounty_contract_def(active_bounty_contract_id)
		var c_stake: int = maxi(active_bounty_stake_escrowed, int(c_def.get("stake_cost", 0)))
		var c_reward: int = maxi(int(c_def.get("reward_bonus", 0)), 0)
		summary["bounty_contract_title_vi"] = String(c_def.get("title_vi", ""))
		summary["bounty_contract_short_title_vi"] = String(c_def.get("short_title_vi", ""))
		summary["contract_stake_cost"] = c_stake

		var c_passed: bool = _evaluate_bounty_contract_completion(
			active_bounty_contract_id,
			was_team_wipe,
			loot_val,
			spotted_cnt,
			tactical_cnt,
			trucks_breached_cnt
		)
		summary["bounty_contract_completed"] = c_passed
		summary["contract_completed"] = c_passed
		if c_passed:
			if active_bounty_stake_escrowed > 0 and PlayerProfileStore != null:
				PlayerProfileStore.add_wallet_cash(active_bounty_stake_peer_id, active_bounty_stake_escrowed)
			summary["contract_stake_refunded"] = active_bounty_stake_escrowed
			summary["contract_stake_forfeited"] = 0
			summary["bounty_reward_bonus"] = c_reward
			summary["contract_bonus"] = c_reward
			if c_reward > 0:
				_applying_stealth_bonus_sale = true
				process_loot_sale(c_reward)
				_applying_stealth_bonus_sale = false
		else:
			summary["contract_stake_refunded"] = 0
			summary["contract_stake_forfeited"] = active_bounty_stake_escrowed
			summary["bounty_reward_bonus"] = 0
			summary["contract_bonus"] = 0

	summary["quota_progress"] = current_quota_progress
	summary["quota_target"] = current_quota_target

	last_night_summary = summary
	has_pending_night_summary = true


func consume_pending_night_summary() -> Dictionary:
	has_pending_night_summary = false
	return last_night_summary.duplicate(true)


func _broadcast_night_summary_if_host() -> void:
	if NetworkManager == null or not is_inside_tree():
		return
	if NetworkManager.is_online_multiplayer and NetworkManager.is_host() and multiplayer != null and multiplayer.multiplayer_peer != null:
		_rpc_sync_night_summary.rpc(last_night_summary, has_pending_night_summary)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_night_summary(summary: Dictionary, is_pending: bool) -> void:
	last_night_summary = summary.duplicate(true)
	has_pending_night_summary = is_pending
	if has_pending_night_summary:
		night_summary_ready.emit(last_night_summary.duplicate(true))


# --- Team Van Cargo Manifest Persistence Helper ---

func set_van_cargo_manifest(entries: Array[Dictionary]) -> void:
	var copy_arr: Array[Dictionary] = []
	for e: Dictionary in entries:
		copy_arr.append(e.duplicate(true))
	van_cargo_manifest = copy_arr
	_sync_state_if_host()


func add_van_cargo_entry(
	item_id: String,
	brought_before_heist: bool,
	condition_pct: float = 100.0,
	is_decoded_boosted: bool = false
) -> void:
	van_cargo_manifest.append({
		"item_id": item_id,
		"brought_before_heist": brought_before_heist,
		"is_stolen_loot": GameRegistry.is_stolen_loot(item_id),
		"condition_pct": clampf(condition_pct, 25.0, 100.0),
		"is_decoded_boosted": is_decoded_boosted,
	})
	_sync_state_if_host()


func get_van_cargo_manifest() -> Array[Dictionary]:
	var copy_arr: Array[Dictionary] = []
	for e: Dictionary in van_cargo_manifest:
		copy_arr.append(e.duplicate(true))
	return copy_arr


func mark_all_van_cargo_pre_heist() -> void:
	for e: Dictionary in van_cargo_manifest:
		e["brought_before_heist"] = true
	var tree: SceneTree = _get_active_scene_tree()
	if tree != null:
		for van_node: Node in tree.get_nodes_in_group("team_van"):
			if van_node == null or not is_instance_valid(van_node) or van_node.is_queued_for_deletion():
				continue
			if "is_in_hideout" in van_node and bool(van_node.get("is_in_hideout")):
				if van_node.has_method("mark_current_cargo_as_pre_heist"):
					van_node.call("mark_current_cargo_as_pre_heist")


func _stamp_live_van_cargo_counted_prior_night() -> void:
	var tree: SceneTree = _get_active_scene_tree()
	if tree == null:
		return
	for van_node: Node in tree.get_nodes_in_group("team_van"):
		if van_node == null or not is_instance_valid(van_node) or van_node.is_queued_for_deletion():
			continue
		if not van_node.has_method("get_cargo_items"):
			continue
		var cargo_list: Array = van_node.call("get_cargo_items") as Array
		for item_var: Variant in cargo_list:
			if not (item_var is Object):
				continue
			var item_obj: Object = item_var as Object
			if item_obj == null or not is_instance_valid(item_obj):
				continue
			item_obj.set_meta("counted_in_prior_night", true)
			if "carried_duffle_payload" in item_obj and item_obj.get("carried_duffle_payload") is Array:
				var raw_p: Array = item_obj.get("carried_duffle_payload") as Array
				for pv: Variant in raw_p:
					if pv is Dictionary:
						(pv as Dictionary)["brought_before_heist"] = true


func wipe_stolen_van_cargo_manifest() -> void:
	var preserved: Array[Dictionary] = []
	for e: Dictionary in van_cargo_manifest:
		var item_id: String = String(e.get("item_id", ""))
		var pre_heist: bool = bool(e.get("brought_before_heist", false))
		var stolen: bool = bool(e.get("is_stolen_loot", GameRegistry.is_stolen_loot(item_id)))
		if pre_heist or not stolen:
			preserved.append(e)
	van_cargo_manifest = preserved


# --- Map Unlocks (Quota Milestone + Cash Contribution vs Special Clues) ---

func is_map_unlocked(map_id: String) -> bool:
	if bool(unlocked_maps.get(map_id, false)):
		return true
	var map_def: MapDef = GameRegistry.get_map(map_id)
	if map_def != null and (map_def.unlocked_by_default or map_def.is_hideout):
		unlocked_maps[map_id] = true
		return true
	return false


func can_contribute_map_unlock(map_id: String) -> bool:
	if is_map_unlocked(map_id):
		return false
	var map_def: MapDef = GameRegistry.get_map(map_id)
	if map_def == null:
		return false
	if map_def.requires_clues() or map_def.unlock_cost <= 0:
		return false
	return highest_quota_milestone_reached >= map_def.quota_milestone_required


func get_map_unlock_progress(map_id: String) -> int:
	return maxi(int(map_unlock_contributions.get(map_id, 0)), 0)


func get_map_unlock_remaining(map_id: String) -> int:
	var map_def: MapDef = GameRegistry.get_map(map_id)
	if map_def == null or is_map_unlocked(map_id):
		return 0
	return maxi(map_def.unlock_cost - get_map_unlock_progress(map_id), 0)


func contribute_map_unlock(peer_id: int, map_id: String, amount: int) -> int:
	if amount <= 0 or not can_contribute_map_unlock(map_id):
		return 0
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_contribute_map_unlock.rpc_id(1, peer_id, map_id, amount)
		return mini(amount, get_map_unlock_remaining(map_id))

	var map_def: MapDef = GameRegistry.get_map(map_id)
	if map_def == null:
		return 0

	var remaining: int = get_map_unlock_remaining(map_id)
	var available_cash: int = amount
	if PlayerProfileStore != null:
		available_cash = mini(amount, PlayerProfileStore.get_wallet_cash(peer_id))
	var actual: int = mini(available_cash, remaining)
	if actual <= 0:
		return 0

	if PlayerProfileStore != null and not PlayerProfileStore.spend_wallet_cash(peer_id, actual):
		return 0

	var new_pooled: int = get_map_unlock_progress(map_id) + actual
	map_unlock_contributions[map_id] = new_pooled
	map_unlock_contributed.emit(map_id, new_pooled, map_def.unlock_cost)

	if new_pooled >= map_def.unlock_cost:
		unlocked_maps[map_id] = true
		map_unlocked.emit(map_id)

	_sync_state_if_host()
	return actual


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_contribute_map_unlock(peer_id: int, map_id: String, amount: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	contribute_map_unlock(actual_peer, map_id, amount)


func register_collected_clue(clue_id: String) -> bool:
	if clue_id.is_empty():
		return false
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_register_clue.rpc_id(1, clue_id)
		return not has_collected_clue(clue_id)

	var was_new: bool = not bool(collected_clues.get(clue_id, false))
	collected_clues[clue_id] = true
	if was_new:
		clue_collected.emit(clue_id, collected_clues.size())

	_evaluate_clue_based_map_unlocks()
	_sync_state_if_host()
	return was_new


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_register_clue(clue_id: String) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		register_collected_clue(clue_id)


func _evaluate_clue_based_map_unlocks() -> void:
	for map_def: MapDef in GameRegistry.get_all_maps():
		if is_map_unlocked(map_def.id):
			continue
		if not map_def.requires_clues():
			continue
		var all_found: bool = true
		for req_clue: String in map_def.required_clue_ids:
			if not has_collected_clue(req_clue):
				all_found = false
				break
		if all_found and highest_quota_milestone_reached >= map_def.quota_milestone_required:
			unlocked_maps[map_def.id] = true
			map_unlocked.emit(map_def.id)


func has_collected_clue(clue_id: String) -> bool:
	return bool(collected_clues.get(clue_id, false))


func get_collected_clues() -> Array[String]:
	var out: Array[String] = []
	for k: Variant in collected_clues.keys():
		if bool(collected_clues[k]):
			out.append(String(k))
	out.sort()
	return out


func get_collected_clue_count_for_map(map_id: String) -> int:
	var map_def: MapDef = GameRegistry.get_map(map_id)
	if map_def == null:
		return 0
	var count: int = 0
	for req_clue: String in map_def.required_clue_ids:
		if has_collected_clue(req_clue):
			count += 1
	return count


# --- Wanted Stars & Wanted Evasion Cooldown (1★=14s, 2★=20s, 3★=28s) ---

func get_wanted_stars() -> int:
	return wanted_stars


func get_wanted_cooldown_duration_for_stars(stars: int) -> float:
	var clamped: int = clampi(stars, 0, MAX_WANTED_STARS)
	if clamped <= 0:
		return 0.0
	if clamped == 1:
		return 14.0
	if clamped == 2:
		return 20.0
	return 28.0


func get_wanted_cooldown_ratio() -> float:
	if wanted_cooldown_total <= 0.0 or wanted_stars <= 0:
		return 0.0
	return clampf(wanted_cooldown_remaining / wanted_cooldown_total, 0.0, 1.0)


func set_wanted_stars(stars: int) -> void:
	var clamped: int = clampi(stars, 0, MAX_WANTED_STARS)
	var old_stars: int = wanted_stars
	wanted_stars = clamped

	if wanted_stars <= 0:
		is_wanted_evading = false
		wanted_cooldown_remaining = 0.0
		wanted_cooldown_total = 0.0
	else:
		var new_total: float = get_wanted_cooldown_duration_for_stars(wanted_stars)
		wanted_cooldown_total = new_total
		if wanted_stars >= old_stars or wanted_cooldown_remaining <= 0.0:
			wanted_cooldown_remaining = new_total
			is_wanted_evading = false
		else:
			wanted_cooldown_remaining = minf(wanted_cooldown_remaining, new_total)

	if wanted_stars > 0 and is_in_heist_night:
		record_heist_stat("max_wanted_stars", float(wanted_stars))

	if wanted_stars != old_stars:
		wanted_stars_changed.emit(wanted_stars)
		if wanted_stars == MAX_WANTED_STARS and old_stars < MAX_WANTED_STARS:
			swat_dispatched.emit()

	wanted_evasion_updated.emit(
		wanted_stars,
		is_wanted_evading,
		wanted_cooldown_remaining,
		wanted_cooldown_total
	)
	if wanted_stars != old_stars:
		_npc_engage_poll_accum = 99.0
		_sync_state_if_host()


func add_wanted_stars(delta_stars: int, min_floor_or_reason: Variant = 0) -> int:
	var min_floor: int = (
		int(min_floor_or_reason)
		if (min_floor_or_reason is int or min_floor_or_reason is float)
		else 0
	)
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer.multiplayer_peer != null:
			_rpc_request_add_wanted_stars.rpc_id(1, delta_stars, min_floor)
		return clampi(maxi(wanted_stars + delta_stars, min_floor), 0, MAX_WANTED_STARS)
	var target: int = clampi(maxi(wanted_stars + delta_stars, min_floor), 0, MAX_WANTED_STARS)
	if target > wanted_stars and active_daily_perk == "police_bribe_shield" and not police_bribe_shield_used:
		police_bribe_shield_used = true
		police_bribe_shield_triggered.emit()
		var tree: SceneTree = _get_active_scene_tree()
		if tree != null and tree.root != null:
			var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
			if sfx_node != null and sfx_node.has_method("play_ui"):
				sfx_node.call("play_ui", "arcade_jingle", -3.0)
		_sync_state_if_host()
		return wanted_stars
	var prev_stars: int = wanted_stars
	set_wanted_stars(target)
	if wanted_stars > 0:
		is_wanted_evading = false
		wanted_cooldown_total = get_wanted_cooldown_duration_for_stars(wanted_stars)
		wanted_cooldown_remaining = wanted_cooldown_total
		wanted_evasion_updated.emit(
			wanted_stars,
			is_wanted_evading,
			wanted_cooldown_remaining,
			wanted_cooldown_total
		)
		if wanted_stars == prev_stars:
			_sync_state_if_host()
	return wanted_stars


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_add_wanted_stars(delta_stars: int, min_floor: int) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		add_wanted_stars(delta_stars, min_floor)


func report_lethal_corpse_discovered() -> int:
	return add_wanted_stars(MAX_WANTED_STARS, MAX_WANTED_STARS)


func clear_wanted_stars() -> void:
	set_wanted_stars(0)


var _npc_engage_poll_accum: float = 99.0
var _cached_npc_engaging: bool = false


func _get_active_scene_tree() -> SceneTree:
	if is_inside_tree():
		return get_tree()
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return ml as SceneTree
	return null


func _any_npc_actively_engaging_or_calling() -> bool:
	var tree: SceneTree = _get_active_scene_tree()
	if tree == null:
		return false
	for npc: Node in tree.get_nodes_in_group("npc"):
		if npc == null or not is_instance_valid(npc) or npc.is_queued_for_deletion():
			continue
		if npc.has_method("is_incapacitated") and bool(npc.call("is_incapacitated")):
			continue
		if npc.has_method("is_actively_engaging_or_calling") and bool(npc.call("is_actively_engaging_or_calling")):
			return true
	return false


func advance_wanted_evasion(delta: float) -> void:
	if delta <= 0.0:
		return
	if wanted_stars <= 0:
		if is_wanted_evading or wanted_cooldown_remaining > 0.0 or wanted_cooldown_total > 0.0:
			is_wanted_evading = false
			wanted_cooldown_remaining = 0.0
			wanted_cooldown_total = 0.0
			wanted_evasion_updated.emit(0, false, 0.0, 0.0)
		return

	if wanted_cooldown_total <= 0.0:
		wanted_cooldown_total = get_wanted_cooldown_duration_for_stars(wanted_stars)
		wanted_cooldown_remaining = wanted_cooldown_total

	_npc_engage_poll_accum += delta
	if _npc_engage_poll_accum >= 0.12:
		_npc_engage_poll_accum = 0.0
		_cached_npc_engaging = _any_npc_actively_engaging_or_calling()
	var actively_engaged: bool = _cached_npc_engaging
	if actively_engaged:
		var was_evading: bool = is_wanted_evading
		is_wanted_evading = false
		wanted_cooldown_total = get_wanted_cooldown_duration_for_stars(wanted_stars)
		wanted_cooldown_remaining = wanted_cooldown_total
		wanted_evasion_updated.emit(
			wanted_stars,
			false,
			wanted_cooldown_remaining,
			wanted_cooldown_total
		)
		if was_evading:
			_broadcast_wanted_evasion_if_host()
		return

	var just_started_evading: bool = not is_wanted_evading
	is_wanted_evading = true
	var evasion_delta: float = delta * get_van_wanted_evasion_speed_multiplier()
	wanted_cooldown_remaining = maxf(0.0, wanted_cooldown_remaining - evasion_delta)
	_evasion_broadcast_accum += delta

	if wanted_cooldown_remaining <= 0.0:
		_evasion_broadcast_accum = 0.0
		clear_wanted_stars()
		var tree: SceneTree = _get_active_scene_tree()
		if tree != null and tree.root != null:
			var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
			if sfx_node != null and sfx_node.has_method("play_ui"):
				sfx_node.call("play_ui", "pocket_stash", -3.0)
		return

	wanted_evasion_updated.emit(
		wanted_stars,
		true,
		wanted_cooldown_remaining,
		wanted_cooldown_total
	)
	if just_started_evading or _evasion_broadcast_accum >= 0.40:
		_evasion_broadcast_accum = 0.0
		_broadcast_wanted_evasion_if_host()


func _broadcast_wanted_evasion_if_host() -> void:
	if NetworkManager == null or not is_inside_tree():
		return
	if NetworkManager.is_online_multiplayer and NetworkManager.is_host() and multiplayer.multiplayer_peer != null:
		_rpc_sync_wanted_evasion.rpc(
			wanted_stars,
			is_wanted_evading,
			wanted_cooldown_remaining,
			wanted_cooldown_total
		)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_wanted_evasion(
	stars: int,
	evading: bool,
	rem_sec: float,
	tot_sec: float
) -> void:
	wanted_stars = clampi(stars, 0, MAX_WANTED_STARS)
	is_wanted_evading = evading
	wanted_cooldown_remaining = maxf(rem_sec, 0.0)
	wanted_cooldown_total = maxf(tot_sec, 0.0)
	wanted_evasion_updated.emit(
		wanted_stars,
		is_wanted_evading,
		wanted_cooldown_remaining,
		wanted_cooldown_total
	)


# --- Hideout Furniture Upgrades, Arcade Voucher Daily Perks & Insider Intel ---

func _normalize_furniture_id(upgrade_id: String) -> String:
	var key: String = upgrade_id.strip_edges().to_lower()
	if key in ["bed", "hideout_bed", "hideout_bed_lv", "bunk_bed"]:
		return "bed"
	if key in ["conditioning", "hideout_conditioning", "hideout_conditioning_lv", "ac_trainer", "trainer", "gym"]:
		return "conditioning"
	return ""


func get_hideout_furniture_level(upgrade_id: String) -> int:
	var norm: String = _normalize_furniture_id(upgrade_id)
	if norm == "bed":
		return clampi(hideout_bed_lv, 0, 2)
	if norm == "conditioning":
		return clampi(hideout_conditioning_lv, 0, 2)
	return 0


func set_hideout_furniture_level(upgrade_id: String, level: int) -> int:
	var norm: String = _normalize_furniture_id(upgrade_id)
	var clamped: int = clampi(level, 0, 2)
	if norm == "bed":
		hideout_bed_lv = clamped
	elif norm == "conditioning":
		hideout_conditioning_lv = clamped
	else:
		return 0
	hideout_furniture_upgraded.emit(norm, clamped, 1)
	_notify_all_profiles_for_furniture()
	_sync_state_if_host()
	return clamped


func get_hideout_furniture_upgrade_cost(upgrade_id: String, override_lv: int = -1) -> int:
	var norm: String = _normalize_furniture_id(upgrade_id)
	var lv: int = override_lv if override_lv >= 0 else get_hideout_furniture_level(norm)
	if lv < 0 or lv >= 2:
		return -1
	if norm == "bed":
		return HIDEOUT_BED_COSTS[lv]
	if norm == "conditioning":
		return HIDEOUT_CONDITIONING_COSTS[lv]
	return -1


func get_hideout_bonus_max_hp() -> float:
	# Lv 0 -> +0.0 (exact 100.0 baseline!), Lv 1 -> +20.0, Lv 2 -> +40.0.
	return 20.0 * float(clampi(hideout_bed_lv, 0, 2))


func get_hideout_bonus_stamina() -> float:
	# Lv 0 -> +0.0 (exact 100.0 baseline!), Lv 1 -> +25.0, Lv 2 -> +50.0.
	return 25.0 * float(clampi(hideout_conditioning_lv, 0, 2))


func get_hideout_bonus_move_speed_pct() -> float:
	# Lv 0 -> +0%, Lv 1 -> +5%, Lv 2 -> +10%.
	return 0.05 * float(clampi(hideout_conditioning_lv, 0, 2))


func get_hideout_bonus_move_speed_multiplier() -> float:
	return 1.0 + get_hideout_bonus_move_speed_pct()


func _notify_all_profiles_for_furniture() -> void:
	if PlayerProfileStore == null:
		return
	var peers: Array[int] = [1]
	if NetworkManager != null:
		peers = NetworkManager.get_connected_peers()
	for pid: int in peers:
		PlayerProfileStore.profile_updated.emit(pid)


func upgrade_hideout_furniture(peer_id: int, upgrade_id: String) -> Dictionary:
	var norm: String = _normalize_furniture_id(upgrade_id)
	if norm.is_empty():
		return {"success": false, "ok": false, "upgrade_id": upgrade_id, "reason": "invalid_upgrade_id"}
	var cur_lv: int = get_hideout_furniture_level(norm)
	if cur_lv >= 2:
		return {
			"success": false,
			"ok": false,
			"upgrade_id": norm,
			"level": cur_lv,
			"new_level": cur_lv,
			"max_level": 2,
			"cost_paid": 0,
			"reason": "max_level_reached",
		}
	var cost: int = get_hideout_furniture_upgrade_cost(norm)
	if cost < 0:
		return {"success": false, "ok": false, "upgrade_id": norm, "reason": "invalid_cost"}

	if NetworkManager != null and not NetworkManager.is_host():
		if PlayerProfileStore != null and PlayerProfileStore.get_wallet_cash(peer_id) < cost:
			return {"success": false, "ok": false, "upgrade_id": norm, "reason": "insufficient_funds"}
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_upgrade_furniture.rpc_id(1, peer_id, norm)
		return {
			"success": true,
			"ok": true,
			"upgrade_id": norm,
			"level": cur_lv + 1,
			"new_level": cur_lv + 1,
			"max_level": 2,
			"cost_paid": cost,
			"reason": "",
		}

	if PlayerProfileStore != null and not PlayerProfileStore.spend_wallet_cash(peer_id, cost):
		return {"success": false, "ok": false, "upgrade_id": norm, "reason": "insufficient_funds"}

	var next_lv: int = clampi(cur_lv + 1, 0, 2)
	if norm == "bed":
		hideout_bed_lv = next_lv
	else:
		hideout_conditioning_lv = next_lv

	var tree: SceneTree = _get_active_scene_tree()
	if tree != null and tree.root != null:
		var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
		if sfx_node != null and sfx_node.has_method("play_ui"):
			sfx_node.call("play_ui", "wrench_repair", -2.5)

	hideout_furniture_upgraded.emit(norm, next_lv, peer_id)
	_notify_all_profiles_for_furniture()
	_sync_state_if_host()
	return {
		"success": true,
		"ok": true,
		"upgrade_id": norm,
		"level": next_lv,
		"new_level": next_lv,
		"max_level": 2,
		"cost_paid": cost,
		"bonus_max_hp": get_hideout_bonus_max_hp(),
		"bonus_stamina": get_hideout_bonus_stamina(),
		"bonus_move_speed_pct": get_hideout_bonus_move_speed_pct(),
		"reason": "",
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_upgrade_furniture(peer_id: int, upgrade_id: String) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	upgrade_hideout_furniture(actual_peer, upgrade_id)


# --- Mobile Command Van Upgrades (Armored Cargo Shelves, Field Scanner Radar, Quick-Extract Booster) ---

func normalize_van_upgrade_id(upgrade_id: String) -> String:
	var key: String = upgrade_id.strip_edges().to_lower()
	if key in ["armored_cargo_shelves", "armored_shelves", "armored_cargo_rack", "cargo_shelves", "shelves"]:
		return "armored_cargo_shelves"
	if key in ["field_scanner_radar", "field_radar", "stealth_police_scanner", "radar", "scanner"]:
		return "field_scanner_radar"
	if key in ["quick_extract_booster", "quick_extract", "tactical_floodlights", "booster", "winch"]:
		return "quick_extract_booster"
	return ""


func get_van_upgrade_catalog() -> Array[Dictionary]:
	if GameRegistry != null and GameRegistry.has_method("get_van_upgrade_defs"):
		var defs: Array[Dictionary] = GameRegistry.get_van_upgrade_defs()
		if not defs.is_empty():
			return defs
	return [
		{
			"id": "armored_cargo_shelves",
			"display_name_vi": "Giá Đỡ Đệm Chống Sốc & Gia Cố Khoang Hàng",
			"max_level": 2,
			"costs": VAN_ARMORED_SHELVES_COSTS.duplicate(),
			"description_vi": "Cấp 1: Phục hồi +15% độ mới cho đồ dễ vỡ chất lên Xe Tải + thưởng +8% hàng rút an toàn | Cấp 2: Phục hồi +30% độ mới, thưởng +15% & Hộc Khóa Bọc Thép giữ lại 1 món giá trị nhất khi cả đội bị bắt!",
		},
		{
			"id": "field_scanner_radar",
			"display_name_vi": "Radar Quét Tần Số Cảnh Sát & Nội Gián Dã Chiến",
			"max_level": 2,
			"costs": VAN_FIELD_RADAR_COSTS.duplicate(),
			"description_vi": "Cấp 1: Anten mái xe rút ngắn thời gian cắt đuôi Sao Truy Nã nhanh hơn +20% & hiện Telemetry Truy Nã trong xe | Cấp 2: Cắt đuôi nhanh hơn +35% & tự động kích hoạt Mật Báo Nội Gián miễn phí mỗi đêm!",
		},
		{
			"id": "quick_extract_booster",
			"display_name_vi": "Động Cơ Tăng Áp & Tời Bốc Hàng Nhanh",
			"max_level": 2,
			"costs": VAN_QUICK_EXTRACT_COSTS.duplicate(),
			"description_vi": "Cấp 1: Mở rộng bán kính hút đồ cốp xe hơi sang Xe Tải (6.5m -> 10.5m) + thưởng +$45 Rút Lui Nhanh | Cấp 2: Bán kính tời hút cốp xe 14.5m, bật Đèn Pha Hậu Sân Bốc Hàng & thưởng +$95 Rút Lui Nhanh!",
		},
	]


func get_van_upgrade_level(upgrade_id: String) -> int:
	var norm: String = normalize_van_upgrade_id(upgrade_id)
	if norm == "armored_cargo_shelves":
		return clampi(van_armored_shelves_lv, 0, 2)
	if norm == "field_scanner_radar":
		return clampi(van_field_radar_lv, 0, 2)
	if norm == "quick_extract_booster":
		return clampi(van_quick_extract_lv, 0, 2)
	return 0


func set_van_upgrade_level(upgrade_id: String, level: int) -> int:
	var norm: String = normalize_van_upgrade_id(upgrade_id)
	var clamped: int = clampi(level, 0, 2)
	if norm == "armored_cargo_shelves":
		van_armored_shelves_lv = clamped
	elif norm == "field_scanner_radar":
		van_field_radar_lv = clamped
	elif norm == "quick_extract_booster":
		van_quick_extract_lv = clamped
	else:
		return 0
	van_upgraded.emit(norm, clamped, 1)
	_sync_state_if_host()
	return clamped


func get_van_upgrade_cost(upgrade_id: String, override_lv: int = -1) -> int:
	var norm: String = normalize_van_upgrade_id(upgrade_id)
	var lv: int = override_lv if override_lv >= 0 else get_van_upgrade_level(norm)
	if lv < 0 or lv >= 2:
		return -1
	if GameRegistry != null and GameRegistry.has_method("get_van_upgrade_cost"):
		var rcost: int = GameRegistry.get_van_upgrade_cost(norm, lv)
		if rcost > 0:
			return rcost
	if norm == "armored_cargo_shelves":
		return VAN_ARMORED_SHELVES_COSTS[lv]
	if norm == "field_scanner_radar":
		return VAN_FIELD_RADAR_COSTS[lv]
	if norm == "quick_extract_booster":
		return VAN_QUICK_EXTRACT_COSTS[lv]
	return -1


func get_total_van_upgrade_levels() -> int:
	return (
		clampi(van_armored_shelves_lv, 0, 2)
		+ clampi(van_field_radar_lv, 0, 2)
		+ clampi(van_quick_extract_lv, 0, 2)
	)


func get_van_cargo_condition_restore_pct() -> float:
	return 15.0 * float(clampi(van_armored_shelves_lv, 0, 2))


func get_van_wipe_protected_slots() -> int:
	return 1 if clampi(van_armored_shelves_lv, 0, 2) >= 2 else 0


func get_van_cargo_secured_bonus_pct() -> float:
	var lv: int = clampi(van_armored_shelves_lv, 0, 2)
	if lv == 1:
		return 0.08
	if lv >= 2:
		return 0.15
	return 0.0


func get_van_wanted_evasion_speed_multiplier() -> float:
	var lv: int = clampi(van_field_radar_lv, 0, 2)
	if lv == 1:
		return 1.20
	if lv >= 2:
		return 1.35
	return 1.0


func has_van_auto_insider_scanner() -> bool:
	return clampi(van_field_radar_lv, 0, 2) >= 2


func get_van_trunk_unload_radius() -> float:
	return 6.5 + 4.0 * float(clampi(van_quick_extract_lv, 0, 2))


func get_van_quick_extract_bonus_cash() -> int:
	var lv: int = clampi(van_quick_extract_lv, 0, 2)
	if lv == 1:
		return 45
	if lv >= 2:
		return 95
	return 0


func upgrade_van(peer_id: int, upgrade_id: String) -> Dictionary:
	return purchase_van_upgrade(peer_id, upgrade_id)


func purchase_van_upgrade(peer_id: int, upgrade_id: String) -> Dictionary:
	var norm: String = normalize_van_upgrade_id(upgrade_id)
	if norm.is_empty():
		return {"success": false, "ok": false, "upgrade_id": upgrade_id, "reason": "invalid_upgrade_id"}
	var cur_lv: int = get_van_upgrade_level(norm)
	if cur_lv >= 2:
		return {
			"success": false,
			"ok": false,
			"upgrade_id": norm,
			"level": cur_lv,
			"new_level": cur_lv,
			"max_level": 2,
			"cost_paid": 0,
			"reason": "max_level_reached",
		}
	var cost: int = get_van_upgrade_cost(norm)
	if cost < 0:
		return {"success": false, "ok": false, "upgrade_id": norm, "reason": "invalid_cost"}

	if NetworkManager != null and not NetworkManager.is_host():
		if PlayerProfileStore != null and PlayerProfileStore.get_wallet_cash(peer_id) < cost:
			return {"success": false, "ok": false, "upgrade_id": norm, "reason": "insufficient_funds"}
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_purchase_van_upgrade.rpc_id(1, peer_id, norm)
		return {
			"success": true,
			"ok": true,
			"upgrade_id": norm,
			"level": cur_lv + 1,
			"new_level": cur_lv + 1,
			"max_level": 2,
			"cost_paid": cost,
			"reason": "",
		}

	if PlayerProfileStore != null and not PlayerProfileStore.spend_wallet_cash(peer_id, cost):
		return {"success": false, "ok": false, "upgrade_id": norm, "reason": "insufficient_funds"}

	var next_lv: int = clampi(cur_lv + 1, 0, 2)
	if norm == "armored_cargo_shelves":
		van_armored_shelves_lv = next_lv
	elif norm == "field_scanner_radar":
		van_field_radar_lv = next_lv
		if next_lv >= 2 and not has_insider_intel:
			has_insider_intel = true
			insider_intel_changed.emit(true)
	else:
		van_quick_extract_lv = next_lv

	var tree: SceneTree = _get_active_scene_tree()
	if tree != null and tree.root != null:
		var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
		if sfx_node != null and sfx_node.has_method("play_ui"):
			sfx_node.call("play_ui", "wrench_repair", -2.5)

	van_upgraded.emit(norm, next_lv, peer_id)
	_sync_state_if_host()
	return {
		"success": true,
		"ok": true,
		"upgrade_id": norm,
		"level": next_lv,
		"new_level": next_lv,
		"max_level": 2,
		"cost_paid": cost,
		"reason": "",
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_purchase_van_upgrade(peer_id: int, upgrade_id: String) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	purchase_van_upgrade(actual_peer, upgrade_id)


func get_active_daily_perk() -> String:
	return active_daily_perk


func set_active_daily_perk(perk_id: String) -> void:
	if not perk_id.is_empty() and not DAILY_PERK_IDS.has(perk_id):
		return
	active_daily_perk = perk_id
	police_bribe_shield_used = false
	daily_perk_changed.emit(active_daily_perk, false, 1)
	_sync_state_if_host()


func get_daily_perk_display_name_vi(perk_id: String = "") -> String:
	var pid: String = perk_id if not perk_id.is_empty() else active_daily_perk
	if pid == "police_bribe_shield":
		return "LÁ CHẮN HỐI LỘ"
	if pid == "ghost_soles":
		return "ĐẾ GIÀY BÓNG MA"
	if pid == "golden_fence":
		return "ĐẦU NẬU VÀNG"
	return "CHƯA KÍCH HOẠT"


func get_daily_perk_description_vi(perk_id: String = "") -> String:
	var pid: String = perk_id if not perk_id.is_empty() else active_daily_perk
	if pid == "police_bribe_shield":
		return "Tự động chặn lần tăng Sao Truy Nã đầu tiên trong đêm."
	if pid == "ghost_soles":
		return "Giảm 50% bán kính tiếng bước chân đi bộ và chạy nước rút."
	if pid == "golden_fence":
		return "Tăng thêm +$90 tiền Thưởng Ẩn Thân khi rút lui thành công."
	return "Quay máy Arcade bằng Vé hoặc $120 để nhận đặc quyền đêm nay."


func get_footstep_noise_multiplier() -> float:
	if active_daily_perk == "ghost_soles":
		return 0.50
	return 1.0


func roll_voucher_arcade_perk(peer_id: int = 1, forced_perk_id: String = "") -> Dictionary:
	if NetworkManager != null and not NetworkManager.is_host():
		var client_has_voucher: bool = (
			PlayerProfileStore != null and PlayerProfileStore.has_hotbar_item(peer_id, "arcade_voucher")
		)
		var client_can_pay: bool = (
			PlayerProfileStore != null and PlayerProfileStore.get_wallet_cash(peer_id) >= VOUCHER_ARCADE_SPIN_COST
		)
		if not client_has_voucher and not client_can_pay:
			return {"success": false, "ok": false, "perk_id": active_daily_perk, "reason": "insufficient_funds"}
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_roll_arcade_perk.rpc_id(1, peer_id, forced_perk_id)
		return {
			"success": true,
			"ok": true,
			"perk_id": forced_perk_id if DAILY_PERK_IDS.has(forced_perk_id) else DAILY_PERK_IDS[0],
			"used_voucher": client_has_voucher,
			"cost_paid": 0 if client_has_voucher else VOUCHER_ARCADE_SPIN_COST,
			"reason": "",
		}

	var used_voucher: bool = false
	var cost_paid: int = 0
	if PlayerProfileStore != null and PlayerProfileStore.has_hotbar_item(peer_id, "arcade_voucher"):
		used_voucher = PlayerProfileStore.remove_hotbar_item(peer_id, "arcade_voucher")
	if not used_voucher:
		if PlayerProfileStore != null and not PlayerProfileStore.spend_wallet_cash(peer_id, VOUCHER_ARCADE_SPIN_COST):
			return {
				"success": false,
				"ok": false,
				"perk_id": active_daily_perk,
				"used_voucher": false,
				"cost_paid": 0,
				"reason": "insufficient_funds",
			}
		cost_paid = VOUCHER_ARCADE_SPIN_COST

	var chosen: String = ""
	if not forced_perk_id.is_empty() and DAILY_PERK_IDS.has(forced_perk_id):
		chosen = forced_perk_id
	else:
		var pool: Array[String] = []
		for candidate: String in DAILY_PERK_IDS:
			if candidate != active_daily_perk:
				pool.append(candidate)
		if pool.is_empty():
			pool = DAILY_PERK_IDS.duplicate()
		chosen = pool[_arcade_rng.randi_range(0, pool.size() - 1)]

	active_daily_perk = chosen
	police_bribe_shield_used = false

	var tree: SceneTree = _get_active_scene_tree()
	if tree != null and tree.root != null:
		var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
		if sfx_node != null and sfx_node.has_method("play_ui"):
			sfx_node.call("play_ui", "arcade_jingle", -2.0)

	daily_perk_changed.emit(active_daily_perk, used_voucher, peer_id)
	_sync_state_if_host()
	return {
		"success": true,
		"ok": true,
		"perk_id": active_daily_perk,
		"display_name_vi": get_daily_perk_display_name_vi(active_daily_perk),
		"description_vi": get_daily_perk_description_vi(active_daily_perk),
		"used_voucher": used_voucher,
		"cost_paid": cost_paid,
		"reason": "",
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_roll_arcade_perk(peer_id: int, forced_perk_id: String) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	var safe_forced: String = forced_perk_id if sender == 0 else ""
	roll_voucher_arcade_perk(actual_peer, safe_forced)


func has_insider_tip() -> bool:
	return has_insider_intel


func set_insider_intel(active: bool) -> void:
	has_insider_intel = active
	insider_intel_changed.emit(has_insider_intel)
	_sync_state_if_host()


func purchase_insider_intel(peer_id: int = 1) -> bool:
	if has_insider_intel:
		return false
	if NetworkManager != null and not NetworkManager.is_host():
		if PlayerProfileStore != null and PlayerProfileStore.get_wallet_cash(peer_id) < INSIDER_INTEL_COST:
			return false
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_buy_insider_intel.rpc_id(1, peer_id)
		return true
	if PlayerProfileStore != null and not PlayerProfileStore.spend_wallet_cash(peer_id, INSIDER_INTEL_COST):
		return false
	has_insider_intel = true
	var tree: SceneTree = _get_active_scene_tree()
	if tree != null and tree.root != null:
		var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
		if sfx_node != null and sfx_node.has_method("play_ui"):
			sfx_node.call("play_ui", "ping_mark", -2.5)
	insider_intel_changed.emit(true)
	_sync_state_if_host()
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_buy_insider_intel(peer_id: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	purchase_insider_intel(actual_peer)


# --- Staked Night Bounty Contracts (Wave C2) ---

func get_available_bounty_contracts() -> Array[Dictionary]:
	return [
		{
			"id": "contract_ghost_electronics",
			"title_vi": "Phi Vụ Tin Tặc Bóng Ma",
			"short_title_vi": "Tin Tặc Êm",
			"description_vi": "Thu gom từ $550 chiến lợi phẩm mới trong đêm và rút lui êm thấm (0 lần bị phát hiện).",
			"stake_cost": 0,
			"reward_bonus": 220,
			"min_loot_value": 550,
			"max_times_spotted": 0,
			"min_tactical_counterplays": 0,
			"min_armored_trucks_breached": 0,
		},
		{
			"id": "contract_kennel_laser",
			"title_vi": "Chuyên Gia Khắc Chế Chó & Laser",
			"short_title_vi": "Khắc Chế Chó/Laser",
			"description_vi": "Thu gom từ $650 chiến lợi phẩm mới và vô hiệu hóa ít nhất 1 Chó Nghiệp Vụ hoặc Cổng Laser.",
			"stake_cost": 0,
			"reward_bonus": 260,
			"min_loot_value": 650,
			"max_times_spotted": -1,
			"min_tactical_counterplays": 1,
			"min_armored_trucks_breached": 0,
		},
		{
			"id": "contract_armored_ambush",
			"title_vi": "Phục Kích Đoàn Xe Bọc Thép",
			"short_title_vi": "Chặn Xe Vàng",
			"description_vi": "Rải Bàn Đinh chặn đứng và phá thành công ít nhất 1 khoang Xe Bọc Thép chở vàng rồi rút lui an toàn.",
			"stake_cost": 0,
			"reward_bonus": 280,
			"min_loot_value": 0,
			"max_times_spotted": -1,
			"min_tactical_counterplays": 0,
			"min_armored_trucks_breached": 1,
		},
		{
			"id": "contract_kingpin_stake",
			"title_vi": "Kèo Cược Trùm Đêm Đen",
			"short_title_vi": "Cược Trùm",
			"description_vi": "Đặt cọc trước $90 từ Ví: gom từ $850 chiến lợi phẩm mới và 0 lần bị phát hiện để hoàn cọc + thưởng +$420 (thất bại mất cọc).",
			"stake_cost": 90,
			"reward_bonus": 420,
			"min_loot_value": 850,
			"max_times_spotted": 0,
			"min_tactical_counterplays": 0,
			"min_armored_trucks_breached": 0,
		},
	]


func get_available_contracts() -> Array[Dictionary]:
	return get_available_bounty_contracts()


func get_bounty_contract_def(contract_id: String) -> Dictionary:
	if contract_id.is_empty():
		return {}
	for c_def: Dictionary in get_available_bounty_contracts():
		if String(c_def.get("id", "")) == contract_id:
			return c_def.duplicate(true)
	return {}


func get_active_bounty_contract_id() -> String:
	return active_bounty_contract_id


func get_active_bounty_contract() -> Dictionary:
	return get_bounty_contract_def(active_bounty_contract_id)


func _evaluate_bounty_contract_completion(
	contract_id: String,
	was_team_wipe: bool,
	loot_val: int,
	spotted_cnt: int,
	tactical_cnt: int,
	trucks_breached_cnt: int = 0
) -> bool:
	if was_team_wipe or contract_id.is_empty():
		return false
	if contract_id == "contract_ghost_electronics":
		return loot_val >= 550 and spotted_cnt == 0
	if contract_id == "contract_kennel_laser":
		return loot_val >= 650 and tactical_cnt >= 1
	if contract_id == "contract_armored_ambush":
		return trucks_breached_cnt >= 1
	if contract_id == "contract_kingpin_stake":
		return loot_val >= 850 and spotted_cnt == 0
	return false


func accept_bounty_contract(contract_id: String, peer_id: int = 1) -> Dictionary:
	if contract_id.is_empty():
		return cancel_bounty_contract(peer_id)
	var c_def: Dictionary = get_bounty_contract_def(contract_id)
	if c_def.is_empty():
		return {"success": false, "ok": false, "contract_id": active_bounty_contract_id, "stake_paid": 0, "reason": "invalid_contract_id"}
	if is_in_heist_night and active_bounty_stake_escrowed > 0:
		return {"success": false, "ok": false, "contract_id": active_bounty_contract_id, "stake_paid": 0, "reason": "heist_in_progress"}
	if active_bounty_contract_id == contract_id:
		return {"success": false, "ok": false, "contract_id": active_bounty_contract_id, "stake_paid": 0, "reason": "already_active"}

	var stake_cost: int = maxi(int(c_def.get("stake_cost", 0)), 0)
	if NetworkManager != null and not NetworkManager.is_host():
		if stake_cost > 0 and PlayerProfileStore != null and PlayerProfileStore.get_wallet_cash(peer_id) < stake_cost:
			return {"success": false, "ok": false, "contract_id": active_bounty_contract_id, "stake_paid": 0, "reason": "insufficient_funds"}
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_accept_bounty_contract.rpc_id(1, contract_id, peer_id)
		return {
			"success": true,
			"ok": true,
			"contract_id": contract_id,
			"short_title_vi": String(c_def.get("short_title_vi", "")),
			"stake_paid": stake_cost,
			"reward_bonus": int(c_def.get("reward_bonus", 0)),
			"reason": "",
		}

	# Check wallet before refunding/switching so switching fails cleanly if unaffordable
	var refundable: int = active_bounty_stake_escrowed if active_bounty_stake_peer_id == peer_id else 0
	if stake_cost > 0 and PlayerProfileStore != null:
		if PlayerProfileStore.get_wallet_cash(peer_id) + refundable < stake_cost:
			return {"success": false, "ok": false, "contract_id": active_bounty_contract_id, "stake_paid": 0, "reason": "insufficient_funds"}

	if active_bounty_stake_escrowed > 0 and PlayerProfileStore != null:
		PlayerProfileStore.add_wallet_cash(active_bounty_stake_peer_id, active_bounty_stake_escrowed)
		active_bounty_stake_escrowed = 0

	if stake_cost > 0 and PlayerProfileStore != null:
		if not PlayerProfileStore.spend_wallet_cash(peer_id, stake_cost):
			return {"success": false, "ok": false, "contract_id": active_bounty_contract_id, "stake_paid": 0, "reason": "insufficient_funds"}

	active_bounty_contract_id = contract_id
	active_bounty_stake_peer_id = peer_id
	active_bounty_stake_escrowed = stake_cost

	var tree: SceneTree = _get_active_scene_tree()
	if tree != null and tree.root != null:
		var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
		if sfx_node != null and sfx_node.has_method("play_ui"):
			sfx_node.call("play_ui", "summary_stamp", -3.0)

	bounty_contract_changed.emit(active_bounty_contract_id, peer_id)
	_sync_state_if_host()
	return {
		"success": true,
		"ok": true,
		"contract_id": active_bounty_contract_id,
		"short_title_vi": String(c_def.get("short_title_vi", "")),
		"stake_paid": stake_cost,
		"reward_bonus": int(c_def.get("reward_bonus", 0)),
		"reason": "",
	}


func accept_contract(contract_id: String, peer_id: int = 1) -> Dictionary:
	return accept_bounty_contract(contract_id, peer_id)


func cancel_bounty_contract(peer_id: int = 1) -> Dictionary:
	if is_in_heist_night and active_bounty_stake_escrowed > 0:
		return {"success": false, "ok": false, "contract_id": active_bounty_contract_id, "reason": "heist_in_progress"}
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_accept_bounty_contract.rpc_id(1, "", peer_id)
		return {"success": true, "ok": true, "contract_id": "", "stake_refunded": active_bounty_stake_escrowed, "reason": ""}

	var refunded: int = 0
	if active_bounty_stake_escrowed > 0 and PlayerProfileStore != null:
		PlayerProfileStore.add_wallet_cash(active_bounty_stake_peer_id, active_bounty_stake_escrowed)
		refunded = active_bounty_stake_escrowed
	active_bounty_contract_id = ""
	active_bounty_stake_peer_id = 1
	active_bounty_stake_escrowed = 0
	bounty_contract_changed.emit("", peer_id)
	_sync_state_if_host()
	return {"success": true, "ok": true, "contract_id": "", "stake_refunded": refunded, "reason": ""}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_accept_bounty_contract(contract_id: String, peer_id: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	accept_bounty_contract(contract_id, actual_peer)


func sell_peer_duffle_items(peer_id: int = 1) -> int:
	if PlayerProfileStore == null:
		return 0
	var popped_items: Array[Dictionary] = PlayerProfileStore.clear_duffle_items(peer_id)
	var total_val: int = 0
	var fresh_val: int = 0
	var prior_val: int = 0
	var fresh_item_cnt: int = 0
	for entry: Dictionary in popped_items:
		var d_id: String = String(entry.get("item_id", ""))
		var def: ItemDef = GameRegistry.get_item(d_id)
		if def == null or not def.is_stolen_loot:
			continue
		if not def.special_clue_tag.is_empty():
			register_collected_clue(def.special_clue_tag)
		var d_cond: float = clampf(float(entry.get("condition_pct", 100.0)), 25.0, 100.0)
		var d_boosted: bool = bool(entry.get("is_decoded_boosted", false))
		var item_v: int = GameRegistry.compute_effective_loot_value(d_id, d_cond, d_boosted)
		var is_prior_d: bool = (
			bool(entry.get("stashed_from_prior_night", false))
			or bool(entry.get("prior_night_extracted", false))
			or bool(entry.get("brought_before_heist", false))
		)
		total_val += item_v
		if is_prior_d:
			prior_val += item_v
		else:
			fresh_val += item_v
			record_item_condition_sample(d_cond)
			fresh_item_cnt += 1
	if fresh_val > 0:
		process_loot_sale(fresh_val)
		if is_in_heist_night and fresh_item_cnt > 1:
			record_heist_stat("items_stolen_count", float(fresh_item_cnt - 1))
	if prior_val > 0:
		var prev_flag: bool = _applying_stealth_bonus_sale
		_applying_stealth_bonus_sale = true
		process_loot_sale(prior_val)
		_applying_stealth_bonus_sale = prev_flag
	return total_val


# --- Season 6: BlackBay 4-Order Client Board (1.75x-2.0x), 8-Slot Hideout Stash & Co-op Spare Keys / Intel ---

func rotate_blackbay_orders(seed_hint: int = -1) -> Array[Dictionary]:
	_blackbay_rotation_counter += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if seed_hint >= 0:
		rng.seed = seed_hint
	else:
		rng.seed = int(
			(current_cycle_index + 1) * 7919
			+ current_day_in_cycle * 1049
			+ _blackbay_rotation_counter * 313
		)

	var chosen_specs: Array[Dictionary] = []
	var used_ids: Dictionary = {}

	# Guarantee 2 stripped car parts + 2 stolen valuables per 4-order rotation
	var car_candidates: Array[Dictionary] = BLACKBAY_CAR_PART_POOL.duplicate(true)
	for _pick_c: int in range(2):
		if car_candidates.is_empty():
			break
		var c_idx: int = rng.randi_range(0, car_candidates.size() - 1)
		var c_spec: Dictionary = car_candidates[c_idx]
		car_candidates.remove_at(c_idx)
		var cid: String = String(c_spec.get("item_id", ""))
		if cid.is_empty() or used_ids.has(cid):
			continue
		if GameRegistry != null and not GameRegistry.is_stolen_loot(cid):
			continue
		used_ids[cid] = true
		chosen_specs.append(c_spec)

	var val_candidates: Array[Dictionary] = BLACKBAY_VALUABLE_POOL.duplicate(true)
	while chosen_specs.size() < BLACKBAY_ORDER_COUNT and not val_candidates.is_empty():
		var v_idx: int = rng.randi_range(0, val_candidates.size() - 1)
		var v_spec: Dictionary = val_candidates[v_idx]
		val_candidates.remove_at(v_idx)
		var vid: String = String(v_spec.get("item_id", ""))
		if vid.is_empty() or used_ids.has(vid):
			continue
		if GameRegistry != null and not GameRegistry.is_stolen_loot(vid):
			continue
		used_ids[vid] = true
		chosen_specs.append(v_spec)

	var built: Array[Dictionary] = []
	for slot_i: int in range(chosen_specs.size()):
		var spec: Dictionary = chosen_specs[slot_i]
		var iid: String = String(spec.get("item_id", ""))
		var mult: float = clampf(float(spec.get("mult", 1.85)), 1.75, 2.00)
		var item_name: String = iid
		var base_val: int = 100
		if GameRegistry != null:
			var def: ItemDef = GameRegistry.get_item(iid)
			if def != null:
				if not def.is_stolen_loot:
					continue
				item_name = def.display_name_vi
				base_val = maxi(def.base_value, 1)
		var target_payout: int = maxi(roundi(float(base_val) * mult), 1)
		built.append({
			"order_id": "bb_r%d_%d" % [_blackbay_rotation_counter, slot_i + 1],
			"slot_index": slot_i,
			"client_alias_vi": String(spec.get("client_vi", "Khách Hàng Ẩn Danh")).strip_edges(),
			"item_id": iid,
			"item_name_vi": item_name,
			"base_value": base_val,
			"multiplier": mult,
			"target_payout": target_payout,
			"fulfilled": false,
			"fulfilled_by_peer": 0,
			"paid_amount": 0,
		})

	blackbay_orders = built
	blackbay_orders_updated.emit(get_blackbay_orders())
	_sync_state_if_host()
	return get_blackbay_orders()


func get_blackbay_orders() -> Array[Dictionary]:
	if blackbay_orders.is_empty():
		rotate_blackbay_orders(101)
	var out: Array[Dictionary] = []
	for ord: Dictionary in blackbay_orders:
		out.append(ord.duplicate(true))
	return out


func get_active_blackbay_orders() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ord: Dictionary in get_blackbay_orders():
		if not bool(ord.get("fulfilled", false)):
			out.append(ord)
	return out


func is_blackbay_target_item(item_id: String) -> bool:
	if item_id.is_empty() or GameRegistry == null or not GameRegistry.is_stolen_loot(item_id):
		return false
	for ord: Dictionary in blackbay_orders:
		if not bool(ord.get("fulfilled", false)) and String(ord.get("item_id", "")) == item_id:
			return true
	return false


func has_active_blackbay_order_for_item(item_id: String) -> bool:
	return is_blackbay_target_item(item_id)


func get_blackbay_multiplier_for_item(item_id: String) -> float:
	if item_id.is_empty() or GameRegistry == null or not GameRegistry.is_stolen_loot(item_id):
		return 1.0
	var best_mult: float = 1.0
	for ord: Dictionary in blackbay_orders:
		if not bool(ord.get("fulfilled", false)) and String(ord.get("item_id", "")) == item_id:
			var m: float = clampf(float(ord.get("multiplier", 1.85)), 1.75, 2.00)
			if m > best_mult:
				best_mult = m
	return best_mult


func get_blackbay_badge_text(item_id: String) -> String:
	if not is_blackbay_target_item(item_id):
		return ""
	var mult: float = get_blackbay_multiplier_for_item(item_id)
	return "[BLACKBAY x%.2f]" % mult


func compute_blackbay_payout(
	item_id: String,
	condition_pct: float = 100.0,
	is_decoded_boosted: bool = false
) -> int:
	if item_id.is_empty() or GameRegistry == null or not GameRegistry.is_stolen_loot(item_id):
		return 0
	var eff_val: int = GameRegistry.compute_effective_loot_value(item_id, condition_pct, is_decoded_boosted)
	var mult: float = get_blackbay_multiplier_for_item(item_id)
	return maxi(roundi(float(eff_val) * mult), 0)


func fulfill_blackbay_order_with_entry(
	item_entry: Dictionary,
	peer_id: int = 1,
	preferred_order_id: String = ""
) -> Dictionary:
	var item_id: String = String(item_entry.get("item_id", "")).strip_edges()
	if item_id.is_empty() or GameRegistry == null:
		return {"ok": false, "success": false, "reason": "empty_item_id", "payout": 0}
	if not GameRegistry.is_stolen_loot(item_id):
		return {"ok": false, "success": false, "reason": "shop_item_banned", "payout": 0}

	var matched_idx: int = -1
	var best_mult: float = 0.0
	for idx: int in range(blackbay_orders.size()):
		var ord: Dictionary = blackbay_orders[idx]
		if bool(ord.get("fulfilled", false)) or String(ord.get("item_id", "")) != item_id:
			continue
		if not preferred_order_id.is_empty() and String(ord.get("order_id", "")) == preferred_order_id:
			matched_idx = idx
			break
		var m: float = clampf(float(ord.get("multiplier", 1.85)), 1.75, 2.00)
		if matched_idx < 0 or m > best_mult:
			matched_idx = idx
			best_mult = m

	if matched_idx < 0:
		return {"ok": false, "success": false, "reason": "no_matching_active_order", "payout": 0}

	if NetworkManager != null and not NetworkManager.is_host():
		var est_cond: float = clampf(float(item_entry.get("condition_pct", 100.0)), 25.0, 100.0)
		var est_boost: bool = bool(item_entry.get("is_decoded_boosted", false))
		var est_payout: int = compute_blackbay_payout(item_id, est_cond, est_boost)
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_fulfill_blackbay_entry.rpc_id(1, item_entry, peer_id, preferred_order_id)
		return {
			"ok": true,
			"success": true,
			"order_id": String(blackbay_orders[matched_idx].get("order_id", "")),
			"item_id": item_id,
			"payout": est_payout,
			"reason": "",
		}

	var matched_ord: Dictionary = blackbay_orders[matched_idx]
	var mult_final: float = clampf(float(matched_ord.get("multiplier", 1.85)), 1.75, 2.00)
	var cond_pct: float = clampf(float(item_entry.get("condition_pct", 100.0)), 25.0, 100.0)
	var is_boosted: bool = bool(item_entry.get("is_decoded_boosted", false))
	var base_eff: int = GameRegistry.compute_effective_loot_value(item_id, cond_pct, is_boosted)
	var payout: int = maxi(roundi(float(base_eff) * mult_final), 1)
	var is_prior_item: bool = (
		bool(item_entry.get("stashed_from_prior_night", false))
		or bool(item_entry.get("prior_night_extracted", false))
		or bool(item_entry.get("brought_before_heist", false))
	)

	var def: ItemDef = GameRegistry.get_item(item_id)
	if def != null and not def.special_clue_tag.is_empty():
		register_collected_clue(def.special_clue_tag)

	matched_ord["fulfilled"] = true
	matched_ord["fulfilled_by_peer"] = peer_id
	matched_ord["paid_amount"] = payout
	blackbay_orders[matched_idx] = matched_ord

	var prev_bonus_guard: bool = _applying_stealth_bonus_sale
	if is_prior_item:
		# Anti-laundering guard (#444 #4): prior-night stashed items pay full BlackBay Quota + Wallet cut
		# WITHOUT inflating tonight's fresh stolen loot stats for Kingpin Contracts or Pure Ghost +30%!
		_applying_stealth_bonus_sale = true
	elif is_in_heist_night:
		record_item_condition_sample(cond_pct)
	var sale_res: Dictionary = process_loot_sale(payout)
	_applying_stealth_bonus_sale = prev_bonus_guard

	var ord_id: String = String(matched_ord.get("order_id", ""))
	blackbay_order_fulfilled.emit(ord_id, item_id, payout, peer_id)
	blackbay_orders_updated.emit(get_blackbay_orders())
	_sync_state_if_host()
	return {
		"ok": true,
		"success": true,
		"order_id": ord_id,
		"item_id": item_id,
		"multiplier": mult_final,
		"payout": payout,
		"was_prior_night_item": is_prior_item,
		"sale_result": sale_res,
		"reason": "",
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_fulfill_blackbay_entry(
	item_entry: Dictionary,
	peer_id: int,
	preferred_order_id: String
) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	fulfill_blackbay_order_with_entry(item_entry, actual_peer, preferred_order_id)


func try_fulfill_blackbay_from_player_or_stash(order_id: String, peer_id: int = 1) -> Dictionary:
	var target_idx: int = -1
	for idx: int in range(blackbay_orders.size()):
		var ord: Dictionary = blackbay_orders[idx]
		if not bool(ord.get("fulfilled", false)) and (order_id.is_empty() or String(ord.get("order_id", "")) == order_id):
			target_idx = idx
			break
	if target_idx < 0:
		return {"ok": false, "success": false, "reason": "order_not_available", "payout": 0}

	var req_item_id: String = String(blackbay_orders[target_idx].get("item_id", ""))
	var req_order_id: String = String(blackbay_orders[target_idx].get("order_id", ""))
	if req_item_id.is_empty() or GameRegistry == null or not GameRegistry.is_stolen_loot(req_item_id):
		return {"ok": false, "success": false, "reason": "shop_item_banned", "payout": 0}

	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_fulfill_blackbay_from_source.rpc_id(1, req_order_id, peer_id)
		return {"ok": true, "success": true, "order_id": req_order_id, "item_id": req_item_id, "payout": compute_blackbay_payout(req_item_id), "reason": ""}

	# 1. Check HideoutStash first
	for s_idx: int in range(hideout_stash_items.size()):
		var s_entry: Dictionary = hideout_stash_items[s_idx]
		if String(s_entry.get("item_id", "")) == req_item_id:
			var popped_stash: Dictionary = withdraw_hideout_stash_item(s_idx, false, peer_id)
			var res_s: Dictionary = fulfill_blackbay_order_with_entry(popped_stash, peer_id, req_order_id)
			res_s["source"] = "hideout_stash"
			return res_s

	# 2. Check Player Hotbar & Duffle
	if PlayerProfileStore != null:
		var hb_items: Array[String] = PlayerProfileStore.get_hotbar_items(peer_id)
		for hb_idx: int in range(hb_items.size()):
			if hb_items[hb_idx] == req_item_id:
				var popped_hb: Dictionary = PlayerProfileStore.pop_hotbar_item_with_meta_at(peer_id, hb_idx)
				var res_hb: Dictionary = fulfill_blackbay_order_with_entry(popped_hb, peer_id, req_order_id)
				res_hb["source"] = "hotbar"
				return res_hb

		var d_items: Array[Dictionary] = PlayerProfileStore.get_duffle_items(peer_id)
		for d_idx: int in range(d_items.size()):
			if String(d_items[d_idx].get("item_id", "")) == req_item_id:
				var chosen_d: Dictionary = d_items[d_idx].duplicate(true)
				d_items.remove_at(d_idx)
				PlayerProfileStore.set_duffle_items(peer_id, d_items)
				var res_df: Dictionary = fulfill_blackbay_order_with_entry(chosen_d, peer_id, req_order_id)
				res_df["source"] = "duffle"
				return res_df

		var carried_meta: Dictionary = PlayerProfileStore.get_carried_item_meta(peer_id)
		if String(carried_meta.get("item_id", "")) == req_item_id:
			var c_tree: SceneTree = _get_active_scene_tree()
			if c_tree != null:
				for p_node: Node in c_tree.get_nodes_in_group("players"):
					if p_node == null or not is_instance_valid(p_node):
						continue
					var p_pid: int = int(p_node.get("peer_id")) if "peer_id" in p_node else p_node.get_multiplayer_authority()
					if p_pid == peer_id and "carried_heavy_node" in p_node:
						var h_obj: Variant = p_node.get("carried_heavy_node")
						if h_obj is Node and is_instance_valid(h_obj as Node):
							if "is_sold_or_consumed" in (h_obj as Node):
								(h_obj as Node).set("is_sold_or_consumed", true)
							(h_obj as Node).queue_free()
							p_node.set("carried_heavy_node", null)
			PlayerProfileStore.clear_carried_item_meta(peer_id)
			var res_cr: Dictionary = fulfill_blackbay_order_with_entry(carried_meta, peer_id, req_order_id)
			res_cr["source"] = "carried"
			return res_cr

	# 3. Check live TeamVan3D cargo (or van_cargo_manifest in Hideout/Heist)
	var tree: SceneTree = _get_active_scene_tree()
	if tree != null:
		for van_node: Node in tree.get_nodes_in_group("team_van"):
			if van_node == null or not is_instance_valid(van_node) or not van_node.has_method("get_cargo_items"):
				continue
			var cargo_list: Array = van_node.call("get_cargo_items") as Array
			for c_var: Variant in cargo_list:
				if not (c_var is Object):
					continue
				var c_obj: Object = c_var as Object
				if c_obj == null or not is_instance_valid(c_obj):
					continue
				if "is_sold_or_consumed" in c_obj and bool(c_obj.get("is_sold_or_consumed")):
					continue
				var c_id: String = String(c_obj.get("item_id")) if "item_id" in c_obj else ""
				if c_id != req_item_id:
					continue
				var v_entry: Dictionary = {
					"item_id": c_id,
					"condition_pct": clampf(float(c_obj.get("condition_pct")), 25.0, 100.0) if "condition_pct" in c_obj else 100.0,
					"is_decoded_boosted": bool(c_obj.get("is_decoded_boosted")) if "is_decoded_boosted" in c_obj else false,
					"brought_before_heist": ("brought_before_heist" in c_obj and bool(c_obj.get("brought_before_heist"))),
					"prior_night_extracted": (
						("prior_night_extracted" in c_obj and bool(c_obj.get("prior_night_extracted")))
						or (c_obj.has_meta("prior_night_extracted") and bool(c_obj.get_meta("prior_night_extracted")))
						or (c_obj.has_meta("counted_in_prior_night") and bool(c_obj.get_meta("counted_in_prior_night")))
					),
					"stashed_from_prior_night": (
						("stashed_from_prior_night" in c_obj and bool(c_obj.get("stashed_from_prior_night")))
						or (c_obj.has_meta("stashed_from_prior_night") and bool(c_obj.get_meta("stashed_from_prior_night")))
					),
				}
				if "is_sold_or_consumed" in c_obj:
					c_obj.set("is_sold_or_consumed", true)
				if c_obj is Node:
					(c_obj as Node).queue_free()
				var res_v: Dictionary = fulfill_blackbay_order_with_entry(v_entry, peer_id, req_order_id)
				res_v["source"] = "team_van"
				return res_v

	for m_idx: int in range(van_cargo_manifest.size()):
		if String(van_cargo_manifest[m_idx].get("item_id", "")) == req_item_id:
			var m_entry: Dictionary = van_cargo_manifest[m_idx].duplicate(true)
			van_cargo_manifest.remove_at(m_idx)
			var res_m: Dictionary = fulfill_blackbay_order_with_entry(m_entry, peer_id, req_order_id)
			res_m["source"] = "van_manifest"
			return res_m

	# 4. Check live Hideout floor / SellZone / Van-side heavy & light WorldItem3Ds (#473 #7)
	if tree != null:
		var in_hideout_scene: bool = (not is_in_heist_night) or (not tree.get_nodes_in_group("hideout_map").is_empty())
		for wi_node: Node in tree.get_nodes_in_group("world_item"):
			if wi_node == null or not is_instance_valid(wi_node) or wi_node.is_queued_for_deletion():
				continue
			if "is_sold_or_consumed" in wi_node and bool(wi_node.get("is_sold_or_consumed")):
				continue
			var wi_id: String = String(wi_node.get("item_id")) if "item_id" in wi_node else ""
			if wi_id != req_item_id:
				continue
			var wi_stolen: bool = (
				bool(wi_node.get("is_stolen_loot"))
				if "is_stolen_loot" in wi_node
				else GameRegistry.is_stolen_loot(wi_id)
			)
			if not wi_stolen:
				continue
			var eligible_floor: bool = in_hideout_scene
			if not eligible_floor and wi_node is Node3D:
				var wi_pos: Vector3 = (wi_node as Node3D).global_position
				for anchor_grp: String in ["team_van", "hydraulic_car_lift"]:
					for anc: Node in tree.get_nodes_in_group(anchor_grp):
						if anc is Node3D and is_instance_valid(anc) and wi_pos.distance_to((anc as Node3D).global_position) <= 9.5:
							eligible_floor = true
							break
					if eligible_floor:
						break
			if not eligible_floor:
				continue
			var floor_entry: Dictionary = {
				"item_id": wi_id,
				"condition_pct": clampf(float(wi_node.get("condition_pct")), 25.0, 100.0) if "condition_pct" in wi_node else 100.0,
				"is_decoded_boosted": bool(wi_node.get("is_decoded_boosted")) if "is_decoded_boosted" in wi_node else false,
				"brought_before_heist": in_hideout_scene or ("brought_before_heist" in wi_node and bool(wi_node.get("brought_before_heist"))),
				"prior_night_extracted": (
					in_hideout_scene
					or ("prior_night_extracted" in wi_node and bool(wi_node.get("prior_night_extracted")))
					or (wi_node.has_meta("prior_night_extracted") and bool(wi_node.get_meta("prior_night_extracted")))
					or (wi_node.has_meta("counted_in_prior_night") and bool(wi_node.get_meta("counted_in_prior_night")))
				),
				"stashed_from_prior_night": (
					("stashed_from_prior_night" in wi_node and bool(wi_node.get("stashed_from_prior_night")))
					or (wi_node.has_meta("stashed_from_prior_night") and bool(wi_node.get_meta("stashed_from_prior_night")))
				),
			}
			if "is_sold_or_consumed" in wi_node:
				wi_node.set("is_sold_or_consumed", true)
			wi_node.queue_free()
			var res_fl: Dictionary = fulfill_blackbay_order_with_entry(floor_entry, peer_id, req_order_id)
			res_fl["source"] = "hideout_floor" if in_hideout_scene else "van_floor"
			return res_fl

	return {"ok": false, "success": false, "reason": "missing_item", "item_id": req_item_id, "payout": 0}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_fulfill_blackbay_from_source(order_id: String, peer_id: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	try_fulfill_blackbay_from_player_or_stash(order_id, actual_peer)


func _normalize_stash_entry_dict(raw: Dictionary) -> Dictionary:
	var item_id: String = String(raw.get("item_id", "")).strip_edges()
	if item_id.is_empty() or GameRegistry == null or not GameRegistry.is_stolen_loot(item_id):
		return {}
	var def: ItemDef = GameRegistry.get_item(item_id)
	var canonical_id: String = def.id if def != null else item_id
	var cond_pct: float = clampf(float(raw.get("condition_pct", 100.0)), 25.0, 100.0)
	var is_boosted: bool = bool(raw.get("is_decoded_boosted", false))
	var hidden_bal: int = maxi(int(raw.get("hidden_balance", 0)), 0)
	var eff_val: int = GameRegistry.compute_effective_loot_value(canonical_id, cond_pct, is_boosted)
	return {
		"item_id": canonical_id,
		"item_name_vi": def.display_name_vi if def != null else canonical_id,
		"is_heavy_two_hand": def.is_heavy() if def != null else false,
		"condition_pct": cond_pct,
		"is_decoded_boosted": is_boosted,
		"hidden_balance": hidden_bal,
		"effective_value": eff_val,
		"stashed_from_prior_night": true,
		"prior_night_extracted": true,
		"brought_before_heist": true,
	}


func get_hideout_stash_capacity() -> int:
	return MAX_HIDEOUT_STASH_SLOTS


func get_hideout_stash_count() -> int:
	return hideout_stash_items.size()


func can_stash_item(item_id: String) -> bool:
	if item_id.is_empty() or GameRegistry == null:
		return false
	if not GameRegistry.is_stolen_loot(item_id):
		return false
	return hideout_stash_items.size() < MAX_HIDEOUT_STASH_SLOTS


func get_hideout_stash_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for idx: int in range(hideout_stash_items.size()):
		var norm: Dictionary = _normalize_stash_entry_dict(hideout_stash_items[idx])
		if norm.is_empty():
			continue
		var iid: String = String(norm.get("item_id", ""))
		norm["slot_index"] = idx
		norm["is_blackbay_match"] = is_blackbay_target_item(iid)
		norm["blackbay_multiplier"] = get_blackbay_multiplier_for_item(iid)
		norm["blackbay_payout"] = compute_blackbay_payout(
			iid,
			float(norm.get("condition_pct", 100.0)),
			bool(norm.get("is_decoded_boosted", false))
		)
		out.append(norm)
	return out


func stash_hideout_item(
	item_or_dict: Variant,
	condition_pct: float = 100.0,
	is_decoded_boosted: bool = false,
	peer_id: int = 1
) -> Dictionary:
	var raw_dict: Dictionary = {}
	if item_or_dict is String:
		raw_dict = {
			"item_id": String(item_or_dict),
			"condition_pct": condition_pct,
			"is_decoded_boosted": is_decoded_boosted,
		}
	elif item_or_dict is Dictionary:
		raw_dict = (item_or_dict as Dictionary).duplicate(true)
	elif item_or_dict is Object:
		var obj: Object = item_or_dict as Object
		if obj != null and is_instance_valid(obj) and "item_id" in obj:
			raw_dict = {
				"item_id": String(obj.get("item_id")),
				"condition_pct": float(obj.get("condition_pct")) if "condition_pct" in obj else condition_pct,
				"is_decoded_boosted": bool(obj.get("is_decoded_boosted")) if "is_decoded_boosted" in obj else is_decoded_boosted,
				"hidden_balance": int(obj.get("hidden_balance")) if "hidden_balance" in obj else 0,
			}

	var check_id: String = String(raw_dict.get("item_id", "")).strip_edges()
	if check_id.is_empty() or GameRegistry == null or not GameRegistry.is_stolen_loot(check_id):
		return {"ok": false, "success": false, "reason": "not_stolen_loot", "stash_count": hideout_stash_items.size()}
	if hideout_stash_items.size() >= MAX_HIDEOUT_STASH_SLOTS:
		return {"ok": false, "success": false, "reason": "stash_full", "stash_count": hideout_stash_items.size()}

	var norm: Dictionary = _normalize_stash_entry_dict(raw_dict)
	if norm.is_empty():
		return {"ok": false, "success": false, "reason": "invalid_item", "stash_count": hideout_stash_items.size()}

	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_stash_hideout_item.rpc_id(1, norm, peer_id)
		return {
			"ok": true,
			"success": true,
			"slot_index": hideout_stash_items.size(),
			"entry": norm.duplicate(true),
			"stash_count": mini(hideout_stash_items.size() + 1, MAX_HIDEOUT_STASH_SLOTS),
			"reason": "",
		}

	hideout_stash_items.append(norm)
	var slot_idx: int = hideout_stash_items.size() - 1
	var tree: SceneTree = _get_active_scene_tree()
	if tree != null and tree.root != null:
		var sfx_node: Node = tree.root.get_node_or_null("SfxManager")
		if sfx_node != null and sfx_node.has_method("play_ui"):
			sfx_node.call("play_ui", "pocket_stash", -2.5)
	hideout_stash_updated.emit(get_hideout_stash_items())
	_sync_state_if_host()
	return {
		"ok": true,
		"success": true,
		"slot_index": slot_idx,
		"entry": norm.duplicate(true),
		"stash_count": hideout_stash_items.size(),
		"reason": "",
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_stash_hideout_item(entry: Dictionary, peer_id: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	stash_hideout_item(entry, 100.0, false, actual_peer)


func withdraw_hideout_stash_item(
	slot_index: int = -1,
	prefer_blackbay_match: bool = true,
	peer_id: int = 1
) -> Dictionary:
	if hideout_stash_items.is_empty():
		return {}

	var chosen_idx: int = -1
	if slot_index >= 0 and slot_index < hideout_stash_items.size():
		chosen_idx = slot_index
	elif prefer_blackbay_match:
		var best_payout: int = -1
		for idx: int in range(hideout_stash_items.size()):
			var entry: Dictionary = hideout_stash_items[idx]
			var iid: String = String(entry.get("item_id", ""))
			if is_blackbay_target_item(iid):
				var p: int = compute_blackbay_payout(
					iid,
					float(entry.get("condition_pct", 100.0)),
					bool(entry.get("is_decoded_boosted", false))
				)
				if p > best_payout:
					best_payout = p
					chosen_idx = idx
	if chosen_idx < 0:
		chosen_idx = hideout_stash_items.size() - 1

	var preview_entry: Dictionary = _normalize_stash_entry_dict(hideout_stash_items[chosen_idx])
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_withdraw_hideout_stash_item.rpc_id(1, chosen_idx, peer_id)
		return preview_entry

	var popped: Dictionary = _normalize_stash_entry_dict(hideout_stash_items[chosen_idx])
	hideout_stash_items.remove_at(chosen_idx)
	popped["stashed_from_prior_night"] = true
	popped["prior_night_extracted"] = true
	popped["brought_before_heist"] = true

	var popped_id: String = String(popped.get("item_id", ""))
	if is_in_heist_night and not popped_id.is_empty():
		_pre_heist_smuggled_stolen_counts[popped_id] = int(_pre_heist_smuggled_stolen_counts.get(popped_id, 0)) + 1

	hideout_stash_updated.emit(get_hideout_stash_items())
	_sync_state_if_host()
	return popped


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_withdraw_hideout_stash_item(slot_index: int, peer_id: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	withdraw_hideout_stash_item(slot_index, false, actual_peer)


func stash_peer_selected_hotbar_item(peer_id: int = 1, slot_index: int = -1) -> Dictionary:
	if PlayerProfileStore == null or GameRegistry == null:
		return {"ok": false, "success": false, "reason": "no_profile_store"}
	if hideout_stash_items.size() >= MAX_HIDEOUT_STASH_SLOTS:
		return {"ok": false, "success": false, "reason": "stash_full"}

	var hb_items: Array[String] = PlayerProfileStore.get_hotbar_items(peer_id)
	var target_slot: int = slot_index
	if target_slot < 0 or target_slot >= hb_items.size():
		var sel: int = PlayerProfileStore.get_selected_hotbar_slot(peer_id)
		if sel >= 0 and sel < hb_items.size() and not hb_items[sel].is_empty() and GameRegistry.is_stolen_loot(hb_items[sel]):
			target_slot = sel
		else:
			for idx: int in range(hb_items.size()):
				if not hb_items[idx].is_empty() and GameRegistry.is_stolen_loot(hb_items[idx]):
					target_slot = idx
					break
	if target_slot < 0 or target_slot >= hb_items.size() or hb_items[target_slot].is_empty():
		return {"ok": false, "success": false, "reason": "no_stolen_loot_in_hotbar"}
	if not GameRegistry.is_stolen_loot(hb_items[target_slot]):
		return {"ok": false, "success": false, "reason": "not_stolen_loot"}

	var meta: Dictionary = PlayerProfileStore.pop_hotbar_item_with_meta_at(peer_id, target_slot)
	if meta.is_empty():
		return {"ok": false, "success": false, "reason": "empty_slot"}
	var res: Dictionary = stash_hideout_item(meta, 100.0, false, peer_id)
	if not bool(res.get("ok", false)):
		PlayerProfileStore.add_hotbar_item(peer_id, String(meta.get("item_id", "")), meta)
	return res


func withdraw_stash_to_peer_hotbar(peer_id: int = 1, stash_index: int = -1) -> Dictionary:
	if PlayerProfileStore == null or GameRegistry == null:
		return {"ok": false, "success": false, "reason": "no_profile_store"}
	if hideout_stash_items.is_empty():
		return {"ok": false, "success": false, "reason": "stash_empty"}
	if not PlayerProfileStore.has_hotbar_free_slot(peer_id):
		return {"ok": false, "success": false, "reason": "hotbar_full"}

	var idx: int = stash_index if (stash_index >= 0 and stash_index < hideout_stash_items.size()) else (hideout_stash_items.size() - 1)
	var candidate: Dictionary = hideout_stash_items[idx]
	var cid: String = String(candidate.get("item_id", ""))
	if GameRegistry.is_heavy_item(cid):
		return {"ok": false, "success": false, "reason": "heavy_item_requires_locker", "item_id": cid}

	var popped: Dictionary = withdraw_hideout_stash_item(idx, false, peer_id)
	if popped.is_empty():
		return {"ok": false, "success": false, "reason": "withdraw_failed"}
	var slot_added: int = PlayerProfileStore.add_hotbar_item(peer_id, String(popped.get("item_id", "")), {
		"condition_pct": float(popped.get("condition_pct", 100.0)),
		"is_decoded_boosted": bool(popped.get("is_decoded_boosted", false)),
		"hidden_balance": int(popped.get("hidden_balance", 0)),
		"stashed_from_prior_night": true,
		"prior_night_extracted": true,
		"brought_before_heist": true,
	})
	if slot_added < 0:
		stash_hideout_item(popped, 100.0, false, peer_id)
		return {"ok": false, "success": false, "reason": "hotbar_full"}
	return {"ok": true, "success": true, "item_id": cid, "hotbar_slot": slot_added, "entry": popped}


func collect_house_spare_key(house_id: String, peer_id: int = 1) -> bool:
	var clean_id: String = house_id.strip_edges().to_lower()
	if clean_id.is_empty():
		return false
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_collect_spare_key.rpc_id(1, clean_id, peer_id)
		collected_house_spare_keys[clean_id] = true
		return true

	var was_new: bool = not bool(collected_house_spare_keys.get(clean_id, false))
	collected_house_spare_keys[clean_id] = true
	if was_new:
		spare_key_collected.emit(clean_id, peer_id)
	_sync_state_if_host()
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_collect_spare_key(house_id: String, peer_id: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	var actual_peer: int = sender if sender > 0 else peer_id
	collect_house_spare_key(house_id, actual_peer)


func has_house_spare_key(house_id: String) -> bool:
	var clean_id: String = house_id.strip_edges().to_lower()
	if clean_id.is_empty():
		return false
	return bool(collected_house_spare_keys.get(clean_id, false))


func get_collected_spare_keys() -> Array[String]:
	var out: Array[String] = []
	for k: Variant in collected_house_spare_keys.keys():
		if bool(collected_house_spare_keys[k]):
			out.append(String(k))
	out.sort()
	return out


func collect_car_key_fob(car_or_house_id: String = "any", _peer_id: int = 1) -> bool:
	var clean_id: String = car_or_house_id.strip_edges().to_lower()
	if clean_id.is_empty():
		clean_id = "any"
	collected_car_key_fobs[clean_id] = true
	var meta_fobs: Dictionary = (
		get_meta("collected_car_fobs") as Dictionary
		if (has_meta("collected_car_fobs") and get_meta("collected_car_fobs") is Dictionary)
		else {}
	)
	meta_fobs[clean_id] = true
	meta_fobs[car_or_house_id.strip_edges()] = true
	set_meta("collected_car_fobs", meta_fobs)
	_sync_state_if_host()
	return true


func has_car_key_fob(car_or_house_id: String) -> bool:
	var raw_key: String = car_or_house_id.strip_edges()
	var clean_id: String = raw_key.to_lower()
	if bool(collected_car_key_fobs.get("any", false)) or (not clean_id.is_empty() and bool(collected_car_key_fobs.get(clean_id, false))):
		return true
	if has_meta("collected_car_fobs") and get_meta("collected_car_fobs") is Dictionary:
		var fobs_d: Dictionary = get_meta("collected_car_fobs") as Dictionary
		if bool(fobs_d.get("any", false)) or bool(fobs_d.get(raw_key, false)) or bool(fobs_d.get(clean_id, false)):
			return true
	return false


func reveal_house_intel(house_id: String, intel_data: Dictionary = {}) -> void:
	var clean_id: String = house_id.strip_edges().to_lower()
	if clean_id.is_empty():
		return
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_request_reveal_house_intel.rpc_id(1, clean_id, intel_data)
		var local_merged: Dictionary = get_revealed_house_intel(clean_id)
		for ik: Variant in intel_data.keys():
			local_merged[String(ik)] = intel_data[ik]
		local_merged["house_id"] = clean_id
		local_merged["revealed"] = true
		revealed_house_intel[clean_id] = local_merged
		return

	var merged: Dictionary = get_revealed_house_intel(clean_id)
	for k: Variant in intel_data.keys():
		merged[String(k)] = intel_data[k]
	merged["house_id"] = clean_id
	merged["revealed"] = true
	revealed_house_intel[clean_id] = merged
	house_intel_revealed.emit(clean_id, merged.duplicate(true))
	_sync_state_if_host()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_reveal_house_intel(house_id: String, intel_data: Dictionary) -> void:
	if NetworkManager != null and NetworkManager.is_host():
		reveal_house_intel(house_id, intel_data)


func is_house_intel_revealed(house_id: String) -> bool:
	var clean_id: String = house_id.strip_edges().to_lower()
	if clean_id.is_empty() or not revealed_house_intel.has(clean_id):
		return false
	var entry: Variant = revealed_house_intel.get(clean_id)
	if entry is Dictionary:
		return bool((entry as Dictionary).get("revealed", true))
	return bool(entry)


func get_revealed_house_intel(house_id: String) -> Dictionary:
	var clean_id: String = house_id.strip_edges().to_lower()
	if clean_id.is_empty() or not revealed_house_intel.has(clean_id):
		return {}
	var entry: Variant = revealed_house_intel.get(clean_id)
	if entry is Dictionary:
		return (entry as Dictionary).duplicate(true)
	return {"house_id": clean_id, "revealed": bool(entry)}


# --- Multiplayer State Sync ---

func _sync_state_if_host() -> void:
	if NetworkManager == null or not is_inside_tree():
		return
	if NetworkManager.is_online_multiplayer and NetworkManager.is_host() and multiplayer.multiplayer_peer != null:
		_rpc_sync_session_state.rpc({
			"game_mode": game_mode,
			"current_cycle_index": current_cycle_index,
			"highest_quota_milestone_reached": highest_quota_milestone_reached,
			"current_day_in_cycle": current_day_in_cycle,
			"base_quota_target": base_quota_target,
			"current_quota_target": current_quota_target,
			"current_quota_progress": current_quota_progress,
			"is_in_heist_night": is_in_heist_night,
			"active_heist_map_id": active_heist_map_id,
			"night_elapsed_seconds": night_elapsed_seconds,
			"wanted_stars": wanted_stars,
			"is_wanted_evading": is_wanted_evading,
			"wanted_cooldown_remaining": wanted_cooldown_remaining,
			"wanted_cooldown_total": wanted_cooldown_total,
			"unlocked_maps": unlocked_maps,
			"map_unlock_contributions": map_unlock_contributions,
			"collected_clues": collected_clues,
			"van_cargo_manifest": van_cargo_manifest,
			"hideout_bed_lv": hideout_bed_lv,
			"hideout_conditioning_lv": hideout_conditioning_lv,
			"van_armored_shelves_lv": van_armored_shelves_lv,
			"van_field_radar_lv": van_field_radar_lv,
			"van_quick_extract_lv": van_quick_extract_lv,
			"active_daily_perk": active_daily_perk,
			"police_bribe_shield_used": police_bribe_shield_used,
			"has_insider_intel": has_insider_intel,
			"active_bounty_contract_id": active_bounty_contract_id,
			"active_bounty_stake_peer_id": active_bounty_stake_peer_id,
			"active_bounty_stake_escrowed": active_bounty_stake_escrowed,
			"blackbay_orders": blackbay_orders,
			"hideout_stash_items": hideout_stash_items,
			"collected_house_spare_keys": collected_house_spare_keys,
			"revealed_house_intel": revealed_house_intel,
		})


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_session_state(state: Dictionary) -> void:
	game_mode = int(state.get("game_mode", game_mode))
	current_cycle_index = int(state.get("current_cycle_index", current_cycle_index))
	highest_quota_milestone_reached = int(
		state.get("highest_quota_milestone_reached", highest_quota_milestone_reached)
	)
	current_day_in_cycle = int(state.get("current_day_in_cycle", current_day_in_cycle))
	base_quota_target = int(state.get("base_quota_target", base_quota_target))
	current_quota_target = int(state.get("current_quota_target", current_quota_target))
	current_quota_progress = int(state.get("current_quota_progress", current_quota_progress))
	is_in_heist_night = bool(state.get("is_in_heist_night", is_in_heist_night))
	active_heist_map_id = String(state.get("active_heist_map_id", active_heist_map_id))
	night_elapsed_seconds = float(state.get("night_elapsed_seconds", night_elapsed_seconds))
	var new_stars: int = int(state.get("wanted_stars", wanted_stars))
	unlocked_maps = (state.get("unlocked_maps", unlocked_maps) as Dictionary).duplicate(true)
	map_unlock_contributions = (state.get("map_unlock_contributions", {}) as Dictionary).duplicate(true)
	collected_clues = (state.get("collected_clues", {}) as Dictionary).duplicate(true)

	if state.has("van_cargo_manifest") and state["van_cargo_manifest"] is Array:
		var raw_van: Array = state["van_cargo_manifest"] as Array
		var synced_van: Array[Dictionary] = []
		for entry: Variant in raw_van:
			if entry is Dictionary:
				synced_van.append((entry as Dictionary).duplicate(true))
		van_cargo_manifest = synced_van

	var prev_bed: int = hideout_bed_lv
	var prev_cond: int = hideout_conditioning_lv
	var prev_shelves: int = van_armored_shelves_lv
	var prev_radar: int = van_field_radar_lv
	var prev_extract: int = van_quick_extract_lv
	var prev_perk: String = active_daily_perk
	var prev_intel: bool = has_insider_intel
	var prev_contract: String = active_bounty_contract_id
	hideout_bed_lv = clampi(int(state.get("hideout_bed_lv", hideout_bed_lv)), 0, 2)
	hideout_conditioning_lv = clampi(int(state.get("hideout_conditioning_lv", hideout_conditioning_lv)), 0, 2)
	van_armored_shelves_lv = clampi(int(state.get("van_armored_shelves_lv", van_armored_shelves_lv)), 0, 2)
	van_field_radar_lv = clampi(int(state.get("van_field_radar_lv", van_field_radar_lv)), 0, 2)
	van_quick_extract_lv = clampi(int(state.get("van_quick_extract_lv", van_quick_extract_lv)), 0, 2)
	active_daily_perk = String(state.get("active_daily_perk", active_daily_perk))
	police_bribe_shield_used = bool(state.get("police_bribe_shield_used", police_bribe_shield_used))
	has_insider_intel = bool(state.get("has_insider_intel", has_insider_intel))
	active_bounty_contract_id = String(state.get("active_bounty_contract_id", active_bounty_contract_id))
	active_bounty_stake_peer_id = int(state.get("active_bounty_stake_peer_id", active_bounty_stake_peer_id))
	active_bounty_stake_escrowed = maxi(int(state.get("active_bounty_stake_escrowed", active_bounty_stake_escrowed)), 0)
	if hideout_bed_lv != prev_bed:
		hideout_furniture_upgraded.emit("bed", hideout_bed_lv, 1)
		_notify_all_profiles_for_furniture()
	if hideout_conditioning_lv != prev_cond:
		hideout_furniture_upgraded.emit("conditioning", hideout_conditioning_lv, 1)
		_notify_all_profiles_for_furniture()
	if van_armored_shelves_lv != prev_shelves:
		van_upgraded.emit("armored_cargo_shelves", van_armored_shelves_lv, 1)
	if van_field_radar_lv != prev_radar:
		van_upgraded.emit("field_scanner_radar", van_field_radar_lv, 1)
	if van_quick_extract_lv != prev_extract:
		van_upgraded.emit("quick_extract_booster", van_quick_extract_lv, 1)
	if active_daily_perk != prev_perk:
		daily_perk_changed.emit(active_daily_perk, false, 1)
	if has_insider_intel != prev_intel:
		insider_intel_changed.emit(has_insider_intel)
	if active_bounty_contract_id != prev_contract:
		bounty_contract_changed.emit(active_bounty_contract_id, active_bounty_stake_peer_id)

	if state.has("blackbay_orders") and state["blackbay_orders"] is Array:
		var raw_bb: Array = state["blackbay_orders"] as Array
		var synced_bb: Array[Dictionary] = []
		for bb_e: Variant in raw_bb:
			if bb_e is Dictionary:
				synced_bb.append((bb_e as Dictionary).duplicate(true))
		blackbay_orders = synced_bb
		blackbay_orders_updated.emit(get_blackbay_orders())

	if state.has("hideout_stash_items") and state["hideout_stash_items"] is Array:
		var raw_st: Array = state["hideout_stash_items"] as Array
		var synced_st: Array[Dictionary] = []
		for st_e: Variant in raw_st:
			if st_e is Dictionary and synced_st.size() < MAX_HIDEOUT_STASH_SLOTS:
				var norm_st: Dictionary = _normalize_stash_entry_dict(st_e as Dictionary)
				if not norm_st.is_empty():
					synced_st.append(norm_st)
		hideout_stash_items = synced_st
		hideout_stash_updated.emit(get_hideout_stash_items())

	if state.has("collected_house_spare_keys") and state["collected_house_spare_keys"] is Dictionary:
		var prev_keys: Dictionary = collected_house_spare_keys.duplicate(true)
		collected_house_spare_keys = (state["collected_house_spare_keys"] as Dictionary).duplicate(true)
		for hk: Variant in collected_house_spare_keys.keys():
			var hk_str: String = String(hk)
			if bool(collected_house_spare_keys[hk]) and not bool(prev_keys.get(hk_str, false)):
				spare_key_collected.emit(hk_str, 1)

	if state.has("revealed_house_intel") and state["revealed_house_intel"] is Dictionary:
		var prev_hi: Dictionary = revealed_house_intel.duplicate(true)
		revealed_house_intel = (state["revealed_house_intel"] as Dictionary).duplicate(true)
		for ik: Variant in revealed_house_intel.keys():
			var ik_str: String = String(ik)
			if not prev_hi.has(ik_str) and revealed_house_intel[ik] is Dictionary:
				house_intel_revealed.emit(ik_str, (revealed_house_intel[ik] as Dictionary).duplicate(true))

	quota_updated.emit(current_quota_progress, current_quota_target)
	day_changed.emit(current_day_in_cycle, current_cycle_index)
	set_wanted_stars(new_stars)
	if state.has("is_wanted_evading"):
		is_wanted_evading = bool(state.get("is_wanted_evading", is_wanted_evading))
	if state.has("wanted_cooldown_total"):
		wanted_cooldown_total = float(state.get("wanted_cooldown_total", wanted_cooldown_total))
	if state.has("wanted_cooldown_remaining"):
		wanted_cooldown_remaining = float(state.get("wanted_cooldown_remaining", wanted_cooldown_remaining))
	wanted_evasion_updated.emit(
		wanted_stars,
		is_wanted_evading,
		wanted_cooldown_remaining,
		wanted_cooldown_total
	)
	night_clock_updated.emit(get_formatted_clock(), night_elapsed_seconds, NIGHT_DURATION_REAL_SECONDS)


func _broadcast_clock_if_host() -> void:
	if NetworkManager == null or not is_inside_tree():
		return
	if NetworkManager.is_online_multiplayer and NetworkManager.is_host() and multiplayer.multiplayer_peer != null:
		_rpc_sync_night_clock.rpc(night_elapsed_seconds)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_night_clock(elapsed_sec: float) -> void:
	var prev_hour_idx: int = _get_night_hour_index_from_elapsed(night_elapsed_seconds)
	night_elapsed_seconds = elapsed_sec
	var new_hour_idx: int = _get_night_hour_index_from_elapsed(night_elapsed_seconds)
	night_clock_updated.emit(get_formatted_clock(), night_elapsed_seconds, NIGHT_DURATION_REAL_SECONDS)
	if is_in_heist_night:
		_emit_crossed_hour_chimes(prev_hour_idx, new_hour_idx)
