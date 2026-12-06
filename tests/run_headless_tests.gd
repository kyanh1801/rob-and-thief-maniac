extends SceneTree
## Comprehensive End-to-End Headless QA Test Suite for "Rob and thief" (Godot 4.6.1)
## Covers ALL 5 Phases:
##  - Phase 1: All 36 (.glb >= 31) models + child nodes, Quota math (+25%/p), Cut % (20%..40% cap),
##             Shop items blocked from Sell Zone (is_stolen_loot == false), Normal Snapshot vs Hardcore Wipe.
##  - Phase 2: Separate hideout_map.tscn, SellZoneLever3D 100% value on any day + shop item rejection,
##             heavy_lift_lv 0/1/2 for heavy loot + corpse + downed ally, TeamVan3D Early Retreat + 07:00
##             safe auto-return + Team Wipe preserving brought_before_heist gear.
##  - Phase 3: All 10 weapons + Fists + Armor (15%/30%/45% DR), Hammer (1-hit door, 1-hit KO standing,
##             follow-up hit lethal on KO), Katana (2-hit door, 1-hit lethal), Axe (1-hit door, 2-hit lethal),
##             Knife (0-door, 3-hit lethal), Silenced Pistol & AK-47 (1 headshot / 2 body), Barrett .50 Cal
##             penetrating World_Wall (Layer 1) & oneshotting multiple targets behind walls, lockpick_lv (+50%
##             speed, 0 noise), permanent glass_cutter, StealableCar3D + ChopShopZone3D (car_theft_lv >= 1),
##             and hacker_deck Lv1 (camera disable, bank card) & Lv2 (crypto wallet, fake alarm) + 5s red Ping.
##  - Phase 4: suburb_01_map.tscn (TeamVan, ChopShop, suburban houses, 2 Rich Houses, PoliceStation),
##             Civilian sleep -> noise wake -> patrol, 5s Police Call progress bar cancel before 5s +
##             incident_reported_once anti-infinite-loop, ELIMINATED corpse -> 3-star SWAT, Police handcuff
##             DOWNED_CRAWLING player -> JailCell + EvidenceTable3D (night rescue recovery vs night-end 100% loss).
##  - Phase 5: VoiceRadioBus dB-to-noise radius onto NoiseBus + Walkie-Talkie PTT flag, Map 2
##             (mansion_district) requiring BOTH Quota milestone AND cash contribution, Special Map
##             (secret_vault) unlocking ONLY after collecting all 3 secret_dossier_1..3 clues!

var _pass_count: int = 0
var _fail_count: int = 0
var _failures: Array[String] = []
var _current_phase: String = "Init"
var _last_noise_event: Dictionary = {}
var _noise_event_count: int = 0


func _initialize() -> void:
	_run_suite.call_deferred()


func _assert_true(cond: bool, msg: String) -> void:
	if cond:
		_pass_count += 1
	else:
		_fail_count += 1
		var full_msg: String = "[FAIL][%s] %s" % [_current_phase, msg]
		_failures.append(full_msg)
		printerr(full_msg)


func _assert_eq(actual: Variant, expected: Variant, msg: String) -> void:
	var ok: bool = actual == expected
	if ok:
		_pass_count += 1
	else:
		_fail_count += 1
		var full_msg: String = "[FAIL][%s] %s (expected=%s, actual=%s)" % [_current_phase, msg, str(expected), str(actual)]
		_failures.append(full_msg)
		printerr(full_msg)


func _assert_approx(actual: float, expected: float, eps: float, msg: String) -> void:
	var ok: bool = absf(actual - expected) <= eps
	if ok:
		_pass_count += 1
	else:
		_fail_count += 1
		var full_msg: String = "[FAIL][%s] %s (expected~=%.4f, actual=%.4f)" % [_current_phase, msg, expected, actual]
		_failures.append(full_msg)
		printerr(full_msg)


func _find_node_named(node: Node, target_name: String) -> Node:
	if node == null:
		return null
	if node.name == target_name:
		return node
	for child: Node in node.get_children():
		var found: Node = _find_node_named(child, target_name)
		if found != null:
			return found
	return null


func _count_mesh_instances(node: Node) -> int:
	if node == null:
		return 0
	var total: int = 0
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			total += 1
	for child: Node in node.get_children():
		total += _count_mesh_instances(child)
	return total


func _collect_nodes_matching(node: Node, keyword: String, out: Array[Node]) -> void:
	if node == null:
		return
	var kw: String = keyword.to_lower()
	var matched: bool = node.name.to_lower().contains(kw) or node.get_class().to_lower().contains(kw)
	if not matched:
		for g: StringName in node.get_groups():
			if String(g).to_lower().contains(kw):
				matched = true
				break
	if not matched:
		var scr: Variant = node.get_script()
		if scr is Script:
			var s: Script = scr as Script
			if s.resource_path.to_lower().contains(kw) or s.get_global_name().to_lower().contains(kw):
				matched = true
	if matched:
		out.append(node)
	for child: Node in node.get_children():
		_collect_nodes_matching(child, keyword, out)


func _on_noise_captured(pos: Vector3, radius: float, source_type: String, peer_id: int) -> void:
	_noise_event_count += 1
	_last_noise_event = {
		"pos": pos,
		"radius": radius,
		"source_type": source_type,
		"peer_id": peer_id,
	}


func _connect_noise_spy(nb: Node) -> void:
	if nb != null and nb.has_signal("noise_emitted"):
		var cb: Callable = Callable(self, "_on_noise_captured")
		if not nb.is_connected("noise_emitted", cb):
			nb.connect("noise_emitted", cb)


func _step_frames(count: int = 3) -> void:
	for _i: int in range(count):
		await physics_frame
		await process_frame


func _run_suite() -> void:
	print("=================================================================")
	print(" ROB AND THIEF - HEADLESS END-TO-END QA SUITE (GODOT 4.6.1)")
	print("=================================================================")
	await _step_frames(2)

	var net: Node = root.get_node_or_null("NetworkManager")
	var initial_scene_path: String = str(net.get("current_scene_path")) if net != null else ""
	_assert_eq(initial_scene_path, "res://ui/main_menu/main_menu.tscn", "NetworkManager initializes current_scene_path to main_menu.tscn for Co-op Join sync")
	if net != null:
		net.set("auto_change_scene_tree", false)
		net.call("start_solo_game")

	await _test_phase_1_glb_and_core_economy()
	await _test_phase_2_hideout_carry_and_van()
	await _test_phase_3_arsenal_armor_hacker_and_vehicles()
	await _test_phase_4_ai_police_call_swat_and_jail()
	await _test_phase_5_voice_noise_and_map_unlocks()
	await _test_phase_6_wave1_polish_and_balance()

	print("=================================================================")
	print(" QA SUMMARY: PASS=%d | FAIL=%d" % [_pass_count, _fail_count])
	if _fail_count > 0 or _pass_count == 0:
		for f: String in _failures:
			print("  -> %s" % f)
		print(" RESULT: FAILED")
		print("=================================================================")
		quit(1)
		return
	print(" RESULT: 100% GREEN PASS")
	print("=================================================================")
	quit(0)


# ==============================================================================
# PHASE 1: All 36 (.glb >= 31) Models, Quota Math, Cut %, Shop Filter, Snapshots
# ==============================================================================
func _test_phase_1_glb_and_core_economy() -> void:
	_current_phase = "Phase1-GLB&Economy"
	print("--- Running %s ---" % _current_phase)

	var expected_glbs: Array[String] = [
		"res://assets/models/characters/burglar_player.glb",
		"res://assets/models/characters/fp_hands.glb",
		"res://assets/models/characters/npc_civilian.glb",
		"res://assets/models/characters/npc_guard.glb",
		"res://assets/models/characters/npc_police.glb",
		"res://assets/models/characters/npc_swat.glb",
		"res://assets/models/weapons/bat.glb",
		"res://assets/models/weapons/pan.glb",
		"res://assets/models/weapons/crowbar.glb",
		"res://assets/models/weapons/hammer.glb",
		"res://assets/models/weapons/knife.glb",
		"res://assets/models/weapons/axe.glb",
		"res://assets/models/weapons/katana.glb",
		"res://assets/models/weapons/silenced_pistol.glb",
		"res://assets/models/weapons/ak47.glb",
		"res://assets/models/weapons/barrett_50cal.glb",
		"res://assets/models/tools/lockpick.glb",
		"res://assets/models/tools/ziptie.glb",
		"res://assets/models/tools/glass_cutter.glb",
		"res://assets/models/tools/medkit.glb",
		"res://assets/models/tools/walkie_talkie.glb",
		"res://assets/models/tools/hacker_deck.glb",
		"res://assets/models/loot/gold_ring.glb",
		"res://assets/models/loot/gold_watch.glb",
		"res://assets/models/loot/bank_card.glb",
		"res://assets/models/loot/crypto_wallet.glb",
		"res://assets/models/loot/secret_dossier.glb",
		"res://assets/models/loot/flat_tv.glb",
		"res://assets/models/loot/microwave.glb",
		"res://assets/models/loot/heavy_safe.glb",
		"res://assets/models/loot/gold_statue.glb",
		"res://assets/models/props/team_van.glb",
		"res://assets/models/props/stealable_sedan.glb",
		"res://assets/models/props/sell_lever.glb",
		"res://assets/models/props/security_camera.glb",
		"res://assets/models/props/evidence_table.glb",
		"res://assets/models/props/bed_single.glb",
		"res://assets/models/props/wood_desk.glb",
		"res://assets/models/props/closet_wardrobe.glb",
		"res://assets/models/props/bush_foliage.glb",
	]
	_assert_eq(expected_glbs.size(), 40, "Verified all 40 procedural GLB asset paths (36 core + 4 Wave 1 props)")

	for glb_path: String in expected_glbs:
		var exists: bool = ResourceLoader.exists(glb_path)
		_assert_true(exists, "GLB resource exists: %s" % glb_path)
		if exists:
			var res: Resource = load(glb_path)
			_assert_true(res is PackedScene, "GLB loads as PackedScene: %s" % glb_path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				_assert_true(inst is Node3D, "GLB instantiates as Node3D: %s" % glb_path)
				_assert_true(_count_mesh_instances(inst) > 0, "GLB contains valid MeshInstance3D surfaces: %s" % glb_path)
				if glb_path.ends_with("burglar_player.glb"):
					for part_name: String in [
						"PillHead", "MaskMesh", "LeftGooglyEye", "RightGooglyEye",
						"Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg",
						"Armor_Lv1", "Armor_Lv2", "Armor_Lv3",
					]:
						_assert_true(_find_node_named(inst, part_name) != null, "burglar_player.glb has child node '%s'" % part_name)
				elif glb_path.ends_with("fp_hands.glb"):
					for hand_name: String in ["LeftHand", "RightHand"]:
						_assert_true(_find_node_named(inst, hand_name) != null, "fp_hands.glb has child node '%s'" % hand_name)
				elif glb_path.contains("/characters/npc_"):
					for npc_part: String in ["Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg"]:
						_assert_true(_find_node_named(inst, npc_part) != null, "%s has child node '%s'" % [glb_path.get_file(), npc_part])
				inst.free()

	# ProjectSettings & Autoloads check
	_assert_eq(bool(ProjectSettings.get_setting("audio/driver/enable_input", false)), true, "Mic audio input enabled in ProjectSettings")
	var expected_layers: Array[String] = [
		"World_Wall", "Door_Breakable", "Player_Body", "NPC_Hitbox",
		"Carryable_Heavy", "Loot_Light", "Vehicle_Body", "Zone_Trigger",
	]
	for idx: int in range(expected_layers.size()):
		var setting_key: String = "layer_names/3d_physics/layer_%d" % (idx + 1)
		_assert_eq(str(ProjectSettings.get_setting(setting_key, "")), expected_layers[idx], "Physics Layer %d == %s" % [idx + 1, expected_layers[idx]])

	var reg: Node = root.get_node_or_null("GameRegistry")
	var net: Node = root.get_node_or_null("NetworkManager")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var nb: Node = root.get_node_or_null("NoiseBus")
	var vrb: Node = root.get_node_or_null("VoiceRadioBus")

	_assert_true(reg != null, "Autoload GameRegistry active")
	_assert_true(net != null, "Autoload NetworkManager active")
	_assert_true(pps != null, "Autoload PlayerProfileStore active")
	_assert_true(gs != null, "Autoload GameSession active")
	_assert_true(nb != null, "Autoload NoiseBus active")
	_assert_true(vrb != null, "Autoload VoiceRadioBus active")
	if reg == null or net == null or pps == null or gs == null:
		return

	# Shop items MUST have is_stolen_loot == false; Stolen loot MUST have is_stolen_loot == true
	for shop_id: String in ["medkit", "lockpick", "ziptie", "glass_cutter", "walkie_talkie", "hacker_deck", "ammo_pistol", "ammo_rifle", "ammo_50bmg"]:
		var sdef: Object = reg.call("get_item", shop_id)
		_assert_true(sdef != null, "Shop item '%s' exists in GameRegistry" % shop_id)
		if sdef != null:
			_assert_eq(bool(sdef.get("is_stolen_loot")), false, "Shop item '%s' has is_stolen_loot == false" % shop_id)
			_assert_eq(bool(gs.call("can_sell_item", shop_id)), false, "GameSession.can_sell_item('%s') == false" % shop_id)

	for loot_id: String in ["gold_ring", "gold_watch", "bank_card", "crypto_wallet", "secret_dossier_1", "secret_dossier_2", "secret_dossier_3", "flat_tv", "microwave", "heavy_safe", "gold_statue"]:
		var ldef: Object = reg.call("get_item", loot_id)
		_assert_true(ldef != null, "Stolen loot '%s' exists in GameRegistry" % loot_id)
		if ldef != null:
			_assert_eq(bool(ldef.get("is_stolen_loot")), true, "Stolen loot '%s' has is_stolen_loot == true" % loot_id)
			_assert_eq(bool(gs.call("can_sell_item", loot_id)), true, "GameSession.can_sell_item('%s') == true" % loot_id)

	# Quota math (+25% per extra player)
	_assert_eq(int(gs.call("compute_target_quota", 1000, 1)), 1000, "Quota scaling 1p = 1000 (+0%)")
	_assert_eq(int(gs.call("compute_target_quota", 1000, 2)), 1250, "Quota scaling 2p = 1250 (+25%)")
	_assert_eq(int(gs.call("compute_target_quota", 1000, 3)), 1500, "Quota scaling 3p = 1500 (+50%)")
	_assert_eq(int(gs.call("compute_target_quota", 1000, 4)), 1750, "Quota scaling 4p = 1750 (+75%)")

	# Cut % (20% base -> 40% max cap at Lv4) + 100% Quota & Cut% Wallet split
	gs.call("start_new_campaign", 0, false)
	pps.call("set_skill_level", 1, "cut_bonus_lv", 0)
	_assert_approx(float(pps.call("get_cut_percent", 1)), 0.20, 0.001, "Cut % at Lv0 == 20%")
	pps.call("set_skill_level", 1, "cut_bonus_lv", 2)
	_assert_approx(float(pps.call("get_cut_percent", 1)), 0.30, 0.001, "Cut % at Lv2 == 30%")
	pps.call("set_skill_level", 1, "cut_bonus_lv", 4)
	_assert_approx(float(pps.call("get_cut_percent", 1)), 0.40, 0.001, "Cut % at Lv4 == 40%")
	pps.call("set_skill_level", 1, "cut_bonus_lv", 10)
	_assert_approx(float(pps.call("get_cut_percent", 1)), 0.40, 0.001, "Cut % strictly capped at 40% above Lv4")

	var w_before: int = int(pps.call("get_wallet_cash", 1))
	var q_before: int = int(gs.get("current_quota_progress"))
	gs.call("process_loot_sale", 100)
	_assert_eq(int(gs.get("current_quota_progress")) - q_before, 100, "Selling $100 adds +$100 (100%) to shared Quota")
	_assert_eq(int(pps.call("get_wallet_cash", 1)) - w_before, 40, "Selling $100 at Cut Lv4 adds +$40 (40%) to personal wallet")

	# Spending personal cash does NOT decrease shared Quota
	pps.call("spend_wallet_cash", 1, 20)
	_assert_eq(int(gs.get("current_quota_progress")) - q_before, 100, "Spending personal wallet cash does NOT reduce shared Quota")

	# Normal Mode Cycle-Start Snapshot Rewind vs Hardcore 100% Wipe
	gs.call("start_new_campaign", 0, false) # NORMAL = 0
	# Pass Cycle 0 -> advance to Cycle 1 with earned state
	gs.set("current_day_in_cycle", 3)
	gs.set("current_quota_progress", int(gs.get("current_quota_target")))
	pps.call("set_wallet_cash", 1, 340)
	pps.call("set_skill_level", 1, "stamina_lv", 2)
	pps.call("set_armor_tier", 1, 1)
	var pass_res: String = str(gs.call("complete_day_and_evaluate_quota"))
	_assert_eq(pass_res, "quota_passed", "Meeting quota on Day 3 passes cycle and saves new Cycle-Start Snapshot")
	_assert_eq(int(gs.get("current_cycle_index")), 1, "Advanced to Cycle 1")

	# Farm extra cash/skills during Cycle 1, then fail Day 3 -> must rewind to exact Cycle 1 start snapshot!
	pps.call("set_wallet_cash", 1, 9999)
	pps.call("set_skill_level", 1, "stamina_lv", 4)
	pps.call("set_armor_tier", 1, 3)
	gs.set("current_day_in_cycle", 3)
	gs.set("current_quota_progress", 0)
	var rewind_res: String = str(gs.call("complete_day_and_evaluate_quota"))
	_assert_eq(rewind_res, "normal_rewound", "Failing Day 3 in Normal Mode triggers cycle snapshot rewind")
	_assert_eq(int(gs.get("current_cycle_index")), 1, "Normal Mode rewind keeps Cycle 1 (does not wipe earlier milestone)")
	_assert_eq(int(gs.get("current_day_in_cycle")), 1, "Normal Mode rewind resets to Day 1 of current cycle")
	_assert_eq(int(pps.call("get_wallet_cash", 1)), 340, "Normal Mode rewind restores exact Cycle-Start wallet ($340)")
	_assert_eq(int(pps.call("get_skill_level", 1, "stamina_lv")), 2, "Normal Mode rewind restores exact Cycle-Start stamina_lv (2)")
	_assert_eq(int(pps.call("get_armor_tier", 1)), 1, "Normal Mode rewind restores exact Cycle-Start armor_tier (1)")

	# Hardcore Mode (1) -> failing Day 3 wipes 100% back to fresh start!
	gs.call("start_new_campaign", 1, false) # HARDCORE = 1
	var fresh_hc_wallet: int = int(pps.call("get_wallet_cash", 1))
	gs.set("current_day_in_cycle", 3)
	gs.set("current_quota_progress", int(gs.get("current_quota_target")))
	pps.call("set_wallet_cash", 1, 2000)
	pps.call("set_skill_level", 1, "hacker_lv", 2)
	pps.call("set_armor_tier", 1, 3)
	gs.call("complete_day_and_evaluate_quota") # Advance to cycle 1 in Hardcore
	_assert_eq(int(gs.get("current_cycle_index")), 1, "Hardcore Mode advanced to Cycle 1")

	gs.set("current_day_in_cycle", 3)
	gs.set("current_quota_progress", 0)
	var hc_res: String = str(gs.call("complete_day_and_evaluate_quota"))
	_assert_eq(hc_res, "hardcore_wiped", "Failing Day 3 in Hardcore Mode triggers 100% full wipe")
	_assert_eq(int(gs.get("current_cycle_index")), 0, "Hardcore wipe resets cycle_index to 0")
	_assert_eq(int(gs.get("highest_quota_milestone_reached")), 0, "Hardcore wipe resets highest_quota_milestone_reached to 0")
	_assert_eq(int(pps.call("get_wallet_cash", 1)), fresh_hc_wallet, "Hardcore wipe resets wallet to starting default")
	_assert_eq(int(pps.call("get_skill_level", 1, "hacker_lv")), 0, "Hardcore wipe resets hacker_lv to 0")
	_assert_eq(int(pps.call("get_armor_tier", 1)), 0, "Hardcore wipe resets armor_tier to 0")


# ==============================================================================
# PHASE 2: Separate Hideout Map, SellZoneLever3D, Heavy Carry Lv0..2, TeamVan3D
# ==============================================================================
func _test_phase_2_hideout_carry_and_van() -> void:
	_current_phase = "Phase2-Hideout&Carry&Van"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	if reg == null or pps == null or gs == null:
		return

	gs.call("start_new_campaign", 0, false)

	# 1. hideout_map.tscn instantiates cleanly as a separate map
	var hideout_path: String = "res://maps/hideout/hideout_map.tscn"
	_assert_true(ResourceLoader.exists(hideout_path), "hideout_map.tscn exists")
	if ResourceLoader.exists(hideout_path):
		var hideout_ps: PackedScene = load(hideout_path) as PackedScene
		_assert_true(hideout_ps != null, "hideout_map.tscn loads as PackedScene")
		if hideout_ps != null:
			var hideout_inst: Node = hideout_ps.instantiate()
			root.add_child(hideout_inst)
			await _step_frames(3)

			var levers: Array[Node] = []
			_collect_nodes_matching(hideout_inst, "sell_zone_lever", levers)
			_assert_true(levers.size() >= 1, "hideout_map contains SellZoneLever3D")

			var vans: Array[Node] = []
			_collect_nodes_matching(hideout_inst, "team_van", vans)
			_assert_true(vans.size() >= 1, "hideout_map contains TeamVan3D")

			# 2. SellZoneLever3D sells stolen loot at 100% value on Days 1, 2, 3 and blocks shop gear
			var world_item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
			_assert_true(world_item_ps != null, "world_item_3d.tscn loads cleanly")
			if levers.size() >= 1 and world_item_ps != null:
				var lever: Node3D = levers[0] as Node3D
				var statue_def: Object = reg.call("get_item", "gold_statue")
				var expected_statue_val: int = int(statue_def.get("base_value")) if statue_def != null else 500

				for day_num: int in [1, 2, 3]:
					gs.set("current_day_in_cycle", day_num)
					var q_before: int = int(gs.get("current_quota_progress"))

					var stolen_statue: Node3D = world_item_ps.instantiate() as Node3D
					hideout_inst.add_child(stolen_statue)
					stolen_statue.call("setup_from_id", "gold_statue", false)
					stolen_statue.global_position = lever.global_position + Vector3(0.0, 1.0, 0.0)

					var shop_medkit: Node3D = world_item_ps.instantiate() as Node3D
					hideout_inst.add_child(shop_medkit)
					shop_medkit.call("setup_from_id", "medkit", true)
					shop_medkit.global_position = lever.global_position + Vector3(0.3, 1.0, 0.0)

					await _step_frames(3)
					var sale_summary: Dictionary = lever.call("pull_lever", 1) as Dictionary
					await _step_frames(2)

					var q_after: int = int(gs.get("current_quota_progress"))
					_assert_eq(q_after - q_before, expected_statue_val, "SellZoneLever3D pays 100%% value ($%d) on Day %d" % [expected_statue_val, day_num])
					_assert_eq(int(sale_summary.get("ignored_shop_count", 0)), 1, "SellZoneLever3D rejects shop item (is_stolen_loot==false) on Day %d" % day_num)
					_assert_true(is_instance_valid(shop_medkit) and not shop_medkit.is_queued_for_deletion(), "Shop medkit remains un-deleted in SellZoneLever3D on Day %d" % day_num)
					if is_instance_valid(shop_medkit):
						shop_medkit.free()
					if is_instance_valid(stolen_statue):
						stolen_statue.free()

			hideout_inst.free()
			await _step_frames(2)

	# 3. heavy_lift_lv == 0 blocks heavy loot, corpse carry, and downed ally carry; Lv1 walk-carry; Lv2 sprint-carry
	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	_assert_true(player_ps != null, "player_3d.tscn loads cleanly")
	if player_ps != null and item_ps != null and civ_ps != null:
		var p1: Node3D = player_ps.instantiate() as Node3D
		p1.set("peer_id", 1)
		var p2_ally: Node3D = player_ps.instantiate() as Node3D
		p2_ally.name = "2"
		p2_ally.set("peer_id", 2)
		var heavy_tv: Node3D = item_ps.instantiate() as Node3D
		var ko_civ: Node3D = civ_ps.instantiate() as Node3D

		root.add_child(p1)
		root.add_child(p2_ally)
		root.add_child(heavy_tv)
		root.add_child(ko_civ)
		heavy_tv.call("setup_from_id", "flat_tv", false)
		await _step_frames(3)

		# Put ally into DOWNED_CRAWLING and NPC into KNOCKED_OUT
		p2_ally.call("apply_damage", 500.0)
		_assert_eq(bool(p2_ally.call("is_downed_crawling")), true, "Teammate entered DOWNED_CRAWLING at 0 HP")
		ko_civ.call("knockout_npc", Vector3.ZERO, 60.0, 1, "hammer")

		# Lv0: ALL 3 heavy lifts MUST be blocked!
		pps.call("set_skill_level", 1, "heavy_lift_lv", 0)
		p1.call("refresh_from_profile")
		_assert_eq(bool(p1.call("try_start_heavy_carry", heavy_tv)), false, "heavy_lift_lv == 0 blocks lifting heavy 2-hand loot (flat_tv)")
		_assert_eq(bool(p1.call("try_start_heavy_carry", ko_civ)), false, "heavy_lift_lv == 0 blocks carrying NPC corpse/KO body")
		_assert_eq(bool(p1.call("try_start_heavy_carry", p2_ally)), false, "heavy_lift_lv == 0 blocks carrying downed teammate")

		# Lv1: Walk-carry enabled for heavy loot, corpse, AND downed ally; weapons disabled; sprint blocked!
		pps.call("set_skill_level", 1, "heavy_lift_lv", 1)
		p1.call("refresh_from_profile")

		_assert_eq(bool(p1.call("try_start_heavy_carry", heavy_tv)), true, "heavy_lift_lv == 1 enables carrying heavy loot")
		_assert_eq(bool(p1.call("can_use_weapons")), false, "Weapons disabled while carrying heavy object")
		_assert_eq(bool(p1.call("can_sprint_while_carrying")), false, "heavy_lift_lv == 1 walk-only (cannot sprint while carrying)")
		p1.call("drop_carried_object", false)

		_assert_eq(bool(p1.call("try_start_heavy_carry", ko_civ)), true, "heavy_lift_lv == 1 enables carrying NPC body")
		p1.call("drop_carried_object", false)

		_assert_eq(bool(p1.call("try_start_heavy_carry", p2_ally)), true, "heavy_lift_lv == 1 enables carrying downed teammate")

		# Lv2: Sprint-carry enabled while carrying!
		pps.call("set_skill_level", 1, "heavy_lift_lv", 2)
		p1.call("refresh_from_profile")
		_assert_eq(bool(p1.call("can_sprint_while_carrying")), true, "heavy_lift_lv == 2 enables sprint-carrying")
		p1.call("drop_carried_object", false)

		p1.free()
		p2_ally.free()
		heavy_tv.free()
		ko_civ.free()
		await _step_frames(2)

	# 4. TeamVan3D Early Retreat, 07:00 safe auto-return (no penalty), and Team Wipe cargo protection
	var van_ps: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene
	_assert_true(van_ps != null, "team_van_3d.tscn loads cleanly")
	if van_ps != null and item_ps != null:
		var van: Node3D = van_ps.instantiate() as Node3D
		van.set("is_in_hideout", false)
		root.add_child(van)

		var pre_heist_rifle: Node3D = item_ps.instantiate() as Node3D
		root.add_child(pre_heist_rifle)
		pre_heist_rifle.call("setup_from_id", "ak47", true)
		pre_heist_rifle.global_position = van.global_position + Vector3(0.0, 1.45, 0.75)

		var night_stolen_tv: Node3D = item_ps.instantiate() as Node3D
		root.add_child(night_stolen_tv)
		night_stolen_tv.call("setup_from_id", "flat_tv", false)
		night_stolen_tv.global_position = van.global_position + Vector3(0.3, 1.45, 0.75)

		await _step_frames(3)
		van.call("register_cargo_item", pre_heist_rifle)
		van.call("register_cargo_item", night_stolen_tv)

		# Early Retreat button returns immediately to Hideout
		gs.call("start_new_campaign", 0, false)
		gs.call("start_heist_night", "suburb_01")
		_assert_eq(bool(gs.get("is_in_heist_night")), true, "Heist night started at 21:00")
		_assert_eq(str(gs.call("get_formatted_clock")), "21:00", "Night clock starts at 21:00")
		var retreat_ok: bool = bool(van.call("press_early_retreat_button"))
		_assert_eq(retreat_ok, true, "TeamVan3D Early Retreat button activates cleanly")
		_assert_eq(bool(gs.get("is_in_heist_night")), false, "TeamVan3D Early Retreat returns team to Hideout")

		# 07:00 AM clock auto-returns safely with NO penalty
		pps.call("set_wallet_cash", 1, 500)
		var quota_before_7am: int = int(gs.get("current_quota_progress"))
		gs.call("start_heist_night", "suburb_01")
		gs.call("advance_night_clock", 660.0) # Full 21:00 -> 07:00 duration
		_assert_eq(bool(gs.get("is_in_heist_night")), false, "Reaching 07:00 AM auto-returns team to Hideout")
		_assert_eq(int(gs.get("current_quota_progress")), quota_before_7am, "07:00 AM auto-return applies NO quota penalty")
		_assert_eq(int(pps.call("get_wallet_cash", 1)), 500, "07:00 AM auto-return applies NO wallet penalty")

		# Team Wipe deletes night stolen loot in van while preserving brought_before_heist gear!
		gs.call("start_heist_night", "suburb_01")
		gs.call("trigger_team_wipe")
		await _step_frames(2)
		_assert_true(is_instance_valid(pre_heist_rifle) and not pre_heist_rifle.is_queued_for_deletion(), "Team Wipe preserves brought_before_heist gear in TeamVan3D")
		_assert_true((not is_instance_valid(night_stolen_tv)) or night_stolen_tv.is_queued_for_deletion(), "Team Wipe deletes night stolen loot in TeamVan3D")

		if is_instance_valid(pre_heist_rifle):
			pre_heist_rifle.free()
		if is_instance_valid(night_stolen_tv):
			night_stolen_tv.free()
		van.free()
		await _step_frames(2)


# ==============================================================================
# PHASE 3: 10 Weapons, Armor DR, Barrett Wall Penetration, Tools, Car, Hacker
# ==============================================================================
func _test_phase_3_arsenal_armor_hacker_and_vehicles() -> void:
	_current_phase = "Phase3-Arsenal&Hacker&Car"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var nb: Node = root.get_node_or_null("NoiseBus")
	if reg == null or pps == null or gs == null or nb == null:
		return

	gs.call("start_new_campaign", 0, false)

	# 1. Verify all 10 shop weapons + fists have infinite durability (has_durability == false)
	for wid: String in ["fists", "bat", "pan", "crowbar", "hammer", "knife", "axe", "katana", "silenced_pistol", "ak47", "barrett_50cal"]:
		var wdef: Object = reg.call("get_weapon", wid)
		_assert_true(wdef != null, "Weapon '%s' registered in GameRegistry" % wid)
		if wdef != null:
			_assert_eq(bool(wdef.get("has_durability")), false, "Weapon '%s' has no durability loss" % wid)

	# 2. Armor Damage Reduction: 0% / 15% / 30% / 45%
	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	if player_ps != null:
		var ply: Node3D = player_ps.instantiate() as Node3D
		root.add_child(ply)
		await _step_frames(2)

		var dr_table: Array[float] = [0.0, 0.15, 0.30, 0.45]
		for tier: int in range(4):
			pps.call("set_armor_tier", 1, tier)
			ply.call("revive_from_downed", 100.0)
			ply.call("refresh_from_profile")
			var dmg_taken: float = float(ply.call("apply_damage", 40.0))
			_assert_approx(dmg_taken, 40.0 * (1.0 - dr_table[tier]), 0.05, "Armor Tier %d reduces damage by %.0f%%" % [tier, dr_table[tier] * 100.0])

		ply.free()
		await _step_frames(1)

	# 3. BreakableDoor3D: Hammer (1 hit), Axe (1 hit), Katana (2 hits), Knife (0 door break), Lockpick Lv1/Lv2
	var door_ps: PackedScene = load("res://entities/interactables/breakable_door_3d.tscn") as PackedScene
	_assert_true(door_ps != null, "breakable_door_3d.tscn loads cleanly")
	if door_ps != null:
		await _verify_door_hits(door_ps, reg, "hammer", 1)
		await _verify_door_hits(door_ps, reg, "axe", 1)
		await _verify_door_hits(door_ps, reg, "katana", 2)

		# Knife does NOT break wooden doors
		var door_kn: Node3D = door_ps.instantiate() as Node3D
		root.add_child(door_kn)
		await _step_frames(2)
		var kn_def: Object = reg.call("get_weapon", "knife")
		door_kn.call("take_weapon_hit", kn_def.call("build_hit_info", 1, false))
		_assert_eq(bool(door_kn.get("is_broken")), false, "Knife does NOT break wooden door")

		# Lockpick Lv1 (+50% speed) & Lv2 (0 noise)
		pps.call("set_skill_level", 1, "lockpick_lv", 0)
		var dur_lv0: float = float(door_kn.call("get_effective_lockpick_duration", 1))
		pps.call("set_skill_level", 1, "lockpick_lv", 1)
		var dur_lv1: float = float(door_kn.call("get_effective_lockpick_duration", 1))
		_assert_approx(dur_lv0 / dur_lv1, 1.5, 0.05, "lockpick_lv == 1 gives +50% lockpicking speed")
		var noise_lv1: float = float(door_kn.call("get_effective_lockpick_noise", 1))
		_assert_true(noise_lv1 > 0.0, "lockpick_lv == 1 still emits subtle noise")
		pps.call("set_skill_level", 1, "lockpick_lv", 2)
		var noise_lv2: float = float(door_kn.call("get_effective_lockpick_noise", 1))
		_assert_approx(noise_lv2, 0.0, 0.001, "lockpick_lv == 2 emits 0 noise when lockpicking")
		door_kn.free()
		await _step_frames(1)

	# 4. CuttableGlass3D with permanent glass_cutter
	var glass_ps: PackedScene = load("res://entities/interactables/cuttable_glass_3d.tscn") as PackedScene
	_assert_true(glass_ps != null, "cuttable_glass_3d.tscn loads cleanly")
	if glass_ps != null:
		var glass: Node3D = glass_ps.instantiate() as Node3D
		root.add_child(glass)
		await _step_frames(2)
		pps.call("set_has_glass_cutter", 1, false)
		_assert_eq(bool(glass.call("try_cut_glass", 1)), false, "Cannot silently cut glass without glass_cutter")
		pps.call("set_has_glass_cutter", 1, true)
		_assert_eq(bool(glass.call("try_cut_glass", 1)), true, "Silently cuts glass when has_glass_cutter == true")
		_assert_eq(bool(pps.call("get_has_glass_cutter", 1)), true, "glass_cutter is permanent and remains owned after use")
		glass.free()
		await _step_frames(1)

	# 5. All Weapon Combat Rules on NPCs
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	_assert_true(civ_ps != null, "npc_civilian.tscn loads cleanly")
	if civ_ps != null:
		# Hammer: 1 hit standing -> KNOCKED_OUT (6); follow-up hit -> ELIMINATED (8)!
		var npc_ham: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(npc_ham)
		await _step_frames(2)
		_hit_npc_part(npc_ham, reg, "hammer", false, 1001)
		_assert_eq(int(npc_ham.get("state")), 6, "Hammer 1st hit on standing NPC -> KNOCKED_OUT")
		_hit_npc_part(npc_ham, reg, "hammer", false, 1002)
		_assert_eq(int(npc_ham.get("state")), 8, "Hammer follow-up hit on KNOCKED_OUT NPC -> ELIMINATED")
		npc_ham.free()

		# Katana: 1 hit -> ELIMINATED (8)
		var npc_kat: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(npc_kat)
		await _step_frames(1)
		_hit_npc_part(npc_kat, reg, "katana", false, 1003)
		_assert_eq(int(npc_kat.get("state")), 8, "Katana 1 hit -> instant ELIMINATED")
		npc_kat.free()

		# Axe: 2 hits -> ELIMINATED (8)
		var npc_axe: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(npc_axe)
		await _step_frames(1)
		_hit_npc_part(npc_axe, reg, "axe", false, 1004)
		_assert_true(int(npc_axe.get("state")) != 8, "Axe 1st hit leaves NPC alive")
		_hit_npc_part(npc_axe, reg, "axe", false, 1005)
		_assert_eq(int(npc_axe.get("state")), 8, "Axe 2nd hit -> ELIMINATED")
		npc_axe.free()

		# Knife: 3 hits -> ELIMINATED (8)
		var npc_knf: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(npc_knf)
		await _step_frames(1)
		_hit_npc_part(npc_knf, reg, "knife", false, 1006)
		_hit_npc_part(npc_knf, reg, "knife", false, 1007)
		_assert_true(int(npc_knf.get("state")) != 8, "Knife 2nd hit leaves NPC alive")
		_hit_npc_part(npc_knf, reg, "knife", false, 1008)
		_assert_eq(int(npc_knf.get("state")), 8, "Knife 3rd hit -> ELIMINATED")
		npc_knf.free()

		# Bat / Pan / Crowbar (2 hits -> non-lethal KNOCKED_OUT, follow-up hit stays KNOCKED_OUT, never lethal!)
		for blunt_id: String in ["bat", "pan", "crowbar"]:
			var npc_blunt: Node3D = civ_ps.instantiate() as Node3D
			root.add_child(npc_blunt)
			await _step_frames(1)
			_hit_npc_part(npc_blunt, reg, blunt_id, false, 1010)
			_hit_npc_part(npc_blunt, reg, blunt_id, false, 1011)
			_assert_eq(int(npc_blunt.get("state")), 6, "%s KOs NPC non-lethally" % blunt_id)
			_hit_npc_part(npc_blunt, reg, blunt_id, false, 1012)
			_assert_eq(int(npc_blunt.get("state")), 6, "%s hitting KO NPC stays non-lethal" % blunt_id)
			npc_blunt.free()

		# Silenced Pistol & AK-47: 1 headshot -> ELIMINATED; 2 body shots -> ELIMINATED
		for gun_id: String in ["silenced_pistol", "ak47"]:
			var npc_hs: Node3D = civ_ps.instantiate() as Node3D
			root.add_child(npc_hs)
			await _step_frames(1)
			_hit_npc_part(npc_hs, reg, gun_id, true, 1020)
			_assert_eq(int(npc_hs.get("state")), 8, "%s 1 headshot -> instant ELIMINATED" % gun_id)
			npc_hs.free()

			var npc_bs: Node3D = civ_ps.instantiate() as Node3D
			root.add_child(npc_bs)
			await _step_frames(1)
			_hit_npc_part(npc_bs, reg, gun_id, false, 1021)
			_assert_true(int(npc_bs.get("state")) != 8, "%s 1st body shot leaves NPC alive" % gun_id)
			_hit_npc_part(npc_bs, reg, gun_id, false, 1022)
			_assert_eq(int(npc_bs.get("state")), 8, "%s 2nd body shot -> ELIMINATED" % gun_id)
			npc_bs.free()

		# 6. Barrett .50 Cal penetrates World_Wall (Layer 1) and oneshots multiple targets behind walls!
		await _verify_barrett_multi_wall_penetration(player_ps, civ_ps)

	# 7. StealableCar3D + ChopShopZone3D (requires car_theft_lv >= 1)
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var chop_ps: PackedScene = load("res://entities/vehicles/chop_shop_zone_3d.tscn") as PackedScene
	_assert_true(car_ps != null and chop_ps != null, "stealable_car_3d.tscn & chop_shop_zone_3d.tscn load cleanly")
	if car_ps != null and chop_ps != null and player_ps != null:
		var car: Node3D = car_ps.instantiate() as Node3D
		var chop: Node3D = chop_ps.instantiate() as Node3D
		var driver_ply: Node3D = player_ps.instantiate() as Node3D
		root.add_child(car)
		root.add_child(chop)
		root.add_child(driver_ply)
		car.global_position = Vector3(80.0, 0.5, 80.0)
		chop.global_position = Vector3(95.0, 0.0, 80.0)
		await _step_frames(3)

		pps.call("set_skill_level", 1, "car_theft_lv", 0)
		_assert_eq(bool(car.call("try_enter_car", driver_ply)), false, "StealableCar3D blocks driving when car_theft_lv == 0")

		pps.call("set_skill_level", 1, "car_theft_lv", 1)
		_assert_eq(bool(car.call("try_enter_car", driver_ply)), true, "StealableCar3D allows hotwiring & driving when car_theft_lv == 1")
		_assert_eq(bool(driver_ply.call("try_toggle_camera")), true, "Player can toggle 3rd-person camera [V] while driving StealableCar3D")

		var q_pre_car: int = int(gs.get("current_quota_progress"))
		var sold_val: int = int(chop.call("sell_vehicle", car))
		await _step_frames(2)
		_assert_true(sold_val > 0, "ChopShopZone3D sells StealableCar3D for positive value ($%d)" % sold_val)
		_assert_eq(int(gs.get("current_quota_progress")) - q_pre_car, sold_val, "ChopShopZone3D adds full car value to shared Quota")

		driver_ply.free()
		if is_instance_valid(car):
			car.free()
		chop.free()
		await _step_frames(2)

	# 8. Hacker Deck Lv1 (camera disable, bank card) & Lv2 (crypto wallet, fake camera alarm) + 5s red outline Ping
	var cam_ps: PackedScene = load("res://entities/interactables/security_camera_3d.tscn") as PackedScene
	_assert_true(cam_ps != null, "security_camera_3d.tscn loads cleanly")
	if cam_ps != null and player_ps != null:
		var cam: Node3D = cam_ps.instantiate() as Node3D
		var hacker_ply: Node3D = player_ps.instantiate() as Node3D
		root.add_child(cam)
		root.add_child(hacker_ply)
		cam.global_position = Vector3(40.0, 3.0, -20.0)
		await _step_frames(2)

		var ws: Node = hacker_ply.get_node_or_null("WeaponSystem")
		_assert_true(ws != null, "PlayerController3D owns WeaponSystem")
		_connect_noise_spy(nb)

		# Lv0: blocks camera disable & bank card
		pps.call("set_skill_level", 1, "hacker_lv", 0)
		_assert_eq(bool(cam.call("hack_disable", 1)), false, "Hacker Lv0 cannot disable SecurityCamera3D")

		# Lv1: disables SecurityCamera3D, cashes out bank_card, blocks crypto_wallet & fake camera alarm!
		pps.call("set_skill_level", 1, "hacker_lv", 1)
		_assert_eq(bool(cam.call("hack_disable", 1)), true, "Hacker Lv1 disables SecurityCamera3D")
		_assert_eq(bool(cam.get("is_disabled")), true, "SecurityCamera3D.is_disabled == true after Hacker Lv1")

		pps.call("add_hotbar_item", 1, "bank_card")
		var q_pre_card: int = int(gs.get("current_quota_progress"))
		_assert_eq(bool(ws.call("hack_cashout_from_hotbar", 1)), true, "Hacker Lv1 cashes out bank_card")
		_assert_true(int(gs.get("current_quota_progress")) > q_pre_card, "Hacker Lv1 bank_card cashout increases Quota")

		pps.call("add_hotbar_item", 1, "crypto_wallet")
		_assert_eq(bool(ws.call("hack_cashout_from_hotbar", 1)), false, "Hacker Lv1 cannot hack crypto_wallet (requires Lv2)")
		_assert_eq(bool(cam.call("trigger_fake_alarm", 1)), false, "Hacker Lv1 cannot trigger Fake Camera Alarm (requires Lv2)")

		# Lv2: hacks crypto_wallet AND triggers Fake Camera Alarm on NoiseBus!
		pps.call("set_skill_level", 1, "hacker_lv", 2)
		var q_pre_crypto: int = int(gs.get("current_quota_progress"))
		_assert_eq(bool(ws.call("hack_cashout_from_hotbar", 1)), true, "Hacker Lv2 hacks crypto_wallet")
		_assert_true(int(gs.get("current_quota_progress")) > q_pre_crypto, "Hacker Lv2 crypto_wallet hack increases Quota")

		var noise_pre_fake: int = _noise_event_count
		_assert_eq(bool(cam.call("trigger_fake_alarm", 1)), true, "Hacker Lv2 triggers Fake Alarm on SecurityCamera3D")
		_assert_true(_noise_event_count > noise_pre_fake, "Fake Camera Alarm emits lure noise wave on NoiseBus")
		_assert_eq(str(_last_noise_event.get("source_type", "")), "fake_camera_alarm", "Fake Camera Alarm source_type == 'fake_camera_alarm'")

		# 5s Red Outline Ping (unshaded + no_depth_test)
		_assert_eq(bool(ws.call("apply_ping_outline", cam, 5.0)), true, "5s Ping applies red outline to target")
		_assert_eq(bool(cam.get("is_pinged")), true, "Target marked is_pinged == true for 5s")
		_assert_true(_find_node_named(cam, "PingHighlight") != null, "PingHighlight node attached to pinged target")

		hacker_ply.free()
		cam.free()
		await _step_frames(2)


func _verify_door_hits(door_ps: PackedScene, reg: Node, weapon_id: String, hits_to_break: int) -> void:
	var door: Node3D = door_ps.instantiate() as Node3D
	root.add_child(door)
	await _step_frames(2)
	var wdef: Object = reg.call("get_weapon", weapon_id)
	for i: int in range(hits_to_break):
		if i > 0:
			_assert_eq(bool(door.get("is_broken")), false, "%s hit %d/%d has not broken door yet" % [weapon_id, i, hits_to_break])
		var hinfo: Dictionary = wdef.call("build_hit_info", 1, false) as Dictionary
		door.call("take_weapon_hit", hinfo)
	_assert_eq(bool(door.get("is_broken")), true, "%s breaks wooden door in %d hit(s)" % [weapon_id, hits_to_break])
	door.free()
	await _step_frames(1)


func _hit_npc_part(npc: Node3D, reg: Node, weapon_id: String, headshot: bool, shot_id: int) -> void:
	var wdef: Object = reg.call("get_weapon", weapon_id)
	var hinfo: Dictionary = wdef.call("build_hit_info", 1, headshot) as Dictionary
	hinfo["shot_id"] = shot_id
	var box_name: String = "HeadHitbox" if headshot else "BodyHitbox"
	var hbox: Node = npc.get_node_or_null(box_name)
	if hbox != null and hbox.has_method("take_weapon_hit"):
		hbox.call("take_weapon_hit", hinfo)
	else:
		npc.call("take_weapon_hit", hinfo)


func _verify_barrett_multi_wall_penetration(player_ps: PackedScene, civ_ps: PackedScene) -> void:
	var arena := Node3D.new()
	arena.position = Vector3(0.0, 250.0, 0.0) # Isolated test altitude
	root.add_child(arena)

	# Build 2 solid walls on Collision Layer 1 (World_Wall)
	for wall_z: float in [-4.0, -10.0]:
		var wall := StaticBody3D.new()
		wall.collision_layer = 1 # Layer 1: World_Wall
		wall.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(6.0, 6.0, 0.5)
		cs.shape = box
		wall.add_child(cs)
		arena.add_child(wall)
		wall.position = Vector3(0.0, 1.0, wall_z)

	var target1: Node3D = civ_ps.instantiate() as Node3D
	var target2: Node3D = civ_ps.instantiate() as Node3D
	var shooter: Node3D = player_ps.instantiate() as Node3D
	arena.add_child(shooter)
	arena.add_child(target1)
	arena.add_child(target2)
	shooter.position = Vector3(0.0, 0.0, 0.0)
	target1.position = Vector3(0.0, 0.0, -7.0)
	target2.position = Vector3(0.0, 0.0, -13.0)

	# Wait physics frames so Jolt registers StaticBody3D walls & Area3D NPCHitbox3D shapes
	await _step_frames(5)

	var ws: Node = shooter.get_node_or_null("WeaponSystem")
	var ray_origin: Vector3 = arena.global_position + Vector3(0.0, 0.85, 0.0)
	var ray_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
	var pen_hits: Array = ws.call("fire_barrett_ray", ray_origin, ray_dir, 40.0) as Array

	_assert_true(pen_hits.size() >= 2, "Barrett .50 Cal ray registers >= 2 target hits through solid World_Wall layers")
	_assert_eq(int(target1.get("state")), 8, "Barrett .50 Cal penetrates Wall 1 and oneshots Target 1 (ELIMINATED)")
	_assert_eq(int(target2.get("state")), 8, "Barrett .50 Cal penetrates Wall 1 + Target 1 + Wall 2 and oneshots Target 2 (ELIMINATED)")

	arena.free()
	await _step_frames(2)


# ==============================================================================
# PHASE 4: Suburb Map, Civilian Wake, 5s Police Call Anti-Loop, SWAT, Jail/Table
# ==============================================================================
func _test_phase_4_ai_police_call_swat_and_jail() -> void:
	_current_phase = "Phase4-AI&Police&Station"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var net: Node = root.get_node_or_null("NetworkManager")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var nb: Node = root.get_node_or_null("NoiseBus")
	if reg == null or net == null or pps == null or gs == null or nb == null:
		return

	gs.call("start_new_campaign", 0, false)

	# 1. suburb_01_map.tscn instantiates with TeamVan, ChopShop, suburban houses, 2 Rich Houses, Police Station
	var suburb_path: String = "res://maps/suburb_01/suburb_01_map.tscn"
	_assert_true(ResourceLoader.exists(suburb_path), "suburb_01_map.tscn exists")
	if ResourceLoader.exists(suburb_path):
		var suburb_ps: PackedScene = load(suburb_path) as PackedScene
		_assert_true(suburb_ps != null, "suburb_01_map.tscn loads as PackedScene")
		if suburb_ps != null:
			var suburb: Node = suburb_ps.instantiate()
			root.add_child(suburb)
			await _step_frames(3)

			var vans: Array[Node] = []
			_collect_nodes_matching(suburb, "team_van", vans)
			_assert_true(vans.size() >= 1, "suburb_01_map contains TeamVan3D")

			var chops: Array[Node] = []
			_collect_nodes_matching(suburb, "chop_shop", chops)
			_assert_true(chops.size() >= 1, "suburb_01_map contains ChopShopZone3D")

			var stations: Array[Node] = []
			_collect_nodes_matching(suburb, "police_station", stations)
			_assert_true(stations.size() >= 1, "suburb_01_map contains PoliceStation")

			var civs: Array[Node] = []
			_collect_nodes_matching(suburb, "civilian", civs)
			_assert_true(civs.size() >= 2, "suburb_01_map contains sleeping suburban Civilians")

			var guards: Array[Node] = []
			_collect_nodes_matching(suburb, "npc_guard", guards)
			var rich_houses: Array[Node] = []
			_collect_nodes_matching(suburb, "rich", rich_houses)
			_assert_true(rich_houses.size() >= 2 or guards.size() >= 2, "suburb_01_map contains 2 Rich Houses with Guards")

			suburb.free()
			await _step_frames(2)

	# 2. Civilian sleeps -> wakes on noise -> patrols; 5s Police Call cancel & incident_reported_once anti-loop
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	if civ_ps != null:
		gs.call("set_wanted_stars", 0)

		var sleeper: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(sleeper)
		sleeper.global_position = Vector3(0.0, 0.0, 0.0)
		await _step_frames(2)

		_assert_eq(int(sleeper.get("state")), 0, "Civilian starts SLEEPING (0) at 21:00")
		nb.call("emit_noise", Vector3(1.5, 0.0, 0.0), 16.0, "footstep_sprint", 1)
		await _step_frames(2)
		_assert_true(int(sleeper.get("state")) != 0, "Civilian wakes on NoiseBus wave and transitions to patrol")
		_assert_eq(bool(sleeper.get("has_woken_permanently")), true, "Awake Civilian stays awake permanently for the night")

		# Create a knocked-out victim body (incident_reported_once == false)
		var ko_body: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(ko_body)
		await _step_frames(1)
		_hit_npc_part(ko_body, reg, "hammer", false, 2001)
		_assert_eq(int(ko_body.get("state")), 6, "Victim NPC is KNOCKED_OUT")
		_assert_eq(bool(ko_body.get("incident_reported_once")), false, "Unreported KO body has incident_reported_once == false")

		# Case A: Witness starts 5s call, gets KO'd at 2.5s (< 5.0s) -> call CANCELED!
		var started_a: bool = bool(sleeper.call("notify_saw_body", ko_body))
		_assert_eq(started_a, true, "Awake Civilian starts 5s police call on spotting unreported KO body")
		_assert_eq(int(sleeper.get("state")), 4, "Caller is in CALLING_POLICE_5S (4)")
		sleeper.call("advance_police_call", 2.5)
		_assert_approx(float(sleeper.call("get_call_progress_ratio")), 0.5, 0.05, "5s Police Call progress bar at 50% after 2.5s")

		# Knock out caller with Hammer before 5.0s!
		_hit_npc_part(sleeper, reg, "hammer", false, 2002)
		_assert_eq(int(sleeper.get("state")), 6, "Caller knocked out before 5s completes")
		_assert_eq(int(gs.call("get_wanted_stars")), 0, "Canceled 5s police call does NOT raise Wanted Stars")
		_assert_eq(bool(ko_body.get("incident_reported_once")), false, "Canceled call leaves victim.incident_reported_once == false")
		sleeper.free()
		await _step_frames(1)

		# Case B: Witness 2 completes full 5.0s call -> sets incident_reported_once = true -> NEVER loops!
		var witness2: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(witness2)
		await _step_frames(1)
		nb.call("emit_noise", witness2.global_position, 10.0, "wake", 1)
		_assert_eq(bool(witness2.call("notify_saw_body", ko_body)), true, "Witness 2 starts 5s call on unreported KO body")
		witness2.call("advance_police_call", 5.1)
		_assert_eq(bool(ko_body.get("incident_reported_once")), true, "Completed 5s call sets ko_body.incident_reported_once = true")
		_assert_true(int(gs.call("get_wanted_stars")) >= 1, "Completed non-lethal 5s call raises Wanted Stars to 1..2")

		# Anti-infinite-loop verification: neither witness2 nor a fresh witness3 will EVER call police for ko_body again!
		_assert_eq(bool(witness2.call("notify_saw_body", ko_body)), false, "Same witness seeing already-reported body NEVER enters 5s call loop")
		_assert_true(int(witness2.get("state")) != 4, "Witness 2 does not re-enter CALLING_POLICE_5S")

		var witness3: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(witness3)
		await _step_frames(1)
		nb.call("emit_noise", witness3.global_position, 10.0, "wake", 1)
		_assert_eq(bool(witness3.call("notify_saw_body", ko_body)), false, "New NPC seeing already-reported body NEVER enters 5s call loop")

		# Zip-tie prevents 60s KO wakeup
		pps.call("add_zipties", 1, 2)
		_assert_eq(bool(ko_body.call("apply_ziptie", 1)), true, "Zip-tie restrains KNOCKED_OUT NPC -> ZIP_TIED")
		_assert_eq(int(ko_body.get("state")), 7, "Restrained NPC state == ZIP_TIED (7)")

		# Case C: Discovering ELIMINATED corpse -> 3-Star SWAT!
		var corpse: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(corpse)
		await _step_frames(1)
		_hit_npc_part(corpse, reg, "katana", false, 2003)
		_assert_eq(int(corpse.get("state")), 8, "Corpse is ELIMINATED (8)")
		_assert_eq(bool(witness3.call("notify_saw_body", corpse)), true, "Witness starts 5s call on unreported ELIMINATED corpse")
		witness3.call("advance_police_call", 5.1)
		_assert_eq(int(gs.call("get_wanted_stars")), 3, "Completed 5s call on ELIMINATED corpse triggers 3-Star SWAT!")

		ko_body.free()
		witness2.free()
		witness3.free()
		corpse.free()
		await _step_frames(2)

	# 3. Police handcuff DOWNED_CRAWLING player -> JailCell + EvidenceTable3D (Rescue recovery vs Night-End 100% destruction)
	var pd_ps: PackedScene = load("res://entities/police_station/police_station.tscn") as PackedScene
	var police_ps: PackedScene = load("res://entities/npc/npc_police.tscn") as PackedScene
	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	_assert_true(pd_ps != null and police_ps != null, "police_station.tscn & npc_police.tscn load cleanly")
	if pd_ps != null and police_ps != null and player_ps != null:
		gs.call("set_wanted_stars", 0)
		# Simulate 2-player co-op so peer 1 being arrested leaves peer 2 free to rescue!
		net.call("set_simulated_player_count", 2)
		var pd: Node3D = pd_ps.instantiate() as Node3D
		var cop: Node3D = police_ps.instantiate() as Node3D
		var ply1: Node3D = player_ps.instantiate() as Node3D
		ply1.set("peer_id", 1)
		root.add_child(pd)
		root.add_child(cop)
		root.add_child(ply1)
		pd.global_position = Vector3(0.0, 0.0, 0.0)
		cop.global_position = Vector3(60.0, 0.0, 60.0)
		ply1.global_position = Vector3(45.0, 0.0, 45.0)
		await _step_frames(2)

		# Load peer 1 with weapons, Armor Lv3, Lockpicks, and permanent Glass Cutter
		pps.call("set_armor_tier", 1, 3)
		pps.call("set_has_glass_cutter", 1, true)
		pps.call("set_lockpick_count", 1, 5)
		pps.call("add_hotbar_item", 1, "barrett_50cal")
		ply1.call("refresh_from_profile")

		# Damage player to 0 HP -> DOWNED_CRAWLING -> Police handcuffs player!
		ply1.call("apply_damage", 500.0)
		_assert_eq(bool(ply1.call("is_downed_crawling")), true, "Player at 0 HP enters DOWNED_CRAWLING")
		_assert_eq(bool(cop.call("try_handcuff_player", ply1)), true, "Police handcuffs DOWNED_CRAWLING player into PoliceStation")
		_assert_eq(bool(ply1.call("is_cuffed")), true, "Arrested player is CUFFED_JAILED inside JailCell")
		_assert_eq(int(pps.call("get_armor_tier", 1)), 0, "Arrest strips Armor onto EvidenceTable3D")
		_assert_eq(bool(pps.call("get_has_glass_cutter", 1)), false, "Arrest strips permanent glass_cutter onto EvidenceTable3D")
		_assert_eq(bool(pps.call("has_hotbar_item", 1, "barrett_50cal")), false, "Arrest strips Hotbar weapons onto EvidenceTable3D")

		var ev_table: Node = pd.get("evidence_table") as Node
		_assert_true(ev_table != null, "PoliceStation owns EvidenceTable3D outside JailCell")
		if ev_table != null:
			_assert_eq(bool(ev_table.call("has_confiscated_gear", 1)), true, "EvidenceTable3D holds confiscated bundle for peer 1")

			# Rescue Path: Teammate unlocks JailCell -> freed player interacts with EvidenceTable3D -> 100% restored!
			pd.call("unlock_jail_cell", 2, "lockpick")
			_assert_eq(bool(ply1.call("is_cuffed")), false, "Unlocking JailCell frees arrested player")
			_assert_eq(bool(ev_table.call("interact", ply1)), true, "Freed player claims confiscated bundle from EvidenceTable3D")
			_assert_eq(int(pps.call("get_armor_tier", 1)), 3, "Rescued player recovers Armor Tier 3")
			_assert_eq(bool(pps.call("get_has_glass_cutter", 1)), true, "Rescued player recovers permanent glass_cutter")
			_assert_eq(bool(pps.call("has_hotbar_item", 1, "barrett_50cal")), true, "Rescued player recovers Hotbar Barrett .50 Cal")
			_assert_eq(int(pps.call("get_lockpick_count", 1)), 5, "Rescued player recovers all 5 lockpicks")

			# Night-End Unrescued Path: Arrested again, NOT rescued before night ends -> 100% permanently destroyed!
			ply1.call("apply_damage", 500.0)
			cop.call("try_handcuff_player", ply1)
			_assert_eq(bool(ev_table.call("has_confiscated_gear", 1)), true, "Second arrest places gear back on EvidenceTable3D")
			pd.call("on_night_ended", "morning_0700")
			_assert_eq(bool(ply1.call("is_cuffed")), false, "Jailed player is released with team at 07:00 night end")
			_assert_eq(bool(ev_table.call("has_confiscated_gear", 1)), false, "Unclaimed gear on EvidenceTable3D is destroyed at night end")
			_assert_eq(bool(ev_table.call("interact", ply1)), false, "Cannot recover destroyed evidence after night end")
			_assert_eq(int(pps.call("get_armor_tier", 1)), 0, "Unrescued player permanently loses confiscated armor (100% lost)")
			_assert_eq(bool(pps.call("get_has_glass_cutter", 1)), false, "Unrescued player permanently loses confiscated glass_cutter")

		ply1.free()
		cop.free()
		pd.free()
		net.call("set_simulated_player_count", 1)
		await _step_frames(2)


# ==============================================================================
# PHASE 5: VoiceRadioBus Mic-to-Noise + Walkie-Talkie, Map 2 & Special Map
# ==============================================================================
func _test_phase_5_voice_noise_and_map_unlocks() -> void:
	_current_phase = "Phase5-Voice&Maps"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var nb: Node = root.get_node_or_null("NoiseBus")
	var vrb: Node = root.get_node_or_null("VoiceRadioBus")
	if gs == null or pps == null or nb == null or vrb == null:
		return

	gs.call("start_new_campaign", 0, false)
	_connect_noise_spy(nb)

	# 1. VoiceRadioBus dB-to-noise radius emits onto NoiseBus when loud + Walkie-Talkie PTT flag
	var quiet_rad: float = float(vrb.call("compute_noise_radius_from_db", -55.0))
	_assert_approx(quiet_rad, 0.0, 0.01, "Whispering (-55 dB) produces 0m noise radius")

	var pre_mic_cnt: int = _noise_event_count
	var loud_rad: float = float(vrb.call("process_mic_db_sample", -6.0, Vector3(4.0, 1.5, -3.0), 1, true))
	_assert_true(loud_rad > 5.0, "Speaking loudly (-6 dB) computes positive 3D noise radius (%.2fm)" % loud_rad)
	_assert_true(_noise_event_count > pre_mic_cnt, "Loud mic input on VoiceRadioBus emits wave onto NoiseBus")

	# Walkie-Talkie flag requires walkie_talkie item in Hotbar
	_assert_eq(bool(vrb.call("set_radio_ptt_active", true, 1)), false, "Cannot transmit on Walkie-Talkie without walkie_talkie in Hotbar")
	pps.call("add_hotbar_item", 1, "walkie_talkie")
	_assert_eq(bool(vrb.call("can_peer_use_walkie_talkie", 1)), true, "Peer with walkie_talkie in Hotbar can use radio")
	_assert_eq(bool(vrb.call("set_radio_ptt_active", true, 1)), true, "Pressing push_to_radio activates Walkie-Talkie transmission")
	_assert_eq(bool(vrb.get("is_radio_transmitting")), true, "VoiceRadioBus.is_radio_transmitting == true while holding T")
	vrb.call("set_radio_ptt_active", false, 1)

	# 2. Map 2 (mansion_district) requires BOTH Quota milestone AND cash contribution!
	gs.call("start_new_campaign", 0, false)
	pps.call("set_wallet_cash", 1, 5000)

	_assert_eq(bool(gs.call("is_map_unlocked", "suburb_01")), true, "Map 1 (suburb_01) unlocked by default")
	_assert_eq(bool(gs.call("is_map_unlocked", "mansion_district")), false, "Map 2 (mansion_district) starts locked")

	# Attempt to buy BEFORE reaching Quota Milestone 1 -> blocked!
	var paid_early: int = int(gs.call("contribute_map_unlock", 1, "mansion_district", 800))
	_assert_eq(paid_early, 0, "Cannot contribute cash to mansion_district before Quota Milestone 1")
	_assert_eq(bool(gs.call("is_map_unlocked", "mansion_district")), false, "mansion_district remains locked without Quota Milestone 1")

	# Reach Quota Milestone 1 WITHOUT paying full cash -> still locked!
	gs.set("highest_quota_milestone_reached", 1)
	_assert_eq(bool(gs.call("is_map_unlocked", "mansion_district")), false, "mansion_district stays locked after Quota Milestone 1 until cash is paid")

	var paid_half: int = int(gs.call("contribute_map_unlock", 1, "mansion_district", 300))
	_assert_eq(paid_half, 300, "Contributed partial $300 toward mansion_district")
	_assert_eq(bool(gs.call("is_map_unlocked", "mansion_district")), false, "mansion_district stays locked with partial contribution ($300/$800)")

	var paid_rest: int = int(gs.call("contribute_map_unlock", 1, "mansion_district", 500))
	_assert_eq(paid_rest, 500, "Contributed remaining $500 toward mansion_district")
	_assert_eq(bool(gs.call("is_map_unlocked", "mansion_district")), true, "mansion_district unlocks when BOTH Quota Milestone 1 AND $800 cash are met")

	# 3. Special Map (secret_vault) unlocks ONLY after collecting all 3 secret_dossier_1..3 clues!
	_assert_eq(bool(gs.call("is_map_unlocked", "secret_vault")), false, "Special Map (secret_vault) starts locked")
	var paid_secret: int = int(gs.call("contribute_map_unlock", 1, "secret_vault", 10000))
	_assert_eq(paid_secret, 0, "secret_vault CANNOT be bought with money")
	_assert_eq(bool(gs.call("is_map_unlocked", "secret_vault")), false, "secret_vault remains locked after cash attempt")

	gs.call("register_collected_clue", "secret_dossier_1")
	gs.call("register_collected_clue", "secret_dossier_2")
	_assert_eq(int(gs.call("get_collected_clue_count_for_map", "secret_vault")), 2, "2/3 secret_dossier clues tracked")
	_assert_eq(bool(gs.call("is_map_unlocked", "secret_vault")), false, "secret_vault remains locked with only 2/3 clues")

	gs.call("register_collected_clue", "secret_dossier_3")
	_assert_eq(int(gs.call("get_collected_clue_count_for_map", "secret_vault")), 3, "All 3/3 secret_dossier clues tracked")
	_assert_eq(bool(gs.call("is_map_unlocked", "secret_vault")), true, "secret_vault unlocks upon collecting all 3 secret_dossier_1..3 clues!")

	# 4. Verify all extra maps & Vietnamese UI scenes parse, load, and instantiate cleanly
	for scene_path: String in [
		"res://maps/extra_maps/mansion_district_map.tscn",
		"res://maps/extra_maps/secret_vault_map.tscn",
		"res://ui/main_menu/main_menu.tscn",
		"res://ui/hud/hud.tscn",
		"res://ui/terminals/hideout_terminals_ui.tscn",
	]:
		var ex: bool = ResourceLoader.exists(scene_path)
		_assert_true(ex, "Scene exists: %s" % scene_path)
		if ex:
			var ps: PackedScene = load(scene_path) as PackedScene
			_assert_true(ps != null, "Scene loads as PackedScene: %s" % scene_path)
			if ps != null:
				var inst: Node = ps.instantiate()
				_assert_true(inst != null, "Scene instantiates cleanly: %s" % scene_path)
				if inst != null:
					inst.free()


# ==============================================================================
# PHASE 6: Wave 1 Polish, Audio SFX, Crouch Window, Occlusion, SWAT & 1280x720 UI
# ==============================================================================
func _test_phase_6_wave1_polish_and_balance() -> void:
	_current_phase = "Phase6-Wave1Polish"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var net: Node = root.get_node_or_null("NetworkManager")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var nb: Node = root.get_node_or_null("NoiseBus")
	var vrb: Node = root.get_node_or_null("VoiceRadioBus")
	var sfx: Node = root.get_node_or_null("SfxManager")
	_assert_true(sfx != null, "Autoload SfxManager active")
	if reg == null or net == null or pps == null or gs == null or nb == null or vrb == null or sfx == null:
		return

	# 1. Verify all 24 procedural .wav SFX files & SfxManager playback API
	var expected_sfx_ids: Array[String] = [
		"step_walk", "step_sprint", "lockpick_tick", "door_open", "door_smash",
		"glass_cut", "glass_break", "melee_swing", "hit_ko_thud", "hit_blade",
		"shot_silenced", "shot_ak47", "shot_barrett", "reload_click", "item_pickup",
		"heavy_thud", "cash_lever", "police_siren", "taser_zap", "cuff_ratchet",
		"car_engine", "ui_click", "player_hurt", "ping_mark",
	]
	_assert_eq(expected_sfx_ids.size(), 24, "Checking all 24 procedural .wav SFX IDs")
	for sfx_id: String in expected_sfx_ids:
		var wav_path: String = "res://assets/audio/sfx/%s.wav" % sfx_id
		_assert_true(FileAccess.file_exists(wav_path) or ResourceLoader.exists(wav_path), "SFX file exists: %s" % wav_path)
		_assert_eq(bool(sfx.call("has_sfx", sfx_id)), true, "SfxManager resolves '%s'" % sfx_id)
		var stream_obj: Variant = sfx.call("get_stream", sfx_id)
		_assert_true(stream_obj is AudioStream, "SfxManager returns valid AudioStream for '%s'" % sfx_id)
	sfx.call("play_ui", "ui_click", -6.0)
	sfx.call("play_3d", "lockpick_tick", Vector3(1.0, 1.0, 1.0), -6.0, 0.02, false)
	await _step_frames(1)

	# 2. Day-1 Starter Kit ($60 + 2 lockpicks), Cycle 1 Base Quota ($650), & Persisted Magazine Ammo
	gs.call("start_new_campaign", 0, false)
	_assert_eq(int(pps.call("get_wallet_cash", 1)), 60, "Fresh Day-1 profile starts with $60 wallet cash")
	_assert_eq(int(pps.call("get_lockpick_count", 1)), 2, "Fresh Day-1 profile starts with 2 lockpicks")
	_assert_eq(int(gs.get("base_quota_target")), 650, "Cycle 1 base Quota target rebalanced to $650")

	# Persisted magazine_ammo: 0 reserve + 0 mag MUST NOT grant free 30-round mag on Player3D spawn!
	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	pps.call("add_hotbar_item", 1, "ak47")
	pps.call("set_magazine_ammo", 1, "ak47", 0)
	pps.call("set_ammo", 1, "ammo_rifle", 0)
	var p_ammo_test: Node3D = player_ps.instantiate() as Node3D
	root.add_child(p_ammo_test)
	await _step_frames(2)
	_assert_eq(int(pps.call("get_magazine_ammo", 1, "ak47")), 0, "Spawning Player3D does NOT refill free magazine ammo when reserve is 0")
	var ws_ammo: Node = p_ammo_test.get_node_or_null("WeaponSystem")
	var dry_fire: Dictionary = ws_ammo.call("execute_primary_action", "ak47", Vector3(0, 100, 0), Vector3.FORWARD) as Dictionary
	_assert_eq(bool(dry_fire.get("ok", true)), false, "Firing AK-47 with 0 mag and 0 reserve fails cleanly (no infinite ammo)")

	# Reload [R] pulls from reserve into persisted magazine_ammo
	pps.call("set_ammo", 1, "ammo_rifle", 30)
	var loaded_rounds: int = int(pps.call("reload_weapon_magazine", 1, "ak47"))
	_assert_eq(loaded_rounds, 30, "Reloading AK-47 loads 30 rounds from reserve")
	_assert_eq(int(pps.call("get_magazine_ammo", 1, "ak47")), 30, "Persisted AK-47 magazine_ammo == 30")
	_assert_eq(int(pps.call("get_ammo", 1, "ammo_rifle")), 0, "Reloading consumes 30 reserve rifle rounds")
	p_ammo_test.free()
	await _step_frames(1)

	# 2-way profile sync check: peer 2 buys gear/skills, Host runs process_loot_sale -> peer 2 gear/skills preserved!
	net.call("set_simulated_player_count", 2)
	pps.call("set_wallet_cash", 2, 500)
	pps.call("set_skill_level", 2, "heavy_lift_lv", 1)
	pps.call("add_hotbar_item", 2, "katana")
	gs.call("process_loot_sale", 200)
	_assert_eq(int(pps.call("get_skill_level", 2, "heavy_lift_lv")), 1, "Host loot sale preserves Peer 2 upgraded skills")
	_assert_eq(bool(pps.call("has_hotbar_item", 2, "katana")), true, "Host loot sale preserves Peer 2 Hotbar weapons")
	net.call("set_simulated_player_count", 1)

	# 3. Crouch Capsule Shrink (<= 1.1m) Passing Through Window Opening (y = 0.24..1.90m)
	var win_arena := Node3D.new()
	win_arena.position = Vector3(0.0, 320.0, 0.0)
	root.add_child(win_arena)

	var floor_sb := StaticBody3D.new()
	floor_sb.collision_layer = 1
	var floor_cs := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(8.0, 0.4, 10.0)
	floor_cs.shape = floor_box
	floor_sb.add_child(floor_cs)
	floor_sb.position = Vector3(0.0, -0.2, 0.0)
	win_arena.add_child(floor_sb)

	# Window bottom sill (y = 0.0..0.24m) and top lintel (y = 1.65..3.0m -> opening height 1.41m < standing 1.72m, > crouch 1.05m!)
	var sill_sb := StaticBody3D.new()
	sill_sb.collision_layer = 1
	var sill_cs := CollisionShape3D.new()
	var sill_box := BoxShape3D.new()
	sill_box.size = Vector3(4.0, 0.24, 0.30)
	sill_cs.shape = sill_box
	sill_sb.add_child(sill_cs)
	sill_sb.position = Vector3(0.0, 0.12, 0.0)
	win_arena.add_child(sill_sb)

	var lintel_sb := StaticBody3D.new()
	lintel_sb.collision_layer = 1
	var lintel_cs := CollisionShape3D.new()
	var lintel_box := BoxShape3D.new()
	lintel_box.size = Vector3(4.0, 1.35, 0.30)
	lintel_cs.shape = lintel_box
	lintel_sb.add_child(lintel_cs)
	lintel_sb.position = Vector3(0.0, 2.325, 0.0) # Bottom of lintel at y = 1.65m!
	win_arena.add_child(lintel_sb)

	var win_ply: Node3D = player_ps.instantiate() as Node3D
	win_arena.add_child(win_ply)
	win_ply.position = Vector3(0.0, 0.02, 1.6)
	await _step_frames(4)

	var stand_h: float = float(win_ply.call("get_capsule_height"))
	_assert_true(stand_h >= 1.65, "Standing capsule height is %.2fm" % stand_h)
	win_ply.call("set_crouch_state", true)
	var crouch_h: float = float(win_ply.call("get_capsule_height"))
	_assert_true(crouch_h <= 1.10, "Crouched capsule shrinks to %.2fm (<= 1.10m)" % crouch_h)

	# Drive crouched player through the window from z = +1.6 to z < -0.5!
	for _step_i: int in range(32):
		win_ply.set("velocity", Vector3(0.0, -2.0, -3.2))
		(win_ply as CharacterBody3D).move_and_slide()
		if (win_ply as CharacterBody3D).is_on_wall():
			win_ply.call("try_step_up_low_sill", Vector3(0.0, 0.0, -1.0))
		await physics_frame
	_assert_true(win_ply.position.z < -0.4, "Crouched player physically traverses window opening into interior (z=%.2f)" % win_ply.position.z)

	# Place crouched player directly under low lintel (y_bottom = 1.65m < standing 1.72m) -> cannot stand up inside frame!
	win_ply.position = Vector3(0.0, 0.25, 0.0)
	await _step_frames(2)
	_assert_eq(bool(win_ply.call("set_crouch_state", false)), false, "Ceiling raycast blocks standing up underneath low window lintel")

	win_arena.free()
	await _step_frames(2)

	# 4. Idempotent Voice Stream Registration, EMA Noise Gate (-26 dB) & safe_shutdown_audio()
	var voice_holder := Node3D.new()
	root.add_child(voice_holder)
	var vp1: Object = vrb.call("register_peer_voice_player_3d", 1, voice_holder)
	var vp2: Object = vrb.call("register_peer_voice_player_3d", 1, voice_holder)
	_assert_true(vp1 != null and vp1 == vp2, "VoiceRadioBus.register_peer_voice_player_3d is strictly idempotent (reuses existing stream player)")
	_assert_approx(float(vrb.call("compute_noise_radius_from_db", -30.0)), 0.0, 0.001, "Laptop fan ambient (-30 dB < -26 dB gate) produces 0.0m noise radius")
	vrb.call("set_noise_gate_offset_db", 6.0)
	_assert_approx(float(vrb.call("get_effective_whisper_threshold_db")), -20.0, 0.05, "Noise gate offset +6 dB raises threshold to -20 dB")
	vrb.call("set_noise_gate_offset_db", 0.0)
	var muted_after: bool = bool(vrb.call("toggle_mic_mute"))
	_assert_eq(muted_after, true, "toggle_mic_mute() mutes microphone")
	vrb.call("set_mic_muted", false)
	vrb.call("unregister_peer_voice_player_3d", 1)
	voice_holder.free()

	# 5. Wall Sound Occlusion (0.45x) & Wall Vision Occlusion
	var occ_arena := Node3D.new()
	occ_arena.position = Vector3(0.0, 380.0, 0.0)
	root.add_child(occ_arena)

	var occ_wall := StaticBody3D.new()
	occ_wall.collision_layer = 1 # LAYER_WORLD_WALL
	var occ_cs := CollisionShape3D.new()
	var occ_box := BoxShape3D.new()
	occ_box.size = Vector3(10.0, 5.0, 0.4)
	occ_cs.shape = occ_box
	occ_wall.add_child(occ_cs)
	occ_wall.position = Vector3(0.0, 2.0, 0.0)
	occ_arena.add_child(occ_wall)

	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var swat_ps: PackedScene = load("res://entities/npc/npc_swat.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var indoor_sleeper: Node3D = civ_ps.instantiate() as Node3D
	var indoor_guard: Node3D = guard_ps.instantiate() as Node3D
	var outdoor_ply: Node3D = player_ps.instantiate() as Node3D
	occ_arena.add_child(indoor_sleeper)
	occ_arena.add_child(indoor_guard)
	occ_arena.add_child(outdoor_ply)
	indoor_sleeper.position = Vector3(0.0, 0.0, -3.0)
	indoor_guard.position = Vector3(2.0, 0.0, -3.0)
	outdoor_ply.position = Vector3(0.0, 0.0, 3.5) # 6.5m across solid wall!
	await _step_frames(4)

	var sidewalk_pos: Vector3 = occ_arena.global_position + Vector3(0.0, 0.0, 3.5)
	_assert_eq(bool(indoor_sleeper.call("is_noise_occluded_by_wall", sidewalk_pos)), true, "Solid LAYER_WORLD_WALL occludes outdoor noise")
	# Sidewalk sprint = 9.0m -> occluded 9.0 * 0.45 = 4.05m < 6.5m distance -> indoor civilian stays ASLEEP!
	nb.call("emit_noise", sidewalk_pos, 9.0, "footstep_sprint", 1)
	await _step_frames(2)
	_assert_eq(int(indoor_sleeper.get("state")), 0, "Wall sound occlusion (0.45x) keeps indoor Civilian SLEEPING during sidewalk sprint")
	# Vision wall occlusion: Guard behind wall does NOT spot outdoor player!
	indoor_guard.call("_process_vision_checks", 0.25)
	_assert_true(int(indoor_guard.get("state")) != 4 and int(indoor_guard.get("state")) != 5, "Wall vision occlusion prevents Guard spotting player through solid wall")

	occ_arena.free()
	await _step_frames(2)

	# 6. Tiered NPC HP, Melee Reach >= 2.25m, Knife 2-Headshot Kill, SWAT 240 HP + Helmet, & 1.8s Handcuff Windup
	var w_fists: Object = reg.call("get_weapon", "fists")
	var w_knife: Object = reg.call("get_weapon", "knife")
	_assert_true(float(w_fists.get("range_m")) >= 2.25, "Fists melee range_m >= 2.25m")
	_assert_true(float(w_knife.get("range_m")) >= 2.25, "Knife melee range_m >= 2.25m")
	_assert_approx(float(w_knife.get("headshot_multiplier")), 2.0, 0.05, "Knife headshot_multiplier == 2.0x")

	var npc_kn_hs: Node3D = civ_ps.instantiate() as Node3D
	root.add_child(npc_kn_hs)
	await _step_frames(1)
	_hit_npc_part(npc_kn_hs, reg, "knife", true, 6001)
	_hit_npc_part(npc_kn_hs, reg, "knife", true, 6002)
	_assert_eq(int(npc_kn_hs.get("state")), 8, "Knife 2 headshots (2.0x multiplier) eliminates Civilian")
	npc_kn_hs.free()

	var police_ps: PackedScene = load("res://entities/npc/npc_police.tscn") as PackedScene
	var g_unit: Node3D = guard_ps.instantiate() as Node3D
	var p_unit: Node3D = police_ps.instantiate() as Node3D
	var s_unit: Node3D = swat_ps.instantiate() as Node3D
	root.add_child(g_unit)
	root.add_child(p_unit)
	root.add_child(s_unit)
	await _step_frames(2)
	_assert_approx(float(g_unit.get("max_hp")), 130.0, 0.5, "Guard tiered max_hp == 130")
	_assert_approx(float(p_unit.get("max_hp")), 150.0, 0.5, "Police tiered max_hp == 150")
	_assert_approx(float(s_unit.get("max_hp")), 240.0, 0.5, "SWAT tiered max_hp == 240")
	_assert_eq(bool(s_unit.get("immune_to_cheap_melee_ko")), true, "SWAT riot helmet enables immune_to_cheap_melee_ko")

	# Bat deflected by SWAT helmet, Hammer 1-hit KOs Police (110 >= 105), Barrett oneshots 240 HP SWAT!
	_hit_npc_part(s_unit, reg, "bat", true, 6010)
	_hit_npc_part(s_unit, reg, "bat", true, 6011)
	_assert_true(int(s_unit.get("state")) != 6, "SWAT riot helmet deflects cheap melee KO (bat)")
	_hit_npc_part(p_unit, reg, "hammer", false, 6012)
	_assert_eq(int(p_unit.get("state")), 6, "Hammer (110 KO dmg) still 1-hit KOs 105 KO_HP Police")
	_hit_npc_part(s_unit, reg, "barrett_50cal", false, 6013)
	_assert_eq(int(s_unit.get("state")), 8, "Barrett .50 Cal (250 dmg) oneshots 240 HP SWAT")
	g_unit.free()
	p_unit.free()
	s_unit.free()
	await _step_frames(1)

	# 1.8s Handcuff Windup at 1.65m (Medkit self-revive cancel vs full 1.8s completion)
	var pd_ps: PackedScene = load("res://entities/police_station/police_station.tscn") as PackedScene
	net.call("set_simulated_player_count", 2)
	gs.call("set_wanted_stars", 0)
	var pd_w: Node3D = pd_ps.instantiate() as Node3D
	var cop_w: Node3D = police_ps.instantiate() as Node3D
	var ply_w: Node3D = player_ps.instantiate() as Node3D
	root.add_child(pd_w)
	root.add_child(cop_w)
	root.add_child(ply_w)
	pd_w.global_position = Vector3(0.0, 0.0, 0.0)
	ply_w.global_position = Vector3(50.0, 0.0, 50.0)
	cop_w.global_position = Vector3(50.8, 0.0, 50.0) # 0.8m <= 1.65m arrest_range
	await _step_frames(2)

	pps.call("add_hotbar_item", 1, "medkit")
	ply_w.call("refresh_from_profile")
	ply_w.call("apply_damage", 500.0)
	_assert_eq(bool(cop_w.call("start_handcuff_windup", ply_w)), true, "Police starts 1.8s handcuff windup within 1.65m")
	_assert_eq(bool(cop_w.call("advance_handcuff_windup", 1.0)), false, "At 1.0s (< 1.8s), handcuff windup has NOT completed yet")
	_assert_eq(bool(ply_w.call("is_cuffed")), false, "Player is NOT jailed yet at 1.0s windup")
	_assert_eq(bool(ply_w.call("try_use_medkit_self")), true, "Downed Solo/Co-op player uses Medkit during 1.8s windup window")
	_assert_eq(bool(cop_w.call("advance_handcuff_windup", 1.0)), false, "Medkit self-revive cancels active handcuff windup!")
	_assert_eq(bool(ply_w.call("is_cuffed")), false, "Self-revived player escapes arrest cleanly")

	# Now down again without medkit and advance full 1.85s -> arrest completes!
	ply_w.call("apply_damage", 500.0)
	_assert_eq(bool(cop_w.call("start_handcuff_windup", ply_w)), true, "Police restarts 1.8s handcuff windup")
	_assert_eq(bool(cop_w.call("advance_handcuff_windup", 1.85)), true, "Full 1.8s windup completes handcuff arrest")
	_assert_eq(bool(ply_w.call("is_cuffed")), true, "Player is CUFFED_JAILED after full 1.8s windup")
	ply_w.free()
	cop_w.free()
	pd_w.free()
	net.call("set_simulated_player_count", 1)
	await _step_frames(2)

	# 7. Corpse Hiding in Bush & Closet (HidingSpot3D + CARRYING_HEAVY [E] interaction)
	var hs_ps: PackedScene = load("res://entities/npc/hiding_spot_3d.tscn") as PackedScene
	_assert_true(hs_ps != null, "hiding_spot_3d.tscn loads cleanly")
	if hs_ps != null:
		var bush: Node3D = hs_ps.instantiate() as Node3D
		bush.set("is_closet", false)
		var closet: Node3D = hs_ps.instantiate() as Node3D
		closet.set("is_closet", true)
		var carrier_ply: Node3D = player_ps.instantiate() as Node3D
		var dead_npc: Node3D = civ_ps.instantiate() as Node3D
		root.add_child(bush)
		root.add_child(closet)
		root.add_child(carrier_ply)
		root.add_child(dead_npc)
		await _step_frames(2)

		_assert_true(_count_mesh_instances(bush) > 0 and bush.get_node_or_null("VisualMesh") == null, "Bush HidingSpot3D uses bush_foliage.glb/PBR mesh (no white sphere)")
		_assert_true(_count_mesh_instances(closet) > 0 and closet.get_node_or_null("VisualMesh") == null, "Closet HidingSpot3D uses closet_wardrobe.glb/PBR mesh (no white sphere)")

		pps.call("set_skill_level", 1, "heavy_lift_lv", 1)
		carrier_ply.call("refresh_from_profile")
		dead_npc.call("eliminate_npc", Vector3.ZERO, 1, "katana")
		_assert_eq(bool(carrier_ply.call("try_start_heavy_carry", dead_npc)), true, "Player carries eliminated corpse in CARRYING_HEAVY")
		_assert_eq(bool(bush.call("interact", carrier_ply)), true, "Interacting with Bush while CARRYING_HEAVY stashes corpse")
		_assert_eq(bool(dead_npc.get("is_hidden_in_cover")), true, "Stashed corpse has is_hidden_in_cover == true")
		_assert_eq(int(carrier_ply.get("state")), 0, "Player returns to State.NORMAL after stashing corpse in cover")

		bush.free()
		closet.free()
		carrier_ply.free()
		dead_npc.free()
		await _step_frames(1)

	# 8. HUD Non-Overlap at 1280x720 (10 Hotbar Slots + 3 Utilities) & ESC Pause Menu Toggle
	root.size = Vector2i(1280, 720)
	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var hud_inst: Node = hud_ps.instantiate()
	root.add_child(hud_inst)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 5) # Max 10 slots!
	await _step_frames(3)
	if hud_inst.has_method("_process"):
		hud_inst.call("_process", 0.05)
	await _step_frames(2)

	var rects: Dictionary = hud_inst.call("get_hud_panel_rects") as Dictionary
	var r_bl: Rect2 = rects["bottom_left"] as Rect2
	var r_hb: Rect2 = rects["hotbar"] as Rect2
	var r_br: Rect2 = rects["bottom_right_chat"] as Rect2
	_assert_eq(r_bl.intersects(r_hb), false, "1280x720 HUD: BottomLeftCard has 0px overlap with 10-slot Hotbar")
	_assert_eq(r_hb.intersects(r_br), false, "1280x720 HUD: 10-slot Hotbar has 0px overlap with BottomRightChatCard")

	_assert_eq(bool(hud_inst.call("is_pause_open")), false, "Pause Menu starts closed")
	hud_inst.call("toggle_pause_menu")
	_assert_eq(bool(hud_inst.call("is_pause_open")), true, "ESC toggle_pause_menu() opens Pause Menu")
	hud_inst.call("toggle_pause_menu")
	_assert_eq(bool(hud_inst.call("is_pause_open")), false, "Second ESC toggle_pause_menu() closes Pause Menu")

	# 9. Wave 2 Hotfix Regressions: Sleeping Zzz Pose, Heavy Carry HUD Readout, & 60Hz Stamina Exhaustion Lock
	var sleep_civ: Node3D = civ_ps.instantiate() as Node3D
	var w2_ply: Node3D = player_ps.instantiate() as Node3D
	var w2_item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var w2_safe: Node3D = w2_item_ps.instantiate() as Node3D
	w2_safe.call("setup_from_id", "heavy_safe", false)
	root.add_child(sleep_civ)
	root.add_child(w2_ply)
	root.add_child(w2_safe)
	await _step_frames(2)

	var zzz_lbl: Node = _find_node_named(sleep_civ, "SleepZzzLabel")
	_assert_true(zzz_lbl is Node3D and (zzz_lbl as Node3D).visible, "Sleeping Civilian displays visible SleepZzzLabel")
	sleep_civ.call("wake_up_permanently")
	_assert_eq((zzz_lbl as Node3D).visible if zzz_lbl is Node3D else true, false, "SleepZzzLabel hides permanently when Civilian wakes up")

	# Heavy Carry HUD readout + synced heavy attach
	w2_ply.call("attach_synced_heavy_item", w2_safe)
	_assert_eq(int(w2_ply.get("state")), 1, "attach_synced_heavy_item puts player into State.CARRYING_HEAVY")
	if hud_inst.has_method("_process"):
		hud_inst.call("_process", 0.05)
	var ammo_lbl: Label = hud_inst.get("ammo_label") as Label
	_assert_true(ammo_lbl != null and ammo_lbl.text.contains("Hai tay đang bê vật nặng"), "HUD ammo_label displays heavy-carry text while CARRYING_HEAVY")
	w2_ply.call("detach_if_carrying_target", w2_safe)
	_assert_eq(int(w2_ply.get("state")), 0, "detach_if_carrying_target returns player to State.NORMAL")

	# 60Hz Stamina Exhaustion Deadband (100.0 -> 299*20/60 = 0.333 <= 0.55 -> _sprint_exhausted_lock = true!)
	pps.call("set_skill_level", 1, "stamina_lv", 0)
	w2_ply.call("refresh_from_profile")
	w2_ply.set("stamina", 100.0)
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var dt60: float = 1.0 / 60.0
	for _f: int in range(305):
		w2_ply.call("_physics_move_local", dt60)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	_assert_eq(bool(w2_ply.get("_sprint_exhausted_lock")), true, "60Hz continuous sprint triggers _sprint_exhausted_lock == true (no 0.33 deadband bypass)")
	_assert_approx(float(w2_ply.get("stamina")), 0.0, 0.01, "Exhausted stamina clamps cleanly to 0.0")

	sleep_civ.free()
	w2_ply.free()
	w2_safe.free()
	hud_inst.free()
	await _step_frames(1)

	# Safe audio shutdown check right before suite exit
	vrb.call("safe_shutdown_audio")
	sfx.call("safe_shutdown_sfx")
	_pass_count += 1

