extends Node

# PlayerProfileStore Autoload ("*res://autoloads/player_profile_store.gd")
# Manages per-peer personal wallets ($60 starter), 8 individual skills with exact GDD caps,
# armor tiers (0..3 -> 0%/15%/30%/45% DR), utility belt (2 starter lockpicks),
# persisted magazine_ammo per firearm, police confiscation/restoration packages,
# cycle-start snapshots, and full 2-way Client <-> Host ENet profile sync.

signal profile_updated(peer_id: int)
signal wallet_changed(peer_id: int, new_balance: int, delta: int)
signal skill_upgraded(peer_id: int, skill_id: String, new_level: int)
signal hotbar_changed(peer_id: int, hotbar_items: Array[String], selected_slot: int)
signal utility_belt_changed(peer_id: int, lockpicks: int, zipties: int, has_cutter: bool)
signal armor_changed(peer_id: int, armor_tier: int)
signal ammo_changed(peer_id: int, weapon_id: String, mag_ammo: int, reserve_ammo: int)
signal gear_confiscated(peer_id: int, package_data: Dictionary)
signal gear_restored(peer_id: int)

const DEFAULT_STARTING_WALLET_CASH: int = 60
const DEFAULT_STARTING_LOCKPICKS: int = 2
const BASE_HOTBAR_SLOTS: int = 5
const MAX_HOTBAR_SLOTS: int = 10
const BASE_CUT_PERCENT: float = 0.20
const CUT_BONUS_PER_LEVEL: float = 0.05
const MAX_CUT_PERCENT_CAP: float = 0.40
const ARMOR_DR_PER_TIER: float = 0.15
const MAX_ARMOR_TIER: int = 3

const SKILL_CAPS: Dictionary = {
	"heavy_lift_lv": 2,
	"stamina_lv": 4,
	"move_speed_lv": 4,
	"lockpick_lv": 2,
	"hotbar_slots_lv": 5,
	"cut_bonus_lv": 4,
	"car_theft_lv": 1,
	"hacker_lv": 2,
}

var profiles: Dictionary = {}
var _applying_remote_rpc: bool = false


func _init() -> void:
	ensure_profile(1)


func _ready() -> void:
	ensure_profile(1)
	if NetworkManager != null:
		NetworkManager.peer_list_changed.connect(_on_peer_list_changed)
		for pid: int in NetworkManager.get_connected_peers():
			ensure_profile(pid)


func _on_peer_list_changed(peers: Array[int]) -> void:
	for pid: int in peers:
		ensure_profile(pid)
	if (
		NetworkManager != null
		and NetworkManager.is_online_multiplayer
		and NetworkManager.is_host()
		and is_inside_tree()
		and multiplayer.multiplayer_peer != null
	):
		_rpc_sync_all_profiles.rpc(profiles)


func _create_default_profile(peer_id: int) -> Dictionary:
	var default_hotbar: Array[String] = []
	for _i: int in range(BASE_HOTBAR_SLOTS):
		default_hotbar.append("")
	return {
		"peer_id": peer_id,
		"wallet_cash": DEFAULT_STARTING_WALLET_CASH,
		"skills": {
			"heavy_lift_lv": 0,
			"stamina_lv": 0,
			"move_speed_lv": 0,
			"lockpick_lv": 0,
			"hotbar_slots_lv": 0,
			"cut_bonus_lv": 0,
			"car_theft_lv": 0,
			"hacker_lv": 0,
		},
		"armor_tier": 0,
		"lockpick_count": DEFAULT_STARTING_LOCKPICKS,
		"ziptie_count": 0,
		"has_glass_cutter": false,
		"has_stethoscope": false,
		"hotbar_items": default_hotbar,
		"selected_hotbar_slot": 0,
		"ammo_reserve": {
			"ammo_pistol": 0,
			"ammo_rifle": 0,
			"ammo_50bmg": 0,
		},
		"magazine_ammo": {
			"silenced_pistol": 0,
			"ak47": 0,
			"barrett_50cal": 0,
		},
		"carried_heavy_item_id": "",
	}


func _ensure_profile_fields(peer_id: int, prof: Dictionary) -> void:
	prof["peer_id"] = peer_id
	if not prof.has("skills") or not (prof["skills"] is Dictionary):
		prof["skills"] = {}
	var skills_dict: Dictionary = prof["skills"] as Dictionary
	for sk_key: Variant in SKILL_CAPS.keys():
		var sk: String = String(sk_key)
		skills_dict[sk] = clampi(int(skills_dict.get(sk, 0)), 0, int(SKILL_CAPS[sk]))
	prof["skills"] = skills_dict
	prof["wallet_cash"] = maxi(int(prof.get("wallet_cash", DEFAULT_STARTING_WALLET_CASH)), 0)
	prof["armor_tier"] = clampi(int(prof.get("armor_tier", 0)), 0, MAX_ARMOR_TIER)
	prof["lockpick_count"] = maxi(int(prof.get("lockpick_count", 0)), 0)
	prof["ziptie_count"] = maxi(int(prof.get("ziptie_count", 0)), 0)
	prof["has_glass_cutter"] = bool(prof.get("has_glass_cutter", false))
	prof["has_stethoscope"] = bool(prof.get("has_stethoscope", false))
	if not prof.has("ammo_reserve") or not (prof["ammo_reserve"] is Dictionary):
		prof["ammo_reserve"] = {"ammo_pistol": 0, "ammo_rifle": 0, "ammo_50bmg": 0}
	if not prof.has("magazine_ammo") or not (prof["magazine_ammo"] is Dictionary):
		prof["magazine_ammo"] = {"silenced_pistol": 0, "ak47": 0, "barrett_50cal": 0}
	else:
		var mag_dict: Dictionary = prof["magazine_ammo"] as Dictionary
		for gun_id: String in ["silenced_pistol", "ak47", "barrett_50cal"]:
			var cap: int = _get_weapon_mag_capacity(gun_id)
			mag_dict[gun_id] = clampi(int(mag_dict.get(gun_id, 0)), 0, cap)
		prof["magazine_ammo"] = mag_dict
	if not prof.has("carried_heavy_item_id"):
		prof["carried_heavy_item_id"] = ""


func _get_weapon_mag_capacity(weapon_id: String) -> int:
	if GameRegistry != null:
		var w_def: WeaponDef = GameRegistry.get_weapon(weapon_id)
		if w_def != null and w_def.mag_size > 0:
			return w_def.mag_size
	if weapon_id == "silenced_pistol":
		return 12
	if weapon_id == "ak47":
		return 30
	if weapon_id == "barrett_50cal":
		return 5
	return 0


func ensure_profile(peer_id: int) -> Dictionary:
	if not profiles.has(peer_id):
		profiles[peer_id] = _create_default_profile(peer_id)
	_ensure_profile_fields(peer_id, profiles[peer_id] as Dictionary)
	_resize_hotbar_to_skill(peer_id)
	return profiles[peer_id] as Dictionary


func get_profile(peer_id: int) -> Dictionary:
	return ensure_profile(peer_id)


func reset_profile(peer_id: int) -> void:
	profiles[peer_id] = _create_default_profile(peer_id)
	_emit_all_for_peer(peer_id)
	_sync_profile_mutation(peer_id)


func reset_all_profiles() -> void:
	var active_ids: Array[int] = [1]
	if NetworkManager != null:
		active_ids = NetworkManager.get_connected_peers()
	profiles.clear()
	for pid: int in active_ids:
		profiles[pid] = _create_default_profile(pid)
		_emit_all_for_peer(pid)
		_sync_profile_mutation(pid)


# --- Wallet Cash ---

func get_wallet_cash(peer_id: int = 1) -> int:
	var prof: Dictionary = ensure_profile(peer_id)
	return int(prof.get("wallet_cash", 0))


func set_wallet_cash(peer_id: int, amount: int) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	var old_val: int = int(prof.get("wallet_cash", 0))
	var clamped: int = maxi(amount, 0)
	prof["wallet_cash"] = clamped
	wallet_changed.emit(peer_id, clamped, clamped - old_val)
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)


func add_wallet_cash(peer_id: int, delta: int) -> int:
	var prof: Dictionary = ensure_profile(peer_id)
	var old_val: int = int(prof.get("wallet_cash", 0))
	var new_val: int = maxi(old_val + delta, 0)
	prof["wallet_cash"] = new_val
	wallet_changed.emit(peer_id, new_val, new_val - old_val)
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)
	return new_val


func spend_wallet_cash(peer_id: int, cost: int) -> bool:
	if cost < 0:
		return false
	if cost == 0:
		return true
	var current: int = get_wallet_cash(peer_id)
	if current < cost:
		return false
	add_wallet_cash(peer_id, -cost)
	return true


# --- 8 Individual Skills & Computed Multipliers ---

func get_skill_cap(skill_id: String) -> int:
	return int(SKILL_CAPS.get(skill_id, 0))


func get_skill_level(peer_id: int, skill_id: String) -> int:
	var prof: Dictionary = ensure_profile(peer_id)
	var skills_dict: Dictionary = prof.get("skills", {}) as Dictionary
	var cap: int = get_skill_cap(skill_id)
	return clampi(int(skills_dict.get(skill_id, 0)), 0, cap)


func set_skill_level(peer_id: int, skill_id: String, level: int) -> int:
	if not SKILL_CAPS.has(skill_id):
		return 0
	var prof: Dictionary = ensure_profile(peer_id)
	var skills_dict: Dictionary = prof.get("skills", {}) as Dictionary
	var cap: int = get_skill_cap(skill_id)
	var clamped: int = clampi(level, 0, cap)
	skills_dict[skill_id] = clamped
	prof["skills"] = skills_dict
	if skill_id == "hotbar_slots_lv":
		_resize_hotbar_to_skill(peer_id)
	skill_upgraded.emit(peer_id, skill_id, clamped)
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)
	return clamped


func purchase_skill_upgrade(peer_id: int, skill_id: String) -> bool:
	if not SKILL_CAPS.has(skill_id):
		return false
	var current_lv: int = get_skill_level(peer_id, skill_id)
	var cap: int = get_skill_cap(skill_id)
	if current_lv >= cap:
		return false
	var cost: int = GameRegistry.get_skill_upgrade_cost(skill_id, current_lv)
	if cost < 0 or not spend_wallet_cash(peer_id, cost):
		return false
	set_skill_level(peer_id, skill_id, current_lv + 1)
	return true


func get_heavy_lift_level(peer_id: int = 1) -> int:
	return get_skill_level(peer_id, "heavy_lift_lv")


func can_lift_heavy(peer_id: int = 1) -> bool:
	return get_skill_level(peer_id, "heavy_lift_lv") >= 1


func can_carry_corpse_or_ally(peer_id: int = 1) -> bool:
	return can_lift_heavy(peer_id)


func can_sprint_while_carrying(peer_id: int = 1) -> bool:
	return get_skill_level(peer_id, "heavy_lift_lv") >= 2


func get_stamina_multiplier(peer_id: int = 1) -> float:
	var lv: int = get_skill_level(peer_id, "stamina_lv")
	return 1.0 + 0.25 * float(lv)


func get_max_stamina(peer_id: int = 1, base_stamina: float = 100.0) -> float:
	return base_stamina * get_stamina_multiplier(peer_id)


func get_move_speed_multiplier(peer_id: int = 1) -> float:
	var lv: int = get_skill_level(peer_id, "move_speed_lv")
	return 1.0 + 0.125 * float(lv)


func get_lockpick_speed_multiplier(peer_id: int = 1) -> float:
	var lv: int = get_skill_level(peer_id, "lockpick_lv")
	return 1.5 if lv >= 1 else 1.0


func get_lockpick_noise_multiplier(peer_id: int = 1) -> float:
	# Lv 0 -> 1.0 (4.8m), Lv 1 -> ~0.5208 (2.5m), Lv 2 -> 0.0 (silent).
	var lv: int = get_skill_level(peer_id, "lockpick_lv")
	if lv >= 2:
		return 0.0
	if lv == 1:
		return 2.5 / 4.8
	return 1.0


func is_lockpick_silent(peer_id: int = 1) -> bool:
	return get_skill_level(peer_id, "lockpick_lv") >= 2


func get_max_hotbar_slots(peer_id: int = 1) -> int:
	var lv: int = get_skill_level(peer_id, "hotbar_slots_lv")
	return clampi(BASE_HOTBAR_SLOTS + lv, BASE_HOTBAR_SLOTS, MAX_HOTBAR_SLOTS)


func get_cut_percent(peer_id: int = 1) -> float:
	# Strictly 20% base + 5%/lv -> capped at 40% (0.40) per GDD.
	var lv: int = get_skill_level(peer_id, "cut_bonus_lv")
	return minf(BASE_CUT_PERCENT + CUT_BONUS_PER_LEVEL * float(lv), MAX_CUT_PERCENT_CAP)


func can_steal_cars(peer_id: int = 1) -> bool:
	return get_skill_level(peer_id, "car_theft_lv") >= 1


func get_hacker_level(peer_id: int = 1) -> int:
	return get_skill_level(peer_id, "hacker_lv")


func can_use_hacker_deck(peer_id: int = 1) -> bool:
	return get_hacker_level(peer_id) >= 1


func can_hack_crypto_or_fake_alarm(peer_id: int = 1) -> bool:
	return get_hacker_level(peer_id) >= 2


# --- Armor Tier (0..3 -> 0% / 15% / 30% / 45% Damage Reduction) ---

func get_armor_tier(peer_id: int = 1) -> int:
	var prof: Dictionary = ensure_profile(peer_id)
	return clampi(int(prof.get("armor_tier", 0)), 0, MAX_ARMOR_TIER)


func set_armor_tier(peer_id: int, tier: int) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	var clamped: int = clampi(tier, 0, MAX_ARMOR_TIER)
	prof["armor_tier"] = clamped
	armor_changed.emit(peer_id, clamped)
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)


func get_armor_damage_reduction(peer_id: int = 1) -> float:
	return ARMOR_DR_PER_TIER * float(get_armor_tier(peer_id))


func compute_damage_after_armor(peer_id: int, raw_damage: float) -> float:
	var dr: float = get_armor_damage_reduction(peer_id)
	return maxf(raw_damage * (1.0 - dr), 0.0)


func purchase_armor(peer_id: int, tier: int) -> bool:
	var clamped_tier: int = clampi(tier, 1, MAX_ARMOR_TIER)
	if get_armor_tier(peer_id) >= clamped_tier:
		return false
	var price: int = GameRegistry.get_armor_price(clamped_tier)
	if price <= 0 or not spend_wallet_cash(peer_id, price):
		return false
	set_armor_tier(peer_id, clamped_tier)
	return true


# --- Utility Belt (Lockpicks, Zip-ties, Permanent Glass Cutter) ---

func get_lockpick_count(peer_id: int = 1) -> int:
	var prof: Dictionary = ensure_profile(peer_id)
	return maxi(int(prof.get("lockpick_count", 0)), 0)


func set_lockpick_count(peer_id: int, count: int) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	prof["lockpick_count"] = maxi(count, 0)
	_emit_utility_belt(peer_id)


func add_lockpicks(peer_id: int, count: int) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	prof["lockpick_count"] = maxi(int(prof.get("lockpick_count", 0)) + count, 0)
	_emit_utility_belt(peer_id)


func consume_lockpick(peer_id: int = 1) -> bool:
	var cur: int = get_lockpick_count(peer_id)
	if cur <= 0:
		return false
	add_lockpicks(peer_id, -1)
	return true


func get_ziptie_count(peer_id: int = 1) -> int:
	var prof: Dictionary = ensure_profile(peer_id)
	return maxi(int(prof.get("ziptie_count", 0)), 0)


func set_ziptie_count(peer_id: int, count: int) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	prof["ziptie_count"] = maxi(count, 0)
	_emit_utility_belt(peer_id)


func add_zipties(peer_id: int, count: int) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	prof["ziptie_count"] = maxi(int(prof.get("ziptie_count", 0)) + count, 0)
	_emit_utility_belt(peer_id)


func consume_ziptie(peer_id: int = 1) -> bool:
	var cur: int = get_ziptie_count(peer_id)
	if cur <= 0:
		return false
	add_zipties(peer_id, -1)
	return true


func get_has_glass_cutter(peer_id: int = 1) -> bool:
	var prof: Dictionary = ensure_profile(peer_id)
	return bool(prof.get("has_glass_cutter", false))


func has_glass_cutter_tool(peer_id: int = 1) -> bool:
	return get_has_glass_cutter(peer_id)


func set_has_glass_cutter(peer_id: int, val: bool) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	prof["has_glass_cutter"] = val
	_emit_utility_belt(peer_id)


func get_has_stethoscope(peer_id: int = 1) -> bool:
	var prof: Dictionary = ensure_profile(peer_id)
	return bool(prof.get("has_stethoscope", false))


func has_stethoscope_tool(peer_id: int = 1) -> bool:
	return get_has_stethoscope(peer_id)


func set_has_stethoscope(peer_id: int, val: bool) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	prof["has_stethoscope"] = val
	_emit_utility_belt(peer_id)


func _emit_utility_belt(peer_id: int) -> void:
	utility_belt_changed.emit(
		peer_id,
		get_lockpick_count(peer_id),
		get_ziptie_count(peer_id),
		get_has_glass_cutter(peer_id)
	)
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)


# --- Persisted Reserve Ammo & Magazine Ammo ---

func get_ammo(peer_id: int, ammo_type: String) -> int:
	if ammo_type.is_empty():
		return 0
	var prof: Dictionary = ensure_profile(peer_id)
	var ammo_dict: Dictionary = prof.get("ammo_reserve", {}) as Dictionary
	return maxi(int(ammo_dict.get(ammo_type, 0)), 0)


func set_ammo(peer_id: int, ammo_type: String, amount: int) -> void:
	if ammo_type.is_empty():
		return
	var prof: Dictionary = ensure_profile(peer_id)
	var ammo_dict: Dictionary = prof.get("ammo_reserve", {}) as Dictionary
	ammo_dict[ammo_type] = maxi(amount, 0)
	prof["ammo_reserve"] = ammo_dict
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)


func add_ammo(peer_id: int, ammo_type: String, amount: int) -> void:
	if ammo_type.is_empty():
		return
	var prof: Dictionary = ensure_profile(peer_id)
	var ammo_dict: Dictionary = prof.get("ammo_reserve", {}) as Dictionary
	ammo_dict[ammo_type] = maxi(int(ammo_dict.get(ammo_type, 0)) + amount, 0)
	prof["ammo_reserve"] = ammo_dict
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)


func consume_ammo(peer_id: int, ammo_type: String, amount: int = 1) -> bool:
	if ammo_type.is_empty() or amount <= 0:
		return true
	var cur: int = get_ammo(peer_id, ammo_type)
	if cur < amount:
		return false
	add_ammo(peer_id, ammo_type, -amount)
	return true


func get_magazine_ammo(peer_id: int, weapon_id: String) -> int:
	if weapon_id.is_empty():
		return 0
	var prof: Dictionary = ensure_profile(peer_id)
	var mag_dict: Dictionary = prof.get("magazine_ammo", {}) as Dictionary
	return maxi(int(mag_dict.get(weapon_id, 0)), 0)


func set_magazine_ammo(peer_id: int, weapon_id: String, amount: int) -> int:
	if weapon_id.is_empty():
		return 0
	var prof: Dictionary = ensure_profile(peer_id)
	var mag_dict: Dictionary = prof.get("magazine_ammo", {}) as Dictionary
	var cap: int = _get_weapon_mag_capacity(weapon_id)
	var clamped: int = clampi(amount, 0, cap) if cap > 0 else maxi(amount, 0)
	mag_dict[weapon_id] = clamped
	prof["magazine_ammo"] = mag_dict

	var reserve: int = 0
	var w_def: WeaponDef = GameRegistry.get_weapon(weapon_id) if GameRegistry != null else null
	if w_def != null and not w_def.ammo_type.is_empty():
		reserve = get_ammo(peer_id, w_def.ammo_type)
	ammo_changed.emit(peer_id, weapon_id, clamped, reserve)
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)
	return clamped


func consume_magazine_ammo(peer_id: int, weapon_id: String, amount: int = 1) -> bool:
	if weapon_id.is_empty() or amount <= 0:
		return true
	var cur: int = get_magazine_ammo(peer_id, weapon_id)
	if cur < amount:
		return false
	set_magazine_ammo(peer_id, weapon_id, cur - amount)
	return true


func reload_weapon_magazine(peer_id: int, weapon_id: String) -> int:
	var w_def: WeaponDef = GameRegistry.get_weapon(weapon_id) if GameRegistry != null else null
	if w_def == null or not w_def.is_ranged or w_def.mag_size <= 0 or w_def.ammo_type.is_empty():
		return 0
	var cur_mag: int = get_magazine_ammo(peer_id, weapon_id)
	var needed: int = maxi(w_def.mag_size - cur_mag, 0)
	if needed <= 0:
		return 0
	var avail_reserve: int = get_ammo(peer_id, w_def.ammo_type)
	var loaded: int = mini(needed, avail_reserve)
	if loaded <= 0:
		return 0
	consume_ammo(peer_id, w_def.ammo_type, loaded)
	set_magazine_ammo(peer_id, weapon_id, cur_mag + loaded)
	return loaded


func get_weapon_ammo_pair(peer_id: int, weapon_id: String) -> Vector2i:
	var w_def: WeaponDef = GameRegistry.get_weapon(weapon_id) if GameRegistry != null else null
	if w_def == null or not w_def.is_ranged:
		return Vector2i.ZERO
	return Vector2i(get_magazine_ammo(peer_id, weapon_id), get_ammo(peer_id, w_def.ammo_type))


# --- Hotbar Slots (5..10) & Shop Purchasing ---

func _resize_hotbar_to_skill(peer_id: int) -> void:
	if not profiles.has(peer_id):
		return
	var prof: Dictionary = profiles[peer_id] as Dictionary
	var skills_dict: Dictionary = prof.get("skills", {}) as Dictionary
	var slots_lv: int = clampi(int(skills_dict.get("hotbar_slots_lv", 0)), 0, 5)
	var target_size: int = clampi(BASE_HOTBAR_SLOTS + slots_lv, BASE_HOTBAR_SLOTS, MAX_HOTBAR_SLOTS)

	var raw_arr: Array = prof.get("hotbar_items", []) as Array
	var typed_arr: Array[String] = []
	for entry: Variant in raw_arr:
		typed_arr.append(String(entry))
	while typed_arr.size() < target_size:
		typed_arr.append("")
	if typed_arr.size() > target_size:
		typed_arr.resize(target_size)
	prof["hotbar_items"] = typed_arr
	var sel: int = clampi(int(prof.get("selected_hotbar_slot", 0)), 0, target_size - 1)
	prof["selected_hotbar_slot"] = sel


func get_hotbar_items(peer_id: int = 1) -> Array[String]:
	var prof: Dictionary = ensure_profile(peer_id)
	var raw_arr: Array = prof.get("hotbar_items", []) as Array
	var out: Array[String] = []
	for entry: Variant in raw_arr:
		out.append(String(entry))
	return out


func get_selected_hotbar_slot(peer_id: int = 1) -> int:
	var prof: Dictionary = ensure_profile(peer_id)
	return clampi(int(prof.get("selected_hotbar_slot", 0)), 0, get_max_hotbar_slots(peer_id) - 1)


func set_selected_hotbar_slot(peer_id: int, slot_index: int) -> void:
	var prof: Dictionary = ensure_profile(peer_id)
	var clamped: int = clampi(slot_index, 0, get_max_hotbar_slots(peer_id) - 1)
	prof["selected_hotbar_slot"] = clamped
	hotbar_changed.emit(peer_id, get_hotbar_items(peer_id), clamped)
	_sync_profile_mutation(peer_id)


func get_selected_hotbar_item_id(peer_id: int = 1) -> String:
	var items_arr: Array[String] = get_hotbar_items(peer_id)
	var slot: int = get_selected_hotbar_slot(peer_id)
	if slot >= 0 and slot < items_arr.size():
		return items_arr[slot]
	return ""


func has_hotbar_free_slot(peer_id: int = 1) -> bool:
	var items_arr: Array[String] = get_hotbar_items(peer_id)
	for item_id: String in items_arr:
		if item_id.is_empty():
			return true
	return false


func add_hotbar_item(peer_id: int, item_id: String) -> int:
	if item_id.is_empty():
		return -1
	var prof: Dictionary = ensure_profile(peer_id)
	var items_arr: Array[String] = get_hotbar_items(peer_id)
	for idx: int in range(items_arr.size()):
		if items_arr[idx].is_empty():
			items_arr[idx] = item_id
			prof["hotbar_items"] = items_arr
			hotbar_changed.emit(peer_id, items_arr.duplicate(), get_selected_hotbar_slot(peer_id))
			profile_updated.emit(peer_id)
			_sync_profile_mutation(peer_id)
			return idx
	return -1


func remove_hotbar_item_at(peer_id: int, slot_index: int) -> String:
	var prof: Dictionary = ensure_profile(peer_id)
	var items_arr: Array[String] = get_hotbar_items(peer_id)
	if slot_index < 0 or slot_index >= items_arr.size():
		return ""
	var removed: String = items_arr[slot_index]
	items_arr[slot_index] = ""
	prof["hotbar_items"] = items_arr
	hotbar_changed.emit(peer_id, items_arr.duplicate(), get_selected_hotbar_slot(peer_id))
	profile_updated.emit(peer_id)
	_sync_profile_mutation(peer_id)
	return removed


func remove_hotbar_item(peer_id: int, item_id: String) -> bool:
	var items_arr: Array[String] = get_hotbar_items(peer_id)
	for idx: int in range(items_arr.size()):
		if items_arr[idx] == item_id:
			remove_hotbar_item_at(peer_id, idx)
			return true
	return false


func has_hotbar_item(peer_id: int, item_id: String) -> bool:
	var items_arr: Array[String] = get_hotbar_items(peer_id)
	return items_arr.has(item_id)


func has_walkie_talkie(peer_id: int = 1) -> bool:
	return has_hotbar_item(peer_id, "walkie_talkie")


func is_light_carryable_loot(item_id: String) -> bool:
	if GameRegistry == null:
		return false
	return GameRegistry.is_light_carryable_loot(item_id)


func upgrade_hideout_furniture(peer_id: int, upgrade_id: String) -> Dictionary:
	var tree: SceneTree = get_tree() if is_inside_tree() else (Engine.get_main_loop() as SceneTree)
	if tree != null and tree.root != null:
		var gs: Node = tree.root.get_node_or_null("GameSession")
		if gs != null and gs.has_method("upgrade_hideout_furniture"):
			return gs.call("upgrade_hideout_furniture", peer_id, upgrade_id) as Dictionary
	return {"success": false, "ok": false, "reason": "no_session"}


func get_hideout_bonus_max_hp() -> float:
	var tree: SceneTree = get_tree() if is_inside_tree() else (Engine.get_main_loop() as SceneTree)
	if tree != null and tree.root != null:
		var gs: Node = tree.root.get_node_or_null("GameSession")
		if gs != null and gs.has_method("get_hideout_bonus_max_hp"):
			return float(gs.call("get_hideout_bonus_max_hp"))
	return 0.0


func get_hideout_bonus_stamina() -> float:
	var tree: SceneTree = get_tree() if is_inside_tree() else (Engine.get_main_loop() as SceneTree)
	if tree != null and tree.root != null:
		var gs: Node = tree.root.get_node_or_null("GameSession")
		if gs != null and gs.has_method("get_hideout_bonus_stamina"):
			return float(gs.call("get_hideout_bonus_stamina"))
	return 0.0


func get_hideout_bonus_move_speed_multiplier() -> float:
	var tree: SceneTree = get_tree() if is_inside_tree() else (Engine.get_main_loop() as SceneTree)
	if tree != null and tree.root != null:
		var gs: Node = tree.root.get_node_or_null("GameSession")
		if gs != null and gs.has_method("get_hideout_bonus_move_speed_multiplier"):
			return float(gs.call("get_hideout_bonus_move_speed_multiplier"))
	return 1.0


func try_pickup_item(peer_id: int, item_id: String) -> bool:
	var def: ItemDef = GameRegistry.get_item(item_id)
	if def == null:
		return false
	if def.is_heavy():
		return false
	if item_id == "lockpick":
		add_lockpicks(peer_id, def.shop_stack_amount)
		return true
	if item_id == "ziptie":
		add_zipties(peer_id, def.shop_stack_amount)
		return true
	if item_id == "glass_cutter":
		set_has_glass_cutter(peer_id, true)
		return true
	if item_id == "stethoscope":
		set_has_stethoscope(peer_id, true)
		return true
	if item_id.begins_with("ammo_"):
		add_ammo(peer_id, item_id, def.shop_stack_amount)
		return true
	return add_hotbar_item(peer_id, item_id) >= 0


func purchase_shop_item(peer_id: int, item_id: String) -> bool:
	var def: ItemDef = GameRegistry.get_item(item_id)
	if def == null or not def.can_buy_in_shop:
		return false
	if def.required_hacker_lv > get_hacker_level(peer_id):
		return false
	if item_id == "glass_cutter" and get_has_glass_cutter(peer_id):
		return false
	if item_id == "stethoscope" and get_has_stethoscope(peer_id):
		return false
	if def.occupies_hotbar and not has_hotbar_free_slot(peer_id):
		return false
	if not spend_wallet_cash(peer_id, def.shop_price):
		return false

	if item_id == "lockpick":
		add_lockpicks(peer_id, def.shop_stack_amount)
	elif item_id == "ziptie":
		add_zipties(peer_id, def.shop_stack_amount)
	elif item_id == "glass_cutter":
		set_has_glass_cutter(peer_id, true)
	elif item_id == "stethoscope":
		set_has_stethoscope(peer_id, true)
	elif item_id.begins_with("ammo_"):
		add_ammo(peer_id, item_id, def.shop_stack_amount)
	else:
		add_hotbar_item(peer_id, item_id)
		if not def.weapon_id.is_empty():
			var w_def: WeaponDef = GameRegistry.get_weapon(def.weapon_id)
			if w_def != null and w_def.is_ranged and w_def.mag_size > 0:
				# Buying a gun loads 1 starter magazine (into mag if empty, else into reserve).
				if get_magazine_ammo(peer_id, w_def.id) <= 0:
					set_magazine_ammo(peer_id, w_def.id, w_def.mag_size)
				elif not w_def.ammo_type.is_empty():
					add_ammo(peer_id, w_def.ammo_type, w_def.mag_size)
	return true


# --- Police Confiscation & Evidence Table Restoration ---

func confiscate_all_player_gear(peer_id: int) -> Dictionary:
	var prof: Dictionary = ensure_profile(peer_id)
	var saved_hotbar: Array[String] = get_hotbar_items(peer_id)
	var saved_armor: int = get_armor_tier(peer_id)
	var saved_lockpicks: int = get_lockpick_count(peer_id)
	var saved_zipties: int = get_ziptie_count(peer_id)
	var saved_cutter: bool = get_has_glass_cutter(peer_id)
	var saved_stethoscope: bool = get_has_stethoscope(peer_id)
	var saved_ammo: Dictionary = (prof.get("ammo_reserve", {}) as Dictionary).duplicate(true)
	var saved_mag: Dictionary = (prof.get("magazine_ammo", {}) as Dictionary).duplicate(true)
	var saved_heavy: String = String(prof.get("carried_heavy_item_id", ""))

	var pkg: Dictionary = {
		"peer_id": peer_id,
		"hotbar_items": saved_hotbar.duplicate(),
		"armor_tier": saved_armor,
		"lockpick_count": saved_lockpicks,
		"ziptie_count": saved_zipties,
		"has_glass_cutter": saved_cutter,
		"has_stethoscope": saved_stethoscope,
		"ammo_reserve": saved_ammo,
		"magazine_ammo": saved_mag,
		"carried_heavy_item_id": saved_heavy,
	}

	var empty_hotbar: Array[String] = []
	for _i: int in range(get_max_hotbar_slots(peer_id)):
		empty_hotbar.append("")
	prof["hotbar_items"] = empty_hotbar
	prof["armor_tier"] = 0
	prof["lockpick_count"] = 0
	prof["ziptie_count"] = 0
	prof["has_glass_cutter"] = false
	prof["has_stethoscope"] = false
	prof["ammo_reserve"] = {
		"ammo_pistol": 0,
		"ammo_rifle": 0,
		"ammo_50bmg": 0,
	}
	prof["magazine_ammo"] = {
		"silenced_pistol": 0,
		"ak47": 0,
		"barrett_50cal": 0,
	}
	prof["carried_heavy_item_id"] = ""

	gear_confiscated.emit(peer_id, pkg.duplicate(true))
	_emit_all_for_peer(peer_id)
	_sync_profile_mutation(peer_id)
	return pkg


func restore_confiscated_gear(peer_id: int, pkg: Dictionary) -> void:
	if pkg.is_empty():
		return
	var prof: Dictionary = ensure_profile(peer_id)

	var pkg_armor: int = int(pkg.get("armor_tier", 0))
	prof["armor_tier"] = clampi(maxi(get_armor_tier(peer_id), pkg_armor), 0, MAX_ARMOR_TIER)
	prof["lockpick_count"] = get_lockpick_count(peer_id) + maxi(int(pkg.get("lockpick_count", 0)), 0)
	prof["ziptie_count"] = get_ziptie_count(peer_id) + maxi(int(pkg.get("ziptie_count", 0)), 0)
	prof["has_glass_cutter"] = get_has_glass_cutter(peer_id) or bool(pkg.get("has_glass_cutter", false))
	prof["has_stethoscope"] = get_has_stethoscope(peer_id) or bool(pkg.get("has_stethoscope", false))

	var cur_ammo: Dictionary = (prof.get("ammo_reserve", {}) as Dictionary).duplicate(true)
	var pkg_ammo: Dictionary = pkg.get("ammo_reserve", {}) as Dictionary
	for a_key: Variant in pkg_ammo.keys():
		var a_name: String = String(a_key)
		cur_ammo[a_name] = int(cur_ammo.get(a_name, 0)) + maxi(int(pkg_ammo[a_name]), 0)
	prof["ammo_reserve"] = cur_ammo

	var cur_mag: Dictionary = (prof.get("magazine_ammo", {}) as Dictionary).duplicate(true)
	var pkg_mag: Dictionary = pkg.get("magazine_ammo", {}) as Dictionary
	for m_key: Variant in pkg_mag.keys():
		var gun_name: String = String(m_key)
		var cap: int = _get_weapon_mag_capacity(gun_name)
		var combined: int = int(cur_mag.get(gun_name, 0)) + maxi(int(pkg_mag[m_key]), 0)
		cur_mag[gun_name] = mini(combined, cap) if cap > 0 else combined
	prof["magazine_ammo"] = cur_mag

	var cur_hotbar: Array[String] = get_hotbar_items(peer_id)
	var pkg_hotbar: Array = pkg.get("hotbar_items", []) as Array
	for entry: Variant in pkg_hotbar:
		var item_str: String = String(entry)
		if item_str.is_empty():
			continue
		for idx: int in range(cur_hotbar.size()):
			if cur_hotbar[idx].is_empty():
				cur_hotbar[idx] = item_str
				break
	prof["hotbar_items"] = cur_hotbar

	gear_restored.emit(peer_id)
	_emit_all_for_peer(peer_id)
	_sync_profile_mutation(peer_id)


# --- Snapshot Export / Restore (Normal Mode Cycle Checkpoint) ---

func export_profile_snapshot(peer_id: int) -> Dictionary:
	var prof: Dictionary = ensure_profile(peer_id)
	return prof.duplicate(true)


func restore_profile_snapshot(peer_id: int, snapshot: Dictionary) -> void:
	if snapshot.is_empty():
		reset_profile(peer_id)
		return
	profiles[peer_id] = snapshot.duplicate(true)
	_ensure_profile_fields(peer_id, profiles[peer_id] as Dictionary)
	_resize_hotbar_to_skill(peer_id)
	_emit_all_for_peer(peer_id)
	_sync_profile_mutation(peer_id)


func export_all_profiles_snapshot() -> Dictionary:
	return profiles.duplicate(true)


func restore_all_profiles_snapshot(snapshot: Dictionary) -> void:
	profiles = snapshot.duplicate(true)
	if not profiles.has(1):
		profiles[1] = _create_default_profile(1)
	for k: Variant in profiles.keys():
		var pid: int = int(k)
		_ensure_profile_fields(pid, profiles[pid] as Dictionary)
		_resize_hotbar_to_skill(pid)
		_emit_all_for_peer(pid)
		_sync_profile_mutation(pid)


func _emit_all_for_peer(peer_id: int) -> void:
	wallet_changed.emit(peer_id, get_wallet_cash(peer_id), 0)
	armor_changed.emit(peer_id, get_armor_tier(peer_id))
	hotbar_changed.emit(peer_id, get_hotbar_items(peer_id), get_selected_hotbar_slot(peer_id))
	utility_belt_changed.emit(
		peer_id,
		get_lockpick_count(peer_id),
		get_ziptie_count(peer_id),
		get_has_glass_cutter(peer_id)
	)
	for gun_id: String in ["silenced_pistol", "ak47", "barrett_50cal"]:
		var pair: Vector2i = get_weapon_ammo_pair(peer_id, gun_id)
		ammo_changed.emit(peer_id, gun_id, pair.x, pair.y)
	profile_updated.emit(peer_id)


# --- 2-Way Client <-> Host Profile Synchronization ---

func _sync_profile_mutation(peer_id: int) -> void:
	if _applying_remote_rpc:
		return
	if NetworkManager == null or not NetworkManager.is_online_multiplayer or not is_inside_tree():
		return
	if multiplayer == null or multiplayer.multiplayer_peer == null:
		return
	if NetworkManager.is_host():
		_rpc_sync_peer_profile.rpc(peer_id, ensure_profile(peer_id))
	elif peer_id == NetworkManager.get_local_peer_id():
		_rpc_client_push_profile_to_host.rpc_id(1, peer_id, ensure_profile(peer_id))


func _forward_peer_profile_to_other_clients(origin_peer_id: int) -> void:
	if NetworkManager == null or not NetworkManager.is_online_multiplayer or not NetworkManager.is_host():
		return
	if not is_inside_tree() or multiplayer == null or multiplayer.multiplayer_peer == null:
		return
	var payload: Dictionary = ensure_profile(origin_peer_id)
	for p: int in NetworkManager.get_connected_peers():
		if p != 1 and p != origin_peer_id:
			_rpc_sync_peer_profile.rpc_id(p, origin_peer_id, payload)


@rpc("any_peer", "call_local", "reliable")
func sync_peer_profile_rpc(peer_id: int, prof_data: Dictionary) -> void:
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	if sender != 0 and sender != 1 and sender != peer_id:
		return
	var prev_guard: bool = _applying_remote_rpc
	_applying_remote_rpc = true
	profiles[peer_id] = prof_data.duplicate(true)
	_ensure_profile_fields(peer_id, profiles[peer_id] as Dictionary)
	_resize_hotbar_to_skill(peer_id)
	_emit_all_for_peer(peer_id)
	_applying_remote_rpc = prev_guard
	if sender != 0:
		_forward_peer_profile_to_other_clients(peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_push_profile_to_host(peer_id: int, prof_data: Dictionary) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id() if is_inside_tree() and multiplayer != null else 0
	if sender != 0 and sender != peer_id:
		return
	var prev_guard: bool = _applying_remote_rpc
	_applying_remote_rpc = true
	profiles[peer_id] = prof_data.duplicate(true)
	_ensure_profile_fields(peer_id, profiles[peer_id] as Dictionary)
	_resize_hotbar_to_skill(peer_id)
	_emit_all_for_peer(peer_id)
	_applying_remote_rpc = prev_guard
	_forward_peer_profile_to_other_clients(peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_peer_profile(peer_id: int, prof_data: Dictionary) -> void:
	var prev_guard: bool = _applying_remote_rpc
	_applying_remote_rpc = true
	profiles[peer_id] = prof_data.duplicate(true)
	_ensure_profile_fields(peer_id, profiles[peer_id] as Dictionary)
	_resize_hotbar_to_skill(peer_id)
	_emit_all_for_peer(peer_id)
	_applying_remote_rpc = prev_guard


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_all_profiles(all_profiles: Dictionary) -> void:
	var prev_guard: bool = _applying_remote_rpc
	_applying_remote_rpc = true
	for k: Variant in all_profiles.keys():
		var pid: int = int(k)
		var p_dict: Dictionary = (all_profiles[k] as Dictionary).duplicate(true)
		profiles[pid] = p_dict
		_ensure_profile_fields(pid, profiles[pid] as Dictionary)
		_resize_hotbar_to_skill(pid)
		_emit_all_for_peer(pid)
	_applying_remote_rpc = prev_guard
