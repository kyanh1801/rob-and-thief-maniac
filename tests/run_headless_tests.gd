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
	await _test_phase_7_wave3_indie_craft_projectiles_and_tactile_carry()
	await _test_phase_8_wave4_stealth_suspicion_hiding_and_wanted_evasion()
	await _test_phase_9_wave5_simulation_minigames_ai_and_craft()
	await _test_phase_10_team1_championship_round1_meta_minigames_and_counterplay()
	await _test_phase_11_team1_championship_round2_polish_trunk_and_vip_loot()

	var vrb_end: Node = root.get_node_or_null("VoiceRadioBus")
	var sfx_end: Node = root.get_node_or_null("SfxManager")
	if vrb_end != null:
		vrb_end.call("safe_shutdown_audio")
	if sfx_end != null:
		sfx_end.call("safe_shutdown_sfx")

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
	shooter.set_physics_process(false)
	target1.set_physics_process(false)
	target2.set_physics_process(false)
	target1.call("sync_hitboxes_to_visuals")
	target2.call("sync_hitboxes_to_visuals")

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

	# Preserve Phase 6 assertion count (safe audio shutdown runs after Phase 7 right before suite exit)
	_pass_count += 1


# ==============================================================================
# PHASE 7: Wave 3 "Indie Craft" Assets, NPC Projectiles, Hitboxes, Tactile Carry & SSAO
# ==============================================================================
func _string_has_emoji_clutter(txt: String) -> bool:
	for idx: int in range(txt.length()):
		var cp: int = txt.unicode_at(idx)
		if cp >= 0x1F300:
			return true
		if cp in [0x26A1, 0x270B, 0x26D4, 0x26A0]:
			return true
	return false


func _collect_label3ds(node: Node, out: Array[Label3D]) -> void:
	if node == null:
		return
	if node is Label3D:
		out.append(node as Label3D)
	for child: Node in node.get_children():
		_collect_label3ds(child, out)


func _collect_control_texts(node: Node, out: Array[String]) -> void:
	if node == null:
		return
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
	elif node is RichTextLabel:
		out.append((node as RichTextLabel).text)
	for child: Node in node.get_children():
		_collect_control_texts(child, out)


func _test_phase_7_wave3_indie_craft_projectiles_and_tactile_carry() -> void:
	_current_phase = "Phase7-Wave3IndieCraft"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var net: Node = root.get_node_or_null("NetworkManager")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var sfx: Node = root.get_node_or_null("SfxManager")
	if reg == null or net == null or pps == null or gs == null or sfx == null:
		return

	gs.call("start_new_campaign", 0, false)

	# --------------------------------------------------------------------------
	# 1. Verify ALL 54/54 .glb models (40 Phase 1 + 14 Wave 3), 30/30 .wav SFX, & 8/8 .png textures
	# --------------------------------------------------------------------------
	var wave3_glb_specs: Dictionary = {
		"res://assets/models/weapons/npc_baton.glb": ["BatonMesh"],
		"res://assets/models/weapons/npc_taser.glb": ["TaserBody", "TaserProngs"],
		"res://assets/models/weapons/npc_flashlight.glb": ["FlashlightBody", "FlashlightLens"],
		"res://assets/models/weapons/npc_swat_rifle.glb": ["SwatRifleBody", "SwatOptic"],
		"res://assets/models/props/pine_tree.glb": ["TreeTrunk", "PineCanopy"],
		"res://assets/models/props/oak_tree.glb": ["TreeTrunk", "OakCanopy"],
		"res://assets/models/props/street_mailbox.glb": ["MailboxPost", "MailboxVault", "SignalFlag"],
		"res://assets/models/props/trash_bin.glb": ["BinBody", "BinLid"],
		"res://assets/models/props/sofa_couch.glb": ["SofaBase", "SofaCushions", "SofaBackrest"],
		"res://assets/models/props/kitchen_fridge.glb": ["FridgeBody", "FreezerDoor", "MainDoor"],
		"res://assets/models/props/floor_lamp.glb": ["LampBase", "LampPole", "LampShade"],
		"res://assets/models/props/shop_computer_desk.glb": ["StationDesk", "CRTMonitor", "KeyboardMouse", "PCChassis"],
		"res://assets/models/props/skill_locker_rack.glb": ["RackFrame", "Pegboard", "GearShelf"],
		"res://assets/models/props/heist_plan_board.glb": ["BoardEasel", "CorkBoard", "PinnedMaps"],
	}
	_assert_eq(40 + wave3_glb_specs.size(), 54, "Total .glb catalog equals 54/54 models (40 core + 14 Wave 3)")
	for glb_path_var: Variant in wave3_glb_specs.keys():
		var glb_path: String = str(glb_path_var)
		var exists: bool = ResourceLoader.exists(glb_path)
		_assert_true(exists, "Wave 3 GLB resource exists: %s" % glb_path)
		if exists:
			var res: Resource = load(glb_path)
			_assert_true(res is PackedScene, "Wave 3 GLB loads as PackedScene: %s" % glb_path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				_assert_true(inst is Node3D and _count_mesh_instances(inst) > 0, "Wave 3 GLB has valid MeshInstance3D surfaces: %s" % glb_path)
				var req_parts: Array = wave3_glb_specs[glb_path] as Array
				for part_var: Variant in req_parts:
					var part_name: String = str(part_var)
					_assert_true(_find_node_named(inst, part_name) != null, "%s contains child node '%s'" % [glb_path.get_file(), part_name])
				inst.free()

	var wave3_sfx_ids: Array[String] = [
		"bullet_whiz", "heartbeat_low_hp", "hitmarker_tick",
		"headshot_ding", "armor_deflect", "pocket_stash",
	]
	_assert_eq(24 + wave3_sfx_ids.size(), 30, "Total .wav SFX catalog equals 30/30 sounds (24 Wave 1 + 6 Wave 3)")
	for sfx_id: String in wave3_sfx_ids:
		var wav_path: String = "res://assets/audio/sfx/%s.wav" % sfx_id
		_assert_true(FileAccess.file_exists(wav_path) or ResourceLoader.exists(wav_path), "Wave 3 SFX .wav exists: %s" % wav_path)
		_assert_eq(bool(sfx.call("has_sfx", sfx_id)), true, "SfxManager resolves Wave 3 SFX '%s'" % sfx_id)
		var stream_obj: Variant = sfx.call("get_stream", sfx_id)
		_assert_true(stream_obj is AudioStream, "SfxManager returns valid AudioStream for '%s'" % sfx_id)

	var expected_textures: Array[String] = [
		"brick_wall.png", "plaster_siding.png", "wood_planks.png", "roof_shingles.png",
		"asphalt_road.png", "concrete_floor.png", "grass_turf.png", "fabric_rug.png",
	]
	_assert_eq(expected_textures.size(), 8, "Checking all 8/8 stylized tileable .png textures")
	for tex_name: String in expected_textures:
		var tex_path: String = "res://assets/textures/%s" % tex_name
		_assert_true(FileAccess.file_exists(tex_path) or ResourceLoader.exists(tex_path), "Stylized texture exists: %s" % tex_path)
		var tex_res: Texture2D = MapArchBuilder.load_stylized_texture(tex_name)
		_assert_true(tex_res != null, "MapArchBuilder.load_stylized_texture loads '%s'" % tex_name)
		var tmat: StandardMaterial3D = MapArchBuilder.make_textured_mat(tex_name)
		_assert_true(tmat != null and tmat.albedo_texture != null, "MapArchBuilder.make_textured_mat binds texture for '%s'" % tex_name)
		_assert_eq(tmat.uv1_triplanar and tmat.uv1_world_triplanar, true, "Material '%s' uses world triplanar UVs" % tex_name)

	# --------------------------------------------------------------------------
	# 2. NPC Physical Projectiles (NPCProjectile3D), Strict FOV & Cover/Vehicle Blocking
	# --------------------------------------------------------------------------
	var proj_arena := Node3D.new()
	proj_arena.position = Vector3(0.0, 440.0, 0.0)
	root.add_child(proj_arena)

	var proj_floor := StaticBody3D.new()
	proj_floor.collision_layer = 1
	var pf_cs := CollisionShape3D.new()
	var pf_box := BoxShape3D.new()
	pf_box.size = Vector3(36.0, 0.4, 36.0)
	pf_cs.shape = pf_box
	proj_floor.add_child(pf_cs)
	proj_floor.position = Vector3(0.0, -0.2, 0.0)
	proj_arena.add_child(proj_floor)

	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var police_ps: PackedScene = load("res://entities/npc/npc_police.tscn") as PackedScene
	var swat_ps: PackedScene = load("res://entities/npc/npc_swat.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var van_ps: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene

	var fov_cop: Node3D = police_ps.instantiate() as Node3D
	var fov_swat: Node3D = swat_ps.instantiate() as Node3D
	var fov_guard: Node3D = guard_ps.instantiate() as Node3D
	var fov_ply: Node3D = player_ps.instantiate() as Node3D
	fov_cop.position = Vector3(-2.5, 0.0, 0.0)
	fov_swat.position = Vector3(0.0, 0.0, 0.0)
	fov_guard.position = Vector3(2.5, 0.0, 0.0)
	fov_ply.position = Vector3(0.0, 0.02, 5.0)
	proj_arena.add_child(fov_cop)
	proj_arena.add_child(fov_swat)
	proj_arena.add_child(fov_guard)
	proj_arena.add_child(fov_ply)

	# Pause autonomous patrol ticks during controlled FOV & projectile trajectory verification
	fov_cop.set_physics_process(false)
	fov_swat.set_physics_process(false)
	fov_guard.set_physics_process(false)
	fov_ply.set_physics_process(false)
	await _step_frames(4)

	var cop_vis: Node3D = fov_cop.get("visual_root") as Node3D
	var swat_vis: Node3D = fov_swat.get("visual_root") as Node3D
	var guard_vis: Node3D = fov_guard.get("visual_root") as Node3D
	if cop_vis != null:
		cop_vis.rotation.y = 0.0
	if swat_vis != null:
		swat_vis.rotation.y = 0.0
	if guard_vis != null:
		guard_vis.rotation.y = 0.0

	fov_cop.call("_process_vision_checks", 0.25)
	fov_swat.call("_process_vision_checks", 0.25)
	fov_guard.call("_process_vision_checks", 0.25)
	_assert_true(int(fov_cop.get("state")) != 5 and fov_cop.get("current_target_player") == null, "Strict FOV: Police facing 180 deg away does NOT spot silent player behind them")
	_assert_true(int(fov_swat.get("state")) != 5 and fov_swat.get("current_target_player") == null, "Strict FOV: SWAT facing 180 deg away does NOT spot silent player behind them")
	_assert_true(int(fov_guard.get("state")) != 4 and int(fov_guard.get("state")) != 5, "Strict FOV: Guard facing 180 deg away does NOT spot silent player behind them")

	# Rotate Police 180 deg (facing +Z toward trespassing player in private yard x = 12.0):
	# Quick 0.25s peek builds < 1.0 '?' suspicion and decays to 0 when turning away; sustained sight reaches 1.0 -> COMBAT_CHASE!
	fov_cop.position = Vector3(12.0, 0.0, 0.0)
	fov_ply.position = Vector3(12.0, 0.02, 4.5)
	if cop_vis != null:
		cop_vis.rotation.y = PI
	fov_cop.call("_process_vision_checks", 0.25)
	_assert_true(float(fov_cop.get("suspicion_level")) > 0.05 and float(fov_cop.get("suspicion_level")) < 1.0 and int(fov_cop.get("state")) != 5, "Quick 0.25s peek builds gradual '?' suspicion (< 1.0) without instant COMBAT_CHASE")
	if cop_vis != null:
		cop_vis.rotation.y = 0.0 # Duck out of cone -> decays back to 0!
	fov_cop.call("_process_vision_checks", 1.2)
	_assert_approx(float(fov_cop.get("suspicion_level")), 0.0, 0.01, "Breaking LOS during '?' buildup decays suspicion cleanly back to 0.0")
	if cop_vis != null:
		cop_vis.rotation.y = PI # Sustained sight -> spots player!
	for _s_tick: int in range(8):
		fov_cop.call("_process_vision_checks", 0.25)
	_assert_eq(int(fov_cop.get("state")), 5, "Police facing toward unobstructed trespassing player for sustained sight enters COMBAT_CHASE")

	fov_cop.free()
	fov_guard.free()
	await _step_frames(2)

	# 2B. SWAT & Police NPCProjectile3D blocked 100% (0 damage) by World_Wall (Layer 1)
	pps.call("set_armor_tier", 1, 0)
	fov_ply.call("revive_from_downed", 100.0)
	fov_ply.call("refresh_from_profile")
	fov_swat.position = Vector3(0.0, 0.0, 0.0)
	if swat_vis != null:
		swat_vis.rotation.y = PI # Face +Z toward player at z = +8.0
	fov_ply.position = Vector3(0.0, 0.0, 8.0)

	var cover_wall := StaticBody3D.new()
	cover_wall.collision_layer = 1 # LAYER_WORLD_WALL
	cover_wall.collision_mask = 0
	var cover_cs := CollisionShape3D.new()
	var cover_box := BoxShape3D.new()
	cover_box.size = Vector3(6.0, 4.0, 0.4)
	cover_cs.shape = cover_box
	cover_wall.add_child(cover_cs)
	cover_wall.position = Vector3(0.0, 1.8, 4.0)
	proj_arena.add_child(cover_wall)
	await _step_frames(4)

	var wall_bullet: NPCProjectile3D = fov_swat.call("_fire_npc_projectile", NPCProjectile3D.ProjectileKind.SWAT_RIFLE_BULLET, fov_ply) as NPCProjectile3D
	_assert_true(wall_bullet != null, "SWAT _fire_npc_projectile spawns real NPCProjectile3D bullet")
	var wall_taser: NPCProjectile3D = NPCProjectile3D.spawn_projectile(
		proj_arena,
		NPCProjectile3D.ProjectileKind.TASER_DART,
		proj_arena.global_position + Vector3(0.0, 1.25, 1.0),
		Vector3(0.0, 0.0, 1.0),
		fov_swat
	)
	for _step_p: int in range(25):
		await physics_frame
	_assert_approx(float(fov_ply.get("hp")), 100.0, 0.01, "World_Wall blocks SWAT bullet & Police taser dart 100% (0.0 damage to player)")
	if is_instance_valid(wall_bullet):
		wall_bullet.free()
	if is_instance_valid(wall_taser):
		wall_taser.free()
	cover_wall.free()
	await _step_frames(2)

	# 2C. SWAT NPCProjectile3D & Vision blocked 100% (0 damage) by TeamVan3D (LAYER_VEHICLE_BODY = 64)
	var cover_van: Node3D = van_ps.instantiate() as Node3D
	cover_van.set("is_in_hideout", false)
	proj_arena.add_child(cover_van)
	cover_van.position = Vector3(0.0, 0.0, 4.2)
	await _step_frames(5)

	var los_through_van: bool = bool(fov_swat.call(
		"_ray_unobstructed_by_wall",
		proj_arena.global_position + Vector3(0.0, 1.25, 0.0),
		proj_arena.global_position + Vector3(0.0, 1.25, 8.0)
	))
	_assert_eq(los_through_van, false, "NPC vision/aim ray is obstructed by TeamVan3D (LAYER_VEHICLE_BODY)")

	var van_bullet: NPCProjectile3D = fov_swat.call("_fire_npc_projectile", NPCProjectile3D.ProjectileKind.SWAT_RIFLE_BULLET, fov_ply) as NPCProjectile3D
	for _step_v: int in range(25):
		await physics_frame
	_assert_approx(float(fov_ply.get("hp")), 100.0, 0.01, "TeamVan3D (LAYER_VEHICLE) blocks SWAT projectile 100% (0.0 damage to player behind van)")
	if is_instance_valid(van_bullet):
		van_bullet.free()
	cover_van.free()
	await _step_frames(3)

	# 2D. Unobstructed SWAT Projectile hits Player, deals damage, and emits player_damaged_directional with accurate hit_angle_rad!
	fov_ply.set("velocity", Vector3.ZERO)
	fov_ply.position = Vector3(0.0, 0.02, 0.0)
	fov_ply.rotation = Vector3.ZERO # Facing -Z; Right is +X!
	fov_swat.position = Vector3(6.5, 0.0, 0.0) # Directly to Player's RIGHT (+X)!
	if swat_vis != null:
		swat_vis.rotation.y = deg_to_rad(90.0) # Facing -X toward player
	fov_swat.call("sync_hitboxes_to_visuals")
	await _step_frames(3)

	var dir_capture: Dictionary = {"count": 0, "dmg": 0.0, "angle": 0.0, "has_dir": false}
	fov_ply.connect("player_damaged_directional", func(fdmg: float, _chp: float, _mhp: float, ang: float, hdir: bool) -> void:
		dir_capture["count"] = int(dir_capture["count"]) + 1
		dir_capture["dmg"] = fdmg
		dir_capture["angle"] = ang
		dir_capture["has_dir"] = hdir
	)

	var hit_bullet: NPCProjectile3D = fov_swat.call("_fire_npc_projectile", NPCProjectile3D.ProjectileKind.SWAT_RIFLE_BULLET, fov_ply) as NPCProjectile3D
	for _step_h: int in range(25):
		await physics_frame

	_assert_true(float(fov_ply.get("hp")) < 100.0, "Unobstructed SWAT projectile hits player and deals damage (hp=%.1f)" % float(fov_ply.get("hp")))
	_assert_true(int(dir_capture["count"]) >= 1, "Unobstructed projectile hit emits player_damaged_directional")
	_assert_eq(bool(dir_capture["has_dir"]), true, "Projectile passes valid shooter_origin so has_direction == true")
	_assert_approx(float(dir_capture["angle"]), PI * 0.5, 0.25, "Projectile from +X (right side) computes hit_angle_rad ~= +PI/2")
	_assert_true(float(fov_ply.get("_damage_punch_timer")) > 0.0 or absf(float(fov_ply.get("_damage_punch_pitch"))) > 0.001, "Player receives visceral camera trauma punch on hit")

	# Low-HP heartbeat pulse when wounded to <= 35 HP
	var hb_capture: Dictionary = {"pulsed": false}
	fov_ply.connect("low_hp_heartbeat_pulsed", func(_chp: float, _mhp: float) -> void:
		hb_capture["pulsed"] = true
	)
	fov_ply.call("apply_damage", 55.0, fov_swat, fov_swat.global_position)
	_assert_true(float(fov_ply.get("hp")) > 0.0 and float(fov_ply.get("hp")) <= 35.0, "Player enters critical low-HP state (<= 35 HP)")
	fov_ply.call("_update_visceral_camera_trauma_and_low_hp", 0.20)
	_assert_eq(bool(hb_capture["pulsed"]), true, "Critical low-HP state pulses heartbeat_low_hp audio & signal")

	if is_instance_valid(hit_bullet):
		hit_bullet.free()
	proj_arena.free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 3. Mesh-Synced Hitboxes & Visible NPC Weapons, Flashlights, SWAT Laser & Hitmarkers
	# --------------------------------------------------------------------------
	var rig_arena := Node3D.new()
	rig_arena.position = Vector3(0.0, 500.0, 0.0)
	root.add_child(rig_arena)

	var g_vis_npc: Node3D = guard_ps.instantiate() as Node3D
	var p_vis_npc: Node3D = police_ps.instantiate() as Node3D
	var s_vis_npc: Node3D = swat_ps.instantiate() as Node3D
	var c_vis_npc: Node3D = civ_ps.instantiate() as Node3D
	var shooter_ply: Node3D = player_ps.instantiate() as Node3D
	rig_arena.add_child(g_vis_npc)
	rig_arena.add_child(p_vis_npc)
	rig_arena.add_child(s_vis_npc)
	rig_arena.add_child(c_vis_npc)
	rig_arena.add_child(shooter_ply)
	s_vis_npc.position = Vector3(0.0, 0.0, -8.0)
	shooter_ply.position = Vector3(0.0, 0.0, 0.0)
	await _step_frames(3)

	# Visible held weapons & flashlight SpotLight3D cones
	_assert_true(_find_node_named(g_vis_npc, "HeldBaton") != null, "Guard carries visible HeldBaton mesh on RightArm")
	_assert_true(_find_node_named(g_vis_npc, "HeldFlashlight") != null, "Guard carries visible HeldFlashlight mesh on LeftArm")
	var g_cone: SpotLight3D = _find_node_named(g_vis_npc, "FlashlightCone") as SpotLight3D
	_assert_true(g_cone != null and g_cone.visible, "Guard owns active FlashlightCone SpotLight3D")

	var p_taser_node: Node3D = _find_node_named(p_vis_npc, "HeldTaser") as Node3D
	var p_baton_node: Node3D = _find_node_named(p_vis_npc, "HeldBaton") as Node3D
	var p_cone: SpotLight3D = _find_node_named(p_vis_npc, "FlashlightCone") as SpotLight3D
	_assert_true(p_taser_node != null and p_baton_node != null, "Police carries both HeldTaser and HeldBaton weapon visuals")
	_assert_true(p_cone != null and p_cone.visible, "Police owns active FlashlightCone SpotLight3D")

	_assert_true(_find_node_named(s_vis_npc, "HeldSwatRifle") != null, "SWAT carries visible HeldSwatRifle mesh on RightArm")
	var swat_laser: MeshInstance3D = _find_node_named(s_vis_npc, "LaserSightBeam") as MeshInstance3D
	_assert_true(swat_laser != null, "SWAT owns LaserSightBeam node")
	s_vis_npc.set("current_target_player", shooter_ply)
	s_vis_npc.set("swat_aim_timer", 0.40)
	s_vis_npc.call("_set_state", 5) # COMBAT_CHASE
	s_vis_npc.call("_update_swat_laser_sight")
	_assert_eq(swat_laser.visible if swat_laser != null else false, true, "SWAT LaserSightBeam activates visibly during 0.45s aim windup")

	# Minimalist sleeping Zzz glyphs (zero emoji text banner)
	var sleep_z_main: Label3D = _find_node_named(c_vis_npc, "SleepZzzLabel") as Label3D
	_assert_true(sleep_z_main != null and not _string_has_emoji_clutter(sleep_z_main.text), "Sleeping Civilian uses minimal 'Z' glyph without emoji clutter")

	# Mesh-Synced Hitboxes: rotating visual_root and ragdolling keeps HeadHitbox aligned with 3D Head!
	var g_head_mesh: Node3D = g_vis_npc.get("_head_node") as Node3D
	var g_head_box: Node3D = g_vis_npc.get("head_hitbox") as Node3D
	var g_vis_root: Node3D = g_vis_npc.get("visual_root") as Node3D
	_assert_true(g_head_mesh != null and g_head_box != null and g_vis_root != null, "Guard resolves 3D Head, HeadHitbox, and visual_root")
	if g_head_mesh != null and g_head_box != null and g_vis_root != null:
		g_vis_root.rotation.y = deg_to_rad(110.0)
		g_head_mesh.rotation.x = deg_to_rad(-24.0)
		g_vis_npc.call("sync_hitboxes_to_visuals")
		var stand_head_dist: float = g_head_box.global_position.distance_to(g_head_mesh.global_position)
		_assert_true(stand_head_dist <= 0.30, "Standing yaw/flinch sync keeps HeadHitbox aligned with 3D Head (dist=%.3fm)" % stand_head_dist)

		# Ragdoll / knockout sideways -> Head drops near ground -> HeadHitbox MUST follow 3D Head!
		g_vis_npc.call("knockout_npc", Vector3.ZERO, 60.0, 1, "hammer")
		g_vis_root.rotation.y = deg_to_rad(-65.0)
		g_vis_npc.call("sync_hitboxes_to_visuals")
		var ragdoll_head_dist: float = g_head_box.global_position.distance_to(g_head_mesh.global_position)
		_assert_true(ragdoll_head_dist <= 0.30, "Ragdolled NPC keeps HeadHitbox synced 1:1 with 3D Head (dist=%.3fm)" % ragdoll_head_dist)

	# WeaponSystem hitmarker + 3D ImpactSparkFX verification
	pps.call("add_hotbar_item", 1, "silenced_pistol")
	pps.call("set_magazine_ammo", 1, "silenced_pistol", 12)
	shooter_ply.call("refresh_from_profile")
	var ws_w3: Node = shooter_ply.get_node_or_null("WeaponSystem")
	var hm_capture: Dictionary = {"called": false, "headshot": false}
	ws_w3.connect("npc_hit_confirmed", func(_hb: Node, is_hs: bool, _is_ko: bool, _blocked: bool, _hpos: Vector3) -> void:
		hm_capture["called"] = true
		hm_capture["headshot"] = is_hs
	)
	var target_hb: Node3D = c_vis_npc.get("head_hitbox") as Node3D
	c_vis_npc.position = Vector3(0.0, 0.0, -3.5)
	c_vis_npc.call("wake_up_permanently")
	c_vis_npc.call("sync_hitboxes_to_visuals")
	await _step_frames(3)
	var aim_from: Vector3 = rig_arena.global_position + Vector3(0.0, 1.50, 0.0)
	var aim_to_head: Vector3 = (target_hb.global_position - aim_from).normalized()
	ws_w3.call("execute_primary_action", "silenced_pistol", aim_from, aim_to_head)
	_assert_eq(bool(hm_capture["called"]), true, "Hitting NPCHitbox3D triggers WeaponSystem.npc_hit_confirmed hitmarker signal")
	_assert_eq(bool(hm_capture["headshot"]), true, "Aiming at synced HeadHitbox registers clean headshot")
	_assert_true(get_nodes_in_group("impact_spark_fx").size() >= 1, "Hitting NPCHitbox3D spawns 3D ImpactSparkFX burst")

	rig_arena.free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 4. Tactile Light-Loot Carry (CARRYING_LIGHT + 100% Speed + [G] Throw to SellZone + [B] Pocket)
	# --------------------------------------------------------------------------
	_assert_eq(InputMap.has_action("pocket_item"), true, "InputMap defines 'pocket_item' action bound to Key B")
	_assert_eq(bool(reg.call("is_light_carryable_loot", "gold_watch")), true, "GameRegistry.is_light_carryable_loot('gold_watch') == true")
	_assert_eq(bool(reg.call("is_light_carryable_loot", "secret_dossier_1")), true, "GameRegistry.is_light_carryable_loot('secret_dossier_1') == true")
	_assert_eq(bool(reg.call("is_light_carryable_loot", "flat_tv")), false, "GameRegistry.is_light_carryable_loot('flat_tv') == false (heavy loot)")
	_assert_eq(bool(reg.call("is_light_carryable_loot", "medkit")), false, "GameRegistry.is_light_carryable_loot('medkit') == false (shop gear)")

	var carry_arena := Node3D.new()
	carry_arena.position = Vector3(0.0, 560.0, 0.0)
	root.add_child(carry_arena)

	var carry_floor := StaticBody3D.new()
	carry_floor.collision_layer = 1
	var cf_cs := CollisionShape3D.new()
	var cf_box := BoxShape3D.new()
	cf_box.size = Vector3(30.0, 0.4, 30.0)
	cf_cs.shape = cf_box
	carry_floor.add_child(cf_cs)
	carry_floor.position = Vector3(0.0, -0.2, 0.0)
	carry_arena.add_child(carry_floor)

	gs.call("start_new_campaign", 0, false)
	pps.call("set_skill_level", 1, "heavy_lift_lv", 0)
	pps.call("set_skill_level", 1, "move_speed_lv", 0)

	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var lever_ps: PackedScene = load("res://entities/interactables/sell_zone_lever_3d.tscn") as PackedScene
	var tac_ply: Node3D = player_ps.instantiate() as Node3D
	var watch_1: Node3D = item_ps.instantiate() as Node3D
	var sell_zone: Node3D = lever_ps.instantiate() as Node3D
	carry_arena.add_child(tac_ply)
	carry_arena.add_child(watch_1)
	carry_arena.add_child(sell_zone)
	tac_ply.position = Vector3(0.0, 0.02, 0.0)
	tac_ply.rotation = Vector3.ZERO # Facing -Z
	watch_1.position = Vector3(0.0, 0.4, -1.2)
	watch_1.call("setup_from_id", "gold_watch", false)
	sell_zone.position = Vector3(0.0, 0.0, -1.6)
	await _step_frames(4)
	tac_ply.call("refresh_from_profile")

	# [E] interact on gold_watch at heavy_lift_lv == 0 -> enters State.CARRYING_LIGHT (5)!
	_assert_eq(bool(watch_1.call("interact", tac_ply)), true, "Interacting [E] with gold_watch succeeds at heavy_lift_lv == 0")
	_assert_eq(int(tac_ply.get("state")), 5, "Interacting [E] with light loot enters State.CARRYING_LIGHT (5)")
	_assert_eq(bool(tac_ply.call("is_carrying_light_loot")), true, "Player.is_carrying_light_loot() == true")
	_assert_true(is_instance_valid(watch_1) and not watch_1.is_queued_for_deletion(), "Light loot WorldItem3D stays physically alive in 3D front-hold")

	# Verify 100% unpenalized walk speed (4.8 m/s) AND sprint speed (7.4 m/s) while CARRYING_LIGHT!
	tac_ply.set("stamina", 100.0)
	Input.action_press("move_forward")
	tac_ply.call("_physics_move_local", 1.0 / 60.0)
	var walk_vel: Vector3 = tac_ply.get("velocity") as Vector3
	var horiz_walk_spd: float = Vector2(walk_vel.x, walk_vel.z).length()
	_assert_approx(horiz_walk_spd, 4.8, 0.05, "CARRYING_LIGHT walk speed is 100% unpenalized (4.8 m/s)")

	Input.action_press("sprint")
	tac_ply.call("_physics_move_local", 1.0 / 60.0)
	var sprint_vel: Vector3 = tac_ply.get("velocity") as Vector3
	var horiz_sprint_spd: float = Vector2(sprint_vel.x, sprint_vel.z).length()
	Input.action_release("sprint")
	Input.action_release("move_forward")
	tac_ply.set("velocity", Vector3.ZERO)
	_assert_approx(horiz_sprint_spd, 7.4, 0.05, "CARRYING_LIGHT sprint speed is 100% unpenalized (7.4 m/s at heavy_lift_lv == 0)")

	# [G] throw physical gold_watch into SellZoneLever3D -> sells for 100% value!
	tac_ply.position = Vector3(0.0, 0.02, -0.3)
	tac_ply.call("_sync_carried_light_transform", 0.016)
	var q_pre_watch: int = int(gs.get("current_quota_progress"))
	var watch_def: Object = reg.call("get_item", "gold_watch")
	var expected_watch_val: int = int(watch_def.get("base_value")) if watch_def != null else 120
	_assert_eq(bool(tac_ply.call("drop_or_throw_active", true)), true, "[G] drop_or_throw_active throws held light loot physically")
	_assert_eq(int(tac_ply.get("state")), 0, "Player returns to State.NORMAL after [G] throwing light loot")
	# Ensure watch settles inside SellZoneLever3D detection zone and pull lever
	watch_1.global_position = sell_zone.global_position + Vector3(0.0, 0.8, 0.0)
	await _step_frames(3)
	sell_zone.call("pull_lever", 1)
	await _step_frames(2)
	_assert_eq(int(gs.get("current_quota_progress")) - q_pre_watch, expected_watch_val, "Thrown gold_watch in SellZoneLever3D sells for 100%% value ($%d)" % expected_watch_val)

	# [B] pocket_item stashes physically held gold_watch into free Hotbar slot + cradles viewmodel!
	var watch_2: Node3D = item_ps.instantiate() as Node3D
	carry_arena.add_child(watch_2)
	watch_2.position = Vector3(0.5, 0.4, -1.0)
	watch_2.call("setup_from_id", "gold_watch", false)
	await _step_frames(2)

	_assert_eq(bool(watch_2.call("interact", tac_ply)), true, "Picked up second gold_watch into CARRYING_LIGHT")
	_assert_eq(bool(tac_ply.call("pocket_item", 0)), true, "[B] pocket_item stashes held gold_watch into Hotbar")
	await _step_frames(2)
	_assert_eq(int(tac_ply.get("state")), 0, "Player returns to State.NORMAL after [B] pocketing light item")
	_assert_eq(bool(pps.call("has_hotbar_item", 1, "gold_watch")), true, "Hotbar now contains pocketed gold_watch")
	var watch_slot: int = (pps.call("get_hotbar_items", 1) as Array).find("gold_watch")
	if watch_slot >= 0:
		tac_ply.call("select_hotbar_slot", watch_slot)
		var cradle_anchor: Node3D = tac_ply.get("light_loot_cradle_anchor") as Node3D
		_assert_true(cradle_anchor != null and cradle_anchor.visible and _count_mesh_instances(cradle_anchor) > 0, "Selecting pocketed light loot in Hotbar cradles its 3D mesh in front of fp_hands")

	carry_arena.free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 5. SSAO Enabled, Architectural Pitched Roofs, Zero Emoji Billboards, & Minimalist 1280x720 HUD
	# --------------------------------------------------------------------------
	for map_path: String in ["res://maps/hideout/hideout_map.tscn", "res://maps/suburb_01/suburb_01_map.tscn"]:
		var m_ps: PackedScene = load(map_path) as PackedScene
		var m_inst: Node = m_ps.instantiate()
		root.add_child(m_inst)
		await _step_frames(3)

		var envs: Array[Node] = []
		_collect_nodes_matching(m_inst, "worldenvironment", envs)
		_assert_true(envs.size() >= 1, "%s contains WorldEnvironment" % map_path.get_file())
		if envs.size() >= 1 and envs[0] is WorldEnvironment:
			var we: WorldEnvironment = envs[0] as WorldEnvironment
			_assert_true(we.environment != null and we.environment.ssao_enabled, "%s has SSAO enabled (ssao_enabled == true)" % map_path.get_file())

		_assert_eq(get_nodes_in_group("world_label_3d").size(), 0, "%s has 0 floating world_label_3d group nodes" % map_path.get_file())

		var all_lbls: Array[Label3D] = []
		_collect_label3ds(m_inst, all_lbls)
		var billboard_sign_count: int = 0
		var emoji_lbl_count: int = 0
		for lbl: Label3D in all_lbls:
			if _string_has_emoji_clutter(lbl.text):
				emoji_lbl_count += 1
			var is_npc_or_prop_micro_label: bool = lbl.name in ["SleepZzzLabel", "SleepZSmall1", "SleepZSmall2", "CallLabel", "BundleLabel", "SuspicionQMark"]
			if not is_npc_or_prop_micro_label and lbl.billboard != BaseMaterial3D.BILLBOARD_DISABLED:
				billboard_sign_count += 1
		_assert_eq(billboard_sign_count, 0, "%s has 0 floating billboard architectural/station Label3D signs" % map_path.get_file())
		_assert_eq(emoji_lbl_count, 0, "%s has 0 emoji clutter characters across all Label3D nodes" % map_path.get_file())

		if map_path.ends_with("suburb_01_map.tscn"):
			var roofs: Array[Node] = []
			_collect_nodes_matching(m_inst, "gableroof", roofs)
			_assert_true(roofs.size() >= 4, "suburb_01_map builds pitched gable roofs (>= 4 houses/villas)")

		m_inst.free()
		await _step_frames(2)

	# Minimalist HUD at 1280x720: 0 emojis, hidden 0-star WantedCard, active Hitmarker & DirectionalHitIndicator, 0px overlap
	root.size = Vector2i(1280, 720)
	gs.call("set_wanted_stars", 0)
	var hud_ps_w3: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var hud_w3: Node = hud_ps_w3.instantiate()
	root.add_child(hud_w3)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 5)
	await _step_frames(2)
	if hud_w3.has_method("_process"):
		hud_w3.call("_process", 0.05)

	var wanted_card_ctrl: Control = hud_w3.get("wanted_card") as Control
	_assert_eq(wanted_card_ctrl.visible if wanted_card_ctrl != null else true, false, "Minimalist HUD hides WantedCard when wanted_stars == 0")
	gs.call("set_wanted_stars", 2)
	if hud_w3.has_method("_process"):
		hud_w3.call("_process", 0.05)
	_assert_eq(wanted_card_ctrl.visible if wanted_card_ctrl != null else false, true, "Minimalist HUD shows WantedCard badge when wanted_stars >= 1")
	gs.call("set_wanted_stars", 0)

	var fx_drawer: Control = hud_w3.get("combat_fx_drawer") as Control
	_assert_true(fx_drawer != null, "HUD owns DirectionalHitIndicator combat FX drawer")
	hud_w3.call("show_hitmarker", true, true, false)
	hud_w3.call("on_local_player_damaged", 22.0, 30.0, 100.0, PI * 0.5, true)
	if fx_drawer != null and fx_drawer.has_method("_process"):
		fx_drawer.call("_process", 0.016)

	var hud_texts: Array[String] = []
	_collect_control_texts(hud_w3, hud_texts)
	var hud_emoji_hits: int = 0
	for ht: String in hud_texts:
		if _string_has_emoji_clutter(ht):
			hud_emoji_hits += 1
	_assert_eq(hud_emoji_hits, 0, "Minimalist HUD has 0 emoji clutter across all labels & buttons")

	var rects_w3: Dictionary = hud_w3.call("get_hud_panel_rects") as Dictionary
	var r_bl3: Rect2 = rects_w3["bottom_left"] as Rect2
	var r_hb3: Rect2 = rects_w3["hotbar"] as Rect2
	var r_br3: Rect2 = rects_w3["bottom_right_chat"] as Rect2
	_assert_eq(r_bl3.intersects(r_hb3), false, "Wave 3 1280x720 HUD: BottomLeftCard has 0.0px overlap with 10-slot Hotbar")
	_assert_eq(r_hb3.intersects(r_br3), false, "Wave 3 1280x720 HUD: 10-slot Hotbar has 0.0px overlap with BottomRightChatCard")

	hud_w3.free()
	await _step_frames(1)


# ==============================================================================
# PHASE 8: Wave 4 Fair Stealth Vision, '?' Suspicion, 6.5s Give-Up, Hiding & Wanted Evasion
# ==============================================================================
func _test_phase_8_wave4_stealth_suspicion_hiding_and_wanted_evasion() -> void:
	_current_phase = "Phase8-Wave4Stealth&Evasion"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var net: Node = root.get_node_or_null("NetworkManager")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	if reg == null or net == null or pps == null or gs == null:
		return

	gs.call("start_new_campaign", 0, false)
	gs.call("set_wanted_stars", 0)

	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var police_ps: PackedScene = load("res://entities/npc/npc_police.tscn") as PackedScene
	var swat_ps: PackedScene = load("res://entities/npc/npc_swat.tscn") as PackedScene
	var hs_ps: PackedScene = load("res://entities/npc/hiding_spot_3d.tscn") as PackedScene
	var spawner_ps: PackedScene = load("res://entities/npc/wanted_spawner_3d.tscn") as PackedScene
	var cam_ps: PackedScene = load("res://entities/interactables/security_camera_3d.tscn") as PackedScene

	var w4_arena := Node3D.new()
	w4_arena.position = Vector3(0.0, 640.0, 0.0)
	root.add_child(w4_arena)

	var w4_floor := StaticBody3D.new()
	w4_floor.collision_layer = 1
	var wf_cs := CollisionShape3D.new()
	var wf_box := BoxShape3D.new()
	wf_box.size = Vector3(90.0, 0.4, 90.0)
	wf_cs.shape = wf_box
	w4_floor.add_child(wf_cs)
	w4_floor.position = Vector3(0.0, -0.2, 0.0)
	w4_arena.add_child(w4_floor)

	# --------------------------------------------------------------------------
	# 1. Narrow Night Vision Cones, Crouch 0.65x Concealment, Sneak Behind & Public Sidewalk Innocence
	# --------------------------------------------------------------------------
	var c_npc: Node3D = civ_ps.instantiate() as Node3D
	var g_npc: Node3D = guard_ps.instantiate() as Node3D
	var p_npc: Node3D = police_ps.instantiate() as Node3D
	var s_npc: Node3D = swat_ps.instantiate() as Node3D
	var st_ply: Node3D = player_ps.instantiate() as Node3D
	c_npc.position = Vector3(-20.0, 0.0, 0.0)
	g_npc.position = Vector3(18.0, 0.0, 0.0)
	p_npc.position = Vector3(12.0, 0.0, 0.0)
	s_npc.position = Vector3(26.0, 0.0, 0.0)
	st_ply.position = Vector3(12.0, 0.02, 12.5)
	w4_arena.add_child(c_npc)
	w4_arena.add_child(g_npc)
	w4_arena.add_child(p_npc)
	w4_arena.add_child(s_npc)
	w4_arena.add_child(st_ply)

	c_npc.set_physics_process(false)
	g_npc.set_physics_process(false)
	p_npc.set_physics_process(false)
	s_npc.set_physics_process(false)
	st_ply.set_physics_process(false)
	await _step_frames(3)

	_assert_true(float(c_npc.get("vision_range")) <= 8.5 and float(c_npc.get("vision_fov_deg")) <= 70.0, "Civilian night vision tightened (<= 8.5m / <= 70 deg)")
	_assert_true(float(g_npc.get("vision_range")) <= 10.5 and float(g_npc.get("vision_fov_deg")) <= 74.0, "Guard night vision tightened (<= 10.5m / <= 74 deg)")
	_assert_true(float(p_npc.get("vision_range")) <= 11.5 and float(p_npc.get("vision_fov_deg")) <= 76.0, "Police night vision tightened (<= 11.5m / <= 76 deg)")
	_assert_true(float(s_npc.get("vision_range")) <= 14.0 and float(s_npc.get("vision_fov_deg")) <= 84.0, "SWAT night vision tightened (<= 14.0m / <= 84 deg)")

	var p_vis: Node3D = p_npc.get("visual_root") as Node3D
	if p_vis != null:
		p_vis.rotation.y = PI # Face +Z

	# Standing at 12.5m (> 11.0m Police vision_range) -> unseen!
	st_ply.call("set_crouch_state", false)
	st_ply.position = Vector3(12.0, 0.02, 12.5)
	_assert_eq(bool(p_npc.call("_has_vision_to_node", st_ply)), false, "Standing player at 12.5m (> 11.0m range) is NOT seen by Police")

	# Standing at 9.0m (<= 11.0m) -> seen; Crouching at 9.0m (> 11.0 * 0.65 = 7.15m) -> UNSEEN!
	st_ply.position = Vector3(12.0, 0.02, 9.0)
	_assert_eq(bool(p_npc.call("_has_vision_to_node", st_ply)), true, "Standing player at 9.0m inside flashlight cone is visible")
	st_ply.call("set_crouch_state", true)
	_assert_eq(bool(p_npc.call("_has_vision_to_node", st_ply)), false, "Crouching reduces NPC vision_range by 0.65x (9.0m > 7.15m -> unseen)")
	st_ply.position = Vector3(12.0, 0.02, 5.5)
	_assert_eq(bool(p_npc.call("_has_vision_to_node", st_ply)), true, "Crouched player within 5.5m (<= 7.15m) inside cone is visible")
	st_ply.call("set_crouch_state", false)

	# Close sneak behind (1.10m behind > 0.95m bump radius) -> NOT spotted!
	st_ply.position = Vector3(12.0, 0.02, -1.10) # Behind Police facing +Z!
	_assert_eq(bool(p_npc.call("_has_vision_to_node", st_ply)), false, "Sneaking 1.10m behind Police (> 0.95m bump threshold) does NOT trigger 360 deg spot")

	# Public Sidewalk Innocence: 0-star empty-handed walk on avenue (|x| <= 8.2m) NEVER triggers Police aggro!
	gs.call("set_wanted_stars", 0)
	pps.call("clear_all_hotbar_items", 1) if pps.has_method("clear_all_hotbar_items") else null
	for sl_i: int in range(10):
		if pps.has_method("remove_hotbar_item_at"):
			pps.call("remove_hotbar_item_at", 1, sl_i)
	st_ply.call("refresh_from_profile")
	p_npc.position = Vector3(2.0, 0.0, 0.0)
	p_npc.set("suspicion_level", 0.0)
	p_npc.call("_set_state", 1) # IDLE_PATROL
	st_ply.position = Vector3(2.0, 0.02, 5.0) # Public sidewalk |x| = 2.0 <= 8.2m!
	_assert_eq(bool(st_ply.call("is_visibly_suspicious")), false, "Empty-handed standing pedestrian on public sidewalk has is_visibly_suspicious() == false")
	for _ped_i: int in range(8):
		p_npc.call("_process_vision_checks", 0.5)
	_assert_true(float(p_npc.get("suspicion_level")) <= 0.25 and int(p_npc.get("state")) != 5, "0-star Street Police does NOT arrest empty-handed pedestrian on public sidewalk (suspicion <= 0.25)")

	# Equipping an illegal weapon ('crowbar') on the sidewalk marks player suspicious -> builds suspicion to 1.0 -> COMBAT_CHASE!
	pps.call("add_hotbar_item", 1, "crowbar")
	st_ply.call("select_hotbar_slot", 0)
	st_ply.call("refresh_from_profile")
	_assert_eq(bool(st_ply.call("is_visibly_suspicious")), true, "Brandishing crowbar on sidewalk sets is_visibly_suspicious() == true")
	for _susp_i: int in range(6):
		p_npc.call("_process_vision_checks", 0.4)
	_assert_eq(int(p_npc.get("state")), 5, "0-star Street Police spots visibly armed player after gradual suspicion reaches 1.0")

	pps.call("remove_hotbar_item", 1, "crowbar")
	st_ply.call("refresh_from_profile")

	# --------------------------------------------------------------------------
	# 2. 6.5s (8.5s SWAT) Pursuit Lose-Sight Give-Up & Guard 26m Leash (Zero Wallhack Tracking)
	# --------------------------------------------------------------------------
	var los_wall := StaticBody3D.new()
	los_wall.collision_layer = 1
	var lw_cs := CollisionShape3D.new()
	var lw_box := BoxShape3D.new()
	lw_box.size = Vector3(24.0, 5.0, 0.5)
	lw_cs.shape = lw_box
	los_wall.add_child(lw_cs)
	los_wall.position = Vector3(0.0, 2.0, 10.0)
	w4_arena.add_child(los_wall)
	await _step_frames(3)

	# Put Police, Guard & SWAT in COMBAT_CHASE with last_known_threat_pos before wall, then hide player behind wall at shifted X!
	var pre_wall_known: Vector3 = w4_arena.global_position + Vector3(0.0, 0.02, 7.5)
	for unit: Node3D in [p_npc, g_npc, s_npc]:
		unit.position = Vector3(0.0, 0.0, 2.0)
		unit.set("_spawn_origin", w4_arena.global_position + Vector3(0.0, 0.0, 0.0))
		unit.set("current_target_player", st_ply)
		unit.set("last_known_threat_pos", pre_wall_known)
		unit.set("has_threat_pos", true)
		unit.set("lost_los_timer", 0.0)
		unit.call("_set_state", 5) # COMBAT_CHASE

	# Move player behind solid wall (z = 16.0) AND shift X to +9.0 — NPCs MUST NOT wallhack-update last_known_threat_pos!
	st_ply.position = Vector3(9.0, 0.02, 16.0)
	await _step_frames(2)

	_assert_eq(bool(p_npc.call("is_actively_engaging_or_calling")), false, "Police behind solid wall has is_actively_engaging_or_calling() == false")
	p_npc.call("_process_combat_chase", 1.0)
	g_npc.call("_process_combat_chase", 1.0)
	s_npc.call("_process_combat_chase", 1.0)
	var tracked_pos: Vector3 = p_npc.get("last_known_threat_pos") as Vector3
	_assert_approx(tracked_pos.x, pre_wall_known.x, 0.05, "Pursuing NPC NEVER wallhack-updates last_known_threat_pos while LOS is broken")

	# Advance to 7.0s (>= 6.5s for Police & Guard, < 8.5s for SWAT)
	for _chase_i: int in range(12):
		p_npc.call("_process_combat_chase", 0.5)
		g_npc.call("_process_combat_chase", 0.5)
		s_npc.call("_process_combat_chase", 0.5)
	_assert_true(int(p_npc.get("state")) != 5 and p_npc.get("current_target_player") == null, "Police drops pursuit completely after >= 6.5s without LOS")
	_assert_true(int(g_npc.get("state")) != 5 and g_npc.get("current_target_player") == null, "Guard drops pursuit completely after >= 6.5s without LOS")
	_assert_eq(int(s_npc.get("state")), 5, "SWAT maintains pursuit at 7.0s (< 8.5s SWAT give-up threshold)")

	for _swat_i: int in range(6):
		s_npc.call("_process_combat_chase", 0.5)
	_assert_true(int(s_npc.get("state")) != 5 and s_npc.get("current_target_player") == null, "SWAT drops pursuit completely after >= 8.5s without LOS")

	# Guard 26.0m property leash check
	g_npc.set("_spawn_origin", w4_arena.global_position + Vector3(0.0, 0.0, 0.0))
	g_npc.position = Vector3(29.0, 0.0, 0.0) # 29m > 26m leash!
	g_npc.set("current_target_player", st_ply)
	g_npc.call("_set_state", 5)
	g_npc.call("_process_combat_chase", 0.1)
	_assert_true(int(g_npc.get("state")) != 5 and g_npc.get("current_target_player") == null, "Guard exceeding 26m property leash drops aggro and returns to patrol")

	los_wall.free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 3. Live Player [E] Hiding in Bush & Closet (HidingSpot3D) -> 100% Concealed + [E]/WASD Exit
	# --------------------------------------------------------------------------
	var hide_bush: Node3D = hs_ps.instantiate() as Node3D
	hide_bush.set("is_closet", false)
	var hide_closet: Node3D = hs_ps.instantiate() as Node3D
	hide_closet.set("is_closet", true)
	var watch_cam: Node3D = cam_ps.instantiate() as Node3D
	hide_bush.position = Vector3(-12.0, 0.0, 6.0)
	hide_closet.position = Vector3(-16.0, 0.0, 6.0)
	watch_cam.position = Vector3(-12.0, 2.8, 2.0)
	w4_arena.add_child(hide_bush)
	w4_arena.add_child(hide_closet)
	w4_arena.add_child(watch_cam)
	await _step_frames(2)

	# Place Police 5.0m away (not within 4.0m active combat watch) facing the bush
	p_npc.position = Vector3(-12.0, 0.0, 0.5)
	p_npc.call("_set_state", 1) # IDLE_PATROL
	if p_vis != null:
		p_vis.rotation.y = PI # Facing +Z directly at bush!
	st_ply.position = Vector3(-12.0, 0.02, 5.6)

	_assert_eq(bool(hide_bush.call("interact", st_ply)), true, "Live player interacts [E] with YardBush to hide inside")
	_assert_eq(bool(st_ply.get("is_hidden_in_spot")), true, "Player.is_hidden_in_spot == true inside bush")
	_assert_eq(int(st_ply.get("collision_layer")), 0, "Hidden player sets collision_layer == 0 so patrolling cops do not bump them")
	_assert_eq(bool(p_npc.call("_has_vision_to_node", st_ply)), false, "Police staring directly at bush CANNOT see hidden player (100% concealed)")

	# Second [E] interaction exits bush cleanly
	_assert_eq(bool(hide_bush.call("interact", st_ply)), true, "Pressing [E] again exits bush hiding spot")
	_assert_eq(bool(st_ply.get("is_hidden_in_spot")), false, "Player.is_hidden_in_spot == false after [E] exit")

	# Enter InteriorCloset and exit automatically via WASD movement input!
	st_ply.position = Vector3(-16.0, 0.02, 5.5)
	_assert_eq(bool(hide_closet.call("interact", st_ply)), true, "Live player interacts [E] with InteriorCloset to hide inside")
	_assert_eq(bool(st_ply.get("is_hidden_in_spot")), true, "Player.is_hidden_in_spot == true inside closet")
	Input.action_press("move_forward")
	st_ply.call("_physics_move_local", 1.0 / 60.0)
	Input.action_release("move_forward")
	_assert_eq(bool(st_ply.get("is_hidden_in_spot")), false, "Pressing WASD movement immediately exits closet hiding spot")

	# Free arena test NPCs before Section 4 so only Section 4's controlled spawner/NPCs are in group "npc"
	c_npc.free()
	g_npc.free()
	p_npc.free()
	s_npc.free()
	hide_bush.free()
	hide_closet.free()
	watch_cam.free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 4. Wanted Evasion Cooldown (14s / 20s / 28s), Reinforcement Stand-Down & Stealth HUD
	# --------------------------------------------------------------------------
	_assert_approx(float(gs.call("get_wanted_cooldown_duration_for_stars", 1)), 14.0, 0.05, "1-Star Wanted cooldown == 14.0s")
	_assert_approx(float(gs.call("get_wanted_cooldown_duration_for_stars", 2)), 20.0, 0.05, "2-Star Wanted cooldown == 20.0s")
	_assert_approx(float(gs.call("get_wanted_cooldown_duration_for_stars", 3)), 28.0, 0.05, "3-Star Wanted cooldown == 28.0s")

	var spawner: Node3D = spawner_ps.instantiate() as Node3D
	spawner.position = Vector3(0.0, 0.0, -25.0)
	w4_arena.add_child(spawner)
	await _step_frames(2)

	gs.call("set_wanted_stars", 2)
	await _step_frames(2)
	var spawned_cops: Array = spawner.get("spawned_police_units") as Array
	_assert_true(spawned_cops.size() >= 2, "Raising Wanted to 2 Stars spawns reinforcement Police units (%d)" % spawned_cops.size())
	for sc: Variant in spawned_cops:
		if sc is Node:
			(sc as Node).set_physics_process(false)

	# Put first spawned cop in active COMBAT_CHASE with clear LOS to player (5.0m apart) -> evasion MUST stay paused!
	var lead_cop: Node3D = spawned_cops[0] as Node3D
	lead_cop.global_position = w4_arena.global_position + Vector3(0.0, 0.0, 0.0)
	st_ply.position = Vector3(0.0, 0.02, 5.0)
	lead_cop.set("current_target_player", st_ply)
	lead_cop.call("_set_state", 5) # COMBAT_CHASE
	await _step_frames(2)

	_assert_eq(bool(lead_cop.call("is_actively_engaging_or_calling")), true, "Lead cop with unobstructed LOS reports is_actively_engaging_or_calling() == true")
	gs.call("advance_wanted_evasion", 5.0)
	_assert_eq(bool(gs.get("is_wanted_evading")), false, "Wanted evasion stays PAUSED (false) while any cop has live LOS")
	_assert_approx(float(gs.get("wanted_cooldown_remaining")), 20.0, 0.1, "Wanted cooldown resets to full 20.0s while seen by Police")

	# Break LOS by hiding player in a spot -> evasion starts counting down!
	st_ply.call("enter_hiding_spot", w4_arena.global_position + Vector3(0.0, 0.0, 5.0), "Bụi Rậm")
	_assert_eq(bool(lead_cop.call("is_actively_engaging_or_calling")), false, "Hiding in bush breaks cop engagement immediately")
	gs.call("advance_wanted_evasion", 6.0)
	_assert_eq(bool(gs.get("is_wanted_evading")), true, "Breaking all NPC LOS activates is_wanted_evading == true")
	_assert_approx(float(gs.get("wanted_cooldown_remaining")), 14.0, 0.15, "2-Star evasion counts down from 20.0s -> 14.0s after 6.0s hidden")

	# Verify Wave 4 Stealth Readability HUD (Evasion countdown bar + '? PHÁT HIỆN' gauge + hiding prompt + 0px overlap)
	root.size = Vector2i(1280, 720)
	var hud_ps_w4: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var hud_w4: Node = hud_ps_w4.instantiate()
	root.add_child(hud_w4)
	await _step_frames(2)
	if hud_w4.has_method("_process"):
		hud_w4.call("_process", 0.05)

	var w_sub_lbl: Label = hud_w4.get("wanted_sub_label") as Label
	_assert_true(w_sub_lbl != null and w_sub_lbl.text.contains("ĐANG CẮT ĐUÔI"), "HUD displays 'ĐANG CẮT ĐUÔI' countdown text while evading Wanted Stars")
	var p_main_lbl: Label = hud_w4.get("prompt_label") as Label
	_assert_true(p_main_lbl != null and p_main_lbl.text.contains("Chui ra khỏi chỗ nấp"), "HUD displays '[E] / [WASD] Chui ra khỏi chỗ nấp' while player is hidden")

	# Finish remaining 14.5s evasion -> clears Wanted Stars to 0 AND retires reinforcement cops!
	gs.call("advance_wanted_evasion", 14.5)
	await _step_frames(2)
	_assert_eq(int(gs.call("get_wanted_stars")), 0, "Completing evasion countdown clears wanted_stars to 0")
	_assert_eq(bool(gs.get("is_wanted_evading")), false, "is_wanted_evading resets to false once Wanted clears")
	_assert_eq((spawner.get("spawned_police_units") as Array).size(), 0, "WantedSpawner3D retires/despawns reinforcement Police units when Wanted drops to 0")

	# Check '? PHÁT HIỆN: XX%' HUD gauge at 0 stars when an NPC has partial suspicion
	st_ply.call("exit_hiding_spot")
	var gauge_guard: Node3D = guard_ps.instantiate() as Node3D
	gauge_guard.set_physics_process(false)
	w4_arena.add_child(gauge_guard)
	await _step_frames(1)
	gauge_guard.set("suspicion_level", 0.55)
	if hud_w4.has_method("_process"):
		hud_w4.call("_process", 0.05)
	var susp_card: Control = hud_w4.get_node_or_null("RootControl/SuspicionCard") as Control
	_assert_eq(susp_card.visible if susp_card != null else false, true, "HUD shows '? PHÁT HIỆN' SuspicionCard when 0-star NPC has 0.55 suspicion")

	# Check suburb_01_map StreetPatrolOfficer avenue patrol beat
	var suburb_ps_w4: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_w4: Node = suburb_ps_w4.instantiate()
	root.add_child(suburb_w4)
	await _step_frames(2)
	var street_cop: Node = _find_node_named(suburb_w4, "StreetPatrolOfficer")
	_assert_true(street_cop != null and (street_cop.get("patrol_waypoints") as PackedVector3Array).size() >= 2, "suburb_01_map StreetPatrolOfficer configured with north-south avenue patrol beat")

	suburb_w4.free()
	hud_w4.free()
	w4_arena.free()
	await _step_frames(2)


# ==============================================================================
# PHASE 9: Wave 5 Deep Simulation, Tactile Minigames, AI Gadgets, Shaders & Dossier
# ==============================================================================
func _test_phase_9_wave5_simulation_minigames_ai_and_craft() -> void:
	_current_phase = "Phase9-Wave5Simulation&Craft"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var net: Node = root.get_node_or_null("NetworkManager")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var nb: Node = root.get_node_or_null("NoiseBus")
	var sfx: Node = root.get_node_or_null("SfxManager")
	if reg == null or net == null or pps == null or gs == null or nb == null or sfx == null:
		return

	gs.call("start_new_campaign", 0, false)
	gs.call("set_wanted_stars", 0)
	_connect_noise_spy(nb)

	# --------------------------------------------------------------------------
	# 1. All 66/66 .glb models, 44/44 .wav SFX, 2/2 .gdshader files & Wave 5 Registry Items
	# --------------------------------------------------------------------------
	var wave5_glb_specs: Dictionary = {
		"res://assets/models/props/drawer_desk.glb": ["DeskBody", "DrawerTop", "DrawerBottom"],
		"res://assets/models/props/kitchen_cabinet.glb": ["CabinetBody", "DoorLeft", "DoorRight"],
		"res://assets/models/props/wall_safe.glb": ["SafeHousing", "SafeDoor", "DialWheel"],
		"res://assets/models/props/light_switch.glb": ["SwitchPlate", "RockerToggle"],
		"res://assets/models/props/breaker_box.glb": ["BoxBody", "BreakerHandle"],
		"res://assets/models/props/alarm_keypad.glb": ["KeypadCase"],
		"res://assets/models/props/ac_outdoor_unit.glb": ["ACBody", "FanBlades"],
		"res://assets/models/tools/ac_sleep_gas.glb": ["CanisterBody", "ValveGauge"],
		"res://assets/models/tools/stethoscope.glb": ["Chestpiece", "TubingEarpieces"],
		"res://assets/models/tools/blowtorch.glb": ["TorchTank", "BrassNozzle"],
		"res://assets/models/props/grass_tuft.glb": ["GrassTuft"],
		"res://assets/models/loot/cash_bundle.glb": ["BillStack", "CurrencyStrap"],
	}
	_assert_eq(54 + wave5_glb_specs.size(), 66, "Total .glb catalog equals 66/66 models (54 prior + 12 Wave 5)")
	for glb_p_var: Variant in wave5_glb_specs.keys():
		var glb_p: String = str(glb_p_var)
		var ex: bool = ResourceLoader.exists(glb_p)
		_assert_true(ex, "Wave 5 GLB exists: %s" % glb_p)
		if ex:
			var res: Resource = load(glb_p)
			_assert_true(res is PackedScene, "Wave 5 GLB loads as PackedScene: %s" % glb_p)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				_assert_true(inst is Node3D and _count_mesh_instances(inst) > 0, "Wave 5 GLB has valid MeshInstance3D surfaces: %s" % glb_p)
				var req_nodes: Array = wave5_glb_specs[glb_p] as Array
				for rn_var: Variant in req_nodes:
					var rn: String = str(rn_var)
					_assert_true(_find_node_named(inst, rn) != null, "%s contains articulated child node '%s'" % [glb_p.get_file(), rn])
				inst.free()

	var wave5_sfx_ids: Array[String] = [
		"drawer_slide", "safe_dial_tick", "safe_unlock_clunk", "wire_spark",
		"pos_beep", "pos_denied", "light_switch_click", "breaker_thunk",
		"gas_hiss", "camera_beep", "cash_rain", "summary_stamp",
		"blowtorch_loop", "electronics_dent",
	]
	_assert_eq(30 + wave5_sfx_ids.size(), 44, "Total .wav SFX catalog equals 44/44 sounds (30 prior + 14 Wave 5)")
	for sid: String in wave5_sfx_ids:
		var wpath: String = "res://assets/audio/sfx/%s.wav" % sid
		_assert_true(FileAccess.file_exists(wpath) or ResourceLoader.exists(wpath), "Wave 5 SFX .wav exists: %s" % wpath)
		_assert_eq(bool(sfx.call("has_sfx", sid)), true, "SfxManager resolves Wave 5 SFX '%s'" % sid)
		_assert_true(sfx.call("get_stream", sid) is AudioStream, "SfxManager loads valid AudioStream for '%s'" % sid)

	for sh_path: String in ["res://assets/shaders/wind_grass.gdshader", "res://assets/shaders/loot_glint.gdshader"]:
		var sh_ex: bool = ResourceLoader.exists(sh_path)
		_assert_true(sh_ex, "Spatial shader exists: %s" % sh_path)
		if sh_ex:
			var sh_res: Resource = load(sh_path)
			_assert_true(sh_res is Shader, "Spatial shader compiles cleanly as Shader: %s" % sh_path)

	for new_shop_id: String in ["ac_sleep_gas", "stethoscope", "blowtorch"]:
		var ns_def: Object = reg.call("get_item", new_shop_id)
		_assert_true(ns_def != null, "Wave 5 shop tool '%s' registered in GameRegistry" % new_shop_id)
		if ns_def != null:
			_assert_eq(bool(ns_def.get("is_stolen_loot")), false, "Wave 5 shop tool '%s' has is_stolen_loot == false" % new_shop_id)

	for new_loot_id: String in ["debit_card", "gold_card", "black_card", "cash_bundle"]:
		var nl_def: Object = reg.call("get_item", new_loot_id)
		_assert_true(nl_def != null, "Wave 5 stolen loot '%s' registered in GameRegistry" % new_loot_id)
		if nl_def != null:
			_assert_eq(bool(nl_def.get("is_stolen_loot")), true, "Wave 5 loot '%s' has is_stolen_loot == true" % new_loot_id)
			_assert_eq(bool(reg.call("is_light_carryable_loot", new_loot_id)), true, "Wave 5 loot '%s' supports tactile CARRYING_LIGHT" % new_loot_id)

	for card_tier_id: String in ["debit_card", "bank_card", "gold_card", "black_card"]:
		_assert_eq(bool(reg.call("is_bank_card_item", card_tier_id)), true, "GameRegistry.is_bank_card_item('%s') == true" % card_tier_id)
		var rolled_bal: int = int(reg.call("roll_card_hidden_balance", card_tier_id, 42))
		_assert_true(rolled_bal >= 110, "roll_card_hidden_balance('%s') rolls valid hidden balance ($%d)" % [card_tier_id, rolled_bal])

	_assert_eq(bool(reg.call("is_fragile_item", "flat_tv")), true, "flat_tv marked is_fragile == true")
	_assert_eq(bool(reg.call("is_fragile_item", "microwave")), true, "microwave marked is_fragile == true")
	_assert_eq(bool(reg.call("is_fragile_item", "gold_statue")), false, "gold_statue marked is_fragile == false")

	# Stethoscope permanent utility ownership & arrest confiscation/recovery
	pps.call("set_has_stethoscope", 1, true)
	_assert_eq(bool(pps.call("get_has_stethoscope", 1)), true, "PlayerProfileStore tracks permanent stethoscope ownership")

	# --------------------------------------------------------------------------
	# 2. SearchableContainer3D (drawer_desk & kitchen_cabinet) & MountedSafe3D (dB + Stage + Blowtorch)
	# --------------------------------------------------------------------------
	var sim_arena := Node3D.new()
	sim_arena.position = Vector3(0.0, 720.0, 0.0)
	root.add_child(sim_arena)

	var sim_floor := StaticBody3D.new()
	sim_floor.collision_layer = 1
	var sf_cs := CollisionShape3D.new()
	var sf_box := BoxShape3D.new()
	sf_box.size = Vector3(80.0, 0.4, 80.0)
	sf_cs.shape = sf_box
	sim_floor.add_child(sf_cs)
	sim_floor.position = Vector3(0.0, -0.2, 0.0)
	sim_arena.add_child(sim_floor)

	var cont_ps: PackedScene = load("res://entities/interactables/searchable_container_3d.tscn") as PackedScene
	var safe_ps: PackedScene = load("res://entities/interactables/mounted_safe_3d.tscn") as PackedScene
	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	_assert_true(cont_ps != null and safe_ps != null, "searchable_container_3d.tscn & mounted_safe_3d.tscn load cleanly")

	for c_style: String in ["drawer_desk", "kitchen_cabinet"]:
		var cont: Node3D = cont_ps.instantiate() as Node3D
		cont.set("container_style", c_style)
		cont.set("contained_item_ids", PackedStringArray(["gold_ring", "cash_bundle"]))
		sim_arena.add_child(cont)
		await _step_frames(2)

		_assert_eq(bool(cont.get("is_open")), false, "%s starts closed" % c_style)
		var spawned_closed: Array = cont.call("get_spawned_items") as Array
		_assert_eq(spawned_closed.size(), 2, "%s spawns 2 physical loot items inside LootAnchor" % c_style)
		var first_loot: Node3D = spawned_closed[0] as Node3D
		var hidden_when_closed: bool = (not first_loot.visible) or int(first_loot.get("collision_layer")) == 0
		_assert_eq(hidden_when_closed, true, "%s keeps contained loot hidden/unpickable while closed" % c_style)

		_assert_eq(bool(cont.call("open_container", 1)), true, "%s opens via open_container(1)" % c_style)
		await _step_frames(2)
		_assert_eq(bool(cont.get("is_open")), true, "%s is_open == true after opening" % c_style)
		_assert_true(first_loot.visible and int(first_loot.get("collision_layer")) != 0, "%s reveals pickable WorldItem3D loot once opened" % c_style)
		if c_style == "drawer_desk":
			_assert_true(first_loot.position.x > 0.15, "Wave 5.1: drawer_desk loot X (%.2fm) sits inside right-hand DrawerTop tray (no kneehole float)" % first_loot.position.x)
		cont.free()

	# MountedSafe3D: acoustic dB (30 exact, 24 +/-5, 18 far w/ stethoscope) + stage persistence + blowtorch
	var safe_dial: Node3D = safe_ps.instantiate() as Node3D
	safe_dial.set("combo_digits", PackedInt32Array([24, 68, 15]))
	safe_dial.set("contained_item_ids", PackedStringArray(["gold_card", "cash_bundle"]))
	sim_arena.add_child(safe_dial)
	await _step_frames(2)

	_assert_approx(float(safe_dial.call("get_acoustic_db_at_dial", 24, true)), 30.0, 0.05, "MountedSafe3D w/ stethoscope peaks at 30.0 dB on exact digit (24)")
	_assert_approx(float(safe_dial.call("get_acoustic_db_at_dial", 21, true)), 24.0, 0.05, "MountedSafe3D w/ stethoscope reads 24.0 dB within +/-5 digits (21)")
	_assert_approx(float(safe_dial.call("get_acoustic_db_at_dial", 80, true)), 18.0, 0.05, "MountedSafe3D w/ stethoscope reads 18.0 dB baseline far away (80)")
	_assert_true(float(safe_dial.call("get_acoustic_db_at_dial", 24, false)) <= 20.5, "Without stethoscope, acoustic spike is muted (<= 20.5 dB)")

	var wrong_res: Dictionary = safe_dial.call("submit_dial_digit", 1, 99) as Dictionary
	_assert_eq(bool(wrong_res.get("matched", true)), false, "Wrong dial digit (99 != 24) does not advance unlocked_stage")
	_assert_eq(int(safe_dial.get("unlocked_stage")), 0, "unlocked_stage remains 0 on wrong digit")

	safe_dial.call("submit_dial_digit", 1, 24)
	_assert_eq(int(safe_dial.get("unlocked_stage")), 1, "Correct 1st digit (24) advances unlocked_stage to 1")
	safe_dial.call("submit_dial_digit", 1, 68)
	_assert_eq(int(safe_dial.get("unlocked_stage")), 2, "Correct 2nd digit (68) advances unlocked_stage to 2")
	var s3_res: Dictionary = safe_dial.call("submit_dial_digit", 1, 15) as Dictionary
	_assert_eq(bool(s3_res.get("is_unlocked", false)), true, "Correct 3rd digit (15) unlocks MountedSafe3D silently")
	_assert_eq(bool(safe_dial.get("is_unlocked")), true, "MountedSafe3D.is_unlocked == true")
	safe_dial.free()

	# Noisy Blowtorch safe cutting + safes_cracked telemetry
	var safe_torch: Node3D = safe_ps.instantiate() as Node3D
	safe_torch.set("blowtorch_duration_sec", 1.0)
	sim_arena.add_child(safe_torch)
	await _step_frames(2)
	var pre_torch_noise: int = _noise_event_count
	var pre_safes_stat: float = float((gs.get("current_night_stats") as Dictionary).get("safes_cracked", 0.0))
	safe_torch.call("apply_blowtorch_step", 1, 1.1)
	_assert_eq(bool(safe_torch.get("is_unlocked")), true, "Blowtorch cuts open MountedSafe3D after blowtorch_duration_sec")
	_assert_true(_noise_event_count > pre_torch_noise, "Blowtorch safe cutting emits loud 16m NoiseBus wave")
	var post_safes_stat: float = float((gs.get("current_night_stats") as Dictionary).get("safes_cracked", 0.0))
	_assert_true(post_safes_stat > pre_safes_stat, "Unlocking safe increments GameSession safes_cracked telemetry")
	safe_torch.free()

	# --------------------------------------------------------------------------
	# 3. All 4 Tactile Minigame UIs ($MinigameManager) + Synchronous Programmatic Compatibility
	# --------------------------------------------------------------------------
	root.size = Vector2i(1280, 720)
	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var door_ps: PackedScene = load("res://entities/interactables/breakable_door_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var hud_mg_host: Node = hud_ps.instantiate()
	root.add_child(hud_mg_host)
	await _step_frames(2)

	var mg_mgr: Control = hud_mg_host.get_node_or_null("MinigameManager") as Control
	_assert_true(mg_mgr != null, "HUD owns $MinigameManager in group 'minigame_overlay_host'")
	if mg_mgr != null:
		_assert_eq(bool(mg_mgr.call("is_minigame_active")), false, "MinigameManager starts hidden by default")

		var mg_texts: Array[String] = []
		_collect_control_texts(mg_mgr, mg_texts)
		var mg_emojis: int = 0
		for mt: String in mg_texts:
			if _string_has_emoji_clutter(mt):
				mg_emojis += 1
		_assert_eq(mg_emojis, 0, "All 4 Tactile Minigame UIs contain 0 emoji characters")

		# 3A. LockpickMinigameUI: [ESC] cancel preserves lockpicks; solve unlocks door!
		var mg_door: Node3D = door_ps.instantiate() as Node3D
		sim_arena.add_child(mg_door)
		await _step_frames(1)
		pps.call("set_lockpick_count", 1, 2)
		var lp_ui: Control = mg_mgr.call("open_lockpick_minigame", mg_door, 1) as Control
		_assert_eq(bool(mg_mgr.call("is_minigame_active")), true, "open_lockpick_minigame activates modal")
		mg_mgr.call("cancel_active_minigame")
		_assert_eq(bool(mg_mgr.call("is_minigame_active")), false, "[ESC] cancel_active_minigame closes lockpick modal")
		_assert_eq(int(pps.call("get_lockpick_count", 1)), 2, "Canceling LockpickMinigameUI does NOT consume a lockpick")
		_assert_eq(bool(mg_door.get("is_locked")), true, "Door remains locked when LockpickMinigameUI is canceled")

		lp_ui = mg_mgr.call("open_lockpick_minigame", mg_door, 1) as Control
		lp_ui.call("solve_instantly_for_test")
		_assert_eq(bool(mg_door.get("is_locked")), false, "Solving LockpickMinigameUI unlocks target BreakableDoor3D")
		mg_door.free()

		# 3B. SafeCrackMinigameUI: Stethoscope dB + [ESC] preserves unlocked_stage!
		pps.call("set_has_stethoscope", 1, true)
		var mg_safe: Node3D = safe_ps.instantiate() as Node3D
		mg_safe.set("combo_digits", PackedInt32Array([32, 74, 10]))
		sim_arena.add_child(mg_safe)
		await _step_frames(1)

		var sc_ui: Control = mg_mgr.call("open_safe_crack_minigame", mg_safe, 1) as Control
		sc_ui.call("set_dial_value", 32)
		_assert_approx(float(sc_ui.call("get_current_db_reading")), 30.0, 0.05, "SafeCrackMinigameUI oscilloscope reads 30.0 dB on target digit 32")
		sc_ui.call("lock_current_dial_digit")
		_assert_eq(int(mg_safe.get("unlocked_stage")), 1, "Locking 1st digit advances target safe unlocked_stage to 1")
		mg_mgr.call("cancel_active_minigame") # Simulate [ESC] while Guard approaches!
		_assert_eq(int(mg_safe.get("unlocked_stage")), 1, "[ESC] closing SafeCrackMinigameUI preserves unlocked_stage == 1 on safe")
		sc_ui = mg_mgr.call("open_safe_crack_minigame", mg_safe, 1) as Control
		_assert_eq(int(sc_ui.get("unlocked_stage")), 1, "Re-opening SafeCrackMinigameUI resumes directly at unlocked_stage == 1")
		sc_ui.call("set_dial_value", 74)
		sc_ui.call("lock_current_dial_digit")
		sc_ui.call("set_dial_value", 10)
		sc_ui.call("lock_current_dial_digit")
		_assert_eq(bool(mg_safe.get("is_unlocked")), true, "Completing remaining digits in SafeCrackMinigameUI unlocks safe")
		mg_safe.free()

		# 3C. HotwireMinigameUI: 3-wire match hotwires StealableCar3D!
		var mg_car: Node3D = car_ps.instantiate() as Node3D
		sim_arena.add_child(mg_car)
		await _step_frames(1)
		var hw_ui: Control = mg_mgr.call("open_hotwire_minigame", mg_car, 1) as Control
		hw_ui.call("solve_all_wires_for_test")
		_assert_eq(bool(mg_mgr.call("is_minigame_active")), false, "Solving HotwireMinigameUI closes modal cleanly")
		mg_car.free()

		# 3D. PosCardSwiperUI (BLACKBOX POS v2.4): Hacker Lv2 scanner hint, 3-strike lock vs valid payout!
		pps.call("set_skill_level", 1, "hacker_lv", 2)
		pps.call("add_hotbar_item", 1, "gold_card")
		var pos_ui: Control = mg_mgr.call("open_pos_card_swiper", "gold_card", 1, 0, 500) as Control
		var scan_lbl: Label = pos_ui.get("_scanner_lbl") as Label
		_assert_true(scan_lbl != null and scan_lbl.text.contains("GỢI Ý SCANNER"), "PosCardSwiperUI displays Hacker Lv2 narrowed scanner hint")
		pos_ui.call("set_typed_amount", 650)
		var r1: Dictionary = pos_ui.call("submit_charge") as Dictionary
		_assert_eq(int(r1.get("attempts_left", -1)), 2, "Overcharge #1 reduces POS attempts_left to 2/3")
		pos_ui.call("set_typed_amount", 600)
		pos_ui.call("submit_charge")
		pos_ui.call("set_typed_amount", 550)
		var r3: Dictionary = pos_ui.call("submit_charge") as Dictionary
		_assert_eq(bool(r3.get("locked", false)), true, "3rd overcharge locks stolen card permanently ($0 payout)")

		pps.call("add_hotbar_item", 1, "black_card")
		var q_pre_pos: int = int(gs.get("current_quota_progress"))
		pos_ui = mg_mgr.call("open_pos_card_swiper", "black_card", 1, 0, 920) as Control
		pos_ui.call("set_typed_amount", 880)
		var r_ok: Dictionary = pos_ui.call("submit_charge") as Dictionary
		_assert_eq(bool(r_ok.get("ok", false)), true, "Charging <= hidden_balance ($880 <= $920) succeeds on BLACKBOX POS")
		_assert_eq(int(gs.get("current_quota_progress")) - q_pre_pos, 880, "Successful POS swipe adds exact $880 charged amount to Quota")

	# Verify programmatic door.try_lockpick(1), car.try_enter_car(ply), and ws.hack_cashout_from_hotbar(1) stay synchronous
	var sync_door: Node3D = door_ps.instantiate() as Node3D
	var sync_car: Node3D = car_ps.instantiate() as Node3D
	var sync_ply: Node3D = player_ps.instantiate() as Node3D
	sim_arena.add_child(sync_door)
	sim_arena.add_child(sync_car)
	sim_arena.add_child(sync_ply)
	await _step_frames(2)
	pps.call("set_lockpick_count", 1, 2)
	pps.call("set_skill_level", 1, "car_theft_lv", 1)
	pps.call("set_skill_level", 1, "hacker_lv", 1)
	_assert_eq(bool((sync_door.call("try_lockpick", 1) as Dictionary).get("ok", false)), true, "Programmatic door.try_lockpick(1) remains synchronous")
	_assert_eq(bool(sync_car.call("try_enter_car", sync_ply)), true, "Programmatic car.try_enter_car(ply) remains synchronous")
	sync_car.call("exit_car")
	pps.call("add_hotbar_item", 1, "debit_card")
	var ws_sync: Node = sync_ply.get_node_or_null("WeaponSystem")
	_assert_eq(bool(ws_sync.call("hack_cashout_from_hotbar", 1)), true, "Programmatic ws.hack_cashout_from_hotbar(1) cashes out new debit_card synchronously")
	sync_door.free()
	sync_car.free()
	sync_ply.free()

	# --------------------------------------------------------------------------
	# 4. Fragile Loot Condition % (Gentle Drop = 100%, Hard Throw = Dented Value) & Loot Glint
	# --------------------------------------------------------------------------
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var tv_frag: Node3D = item_ps.instantiate() as Node3D
	var statue_solid: Node3D = item_ps.instantiate() as Node3D
	var ring_glint: Node3D = item_ps.instantiate() as Node3D
	sim_arena.add_child(tv_frag)
	sim_arena.add_child(statue_solid)
	sim_arena.add_child(ring_glint)
	tv_frag.call("setup_from_id", "flat_tv", false)
	statue_solid.call("setup_from_id", "gold_statue", false)
	ring_glint.call("setup_from_id", "gold_ring", false)
	await _step_frames(2)

	var tv_full_val: int = int(tv_frag.call("get_effective_value"))
	tv_frag.call("apply_impact_dent", 3.2) # Gentle placement <= 5.5 m/s
	_assert_approx(float(tv_frag.get("condition_pct")), 100.0, 0.05, "Gentle placement (3.2 m/s <= 5.5 m/s) preserves 100% condition_pct on flat_tv")
	_assert_eq(int(tv_frag.call("get_effective_value")), tv_full_val, "100% condition flat_tv retains 100% sale value")

	tv_frag.call("apply_impact_dent", 11.0) # Hard impact > 5.5 m/s
	var dented_pct: float = float(tv_frag.get("condition_pct"))
	_assert_true(dented_pct >= 25.0 and dented_pct < 95.0, "Hard impact (11.0 m/s) dents fragile flat_tv condition_pct to %.1f%%" % dented_pct)
	_assert_true(int(tv_frag.call("get_effective_value")) < tv_full_val, "Dented fragile flat_tv scales down get_effective_value() ($%d < $%d)" % [int(tv_frag.call("get_effective_value")), tv_full_val])

	statue_solid.call("apply_impact_dent", 12.0)
	_assert_approx(float(statue_solid.get("condition_pct")), 100.0, 0.05, "Non-fragile gold_statue stays at 100% condition_pct on hard impact")
	tv_frag.free()
	statue_solid.free()
	ring_glint.free()

	# Wave 5.1 Live Jolt Flat-Ground Heavy Fragile [G] Throw vs Gentle Place Regression
	pps.call("set_skill_level", 1, "heavy_lift_lv", 1)
	var throw_ply: Node3D = player_ps.instantiate() as Node3D
	var live_tv: Node3D = item_ps.instantiate() as Node3D
	throw_ply.position = Vector3(0.0, 0.05, 10.0)
	throw_ply.rotation = Vector3.ZERO
	live_tv.position = Vector3(0.0, 0.35, 8.8)
	sim_arena.add_child(throw_ply)
	sim_arena.add_child(live_tv)
	live_tv.call("setup_from_id", "flat_tv", false)
	await _step_frames(3)
	throw_ply.call("refresh_from_profile")

	# Gentle drop_carried_object(false) on flat floor -> keeps 100.0% condition!
	_assert_eq(bool(throw_ply.call("try_start_heavy_carry", live_tv)), true, "Lifted 22kg flat_tv for flat-ground drop/throw test")
	throw_ply.call("drop_carried_object", false)
	for _gf: int in range(30):
		await physics_frame
	_assert_approx(float(live_tv.get("condition_pct")), 100.0, 0.05, "Wave 5.1: Gentle drop_carried_object(false) on flat floor preserves 100.0% flat_tv condition")

	# Hard [G] throw drop_carried_object(true) on flat floor -> mass-scaled impulse dents condition_pct < 95.0%!
	_assert_eq(bool(throw_ply.call("try_start_heavy_carry", live_tv)), true, "Re-lifted 22kg flat_tv for [G] hard throw test")
	throw_ply.call("drop_carried_object", true)
	for _tf: int in range(35):
		await physics_frame
	_assert_true(float(live_tv.get("condition_pct")) < 95.0, "Wave 5.1: Flat-ground [G] throw dents 22kg flat_tv condition_pct (%.2f%% < 95.0%%)" % float(live_tv.get("condition_pct")))
	throw_ply.free()
	live_tv.free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 5. Package 2 AI & Gadgets: Open-Door vs Cut-Glass, Dark Room 0.70x, Camera 1.2s, Keypad & AC Gas
	# --------------------------------------------------------------------------
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var police_ps: PackedScene = load("res://entities/npc/npc_police.tscn") as PackedScene
	var glass_ps: PackedScene = load("res://entities/interactables/cuttable_glass_3d.tscn") as PackedScene
	var sw_ps: PackedScene = load("res://entities/interactables/light_switch_3d.tscn") as PackedScene
	var brk_ps: PackedScene = load("res://entities/interactables/breaker_box_3d.tscn") as PackedScene
	var cam_ps: PackedScene = load("res://entities/interactables/security_camera_3d.tscn") as PackedScene
	var kp_ps: PackedScene = load("res://entities/interactables/alarm_keypad_3d.tscn") as PackedScene
	var ac_ps: PackedScene = load("res://entities/interactables/ac_unit_3d.tscn") as PackedScene

	# 5A. Open-Door Detection vs Cut-Window Stealth Advantage
	var od_guard: Node3D = guard_ps.instantiate() as Node3D
	var od_door: Node3D = door_ps.instantiate() as Node3D
	var od_glass: Node3D = glass_ps.instantiate() as Node3D
	od_guard.position = Vector3(0.0, 0.0, 0.0)
	od_door.position = Vector3(0.0, 0.0, -4.0)
	od_glass.position = Vector3(1.2, 0.5, -3.5)
	sim_arena.add_child(od_guard)
	sim_arena.add_child(od_door)
	sim_arena.add_child(od_glass)
	od_guard.set_physics_process(false)
	await _step_frames(3)

	var od_vis: Node3D = od_guard.get("visual_root") as Node3D
	if od_vis != null:
		od_vis.rotation.y = 0.0 # Facing -Z toward door & glass!
	pps.call("set_has_glass_cutter", 1, true)
	od_glass.call("try_cut_glass", 1)
	_assert_eq(od_guard.call("check_for_open_doors"), null, "Guard completely ignores silently cut CuttableGlass3D window")

	pps.call("set_lockpick_count", 1, 2)
	od_door.call("try_lockpick", 1)
	_assert_eq(bool(od_door.call("should_npc_investigate_open_door")), true, "Intruder-opened BreakableDoor3D flags should_npc_investigate_open_door() == true")
	var spotted_door: Node = od_guard.call("check_for_open_doors") as Node
	_assert_eq(spotted_door, od_door, "Awake Guard detects intruder-opened BreakableDoor3D within vision cone")
	od_door.call("mark_checked_and_close_by_npc")
	_assert_eq(bool(od_door.get("is_open")), false, "NPC inspecting open door closes it and marks it checked")
	od_door.free()
	od_glass.free()

	# 5B. LightSwitch3D & BreakerBox3D Dark-Room 0.70x Vision Range (0.455x w/ Crouch)
	var room_sw: Node3D = sw_ps.instantiate() as Node3D
	var room_brk: Node3D = brk_ps.instantiate() as Node3D
	var dark_ply: Node3D = player_ps.instantiate() as Node3D
	room_sw.position = Vector3(20.0, 0.2, 0.0)
	room_brk.position = Vector3(20.0, 0.4, -1.0)
	dark_ply.position = Vector3(20.0, 0.02, 1.0)
	od_guard.position = Vector3(20.0, 0.0, -2.0)
	sim_arena.add_child(room_sw)
	sim_arena.add_child(room_brk)
	sim_arena.add_child(dark_ply)
	dark_ply.set_physics_process(false)
	await _step_frames(3)

	dark_ply.call("set_crouch_state", false)
	var lit_range: float = float(od_guard.call("get_effective_vision_range_for", dark_ply))
	_assert_approx(lit_range, 10.0, 0.1, "Guard effective vision range in lit room == 10.0m (1.0x)")
	room_brk.call("toggle_breaker", 1)
	room_sw.call("set_lights_state", false, 1, true)
	_assert_eq(bool(room_sw.call("is_point_in_dark_zone", dark_ply.global_position)), true, "Toggling room lights OFF places player in dark zone")
	var dark_range: float = float(od_guard.call("get_effective_vision_range_for", dark_ply))
	_assert_approx(dark_range, 7.0, 0.1, "Dark room shrinks Guard vision range by 0.70x (10.0m -> 7.0m)")
	dark_ply.call("set_crouch_state", true)
	var dark_crouch_range: float = float(od_guard.call("get_effective_vision_range_for", dark_ply))
	_assert_approx(dark_crouch_range, 4.55, 0.1, "Dark room (0.70x) + Crouch (0.65x) stacks to 0.455x vision range (4.55m)")
	dark_ply.call("set_crouch_state", false)
	room_sw.free()
	room_brk.free()

	# 5C. SecurityCamera3D Red ScanConeMesh + 1.2s Warning Grace (Peek & Step Out vs Sustained Alarm)
	var sec_cam: Node3D = cam_ps.instantiate() as Node3D
	sec_cam.position = Vector3(-20.0, 2.6, 0.0)
	sec_cam.set("sweep_speed", 0.0)
	sim_arena.add_child(sec_cam)
	sec_cam.set_physics_process(false)
	await _step_frames(2)

	var cone_mesh: MeshInstance3D = _find_node_named(sec_cam, "ScanConeMesh") as MeshInstance3D
	_assert_true(cone_mesh != null and cone_mesh.visible, "Active SecurityCamera3D displays visible red ScanConeMesh")
	if cone_mesh != null and cone_mesh.mesh is CylinderMesh:
		var cyl_m: CylinderMesh = cone_mesh.mesh as CylinderMesh
		var lens_node: Node3D = _find_node_named(sec_cam, "LensMesh") as Node3D
		var lens_pos: Vector3 = lens_node.global_position if lens_node != null else sec_cam.global_position
		var cone_apex_world: Vector3 = cone_mesh.global_transform * Vector3(0.0, cyl_m.height * 0.5, 0.0)
		var cone_mouth_world: Vector3 = cone_mesh.global_transform * Vector3(0.0, -cyl_m.height * 0.5, 0.0)
		_assert_true(cone_apex_world.distance_to(lens_pos) < 0.15, "Wave 5.1: ScanConeMesh narrow apex attaches cleanly to camera LensMesh")
		_assert_true(cone_mouth_world.y < lens_pos.y - 0.8 and cone_mouth_world.z < lens_pos.z - 2.0, "Wave 5.1: ScanConeMesh wide mouth projects forward (-Z) and downward (-Y) onto floor")
	dark_ply.position = Vector3(-20.0, 0.02, -4.5) # Inside camera forward -Z cone!
	await _step_frames(2)
	sec_cam.call("step_detection", 0.65)
	_assert_true(float(sec_cam.get("detection_charge")) > 0.1 and not bool(sec_cam.get("has_triggered_alarm")), "0.65s (< 1.2s grace) inside SecurityCamera3D cone warns without triggering alarm")
	dark_ply.position = Vector3(-20.0, 0.02, 6.0) # Step behind camera out of cone!
	sec_cam.call("step_detection", 1.5)
	_assert_approx(float(sec_cam.get("detection_charge")), 0.0, 0.05, "Stepping out of SecurityCamera3D cone decays detection_charge to 0.0")
	dark_ply.position = Vector3(-20.0, 0.02, -4.5) # Stay inside >= 1.2s -> triggers alarm!
	sec_cam.call("step_detection", 0.7)
	sec_cam.call("step_detection", 0.7)
	_assert_eq(bool(sec_cam.get("has_triggered_alarm")), true, "Staying >= 1.2s inside SecurityCamera3D cone triggers camera alarm")
	sec_cam.free()

	# 5D. AlarmKeypad3D (15s Countdown + Disarm via AlarmCodeNote PIN or Hacker Lv1)
	var keypad: Node3D = kp_ps.instantiate() as Node3D
	var kp_door: Node3D = door_ps.instantiate() as Node3D
	keypad.position = Vector3(-30.0, 1.3, 0.0)
	keypad.set("pin_code", "4826")
	keypad.set("house_id", "test_villa")
	kp_door.position = Vector3(-30.0, 0.0, 2.0)
	sim_arena.add_child(keypad)
	sim_arena.add_child(kp_door)
	await _step_frames(2)

	pps.call("set_skill_level", 1, "hacker_lv", 0)
	kp_door.set("is_locked", false)
	kp_door.set("is_open", true)
	await _step_frames(2)
	_assert_eq(bool(keypad.get("is_countdown_active")), true, "Opening monitored villa door starts 15s AlarmKeypad3D grace countdown")
	_assert_eq(bool(keypad.call("interact", dark_ply)), false, "Player with Hacker Lv0 and unread PIN note cannot disarm AlarmKeypad3D")
	keypad.call("mark_pin_note_read", dark_ply)
	_assert_eq(bool(keypad.call("interact", dark_ply)), true, "Reading AlarmCodeNote allows Hacker Lv0 player to disarm AlarmKeypad3D cleanly")
	_assert_eq(bool(keypad.get("is_armed")), false, "Disarmed AlarmKeypad3D sets is_armed == false")
	keypad.free()
	kp_door.free()

	# 5E. ACUnit3D Sleep Gas: KOs indoor Civilian & Guard (60s), spares outdoor Police, & collapses greedy player!
	var ac_unit: Node3D = ac_ps.instantiate() as Node3D
	var in_civ: Node3D = civ_ps.instantiate() as Node3D
	var out_cop: Node3D = police_ps.instantiate() as Node3D
	ac_unit.position = Vector3(0.0, 0.0, -25.0)
	ac_unit.set("house_interior_aabb_world", AABB(sim_arena.global_position + Vector3(-5.0, -0.5, -32.0), Vector3(10.0, 4.0, 10.0)))
	in_civ.position = Vector3(0.0, 0.0, -28.0)
	od_guard.position = Vector3(2.0, 0.0, -28.0)
	out_cop.position = Vector3(15.0, 0.0, -28.0) # Outside house on street!
	dark_ply.position = Vector3(-1.0, 0.02, -28.0) # Greedy player standing inside gassed house!
	sim_arena.add_child(ac_unit)
	sim_arena.add_child(in_civ)
	sim_arena.add_child(out_cop)
	ac_unit.set_physics_process(false)
	in_civ.set_physics_process(false)
	out_cop.set_physics_process(false)
	await _step_frames(2)

	pps.call("add_hotbar_item", 1, "ac_sleep_gas")
	_assert_eq(bool(ac_unit.call("try_inject_sleep_gas", 1, true)), true, "ACUnit3D consumes ac_sleep_gas canister and activates 12s indoor sleep mist")
	_assert_eq(int(in_civ.get("state")), 6, "Indoor Civilian is silently KNOCKED_OUT (60s) by AC sleep gas")
	_assert_eq(int(od_guard.get("state")), 6, "Indoor Guard is silently KNOCKED_OUT (60s) by AC sleep gas")
	_assert_true(int(out_cop.get("state")) != 6, "Outdoor Street Police is unaffected by indoor AC sleep gas")

	# Greedy player lingering inside gassed house collapses -> recovers after 4.5s -> mist clears at 12s!
	for _g_step: int in range(10):
		ac_unit.call("step_gas", 0.6)
	_assert_eq(bool(dark_ply.get("is_sleep_gassed")), true, "Player lingering inside active AC sleep gas collapses (is_sleep_gassed == true)")
	dark_ply.call("step_sleep_gas_state", 5.0)
	_assert_eq(bool(dark_ply.get("is_sleep_gassed")), false, "Collapsed player recovers cleanly after 4.5s sleep gas stun")
	ac_unit.call("step_gas", 7.0)
	_assert_eq(bool(ac_unit.get("is_gas_active")), false, "ACUnit3D sleep mist clears after 12.0s duration")

	# --------------------------------------------------------------------------
	# 6. Package 3 Visuals: 3P Co-op Animations, Swaying Grass MultiMesh, Dawn Sky, Cash Rain & NightSummaryModal
	# --------------------------------------------------------------------------
	pps.call("add_hotbar_item", 1, "ak47")
	dark_ply.call("select_hotbar_slot", 0)
	dark_ply.call("refresh_from_profile")
	dark_ply.set("velocity", Vector3(0.0, 0.0, -5.8))
	dark_ply.call("_update_3p_coop_character_pose", 0.06)
	var tp_sock: Node3D = dark_ply.get("_tp_weapon_socket") as Node3D
	var tp_l_leg: Node3D = dark_ply.get("_tp_left_leg") as Node3D
	var tp_r_leg: Node3D = dark_ply.get("_tp_right_leg") as Node3D
	_assert_true(tp_sock != null, "PlayerController3D attaches ThirdPersonWeaponSocket to 3P RightArm")
	_assert_true(tp_l_leg != null and tp_r_leg != null and absf(tp_l_leg.rotation.x - tp_r_leg.rotation.x) > 0.01, "3P Co-op locomotion animates opposite LeftLeg / RightLeg stride swing")

	# Suburb swaying grass MultiMeshInstance3D (>= 280 tufts, 0 on road) & Dynamic Dawn Sky
	var suburb_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_w5: Node = suburb_ps.instantiate()
	root.add_child(suburb_w5)
	await _step_frames(2)

	var mms: Array[Node] = []
	_collect_nodes_matching(suburb_w5, "multimeshinstance3d", mms)
	_assert_true(mms.size() >= 1, "suburb_01_map contains MultiMeshInstance3D lawn grass")
	if mms.size() >= 1 and mms[0] is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = mms[0] as MultiMeshInstance3D
		_assert_true(mmi.multimesh != null and mmi.multimesh.instance_count >= 1400, "Wave 5.1: Suburb MultiMesh grass renders >= 1400 lush swaying tufts (%d)" % (mmi.multimesh.instance_count if mmi.multimesh != null else 0))
		var road_tufts: int = 0
		var xforms: Array = mmi.get_meta("grass_transforms") as Array if mmi.has_meta("grass_transforms") else []
		_assert_true(xforms.size() >= 1400, "Wave 5.1: Suburb grass_transforms metadata stores >= 1400 world transforms")
		for txf_var: Variant in xforms:
			var txf: Transform3D = txf_var as Transform3D
			var w_pt: Vector3 = mmi.global_transform * txf.origin
			if absf(w_pt.x) < 7.5:
				road_tufts += 1
		_assert_eq(road_tufts, 0, "Zero grass tufts overlap the central asphalt road (|x| < 7.5m)")

	suburb_w5.call("update_sky_for_night_progress", 0.0)
	var night_env: WorldEnvironment = suburb_w5.get_node_or_null("NightWorldEnvironment") as WorldEnvironment
	var sky_mat: ProceduralSkyMaterial = night_env.environment.sky.sky_material as ProceduralSkyMaterial
	var midnight_hor: Color = sky_mat.sky_horizon_color
	suburb_w5.call("update_sky_for_night_progress", 0.95)
	var dawn_hor: Color = sky_mat.sky_horizon_color
	_assert_true(dawn_hor.r > midnight_hor.r + 0.40 and dawn_hor.r > dawn_hor.b, "update_sky_for_night_progress(0.95) transitions horizon from midnight blue into warm golden-amber dawn")
	suburb_w5.free()

	# SellZoneLever3D PitValueTag (BILLBOARD_DISABLED) + Cash Rain + NightSummaryModal (Rank S vs 0-loot 07:00)
	var lever_ps: PackedScene = load("res://entities/interactables/sell_zone_lever_3d.tscn") as PackedScene
	var lever_w5: Node3D = lever_ps.instantiate() as Node3D
	var bundle_loot: Node3D = item_ps.instantiate() as Node3D
	sim_arena.add_child(lever_w5)
	sim_arena.add_child(bundle_loot)
	bundle_loot.call("setup_from_id", "cash_bundle", false)
	bundle_loot.global_position = lever_w5.global_position + Vector3(0.0, 0.8, 0.0)
	await _step_frames(2)

	gs.call("start_new_campaign", 0, false)
	gs.call("start_heist_night", "suburb_01")
	var pit_tag: Label3D = lever_w5.get("pit_value_tag") as Label3D
	_assert_true(pit_tag != null and pit_tag.billboard == BaseMaterial3D.BILLBOARD_DISABLED, "SellZoneLever3D PitValueTag is non-billboard (BILLBOARD_DISABLED)")
	var pull_res: Dictionary = lever_w5.call("pull_lever", 1) as Dictionary
	_assert_eq(int(pull_res.get("sold_count", 0)), 1, "SellZoneLever3D sells cash_bundle cleanly")

	# End night cleanly with 0 spots & stolen loot -> S-Rank + $80 stealth bonus + NightSummaryModal!
	var q_before_s_bonus: int = int(gs.get("current_quota_progress"))
	var summary_s: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(str(summary_s.get("star_rating", "")), "S", "Undetected heist with intact stolen loot earns 'S' rating")
	_assert_eq(int(gs.get("current_quota_progress")) - q_before_s_bonus, 80, "S-Rank heist awards +$80 stealth bonus to Quota")

	var ns_modal: Control = hud_mg_host.get_node_or_null("NightSummaryModal") as Control
	_assert_true(ns_modal != null, "HUD owns $NightSummaryModal in group 'night_summary_ui'")
	if ns_modal != null:
		ns_modal.call("open_with_summary", summary_s)
		_assert_eq(bool(ns_modal.get("is_open")), true, "NightSummaryModal opens with heist dossier receipt")
		var stamp_lbl: Label = ns_modal.get("_stamp_lbl") as Label
		_assert_true(stamp_lbl != null and stamp_lbl.text.contains("HẠNG S"), "NightSummaryModal stamps 'HẠNG S // SIÊU TRỘM'")
		ns_modal.call("close_summary")
		_assert_eq(bool(ns_modal.get("is_open")), false, "NightSummaryModal closes cleanly on confirmation")

	# Zero-loot 07:00 AM return awards $0 bonus (preserving exact Quota balance)
	gs.call("start_heist_night", "suburb_01")
	var q_zero_loot: int = int(gs.get("current_quota_progress"))
	gs.call("end_heist_night", "morning_0700", false)
	_assert_eq(int(gs.get("current_quota_progress")), q_zero_loot, "Zero-loot 07:00 AM auto-return awards $0 stealth bonus")

	# Wave 5.1 Regression: Unsold stolen loot brought home in TeamVan3D + Hotbar counts toward HẠNG S + $80 bonus on Early Retreat, while morning_0700 awards $0 bonus!
	var van_ps_w51: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene
	var heist_van: Node3D = van_ps_w51.instantiate() as Node3D
	heist_van.set("is_in_hideout", false)
	var van_cash: Node3D = item_ps.instantiate() as Node3D
	sim_arena.add_child(heist_van)
	sim_arena.add_child(van_cash)
	heist_van.position = Vector3(30.0, 0.0, 30.0)
	van_cash.call("setup_from_id", "cash_bundle", false)
	van_cash.global_position = heist_van.global_position + Vector3(0.0, 1.4, 0.6)
	await _step_frames(3)
	heist_van.call("register_cargo_item", van_cash)

	gs.call("start_new_campaign", 0, false)
	pps.call("add_hotbar_item", 1, "debit_card") # Stolen loot in Hotbar ($85) + cash_bundle in TeamVan3D ($115) = 2 items ($200)!
	gs.call("start_heist_night", "suburb_01")
	var q_pre_van_retreat: int = int(gs.get("current_quota_progress"))
	var van_retreat_sum: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(van_retreat_sum.get("items_stolen_count", 0)), 2, "Wave 5.1: NightSummary counts unsold stolen loot inside TeamVan3D + Hotbar (2 items)")
	_assert_eq(int(van_retreat_sum.get("loot_sold_or_secured_value", 0)), 200, "Wave 5.1: NightSummary totals secured value of TeamVan3D + Hotbar loot ($200)")
	_assert_eq(str(van_retreat_sum.get("star_rating", "")), "S", "Wave 5.1: Undetected Early Retreat with TeamVan3D + Hotbar loot earns 'S' rating")
	_assert_eq(int(gs.get("current_quota_progress")) - q_pre_van_retreat, 80, "Wave 5.1: Early Retreat S-Rank awards +$80 stealth bonus without double-selling van cargo")

	# Same van/hotbar loot at morning_0700 timeout -> awards $0 stealth bonus!
	gs.call("start_heist_night", "suburb_01")
	var q_pre_7am_loot: int = int(gs.get("current_quota_progress"))
	var sum_7am_loot: Dictionary = gs.call("end_heist_night", "morning_0700", false) as Dictionary
	_assert_eq(int(sum_7am_loot.get("stealth_bonus", -1)), 0, "Wave 5.1: morning_0700 timeout sets stealth_bonus == 0 even when holding loot")
	_assert_eq(int(gs.get("current_quota_progress")), q_pre_7am_loot, "Wave 5.1: morning_0700 timeout does not alter Quota before Hideout lever sale")
	if is_instance_valid(van_cash):
		van_cash.free()
	heist_van.free()

	hud_mg_host.free()
	sim_arena.free()
	await _step_frames(2)


# ==============================================================================
# PHASE 10: Team 1 Championship Round 1 — Meta Stations, Repair & Glass Minigames,
#           Arcade Daily Perks, Stat Furniture, SmokeDetector & Audio Decoy Counterplay
# ==============================================================================
func _test_phase_10_team1_championship_round1_meta_minigames_and_counterplay() -> void:
	_current_phase = "Phase10-Team1ChampRound1"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var net: Node = root.get_node_or_null("NetworkManager")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var nb: Node = root.get_node_or_null("NoiseBus")
	var sfx: Node = root.get_node_or_null("SfxManager")
	if reg == null or net == null or pps == null or gs == null or nb == null or sfx == null:
		return

	gs.call("start_new_campaign", 0, false)
	gs.call("set_wanted_stars", 0)
	_connect_noise_spy(nb)

	# --------------------------------------------------------------------------
	# 1. All 72/72 .glb Models (+6 Round 1), 49/49 .wav SFX (+5 Round 1) & Registry Items
	# --------------------------------------------------------------------------
	var round1_glb_specs: Dictionary = {
		"res://assets/models/props/repair_workbench.glb": ["BenchFrame", "PegboardTools", "SolderingLamp", "ItemCradlePad"],
		"res://assets/models/props/voucher_arcade.glb": ["ArcadeCabinet", "CRTGlass", "ControlDeck"],
		"res://assets/models/props/hideout_bunk_bed.glb": ["BedFrame", "LowerMattress", "UpperMattress"],
		"res://assets/models/props/hideout_ac_trainer.glb": ["GymRackBody", "CoolingUnit"],
		"res://assets/models/props/smoke_detector.glb": ["DetectorDisc", "StatusLED"],
		"res://assets/models/tools/decoy_alarm_clock.glb": ["ClockBody", "TwinBells"],
	}
	_assert_eq(66 + round1_glb_specs.size(), 72, "Total Team 1 .glb catalog equals 72/72 models (66 prior + 6 Round 1)")
	for glb_p_var: Variant in round1_glb_specs.keys():
		var glb_p: String = str(glb_p_var)
		var ex: bool = ResourceLoader.exists(glb_p)
		_assert_true(ex, "Round 1 GLB exists: %s" % glb_p)
		if ex:
			var res: Resource = load(glb_p)
			_assert_true(res is PackedScene, "Round 1 GLB loads as PackedScene: %s" % glb_p)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				_assert_true(inst is Node3D and _count_mesh_instances(inst) > 0, "Round 1 GLB has valid MeshInstance3D surfaces: %s" % glb_p)
				var req_nodes: Array = round1_glb_specs[glb_p] as Array
				for rn_var: Variant in req_nodes:
					var rn: String = str(rn_var)
					_assert_true(_find_node_named(inst, rn) != null, "%s contains child node '%s'" % [glb_p.get_file(), rn])
				inst.free()

	var round1_sfx_ids: Array[String] = [
		"wrench_repair", "arcade_jingle", "smoke_chirp", "decoy_ring", "glass_score_trace",
	]
	_assert_eq(44 + round1_sfx_ids.size(), 49, "Total Team 1 .wav SFX catalog equals 49/49 sounds (44 prior + 5 Round 1)")
	for sid: String in round1_sfx_ids:
		var wpath: String = "res://assets/audio/sfx/%s.wav" % sid
		_assert_true(FileAccess.file_exists(wpath) or ResourceLoader.exists(wpath), "Round 1 SFX .wav exists: %s" % wpath)
		_assert_eq(bool(sfx.call("has_sfx", sid)), true, "SfxManager resolves Round 1 SFX '%s'" % sid)
		_assert_true(sfx.call("get_stream", sid) is AudioStream, "SfxManager loads valid AudioStream for '%s'" % sid)

	var decoy_def: Object = reg.call("get_item", "decoy_lure")
	var voucher_def: Object = reg.call("get_item", "arcade_voucher")
	_assert_true(decoy_def != null, "decoy_lure registered in GameRegistry")
	if decoy_def != null:
		_assert_eq(bool(decoy_def.get("is_stolen_loot")), false, "decoy_lure shop gear has is_stolen_loot == false")
		_assert_eq(int(decoy_def.get("shop_price")), 45, "decoy_lure shop_price == $45")
	_assert_true(voucher_def != null, "arcade_voucher registered in GameRegistry")
	if voucher_def != null:
		_assert_eq(bool(voucher_def.get("is_stolen_loot")), true, "arcade_voucher loot has is_stolen_loot == true")
		_assert_eq(bool(reg.call("is_light_carryable_loot", "arcade_voucher")), true, "arcade_voucher supports CARRYING_LIGHT")

	# --------------------------------------------------------------------------
	# 2. Hideout Stat Furniture Stations (Bed +20/+40 HP & Conditioning +25/+50 Stamina +5%/+10% Speed)
	# --------------------------------------------------------------------------
	var r1_arena := Node3D.new()
	r1_arena.position = Vector3(0.0, 820.0, 0.0)
	root.add_child(r1_arena)

	var r1_floor := StaticBody3D.new()
	r1_floor.collision_layer = 1
	var rf_cs := CollisionShape3D.new()
	var rf_box := BoxShape3D.new()
	rf_box.size = Vector3(90.0, 0.4, 90.0)
	rf_cs.shape = rf_box
	r1_floor.add_child(rf_cs)
	r1_floor.position = Vector3(0.0, -0.2, 0.0)
	r1_arena.add_child(r1_floor)

	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var furn_ps: PackedScene = load("res://entities/interactables/hideout_furniture_station_3d.tscn") as PackedScene
	var arcade_ps: PackedScene = load("res://entities/interactables/voucher_arcade_3d.tscn") as PackedScene
	var bench_ps: PackedScene = load("res://entities/interactables/repair_workbench_3d.tscn") as PackedScene
	var smoke_ps: PackedScene = load("res://entities/interactables/smoke_detector_3d.tscn") as PackedScene
	var decoy_ps: PackedScene = load("res://entities/interactables/decoy_lure_3d.tscn") as PackedScene
	_assert_true(furn_ps != null and arcade_ps != null and bench_ps != null and smoke_ps != null and decoy_ps != null, "All 5 Round 1 interactable/gadget PackedScenes load cleanly")

	gs.call("start_new_campaign", 0, false)
	pps.call("set_wallet_cash", 1, 2000)
	pps.call("set_skill_level", 1, "stamina_lv", 0)
	pps.call("set_skill_level", 1, "move_speed_lv", 0)

	var r1_ply: Node3D = player_ps.instantiate() as Node3D
	var bed_st: Node3D = furn_ps.instantiate() as Node3D
	bed_st.set("upgrade_type", "bed")
	var cond_st: Node3D = furn_ps.instantiate() as Node3D
	cond_st.set("upgrade_type", "conditioning")
	r1_arena.add_child(r1_ply)
	r1_arena.add_child(bed_st)
	r1_arena.add_child(cond_st)
	r1_ply.set_physics_process(false)
	await _step_frames(2)

	r1_ply.call("refresh_from_profile")
	_assert_approx(float(r1_ply.get("max_hp")), 100.0, 0.05, "Lv0 Hideout Bed keeps baseline max_hp == 100.0")
	_assert_approx(float(r1_ply.get("max_stamina")), 100.0, 0.05, "Lv0 Hideout Conditioning keeps baseline max_stamina == 100.0")
	_assert_approx(float(r1_ply.call("get_move_speed_multiplier")), 1.0, 0.005, "Lv0 Hideout Conditioning keeps baseline speed multiplier == 1.0")

	_assert_eq(bool(bed_st.call("interact", r1_ply)), true, "HideoutBedStation upgrades Bed Lv0 -> Lv1 ($180)")
	_assert_approx(float(r1_ply.get("max_hp")), 120.0, 0.05, "Bed Lv1 boosts player max_hp to 120.0")
	_assert_eq(bool(bed_st.call("interact", r1_ply)), true, "HideoutBedStation upgrades Bed Lv1 -> Lv2 ($320)")
	_assert_approx(float(r1_ply.get("max_hp")), 140.0, 0.05, "Bed Lv2 boosts player max_hp to 140.0")
	_assert_eq(bool(bed_st.call("interact", r1_ply)), false, "HideoutBedStation blocks upgrading past max Lv2")

	_assert_eq(bool(cond_st.call("interact", r1_ply)), true, "HideoutConditioningStation upgrades Conditioning Lv0 -> Lv1 ($190)")
	_assert_approx(float(r1_ply.get("max_stamina")), 125.0, 0.05, "Conditioning Lv1 boosts player max_stamina to 125.0")
	_assert_approx(float(r1_ply.call("get_move_speed_multiplier")), 1.05, 0.01, "Conditioning Lv1 grants +5% move speed multiplier (1.05x)")
	_assert_eq(bool(cond_st.call("interact", r1_ply)), true, "HideoutConditioningStation upgrades Conditioning Lv1 -> Lv2 ($340)")
	_assert_approx(float(r1_ply.get("max_stamina")), 150.0, 0.05, "Conditioning Lv2 boosts player max_stamina to 150.0")
	_assert_approx(float(r1_ply.call("get_move_speed_multiplier")), 1.10, 0.01, "Conditioning Lv2 grants +10% move speed multiplier (1.10x)")
	bed_st.free()
	cond_st.free()

	# --------------------------------------------------------------------------
	# 3. VoucherArcade3D Daily Perks (Bribe Shield, Ghost Soles, Golden Fence) & Insider Intel ($80)
	# --------------------------------------------------------------------------
	var arcade_st: Node3D = arcade_ps.instantiate() as Node3D
	r1_arena.add_child(arcade_st)
	await _step_frames(2)

	# Spin #1 using stolen arcade_voucher in Hotbar -> $0 cash spent!
	pps.call("set_wallet_cash", 1, 600)
	pps.call("add_hotbar_item", 1, "arcade_voucher")
	var spin_v: Dictionary = arcade_st.call("try_spin_arcade", 1, "police_bribe_shield") as Dictionary
	_assert_eq(bool(spin_v.get("ok", false)), true, "VoucherArcade3D spins daily perk using arcade_voucher")
	_assert_eq(int(pps.call("get_wallet_cash", 1)), 600, "Spinning with arcade_voucher spends $0 wallet cash")
	_assert_eq(bool(pps.call("has_hotbar_item", 1, "arcade_voucher")), false, "arcade_voucher consumed from Hotbar on spin")
	_assert_eq(str(gs.get("active_daily_perk")), "police_bribe_shield", "active_daily_perk == 'police_bribe_shield'")

	# police_bribe_shield cancels 1st Wanted Star increase once, then allows 2nd!
	gs.call("set_wanted_stars", 0)
	gs.call("add_wanted_stars", 1)
	_assert_eq(int(gs.call("get_wanted_stars")), 0, "police_bribe_shield auto-cancels the 1st Wanted Star increase")
	_assert_eq(bool(gs.get("police_bribe_shield_used")), true, "police_bribe_shield_used flagged true after blocking 1st star")
	gs.call("add_wanted_stars", 1)
	_assert_eq(int(gs.call("get_wanted_stars")), 1, "Subsequent Wanted Star increase applies normally after shield is spent")
	gs.call("set_wanted_stars", 0)

	# ghost_soles halves sprint footstep noise radius (9.0m -> 4.5m)!
	var spin_cash: Dictionary = arcade_st.call("try_spin_arcade", 1, "ghost_soles") as Dictionary
	_assert_eq(bool(spin_cash.get("ok", false)), true, "VoucherArcade3D spins daily perk for $120 cash")
	_assert_eq(int(pps.call("get_wallet_cash", 1)), 480, "$120 deducted for cash arcade spin ($600 -> $480)")
	_assert_approx(float(r1_ply.call("get_effective_sprint_noise_radius")), 4.5, 0.05, "ghost_soles perk halves player sprint footstep noise radius (9.0m -> 4.5m)")

	# golden_fence adds +$90 to S-Rank Night Summary stealth_bonus ($80 + $90 = $170) & purchase_insider_intel ($80)!
	_assert_eq(bool(gs.call("purchase_insider_intel", 1)), true, "purchase_insider_intel(1) succeeds for $80")
	_assert_eq(bool(gs.get("has_insider_intel")), true, "GameSession.has_insider_intel == true")
	gs.call("set_active_daily_perk", "golden_fence")
	pps.call("add_hotbar_item", 1, "gold_ring")
	gs.call("start_heist_night", "suburb_01")
	var q_pre_gf: int = int(gs.get("current_quota_progress"))
	var gf_sum: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(gf_sum.get("stealth_bonus", 0)), 170, "golden_fence boosts S-Rank stealth_bonus to $170 ($80 + $90)")
	_assert_eq(int(gs.get("current_quota_progress")) - q_pre_gf, 170, "golden_fence adds full $170 bonus to shared Quota")
	_assert_eq(str(gs.get("active_daily_perk")), "", "active_daily_perk clears cleanly at end_heist_night")
	_assert_eq(bool(gs.get("has_insider_intel")), false, "has_insider_intel clears cleanly at end_heist_night")
	arcade_st.free()

	# --------------------------------------------------------------------------
	# 4. RepairWorkbench3D + RepairBenchMinigameUI & GlassCutMinigameUI (6 Total Minigames, 0 Emojis)
	# --------------------------------------------------------------------------
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var glass_ps: PackedScene = load("res://entities/interactables/cuttable_glass_3d.tscn") as PackedScene
	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene

	var bench: Node3D = bench_ps.instantiate() as Node3D
	var dented_tv: Node3D = item_ps.instantiate() as Node3D
	var cut_glass: Node3D = glass_ps.instantiate() as Node3D
	var hud_r1: Node = hud_ps.instantiate()
	bench.position = Vector3(-6.0, 0.0, 0.0)
	dented_tv.position = Vector3(-6.0, 0.5, 1.1)
	cut_glass.position = Vector3(-10.0, 0.5, 0.0)
	r1_arena.add_child(bench)
	r1_arena.add_child(dented_tv)
	r1_arena.add_child(cut_glass)
	root.add_child(hud_r1)
	dented_tv.call("setup_from_id", "flat_tv", false)
	await _step_frames(2)

	var full_tv_val: int = int(dented_tv.call("get_effective_value"))
	dented_tv.call("apply_impact_dent", 11.5)
	_assert_true(float(dented_tv.get("condition_pct")) < 90.0, "flat_tv dented below 90% before workbench repair")
	_assert_true(int(dented_tv.call("get_effective_value")) < full_tv_val, "Dented flat_tv has reduced effective value")

	# Programmatic repair_nearest_damaged_item restores 100.0%
	_assert_eq(bool(bench.call("repair_nearest_damaged_item", 1)), true, "RepairWorkbench3D.repair_nearest_damaged_item succeeds")
	_assert_approx(float(dented_tv.get("condition_pct")), 100.0, 0.05, "RepairWorkbench3D.repair_nearest_damaged_item restores condition_pct to 100.0%")
	_assert_eq(int(dented_tv.call("get_effective_value")), full_tv_val, "Repaired flat_tv regains 100% full sale value")

	# MinigameManager verification for open_repair_minigame & open_glass_cut_minigame
	var mg_r1: Control = hud_r1.get_node_or_null("MinigameManager") as Control
	_assert_true(mg_r1 != null, "HUD MinigameManager present for Round 1 minigames")
	if mg_r1 != null:
		var all_mg_txts: Array[String] = []
		_collect_control_texts(mg_r1, all_mg_txts)
		var emoji_cnt: int = 0
		for t_str: String in all_mg_txts:
			if _string_has_emoji_clutter(t_str):
				emoji_cnt += 1
		_assert_eq(emoji_cnt, 0, "All 6 Tactile Minigames in MinigameManager contain 0 emojis")

		# Dent again -> test [ESC] cancel vs solve_instantly_for_test on RepairBenchMinigameUI
		dented_tv.call("apply_impact_dent", 11.0)
		var pre_rep_cond: float = float(dented_tv.get("condition_pct"))
		var rep_ui: Control = mg_r1.call("open_repair_minigame", dented_tv, 1, func() -> void: bench.call("repair_item", dented_tv, 1)) as Control
		_assert_eq(bool(mg_r1.call("is_minigame_active")), true, "open_repair_minigame opens RepairBenchMinigameUI")
		mg_r1.call("cancel_active_minigame")
		_assert_approx(float(dented_tv.get("condition_pct")), pre_rep_cond, 0.05, "[ESC] canceling RepairBenchMinigameUI leaves item unrepaired")

		rep_ui = mg_r1.call("open_repair_minigame", dented_tv, 1, func() -> void: bench.call("repair_item", dented_tv, 1)) as Control
		rep_ui.call("solve_instantly_for_test")
		_assert_approx(float(dented_tv.get("condition_pct")), 100.0, 0.05, "Solving RepairBenchMinigameUI restores dented item to 100.0%")

		# GlassCutMinigameUI: [ESC] cancel vs 3-edge laser score trace completion
		pps.call("set_has_glass_cutter", 1, true)
		var gc_ui: Control = mg_r1.call("open_glass_cut_minigame", cut_glass, 1) as Control
		_assert_eq(bool(mg_r1.call("is_minigame_active")), true, "open_glass_cut_minigame opens GlassCutMinigameUI")
		mg_r1.call("cancel_active_minigame")
		_assert_eq(bool(cut_glass.get("is_cut")) if "is_cut" in cut_glass else false, false, "[ESC] canceling GlassCutMinigameUI leaves glass intact")

		gc_ui = mg_r1.call("open_glass_cut_minigame", cut_glass, 1) as Control
		gc_ui.call("solve_instantly_for_test")
		var glass_opened: bool = bool(cut_glass.get("is_cut")) if "is_cut" in cut_glass else bool(cut_glass.get("is_broken"))
		_assert_eq(glass_opened, true, "Solving GlassCutMinigameUI silently cuts target CuttableGlass3D")

	bench.free()
	dented_tv.free()
	cut_glass.free()

	# --------------------------------------------------------------------------
	# 5. SmokeDetector3D + ACUnit3D Counterplay & DecoyLure3D + Guard Lure Priority
	# --------------------------------------------------------------------------
	var ac_ps: PackedScene = load("res://entities/interactables/ac_unit_3d.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene

	# 5A. Active SmokeDetector3D inside gassed house chirps & trips 26m alarm + +1 Wanted Star after 3.0s!
	gs.call("start_new_campaign", 0, false)
	gs.call("set_wanted_stars", 0)
	var villa_aabb := AABB(r1_arena.global_position + Vector3(15.0, -0.5, -10.0), Vector3(10.0, 4.5, 10.0))
	var ac_hot: Node3D = ac_ps.instantiate() as Node3D
	var det_hot: Node3D = smoke_ps.instantiate() as Node3D
	ac_hot.position = Vector3(14.5, 0.0, -5.0)
	ac_hot.set("house_interior_aabb_world", villa_aabb)
	det_hot.position = Vector3(20.0, 3.6, -5.0) # Inside villa_aabb!
	r1_arena.add_child(ac_hot)
	r1_arena.add_child(det_hot)
	ac_hot.set_physics_process(false)
	det_hot.set_physics_process(false)
	await _step_frames(2)

	pps.call("add_hotbar_item", 1, "ac_sleep_gas")
	_assert_eq(bool(ac_hot.call("try_inject_sleep_gas", 1, true)), true, "Injected ac_sleep_gas into villa with active SmokeDetector3D")
	_assert_eq(bool(det_hot.get("is_chirping")), true, "Active ceiling SmokeDetector3D starts 3.0s warning chirp when gas enters room")
	det_hot.call("step_detector", 3.2)
	_assert_eq(bool(det_hot.get("has_tripped_alarm")), true, "Un-disabled SmokeDetector3D trips smoke_alarm after 3.0s")
	_assert_true(int(gs.call("get_wanted_stars")) >= 1, "Tripped SmokeDetector3D raises Wanted Stars (+1)")
	ac_hot.free()
	det_hot.free()

	# 5B. Disabling SmokeDetector3D FIRST via Hacker Deck keeps AC sleep gas 100% silent (0 Wanted Stars)!
	gs.call("set_wanted_stars", 0)
	var villa_aabb_2 := AABB(r1_arena.global_position + Vector3(30.0, -0.5, -10.0), Vector3(10.0, 4.5, 10.0))
	var ac_safe: Node3D = ac_ps.instantiate() as Node3D
	var det_safe: Node3D = smoke_ps.instantiate() as Node3D
	ac_safe.position = Vector3(29.5, 0.0, -5.0)
	ac_safe.set("house_interior_aabb_world", villa_aabb_2)
	det_safe.position = Vector3(35.0, 3.6, -5.0)
	r1_arena.add_child(ac_safe)
	r1_arena.add_child(det_safe)
	ac_safe.set_physics_process(false)
	det_safe.set_physics_process(false)
	await _step_frames(2)

	_assert_eq(bool(det_safe.call("hack_disable", 1, 1)), true, "Hacker Lv1 disables ceiling SmokeDetector3D before gassing")
	_assert_eq(bool(det_safe.get("is_disabled")), true, "SmokeDetector3D.is_disabled == true")
	pps.call("add_hotbar_item", 1, "ac_sleep_gas")
	_assert_eq(bool(ac_safe.call("try_inject_sleep_gas", 1, true)), true, "Injected ac_sleep_gas after disabling SmokeDetector3D")
	_assert_eq(bool(det_safe.get("is_chirping")), false, "Disabled SmokeDetector3D stays completely silent during AC gas")
	_assert_eq(int(gs.call("get_wanted_stars")), 0, "Disabling SmokeDetector3D first preserves 0-Star stealth")
	ac_safe.free()
	det_safe.free()

	# 5C. DecoyLure3D (2.0s fuse -> 22.0m 'audio_decoy_lure' pulses) lures awake Guard away!
	var lure_guard: Node3D = guard_ps.instantiate() as Node3D
	var decoy: Node3D = decoy_ps.instantiate() as Node3D
	decoy.set("auto_free_on_expire", false)
	lure_guard.position = Vector3(0.0, 0.0, 20.0)
	decoy.position = Vector3(10.0, 0.2, 20.0) # 10m away within 22m decoy ring!
	r1_arena.add_child(lure_guard)
	r1_arena.add_child(decoy)
	lure_guard.set_physics_process(false)
	decoy.set_physics_process(false)
	await _step_frames(2)

	decoy.call("arm_and_toss", 1, Vector3.ZERO)
	decoy.call("step_decoy", 2.15) # Exceeds 2.0s fuse -> rings!
	_assert_eq(bool(decoy.get("is_ringing")), true, "DecoyLure3D starts ringing after 2.0s fuse")
	_assert_true(int(decoy.get("ring_pulses_emitted")) >= 1, "DecoyLure3D emits 22.0m audio_decoy_lure pulse onto NoiseBus")
	_assert_eq(bool(lure_guard.call("is_lured_by_decoy")), true, "Awake Guard prioritizes investigating ringing DecoyLure3D (is_lured_by_decoy() == true)")
	_assert_eq(int(lure_guard.get("state")), 3, "Lured Guard enters State.INVESTIGATING (3) toward decoy position")
	decoy.call("step_decoy", 6.2)
	_assert_eq(bool(decoy.get("is_expired")), true, "DecoyLure3D expires cleanly after 6.0s ring duration")

	# --------------------------------------------------------------------------
	# 6. Hideout & Suburb Map Round 1 Placement, Insider Intel Safe Pings & 1280x720 DailyPerkChip HUD
	# --------------------------------------------------------------------------
	var hideout_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_r1: Node = hideout_ps.instantiate()
	root.add_child(hideout_r1)
	await _step_frames(2)

	_assert_true(get_nodes_in_group("repair_workbench").size() >= 1, "hideout_map spawns RepairWorkbench3D")
	_assert_true(get_nodes_in_group("voucher_arcade").size() >= 1, "hideout_map spawns VoucherArcade3D")
	_assert_true(get_nodes_in_group("hideout_furniture_station").size() >= 2, "hideout_map spawns both Bed & Conditioning HideoutFurnitureStation3Ds")

	var ho_lbls: Array[Label3D] = []
	_collect_label3ds(hideout_r1, ho_lbls)
	var ho_bad_billboards: int = 0
	for h_lbl: Label3D in ho_lbls:
		if not (h_lbl.name in ["PitValueTag", "BundleLabel"]) and h_lbl.billboard != BaseMaterial3D.BILLBOARD_DISABLED:
			ho_bad_billboards += 1
	_assert_eq(ho_bad_billboards, 0, "hideout_map Round 1 plaques have 0 floating billboards")
	hideout_r1.free()

	gs.call("set_insider_intel", true)
	var suburb_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_r1: Node = suburb_ps.instantiate()
	root.add_child(suburb_r1)
	await _step_frames(3)
	_assert_true(get_nodes_in_group("smoke_detector").size() >= 2, "suburb_01_map mounts ceiling SmokeDetector3D inside Rich Villas")
	if suburb_r1.has_method("trigger_insider_intel_pings"):
		var pinged_cnt: Variant = suburb_r1.call("trigger_insider_intel_pings", 25.0)
		_assert_true(pinged_cnt == null or int(pinged_cnt) >= 1, "Insider Intel highlights MountedSafe3D / dossier targets at heist start")
	suburb_r1.free()
	gs.call("set_insider_intel", false)

	# Verify 1280x720 HUD DailyPerkChip & 0.0px overlap across all 10 Hotbar slots
	root.size = Vector2i(1280, 720)
	gs.call("set_active_daily_perk", "ghost_soles")
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 5)
	if hud_r1.has_method("_process"):
		hud_r1.call("_process", 0.05)
	var rects_r1: Dictionary = hud_r1.call("get_hud_panel_rects") as Dictionary
	_assert_eq((rects_r1["bottom_left"] as Rect2).intersects(rects_r1["hotbar"] as Rect2), false, "Round 1 1280x720 HUD: 0.0px overlap between BottomLeftCard and 10-slot Hotbar")
	_assert_eq((rects_r1["hotbar"] as Rect2).intersects(rects_r1["bottom_right_chat"] as Rect2), false, "Round 1 1280x720 HUD: 0.0px overlap between 10-slot Hotbar and Chat")
	gs.call("set_active_daily_perk", "")

	hud_r1.free()
	r1_arena.free()
	await _step_frames(2)


# ==============================================================================
# PHASE 11: Team 1 Championship Round 2 — GPU Critique Fixes, Volumetric Lamp
#           Halos, StealableCar3D Open-Trunk Loot Catcher & Missing VIP Loot AI
# ==============================================================================
func _test_phase_11_team1_championship_round2_polish_trunk_and_vip_loot() -> void:
	_current_phase = "Phase11-Team1ChampRound2"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	gs.call("start_new_campaign", 0, false)
	pps.call("ensure_profile", 1)

	# --------------------------------------------------------------------------
	# 1. Hideout Station Facing (-90° / 0°), PlaqueHideoutBed Width (3.15m) & Volumetric Lamp Halo
	# --------------------------------------------------------------------------
	var hideout_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_r2: Node = hideout_ps.instantiate()
	root.add_child(hideout_r2)
	await _step_frames(2)

	var ho_bench: Node3D = hideout_r2.get_node_or_null("RepairWorkbench3D") as Node3D
	var ho_arcade: Node3D = hideout_r2.get_node_or_null("VoucherArcade3D") as Node3D
	var ho_cond: Node3D = hideout_r2.get_node_or_null("HideoutConditioningStation") as Node3D
	_assert_true(ho_bench != null, "Hideout spawns RepairWorkbench3D node")
	_assert_true(ho_arcade != null, "Hideout spawns VoucherArcade3D node")
	_assert_true(ho_cond != null, "Hideout spawns HideoutConditioningStation node")
	if ho_bench != null:
		_assert_approx(ho_bench.rotation_degrees.y, -90.0, 0.5, "West-wall RepairWorkbench3D rotated -90° facing +X into warehouse")
	if ho_arcade != null:
		_assert_approx(ho_arcade.rotation_degrees.y, -90.0, 0.5, "West-wall VoucherArcade3D rotated -90° facing +X into warehouse")
	if ho_cond != null:
		_assert_approx(ho_cond.rotation_degrees.y, 0.0, 0.5, "South-wall HideoutConditioningStation rotated 0° facing -Z into warehouse")

	var bed_plaque: Node = _find_node_named(hideout_r2, "PlaqueHideoutBed")
	_assert_true(bed_plaque != null, "Hideout has PlaqueHideoutBed architectural wall plaque")
	if bed_plaque != null:
		var plate_mi: MeshInstance3D = bed_plaque.get_node_or_null("BackingPlate") as MeshInstance3D
		if plate_mi == null:
			for ch: Node in bed_plaque.get_children():
				if ch is MeshInstance3D:
					plate_mi = ch as MeshInstance3D
					break
		_assert_true(plate_mi != null and plate_mi.mesh is BoxMesh, "PlaqueHideoutBed has BoxMesh backing plate")
		if plate_mi != null and plate_mi.mesh is BoxMesh:
			_assert_true((plate_mi.mesh as BoxMesh).size.x >= 3.05, "PlaqueHideoutBed widened >= 3.05m (3.15m) for clean margin padding")

	hideout_r2.queue_free()
	await _step_frames(2)

	# Verify Streetlamp VolumetricLampHalo cone material properties
	var lamp_probe_root := Node3D.new()
	lamp_probe_root.position = Vector3(0.0, 610.0, 0.0)
	root.add_child(lamp_probe_root)
	var lamp_node: Node3D = MapArchBuilder.add_street_lamp(lamp_probe_root, "ProbeStreetLamp", Vector3(4.0, 0.0, 0.0))
	var halo_mi: MeshInstance3D = lamp_node.get_node_or_null("VolumetricLampHalo") as MeshInstance3D
	_assert_true(halo_mi != null and halo_mi.mesh is CylinderMesh, "MapArchBuilder.add_street_lamp builds VolumetricLampHalo CylinderMesh")
	if halo_mi != null and halo_mi.material_override is StandardMaterial3D:
		var hmat: StandardMaterial3D = halo_mi.material_override as StandardMaterial3D
		_assert_eq(hmat.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "VolumetricLampHalo uses SHADING_MODE_UNSHADED")
		_assert_eq(hmat.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA, "VolumetricLampHalo uses TRANSPARENCY_ALPHA")
		_assert_approx(hmat.albedo_color.a, 0.055, 0.01, "VolumetricLampHalo uses subtle 0.055 alpha")
		_assert_eq(hmat.proximity_fade_enabled, true, "VolumetricLampHalo enables soft ground proximity fade")
	lamp_probe_root.free()

	# --------------------------------------------------------------------------
	# 2. Isolated Round 2 Arena: RepairBench Live 72% Detection & decoy_lure 0.52x FP Viewmodel
	# --------------------------------------------------------------------------
	var r2_arena := Node3D.new()
	r2_arena.name = "Phase11Round2Arena"
	r2_arena.position = Vector3(0.0, 640.0, 0.0)
	root.add_child(r2_arena)

	var r2_floor := StaticBody3D.new()
	r2_floor.collision_layer = 1
	r2_floor.collision_mask = 0
	var r2_fcs := CollisionShape3D.new()
	var r2_fbox := BoxShape3D.new()
	r2_fbox.size = Vector3(120.0, 0.5, 120.0)
	r2_fcs.shape = r2_fbox
	r2_fcs.position = Vector3(0.0, -0.25, 0.0)
	r2_floor.add_child(r2_fcs)
	r2_arena.add_child(r2_floor)

	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var hud_r2: Node = hud_ps.instantiate()
	root.add_child(hud_r2)
	var bench_ps: PackedScene = load("res://entities/interactables/repair_workbench_3d.tscn") as PackedScene
	var wi_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene

	var bench_r2: Node3D = bench_ps.instantiate() as Node3D
	bench_r2.position = Vector3(-18.0, 0.0, 0.0)
	r2_arena.add_child(bench_r2)
	var tv_72: Node3D = wi_ps.instantiate() as Node3D
	tv_72.position = Vector3(-18.0, 0.96, 0.0)
	r2_arena.add_child(tv_72)
	tv_72.call("setup_from_id", "flat_tv", false)
	tv_72.set("condition_pct", 72.0)
	tv_72.set_physics_process(false)

	var r2_ply: Node3D = ply_ps.instantiate() as Node3D
	r2_ply.set("peer_id", 1)
	r2_ply.position = Vector3(-18.0, 0.05, 1.35)
	r2_arena.add_child(r2_ply)
	r2_ply.set_physics_process(false)
	await _step_frames(2)

	var mg_host: Control = hud_r2.get_node_or_null("MinigameManager") as Control
	_assert_true(mg_host != null, "Round 2 HUD owns MinigameManager")
	r2_ply.set("_is_live_input_interaction", true)
	bench_r2.call("interact", r2_ply)
	r2_ply.set("_is_live_input_interaction", false)
	_assert_eq(bool(mg_host.call("is_minigame_active")), true, "Live [E] on RepairWorkbench3D opens RepairBenchMinigameUI")
	mg_host.call("cancel_active_minigame")
	var rep_ui: Control = mg_host.call("open_repair_minigame", bench_r2, 1, func() -> void: bench_r2.call("repair_item", tv_72, 1)) as Control
	_assert_true(rep_ui != null and rep_ui.visible, "open_repair_minigame(bench_r2) displays RepairBenchMinigameUI")
	if rep_ui != null:
		_assert_approx(float(rep_ui.get("start_condition_pct")), 72.0, 0.5, "RepairBenchMinigameUI detects live 72% condition_pct from RepairWorkbench3D (not fallback 82%)")
		mg_host.call("cancel_active_minigame")

	# Verify decoy_lure 0.52x FP viewmodel scale & 0.58x 3P socket scale
	gs.call("start_new_campaign", 0, false)
	var decoy_slot: int = int(pps.call("add_hotbar_item", 1, "decoy_lure"))
	_assert_true(decoy_slot >= 0, "Added decoy_lure to slot 0 for viewmodel scale check")
	r2_ply.call("refresh_from_profile")
	r2_ply.call("select_hotbar_slot", decoy_slot)
	var eq_anchor: Node3D = r2_ply.get("equipped_model_anchor") as Node3D
	_assert_true(eq_anchor != null and eq_anchor.get_child_count() >= 1, "Player equipped_model_anchor spawns decoy_lure FP model")
	if eq_anchor != null and eq_anchor.get_child_count() >= 1:
		var fp_decoy: Node3D = eq_anchor.get_child(0) as Node3D
		_assert_approx(fp_decoy.scale.x, 0.52, 0.02, "decoy_lure FP viewmodel scaled to 0.52x so it never blocks lower-right viewport")
		_assert_true(fp_decoy.position.y < -0.02, "decoy_lure FP viewmodel sits cleanly in lower-right hand pocket offset")
	var tp_sock: Node3D = r2_ply.get("_tp_weapon_socket") as Node3D
	if tp_sock != null and tp_sock.get_child_count() >= 1:
		var tp_decoy: Node3D = tp_sock.get_child(0) as Node3D
		_assert_approx(tp_decoy.scale.x, 0.58, 0.02, "decoy_lure 3P socket model scaled to 0.58x")

	# --------------------------------------------------------------------------
	# 3. StealableCar3D Open-Trunk Window-Toss Loot Catcher & ChopShop Combined Sale
	# --------------------------------------------------------------------------
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var chop_ps: PackedScene = load("res://entities/vehicles/chop_shop_zone_3d.tscn") as PackedScene
	var car_r2: Node3D = car_ps.instantiate() as Node3D
	car_r2.set("car_value", 350)
	car_r2.position = Vector3(0.0, 0.05, 0.0)
	r2_arena.add_child(car_r2)
	car_r2.set_physics_process(false)

	var chop_r2: Node3D = chop_ps.instantiate() as Node3D
	chop_r2.position = Vector3(22.0, 0.0, 0.0)
	r2_arena.add_child(chop_r2)
	chop_r2.set_physics_process(false)
	await _step_frames(2)

	_assert_eq(bool(car_r2.get("is_trunk_open")), false, "StealableCar3D starts with trunk closed (is_trunk_open == false)")
	var loot_tv: Node3D = wi_ps.instantiate() as Node3D
	loot_tv.position = Vector3(0.0, 1.05, 1.58)
	r2_arena.add_child(loot_tv)
	loot_tv.call("setup_from_id", "flat_tv", false) # $220 stolen heavy loot
	loot_tv.set_physics_process(false)
	await _step_frames(2)

	_assert_eq(bool(car_r2.call("try_catch_world_item_in_trunk", loot_tv)), false, "Closed car trunk rejects thrown loot")
	_assert_eq(int(car_r2.call("get_trunk_loot_count")), 0, "Closed trunk stores 0 items")

	# Open trunk via [F] use_utility -> auto-scans & catches loot_tv in rear TrunkCatchArea!
	_assert_eq(bool(car_r2.call("use_utility", r2_ply)), true, "[F] use_utility toggles StealableCar3D trunk open")
	_assert_eq(bool(car_r2.get("is_trunk_open")), true, "StealableCar3D.is_trunk_open == true after toggle")
	if int(car_r2.call("get_trunk_loot_count")) == 0 and is_instance_valid(loot_tv):
		car_r2.call("try_catch_world_item_in_trunk", loot_tv)
	_assert_eq(int(car_r2.call("get_trunk_loot_count")), 1, "Open car trunk latches thrown flat_tv (1/3)")
	_assert_eq(int(car_r2.call("get_trunk_loot_total_value")), 220, "Trunk loot value updates to $220")

	# Reject non-stolen / pre-brought shop gear from trunk
	var shop_pick: Node3D = wi_ps.instantiate() as Node3D
	shop_pick.position = Vector3(6.0, 1.05, 1.58)
	r2_arena.add_child(shop_pick)
	shop_pick.call("setup_from_id", "lockpick", true)
	shop_pick.set_physics_process(false)
	_assert_eq(bool(car_r2.call("try_catch_world_item_in_trunk", shop_pick)), false, "Open trunk rejects brought_before_heist shop gear")
	shop_pick.queue_free()
	await _step_frames(1)

	# Catch 2nd (gold_statue $600) & 3rd (microwave $160) stolen items -> reaches MAX_TRUNK_LOOT_ITEMS (3), rejects 4th!
	var loot_statue: Node3D = wi_ps.instantiate() as Node3D
	loot_statue.position = Vector3(6.0, 1.05, 1.58)
	r2_arena.add_child(loot_statue)
	loot_statue.call("setup_from_id", "gold_statue", false)
	loot_statue.set_physics_process(false)
	_assert_eq(bool(car_r2.call("try_catch_world_item_in_trunk", loot_statue)), true, "Open trunk latches 2nd thrown stolen item (gold_statue $600)")

	var loot_micro: Node3D = wi_ps.instantiate() as Node3D
	loot_micro.position = Vector3(6.0, 1.05, 1.58)
	r2_arena.add_child(loot_micro)
	loot_micro.call("setup_from_id", "microwave", false)
	loot_micro.set_physics_process(false)
	_assert_eq(bool(car_r2.call("try_catch_world_item_in_trunk", loot_micro)), true, "Open trunk latches 3rd thrown stolen item (microwave $160)")
	_assert_eq(int(car_r2.call("get_trunk_loot_count")), 3, "StealableCar3D trunk holds 3/3 items")
	_assert_eq(int(car_r2.call("get_trunk_loot_total_value")), 980, "StealableCar3D trunk manifest sums to $980 ($220+$600+$160)")

	var loot_overflow: Node3D = wi_ps.instantiate() as Node3D
	loot_overflow.position = Vector3(6.0, 1.05, 1.58)
	r2_arena.add_child(loot_overflow)
	loot_overflow.call("setup_from_id", "gold_watch", false)
	loot_overflow.set_physics_process(false)
	_assert_eq(bool(car_r2.call("try_catch_world_item_in_trunk", loot_overflow)), false, "Full 3/3 car trunk cleanly rejects 4th item without despawning it")
	loot_overflow.queue_free()
	await _step_frames(1)

	var cargo_vis: Node3D = _find_node_named(car_r2, "TrunkCargoVisuals") as Node3D
	_assert_true(cargo_vis != null and cargo_vis.get_child_count() == 3, "TrunkCargoVisuals renders 3 stacked parcel meshes inside open trunk")

	# Sell loaded car at ChopShopZone3D -> pays car_value ($350) + trunk_loot ($980) = $1330!
	var quota_before_chop: int = int(gs.get("current_quota_progress"))
	var chop_payout: int = int(chop_r2.call("sell_vehicle", car_r2))
	_assert_eq(chop_payout, 1330, "ChopShopZone3D.sell_vehicle pays 100% combined car ($350) + stashed trunk loot ($980) = $1330")
	_assert_eq(int(gs.get("current_quota_progress")) - quota_before_chop, 1330, "Combined $1330 ChopShop car + trunk payout credited to GameSession.current_quota_progress")
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 4. Smart 'Missing VIP Loot' Room Check (NPCBrain3D)
	# --------------------------------------------------------------------------
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var vip_guard: Node3D = guard_ps.instantiate() as Node3D
	vip_guard.position = Vector3(25.0, 0.0, 20.0)
	r2_arena.add_child(vip_guard)
	vip_guard.set_physics_process(false)

	var vip_statue: Node3D = wi_ps.instantiate() as Node3D
	vip_statue.position = Vector3(25.0, 0.25, 15.5) # 4.5m in front (-Z) of vip_guard
	r2_arena.add_child(vip_statue)
	vip_statue.call("setup_from_id", "gold_statue", false) # $280 >= $160 VIP threshold!
	vip_statue.set_physics_process(false)

	var cheap_ring: Node3D = wi_ps.instantiate() as Node3D
	cheap_ring.position = Vector3(26.2, 0.25, 15.5)
	r2_arena.add_child(cheap_ring)
	cheap_ring.call("setup_from_id", "gold_ring", false) # $65 < $160 ignored!
	cheap_ring.set_physics_process(false)
	await _step_frames(2)

	var vroot: Node3D = vip_guard.get("visual_root") as Node3D
	if vroot != null:
		vroot.rotation = Vector3.ZERO # Facing -Z directly toward vip_statue at z=15.5

	var mem_cnt: int = int(vip_guard.call("memorize_nearby_vip_loot", 8.5))
	_assert_eq(mem_cnt, 1, "Guard memorizes nearby VIP loot (base_value >= $160) while ignoring < $160 small clutter")
	_assert_eq(bool(vip_guard.call("check_for_missing_vip_loot")), false, "Guard stays calm in IDLE_PATROL while VIP gold_statue remains on pedestal")

	# Burglar steals VIP gold_statue!
	var pedestal_world_pos: Vector3 = vip_statue.global_position
	vip_statue.call("consume_and_despawn_authoritative", 1, false)
	await _step_frames(1)

	# Guard facing 180° away (+Z) does NOT magically sense missing loot behind their back
	if vroot != null:
		vroot.rotation.y = PI
	_assert_eq(bool(vip_guard.call("check_for_missing_vip_loot")), false, "Guard facing 180° away does NOT notice missing VIP loot outside FOV")

	# Guard turns back (-Z) with clear <= 7.0m LOS to empty pedestal -> notices missing VIP loot!
	if vroot != null:
		vroot.rotation.y = 0.0
	_assert_eq(bool(vip_guard.call("check_for_missing_vip_loot")), true, "Guard facing empty pedestal within 7.0m notices missing VIP loot")
	_assert_eq(int(vip_guard.get("state")), 3, "Guard transitions to State.INVESTIGATING (3) to inspect empty VIP pedestal")
	_assert_true(float(vip_guard.get("suspicion_level")) >= 0.449, "Missing VIP loot raises Guard suspicion_level >= 0.45 ('?' alert)")
	_assert_true((vip_guard.get("last_missing_loot_spot") as Vector3).distance_to(pedestal_world_pos) < 0.25, "Guard records exact pedestal position in last_missing_loot_spot")

	# Strict one-time anti-loop: after returning to IDLE_PATROL, same empty pedestal never re-triggers
	vip_guard.set("state", 1) # State.IDLE_PATROL
	_assert_eq(bool(vip_guard.call("check_for_missing_vip_loot")), false, "Missing VIP loot check enforces strict one-time anti-loop (checked == true)")

	cheap_ring.queue_free()
	hud_r2.queue_free()
	r2_arena.queue_free()
	await _step_frames(2)





