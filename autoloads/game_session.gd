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
signal team_wiped()
signal wanted_stars_changed(stars: int)
signal wanted_evasion_updated(stars: int, is_evading: bool, remaining_sec: float, total_sec: float)
signal swat_dispatched()
signal map_unlock_contributed(map_id: String, current_pooled: int, unlock_cost: int)
signal map_unlocked(map_id: String)
signal clue_collected(clue_id: String, total_clues: int)

enum GameMode {
	NORMAL = 0,
	HARDCORE = 1,
}

const DAYS_PER_CYCLE: int = 3
const BASE_CYCLE_QUOTAS: Array[int] = [650, 1050, 1550, 2200, 3000]
const COOP_EXTRA_PLAYER_QUOTA_BONUS: float = 0.25
const NIGHT_DURATION_REAL_SECONDS: float = 660.0
const MAX_WANTED_STARS: int = 3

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

var _cycle_start_snapshot: Dictionary = {}
var _clock_broadcast_accum: float = 0.0
var _evasion_broadcast_accum: float = 0.0


func _init() -> void:
	_reset_unlocked_maps_default()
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


func _finish_heist_and_return_to_hideout(reason: String, was_team_wipe: bool) -> void:
	is_in_heist_night = false
	active_heist_map_id = "hideout"
	set_wanted_stars(0)

	if is_inside_tree():
		get_tree().call_group("police_station", "on_night_ended", reason)
		get_tree().call_group("evidence_table", "on_night_ended", reason)

	night_ended.emit(reason, was_team_wipe)
	complete_day_and_evaluate_quota()

	if NetworkManager != null and NetworkManager.is_host():
		NetworkManager.request_change_map("hideout")


# --- Team Van Cargo Manifest Persistence Helper ---

func set_van_cargo_manifest(entries: Array[Dictionary]) -> void:
	var copy_arr: Array[Dictionary] = []
	for e: Dictionary in entries:
		copy_arr.append(e.duplicate(true))
	van_cargo_manifest = copy_arr
	_sync_state_if_host()


func add_van_cargo_entry(item_id: String, brought_before_heist: bool) -> void:
	van_cargo_manifest.append({
		"item_id": item_id,
		"brought_before_heist": brought_before_heist,
		"is_stolen_loot": GameRegistry.is_stolen_loot(item_id),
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
