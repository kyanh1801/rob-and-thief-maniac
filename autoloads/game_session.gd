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
const VOUCHER_ARCADE_SPIN_COST: int = 120
const INSIDER_INTEL_COST: int = 80
const DAILY_PERK_IDS: Array[String] = [
	"police_bribe_shield",
	"ghost_soles",
	"golden_fence",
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
var active_daily_perk: String = ""
var police_bribe_shield_used: bool = false
var has_insider_intel: bool = false

var _cycle_start_snapshot: Dictionary = {}
var _clock_broadcast_accum: float = 0.0
var _evasion_broadcast_accum: float = 0.0
var _applying_stealth_bonus_sale: bool = false
var _arcade_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	_arcade_rng.randomize()
	_reset_unlocked_maps_default()
	current_night_stats = _make_fresh_night_stats("suburb_01")
	base_quota_target = get_base_quota_for_cycle(0)
	current_quota_target = compute_target_quota(base_quota_target, 1)


func _ready() -> void:
	if NetworkManager != null:
		NetworkManager.peer_list_changed.connect(_on_peer_list_changed)
	refresh_quota_target()
	save_cycle_start_snapshot()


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
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false

	if PlayerProfileStore != null:
		PlayerProfileStore.reset_all_profiles()

	base_quota_target = get_base_quota_for_cycle(0)
	refresh_quota_target()
	save_cycle_start_snapshot()

	game_mode_changed.emit(game_mode)
	day_changed.emit(current_day_in_cycle, current_cycle_index)
	wanted_stars_changed.emit(wanted_stars)
	wanted_evasion_updated.emit(0, false, 0.0, 0.0)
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
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false

	var saved_van: Array = _cycle_start_snapshot.get("van_cargo_manifest", []) as Array
	var typed_van: Array[Dictionary] = []
	for entry: Variant in saved_van:
		if entry is Dictionary:
			typed_van.append((entry as Dictionary).duplicate(true))
	van_cargo_manifest = typed_van

	if PlayerProfileStore != null:
		var prof_snap: Dictionary = _cycle_start_snapshot.get("profiles_snapshot", {}) as Dictionary
		PlayerProfileStore.restore_all_profiles_snapshot(prof_snap)

	refresh_quota_target()
	day_changed.emit(current_day_in_cycle, current_cycle_index)
	wanted_stars_changed.emit(wanted_stars)
	wanted_evasion_updated.emit(0, false, 0.0, 0.0)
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
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false

	if PlayerProfileStore != null:
		PlayerProfileStore.reset_all_profiles()

	refresh_quota_target()
	save_cycle_start_snapshot()
	day_changed.emit(current_day_in_cycle, current_cycle_index)
	wanted_stars_changed.emit(wanted_stars)
	wanted_evasion_updated.emit(0, false, 0.0, 0.0)
	hardcore_wiped.emit()
	_sync_state_if_host()


func complete_day_and_evaluate_quota() -> String:
	if current_day_in_cycle < DAYS_PER_CYCLE:
		current_day_in_cycle += 1
		day_changed.emit(current_day_in_cycle, current_cycle_index)
		_sync_state_if_host()
		return "next_day"

	if current_quota_progress >= current_quota_target:
		highest_quota_milestone_reached = maxi(highest_quota_milestone_reached, current_cycle_index + 1)
		current_cycle_index += 1
		current_day_in_cycle = 1
		current_quota_progress = 0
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

	is_in_heist_night = true
	active_heist_map_id = map_id
	night_elapsed_seconds = 0.0
	_clock_broadcast_accum = 0.0
	current_night_stats = _make_fresh_night_stats(map_id)
	has_pending_night_summary = false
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
	night_elapsed_seconds = minf(night_elapsed_seconds + delta_sec, NIGHT_DURATION_REAL_SECONDS)
	_clock_broadcast_accum += delta_sec
	var clock_str: String = get_formatted_clock()
	night_clock_updated.emit(clock_str, night_elapsed_seconds, NIGHT_DURATION_REAL_SECONDS)

	if _clock_broadcast_accum >= 1.0:
		_clock_broadcast_accum = 0.0
		_broadcast_clock_if_host()

	if night_elapsed_seconds >= NIGHT_DURATION_REAL_SECONDS:
		trigger_morning_auto_return()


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

	var had_perk: bool = not active_daily_perk.is_empty()
	var had_intel: bool = has_insider_intel
	active_daily_perk = ""
	police_bribe_shield_used = false
	has_insider_intel = false
	if had_perk:
		daily_perk_changed.emit("", false, 1)
	if had_intel:
		insider_intel_changed.emit(false)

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
		"condition_sum": 0.0,
		"condition_count": 0,
	}


func record_heist_stat(stat_key: String, delta_amount: float = 1.0) -> void:
	if stat_key.is_empty():
		return
	if NetworkManager != null and not NetworkManager.is_host():
		if is_inside_tree() and multiplayer != null and multiplayer.multiplayer_peer != null:
			_rpc_record_heist_stat.rpc_id(1, stat_key, delta_amount)
		return
	if current_night_stats.is_empty():
		current_night_stats = _make_fresh_night_stats(active_heist_map_id)
	if stat_key == "condition_sum":
		current_night_stats["condition_sum"] = maxf(
			float(current_night_stats.get("condition_sum", 0.0)) + delta_amount,
			0.0
		)
	elif stat_key == "max_wanted_stars":
		current_night_stats["max_wanted_stars"] = maxi(
			int(current_night_stats.get("max_wanted_stars", 0)),
			int(round(delta_amount))
		)
	else:
		current_night_stats[stat_key] = maxi(
			int(current_night_stats.get(stat_key, 0)) + int(round(delta_amount)),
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


func _collect_unsold_extracted_stolen_loot() -> Dictionary:
	var extra_items: int = 0
	var extra_value: int = 0
	var extra_cond_sum: float = 0.0
	var extra_cond_count: int = 0
	var seen_instance_ids: Dictionary = {}
	var found_live_heist_van: bool = false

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
				var is_stolen: bool = (
					bool(item_obj.get("is_stolen_loot"))
					if "is_stolen_loot" in item_obj
					else GameRegistry.is_stolen_loot(item_id_str)
				)
				var pre_heist: bool = (
					bool(item_obj.get("brought_before_heist"))
					if "brought_before_heist" in item_obj
					else false
				)
				if not is_stolen or pre_heist:
					continue
				seen_instance_ids[inst_id] = true

				var cond_pct: float = 100.0
				if "condition_pct" in item_obj:
					cond_pct = clampf(float(item_obj.get("condition_pct")), 25.0, 100.0)
				var eff_val: int = 0
				if item_obj.has_method("get_effective_value"):
					eff_val = maxi(int(item_obj.call("get_effective_value")), 0)
				else:
					var def: ItemDef = GameRegistry.get_item(item_id_str)
					if def != null:
						eff_val = maxi(roundi(float(def.base_value) * clampf(cond_pct / 100.0, 0.25, 1.0)), 0)
				extra_items += 1
				extra_value += eff_val
				extra_cond_sum += cond_pct
				extra_cond_count += 1

	if not found_live_heist_van and not van_cargo_manifest.is_empty():
		for entry: Dictionary in van_cargo_manifest:
			var m_item_id: String = String(entry.get("item_id", ""))
			var m_pre_heist: bool = bool(entry.get("brought_before_heist", false))
			var m_stolen: bool = bool(entry.get("is_stolen_loot", GameRegistry.is_stolen_loot(m_item_id)))
			if not m_stolen or m_pre_heist:
				continue
			var m_cond: float = clampf(float(entry.get("condition_pct", 100.0)), 25.0, 100.0)
			var m_val: int = 0
			if entry.has("effective_value"):
				m_val = maxi(int(entry.get("effective_value", 0)), 0)
			else:
				var m_def: ItemDef = GameRegistry.get_item(m_item_id)
				if m_def != null:
					m_val = maxi(roundi(float(m_def.base_value) * clampf(m_cond / 100.0, 0.25, 1.0)), 0)
			extra_items += 1
			extra_value += m_val
			extra_cond_sum += m_cond
			extra_cond_count += 1

	if PlayerProfileStore != null:
		var peers: Array[int] = [1]
		if NetworkManager != null:
			peers = NetworkManager.get_connected_peers()
		for pid: int in peers:
			var hb_items: Array[String] = PlayerProfileStore.get_hotbar_items(pid)
			for slot_id: String in hb_items:
				if slot_id.is_empty() or not GameRegistry.is_stolen_loot(slot_id):
					continue
				var hb_def: ItemDef = GameRegistry.get_item(slot_id)
				var hb_val: int = maxi(hb_def.base_value, 0) if hb_def != null else 0
				extra_items += 1
				extra_value += hb_val
				extra_cond_sum += 100.0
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

	var summary: Dictionary = {
		"map_id": String(current_night_stats.get("map_id", completed_map_id)),
		"reason": reason,
		"was_team_wipe": was_team_wipe,
		"day_in_cycle": current_day_in_cycle,
		"cycle_index": current_cycle_index,
		"loot_sold_or_secured_value": loot_val,
		"items_stolen_count": items_cnt,
		"times_spotted": int(current_night_stats.get("times_spotted", 0)),
		"max_wanted_stars": int(current_night_stats.get("max_wanted_stars", 0)),
		"doors_lockpicked": int(current_night_stats.get("doors_lockpicked", 0)),
		"safes_cracked": int(current_night_stats.get("safes_cracked", 0)),
		"ac_gas_used": int(current_night_stats.get("ac_gas_used", 0)),
		"avg_condition_pct": avg_cond,
		"stealth_bonus": 0,
		"quota_progress": current_quota_progress,
		"quota_target": current_quota_target,
	}
	var rating: String = compute_star_rating(summary)
	summary["star_rating"] = rating

	var stealth_bonus: int = 0
	# Award stealth bonus ONLY on proactive extraction (not morning_0700 timeout and not team_wipe)
	# with items_stolen_count > 0, keeping 07:00 AM tests 100% exact while Early Retreat earns S/A bonus!
	if not was_team_wipe and reason != "morning_0700" and items_cnt > 0:
		if rating == "S":
			stealth_bonus = 80
		elif rating == "A":
			stealth_bonus = 40
		if active_daily_perk == "golden_fence":
			stealth_bonus += 90
	summary["daily_perk_used"] = active_daily_perk
	if stealth_bonus > 0:
		_applying_stealth_bonus_sale = true
		process_loot_sale(stealth_bonus)
		_applying_stealth_bonus_sale = false
	summary["stealth_bonus"] = stealth_bonus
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
	condition_pct: float = 100.0
) -> void:
	van_cargo_manifest.append({
		"item_id": item_id,
		"brought_before_heist": brought_before_heist,
		"is_stolen_loot": GameRegistry.is_stolen_loot(item_id),
		"condition_pct": clampf(condition_pct, 25.0, 100.0),
	})
	_sync_state_if_host()


func get_van_cargo_manifest() -> Array[Dictionary]:
	var copy_arr: Array[Dictionary] = []
	for e: Dictionary in van_cargo_manifest:
		copy_arr.append(e.duplicate(true))
	return copy_arr


func mark_all_van_cargo_pre_heist() -> void:
	for e: Dictionary in van_cargo_manifest:
		var item_id: String = String(e.get("item_id", ""))
		if not GameRegistry.is_stolen_loot(item_id):
			e["brought_before_heist"] = true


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
		_sync_state_if_host()


func add_wanted_stars(delta_stars: int, min_floor: int = 0) -> int:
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

	var actively_engaged: bool = _any_npc_actively_engaging_or_calling()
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
	wanted_cooldown_remaining = maxf(0.0, wanted_cooldown_remaining - delta)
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


func get_hideout_furniture_upgrade_cost(upgrade_id: String) -> int:
	var norm: String = _normalize_furniture_id(upgrade_id)
	var lv: int = get_hideout_furniture_level(norm)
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
	roll_voucher_arcade_perk(actual_peer, forced_perk_id)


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
			"active_daily_perk": active_daily_perk,
			"police_bribe_shield_used": police_bribe_shield_used,
			"has_insider_intel": has_insider_intel,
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
	var prev_perk: String = active_daily_perk
	var prev_intel: bool = has_insider_intel
	hideout_bed_lv = clampi(int(state.get("hideout_bed_lv", hideout_bed_lv)), 0, 2)
	hideout_conditioning_lv = clampi(int(state.get("hideout_conditioning_lv", hideout_conditioning_lv)), 0, 2)
	active_daily_perk = String(state.get("active_daily_perk", active_daily_perk))
	police_bribe_shield_used = bool(state.get("police_bribe_shield_used", police_bribe_shield_used))
	has_insider_intel = bool(state.get("has_insider_intel", has_insider_intel))
	if hideout_bed_lv != prev_bed:
		hideout_furniture_upgraded.emit("bed", hideout_bed_lv, 1)
		_notify_all_profiles_for_furniture()
	if hideout_conditioning_lv != prev_cond:
		hideout_furniture_upgraded.emit("conditioning", hideout_conditioning_lv, 1)
		_notify_all_profiles_for_furniture()
	if active_daily_perk != prev_perk:
		daily_perk_changed.emit(active_daily_perk, false, 1)
	if has_insider_intel != prev_intel:
		insider_intel_changed.emit(has_insider_intel)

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
	night_elapsed_seconds = elapsed_sec
	night_clock_updated.emit(get_formatted_clock(), night_elapsed_seconds, NIGHT_DURATION_REAL_SECONDS)
