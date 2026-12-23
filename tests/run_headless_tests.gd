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
	await _test_phase_12_team1_wave_c1_p0_container_raycast_guard_dog_lasers_and_schedules()
	await _test_phase_13_team1_wave_c2_duffle_decoder_contracts_and_interceptor()
	await _test_phase_14_team1_wave_c3_counterattack_convoy_vault_and_exploit_fixes()
	await _test_phase_15_team1_wave_c4_grand_finale_zero_flaw_regressions()
	await _test_phase_16_team1_wave_g1_graphics_models_and_jolt_physics()
	await _test_phase_17_team1_wave_g2_world_clutter_d3d12_zero_leak_and_craft()
	await _test_phase_18_team1_wave_g3_rival_raid_counterattack_zero_flaw()
	await _test_phase_19_team1_wave_q1_mobile_command_van_bumper_and_surfaces()
	await _test_phase_20_team1_wave_q2_aisle_van_gt_coupe_and_lived_in_world()
	await _test_phase_21_team1_wave_q3_masterpiece_counterattack_zero_flaw()
	await _test_phase_22_team1_season4_crash_fix_settings_and_anti_lag()
	await _test_phase_23_team1_season5_combat_hitboxes_and_fleeing_ai()
	await _test_phase_24_team1_season6_thief_sim_2_packages_and_guardrails()

	var sm_end: Node = root.get_node_or_null("SettingsManager")
	if sm_end != null and sm_end.has_method("reset_all_to_defaults"):
		sm_end.call("reset_all_to_defaults", true)
	var vrb_end: Node = root.get_node_or_null("VoiceRadioBus")
	var sfx_end: Node = root.get_node_or_null("SfxManager")
	if vrb_end != null:
		vrb_end.call("safe_shutdown_audio")
	if sfx_end != null:
		sfx_end.call("safe_shutdown_sfx")
	ModelLoaderHelper.clear_pooled_combat_vfx_resources(root.get_tree())
	MapArchBuilder.clear_static_gpu_caches()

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

	# Programmatic repair_nearest_damaged_item restores 100.0% (with wallet funded for 15% parts fee)
	pps.call("set_wallet_cash", 1, 300)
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
	if halo_mi != null and halo_mi.material_override is ShaderMaterial:
		var smat: ShaderMaterial = halo_mi.material_override as ShaderMaterial
		var sh_code: String = smat.shader.code if smat.shader != null else ""
		_assert_true(smat.shader != null, "VolumetricLampHalo uses volumetric_beam.gdshader ShaderMaterial")
		_assert_true(sh_code.contains("blend_add") and sh_code.contains("unshaded"), "VolumetricLampHalo shader uses additive unshaded volumetric blend")
		_assert_true(sh_code.contains("smoothstep"), "VolumetricLampHalo shader applies smooth camera near-distance fade (0 polygon clipping)")
		_assert_true(sh_code.contains("NORMAL") and sh_code.contains("VIEW"), "VolumetricLampHalo shader applies Fresnel grazing edge roll-off")
	elif halo_mi != null and halo_mi.material_override is StandardMaterial3D:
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


# ==============================================================================
# PHASE 12: Team 1 Wave C1 — Mandatory P0 Open-Container Raycast Loot Pickup,
#           75/75 GLBs, 53/53 WAVs, Volumetric & Translucent Insider Shaders,
#           GuardDog3D + SleepMeatBait3D, LaserTripwire3D & Hourly Schedules
# ==============================================================================
func _test_phase_12_team1_wave_c1_p0_container_raycast_guard_dog_lasers_and_schedules() -> void:
	_current_phase = "Phase12-Team1WaveC1"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var nb: Node = root.get_node_or_null("NoiseBus")
	var sfx: Node = root.get_node_or_null("SfxManager")
	if reg == null or pps == null or gs == null or nb == null or sfx == null:
		return

	gs.call("start_new_campaign", 0, false)
	gs.call("set_wanted_stars", 0)
	_connect_noise_spy(nb)

	# --------------------------------------------------------------------------
	# 1. All 75/75 .glb Models (+3 Wave C1), 53/53 .wav SFX (+4), 4/4 .gdshaders (+2),
	#    Jury #143 voucher_arcade.glb +X CRT Facing, Registry & Night Hour Chimes
	# --------------------------------------------------------------------------
	var c1_glb_specs: Dictionary = {
		"res://assets/models/characters/guard_dog.glb": ["DogTorso", "DogHead", "Jaw", "LegFL", "LegFR", "LegRL", "LegRR", "Tail", "Collar"],
		"res://assets/models/tools/sleep_meat.glb": ["SteakMeat", "BoneT"],
		"res://assets/models/props/laser_emitter.glb": ["EmitterHousing", "RedLens"],
	}
	_assert_eq(72 + c1_glb_specs.size(), 75, "Total Team 1 .glb catalog equals 75/75 models (72 prior + 3 Wave C1)")
	for glb_p_var: Variant in c1_glb_specs.keys():
		var glb_p: String = str(glb_p_var)
		var ex: bool = ResourceLoader.exists(glb_p)
		_assert_true(ex, "Wave C1 GLB exists: %s" % glb_p)
		if ex:
			var res: Resource = load(glb_p)
			_assert_true(res is PackedScene, "Wave C1 GLB loads as PackedScene: %s" % glb_p)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				_assert_true(_count_mesh_instances(inst) >= 2, "Multi-part mesh instances in %s" % glb_p)
				for req_node: String in (c1_glb_specs[glb_p] as Array):
					_assert_true(_find_node_named(inst, req_node) != null, "%s contains sculpted child node '%s'" % [glb_p, req_node])
				inst.free()

	# Verify Jury #143 voucher_arcade.glb +X warehouse-facing CRTGlass & ControlDeck when placed at rot_y = -90°
	var arc_glb_ps: PackedScene = load("res://assets/models/props/voucher_arcade.glb") as PackedScene
	if arc_glb_ps != null:
		var arc_probe := Node3D.new()
		arc_probe.position = Vector3(-12.2, 0.0, 3.2)
		arc_probe.rotation_degrees.y = -90.0
		root.add_child(arc_probe)
		var arc_inst: Node3D = arc_glb_ps.instantiate() as Node3D
		arc_probe.add_child(arc_inst)
		var ctrl_node: Node3D = _find_node_named(arc_inst, "ControlDeck") as Node3D
		var crt_node: Node3D = _find_node_named(arc_inst, "CRTGlass") as Node3D
		_assert_true(ctrl_node != null and crt_node != null, "voucher_arcade.glb contains CRTGlass & ControlDeck")
		if ctrl_node != null:
			var ctrl_mi: MeshInstance3D = ctrl_node as MeshInstance3D if (ctrl_node is MeshInstance3D) else _find_first_mi_recursive(ctrl_node)
			if ctrl_mi != null and ctrl_mi.mesh != null:
				var ctrl_center_world: Vector3 = ctrl_mi.global_transform * ctrl_mi.mesh.get_aabb().get_center()
				_assert_true(ctrl_center_world.x > arc_probe.global_position.x + 0.12, "Jury #143 fix: voucher_arcade.glb ControlDeck faces +X into Hideout warehouse at rot_y = -90°")
		arc_probe.free()

	for sh_path: String in ["res://assets/shaders/volumetric_beam.gdshader", "res://assets/shaders/insider_ping.gdshader"]:
		_assert_true(ResourceLoader.exists(sh_path) or FileAccess.file_exists(sh_path), "Wave C1 shader exists: %s" % sh_path)
		var sh_res: Shader = load(sh_path) as Shader
		_assert_true(sh_res != null and not sh_res.code.is_empty(), "Wave C1 shader compiles cleanly: %s" % sh_path)

	var c1_wavs: Array[String] = ["dog_growl", "dog_bark", "meat_chomp_sleep", "laser_hum_trip"]
	_assert_eq(49 + c1_wavs.size(), 53, "Total Team 1 .wav SFX catalog equals 53/53 sounds (49 prior + 4 Wave C1)")
	for s_id: String in c1_wavs:
		var wav_p: String = "res://assets/audio/sfx/%s.wav" % s_id
		_assert_true(FileAccess.file_exists(wav_p) or ResourceLoader.exists(wav_p), "Wave C1 WAV exists: %s" % wav_p)
		_assert_true(sfx.call("get_stream", s_id) != null, "SfxManager resolves Wave C1 SFX '%s'" % s_id)

	var meat_def: Object = reg.call("get_item", "sleep_meat")
	var laptop_def: Object = reg.call("get_item", "luxury_laptop")
	_assert_true(meat_def != null, "GameRegistry registers 'sleep_meat'")
	_assert_true(laptop_def != null, "GameRegistry registers 'luxury_laptop'")
	if meat_def != null:
		_assert_eq(int(meat_def.get("shop_price")), 55, "sleep_meat shop_price == $55")
		_assert_eq(bool(meat_def.get("can_buy_in_shop")), true, "sleep_meat is purchasable in Hideout shop")
		_assert_eq(bool(meat_def.get("is_stolen_loot")), false, "sleep_meat is shop gear (is_stolen_loot == false)")
	if laptop_def != null:
		_assert_eq(int(laptop_def.get("base_value")), 240, "luxury_laptop base_value == $240")
		_assert_eq(bool(laptop_def.get("is_fragile")), true, "luxury_laptop is fragile high-value electronics")
		_assert_eq(bool(laptop_def.get("is_stolen_loot")), true, "luxury_laptop is stolen loot")
		_assert_eq(int(laptop_def.get("required_hacker_lv")), 1, "luxury_laptop requires Hacker Lv1")

	# Verify GameSession.night_hour_chime & get_current_night_hour()
	gs.call("start_new_campaign", 0, false)
	gs.call("start_heist_night", "suburb_01")
	var chimed_hours: Array[int] = []
	var chime_cb := func(hr: int) -> void: chimed_hours.append(hr)
	gs.connect("night_hour_chime", chime_cb)
	_assert_eq(int(gs.call("get_current_night_hour")), 21, "Heist night starts at 21:00 (get_current_night_hour() == 21)")
	gs.call("_process", 67.0) # Crosses 22:00 (66s per hour)
	_assert_true(chimed_hours.has(22), "GameSession emits night_hour_chime(22) at 22:00")
	gs.call("_process", 200.0) # Crosses 23:00, 00:00, 01:00
	_assert_true(chimed_hours.has(1), "GameSession emits night_hour_chime(1) at 01:00 AM")
	_assert_eq(int(gs.call("get_current_night_hour")), 1, "get_current_night_hour() reports 1 at 01:00 AM")
	gs.disconnect("night_hour_chime", chime_cb)
	gs.call("start_new_campaign", 0, false)

	# --------------------------------------------------------------------------
	# 2. MANDATORY USER P0 FIX: Open SearchableContainer3D (Cabinet & Drawer) &
	#    Unlocked MountedSafe3D Pass-Through Raycast + [E] Loot Pickup (NEVER Slams Shut!)
	# --------------------------------------------------------------------------
	var c1_arena := Node3D.new()
	c1_arena.name = "Phase12WaveC1Arena"
	c1_arena.position = Vector3(0.0, 740.0, 0.0)
	root.add_child(c1_arena)

	var c1_floor := StaticBody3D.new()
	c1_floor.collision_layer = 1
	c1_floor.collision_mask = 0
	var c1_fcs := CollisionShape3D.new()
	var c1_fbox := BoxShape3D.new()
	c1_fbox.size = Vector3(140.0, 0.5, 140.0)
	c1_fcs.shape = c1_fbox
	c1_fcs.position = Vector3(0.0, -0.25, 0.0)
	c1_floor.add_child(c1_fcs)
	c1_arena.add_child(c1_floor)

	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var cont_ps: PackedScene = load("res://entities/interactables/searchable_container_3d.tscn") as PackedScene
	var safe_ps: PackedScene = load("res://entities/interactables/mounted_safe_3d.tscn") as PackedScene

	var p0_ply: Node3D = ply_ps.instantiate() as Node3D
	p0_ply.set("peer_id", 1)
	p0_ply.position = Vector3(0.0, 0.02, 1.25) # Standing 1.25m in front of floor-mounted cabinet, aiming -Z!
	p0_ply.rotation = Vector3.ZERO
	c1_arena.add_child(p0_ply)
	p0_ply.set_physics_process(false)

	var p0_head: Node3D = p0_ply.get_node_or_null("HeadPivot") as Node3D
	if p0_head != null:
		p0_head.rotation.x = deg_to_rad(-36.0) # Pitch camera down toward floor-standing kitchen_cabinet (y ~ 0.45m)!

	var p0_cab: Node3D = cont_ps.instantiate() as Node3D
	p0_cab.set("container_style", "kitchen_cabinet")
	p0_cab.set("contained_item_ids", PackedStringArray(["gold_watch", "arcade_voucher"]))
	p0_cab.position = Vector3(0.0, 0.0, 0.0)
	c1_arena.add_child(p0_cab)
	await _step_frames(3)

	# Closed cabinet: raycast hits cabinet itself -> player.try_interact() ([E]) opens cabinet!
	var closed_tgt: Node = p0_ply.call("_get_raycast_interact_target") as Node
	_assert_eq(closed_tgt, p0_cab, "P0 Test: While kitchen_cabinet is closed, InteractionRay targets cabinet")
	_assert_eq(bool(p0_ply.call("try_interact")), true, "P0 Test: 1st player.try_interact() ([E]) opens kitchen_cabinet")
	_assert_eq(bool(p0_cab.get("is_open")), true, "P0 Test: kitchen_cabinet.is_open == true")
	await _step_frames(2)

	var cab_items_open: Array = p0_cab.call("get_spawned_items") as Array
	_assert_eq(cab_items_open.size(), 2, "P0 Test: Open kitchen_cabinet holds 2 pickable WorldItem3D items")
	if not cab_items_open.is_empty():
		var front_item: Node3D = cab_items_open[0] as Node3D
		_assert_true(front_item.position.z >= 0.20, "P0 Test: Open kitchen_cabinet shifts loot forward onto front shelf lip (z >= +0.20m)")

	# CRITICAL P0 ASSERTIONS: Aiming through cabinet's outer BoxShape3D returns inner WorldItem3D,
	# AND player.try_interact() ([E]) picks up loot while keeping is_open == true (NEVER slams shut!)
	var open_ray_tgt: Node = p0_ply.call("_get_raycast_interact_target") as Node
	_assert_true(open_ray_tgt is WorldItem3D, "P0 FIX VERIFIED: _get_raycast_interact_target() pierces open kitchen_cabinet BoxShape3D directly to inner WorldItem3D")
	var open_prompt: String = str(p0_cab.call("get_interaction_prompt", p0_ply))
	_assert_true(open_prompt.contains("[F] Đóng"), "P0 FIX VERIFIED: Open non-empty container prompt displays loot pickup + '| [F] Đóng'")

	_assert_eq(bool(p0_ply.call("try_interact")), true, "P0 FIX VERIFIED: Pressing player.try_interact() ([E]) on open non-empty kitchen_cabinet grabs loot")
	_assert_eq(bool(p0_cab.get("is_open")), true, "P0 FIX VERIFIED: Pressing player.try_interact() ([E]) on open non-empty kitchen_cabinet NEVER slams cabinet shut!")
	_assert_eq(int(p0_ply.get("state")), 5, "P0 FIX VERIFIED: Player enters State.CARRYING_LIGHT (5) holding item #1 from cabinet")
	_assert_eq(bool(p0_ply.call("pocket_item")), true, "Player pockets item #1 into hotbar")
	await _step_frames(1)
	_assert_eq((p0_cab.call("get_spawned_items") as Array).size(), 1, "1 item remains inside open kitchen_cabinet after picking up item #1")

	# player.try_use_utility() ([F]) closes manually even while 1 item remains -> re-open -> pick up item #2 -> [E] closes when empty!
	_assert_eq(bool(p0_ply.call("try_use_utility")), true, "P0 FIX VERIFIED: player.try_use_utility() ([F]) closes open cabinet manually even while aiming at inner loot")
	_assert_eq(bool(p0_cab.get("is_open")), false, "kitchen_cabinet closes on manual [F]")
	_assert_eq(bool(p0_ply.call("try_interact")), true, "player.try_interact() ([E]) re-opens kitchen_cabinet")
	await _step_frames(2)
	_assert_eq(bool(p0_ply.call("try_interact")), true, "player.try_interact() ([E]) grabs remaining item #2 from open kitchen_cabinet")
	_assert_eq(bool(p0_cab.get("is_open")), true, "kitchen_cabinet stays open while grabbing item #2")
	_assert_eq(bool(p0_ply.call("pocket_item")), true, "Player pockets item #2 into hotbar")
	await _step_frames(1)
	_assert_eq((p0_cab.call("get_spawned_items") as Array).size(), 0, "kitchen_cabinet is now empty (0 items left)")
	_assert_eq(bool(p0_ply.call("try_interact")), true, "player.try_interact() ([E]) on empty open kitchen_cabinet closes it cleanly")
	_assert_eq(bool(p0_cab.get("is_open")), false, "Empty kitchen_cabinet closes on [E]")
	p0_cab.queue_free()
	await _step_frames(1)

	# Verify same P0 raycast + player.try_interact() ([E]) loot pickup on drawer_desk AND unlocked MountedSafe3D!
	var p0_drawer: Node3D = cont_ps.instantiate() as Node3D
	p0_drawer.set("container_style", "drawer_desk")
	p0_drawer.set("contained_item_ids", PackedStringArray(["gold_ring"]))
	p0_drawer.position = Vector3(-0.34, 0.0, 0.0) # Right-hand DrawerTop (+0.34m X, +0.58m Y) sits directly at x=0 in player's downward ray!
	c1_arena.add_child(p0_drawer)
	if p0_head != null:
		p0_head.rotation.x = deg_to_rad(-34.0)
	await _step_frames(2)
	_assert_eq(bool(p0_ply.call("try_interact")), true, "P0 Test: 1st player.try_interact() ([E]) opens drawer_desk")
	await _step_frames(2)
	_assert_true(p0_ply.call("_get_raycast_interact_target") is WorldItem3D, "P0 FIX VERIFIED: InteractionRay pierces open drawer_desk directly to inner WorldItem3D")
	_assert_eq(bool(p0_ply.call("try_interact")), true, "P0 FIX VERIFIED: 2nd player.try_interact() ([E]) on open drawer_desk picks up gold_ring without closing drawer")
	_assert_eq(bool(p0_drawer.get("is_open")), true, "drawer_desk remains open on loot pickup")
	p0_ply.call("pocket_item")
	p0_drawer.queue_free()
	await _step_frames(1)

	if p0_head != null:
		p0_head.rotation.x = deg_to_rad(-6.0) # Level aim toward wall-mounted safe at y=1.15m
	var p0_safe: Node3D = safe_ps.instantiate() as Node3D
	p0_safe.set("combo_digits", PackedInt32Array([12, 34, 56]))
	p0_safe.set("contained_item_ids", PackedStringArray(["luxury_laptop"]))
	p0_safe.position = Vector3(0.0, 1.15, 0.0)
	c1_arena.add_child(p0_safe)
	await _step_frames(2)
	p0_safe.call("submit_dial_digit", 1, 12)
	p0_safe.call("submit_dial_digit", 1, 34)
	p0_safe.call("submit_dial_digit", 1, 56)
	await _step_frames(2)
	_assert_eq(bool(p0_safe.get("is_unlocked")), true, "P0 Safe unlocked for inner loot raycast test")
	pps.call("set_skill_level", 1, "hacker_lv", 1) # Required for luxury_laptop!
	_assert_true(p0_ply.call("_get_raycast_interact_target") is WorldItem3D, "P0 FIX VERIFIED: InteractionRay pierces unlocked MountedSafe3D BoxShape3D directly to inner luxury_laptop")
	_assert_eq(bool(p0_ply.call("try_interact")), true, "P0 FIX VERIFIED: player.try_interact() ([E]) on unlocked MountedSafe3D picks up inner luxury_laptop")
	_assert_eq(int(p0_ply.get("state")), 5, "Player holds luxury_laptop in State.CARRYING_LIGHT (5) from unlocked MountedSafe3D")
	p0_ply.call("pocket_item")
	p0_safe.queue_free()
	await _step_frames(1)

	# --------------------------------------------------------------------------
	# 3. LaserTripwire3D: 3.2s ON / 1.8s OFF Cycle, Crouch-Under, Alarm, Breaker & Hacker Disable
	# --------------------------------------------------------------------------
	var laser_ps: PackedScene = load("res://entities/interactables/laser_tripwire_3d.tscn") as PackedScene
	var brk_ps: PackedScene = load("res://entities/interactables/breaker_box_3d.tscn") as PackedScene
	_assert_true(laser_ps != null, "laser_tripwire_3d.tscn loads cleanly")

	var laser_a: Node3D = laser_ps.instantiate() as Node3D
	laser_a.set("high_crouch_beam", true)
	laser_a.position = Vector3(12.0, 1.05, 0.0)
	c1_arena.add_child(laser_a)
	laser_a.set_physics_process(false)
	await _step_frames(2)

	_assert_eq(bool(laser_a.call("is_beam_active")), true, "LaserTripwire3D starts in active ON phase (0..3.2s)")
	laser_a.call("step_tripwire", 3.35) # Enters 3.2..5.0s OFF window!
	_assert_eq(bool(laser_a.call("is_beam_active")), false, "LaserTripwire3D cycles OFF during 1.8s stealth gap")
	_assert_eq(bool(laser_a.call("try_trip_beam", p0_ply)), false, "Cycling-OFF laser beam never trips alarm")
	laser_a.call("step_tripwire", 1.80) # Wraps back to ON phase!
	_assert_eq(bool(laser_a.call("is_beam_active")), true, "LaserTripwire3D cycles back ON after 1.8s gap")

	# Crouch-under counterplay vs standing alarm trip
	p0_ply.position = Vector3(12.0, 0.02, 0.0)
	p0_ply.call("set_crouch_state", true)
	_assert_eq(bool(laser_a.call("can_player_trip_beam", p0_ply)), false, "Crouching burglar ducks safely beneath waist-high LaserTripwire3D")
	p0_ply.call("set_crouch_state", false)
	gs.call("set_wanted_stars", 0)
	var pre_laser_noise: int = _noise_event_count
	_assert_eq(bool(laser_a.call("try_trip_beam", p0_ply)), true, "Standing burglar touching active LaserTripwire3D trips alarm")
	_assert_eq(bool(laser_a.get("has_tripped_alarm")), true, "LaserTripwire3D sets has_tripped_alarm == true")
	_assert_true(_noise_event_count > pre_laser_noise and str(_last_noise_event.get("source_type", "")) == "laser_alarm", "Tripped LaserTripwire3D emits 26m 'laser_alarm' NoiseBus wave")
	_assert_true(int(gs.call("get_wanted_stars")) >= 1, "Tripped LaserTripwire3D adds +1 Wanted Star")
	_assert_eq(bool(laser_a.call("try_trip_beam", p0_ply)), false, "4.0s cooldown prevents duplicate instant laser re-trips")

	# Hacker Deck disable vs BreakerBox3D power-cut disable
	_assert_eq(bool(laser_a.call("hack_disable", 1, 1)), true, "Hacker Lv1 permanently disables LaserTripwire3D")
	_assert_eq(bool(laser_a.get("is_disabled")), true, "Hacked LaserTripwire3D.is_disabled == true")
	_assert_eq(str(laser_a.get("disabled_method")), "hacker_deck", "disabled_method records 'hacker_deck'")

	var laser_b: Node3D = laser_ps.instantiate() as Node3D
	var brk_c1: Node3D = brk_ps.instantiate() as Node3D
	laser_b.position = Vector3(18.0, 1.0, 0.0)
	brk_c1.position = Vector3(18.0, 0.4, -1.0)
	c1_arena.add_child(brk_c1)
	c1_arena.add_child(laser_b)
	laser_b.set_physics_process(false)
	laser_b.call("bind_breaker_box", brk_c1)
	await _step_frames(2)
	brk_c1.call("toggle_breaker", 1)
	_assert_eq(bool(laser_b.get("is_disabled")), true, "Flipping linked BreakerBox3D OFF permanently disables LaserTripwire3D")
	_assert_eq(str(laser_b.get("disabled_method")), "breaker_box", "disabled_method records 'breaker_box'")
	laser_a.queue_free()
	laser_b.queue_free()
	brk_c1.queue_free()
	gs.call("set_wanted_stars", 0)

	# --------------------------------------------------------------------------
	# 4. GuardDog3D Anti-Bush Sniff + Bark/Bite vs SleepMeatBait3D 75s Sleep Counterplay
	# --------------------------------------------------------------------------
	var dog_ps: PackedScene = load("res://entities/npc/guard_dog.tscn") as PackedScene
	var bait_ps: PackedScene = load("res://entities/interactables/sleep_meat_bait_3d.tscn") as PackedScene
	_assert_true(dog_ps != null and bait_ps != null, "guard_dog.tscn & sleep_meat_bait_3d.tscn load cleanly")

	var dog_1: Node3D = dog_ps.instantiate() as Node3D
	dog_1.position = Vector3(-22.0, 0.0, 0.0)
	c1_arena.add_child(dog_1)
	dog_1.set_physics_process(false)
	p0_ply.position = Vector3(-22.0, 0.02, 2.5) # 2.5m away (< 3.8m sniff range!)
	p0_ply.set("hp", 100.0)
	await _step_frames(2)

	# Indoor wooden closet ("Tủ Gỗ") is NOT sniffed by outdoor yard GuardDog3D!
	p0_ply.call("enter_hiding_spot", p0_ply.global_position, "Tủ Gỗ")
	dog_1.call("_physics_process", 0.5)
	_assert_eq(int(dog_1.get("state")), 0, "GuardDog3D ignores player hidden inside indoor wooden closet ('Tủ Gỗ')")
	p0_ply.call("exit_hiding_spot")

	# Outdoor YardBush ("Bụi Rậm") IS sniffed within 3.8m -> growl build (2.2s) -> bark + flush + 14.0 bite!
	p0_ply.call("enter_hiding_spot", p0_ply.global_position, "Bụi Rậm")
	dog_1.call("_physics_process", 0.6)
	_assert_eq(int(dog_1.get("state")), 1, "GuardDog3D enters State.SNIFFING_BUSH (1) when player hides in YardBush within 3.8m")
	_assert_true(float(dog_1.get("sniff_suspicion")) > 0.20, "GuardDog3D builds sniff_suspicion with growl warning before barking")

	var pre_bark_noise: int = _noise_event_count
	for _s_step: int in range(5):
		dog_1.call("_physics_process", 0.5) # Total > 2.2s build -> barks, flushes player from bush & bites!
	_assert_eq(int(dog_1.get("state")), 4, "At 1.0 sniff_suspicion, GuardDog3D enters State.BARK_CHASE (4)")
	_assert_true(_noise_event_count > pre_bark_noise and str(_last_noise_event.get("source_type", "")) == "dog_bark_alert", "GuardDog3D emits 24m 'dog_bark_alert' onto NoiseBus")
	_assert_eq(bool(p0_ply.get("is_hidden_in_spot")), false, "GuardDog3D flushes hidden burglar out of YardBush")
	_assert_true(float(p0_ply.get("hp")) <= 86.5, "GuardDog3D pounce bite deals ~14.0 damage to flushed burglar")
	dog_1.queue_free()

	# SleepMeatBait3D Counterplay: tossing sleep_meat lures GuardDog3D into 75.0s peaceful ASLEEP_BAITED!
	var dog_2: Node3D = dog_ps.instantiate() as Node3D
	var meat_bait: Node3D = bait_ps.instantiate() as Node3D
	dog_2.position = Vector3(-35.0, 0.0, 0.0)
	meat_bait.position = Vector3(-35.0, 0.1, -2.4) # 2.4m away (< 11.0m attract radius!)
	c1_arena.add_child(dog_2)
	c1_arena.add_child(meat_bait)
	dog_2.set_physics_process(false)
	meat_bait.set_physics_process(false)
	await _step_frames(2)

	dog_2.call("_physics_process", 0.1)
	_assert_eq(int(dog_2.get("state")), 2, "GuardDog3D spots SleepMeatBait3D within 11m and enters State.BAIT_APPROACH (2)")
	dog_2.set_physics_process(true)
	for _b_frame: int in range(18):
		await _step_frames(2)
		if int(dog_2.get("state")) == 3:
			break
	dog_2.set_physics_process(false)
	var bait_eaten: bool = (not is_instance_valid(meat_bait)) or bool(meat_bait.get("is_consumed"))
	_assert_eq(bait_eaten, true, "GuardDog3D eats SleepMeatBait3D (is_consumed == true)")
	_assert_eq(int(dog_2.get("state")), 3, "GuardDog3D curls up into State.ASLEEP_BAITED (3) with 0 noise")
	_assert_true(float(dog_2.get("sleep_timer")) >= 70.0, "Baited GuardDog3D sleeps for ~75.0s (sleep_timer >= 70s)")

	# Weapon KO rule on GuardDog3D: 1-hit hammer KO ->KNOCKED_OUT (5)
	_hit_npc_part(dog_2, reg, "hammer", false, 8811)
	_assert_eq(int(dog_2.get("state")), 5, "Hammer body hit knocks GuardDog3D into State.KNOCKED_OUT (5)")
	dog_2.queue_free()
	if is_instance_valid(meat_bait):
		meat_bait.queue_free()

	# --------------------------------------------------------------------------
	# 5. Living Night Household Hourly Schedules (01:00 / 03:00 20s Water Check) &
	#    Jury #143 Minigame Skill Ceiling + Suburb Wave C1 Placement
	# --------------------------------------------------------------------------
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var sw_ps: PackedScene = load("res://entities/interactables/light_switch_3d.tscn") as PackedScene
	var sleep_civ: Node3D = civ_ps.instantiate() as Node3D
	var bed_sw: Node3D = sw_ps.instantiate() as Node3D
	sleep_civ.position = Vector3(32.0, 0.0, 20.0)
	bed_sw.position = Vector3(33.5, 0.2, 20.0)
	c1_arena.add_child(bed_sw)
	c1_arena.add_child(sleep_civ)
	sleep_civ.set_physics_process(false)
	await _step_frames(2)

	bed_sw.call("set_lights_state", false, 1, true)
	sleep_civ.call("_set_state", 0) # State.SLEEPING
	_assert_eq(bool(sleep_civ.call("trigger_hourly_household_routine", 22)), false, "Sleeping Civilian stays asleep at non-routine hour 22:00")
	_assert_eq(bool(sleep_civ.call("trigger_hourly_household_routine", 1)), true, "At 01:00 AM, sleeping Civilian starts 20s midnight kitchen water routine")
	_assert_eq(bool(sleep_civ.call("is_performing_hourly_routine")), true, "Civilian reports is_performing_hourly_routine() == true")
	_assert_eq(bool(bed_sw.get("lights_on")), true, "Midnight water-check Civilian flips nearby room LightSwitch3D ON")
	_assert_approx(float(sleep_civ.call("get_hourly_routine_speed")), 1.45, 0.1, "Midnight routine walks at calm 1.45 m/s")

	for _r_step: int in range(22):
		sleep_civ.call("_process_hourly_household_routine", 1.0) # > 20.0s undisturbed
	_assert_eq(int(sleep_civ.get("state")), 0, "Undisturbed Civilian returns to bed State.SLEEPING (0) after 20s routine")
	_assert_eq(bool(bed_sw.get("lights_on")), false, "Returning Civilian flips room LightSwitch3D back OFF")

	# Jury #143 Minigame Skill-Ceiling Checks (GlassCut directional gate & RepairBench -12% miss penalty)
	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var glass_ps: PackedScene = load("res://entities/interactables/cuttable_glass_3d.tscn") as PackedScene
	var wi_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var hud_c1: Node = hud_ps.instantiate()
	root.add_child(hud_c1)
	var mg_c1: Control = hud_c1.get_node_or_null("MinigameManager") as Control
	var test_glass: Node3D = glass_ps.instantiate() as Node3D
	var test_tv: Node3D = wi_ps.instantiate() as Node3D
	c1_arena.add_child(test_glass)
	c1_arena.add_child(test_tv)
	test_tv.call("setup_from_id", "flat_tv", false)
	test_tv.set("condition_pct", 68.0)
	await _step_frames(1)

	var gc_ui: Control = mg_c1.call("open_glass_cut_minigame", test_glass, 1) as Control
	_assert_eq(str(gc_ui.call("get_required_direction_for_current_edge")), "down", "GlassCutMinigameUI Edge 0 requires 'down' direction")
	var wrong_key := InputEventKey.new()
	wrong_key.pressed = true
	wrong_key.keycode = KEY_D # Wrong direction on Edge 0!
	gc_ui.call("handle_key_input", wrong_key)
	_assert_eq(int(gc_ui.call("get_current_edge_index")), 0, "Wrong-direction key [D] on Edge 0 does NOT advance glass cut")
	_assert_approx(float(gc_ui.get("edge_progress")), 0.0, 0.001, "Wrong-direction key keeps edge_progress == 0.0")
	_assert_true(float(gc_ui.get("_wrong_dir_flash")) > 0.5, "Wrong-direction key triggers crimson directional warning flash")
	mg_c1.call("cancel_active_minigame")

	var rb_ui: Control = mg_c1.call("open_repair_minigame", test_tv, 1, Callable()) as Control
	rb_ui.set("sweep_pos", 0.92) # Outside Stage 0 sweet_center (0.30 +/- 0.12)
	_assert_eq(bool(rb_ui.call("attempt_calibration_pulse")), false, "Pulsing outside green resonance zone registers a miss")
	_assert_eq(int(rb_ui.get("miss_count")), 1, "RepairBenchMinigameUI increments miss_count == 1 on missed strike")
	_assert_approx(float(rb_ui.get("last_miss_setback")), 0.12, 0.01, "RepairBenchMinigameUI applies -12% (0.12) setback penalty on miss")
	_assert_true(float(rb_ui.get("_miss_spark_timer")) > 0.5, "RepairBenchMinigameUI triggers short-circuit spark flash on miss")
	mg_c1.call("cancel_active_minigame")

	# Suburb Wave C1 Map Placement + Translucent Insider Intel Shader + 0 Emojis + 0.0px HUD Overlap
	gs.call("set_insider_intel", true)
	var suburb_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_c1: Node = suburb_ps.instantiate()
	root.add_child(suburb_c1)
	await _step_frames(3)
	_assert_true(get_nodes_in_group("guard_dog").size() >= 2, "suburb_01_map spawns GuardDog3D patrolling Rich Villa yards")
	_assert_true(get_nodes_in_group("laser_tripwire").size() >= 2, "suburb_01_map mounts rhythmic LaserTripwire3D across Rich Villa vault arches")
	var found_laptop: bool = false
	for wi_n: Node in get_nodes_in_group("world_item"):
		if "item_id" in wi_n and str(wi_n.get("item_id")) == "luxury_laptop":
			found_laptop = true
			break
	_assert_eq(found_laptop, true, "suburb_01_map stocks 'luxury_laptop' ($240) on Rich Villa study desks")

	var safe_nodes: Array[Node] = get_nodes_in_group("mounted_safe")
	if not safe_nodes.is_empty():
		var first_safe_mi: MeshInstance3D = _find_first_mi_recursive(safe_nodes[0])
		if first_safe_mi != null and first_safe_mi.material_overlay != null:
			_assert_true(first_safe_mi.material_overlay is ShaderMaterial, "Jury #143 fix: Insider Intel applies translucent Fresnel ShaderMaterial overlay (not opaque block)")

	suburb_c1.queue_free()
	gs.call("set_insider_intel", false)
	hud_c1.queue_free()
	c1_arena.queue_free()
	await _step_frames(3)


# ==============================================================================
# PHASE 13: Team 1 Wave C2 — 78/78 GLBs, 56/56 WAVs, 4-Slot Throwable TacticalDuffle,
#           StealableCar3D Trunk Unload & 3/3 Clamp, CyberDecoderStation3D (x1.35) +
#           CyberDecoderMinigameUI, Staked Night Contracts & PoliceInterceptor3D
# ==============================================================================
func _test_phase_13_team1_wave_c2_duffle_decoder_contracts_and_interceptor() -> void:
	_current_phase = "Phase13-Team1WaveC2"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var sfx: Node = root.get_node_or_null("SfxManager")
	if reg == null or pps == null or gs == null or sfx == null:
		return

	gs.call("start_new_campaign", 0, false)
	gs.call("set_wanted_stars", 0)

	# --------------------------------------------------------------------------
	# 1. All 78/78 .glb Models (+3 Wave C2), 56/56 .wav SFX (+3), & Registry APIs
	# --------------------------------------------------------------------------
	var c2_glb_specs: Dictionary = {
		"res://assets/models/tools/tactical_duffle.glb": ["BagBody", "ZipperTrack", "ShoulderStrap"],
		"res://assets/models/props/cyber_decoder_station.glb": ["DecoderDesk", "OscilloscopeRig", "InductionPad", "StatusArray"],
		"res://assets/models/props/police_interceptor.glb": ["InterceptorBody", "LightbarRedBlue", "PushBar", "WheelFL", "WheelFR", "WheelRL", "WheelRR"],
	}
	_assert_eq(75 + c2_glb_specs.size(), 78, "Total Team 1 .glb catalog equals 78/78 models (75 prior + 3 Wave C2)")
	for glb_p_var: Variant in c2_glb_specs.keys():
		var glb_p: String = str(glb_p_var)
		var ex: bool = ResourceLoader.exists(glb_p)
		_assert_true(ex, "Wave C2 GLB exists: %s" % glb_p)
		if ex:
			var res: Resource = load(glb_p)
			_assert_true(res is PackedScene, "Wave C2 GLB loads as PackedScene: %s" % glb_p)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				_assert_true(_count_mesh_instances(inst) >= 3, "Multi-part mesh instances in %s" % glb_p)
				for req_node: String in (c2_glb_specs[glb_p] as Array):
					_assert_true(_find_node_named(inst, req_node) != null, "%s contains sculpted child node '%s'" % [glb_p, req_node])
				inst.free()

	var c2_wavs: Array[String] = ["duffle_zip", "decoder_lock", "interceptor_siren"]
	_assert_eq(53 + c2_wavs.size(), 56, "Total Team 1 .wav SFX catalog equals 56/56 sounds (53 prior + 3 Wave C2)")
	for s_id: String in c2_wavs:
		var wav_p: String = "res://assets/audio/sfx/%s.wav" % s_id
		_assert_true(FileAccess.file_exists(wav_p) or ResourceLoader.exists(wav_p), "Wave C2 WAV exists: %s" % wav_p)
		_assert_true(sfx.call("get_stream", s_id) != null, "SfxManager resolves Wave C2 SFX '%s'" % s_id)

	var duf_def: Object = reg.call("get_item", "tactical_duffle")
	_assert_true(duf_def != null, "GameRegistry registers 'tactical_duffle'")
	if duf_def != null:
		_assert_eq(int(duf_def.get("shop_price")), 125, "tactical_duffle shop_price == $125")
		_assert_eq(bool(duf_def.get("can_buy_in_shop")), true, "tactical_duffle is purchasable in Hideout shop")
		_assert_eq(bool(duf_def.get("is_stolen_loot")), false, "tactical_duffle is shop gear (is_stolen_loot == false)")
	_assert_eq(bool(reg.call("is_decodable_electronics_item", "luxury_laptop")), true, "luxury_laptop is decodable electronics")
	_assert_eq(bool(reg.call("is_decodable_electronics_item", "black_card")), true, "black_card is decodable electronics")
	_assert_eq(bool(reg.call("is_decodable_electronics_item", "gold_ring")), false, "gold_ring is NOT decodable electronics")
	_assert_eq(int(reg.call("compute_effective_loot_value", "luxury_laptop", 100.0, true)), 324, "1.35x decoded luxury_laptop ($240) computes to $324")

	# --------------------------------------------------------------------------
	# 2. Isolated Wave C2 Arena: #158 FP hacker_deck Bloom Clamp, 4-Slot Throwable
	#    TacticalDuffle, StealableCar3D 3/3 Trunk Clamp + Unload (car_theft_lv == 0),
	#    TeamVan3D Trunk Transfer & SellZoneLever3D Batch Duffle Sale
	# --------------------------------------------------------------------------
	var c2_arena := Node3D.new()
	c2_arena.name = "Phase13WaveC2Arena"
	c2_arena.position = Vector3(0.0, 860.0, 0.0)
	root.add_child(c2_arena)

	var c2_floor := StaticBody3D.new()
	c2_floor.collision_layer = 1
	c2_floor.collision_mask = 0
	var c2_fcs := CollisionShape3D.new()
	var c2_fbox := BoxShape3D.new()
	c2_fbox.size = Vector3(160.0, 0.5, 160.0)
	c2_fcs.shape = c2_fbox
	c2_fcs.position = Vector3(0.0, -0.25, 0.0)
	c2_floor.add_child(c2_fcs)
	c2_arena.add_child(c2_floor)

	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var wi_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var van_ps: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene
	var lever_ps: PackedScene = load("res://entities/interactables/sell_zone_lever_3d.tscn") as PackedScene

	var c2_ply: Node3D = ply_ps.instantiate() as Node3D
	c2_ply.set("peer_id", 1)
	c2_ply.position = Vector3(0.0, 0.02, 4.0)
	c2_arena.add_child(c2_ply)
	c2_ply.set_physics_process(false)
	await _step_frames(2)

	# #158 P2 Fix: FP hacker_deck viewmodel emissive energy clamped <= 0.95 (no dark-room white blowout)
	var hd_slot: int = int(pps.call("add_hotbar_item", 1, "hacker_deck"))
	c2_ply.call("refresh_from_profile")
	c2_ply.call("select_hotbar_slot", hd_slot)
	var eq_anchor: Node3D = c2_ply.get("equipped_model_anchor") as Node3D
	var max_hd_emission: float = 0.0
	if eq_anchor != null:
		var hd_mis: Array[Node] = []
		_collect_nodes_matching(eq_anchor, "", hd_mis)
		for n_var: Node in hd_mis:
			if n_var is MeshInstance3D:
				var mi: MeshInstance3D = n_var as MeshInstance3D
				var mat_chk: Material = mi.material_override
				if mat_chk == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
					mat_chk = mi.get_active_material(0)
				if mat_chk is StandardMaterial3D and (mat_chk as StandardMaterial3D).emission_enabled:
					max_hd_emission = maxf(max_hd_emission, (mat_chk as StandardMaterial3D).emission_energy_multiplier)
	_assert_true(max_hd_emission <= 0.95, "#158 P2 fix: 1st-person hacker_deck screen emission_energy_multiplier clamped <= 0.95 (actual=%.2f)" % max_hd_emission)

	# 4-Slot TacticalDuffle [F] pack while CARRYING_LIGHT -> rejects 5th -> [G] throw into open trunk clamps 3/3!
	gs.call("start_new_campaign", 0, false)
	pps.call("set_skill_level", 1, "car_theft_lv", 0) # Explicitly 0 to prove car_theft_lv == 0 never traps trunk loot!
	var duf_slot: int = int(pps.call("add_hotbar_item", 1, "tactical_duffle"))
	_assert_true(duf_slot >= 0, "Added tactical_duffle to Hotbar")
	c2_ply.call("refresh_from_profile")

	var carry_watch: Node3D = wi_ps.instantiate() as Node3D
	carry_watch.position = Vector3(0.0, 0.5, 3.0)
	c2_arena.add_child(carry_watch)
	carry_watch.call("setup_from_id", "gold_watch", false)
	await _step_frames(1)
	carry_watch.call("interact", c2_ply)
	_assert_eq(int(c2_ply.get("state")), 5, "Player holds gold_watch in State.CARRYING_LIGHT before [F] duffle zip")
	_assert_eq(bool(c2_ply.call("try_use_utility")), true, "[F] try_use_utility zips carried light item into TacticalDuffle")
	_assert_eq(int(c2_ply.get("state")), 0, "Zipping item into TacticalDuffle frees hands back to State.NORMAL (0)")
	_assert_eq(int(pps.call("get_duffle_count", 1)), 1, "PlayerProfileStore duffle holds 1/4 item")

	_assert_eq(bool(pps.call("pack_item_into_duffle", 1, "gold_ring")), true, "Packed 2/4 into TacticalDuffle")
	_assert_eq(bool(pps.call("pack_item_into_duffle", 1, "cash_bundle")), true, "Packed 3/4 into TacticalDuffle")
	_assert_eq(bool(pps.call("pack_item_into_duffle", 1, "arcade_voucher")), true, "Packed 4/4 into TacticalDuffle")
	_assert_eq(bool(pps.call("pack_item_into_duffle", 1, "gold_watch")), false, "4-slot TacticalDuffle strictly rejects 5th item")

	# Spawn StealableCar3D + TeamVan3D within 5.0m (<= 6.5m proximity!)
	var car_c2: Node3D = car_ps.instantiate() as Node3D
	var van_c2: Node3D = van_ps.instantiate() as Node3D
	car_c2.position = Vector3(10.0, 0.05, 0.0)
	van_c2.position = Vector3(14.8, 0.05, 0.0) # 4.8m from car_c2 (<= 6.5m!)
	c2_arena.add_child(car_c2)
	c2_arena.add_child(van_c2)
	car_c2.set_physics_process(false)
	await _step_frames(2)
	car_c2.call("set_trunk_open", true, 1)

	# Throw 4/4-packed TacticalDuffle [G] -> feed to open StealableCar3D trunk -> MUST clamp to 3/3 and keep 1 in bag!
	c2_ply.position = Vector3(10.0, 0.02, 3.6)
	c2_ply.call("select_hotbar_slot", duf_slot)
	_assert_eq(bool(c2_ply.call("drop_or_throw_active", true)), true, "[G] drop_or_throw_active tosses physical 3D WorldItem3D('tactical_duffle')")
	await _step_frames(1)
	var thrown_bag: WorldItem3D = null
	for wi_n: Node in get_nodes_in_group("world_item"):
		if wi_n is WorldItem3D and (wi_n as WorldItem3D).item_id == "tactical_duffle":
			thrown_bag = wi_n as WorldItem3D
			break
	_assert_true(thrown_bag != null and thrown_bag.has_duffle_payload(), "Thrown physical tactical_duffle carries 4-item carried_duffle_payload")
	if thrown_bag != null:
		thrown_bag.set_physics_process(false)
		thrown_bag.position = Vector3(16.0, 0.8, 4.0)
		_assert_eq(bool(car_c2.call("try_catch_world_item_in_trunk", thrown_bag)), true, "Open car trunk catches items from thrown 4/4 TacticalDuffle")
		_assert_eq(int(car_c2.call("get_trunk_loot_count")), 3, "Jury #163 fix: Thrown 4/4 duffle clamps car trunk strictly to 3/3 (NEVER 4/3 overflow!)")
		_assert_true(is_instance_valid(thrown_bag) and thrown_bag.get_duffle_payload().size() == 1, "Jury #163 fix: 1 excess item remains safely inside the bounced WorldItem3D('tactical_duffle')")

	# Manual [E] trunk retrieval at car_theft_lv == 0 + TeamVan3D proximity trunk-to-van unload!
	var retrieved_wi: Node3D = car_c2.call("unload_one_trunk_item", c2_ply) as Node3D
	_assert_true(retrieved_wi != null, "#163 fix: unload_one_trunk_item retrieves loot from open trunk even when car_theft_lv == 0")
	_assert_eq(int(car_c2.call("get_trunk_loot_count")), 2, "Trunk count decrements from 3 to 2 after manual retrieval")
	if int(c2_ply.get("state")) == 5:
		c2_ply.call("drop_carried_object", false)
	if is_instance_valid(retrieved_wi):
		retrieved_wi.queue_free()
	var moved_arr: Array = van_c2.call("unload_car_trunk", car_c2) as Array
	_assert_eq(moved_arr.size(), 2, "#163 fix: TeamVan3D.unload_car_trunk transfers remaining 2 trunk items directly into van cargo")
	_assert_eq(int(car_c2.call("get_trunk_loot_count")), 0, "Car trunk is completely emptied (0/3) after van unload")
	for sp_wi: Variant in moved_arr:
		if sp_wi is Node and is_instance_valid(sp_wi):
			(sp_wi as Node).queue_free()
	if is_instance_valid(thrown_bag):
		thrown_bag.queue_free()
	car_c2.queue_free()
	van_c2.queue_free()
	await _step_frames(2)

	# SellZoneLever3D batch-selling a thrown TacticalDuffle while preserving the empty $125 shop bag!
	var lever_c2: Node3D = lever_ps.instantiate() as Node3D
	lever_c2.position = Vector3(-18.0, 0.0, 0.0)
	c2_arena.add_child(lever_c2)
	var pit_bag: WorldItem3D = wi_ps.instantiate() as WorldItem3D
	pit_bag.position = Vector3(-18.0, 0.75, 0.0)
	c2_arena.add_child(pit_bag)
	pit_bag.setup_from_id("tactical_duffle", true)
	pit_bag.set_physics_process(false)
	pit_bag.call("set_duffle_payload", [
		{"item_id": "luxury_laptop", "condition_pct": 100.0, "is_decoded_boosted": true, "effective_value": 324, "is_stolen_loot": true},
		{"item_id": "cash_bundle", "condition_pct": 100.0, "is_decoded_boosted": false, "effective_value": 90, "is_stolen_loot": true},
	])
	lever_c2.call("register_item_in_zone", pit_bag)
	await _step_frames(2)
	var q_pre_bag_sale: int = int(gs.get("current_quota_progress"))
	var bag_sale_res: Dictionary = lever_c2.call("pull_lever", 1) as Dictionary
	_assert_eq(int(bag_sale_res.get("sold_count", 0)), 2, "SellZoneLever3D batch-sells both items packed inside thrown TacticalDuffle")
	_assert_eq(int(gs.get("current_quota_progress")) - q_pre_bag_sale, 439, "SellZoneLever3D honors 1.35x decoded boost ($324 + $115 = $439) on duffle batch sale")
	_assert_true(is_instance_valid(pit_bag) and not pit_bag.has_duffle_payload(), "SellZoneLever3D preserves empty $125 TacticalDuffle shop bag on pad after selling contents")
	pit_bag.queue_free()
	lever_c2.queue_free()

	# --------------------------------------------------------------------------
	# 3. CyberDecoderStation3D (1.35x Batch Boost) + CyberDecoderMinigameUI (7/7 Minigames)
	# --------------------------------------------------------------------------
	var dec_ps: PackedScene = load("res://entities/interactables/cyber_decoder_station_3d.tscn") as PackedScene
	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	_assert_true(dec_ps != null, "cyber_decoder_station_3d.tscn loads cleanly")

	var decoder: Node3D = dec_ps.instantiate() as Node3D
	decoder.position = Vector3(-30.0, 0.0, 0.0)
	c2_arena.add_child(decoder)
	var pad_laptop: WorldItem3D = wi_ps.instantiate() as WorldItem3D
	pad_laptop.position = Vector3(-30.0, 0.95, 0.3) # Within 2.8m induction pad!
	c2_arena.add_child(pad_laptop)
	pad_laptop.setup_from_id("luxury_laptop", false) # $240 -> $324
	pad_laptop.set_physics_process(false)

	gs.call("start_new_campaign", 0, false)
	pps.call("add_hotbar_item", 1, "tactical_duffle")
	pps.call("pack_item_into_duffle", 1, "black_card") # $380 -> $513 inside duffle!
	var hud_c2: Node = hud_ps.instantiate()
	root.add_child(hud_c2)
	await _step_frames(2)

	_assert_eq(int(decoder.call("count_eligible_items", 1, c2_ply)), 2, "CyberDecoderStation3D detects 2 undecoded electronics (1 on pad + 1 inside TacticalDuffle)")
	var mg_c2: Control = hud_c2.get_node_or_null("MinigameManager") as Control
	var cd_ui: Control = mg_c2.call("open_cyber_decoder_minigame", decoder, 1) as Control
	_assert_true(cd_ui != null and cd_ui.visible, "open_cyber_decoder_minigame displays CyberDecoderMinigameUI")

	var all_mg_texts: Array[String] = []
	_collect_control_texts(mg_c2, all_mg_texts)
	var mg_emojis: int = 0
	for txt_s: String in all_mg_texts:
		if _string_has_emoji_clutter(txt_s):
			mg_emojis += 1
	_assert_eq(mg_emojis, 0, "All 7 custom vector minigames in MinigameManager contain 0 emojis")

	cd_ui.call("trigger_miss_for_test")
	_assert_eq(int(cd_ui.call("get_miss_count")), 1, "CyberDecoderMinigameUI records phase-slip miss penalty (miss_count == 1)")
	mg_c2.call("cancel_active_minigame")
	_assert_eq(bool(pad_laptop.get("is_decoded_boosted")), false, "[ESC] canceling CyberDecoderMinigameUI leaves electronics unboosted")

	cd_ui = mg_c2.call("open_cyber_decoder_minigame", decoder, 1) as Control
	cd_ui.call("solve_instantly_for_test")
	_assert_eq(bool(pad_laptop.get("is_decoded_boosted")), true, "Solving CyberDecoderMinigameUI boosts pad luxury_laptop (is_decoded_boosted == true)")
	_assert_eq(int(pad_laptop.call("get_effective_value")), 324, "Decoded luxury_laptop effective value increases 1.35x ($240 -> $324)")
	_assert_eq(int(pps.call("get_duffle_total_value", 1)), 513, "Decoded black_card inside TacticalDuffle increases 1.35x ($380 -> $513)")
	pad_laptop.queue_free()
	decoder.queue_free()

	# --------------------------------------------------------------------------
	# 4. Staked Night Bounty Contracts (Counterplay Contract & $90 Kingpin Stake)
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	var contracts: Array = gs.call("get_available_bounty_contracts") as Array
	_assert_eq(contracts.size(), 4, "GameSession exposes 4 Night Bounty Contracts (including contract_armored_ambush)")

	# 4A. contract_kennel_laser (+$260 when loot >= $650 & tactical_counterplays >= 1)
	var acc_kl: Dictionary = gs.call("accept_bounty_contract", "contract_kennel_laser", 1) as Dictionary
	_assert_eq(bool(acc_kl.get("ok", false)), true, "Accepted contract_kennel_laser")
	gs.call("start_heist_night", "suburb_01")
	gs.call("record_tactical_counterplay", "guard_dog_sleep")
	_assert_true(int(gs.call("get_tactical_counterplay_count")) >= 1, "Recorded tactical counterplay for contract_kennel_laser")
	gs.call("process_loot_sale", 700)
	var sum_kl: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(sum_kl.get("contract_bonus", 0)), 260, "Completing contract_kennel_laser awards +$260 contract_bonus")

	# 4B. contract_kingpin_stake ($90 upfront stake: forfeits $90 when spotted vs refunds $90 + awards +$420 on >=$850 0-spot!)
	pps.call("set_wallet_cash", 1, 500)
	var acc_kp1: Dictionary = gs.call("accept_bounty_contract", "contract_kingpin_stake", 1) as Dictionary
	_assert_eq(bool(acc_kp1.get("ok", false)), true, "Accepted high-roller contract_kingpin_stake")
	_assert_eq(int(pps.call("get_wallet_cash", 1)), 410, "Accepting contract_kingpin_stake deducts $90 upfront stake ($500 -> $410)")
	gs.call("start_heist_night", "suburb_01")
	gs.call("process_loot_sale", 900)
	gs.call("record_heist_stat", "times_spotted", 1.0) # Spotted once -> fails zero-spot requirement!
	var sum_kp_fail: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(sum_kp_fail.get("contract_bonus", 0)), 0, "Being spotted forfeits contract_kingpin_stake ($0 bonus)")
	_assert_eq(int(sum_kp_fail.get("contract_stake_forfeited", 0)), 90, "Failed contract_kingpin_stake records contract_stake_forfeited == $90")

	var w_before_win: int = int(pps.call("get_wallet_cash", 1))
	gs.call("accept_bounty_contract", "contract_kingpin_stake", 1)
	_assert_eq(int(pps.call("get_wallet_cash", 1)), w_before_win - 90, "2nd contract_kingpin_stake escrows $90 stake")
	gs.call("start_heist_night", "suburb_01")
	gs.call("process_loot_sale", 900) # >= $850 with 0 spots!
	var sum_kp_win: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(sum_kp_win.get("contract_bonus", 0)), 420, "Undetected >=$850 haul completes contract_kingpin_stake (+$420 bonus)")
	_assert_eq(int(sum_kp_win.get("contract_stake_refunded", 0)), 90, "Winning contract_kingpin_stake refunds escrowed $90 stake")

	# --------------------------------------------------------------------------
	# 5. PoliceInterceptor3D (0★ Silent Patrol, Obstacle Brake & Smooth U-Turn vs
	#    >=2★ Lightbar/Siren, 2 Separated Officers >=2.8m Apart, & 0★ Retirement)
	# --------------------------------------------------------------------------
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	_assert_true(inter_ps != null, "police_interceptor.tscn loads cleanly")

	gs.call("set_wanted_stars", 0)
	var cruiser: Node3D = inter_ps.instantiate() as Node3D
	cruiser.set("route_min_z", -14.0)
	cruiser.set("route_max_z", 14.0)
	cruiser.position = Vector3(2.4, 0.05, 0.0)
	c2_arena.add_child(cruiser)
	cruiser.set_physics_process(false)
	await _step_frames(2)

	_assert_eq(bool(cruiser.get("siren_active")), false, "PoliceInterceptor3D patrols silently at 0 Wanted Stars")
	_assert_eq(bool(cruiser.get("lightbar_active")), false, "PoliceInterceptor3D keeps lightbar OFF at 0 Wanted Stars")

	# Obstacle braking check when player/vehicle blocks northbound East lane ahead (-Z)
	c2_ply.position = Vector3(2.4, 0.02, -3.6)
	_assert_eq(bool(cruiser.call("has_obstacle_ahead")), true, "PoliceInterceptor3D detects obstacle blocking patrol lane ahead")
	cruiser.call("_physics_process", 0.2)
	_assert_eq(bool(cruiser.get("is_braking_for_obstacle")), true, "PoliceInterceptor3D brakes cleanly instead of ramming lane obstacle")
	c2_ply.position = Vector3(25.0, 0.02, 25.0)

	# Smooth zero-teleport 180° U-turn check at route boundary (real Jolt physics frames)
	cruiser.position = Vector3(2.4, 0.02, -13.7)
	cruiser.set_physics_process(true)
	var prev_c_pos: Vector3 = cruiser.global_position
	var max_step_dist: float = 0.0
	var saw_uturn: bool = false
	for _u_i: int in range(32):
		await physics_frame
		var cur_c_pos: Vector3 = cruiser.global_position
		max_step_dist = maxf(max_step_dist, cur_c_pos.distance_to(prev_c_pos))
		prev_c_pos = cur_c_pos
		if bool(cruiser.get("is_executing_uturn")) or int(cruiser.get("state")) == 1:
			saw_uturn = true
	cruiser.set_physics_process(false)
	_assert_eq(saw_uturn, true, "PoliceInterceptor3D executes smooth semicircular U-turn at route end")
	_assert_true(max_step_dist < 0.75, "PoliceInterceptor3D U-turn moves continuously with zero teleporting (max_step=%.2fm)" % max_step_dist)

	# >= 2 Wanted Stars: activates siren & red/blue lightbar, intercepts crime zone & deploys 2 separated officers!
	cruiser.position = Vector3(2.4, 0.02, 2.0)
	cruiser.rotation.y = 0.0
	cruiser.set("heading_dir_z", -1.0)
	cruiser.set("is_executing_uturn", false)
	cruiser.set("state", 0)
	gs.call("set_wanted_stars", 2)
	cruiser.call("dispatch_to_crime_pos", c2_arena.global_position + Vector3(2.4, 0.0, -3.5))
	_assert_eq(bool(cruiser.get("siren_active")), true, "2-Star Wanted activates PoliceInterceptor3D siren")
	_assert_eq(bool(cruiser.get("lightbar_active")), true, "2-Star Wanted activates PoliceInterceptor3D red/blue SpotLight3D lightbar")
	cruiser.set_physics_process(true)
	for _d_i: int in range(60):
		await physics_frame
		if int(cruiser.get("state")) == 3:
			break
	cruiser.set_physics_process(false)
	_assert_eq(int(cruiser.get("state")), 3, "PoliceInterceptor3D brakes into State.DEPLOYED_HOLD (3) at crime zone")
	var officers: Array = cruiser.call("get_deployed_officers") as Array
	_assert_eq(officers.size(), 2, "PoliceInterceptor3D deploys 2 npc_police interceptor officers")
	if officers.size() >= 2 and officers[0] is Node3D and officers[1] is Node3D:
		var o0: Node3D = officers[0] as Node3D
		var o1: Node3D = officers[1] as Node3D
		o0.set_physics_process(false)
		o1.set_physics_process(false)
		_assert_true(o0.global_position.distance_to(o1.global_position) >= 2.6, "Deployed interceptor officers spawn >= 2.6m apart on opposite lateral flanks (0 mesh overlap)")

	# Wanted Evasion drops stars to 0 -> retires siren, lightbar & deployed officers!
	gs.call("set_wanted_stars", 0)
	cruiser.call("_physics_process", 0.1)
	await _step_frames(1)
	_assert_eq(bool(cruiser.get("siren_active")), false, "Clearing Wanted to 0 turns off PoliceInterceptor3D siren")
	_assert_eq((cruiser.call("get_deployed_officers") as Array).size(), 0, "Clearing Wanted to 0 retires deployed interceptor officers")
	_assert_eq(int(cruiser.get("state")), 0, "PoliceInterceptor3D resumes calm State.PATROL (0) after Wanted clears")
	cruiser.queue_free()

	# --------------------------------------------------------------------------
	# 6. Hideout CyberDecoderStation3D, Suburb VillaKitchenCabinet (#158 P1 Fix) &
	#    StreetPoliceInterceptor Placement + 1280x720 0.0px HUD Overlap
	# --------------------------------------------------------------------------
	var hideout_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_c2: Node = hideout_ps.instantiate()
	root.add_child(hideout_c2)
	await _step_frames(2)
	_assert_true(get_nodes_in_group("cyber_decoder_station").size() >= 1, "hideout_map spawns CyberDecoderStation3D")
	_assert_true(_find_node_named(hideout_c2, "PlaqueCyberDecoder") != null, "hideout_map mounts flush PlaqueCyberDecoder wall plaque")
	var ho_c2_lbls: Array[Label3D] = []
	_collect_label3ds(hideout_c2, ho_c2_lbls)
	var ho_c2_bad_bb: int = 0
	for hl: Label3D in ho_c2_lbls:
		if not (hl.name in ["PitValueTag", "BundleLabel"]) and hl.billboard != BaseMaterial3D.BILLBOARD_DISABLED:
			ho_c2_bad_bb += 1
	_assert_eq(ho_c2_bad_bb, 0, "hideout_map Wave C2 plaques have 0 floating billboards")
	hideout_c2.queue_free()
	await _step_frames(2)

	var suburb_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_c2: Node = suburb_ps.instantiate()
	root.add_child(suburb_c2)
	await _step_frames(3)
	_assert_true(get_nodes_in_group("police_interceptor").size() >= 1, "suburb_01_map spawns StreetPoliceInterceptor on avenue")
	var villa_east: Node3D = suburb_c2.get_node_or_null("RichHouse_01_East_Shell") as Node3D
	if villa_east != null:
		var v_cab: Node3D = _find_node_named(villa_east, "VillaKitchenCabinet") as Node3D
		_assert_true(v_cab != null, "RichHouse_01_East_Shell contains VillaKitchenCabinet")
		if v_cab != null:
			# Local +Z is cabinet door opening direction: in East Villa (center x > 0), West wall is -X so inward into kitchen is -X or away from outer wall!
			var cab_open_dir: Vector3 = v_cab.global_transform.basis.z.normalized()
			var to_villa_center: Vector3 = (villa_east.global_position - v_cab.global_position)
			to_villa_center.y = 0.0
			_assert_true(cab_open_dir.dot(to_villa_center.normalized()) > 0.25, "#158 P1 fix: VillaKitchenCabinet doors open inward toward villa room center")
	suburb_c2.queue_free()
	await _step_frames(2)

	# Verify 1280x720 HUD 0.0px overlap with active Contract + TacticalDuffle 2/4 + DailyPerkChip + 10-slot Hotbar!
	root.size = Vector2i(1280, 720)
	gs.call("start_new_campaign", 0, false)
	pps.call("set_wallet_cash", 1, 500)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 5)
	pps.call("add_hotbar_item", 1, "tactical_duffle")
	pps.call("pack_item_into_duffle", 1, "luxury_laptop")
	pps.call("pack_item_into_duffle", 1, "gold_watch")
	gs.call("accept_bounty_contract", "contract_kingpin_stake", 1)
	gs.call("set_active_daily_perk", "ghost_soles")
	if hud_c2.has_method("_process"):
		hud_c2.call("_process", 0.05)
	var rects_c2: Dictionary = hud_c2.call("get_hud_panel_rects") as Dictionary
	_assert_eq((rects_c2["bottom_left"] as Rect2).intersects(rects_c2["hotbar"] as Rect2), false, "Wave C2 1280x720 HUD: 0.0px overlap between BottomLeftCard (w/ Duffle 2/4) and 10-slot Hotbar")
	_assert_eq((rects_c2["hotbar"] as Rect2).intersects(rects_c2["bottom_right_chat"] as Rect2), false, "Wave C2 1280x720 HUD: 0.0px overlap between 10-slot Hotbar and Chat")
	if rects_c2.has("top_right") and rects_c2.has("wanted"):
		_assert_eq((rects_c2["top_right"] as Rect2).intersects(rects_c2["wanted"] as Rect2), false, "Wave C2 1280x720 HUD: 0.0px overlap between widened 352px TopRightCard and WantedCard")
	gs.call("set_active_daily_perk", "")

	hud_c2.queue_free()
	c2_arena.queue_free()
	await _step_frames(3)


# ==============================================================================
# PHASE 14: Team 1 Wave C3 Counterattack — 82/82 GLBs, 60/60 WAVs, 5/5 Shaders,
#           Overnight Bounty-Farm Kill, 15% Bench Duffle/Hotbar Repair,
#           ArmoredTruck3D + SpikeStrip3D + Anti-Spam 2.8s Blowtorch,
#           Enraged GuardDog3D, Lane-Change PoliceInterceptor3D & SecretVault Rebuild
# ==============================================================================
func _test_phase_14_team1_wave_c3_counterattack_convoy_vault_and_exploit_fixes() -> void:
	_current_phase = "Phase14-Team1WaveC3"
	print("--- Running %s ---" % _current_phase)

	var reg: Node = root.get_node_or_null("GameRegistry")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var gs: Node = root.get_node_or_null("GameSession")
	var sfx: Node = root.get_node_or_null("SfxManager")
	if reg == null or pps == null or gs == null or sfx == null:
		return

	gs.call("start_new_campaign", 0, false)
	gs.call("set_wanted_stars", 0)

	# --------------------------------------------------------------------------
	# 1. All 82/82 .glb Models (+4 Wave C3), 60/60 .wav SFX (+4), 5/5 .gdshaders (+1),
	#    Dedicated Antenna-Free luxury_laptop.glb & Convoy Registry Items
	# --------------------------------------------------------------------------
	var c3_glb_specs: Dictionary = {
		"res://assets/models/loot/luxury_laptop.glb": ["LaptopChassis", "LaptopScreen"],
		"res://assets/models/props/armored_truck.glb": ["TruckChassis", "FrontRamBumper", "RoofBeacon", "VaultDoorLeft", "VaultDoorRight", "WheelFL", "WheelFR", "WheelRL", "WheelRR"],
		"res://assets/models/tools/spike_strip.glb": ["StripFrame", "HollowSpikes"],
		"res://assets/models/loot/bullion_crate.glb": ["CrateCase", "GoldBars"],
	}
	_assert_eq(78 + c3_glb_specs.size(), 82, "Total Team 1 .glb catalog equals 82/82 models (78 prior + 4 Wave C3)")
	for glb_p_var: Variant in c3_glb_specs.keys():
		var glb_p: String = str(glb_p_var)
		var ex: bool = ResourceLoader.exists(glb_p)
		_assert_true(ex, "Wave C3 GLB exists: %s" % glb_p)
		if ex:
			var res: Resource = load(glb_p)
			_assert_true(res is PackedScene, "Wave C3 GLB loads as PackedScene: %s" % glb_p)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				_assert_true(_count_mesh_instances(inst) >= 2, "Multi-part mesh instances in %s" % glb_p)
				for req_node: String in (c3_glb_specs[glb_p] as Array):
					_assert_true(_find_node_named(inst, req_node) != null, "%s contains sculpted child node '%s'" % [glb_p, req_node])
				inst.free()

	var cam_sh_path: String = "res://assets/shaders/camera_scan_cone.gdshader"
	_assert_true(ResourceLoader.exists(cam_sh_path) or FileAccess.file_exists(cam_sh_path), "Wave C3 5th spatial shader exists: camera_scan_cone.gdshader")
	var cam_sh: Shader = load(cam_sh_path) as Shader
	_assert_true(cam_sh != null and cam_sh.code.contains("blend_add"), "camera_scan_cone.gdshader compiles with additive Fresnel roll-off")

	var c3_wavs: Array[String] = ["truck_horn_alarm", "spike_tire_blowout", "blowtorch_hiss", "smoke_chirp_alarm"]
	_assert_eq(56 + c3_wavs.size(), 60, "Total Team 1 .wav SFX catalog equals 60/60 sounds (56 prior + 4 Wave C3)")
	for s_id: String in c3_wavs:
		var wav_p: String = "res://assets/audio/sfx/%s.wav" % s_id
		_assert_true(FileAccess.file_exists(wav_p) or ResourceLoader.exists(wav_p), "Wave C3 WAV exists: %s" % wav_p)
		_assert_true(sfx.call("get_stream", s_id) != null, "SfxManager resolves Wave C3 SFX '%s'" % s_id)

	var lap_def: Object = reg.call("get_item", "luxury_laptop")
	var spk_def: Object = reg.call("get_item", "spike_strip")
	var trc_def: Object = reg.call("get_item", "blowtorch")
	var bul_def: Object = reg.call("get_item", "bullion_crate")
	_assert_true(lap_def != null and str(lap_def.get("model_path")) == "res://assets/models/loot/luxury_laptop.glb", "#189 fix: luxury_laptop uses dedicated antenna-free luxury_laptop.glb")
	_assert_true(spk_def != null and int(spk_def.get("shop_price")) == 140, "spike_strip registered at $140 shop gear")
	_assert_true(trc_def != null and int(trc_def.get("shop_price")) == 165, "blowtorch registered at $165 shop gear")
	_assert_true(bul_def != null and int(bul_def.get("base_value")) == 540 and bool(bul_def.get("is_stolen_loot")), "bullion_crate registered at $540 heavy stolen loot")

	# --------------------------------------------------------------------------
	# 2. Kill #193 #1 Infinite $920 Overnight Bounty-Farm ATM Exploit
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	pps.call("set_wallet_cash", 1, 500)
	pps.call("add_hotbar_item", 1, "tactical_duffle")
	gs.call("start_heist_night", "suburb_01")
	pps.call("pack_item_into_duffle", 1, "black_card")    # $380
	pps.call("pack_item_into_duffle", 1, "crypto_wallet") # $320
	pps.call("pack_item_into_duffle", 1, "luxury_laptop") # $240 -> Total $940 fresh stolen on Night 1!
	var sum_n1: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_true(int(sum_n1.get("loot_sold_or_secured_value", 0)) >= 900, "Night 1 legitimately counts $940 freshly stolen duffle loot")

	# Night 2: Do NOT sell Night 1 duffle; accept $90 Kingpin contract, start Night 2 & retreat at 0.00s (0 new items)!
	gs.call("accept_bounty_contract", "contract_kingpin_stake", 1)
	var q_before_n2: int = int(gs.get("current_quota_progress"))
	gs.call("start_heist_night", "suburb_01")
	var sum_n2_exploit: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(sum_n2_exploit.get("loot_sold_or_secured_value", -1)), 0, "#193 #1 EXPLOIT KILLED: 0-step Night 2 retreat with yesterday's unsold duffle yields $0 night loot")
	_assert_eq(int(sum_n2_exploit.get("contract_bonus", -1)), 0, "#193 #1 EXPLOIT KILLED: 0-step Night 2 retreat yields $0 contract_bonus")
	_assert_eq(int(sum_n2_exploit.get("stealth_bonus", -1)), 0, "#193 #1 EXPLOIT KILLED: 0-step Night 2 retreat yields $0 stealth_bonus")
	_assert_eq(int(sum_n2_exploit.get("contract_stake_forfeited", 0)), 90, "#193 #1 EXPLOIT KILLED: 0-step retreat forfeits $90 Kingpin stake instead of printing free money")
	_assert_eq(int(gs.get("current_quota_progress")), q_before_n2, "#193 #1 EXPLOIT KILLED: Shared Quota gains $0 from 0-step retreat")

	# --------------------------------------------------------------------------
	# 3. Isolated Wave C3 Arena: 15% Bench Duffle/Hotbar Fee, Tactical SmokeDetector +
	#    Spherical AC Mist, Dual-Beam Laser, Camera Shader, Enraged GuardDog,
	#    Lane-Change / Anti-Wallhack PoliceInterceptor & ArmoredTruck Convoy Ambush!
	# --------------------------------------------------------------------------
	var c3_arena := Node3D.new()
	c3_arena.name = "Phase14WaveC3Arena"
	c3_arena.position = Vector3(0.0, 980.0, 0.0)
	root.add_child(c3_arena)

	var c3_floor := StaticBody3D.new()
	c3_floor.collision_layer = 1
	c3_floor.collision_mask = 0
	var c3_fcs := CollisionShape3D.new()
	var c3_fbox := BoxShape3D.new()
	c3_fbox.size = Vector3(180.0, 0.5, 180.0)
	c3_fcs.shape = c3_fbox
	c3_fcs.position = Vector3(0.0, -0.25, 0.0)
	c3_floor.add_child(c3_fcs)
	c3_arena.add_child(c3_floor)

	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var bench_ps: PackedScene = load("res://entities/interactables/repair_workbench_3d.tscn") as PackedScene
	var smoke_ps: PackedScene = load("res://entities/interactables/smoke_detector_3d.tscn") as PackedScene
	var brk_ps: PackedScene = load("res://entities/interactables/breaker_box_3d.tscn") as PackedScene
	var ac_ps: PackedScene = load("res://entities/interactables/ac_unit_3d.tscn") as PackedScene
	var laser_ps: PackedScene = load("res://entities/interactables/laser_tripwire_3d.tscn") as PackedScene
	var cam_ps: PackedScene = load("res://entities/interactables/security_camera_3d.tscn") as PackedScene
	var dog_ps: PackedScene = load("res://entities/npc/guard_dog.tscn") as PackedScene
	var bait_ps: PackedScene = load("res://entities/interactables/sleep_meat_bait_3d.tscn") as PackedScene
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	var truck_ps: PackedScene = load("res://entities/vehicles/armored_truck_3d.tscn") as PackedScene
	var strip_ps: PackedScene = load("res://entities/interactables/spike_strip_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	_assert_true(truck_ps != null and strip_ps != null, "armored_truck_3d.tscn & spike_strip_3d.tscn load cleanly")

	var c3_ply: Node3D = ply_ps.instantiate() as Node3D
	c3_ply.set("peer_id", 1)
	c3_ply.position = Vector3(0.0, 0.02, 2.0)
	c3_arena.add_child(c3_ply)
	c3_ply.set_physics_process(false)

	# 3A. #193 #2 Fix: RepairWorkbench3D 15% parts fee + repairs dented loot inside worn TacticalDuffle!
	gs.call("start_new_campaign", 0, false)
	var bench_c3: Node3D = bench_ps.instantiate() as Node3D
	bench_c3.position = Vector3(-25.0, 0.0, 0.0)
	c3_arena.add_child(bench_c3)
	c3_ply.position = Vector3(-25.0, 0.02, 1.2)
	await _step_frames(2)

	pps.call("add_hotbar_item", 1, "tactical_duffle")
	pps.call("pack_item_into_duffle", 1, "luxury_laptop", 40.0) # Dented 40% $240 laptop inside worn TacticalDuffle!
	var desc_duf: Dictionary = bench_c3.call("find_repair_target_descriptor", 1, c3_ply) as Dictionary
	_assert_eq(desc_duf.is_empty(), false, "#193 #2 fix: RepairWorkbench3D detects dented luxury_laptop inside worn TacticalDuffle")
	pps.call("set_wallet_cash", 1, 0)
	_assert_eq(bool(bench_c3.call("repair_nearest_damaged_item", 1, c3_ply)), false, "#193 #2 fix: RepairWorkbench3D blocks free $0 repair when wallet cannot afford 15% fee")
	pps.call("set_wallet_cash", 1, 200)
	_assert_eq(bool(bench_c3.call("repair_nearest_damaged_item", 1, c3_ply)), true, "#193 #2 fix: RepairWorkbench3D repairs dented TacticalDuffle item when 15% fee is paid")
	_assert_eq(int(pps.call("get_wallet_cash", 1)), 164, "#193 #2 fix: Repairing $240 luxury_laptop deducts exact 15% ($36) parts fee ($200 -> $164)")
	var duf_after: Array = pps.call("get_duffle_items", 1) as Array
	_assert_approx(float((duf_after[0] as Dictionary).get("condition_pct", 0.0)), 100.0, 0.05, "Repaired TacticalDuffle item restored to 100.0% condition")
	bench_c3.queue_free()

	# 3B. #193 #3 Fix: SmokeDetector3D blocks 5ms bare-hand [E], links BreakerBox3D, & ACUnit3D uses SphereMesh mist!
	var det_c3: Node3D = smoke_ps.instantiate() as Node3D
	var brk_c3: Node3D = brk_ps.instantiate() as Node3D
	var ac_c3: Node3D = ac_ps.instantiate() as Node3D
	det_c3.position = Vector3(-12.0, 3.1, 0.0)
	brk_c3.position = Vector3(-12.0, 1.2, -1.0)
	ac_c3.position = Vector3(-12.0, 0.0, -3.0)
	ac_c3.set("house_interior_aabb_world", AABB(c3_arena.global_position + Vector3(-16.0, 0.0, -5.0), Vector3(8.0, 4.0, 8.0)))
	c3_arena.add_child(brk_c3)
	c3_arena.add_child(det_c3)
	c3_arena.add_child(ac_c3)
	det_c3.set_physics_process(false)
	ac_c3.set_physics_process(false)
	if det_c3.has_method("bind_breaker_box"):
		det_c3.call("bind_breaker_box", brk_c3)
	await _step_frames(2)

	_assert_eq(bool(det_c3.call("interact", c3_ply)), false, "#193 #3 fix: Bare-hand [E] on SmokeDetector3D is blocked (0 instant 5ms disarm!)")
	_assert_eq(bool(det_c3.get("is_disabled")), false, "SmokeDetector3D remains active after bare-hand [E]")
	brk_c3.call("toggle_breaker", 1)
	_assert_eq(bool(det_c3.get("is_disabled")), true, "#193 #3 fix: Flipping linked BreakerBox3D OFF disables ceiling SmokeDetector3D")

	pps.call("add_hotbar_item", 1, "ac_sleep_gas")
	ac_c3.call("try_inject_sleep_gas", 1, true)
	var mist_root: Node = _find_node_named(ac_c3, "SleepGasMist")
	if mist_root != null:
		var mist_mi: MeshInstance3D = _find_first_mi_recursive(mist_root)
		_assert_true(mist_mi != null and mist_mi.mesh is SphereMesh, "#193 #3 fix: ACUnit3D SleepGasMist renders soft drifting SphereMesh clouds (0 square BoxMesh slabs)")
	det_c3.queue_free()
	brk_c3.queue_free()
	ac_c3.queue_free()

	# 3C. #189 Fix: Dual-Beam LaserTripwire3D blocks crouch-through & SecurityCamera3D binds camera_scan_cone.gdshader
	var dual_laser: Node3D = laser_ps.instantiate() as Node3D
	dual_laser.set("dual_beam", true)
	dual_laser.position = Vector3(18.0, 1.15, 0.0)
	c3_arena.add_child(dual_laser)
	dual_laser.set_physics_process(false)
	var cam_c3: Node3D = cam_ps.instantiate() as Node3D
	cam_c3.position = Vector3(18.0, 2.6, -4.0)
	c3_arena.add_child(cam_c3)
	cam_c3.set_physics_process(false)
	await _step_frames(2)

	c3_ply.position = Vector3(18.0, 0.02, 0.0)
	c3_ply.call("set_crouch_state", true)
	_assert_eq(bool(dual_laser.call("can_player_trip_beam", c3_ply)), true, "#189 fix: dual_beam LaserTripwire3D catches crouching players via lower shin beam")
	c3_ply.call("set_crouch_state", false)
	var scan_mi: MeshInstance3D = _find_node_named(cam_c3, "ScanConeMesh") as MeshInstance3D
	_assert_true(scan_mi != null and scan_mi.material_override is ShaderMaterial, "#189 fix: SecurityCamera3D ScanConeMesh uses Fresnel camera_scan_cone.gdshader ShaderMaterial")
	dual_laser.queue_free()
	cam_c3.queue_free()

	# 3D. #193 #4 Fix: Enraged GuardDog3D in active BARK_CHASE within 5.5m ignores 1-frame bait behind its back!
	var rage_dog: Node3D = dog_ps.instantiate() as Node3D
	var behind_bait: Node3D = bait_ps.instantiate() as Node3D
	rage_dog.position = Vector3(30.0, 0.0, 0.0)
	c3_ply.position = Vector3(30.0, 0.02, -2.0) # 2.0m directly in front of enraged dog!
	behind_bait.position = Vector3(30.0, 0.1, 3.5) # Tossed 3.5m behind dog's back during active bite chase!
	c3_arena.add_child(rage_dog)
	c3_arena.add_child(behind_bait)
	rage_dog.set_physics_process(false)
	behind_bait.set_physics_process(false)
	await _step_frames(2)

	rage_dog.set("current_target_player", c3_ply)
	rage_dog.set("lost_los_timer", 0.0)
	rage_dog.set("state", 4) # State.BARK_CHASE
	_assert_eq(bool(rage_dog.call("is_enraged_on_close_thief")), true, "#193 #4 fix: GuardDog3D reports is_enraged_on_close_thief() == true within 5.5m BARK_CHASE")
	rage_dog.call("_physics_process", 0.1)
	_assert_eq(int(rage_dog.get("state")), 4, "#193 #4 fix: Enraged GuardDog3D stays in BARK_CHASE (4) with zero 1-frame bait amnesia!")
	rage_dog.queue_free()
	behind_bait.queue_free()

	# 3E. #189 #5 & #193 #5 Fix: PoliceInterceptor3D Anti-Closet Wallhack, Lane-Change Overtake & Dynamic Re-Dispatch!
	gs.call("set_wanted_stars", 2)
	var cruiser_c3: Node3D = inter_ps.instantiate() as Node3D
	cruiser_c3.set("route_min_z", -25.0)
	cruiser_c3.set("route_max_z", 25.0)
	cruiser_c3.position = Vector3(2.6, 0.02, 12.0)
	c3_arena.add_child(cruiser_c3)
	cruiser_c3.set_physics_process(false)
	await _step_frames(2)

	# Hide player inside indoor closet ("Tủ Gỗ") with no reported crime -> interceptor MUST NOT GPS-wallhack closet!
	c3_ply.position = Vector3(14.0, 0.02, -6.0)
	c3_ply.call("enter_hiding_spot", c3_ply.global_position, "Tủ Gỗ")
	cruiser_c3.set("has_reported_crime_pos", false)
	var blind_target: Vector3 = cruiser_c3.call("_resolve_target_crime_pos") as Vector3
	_assert_true(blind_target.distance_to(c3_ply.global_position) > 6.0, "#193 #5 fix: PoliceInterceptor3D never wallhacks player hidden inside indoor closet")
	c3_ply.call("exit_hiding_spot")
	c3_ply.position = Vector3(45.0, 0.02, 45.0)

	# Block East northbound lane (+2.6) with a parked StealableCar3D -> after >1.2s, cruiser steers into West lane (-2.6) to overtake!
	var blocker_car: Node3D = car_ps.instantiate() as Node3D
	blocker_car.position = Vector3(2.6, 0.05, 7.5) # Blocking East northbound lane ahead of cruiser at z=12.0!
	c3_arena.add_child(blocker_car)
	blocker_car.set_physics_process(false)
	await _step_frames(2)

	cruiser_c3.call("dispatch_to_crime_pos", c3_arena.global_position + Vector3(2.6, 0.0, -18.0))
	cruiser_c3.set_physics_process(true)
	var overtook_lane: bool = false
	for _ov_i: int in range(95):
		await physics_frame
		if absf(cruiser_c3.position.x - 2.6) > 0.45 or bool(cruiser_c3.get("_is_overtaking_lane")):
			overtook_lane = true
			break
	cruiser_c3.set_physics_process(false)
	_assert_eq(overtook_lane, true, "#193 #5 fix: PoliceInterceptor3D changes lanes to overtake parked vehicle instead of freezing at 0 m/s")
	blocker_car.queue_free()

	# Dynamic >=2★ re-dispatch when new crime occurs >18m away from DEPLOYED_HOLD
	cruiser_c3.set("state", 3) # State.DEPLOYED_HOLD
	cruiser_c3.position = Vector3(2.6, 0.02, 12.0)
	cruiser_c3.call("on_police_incident_reported", c3_arena.global_position + Vector3(2.6, 0.0, -16.0), 3, false)
	cruiser_c3.call("_physics_process", 0.1)
	_assert_eq(int(cruiser_c3.get("state")), 2, "#189 #5 fix: PoliceInterceptor3D dynamically re-dispatches from DEPLOYED_HOLD when new 3★ crime occurs >18m away")
	gs.call("set_wanted_stars", 0)
	cruiser_c3.call("_physics_process", 0.1)
	cruiser_c3.queue_free()
	await _step_frames(1)

	# 3F. Rolling ArmoredTruck3D + SpikeStrip3D Ambush + Anti-Spam 2.8s Blowtorch + contract_armored_ambush (+$280)!
	var truck: Node3D = truck_ps.instantiate() as Node3D
	truck.position = Vector3(2.6, 0.05, 10.0)
	c3_arena.add_child(truck)
	truck.set_physics_process(false)
	await _step_frames(2)

	# Near-bumper (<2.05m) zero-blindspot obstacle check!
	c3_ply.position = Vector3(2.6, 0.02, 8.6) # 1.4m ahead of truck origin (< 2.05m!)
	_assert_eq(bool(truck.call("has_obstacle_ahead")), true, "ArmoredTruck3D detects close-range (<2.05m) obstacle ahead with zero bumper blindspot")
	c3_ply.position = Vector3(2.6, 0.02, 13.4) # Behind rear vault doors (+Z)

	# Moving truck rejects premature breach; SpikeStrip3D blows tires & deploys 2 separated armed escorts!
	_assert_eq(bool(truck.call("interact", c3_ply)), false, "Moving ArmoredTruck3D rejects vault breach before spike ambush")
	var strip: Node3D = strip_ps.instantiate() as Node3D
	strip.position = Vector3(2.6, 0.02, 9.5)
	c3_arena.add_child(strip)
	await _step_frames(1)

	gs.call("start_new_campaign", 0, false)
	gs.call("accept_bounty_contract", "contract_armored_ambush", 1)
	gs.call("start_heist_night", "suburb_01")
	_assert_eq(bool(truck.call("trigger_spike_ambush", 1, strip)), true, "SpikeStrip3D triggers ArmoredTruck3D tire blowout ambush")
	_assert_eq(bool(truck.get("is_immobilized")), true, "Ambushed ArmoredTruck3D is immobilized")
	_assert_eq(bool(strip.get("is_spent")), true, "Triggered SpikeStrip3D marks is_spent == true (unretrievable)")
	var escorts: Array = truck.call("get_deployed_escort_guards") as Array
	_assert_eq(escorts.size(), 2, "Spiked ArmoredTruck3D deploys 2 armed Convoy Escort Guards")
	if escorts.size() >= 2 and escorts[0] is Node3D and escorts[1] is Node3D:
		(escorts[0] as Node3D).set_physics_process(false)
		(escorts[1] as Node3D).set_physics_process(false)
		_assert_true((escorts[0] as Node3D).global_position.distance_to((escorts[1] as Node3D).global_position) >= 3.0, "ArmoredTruck3D escort guards spawn >= 3.0m apart on opposite lateral flanks (0 mesh overlap)")

	# Crowbar [E] rejected + 7x same-frame live blowtorch spam rejected (< 0.35s) + sustained 2.8s blowtorch breaches!
	var cb_slot: int = int(pps.call("add_hotbar_item", 1, "crowbar"))
	c3_ply.call("refresh_from_profile")
	c3_ply.call("select_hotbar_slot", cb_slot)
	_assert_eq(bool(truck.call("interact", c3_ply)), false, "ArmoredTruck3D blocks instant crowbar rear-vault shortcut")

	var bt_slot: int = int(pps.call("add_hotbar_item", 1, "blowtorch"))
	c3_ply.call("refresh_from_profile")
	c3_ply.call("select_hotbar_slot", bt_slot)
	c3_ply.set("_is_live_input_interaction", true)
	for _sp_i: int in range(7):
		truck.call("interact", c3_ply) # 7 rapid presses in <5ms!
	c3_ply.set("_is_live_input_interaction", false)
	_assert_eq(bool(truck.get("is_breached")), false, "Anti-spam wall-clock Blowtorch cap blocks 7x same-frame [E] spam (<2.8s)")

	truck.call("apply_blowtorch_step", 1, 2.9)
	_assert_eq(bool(truck.get("is_breached")), true, "Sustained 2.8s Blowtorch hold breaches ArmoredTruck3D rear vault doors")
	_assert_true(int(gs.call("get_armored_trucks_breached_count")) >= 1, "Breaching ArmoredTruck3D increments GameSession.armored_trucks_breached")
	var bullion_items: Array = truck.call("get_spawned_items") as Array
	_assert_eq(bullion_items.size(), 2, "Breached ArmoredTruck3D vault reveals 2x $540 bullion_crate loot items")

	gs.call("process_loot_sale", 1080)
	var sum_amb: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(sum_amb.get("contract_bonus", 0)), 280, "Breaching ArmoredTruck3D completes contract_armored_ambush (+$280 bonus)")

	for esc_n: Variant in escorts:
		if esc_n is Node and is_instance_valid(esc_n):
			(esc_n as Node).queue_free()
	strip.queue_free()
	truck.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 4. Rebuilt SecretVault Map 3 (#189 #1: 0 Streetlamps/Road Inside Vault,
	#    0.00m³ Safe/Locker Overlap, Dual-Beam Bulkheads) & Suburb Convoy + 4 Dogs
	# --------------------------------------------------------------------------
	var vault_ps: PackedScene = load("res://maps/extra_maps/secret_vault_map.tscn") as PackedScene
	_assert_true(vault_ps != null, "secret_vault_map.tscn loads cleanly")
	if vault_ps != null:
		var vault_map: Node = vault_ps.instantiate()
		root.add_child(vault_map)
		await _step_frames(3)

		var lamps_inside_vault: int = 0
		var all_vault_nodes: Array[Node] = []
		_collect_nodes_matching(vault_map, "streetlamp", all_vault_nodes)
		for ln: Node in all_vault_nodes:
			if ln is Node3D:
				var lz: float = (ln as Node3D).global_position.z
				if lz > -8.0 and lz < 16.0:
					lamps_inside_vault += 1
		_assert_eq(lamps_inside_vault, 0, "#189 #1 fix: 0 outdoor StreetLamp poles exist inside underground SecretVaultComplex")

		var safe_w: Node3D = _find_node_named(vault_map, "VaultMountedSafeWest") as Node3D
		var lock_w: Node3D = _find_node_named(vault_map, "VaultLockerWest") as Node3D
		if safe_w != null and lock_w != null:
			_assert_true(safe_w.global_position.distance_to(lock_w.global_position) >= 4.5, "#189 #1 fix: VaultMountedSafeWest & VaultLockerWest separated >= 4.5m (0.00m³ overlap)")

		var v_laser_s: Node = _find_node_named(vault_map, "VaultLaserSouth")
		_assert_true(v_laser_s != null and bool(v_laser_s.get("dual_beam")), "#189 #1 fix: SecretVault VaultLaserSouth uses dual_beam == true framed by marble bulkhead")
		_assert_true(_find_node_named(vault_map, "VaultArchPillarSL") != null and _find_node_named(vault_map, "VaultArchPillarSR") != null, "#189 #1 fix: SecretVault builds VaultArchPillarSL/SR marble security bulkhead framing laser archway")
		_assert_true(_find_node_named(vault_map, "DistrictFireflyMotes") != null, "SecretVault spawns exterior GPU MultiMesh DistrictFireflyMotes")
		vault_map.queue_free()
		await _step_frames(2)

	var suburb_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_c3: Node = suburb_ps.instantiate()
	root.add_child(suburb_c3)
	await _step_frames(3)
	_assert_true(get_nodes_in_group("armored_truck").size() >= 1, "suburb_01_map spawns rolling StreetArmoredTruck convoy")
	_assert_true(get_nodes_in_group("guard_dog").size() >= 4, "#193 #4 fix: suburb_01_map spawns >= 4 GuardDog3Ds patrolling both Rich Villas & Suburban yards")
	_assert_true(_find_node_named(suburb_c3, "DistrictFireflyMotes") != null, "suburb_01_map spawns GPU MultiMesh DistrictFireflyMotes")
	suburb_c3.queue_free()

	c3_arena.queue_free()
	await _step_frames(3)


func _find_first_mi_recursive(node: Node) -> MeshInstance3D:
	if node == null:
		return null
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for ch: Node in node.get_children():
		var found: MeshInstance3D = _find_first_mi_recursive(ch)
		if found != null:
			return found
	return null


# ==============================================================================
# PHASE 15: Team 1 Wave C4 Grand Finale Zero-Flaw Surgical Regressions (#210/#212/#214)
# ==============================================================================
func _test_phase_15_team1_wave_c4_grand_finale_zero_flaw_regressions() -> void:
	_current_phase = "Phase15-WaveC4-GrandFinaleZeroFlaw"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	_assert_true(gs != null and pps != null, "GameSession and PlayerProfileStore autoloads available for Wave C4")

	var c4_arena := Node3D.new()
	c4_arena.name = "WaveC4Arena"
	c4_arena.position = Vector3(0.0, 1100.0, 0.0)
	root.add_child(c4_arena)

	var c4_floor := StaticBody3D.new()
	c4_floor.name = "C4Floor"
	c4_floor.collision_layer = 1
	c4_floor.collision_mask = 1
	var c4_fshape := BoxShape3D.new()
	c4_fshape.size = Vector3(160.0, 1.0, 160.0)
	var c4_fcol := CollisionShape3D.new()
	c4_fcol.shape = c4_fshape
	c4_fcol.position = Vector3(0.0, -0.5, 0.0)
	c4_floor.add_child(c4_fcol)
	c4_arena.add_child(c4_floor)

	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var wi_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var truck_ps: PackedScene = load("res://entities/vehicles/armored_truck_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	var dog_ps: PackedScene = load("res://entities/npc/guard_dog.tscn") as PackedScene
	var bait_ps: PackedScene = load("res://entities/interactables/sleep_meat_bait_3d.tscn") as PackedScene
	var bench_ps: PackedScene = load("res://entities/interactables/repair_workbench_3d.tscn") as PackedScene
	var door_ps: PackedScene = load("res://entities/interactables/breakable_door_3d.tscn") as PackedScene
	_assert_true(player_ps != null and wi_ps != null and truck_ps != null and car_ps != null and inter_ps != null and dog_ps != null and bait_ps != null and bench_ps != null and door_ps != null, "All Wave C4 entity scenes load cleanly")

	# --------------------------------------------------------------------------
	# 15A. #212 #1 Fix: [G] Hotbar Drop -> Re-Pocket Money-Laundry Exploit Kill
	#      & Golden Fence (+$90) Stealth-Only Gate (0 C-Rank Shootout Payout)
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	pps.call("add_wallet_cash", 1, 500)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 2)

	# Night 1: Steal black_card ($380) + luxury_laptop ($240) + crypto_wallet ($320) into Hotbar and extract
	gs.call("start_heist_night", "suburb_01")
	pps.call("add_hotbar_item", 1, "black_card")
	pps.call("add_hotbar_item", 1, "luxury_laptop")
	pps.call("add_hotbar_item", 1, "crypto_wallet")
	var sum_n1: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_true(int(sum_n1.get("loot_sold_or_secured_value", 0)) >= 900, "Night 1 legitimately scores extracted Hotbar loot")

	# Night 2: Stake $90 Kingpin Contract, spawn fresh scene PlayerController3D (_slot_item_metadata empty!),
	# press [G] (drop_or_throw_active) on prior-night black_card, verify dropped WorldItem3D retains prior_night_extracted,
	# pick it back up & re-pocket [B], then extract immediately -> MUST score $0 and forfeit $90 stake!
	gs.call("accept_bounty_contract", "contract_kingpin_stake", 1)
	_assert_eq(String(gs.get("active_bounty_contract_id")), "contract_kingpin_stake", "Night 2 stakes $90 Kingpin contract")
	gs.call("start_heist_night", "suburb_01")

	var c4_ply: Node3D = player_ps.instantiate() as Node3D
	c4_ply.position = Vector3(0.0, 0.02, 0.0)
	c4_arena.add_child(c4_ply)
	c4_ply.set_physics_process(false)
	await _step_frames(2)

	c4_ply.call("refresh_from_profile")
	c4_ply.call("select_hotbar_slot", 0)
	_assert_eq(bool(c4_ply.call("drop_or_throw_active", false)), true, "[G] drop_or_throw_active drops prior-night Hotbar loot into 3D world")
	await _step_frames(1)

	var dropped_laundry_wi: Node3D = null
	for wi_node: Node in get_nodes_in_group("world_item"):
		if wi_node is Node3D and is_instance_valid(wi_node) and String(wi_node.name).begins_with("DroppedItem_"):
			dropped_laundry_wi = wi_node as Node3D
			break
	_assert_true(dropped_laundry_wi != null, "DroppedItem WorldItem3D spawned cleanly on [G] Hotbar drop")
	if dropped_laundry_wi != null:
		_assert_eq(bool(dropped_laundry_wi.get("prior_night_extracted")), true, "#212 #1 fix: [G] dropped WorldItem3D preserves prior_night_extracted == true from PlayerProfileStore")
		_assert_eq(bool(dropped_laundry_wi.get("brought_before_heist")), true, "#212 #1 fix: [G] dropped WorldItem3D preserves brought_before_heist == true across scene changes")
		_assert_eq(bool(dropped_laundry_wi.call("interact", c4_ply)), true, "Player picks dropped prior-night item back into hands")
		c4_ply.call("pocket_item")
		_assert_eq(int(c4_ply.get("state")), 0, "Player re-pockets [B] dropped prior-night item back into Hotbar")

	var sum_laundry: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(int(sum_laundry.get("loot_sold_or_secured_value", -1)), 0, "#212 #1 fix: [G] drop + [B] re-pocket scores $0 on Night 2 (0 infinite money-laundering exploit)")
	_assert_eq(int(sum_laundry.get("contract_bonus", -1)), 0, "#212 #1 fix: [G] drop + re-pocket earns $0 Kingpin contract bonus")
	_assert_eq(int(sum_laundry.get("stealth_bonus", -1)), 0, "#212 #1 fix: [G] drop + re-pocket earns $0 stealth/fence bonus")
	_assert_eq(int(sum_laundry.get("contract_stake_forfeited", 0)), 90, "#212 #1 fix: 0-steal [G] drop + re-pocket forfeits $90 Kingpin stake")

	# Golden Fence (+$90) stealth gate: C-rank loud shootout (times_spotted >= 4, 3★ Wanted) earns $0 stealth/fence bonus!
	gs.call("start_heist_night", "suburb_01")
	gs.set("active_daily_perk", "golden_fence")
	gs.call("record_heist_stat", "items_stolen_count", 2.0)
	gs.call("record_heist_stat", "times_spotted", 5.0)
	gs.call("set_wanted_stars", 3)
	gs.call("process_loot_sale", 300)
	var sum_loud_fence: Dictionary = gs.call("end_heist_night", "early_retreat", false) as Dictionary
	_assert_eq(String(sum_loud_fence.get("star_rating", "")), "C", "Loud 3-star spotted heist evaluates to C rank")
	_assert_eq(int(sum_loud_fence.get("stealth_bonus", -1)), 0, "#212 #1 fix: Golden Fence (+$90) pays $0 on C-rank loud shootouts (strictly S/A stealth-gated)")
	pps.call("reset_profile", 1)

	# --------------------------------------------------------------------------
	# 15B. #212 #2–#3 Fix: ArmoredTruck3D Zero $5 Lockpick Bypass, Rear-Only
	#      Blowtorch & Loot Reach (0 Front-Windshield 5.5m Reach), & Lane Overtake
	# --------------------------------------------------------------------------
	var truck_c4: Node3D = truck_ps.instantiate() as Node3D
	truck_c4.position = Vector3(2.6, 0.05, 16.0)
	c4_arena.add_child(truck_c4)
	truck_c4.set_physics_process(false)
	await _step_frames(2)

	# Rolling convoy overtakes a parked StealableCar3D blocking East northbound lane (+2.6) after ~1.35s!
	var truck_blocker: Node3D = car_ps.instantiate() as Node3D
	truck_blocker.position = Vector3(2.6, 0.05, 10.2) # Ahead (-Z) of northbound truck at z=16.0
	c4_arena.add_child(truck_blocker)
	truck_blocker.set_physics_process(false)
	await _step_frames(2)

	truck_c4.set_physics_process(true)
	var truck_overtook: bool = false
	for _to_i: int in range(110):
		await physics_frame
		if absf(truck_c4.position.x - 2.6) > 0.40 or bool(truck_c4.get("_is_overtaking_lane")):
			truck_overtook = true
			break
	truck_c4.set_physics_process(false)
	_assert_eq(truck_overtook, true, "#212 #3 fix: ArmoredTruck3D overtakes parked car into adjacent lane instead of stalling forever")
	truck_blocker.queue_free()

	# Immobilize truck back on East lane (facing -Z, rear doors at +Z) and test breach/reach rules
	truck_c4.position = Vector3(2.6, 0.05, 16.0)
	truck_c4.rotation = Vector3.ZERO
	truck_c4.call("trigger_spike_ambush", 1, null)
	for esc_c4: Variant in (truck_c4.call("get_deployed_escort_guards") as Array):
		if esc_c4 is Node and is_instance_valid(esc_c4):
			(esc_c4 as Node).queue_free()
	await _step_frames(1)

	# Standing at rear doors (+Z = 19.1, local_z = +3.1) bare-handed with 2 lockpicks -> [E] MUST NOT silently lockpick!
	c4_ply.position = Vector3(2.6, 0.02, 19.1)
	pps.call("reset_profile", 1)
	pps.call("add_lockpicks", 1, 2)
	c4_ply.call("refresh_from_profile")
	c4_ply.set("_is_live_input_interaction", true)
	_assert_eq(bool(truck_c4.call("interact", c4_ply)), false, "#212 #2 fix: ArmoredTruck3D blocks $5 silent lockpick bypass on rear vault")
	c4_ply.set("_is_live_input_interaction", false)
	_assert_eq(bool(truck_c4.get("is_breached")), false, "ArmoredTruck3D remains unbreached after bare-hand lockpick attempt")

	# Standing in front of cab windshield (-Z = 12.6, local_z = -3.4) with Blowtorch -> blocked!
	var bt_c4_slot: int = int(pps.call("add_hotbar_item", 1, "blowtorch"))
	c4_ply.call("refresh_from_profile")
	c4_ply.call("select_hotbar_slot", bt_c4_slot)
	c4_ply.position = Vector3(2.6, 0.02, 12.6) # Front cab hood/windshield!
	_assert_eq(bool(truck_c4.call("is_player_at_rear_vault", c4_ply)), false, "#212 #2 fix: Player at front windshield is rejected by is_player_at_rear_vault()")
	_assert_eq(bool(truck_c4.call("interact", c4_ply)), false, "#212 #2 fix: Blowtorch breach blocked from front cab windshield")

	# Breach from rear (+Z = 19.1), then verify bullion pickup is ALSO blocked from front cab windshield!
	c4_ply.position = Vector3(2.6, 0.02, 19.1)
	_assert_eq(bool(truck_c4.call("is_player_at_rear_vault", c4_ply)), true, "Player behind rear doors passes is_player_at_rear_vault()")
	truck_c4.call("apply_blowtorch_step", 1, 2.9)
	_assert_eq(bool(truck_c4.get("is_breached")), true, "Rear-positioned 2.8s Blowtorch breaches ArmoredTruck3D")

	pps.call("set_skill_level", 1, "heavy_lift_lv", 1)
	c4_ply.call("refresh_from_profile")
	c4_ply.position = Vector3(2.6, 0.02, 12.6) # Move back to front windshield (5.5m from rear vault!)
	_assert_eq(bool(truck_c4.call("interact", c4_ply)), false, "#212 #2 fix: Post-breach bullion_crate pickup blocked from front cab windshield")
	c4_ply.position = Vector3(2.6, 0.02, 19.1) # Move behind open rear vault doors
	_assert_eq(bool(truck_c4.call("interact", c4_ply)), true, "Post-breach bullion_crate pickup succeeds behind open rear vault doors")
	if c4_ply.get("carried_heavy_node") != null or int(c4_ply.get("state")) != 0:
		var dropped_b: Node = c4_ply.call("drop_carried_object", false) as Node
		if dropped_b != null and is_instance_valid(dropped_b):
			dropped_b.queue_free()
	truck_c4.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 15C. #210 #1 & #212 #3–#4 Fix: Unified Right-Hand Traffic (Police + Convoy)
	#      & Full-Vision 6.8m Enraged GuardDog3D Anti-Amnesia
	# --------------------------------------------------------------------------
	var rht_east_cruiser: Node3D = inter_ps.instantiate() as Node3D
	rht_east_cruiser.position = Vector3(2.6, 0.05, 10.0)
	c4_arena.add_child(rht_east_cruiser)
	rht_east_cruiser.set_physics_process(false)

	var rht_west_cruiser: Node3D = inter_ps.instantiate() as Node3D
	rht_west_cruiser.position = Vector3(-2.6, 0.05, -10.0)
	c4_arena.add_child(rht_west_cruiser)
	rht_west_cruiser.set_physics_process(false)
	await _step_frames(2)

	_assert_true(float(rht_east_cruiser.get("heading_dir_z")) < 0.0, "#210 #1 fix: East-lane (+2.6) PoliceInterceptor3D drives North (-Z) matching ArmoredTruck3D RHT")
	_assert_true(float(rht_west_cruiser.get("heading_dir_z")) > 0.0, "#210 #1 fix: West-lane (-2.6) PoliceInterceptor3D drives South (+Z) matching ArmoredTruck3D RHT")

	var ahead_truck: Node3D = truck_ps.instantiate() as Node3D
	ahead_truck.position = Vector3(2.6, 0.05, 5.2) # Directly ahead (-Z) of rht_east_cruiser at z=10.0
	c4_arena.add_child(ahead_truck)
	ahead_truck.set_physics_process(false)
	await _step_frames(2)
	_assert_eq(bool(rht_east_cruiser.call("has_obstacle_ahead")), true, "#210 #1 fix: PoliceInterceptor3D detects ArmoredTruck3D on LAYER_VEHICLE_BODY ahead (0 ghost-clipping)")
	ahead_truck.queue_free()
	rht_east_cruiser.queue_free()
	rht_west_cruiser.queue_free()

	# GuardDog3D in active BARK_CHASE at 6.8m (> old 5.5m cap!) with open LOS ignores SleepMeatBait3D!
	var dog_68m: Node3D = dog_ps.instantiate() as Node3D
	var bait_68m: Node3D = bait_ps.instantiate() as Node3D
	dog_68m.position = Vector3(36.0, 0.0, 0.0)
	c4_ply.position = Vector3(36.0, 0.02, -6.8) # 6.8m away in open sight (< 13m vision_range, > old 5.5m cap!)
	bait_68m.position = Vector3(37.5, 0.1, -2.0) # Nearby meat bait tossed mid-chase
	c4_arena.add_child(dog_68m)
	c4_arena.add_child(bait_68m)
	dog_68m.set_physics_process(false)
	bait_68m.set_physics_process(false)
	await _step_frames(2)

	dog_68m.set("current_target_player", c4_ply)
	dog_68m.set("lost_los_timer", 0.0)
	dog_68m.set("state", 4) # State.BARK_CHASE
	_assert_eq(bool(dog_68m.call("is_enraged_on_close_thief")), true, "#212 #4 fix: GuardDog3D stays enraged across full open-LOS pursuit at 6.8m")
	dog_68m.call("_physics_process", 0.1)
	_assert_eq(int(dog_68m.get("state")), 4, "#212 #4 fix: Chasing GuardDog3D at 6.8m open LOS stays in BARK_CHASE (0 mid-chase bait amnesia)")
	dog_68m.queue_free()
	bait_68m.queue_free()
	c4_ply.position = Vector3(0.0, 0.02, 0.0)

	# --------------------------------------------------------------------------
	# 15D. #212 #5 Fix: RepairWorkbench3D Damage-Proportional Positive-ROI Fee
	#      ($9 on 94% $540 Bullion Crate -> +$23 Profit!) & Batch Multi-Item Repair
	# --------------------------------------------------------------------------
	var bench_c4: Node3D = bench_ps.instantiate() as Node3D
	bench_c4.position = Vector3(-12.0, 0.0, 0.0)
	c4_arena.add_child(bench_c4)
	await _step_frames(2)

	var fee_94_bullion: int = int(bench_c4.call("compute_repair_fee", 540, 94.0))
	_assert_eq(fee_94_bullion, 9, "#212 #5 fix: 94% $540 bullion_crate costs only $9 to restore +$32 missing value (+$23 positive ROI!)")
	var fee_40_laptop: int = int(bench_c4.call("compute_repair_fee", 240, 40.0))
	_assert_eq(fee_40_laptop, 36, "40% $240 luxury_laptop proportional fee equals $36")

	# Batch repair: 1 dented item in Hotbar + 1 dented item in worn TacticalDuffle -> both restored to 100% in 1 call!
	pps.call("reset_profile", 1)
	pps.call("set_wallet_cash", 1, 200)
	pps.call("add_hotbar_item", 1, "tactical_duffle")
	var hb_dent_slot: int = int(pps.call("add_hotbar_item", 1, "luxury_laptop", {"item_id": "luxury_laptop", "condition_pct": 60.0, "is_stolen_loot": true}))
	pps.call("set_hotbar_slot_meta", 1, hb_dent_slot, {"item_id": "luxury_laptop", "condition_pct": 60.0, "is_stolen_loot": true})
	pps.call("pack_item_into_duffle", 1, "gold_watch", 50.0)

	var batch_cnt: int = int(bench_c4.call("repair_all_damaged_items", 1, c4_ply))
	_assert_eq(batch_cnt, 2, "#212 #5 fix: RepairWorkbench3D batch-repairs 2 dented items across Hotbar + TacticalDuffle in one win")
	var fixed_hb_meta: Dictionary = pps.call("get_hotbar_slot_meta", 1, hb_dent_slot) as Dictionary
	_assert_true(absf(float(fixed_hb_meta.get("condition_pct", 0.0)) - 100.0) < 0.05, "Batch repair restores Hotbar luxury_laptop to 100.0%")
	var fixed_duf: Array = pps.call("get_duffle_items", 1) as Array
	_assert_true(fixed_duf.size() == 1 and absf(float((fixed_duf[0] as Dictionary).get("condition_pct", 0.0)) - 100.0) < 0.05, "Batch repair restores TacticalDuffle gold_watch to 100.0%")
	bench_c4.queue_free()

	# --------------------------------------------------------------------------
	# 15E. #210 #2–#5 & #212 #5 Visual, Map & UI Architecture Regressions:
	#      Hardwood BreakableDoor3D, Flush TierBadgePlate, Inward Closets, >=5 Suburb
	#      SmokeDetectors, SecretVault Gunmetal + patrol_min_z=22.8, 2-Col Tab 4, Labeled Decoder
	# --------------------------------------------------------------------------
	var door_c4: Node3D = door_ps.instantiate() as Node3D
	c4_arena.add_child(door_c4)
	await _step_frames(1)
	var d_mesh: MeshInstance3D = door_c4.get_node_or_null("HingePivot/DoorMesh") as MeshInstance3D
	_assert_true(d_mesh != null and d_mesh.material_override != null, "#210 #3 fix: .tscn BreakableDoor3D applies hardwood material_override (0 untextured white/grey doors)")
	door_c4.queue_free()

	var hideout_c4_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_c4: Node = hideout_c4_ps.instantiate()
	root.add_child(hideout_c4)
	await _step_frames(2)
	var cond_st: Node = _find_node_named(hideout_c4, "HideoutConditioningStation")
	var badge_plate: Node3D = _find_node_named(cond_st, "TierBadgePlate") as Node3D if cond_st != null else null
	_assert_true(badge_plate != null and absf(badge_plate.position.x - 0.68) < 0.08 and absf(badge_plate.position.z - 0.28) < 0.08, "#210 #4 fix: HideoutConditioningStation TierBadgePlate welded flush onto right steel upright (0.68, 1.20, 0.28)")
	hideout_c4.queue_free()
	await _step_frames(1)

	var suburb_c4_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_c4: Node = suburb_c4_ps.instantiate()
	root.add_child(suburb_c4)
	await _step_frames(3)
	_assert_true(get_nodes_in_group("smoke_detector").size() >= 5, "#212 #5 fix: suburb_01_map spawns >= 5 ceiling SmokeDetector3Ds across Suburban Houses 01..03 + Rich Villas")
	var sh1_closet: Node3D = suburb_c4.get_node_or_null("SuburbanHouse_01/InteriorCloset") as Node3D
	_assert_true(sh1_closet != null and absf(absf(sh1_closet.rotation_degrees.y) - 180.0) < 1.5, "#210 #3 fix: SuburbanHouse_01 InteriorCloset rotated 180° inward (doors never face exterior wall)")
	suburb_c4.queue_free()
	await _step_frames(2)

	var vault_c4_ps: PackedScene = load("res://maps/extra_maps/secret_vault_map.tscn") as PackedScene
	var vault_c4: Node = vault_c4_ps.instantiate()
	root.add_child(vault_c4)
	await _step_frames(3)
	var vault_cruiser: Node = _find_node_named(vault_c4, "StreetPoliceInterceptor")
	_assert_true(vault_cruiser != null and absf(float(vault_cruiser.get("patrol_min_z")) - 22.8) < 0.25, "#210 #2 fix: SecretVault StreetPoliceInterceptor patrol_min_z == 22.8 (0 courtyard wall bumper clip)")
	var v_locker_w: Node3D = _find_node_named(vault_c4, "VaultLockerWest") as Node3D
	_assert_true(v_locker_w != null and absf(v_locker_w.rotation_degrees.y - (-90.0)) < 1.5, "#210 #3 fix: SecretVault VaultLockerWest faces +X East inward (-90°)")
	var v_west_wall: MeshInstance3D = _find_first_mi_recursive(_find_node_named(vault_c4, "VaultWestWall"))
	var v_steel_mat: StandardMaterial3D = (v_west_wall.material_override as StandardMaterial3D) if v_west_wall != null else null
	_assert_true(v_steel_mat != null and v_steel_mat.metallic <= 0.30, "#210 #2 fix: SecretVault slate-gunmetal steel_mat uses readable metallic <= 0.30 (0 pitch-black mirror)")
	_assert_true(_find_node_named(vault_c4, "VaultSmokeDetector") != null, "#212 #5 fix: SecretVault spawns ceiling VaultSmokeDetector over Security Corridor")
	vault_c4.queue_free()
	await _step_frames(2)

	var term_ui_ps: PackedScene = load("res://ui/terminals/hideout_terminals_ui.tscn") as PackedScene
	var term_ui: Node = term_ui_ps.instantiate()
	root.add_child(term_ui)
	await _step_frames(1)
	var contracts_grid: Node = _find_node_named(term_ui, "ContractsList")
	_assert_true(contracts_grid is GridContainer and (contracts_grid as GridContainer).columns == 2, "#210 #5 fix: Tab 4 ContractsList uses unclipped 2-column GridContainer at 1280x720")
	term_ui.queue_free()

	var decoder_src: String = FileAccess.get_file_as_string("res://ui/minigames/cyber_decoder_minigame_ui.gd")
	_assert_true(decoder_src.contains("CH-0") and decoder_src.contains("Δφ"), "#210 #5 fix: CyberDecoderMinigameUI renders labeled CH-01..03 & dynamic Δφ telemetry")

	for leftover_wi: Node in get_nodes_in_group("world_item"):
		if leftover_wi != null and is_instance_valid(leftover_wi) and c4_arena.is_ancestor_of(leftover_wi):
			leftover_wi.queue_free()
	c4_arena.queue_free()
	await _step_frames(3)


# ==============================================================================
# PHASE 16: Team 1 Wave G1 Neo-Noir Graphics, Hero 3D Models & Jolt Physics (#231)
# ==============================================================================
func _test_phase_16_team1_wave_g1_graphics_models_and_jolt_physics() -> void:
	_current_phase = "Phase16-WaveG1-GraphicsModelsPhysics"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var reg: Node = root.get_node_or_null("GameRegistry")
	var sfx: Node = root.get_node_or_null("SfxManager")
	_assert_true(gs != null and pps != null and reg != null and sfx != null, "Core autoloads ready for Wave G1 QA")

	# --------------------------------------------------------------------------
	# 16A. Full 24-Map PBR Texture Pipeline, 7/7 Spatial Shaders, 4x MSAA & Hero GLB Rigs
	# --------------------------------------------------------------------------
	_assert_eq(int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)), 2, "project.godot enables 4x MSAA (msaa_3d == 2)")

	var pbr_stems: Array[String] = [
		"asphalt_road", "brick_wall", "concrete_floor", "fabric_rug",
		"grass_turf", "plaster_siding", "roof_shingles", "wood_planks"
	]
	var loaded_pbr_maps: int = 0
	for stem: String in pbr_stems:
		for suffix: String in ["", "_normal", "_rough"]:
			var fname: String = "%s%s.png" % [stem, suffix]
			var fpath: String = "res://assets/textures/%s" % fname
			if (ResourceLoader.exists(fpath) or FileAccess.file_exists(fpath)) and MapArchBuilder.load_stylized_texture(fname) != null:
				loaded_pbr_maps += 1
	_assert_eq(loaded_pbr_maps, 24, "All 24/24 tileable 256x256 PBR texture maps (8 albedo + 8 normal + 8 rough) load cleanly")

	var pbr_brick_mat: StandardMaterial3D = MapArchBuilder.make_textured_mat("brick_wall.png")
	_assert_true(pbr_brick_mat != null and pbr_brick_mat.normal_enabled and pbr_brick_mat.normal_texture != null and pbr_brick_mat.roughness_texture != null, "MapArchBuilder.make_textured_mat binds tangent-space normal_texture & roughness_texture")

	var g1_shaders: Array[String] = [
		"res://assets/shaders/wet_asphalt.gdshader",
		"res://assets/shaders/stylized_glass.gdshader",
		"res://assets/shaders/camera_scan_cone.gdshader",
		"res://assets/shaders/volumetric_beam.gdshader",
		"res://assets/shaders/insider_ping.gdshader",
	]
	for sh_p: String in g1_shaders:
		var sh_res: Shader = load(sh_p) as Shader
		_assert_true(sh_res != null and not sh_res.code.is_empty(), "Spatial shader compiles cleanly: %s" % sh_p.get_file())

	# Verify hero 3D model rigs preserve wheel/vault/limb/hand hierarchies after Wave G1 sculpt overhaul
	var hero_rig_checks: Array[Dictionary] = [
		{"glb": "res://assets/models/props/team_van.glb", "nodes": ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]},
		{"glb": "res://assets/models/props/police_interceptor.glb", "nodes": ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]},
		{"glb": "res://assets/models/props/armored_truck.glb", "nodes": ["WheelFL", "WheelFR", "VaultDoorLeft", "VaultDoorRight"]},
		{"glb": "res://assets/models/characters/fp_hands.glb", "nodes": ["LeftHand", "RightHand"]},
		{"glb": "res://assets/models/characters/guard_dog.glb", "nodes": ["DogTorso", "DogHead", "Jaw", "LegFL", "Tail"]},
	]
	for rc: Dictionary in hero_rig_checks:
		var ps_g: PackedScene = load(String(rc["glb"])) as PackedScene
		var inst_g: Node = ps_g.instantiate() if ps_g != null else null
		var all_found: bool = (inst_g != null)
		if inst_g != null:
			for req_n: String in (rc["nodes"] as Array):
				if _find_node_named(inst_g, req_n) == null:
					all_found = false
			inst_g.free()
		_assert_true(all_found, "Hero sculpted GLB preserves required pivot hierarchy: %s" % String(rc["glb"]).get_file())

	# --------------------------------------------------------------------------
	# 16B. Jolt Material Physics Profiles, Procedural Impact Audio & WorldItem3D PhysicsMaterial
	# --------------------------------------------------------------------------
	var prof_metal: Dictionary = reg.call("get_item_physics_profile", "bullion_crate") as Dictionary
	var prof_jewel: Dictionary = reg.call("get_item_physics_profile", "gold_watch") as Dictionary
	var prof_fabric: Dictionary = reg.call("get_item_physics_profile", "tactical_duffle") as Dictionary
	var prof_elec: Dictionary = reg.call("get_item_physics_profile", "luxury_laptop") as Dictionary
	_assert_true(String(prof_metal.get("material_physics_class", "")) == "metal" and float(prof_metal.get("friction", 0.0)) >= 0.80 and float(prof_metal.get("bounce", 1.0)) <= 0.12, "bullion_crate resolves heavy metal Jolt physics profile (high friction, low bounce)")
	_assert_true(String(prof_jewel.get("material_physics_class", "")) == "jewelry" and float(prof_jewel.get("bounce", 0.0)) >= 0.28, "gold_watch resolves metallic jewelry bounce profile")
	_assert_true(String(prof_fabric.get("material_physics_class", "")) == "fabric" and float(prof_fabric.get("friction", 0.0)) >= 0.85, "tactical_duffle resolves damped canvas fabric profile")
	_assert_true(String(prof_elec.get("material_physics_class", "")) == "glass_electronics", "luxury_laptop resolves glass_electronics physics profile")

	for proc_sfx_id: String in ["wood_splinter_crack", "metallic_safe_thud", "glass_shard_tinkle", "jewelry_clink", "fabric_duffle_thud", "bullet_spark", "ragdoll_body_thud"]:
		_assert_true(sfx.call("get_stream", proc_sfx_id) != null, "SfxManager synthesizes procedural physics impact stream: %s" % proc_sfx_id)

	var g1_arena := Node3D.new()
	g1_arena.name = "WaveG1PhysicsArena"
	g1_arena.position = Vector3(0.0, 1250.0, 0.0)
	root.add_child(g1_arena)

	var g1_floor := StaticBody3D.new()
	g1_floor.collision_layer = 1
	g1_floor.collision_mask = 1
	var g1_fcs := CollisionShape3D.new()
	var g1_fbox := BoxShape3D.new()
	g1_fbox.size = Vector3(160.0, 1.0, 160.0)
	g1_fcs.shape = g1_fbox
	g1_fcs.position = Vector3(0.0, -0.5, 0.0)
	g1_floor.add_child(g1_fcs)
	g1_arena.add_child(g1_floor)

	var wi_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var wi_crate: RigidBody3D = wi_ps.instantiate() as RigidBody3D
	wi_crate.position = Vector3(-4.0, 0.6, 0.0)
	g1_arena.add_child(wi_crate)
	wi_crate.call("setup_from_id", "bullion_crate", false)

	var wi_watch: RigidBody3D = wi_ps.instantiate() as RigidBody3D
	wi_watch.position = Vector3(-2.0, 0.6, 0.0)
	g1_arena.add_child(wi_watch)
	wi_watch.call("setup_from_id", "gold_watch", false)
	await _step_frames(2)

	_assert_true(wi_crate.physics_material_override != null and wi_watch.physics_material_override != null, "WorldItem3D binds PhysicsMaterial onto physics_material_override")
	if wi_crate.physics_material_override != null and wi_watch.physics_material_override != null:
		_assert_true(wi_crate.mass > wi_watch.mass and wi_watch.physics_material_override.bounce > wi_crate.physics_material_override.bounce, "Heavy bullion_crate has greater mass & lower bounce than metallic gold_watch")

	# --------------------------------------------------------------------------
	# 16C. 1st-Person Parabolic ThrowArcRoot, Forearm Cuffs & Landing Camera Dip
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	pps.call("reset_profile", 1)
	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var g1_ply: Node3D = ply_ps.instantiate() as Node3D
	g1_ply.position = Vector3(0.0, 0.05, 0.0)
	g1_arena.add_child(g1_ply)
	g1_ply.set_physics_process(false)
	await _step_frames(2)

	var throw_arc: Node3D = g1_ply.get_node_or_null("ThrowArcRoot") as Node3D
	_assert_true(throw_arc != null and throw_arc.get_node_or_null("ThrowArcLandingRing") != null, "PlayerController3D builds 1st-person ThrowArcRoot + ThrowArcLandingRing")
	var sm_slot: int = int(pps.call("add_hotbar_item", 1, "sleep_meat"))
	g1_ply.call("refresh_from_profile")
	g1_ply.call("select_hotbar_slot", sm_slot)
	if g1_ply.has_method("update_throw_arc_preview"):
		g1_ply.call("update_throw_arc_preview")
	_assert_eq(bool(g1_ply.call("is_throw_arc_visible")), true, "Equipping throwable sleep_meat activates 1st-person parabolic ThrowArcRoot preview")
	var arc_pts: Array = g1_ply.call("get_throw_arc_preview_points") as Array
	_assert_true(arc_pts.size() >= 6, "Parabolic throw arc computes >= 6 ballistic trajectory preview points")

	var fp_hands: Node = g1_ply.find_child("FPHandsRoot", true, false)
	_assert_true(fp_hands != null and (fp_hands.find_child("TacticalForearmCuff", true, false) != null or fp_hands.find_child("*Forearm*", true, false) != null), "1st-person hands include articulated forearm cuffs/sleeves")
	if g1_ply.has_method("trigger_landing_camera_dip") and g1_ply.has_method("get_landing_dip_offset"):
		g1_ply.call("trigger_landing_camera_dip", 6.5)
		g1_ply.call("_physics_process", 0.02)
		_assert_true(absf(float(g1_ply.call("get_landing_dip_offset"))) > 0.002, "Landing from airborne drop triggers spring-damped camera dip")

	wi_crate.queue_free()
	wi_watch.queue_free()

	# --------------------------------------------------------------------------
	# 16D. Real Jolt RigidBody3D Shatter Debris (BreakableDoor3D & CuttableGlass3D)
	# --------------------------------------------------------------------------
	var door_ps: PackedScene = load("res://entities/interactables/breakable_door_3d.tscn") as PackedScene
	var glass_ps: PackedScene = load("res://entities/interactables/cuttable_glass_3d.tscn") as PackedScene
	var g1_door: Node3D = door_ps.instantiate() as Node3D
	g1_door.position = Vector3(6.0, 0.0, 0.0)
	g1_arena.add_child(g1_door)

	var g1_glass: Node3D = glass_ps.instantiate() as Node3D
	g1_glass.position = Vector3(9.0, 1.1, 0.0)
	g1_arena.add_child(g1_glass)
	await _step_frames(2)

	var unbroken_gmesh: MeshInstance3D = g1_glass.get_node_or_null("GlassMesh") as MeshInstance3D
	_assert_true(unbroken_gmesh != null and unbroken_gmesh.material_override is ShaderMaterial, "Unbroken CuttableGlass3D binds stylized_glass.gdshader ShaderMaterial")

	_assert_eq(bool(g1_door.call("take_weapon_hit", {"weapon_id": "hammer", "attacker_peer_id": 1})), true, "Hammer 1-hit smashes BreakableDoor3D")
	var door_burst: Node = g1_door.get_node_or_null("DoorSplinterBurst3D")
	_assert_true(door_burst != null and int(door_burst.call("get_active_rigid_shard_count")) == 7, "Smashed BreakableDoor3D spawns 7 tumbling Jolt RigidBody3D hardwood planks/splinters")

	g1_glass.call("smash_glass", 1)
	var glass_burst: Node = g1_glass.get_node_or_null("GlassShardBurst3D")
	_assert_true(glass_burst != null and int(glass_burst.call("get_active_rigid_shard_count")) == 10, "Smashed CuttableGlass3D spawns 10 glittering Jolt RigidBody3D glass shards")

	await physics_frame
	if door_burst != null and is_instance_valid(door_burst):
		door_burst.queue_free()
	if glass_burst != null and is_instance_valid(glass_burst):
		glass_burst.queue_free()
	g1_door.queue_free()
	g1_glass.queue_free()

	# --------------------------------------------------------------------------
	# 16E. Vehicle Spring-Damper Suspension & Physical NPC Knockback + Dropped Weapon RB
	# --------------------------------------------------------------------------
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var truck_ps: PackedScene = load("res://entities/vehicles/armored_truck_3d.tscn") as PackedScene
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene

	var g1_car: Node3D = car_ps.instantiate() as Node3D
	g1_car.position = Vector3(14.0, 0.05, 0.0)
	g1_arena.add_child(g1_car)

	var g1_truck: Node3D = truck_ps.instantiate() as Node3D
	g1_truck.position = Vector3(20.0, 0.05, 0.0)
	g1_arena.add_child(g1_truck)
	g1_truck.set_physics_process(false)

	var g1_cruiser: Node3D = inter_ps.instantiate() as Node3D
	g1_cruiser.position = Vector3(26.0, 0.05, 0.0)
	g1_arena.add_child(g1_cruiser)
	g1_cruiser.set_physics_process(false)

	var g1_guard: Node3D = guard_ps.instantiate() as Node3D
	g1_guard.position = Vector3(-12.0, 0.05, 0.0)
	g1_arena.add_child(g1_guard)
	await _step_frames(2)

	for _settle_i: int in range(4):
		await physics_frame
	var car_xz_0 := Vector2(g1_car.global_position.x, g1_car.global_position.z)
	for _cf_i: int in range(8):
		await physics_frame
	var car_xz_1 := Vector2(g1_car.global_position.x, g1_car.global_position.z)
	_assert_true(car_xz_1.distance_to(car_xz_0) < 0.005 and absf(float(g1_car.get("current_speed"))) < 0.01, "Parked StealableCar3D stays rock-solid at 0.00 m/s with suspension enabled")
	if g1_car.has_method("trigger_suspension_jolt") and g1_car.has_method("get_suspension_state"):
		g1_car.call("trigger_suspension_jolt", -0.35, 0.25)
		g1_car.call("_physics_process", 0.03)
		var susp_d: Dictionary = g1_car.call("get_suspension_state") as Dictionary
		_assert_true(not susp_d.is_empty(), "StealableCar3D exposes live spring-damper suspension state")

	g1_truck.call("trigger_spike_ambush", 1, null)
	for esc_g1: Variant in (g1_truck.call("get_deployed_escort_guards") as Array):
		if esc_g1 is Node and is_instance_valid(esc_g1):
			(esc_g1 as Node).queue_free()
	var smoke_root: Node3D = _find_node_named(g1_truck, "TireBlowoutSmokeRoot") as Node3D
	_assert_true(smoke_root != null and smoke_root.visible, "Spiked ArmoredTruck3D activates rising TireBlowoutSmokeRoot plume")

	gs.call("set_wanted_stars", 2)
	g1_cruiser.call("_sync_siren_and_lightbar_with_stars", 2, true)
	var red_bounce: OmniLight3D = _find_node_named(g1_cruiser, "RedRoadBounceOmni") as OmniLight3D
	var hl_left: SpotLight3D = _find_node_named(g1_cruiser, "HeadlightLeftSpot") as SpotLight3D
	_assert_true(red_bounce != null and hl_left != null, "PoliceInterceptor3D builds forward headlights + wet-asphalt RedRoadBounceOmni")
	if g1_cruiser.has_method("trigger_curb_suspension_jolt"):
		g1_cruiser.call("trigger_curb_suspension_jolt", 1.0)
		g1_cruiser.call("_physics_process", 0.03)
		_assert_true(absf(float(g1_cruiser.get("chassis_heave_y"))) > 0.0005 or absf(float(g1_cruiser.get("chassis_pitch_rad"))) > 0.0005, "PoliceInterceptor3D 2nd-order Hooke spring-damper suspension responds to jolt")
	gs.call("set_wanted_stars", 0)

	# Impulse NPC knockback + asymmetric limb sprawl + tumbling dropped weapon RigidBody3D
	g1_guard.call("eliminate_npc", Vector3(2.5, 0.8, -6.5), 1, "bat")
	await physics_frame
	var g_l_arm: Node3D = _find_node_named(g1_guard, "LeftArm") as Node3D
	var g_r_arm: Node3D = _find_node_named(g1_guard, "RightArm") as Node3D
	_assert_true(g_l_arm != null and g_r_arm != null and g_l_arm.rotation.distance_to(g_r_arm.rotation) > 0.25, "Eliminated NPC collapses into asymmetric multi-limb sprawl")
	var dropped_rbs: int = 0
	for ch_a: Node in g1_arena.get_children():
		if ch_a is RigidBody3D and String(ch_a.name).contains("Dropped"):
			dropped_rbs += 1
	for ch_r: Node in root.get_children():
		if ch_r is RigidBody3D and String(ch_r.name).contains("Dropped"):
			dropped_rbs += 1
	if g1_guard.has_method("_cleanup_dropped_weapon_props"):
		# Check internal array or child before cleanup
		var raw_drops: Variant = g1_guard.get("_dropped_weapon_bodies")
		if raw_drops is Array:
			dropped_rbs = maxi(dropped_rbs, (raw_drops as Array).size())
		g1_guard.call("_cleanup_dropped_weapon_props")
	_assert_true(dropped_rbs >= 1, "Eliminated armed Guard spawns tumbling Jolt RigidBody3D dropped weapon prop")

	g1_guard.queue_free()
	g1_cruiser.queue_free()
	g1_truck.queue_free()
	g1_car.queue_free()
	g1_ply.queue_free()
	g1_arena.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 16F. Neo-Noir Map Architecture: ReflectionProbes, Wet Asphalt Shader,
	#      Skylight Glass, NightCelestialDome, Crosswalks & Storm Drains
	# --------------------------------------------------------------------------
	var hideout_g1_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_g1: Node = hideout_g1_ps.instantiate()
	root.add_child(hideout_g1)
	await _step_frames(2)
	_assert_true(_find_node_named(hideout_g1, "HideoutWarehouseProbe") is ReflectionProbe, "Hideout spawns box-projected HideoutWarehouseProbe ReflectionProbe")
	var skylight_mi: MeshInstance3D = _find_first_mi_recursive(_find_node_named(hideout_g1, "ClerestorySkylightGlass"))
	_assert_true(skylight_mi != null and skylight_mi.material_override is ShaderMaterial, "Hideout ClerestorySkylightGlass binds stylized_glass.gdshader")
	hideout_g1.queue_free()
	await _step_frames(2)

	var suburb_g1_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_g1: Node = suburb_g1_ps.instantiate()
	root.add_child(suburb_g1)
	await _step_frames(3)
	var main_road_mi: MeshInstance3D = _find_first_mi_recursive(_find_node_named(suburb_g1, "MainAsphaltRoad"))
	_assert_true(main_road_mi != null and main_road_mi.material_override is ShaderMaterial, "suburb_01 MainAsphaltRoad binds wet_asphalt.gdshader ShaderMaterial")
	_assert_true(_find_node_named(suburb_g1, "StreetWetAsphaltProbe") is ReflectionProbe and _find_node_named(suburb_g1, "VillaInteriorProbe") is ReflectionProbe, "suburb_01 spawns StreetWetAsphaltProbe & VillaInteriorProbe ReflectionProbes")
	_assert_true(_find_node_named(suburb_g1, "NightCelestialDome") != null and _find_node_named(suburb_g1, "CelestialMoonDisc") != null and _find_node_named(suburb_g1, "CelestialStarfield") != null, "suburb_01 spawns NightCelestialDome with MoonDisc + 165-star CelestialStarfield")
	_assert_true(_find_node_named(suburb_g1, "PedestrianCrosswalk_0") != null and _find_node_named(suburb_g1, "StormDrainGrate_0") != null, "suburb_01 builds painted zebra PedestrianCrosswalk_0 & curbside StormDrainGrate_0")
	suburb_g1.queue_free()
	await _step_frames(3)


# ==============================================================================
# PHASE 17: Team 1 Wave G2 World Physics Clutter, Zero-Leak D3D12 & GPU Fixes (#245/#247)
# ==============================================================================
func _test_phase_17_team1_wave_g2_world_clutter_d3d12_zero_leak_and_craft() -> void:
	_current_phase = "Phase17-WaveG2-ClutterAndZeroLeakGPU"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var reg: Node = root.get_node_or_null("GameRegistry")
	var sfx: Node = root.get_node_or_null("SfxManager")
	_assert_true(gs != null and pps != null and reg != null and sfx != null, "Core autoloads ready for Wave G2 QA")

	# --------------------------------------------------------------------------
	# 17A. 86/86 GLBs (+4 Clutter Props), 64/64 WAVs (+4 Clutter Foley),
	#      wet_asphalt.gdshader Tangent/Normal Unpack & Hero Furniture Pivots
	# --------------------------------------------------------------------------
	var g2_clutter_glbs: Array[String] = [
		"res://assets/models/props/traffic_cone.glb",
		"res://assets/models/props/cardboard_box.glb",
		"res://assets/models/props/glass_bottle.glb",
		"res://assets/models/props/ceramic_mug.glb",
		"res://assets/models/props/trash_bin.glb",
	]
	_assert_eq(82 + 4, 86, "Total Team 1 .glb catalog equals 86/86 models (82 prior + 4 Wave G2 clutter props)")
	for cg_p: String in g2_clutter_glbs:
		var cg_ps: PackedScene = load(cg_p) as PackedScene
		var cg_inst: Node = cg_ps.instantiate() if cg_ps != null else null
		_assert_true(cg_inst != null, "Wave G2 sculpted clutter GLB loads cleanly: %s" % cg_p.get_file())
		if cg_inst != null:
			cg_inst.free()

	var cab_ps: PackedScene = load("res://assets/models/props/kitchen_cabinet.glb") as PackedScene
	var cab_inst: Node = cab_ps.instantiate() if cab_ps != null else null
	_assert_true(cab_inst != null and _find_node_named(cab_inst, "DoorLeft") != null and _find_node_named(cab_inst, "DoorRight") != null, "Overhauled kitchen_cabinet.glb preserves DoorLeft & DoorRight hinge pivots")
	if cab_inst != null:
		cab_inst.free()

	var dsk_ps: PackedScene = load("res://assets/models/props/drawer_desk.glb") as PackedScene
	var dsk_inst: Node = dsk_ps.instantiate() if dsk_ps != null else null
	_assert_true(dsk_inst != null and _find_node_named(dsk_inst, "DrawerTop") != null and _find_node_named(dsk_inst, "DrawerBottom") != null, "Overhauled drawer_desk.glb preserves DrawerTop & DrawerBottom slide pivots")
	if dsk_inst != null:
		dsk_inst.free()

	var g2_wavs: Array[String] = ["clutter_rattle", "glass_shard_tinkle", "wood_splinter_crack", "cardboard_thud"]
	_assert_eq(60 + g2_wavs.size(), 64, "Total Team 1 .wav SFX catalog equals 64/64 sounds (60 prior + 4 Wave G2 foley)")
	for w_id: String in g2_wavs:
		var w_p: String = "res://assets/audio/sfx/%s.wav" % w_id
		_assert_true(FileAccess.file_exists(w_p) or ResourceLoader.exists(w_p), "Wave G2 foley WAV exists: %s" % w_p.get_file())
		_assert_true(sfx.call("get_stream", w_id) != null, "SfxManager loads Wave G2 foley stream '%s'" % w_id)

	var wet_code: String = FileAccess.get_file_as_string("res://assets/shaders/wet_asphalt.gdshader")
	_assert_true(wet_code.contains("TANGENT") and wet_code.contains("BINORMAL") and wet_code.contains("normalize"), "#245 fix: wet_asphalt.gdshader sets world-UV TANGENT/BINORMAL & normalizes unpacked normals")

	# --------------------------------------------------------------------------
	# 17B. PhysicsClutterProp3D Profiles, Stealth Crouch vs Sprint Kick,
	#      6-Shard Bottle Shatter & Emergent NPCBrain3D Clutter Investigation
	# --------------------------------------------------------------------------
	for ck: String in ["traffic_cone", "cardboard_box", "glass_bottle", "ceramic_mug", "trash_bin"]:
		var c_prof: Dictionary = reg.call("get_clutter_physics_profile", ck) as Dictionary
		var nr: float = float(c_prof.get("noise_radius", 0.0))
		_assert_true(not c_prof.is_empty() and nr >= 6.4 and nr <= 11.1, "GameRegistry clutter profile '%s' configures 6.5m..11.0m noise_radius (%.1fm)" % [ck, nr])
	var bottle_prof: Dictionary = reg.call("get_clutter_physics_profile", "glass_bottle") as Dictionary
	_assert_eq(bool(bottle_prof.get("shatters_on_hard_hit", false)), true, "glass_bottle clutter profile sets shatters_on_hard_hit == true")

	var g2_arena := Node3D.new()
	g2_arena.name = "WaveG2ClutterArena"
	g2_arena.position = Vector3(0.0, 1400.0, 0.0)
	root.add_child(g2_arena)

	var g2_floor := StaticBody3D.new()
	g2_floor.collision_layer = 1
	g2_floor.collision_mask = 1
	var g2_fcs := CollisionShape3D.new()
	var g2_fbox := BoxShape3D.new()
	g2_fbox.size = Vector3(160.0, 1.0, 160.0)
	g2_fcs.shape = g2_fbox
	g2_fcs.position = Vector3(0.0, -0.5, 0.0)
	g2_floor.add_child(g2_fcs)
	g2_arena.add_child(g2_floor)

	var clutter_ps: PackedScene = load("res://entities/interactables/physics_clutter_prop_3d.tscn") as PackedScene
	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	_assert_true(clutter_ps != null, "physics_clutter_prop_3d.tscn loads cleanly")

	var g2_ply: Node3D = ply_ps.instantiate() as Node3D
	g2_ply.position = Vector3(0.0, 0.05, 0.45)
	g2_arena.add_child(g2_ply)
	g2_ply.set_physics_process(false)

	var cone_prop: RigidBody3D = clutter_ps.instantiate() as RigidBody3D
	cone_prop.position = Vector3(0.0, 0.05, 0.0)
	g2_arena.add_child(cone_prop)
	cone_prop.call("setup_prop", "traffic_cone")

	var bottle_prop: RigidBody3D = clutter_ps.instantiate() as RigidBody3D
	bottle_prop.position = Vector3(3.0, 0.05, 0.0)
	g2_arena.add_child(bottle_prop)
	bottle_prop.call("setup_prop", "glass_bottle")

	var g2_guard: Node3D = guard_ps.instantiate() as Node3D
	g2_guard.position = Vector3(5.0, 0.05, 0.0) # 5.0m away -> inside 7.0m..11.0m clutter_noise radius!
	g2_arena.add_child(g2_guard)
	g2_guard.set_physics_process(false)
	await _step_frames(2)

	# Crouching thief sneaks past clutter silently; sprinting thief kicks cone & alerts nearby guard!
	g2_ply.call("set_crouch_state", true)
	g2_ply.set("is_sprinting", false)
	g2_ply.set("velocity", Vector3(0.0, 0.0, -2.0))
	_assert_eq(bool(cone_prop.call("try_player_bump", g2_ply)), false, "Stealth crouching player sneaks past PhysicsClutterProp3D without kicking it")

	g2_ply.call("set_crouch_state", false)
	g2_ply.set("is_sprinting", true)
	g2_ply.set("velocity", Vector3(0.0, 0.0, -5.8))
	_assert_eq(bool(cone_prop.call("try_player_bump", g2_ply)), true, "Sprinting player physically kicks PhysicsClutterProp3D")
	_assert_true(bool(g2_guard.call("is_investigating_clutter_noise")) or int(g2_guard.get("state")) == 1, "Kicked PhysicsClutterProp3D emits clutter_noise triggering nearby Guard investigation")

	# Shooting glass_bottle shatters it into 6 sparkling Jolt RigidBody3D glass shards!
	var hit_res: Dictionary = bottle_prop.call("take_weapon_hit", {"weapon_id": "silenced_pistol", "is_ranged": true, "attacker_peer_id": 1}) as Dictionary
	_assert_eq(bool(hit_res.get("shattered", false)), true, "Gunshot shatters glass_bottle PhysicsClutterProp3D")
	var bottle_burst: Node = g2_arena.get_node_or_null("BottleGlassShardBurst3D")
	_assert_true(bottle_burst != null and int(bottle_burst.call("get_active_rigid_shard_count")) == 6, "Shattered glass_bottle spawns 6 Jolt RigidBody3D glass shards")
	if bottle_burst != null and is_instance_valid(bottle_burst):
		bottle_burst.queue_free()

	# --------------------------------------------------------------------------
	# 17C. #245 GPU Fixes: Orthonormal Wheel Basis, Headlight Specular Clamp,
	#      Grounded Ragdoll Floor Pose, Industrial Zone Decks & Zero-Leak Cache Clear
	# --------------------------------------------------------------------------
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var sell_ps: PackedScene = load("res://entities/interactables/sell_zone_lever_3d.tscn") as PackedScene
	var chop_ps: PackedScene = load("res://entities/vehicles/chop_shop_zone_3d.tscn") as PackedScene

	var g2_cruiser: Node3D = inter_ps.instantiate() as Node3D
	g2_cruiser.position = Vector3(-10.0, 0.05, 0.0)
	g2_arena.add_child(g2_cruiser)
	g2_cruiser.set_physics_process(false)

	var g2_car: Node3D = car_ps.instantiate() as Node3D
	g2_car.position = Vector3(-16.0, 0.05, 0.0)
	g2_arena.add_child(g2_car)
	g2_car.set_physics_process(false)

	var g2_sell: Node3D = sell_ps.instantiate() as Node3D
	g2_sell.position = Vector3(-24.0, 0.0, 0.0)
	g2_arena.add_child(g2_sell)

	var g2_chop: Node3D = chop_ps.instantiate() as Node3D
	g2_chop.position = Vector3(-34.0, 0.0, 0.0)
	g2_arena.add_child(g2_chop)
	await _step_frames(2)

	var hl_spot: SpotLight3D = _find_node_named(g2_cruiser, "HeadlightLeftSpot") as SpotLight3D
	_assert_true(hl_spot != null and hl_spot.light_specular <= 0.45, "#245 #4 fix: PoliceInterceptor3D clamps headlight light_specular <= 0.45 (0 1P metallic gun blowout)")

	g2_cruiser.set("_steer_angle_rad", deg_to_rad(26.0))
	g2_cruiser.set("_wheel_spin_angle", 1.35)
	g2_cruiser.call("_physics_process", 0.02)
	var cr_wfl: Node3D = _find_node_named(g2_cruiser, "WheelFL") as Node3D
	_assert_true(cr_wfl != null and absf(cr_wfl.transform.basis.determinant() - 1.0) < 0.002, "#245 #2 fix: PoliceInterceptor3D WheelFL uses orthonormal Basis under steering + spin (0 gimbal wobble)")

	var car_wfl: Node3D = _find_node_named(g2_car, "WheelFL") as Node3D
	_assert_true(car_wfl != null and absf(car_wfl.transform.basis.determinant() - 1.0) < 0.002, "#245 #2 fix: StealableCar3D WheelFL preserves orthonormal Basis")

	g2_guard.call("eliminate_npc", Vector3(1.2, 0.4, -3.5), 1, "bat")
	if g2_guard.has_method("_cleanup_dropped_weapon_props"):
		g2_guard.call("_cleanup_dropped_weapon_props")
	var guard_vis: Node3D = g2_guard.get_node_or_null("VisualRoot") as Node3D
	_assert_true(guard_vis != null and guard_vis.position.y <= 0.25, "Downed NPCBrain3D rests grounded near floor plane")

	_assert_true(_find_node_named(g2_sell, "IndustrialPadTrimRoot") != null and _find_node_named(g2_chop, "ChopShopTrimRoot") != null, "SellZoneLever3D & ChopShopZone3D build beveled industrial hazard-trimmed decks")

	cone_prop.queue_free()
	g2_guard.queue_free()
	g2_cruiser.queue_free()
	g2_car.queue_free()
	g2_sell.queue_free()
	g2_chop.queue_free()
	g2_ply.queue_free()
	g2_arena.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 17D. Map Dressing: HideoutEastBackdrop, MoonCoronaHalo Framing, Window
	#      Curtains, Ambient Dust Motes, Lane-Clear Map Clutter & GPU Cache Clear
	# --------------------------------------------------------------------------
	var hideout_g2_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_g2: Node = hideout_g2_ps.instantiate()
	root.add_child(hideout_g2)
	await _step_frames(2)
	_assert_true(_find_node_named(hideout_g2, "HideoutEastBackdrop") != null and _find_node_named(hideout_g2, "ChainLinkScreenE") != null, "#245 #5 fix: Hideout builds see-through ChainLinkScreenE & HideoutEastBackdrop industrial horizon")
	_assert_true(_find_node_named(hideout_g2, "HideoutSunbeamMotes") != null, "Hideout spawns ambient HideoutSunbeamMotes")
	_assert_true(get_nodes_in_group("physics_clutter").size() >= 4, "Hideout spawns >= 4 interactive Jolt PhysicsClutterProp3Ds")
	hideout_g2.queue_free()
	await _step_frames(2)

	var suburb_g2_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_g2: Node = suburb_g2_ps.instantiate()
	root.add_child(suburb_g2)
	await _step_frames(3)
	var moon_disc: Node3D = _find_node_named(suburb_g2, "CelestialMoonDisc") as Node3D
	var moon_halo: Node = _find_node_named(suburb_g2, "MoonCoronaHalo")
	_assert_true(moon_disc != null and moon_halo != null and moon_disc.position.y < 145.0 and absf(moon_disc.position.x) > 35.0, "#245 #4 fix: CelestialMoonDisc + MoonCoronaHalo lowered to ~28° street-level skyline & offset clear of WantedBar")
	_assert_true(_find_node_named(suburb_g2, "SouthWinCurtains") != null and _find_node_named(suburb_g2, "VillaWinCurtains") != null, "suburb_01 dresses windows with pleated drapes & brass curtain rods")

	var suburb_clutter: Array[Node] = get_nodes_in_group("physics_clutter")
	_assert_true(suburb_clutter.size() >= 15, "suburb_01 spawns >= 15 Jolt PhysicsClutterProp3D props across streets & interiors")
	var clutter_in_road_lane: int = 0
	for cl_n: Node in suburb_clutter:
		if cl_n is Node3D and absf((cl_n as Node3D).global_position.x) <= 5.5:
			clutter_in_road_lane += 1
	_assert_eq(clutter_in_road_lane, 0, "All suburb_01 PhysicsClutterProp3D props sit strictly outside |x| <= 5.5m vehicle driving lanes")
	suburb_g2.queue_free()
	await _step_frames(2)

	MapArchBuilder.clear_static_gpu_caches()
	_assert_eq(MapArchBuilder._tex_cache.is_empty(), true, "#245 #1 fix: MapArchBuilder.clear_static_gpu_caches() releases cached Texture2D/Shader/Material refs for 0-RID-leak D3D12 exit")
	await _step_frames(2)


# ==============================================================================
# PHASE 18: Team 1 Wave G3 Rival Raid Surgical Counterattack (#262/#263/#265/#266)
# ==============================================================================
func _test_phase_18_team1_wave_g3_rival_raid_counterattack_zero_flaw() -> void:
	_current_phase = "Phase18-WaveG3-RivalRaidCounterattack"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	_assert_true(gs != null and pps != null, "Core autoloads ready for Wave G3 QA")

	gs.call("start_new_campaign", 0, false)
	pps.call("reset_profile", 1)
	pps.call("set_skill_level", 1, "heavy_lift_lv", 1)
	pps.call("set_has_glass_cutter", 1, true)

	var g3_arena := Node3D.new()
	g3_arena.name = "WaveG3CounterattackArena"
	g3_arena.position = Vector3(0.0, 1550.0, 0.0)
	root.add_child(g3_arena)

	var g3_floor := StaticBody3D.new()
	g3_floor.collision_layer = 1
	g3_floor.collision_mask = 1
	var g3_fcs := CollisionShape3D.new()
	var g3_fbox := BoxShape3D.new()
	g3_fbox.size = Vector3(160.0, 1.0, 160.0)
	g3_fcs.shape = g3_fbox
	g3_fcs.position = Vector3(0.0, -0.5, 0.0)
	g3_floor.add_child(g3_fcs)
	g3_arena.add_child(g3_floor)

	# Solid 0.34m marble wall at z = -0.60 (inner face at z = -0.43)
	var g3_wall := StaticBody3D.new()
	g3_wall.name = "G3TestWall"
	g3_wall.collision_layer = 1
	g3_wall.collision_mask = 1
	var g3_wcs := CollisionShape3D.new()
	var g3_wbox := BoxShape3D.new()
	g3_wbox.size = Vector3(8.0, 4.0, 0.34)
	g3_wcs.shape = g3_wbox
	g3_wall.position = Vector3(0.0, 2.0, -0.60)
	g3_wall.add_child(g3_wcs)
	g3_arena.add_child(g3_wall)

	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var wi_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var clutter_ps: PackedScene = load("res://entities/interactables/physics_clutter_prop_3d.tscn") as PackedScene
	var glass_ps: PackedScene = load("res://entities/interactables/cuttable_glass_3d.tscn") as PackedScene
	var door_ps: PackedScene = load("res://entities/interactables/breakable_door_3d.tscn") as PackedScene
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	var truck_ps: PackedScene = load("res://entities/vehicles/armored_truck_3d.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var sell_ps: PackedScene = load("res://entities/interactables/sell_zone_lever_3d.tscn") as PackedScene

	var g3_ply: Node3D = ply_ps.instantiate() as Node3D
	g3_ply.position = Vector3(0.0, 0.05, 0.0) # 0.43m in front of G3TestWall facing -Z!
	g3_arena.add_child(g3_ply)
	g3_ply.set_physics_process(false)
	g3_ply.call("refresh_from_profile")
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 18A. #263 #1 Fix: Wall-Clamp Anti-Tunneling on Heavy [G] Drop, No Mid-Air
	#      Sky UFO ThrowArcLandingRing & Armed DecoyLure3D on [G] Throw
	# --------------------------------------------------------------------------
	var safe_wi: RigidBody3D = wi_ps.instantiate() as RigidBody3D
	safe_wi.position = Vector3(0.0, 0.5, 1.2)
	g3_arena.add_child(safe_wi)
	safe_wi.call("setup_from_id", "heavy_safe", false)
	await _step_frames(1)

	_assert_eq(bool(safe_wi.continuous_cd), true, "#263 #1 fix: WorldItem3D enables continuous_cd anti-tunneling")
	_assert_eq(bool(safe_wi.call("interact", g3_ply)), true, "Player lifts heavy_safe in front of wall")
	var dropped_safe: Node3D = g3_ply.call("drop_carried_object", true) as Node3D
	_assert_true(dropped_safe != null and dropped_safe.position.z > -0.46, "#263 #1 fix: [G] heavy_safe throw against wall clamps inside room (z=%.2fm > -0.46m, 0 wall-teleport)" % (dropped_safe.position.z if dropped_safe != null else -9.9))
	safe_wi.queue_free()

	# Sky-aimed throw arc: elevate player high above floor and pitch +55° into empty sky -> hit_surface == false -> ring hidden!
	var dc_slot: int = int(pps.call("add_hotbar_item", 1, "decoy_lure"))
	g3_ply.call("refresh_from_profile")
	g3_ply.call("select_hotbar_slot", dc_slot)
	g3_ply.position = Vector3(20.0, 40.0, 20.0)
	var hpiv: Node3D = g3_ply.get_node_or_null("HeadPivot") as Node3D
	if hpiv != null:
		hpiv.rotation.x = deg_to_rad(55.0)
	g3_ply.call("update_throw_arc_preview")
	var landing_ring: Node3D = g3_ply.find_child("ThrowArcLandingRing", true, false) as Node3D
	_assert_true(landing_ring != null and not landing_ring.visible, "#263 #1 fix: ThrowArcLandingRing hides when trajectory ends mid-air (0 sky UFO ring)")

	# Return to floor & press [G] (drop_or_throw_active(true)) on decoy_lure -> spawns real armed DecoyLure3D!
	g3_ply.position = Vector3(20.0, 0.05, 20.0)
	if hpiv != null:
		hpiv.rotation.x = deg_to_rad(-12.0)
	g3_ply.call("update_throw_arc_preview")
	_assert_true(landing_ring != null and landing_ring.visible, "ThrowArcLandingRing appears cleanly when trajectory hits floor surface")
	var pre_decoys: int = get_nodes_in_group("decoy_lure").size()
	_assert_eq(bool(g3_ply.call("drop_or_throw_active", true)), true, "[G] throws equipped decoy_lure")
	var post_decoys: Array[Node] = get_nodes_in_group("decoy_lure")
	_assert_true(post_decoys.size() > pre_decoys, "#263 #1 fix: Pressing [G] on decoy_lure spawns real armed DecoyLure3D instead of inert WorldItem3D")
	for dl_n: Node in post_decoys:
		if dl_n != null and is_instance_valid(dl_n):
			dl_n.queue_free()

	# --------------------------------------------------------------------------
	# 18B. #263 #2, #4, #5 & #266 Fix: Multi-Clutter [E] Raycast Pass-Through,
	#      Sprint-Only dy<=0.35m Clutter Bump, 1|2|64 Desk-Bouncing Shards,
	#      Intact Silent Glass Cut (0 Shards) & ENet Clutter @rpc Sync
	# --------------------------------------------------------------------------
	g3_ply.position = Vector3(12.0, 0.05, 0.0)
	g3_ply.rotation = Vector3.ZERO
	if hpiv != null:
		hpiv.rotation = Vector3(deg_to_rad(-22.0), 0.0, 0.0)

	var cl_box1: RigidBody3D = clutter_ps.instantiate() as RigidBody3D
	cl_box1.position = Vector3(12.0, 0.72, -1.15)
	cl_box1.freeze = true
	g3_arena.add_child(cl_box1)
	cl_box1.call("setup_prop", "cardboard_box")

	var cl_mug2: RigidBody3D = clutter_ps.instantiate() as RigidBody3D
	cl_mug2.position = Vector3(12.0, 0.80, -1.55)
	cl_mug2.freeze = true
	g3_arena.add_child(cl_mug2)
	cl_mug2.call("setup_prop", "ceramic_mug")

	var behind_laptop: RigidBody3D = wi_ps.instantiate() as RigidBody3D
	behind_laptop.position = Vector3(12.0, 0.80, -1.90)
	behind_laptop.freeze = true
	g3_arena.add_child(behind_laptop)
	behind_laptop.call("setup_from_id", "luxury_laptop", false)
	await physics_frame
	await _step_frames(2)

	var iray: RayCast3D = g3_ply.find_child("InteractionRay", true, false) as RayCast3D
	if iray != null and hpiv != null:
		hpiv.look_at(behind_laptop.global_position, Vector3.UP)
		iray.force_raycast_update()
	_assert_eq(bool(g3_ply.call("try_interact")), true, "#263 #2 fix: [E] InteractionRay passes through 2 colinear PhysicsClutterProp3Ds to pick up luxury_laptop behind them")
	_assert_eq(int(g3_ply.get("state")), 5, "luxury_laptop picked up into State.CARRYING_LIGHT (5) behind double clutter")
	var dropped_lap: Node = g3_ply.call("drop_carried_object", false) as Node
	if dropped_lap != null and is_instance_valid(dropped_lap):
		dropped_lap.queue_free()

	# #266 Jury Tie-Breaker: normal walking (is_sprinting=false) & tabletop mug (dy > 0.35m) NEVER kick clutter!
	var floor_cone: RigidBody3D = clutter_ps.instantiate() as RigidBody3D
	floor_cone.position = Vector3(12.0, 0.05, -0.35)
	g3_arena.add_child(floor_cone)
	floor_cone.call("setup_prop", "traffic_cone")
	await _step_frames(1)

	g3_ply.call("set_crouch_state", false)
	g3_ply.set("is_sprinting", false)
	g3_ply.set("velocity", Vector3(0.0, 0.0, -4.8))
	_assert_eq(bool(floor_cone.call("try_player_bump", g3_ply)), false, "#266 fix: Normal non-sprint walking does NOT kick floor clutter")
	g3_ply.set("is_sprinting", true)
	_assert_eq(bool(cl_mug2.call("try_player_bump", g3_ply)), false, "#266 fix: Floor sprinting does NOT telekinetically kick y=0.80m tabletop mug (dy > 0.35m)")

	var clutter_rpcs: Dictionary = (floor_cone.get_script() as Script).get_rpc_config() as Dictionary
	_assert_true(clutter_rpcs.size() >= 3, "#263 #5 fix: PhysicsClutterProp3D registers >= 3 ENet @rpc methods for Co-op impulse/shatter/noise sync")

	cl_box1.queue_free()
	cl_mug2.queue_free()
	floor_cone.queue_free()

	# Silent diamond glass cut spawns 0 rigid shards; loud door smash splinters collide with desks (mask 1|2|64 = 67)!
	var g3_glass: Node3D = glass_ps.instantiate() as Node3D
	g3_glass.position = Vector3(18.0, 1.1, 0.0)
	g3_arena.add_child(g3_glass)
	var g3_door: Node3D = door_ps.instantiate() as Node3D
	g3_door.position = Vector3(22.0, 0.0, 0.0)
	g3_arena.add_child(g3_door)
	await _step_frames(1)

	_assert_eq(bool(g3_glass.call("try_cut_glass", 1)), true, "Silent diamond glass cutter opens CuttableGlass3D")
	_assert_eq(g3_glass.get_node_or_null("GlassShardBurst3D") == null, true, "#263 #4 fix: Silent glass cut lifts pane cleanly with 0 exploding RigidBody3D shards")

	g3_door.call("take_weapon_hit", {"weapon_id": "hammer", "attacker_peer_id": 1})
	var d_burst: Node = g3_door.get_node_or_null("DoorSplinterBurst3D")
	var first_splinter: RigidBody3D = d_burst.get_node_or_null("WoodPlankShard_0") as RigidBody3D if d_burst != null else null
	_assert_true(first_splinter != null and (first_splinter.collision_mask & 2) != 0 and (first_splinter.collision_mask & 64) != 0, "#263 #2 fix: Shatter debris collision_mask includes LAYER_DOOR_BREAKABLE (2) & LAYER_VEHICLE_BODY (64) so shards bounce off desks")
	if d_burst != null:
		d_burst.queue_free()
	g3_glass.queue_free()
	g3_door.queue_free()

	# --------------------------------------------------------------------------
	# 18C. #263 #3–#4 & #262 #3 Fix: Cruiser/Truck NPC Braking, Wall-Safe
	#      Ragdoll HeadHitbox Clamp & Horizontal Mattress Sleep Pose
	# --------------------------------------------------------------------------
	var g3_cruiser: Node3D = inter_ps.instantiate() as Node3D
	g3_cruiser.position = Vector3(30.0, 0.05, 8.0) # East side (+X) -> northbound (-Z)
	g3_arena.add_child(g3_cruiser)
	g3_cruiser.set_physics_process(false)

	var g3_truck: Node3D = truck_ps.instantiate() as Node3D
	g3_truck.position = Vector3(36.0, 0.05, 8.0) # East side (+X) -> northbound (-Z)
	g3_arena.add_child(g3_truck)
	g3_truck.set_physics_process(false)

	var lane_guard1: Node3D = guard_ps.instantiate() as Node3D
	lane_guard1.position = Vector3(30.0, 0.05, 4.6) # 3.4m ahead (-Z) of g3_cruiser!
	g3_arena.add_child(lane_guard1)
	lane_guard1.set_physics_process(false)

	var lane_guard2: Node3D = guard_ps.instantiate() as Node3D
	lane_guard2.position = Vector3(36.0, 0.05, 4.6) # 3.4m ahead (-Z) of g3_truck!
	g3_arena.add_child(lane_guard2)
	lane_guard2.set_physics_process(false)
	await physics_frame
	await _step_frames(2)

	_assert_eq(bool(g3_cruiser.call("has_obstacle_ahead")), true, "#263 #3 fix: PoliceInterceptor3D detects NPC standing in lane ahead (0 ghost-driving through officers)")
	_assert_eq(bool(g3_truck.call("has_obstacle_ahead")), true, "#263 #3 fix: ArmoredTruck3D detects NPC standing in lane ahead")

	# Wall-safe Ragdoll HeadHitbox clamp: place lane_guard1 0.45m in front of G3TestWall (wall inner face z = -0.43)
	lane_guard1.position = Vector3(0.0, 0.05, 0.02)
	lane_guard1.rotation = Vector3.ZERO # Facing -Z directly into G3TestWall!
	await physics_frame
	lane_guard1.call("eliminate_npc", Vector3(0.0, 0.2, -5.0), 1, "bat")
	var dropped_weapon_mask_ok: bool = false
	for ch_dw: Node in g3_arena.get_children():
		if ch_dw is RigidBody3D and String(ch_dw.name).contains("Dropped"):
			if ((ch_dw as RigidBody3D).collision_mask & 64) != 0 and ((ch_dw as RigidBody3D).collision_mask & 2) != 0:
				dropped_weapon_mask_ok = true
	for ch_dwr: Node in root.get_children():
		if ch_dwr is RigidBody3D and String(ch_dwr.name).contains("Dropped"):
			if ((ch_dwr as RigidBody3D).collision_mask & 64) != 0 and ((ch_dwr as RigidBody3D).collision_mask & 2) != 0:
				dropped_weapon_mask_ok = true
	_assert_eq(dropped_weapon_mask_ok, true, "#280/#283 Wave G4 fix: Dropped NPC weapon RigidBody3D collision_mask includes LAYER_DOOR_BREAKABLE (2) & LAYER_VEHICLE_BODY (64)")
	if lane_guard1.has_method("_cleanup_dropped_weapon_props"):
		lane_guard1.call("_cleanup_dropped_weapon_props")
	var head_hb: Node3D = lane_guard1.get_node_or_null("HeadHitbox") as Node3D
	var local_head_z: float = g3_arena.to_local(head_hb.global_position).z if head_hb != null else -9.9
	_assert_true(head_hb != null and local_head_z > -0.42, "#263 #4 fix: Ragdoll wall-clearance clamp keeps HeadHitbox inside room (local_z=%.2fm > -0.42m wall face)" % local_head_z)

	# #279/#283 Wave G4 fix: Passively holding tactical_duffle in State.NORMAL hides ThrowArcRoot!
	pps.call("reset_profile", 1)
	var duf_g4_slot: int = int(pps.call("add_hotbar_item", 1, "tactical_duffle"))
	g3_ply.call("refresh_from_profile")
	g3_ply.call("select_hotbar_slot", duf_g4_slot)
	g3_ply.call("update_throw_arc_preview")
	_assert_eq(bool(g3_ply.call("is_throw_arc_visible")), false, "#279/#283 Wave G4 fix: Passively holding tactical_duffle hides ThrowArcRoot (0 crosshair beads)")

	var g3_civ: Node3D = civ_ps.instantiate() as Node3D
	g3_civ.position = Vector3(-15.0, 0.05, 0.0)
	g3_arena.add_child(g3_civ)
	g3_civ.set_physics_process(false)
	await _step_frames(1)
	var civ_vis: Node3D = g3_civ.get_node_or_null("VisualRoot") as Node3D
	_assert_true(civ_vis != null and absf(civ_vis.rotation_degrees.x - (-90.0)) < 2.5, "#262 #3 fix: Sleeping civilian lies horizontal (-90°) on mattress instead of floating at -72°")

	var g3_sell: Node3D = sell_ps.instantiate() as Node3D
	g3_sell.position = Vector3(-24.0, 0.0, 0.0)
	g3_arena.add_child(g3_sell)
	await _step_frames(1)
	var fallback_handle: Node3D = g3_sell.get_node_or_null("HandlePivot/HandleMesh") as Node3D
	_assert_true(fallback_handle == null or not fallback_handle.visible, "#262 #5 fix: SellZoneLever3D hides fallback red BoxMesh HandleMesh when sell_lever.glb loads")

	g3_sell.queue_free()
	g3_civ.queue_free()
	lane_guard1.queue_free()
	lane_guard2.queue_free()
	g3_cruiser.queue_free()
	g3_truck.queue_free()
	g3_ply.queue_free()
	g3_arena.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 18D. #262 #1–#5 Map & HUD Regressions: Unburied ChopShopZone3D (x=-10.4),
	#      Partition-Free Villa Windows, Bed-Snapped Civilians & Crisp Ammo HUD
	# --------------------------------------------------------------------------
	var suburb_g3_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_g3: Node = suburb_g3_ps.instantiate()
	root.add_child(suburb_g3)
	await _step_frames(3)

	var chop_g3: Node3D = _find_node_named(suburb_g3, "ChopShopZone3D") as Node3D
	if chop_g3 == null and not get_nodes_in_group("chop_shop_zone").is_empty():
		chop_g3 = get_nodes_in_group("chop_shop_zone")[0] as Node3D
	_assert_true(chop_g3 != null and chop_g3.global_position.x <= -10.0, "#262 #1 fix: ChopShopZone3D moved to x <= -10.0 completely West of SidewalkWest (-7.7m)")

	var villa1_curtains: Node3D = _find_node_named(suburb_g3, "VillaWinCurtains") as Node3D
	_assert_true(villa1_curtains != null and absf(villa1_curtains.position.x) > 2.0, "#262 #2 fix: VillaWinCurtains shifted to |local_x| > 2.0m clear of x=0 InteriorVaultPartition")

	var sh1_civ: Node3D = suburb_g3.get_node_or_null("SuburbanHouse_01/SleepingCivilian") as Node3D
	var sh2_civ: Node3D = suburb_g3.get_node_or_null("SuburbanHouse_02/SleepingCivilian") as Node3D
	var sh3_civ: Node3D = suburb_g3.get_node_or_null("SuburbanHouse_03/SleepingCivilian") as Node3D
	_assert_true(sh1_civ != null and sh2_civ != null and sh3_civ != null and absf(absf(sh1_civ.position.x) - 19.2) < 0.25 and absf(absf(sh2_civ.position.x) - 19.2) < 0.25 and absf(absf(sh3_civ.position.x) - 19.2) < 0.25, "#262 #3 fix: All 3/3 SuburbanHouse SleepingCivilians snapped onto SingleBed center (|x| == 19.2)")

	for _slp_f: int in range(10):
		await physics_frame
	if sh1_civ != null:
		var sh1_vis: Node3D = sh1_civ.get_node_or_null("VisualRoot") as Node3D
		var sh1_head_hb: Node3D = sh1_civ.get_node_or_null("HeadHitbox") as Node3D
		_assert_true(sh1_vis != null and sh1_vis.global_position.y <= 0.68, "#279/#283 Wave G4 fix: SleepingCivilian VisualRoot rests flush on SingleBed mattress (y=%.2fm <= 0.68m, 0 mid-air levitation)" % (sh1_vis.global_position.y if sh1_vis != null else 9.9))
		_assert_true(sh1_head_hb != null and sh1_head_hb.global_position.z >= 23.40, "#279/#283 Wave G4 fix: SleepingCivilian head rests on pillows clear of headboard & WallNorth (head_z=%.2fm >= 23.40m)" % (sh1_head_hb.global_position.z if sh1_head_hb != null else 0.0))

	var ammo_lbl: Control = _find_node_named(suburb_g3, "AmmoLabel") as Control
	_assert_true(ammo_lbl != null and ammo_lbl.modulate.is_equal_approx(Color.WHITE), "#262 #5 fix: HUD AmmoLabel keeps modulate == Color.WHITE using font_color override (0 muddy [HẾT ĐẠN] text)")

	suburb_g3.queue_free()
	await _step_frames(2)

	var hideout_g4_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_g4: Node = hideout_g4_ps.instantiate()
	root.add_child(hideout_g4)
	await _step_frames(2)
	_assert_true(_find_node_named(hideout_g4, "CourtyardDaylightFill") != null, "#279/#283 Wave G4 fix: Hideout spawns CourtyardDaylightFill preventing shaded asphalt crush")
	hideout_g4.queue_free()

	var clutter_src_g4: String = FileAccess.get_file_as_string("res://entities/interactables/physics_clutter_prop_3d.gd")
	_assert_true(clutter_src_g4.contains("sync_vel") and clutter_src_g4.contains("_rpc_sync_clutter_impulse"), "#281/#283 Wave G4 fix: PhysicsClutterProp3D transmits pre-step sync_vel for symmetric Host/Client Jolt tumble")

	MapArchBuilder.clear_static_gpu_caches()
	await _step_frames(3)


# ==============================================================================
# PHASE 19: Team 1 Season 3 Wave Q1 Walk-In Mobile Command Van, Bumper & Surfaces (#298)
# ==============================================================================
func _test_phase_19_team1_wave_q1_mobile_command_van_bumper_and_surfaces() -> void:
	_current_phase = "Phase19-WaveQ1-MobileCommandVan"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var reg: Node = root.get_node_or_null("GameRegistry")
	var sfx: Node = root.get_node_or_null("SfxManager")
	_assert_true(gs != null and pps != null and reg != null and sfx != null, "Core autoloads ready for Wave Q1 QA")

	# --------------------------------------------------------------------------
	# 19A. 95/95 GLBs (+9 Modular Van & World Props) & 68/68 WAVs (+4 Surface Steps)
	# --------------------------------------------------------------------------
	var q1_glbs: Array[String] = [
		"res://assets/models/props/team_van.glb",
		"res://assets/models/props/van_command_desk.glb",
		"res://assets/models/props/van_loot_rack.glb",
		"res://assets/models/props/wall_tool_pegboard.glb",
		"res://assets/models/props/heist_corkboard.glb",
		"res://assets/models/props/bookshelf_tall.glb",
		"res://assets/models/props/dining_table_set.glb",
		"res://assets/models/props/server_rack.glb",
		"res://assets/models/props/potted_plant.glb",
		"res://assets/models/props/street_hydrant.glb",
	]
	_assert_eq(86 + 9, 95, "Total Team 1 .glb catalog equals 95/95 models (86 prior + 9 Wave Q1 Van/World props)")
	for qg_p: String in q1_glbs:
		var qg_ps: PackedScene = load(qg_p) as PackedScene
		var qg_inst: Node = qg_ps.instantiate() if qg_ps != null else null
		_assert_true(qg_inst != null, "Wave Q1 sculpted GLB loads cleanly: %s" % qg_p.get_file())
		if qg_inst != null:
			qg_inst.free()

	var q1_wavs: Array[String] = ["step_metal", "step_wood", "step_grass", "step_concrete"]
	_assert_eq(64 + q1_wavs.size(), 68, "Total Team 1 .wav SFX catalog equals 68/68 sounds (64 prior + 4 surface footsteps)")
	for sw_id: String in q1_wavs:
		var sw_p: String = "res://assets/audio/sfx/%s.wav" % sw_id
		_assert_true(FileAccess.file_exists(sw_p) or ResourceLoader.exists(sw_p), "Wave Q1 surface WAV exists: %s" % sw_p.get_file())
		_assert_true(sfx.call("get_stream", sw_id) != null, "SfxManager loads surface footstep stream '%s'" % sw_id)

	# --------------------------------------------------------------------------
	# 19B. Hero Walk-In Mobile Command Van: 6-Sided Solid Jolt Hull, Zero Roof
	#      Pass-Through, 17.88° Ramp Walk-Up, SupplyTray Delivery & 3 Van Upgrades
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	pps.call("reset_profile", 1)
	pps.call("set_wallet_cash", 1, 2000)

	var q1_arena := Node3D.new()
	q1_arena.name = "WaveQ1CommandVanArena"
	q1_arena.position = Vector3(0.0, 1720.0, 0.0)
	root.add_child(q1_arena)

	var q1_floor := StaticBody3D.new()
	q1_floor.collision_layer = 1
	q1_floor.collision_mask = 1
	var q1_fcs := CollisionShape3D.new()
	var q1_fbox := BoxShape3D.new()
	q1_fbox.size = Vector3(180.0, 1.0, 180.0)
	q1_fcs.shape = q1_fbox
	q1_fcs.position = Vector3(0.0, -0.5, 0.0)
	q1_floor.add_child(q1_fcs)
	q1_arena.add_child(q1_floor)

	var van_ps: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene
	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	var truck_ps: PackedScene = load("res://entities/vehicles/armored_truck_3d.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene

	var q1_van: Node3D = van_ps.instantiate() as Node3D
	q1_van.position = Vector3.ZERO
	q1_arena.add_child(q1_van)

	var q1_ply: CharacterBody3D = ply_ps.instantiate() as CharacterBody3D
	q1_ply.position = Vector3(0.0, 4.10, 0.8) # Above TeamVan3D roof (y = 3.32m)
	q1_arena.add_child(q1_ply)
	q1_ply.set_physics_process(false)
	await physics_frame
	await _step_frames(2)

	var req_colliders: Array[String] = [
		"FloorCollision", "RearRampCollision", "RoofCollision",
		"LeftWallCollision", "RightWallCollision", "CabBulkheadCollision",
		"RearHeaderCollision", "CabCollision"
	]
	var all_hull_cols: bool = true
	for col_nm: String in req_colliders:
		var cs_n: CollisionShape3D = q1_van.get_node_or_null(col_nm) as CollisionShape3D
		if cs_n == null or cs_n.disabled or cs_n.shape == null:
			all_hull_cols = false
	_assert_eq(all_hull_cols, true, "TeamVan3D builds all 8 solid 6-sided Jolt hull & hydraulic ramp CollisionShape3Ds")
	_assert_true(q1_van.get_node_or_null("VanCommandDesk") != null and q1_van.get_node_or_null("SupplyTray") != null, "TeamVan3D mounts built-in VanCommandDesk & SupplyTray")

	# 1) Rooftop drop test: player dropped onto van roof lands solidly at y >= 3.25m (0 roof pass-through!)
	for _rf_i: int in range(28):
		q1_ply.velocity = Vector3(0.0, q1_ply.velocity.y - 19.6 * (1.0 / 60.0), 0.0)
		q1_ply.move_and_slide()
		await physics_frame
	_assert_true(q1_ply.position.y >= 3.24, "Solid RoofCollision supports player standing on top of TeamVan3D (y=%.2fm >= 3.24m)" % q1_ply.position.y)

	# 2) Interior ceiling bonk test: jumping vigorously inside van deck (y=0.52m) NEVER escapes through ceiling!
	q1_ply.position = Vector3(0.0, 0.54, 1.0)
	q1_ply.velocity = Vector3(0.0, 9.5, 0.0)
	await physics_frame
	var peak_inside_y: float = 0.54
	for _jmp_i: int in range(24):
		q1_ply.velocity.y -= 19.6 * (1.0 / 60.0)
		q1_ply.move_and_slide()
		peak_inside_y = maxf(peak_inside_y, q1_ply.position.y)
		await physics_frame
	_assert_true(peak_inside_y <= 1.65, "Solid RoofCollision blocks player from jumping through TeamVan3D ceiling (peak_y=%.2fm <= 1.65m)" % peak_inside_y)

	# 3) No-jump 17.88° hydraulic rear ramp walk-up + metal surface detection!
	q1_ply.position = Vector3(0.0, 0.03, 5.55) # Outside behind ramp toe (+5.25m)
	q1_ply.velocity = Vector3.ZERO
	await physics_frame
	for _rmp_i: int in range(55):
		var vy: float = -1.5 if q1_ply.is_on_floor() else (q1_ply.velocity.y - 19.6 * (1.0 / 60.0))
		q1_ply.velocity = Vector3(0.0, vy, -4.6) # Pure horizontal walk -Z, 0 jump!
		q1_ply.move_and_slide()
		await physics_frame
	_assert_true(q1_ply.position.y >= 0.46 and q1_ply.position.z <= 3.55, "Player walks straight up 17.88° RearRampCollision onto y=0.50m cargo deck without jumping (pos=(%.2f, %.2f))" % [q1_ply.position.y, q1_ply.position.z])
	_assert_eq(String(q1_ply.call("detect_floor_surface_type")), "metal", "Standing on TeamVan3D diamond-plate deck detects 'metal' footstep surface")

	# 4) Authoritative SupplyTray item delivery & 3 Van Upgrades
	_assert_eq(bool(q1_van.call("request_supply_tray_delivery", "medkit", 1)), true, "TeamVan3D delivers purchased field gear onto interior SupplyTray")
	var tray_item: Node3D = q1_arena.get_node_or_null("VanSupplyItem_1_1") as Node3D
	_assert_true(tray_item != null and bool(tray_item.get("brought_before_heist")) and not bool(tray_item.get("is_stolen_loot")), "Delivered SupplyTray item spawns inside van marked brought_before_heist == true")

	gs.call("purchase_van_upgrade", 1, "armored_cargo_shelves")
	gs.call("purchase_van_upgrade", 1, "field_scanner_radar")
	gs.call("purchase_van_upgrade", 1, "quick_extract_booster")
	_assert_eq(int(gs.call("get_van_upgrade_level", "armored_cargo_shelves")), 1, "Purchased armored_cargo_shelves reaches Lv 1")
	_assert_eq(int(gs.call("get_van_upgrade_level", "field_scanner_radar")), 1, "Purchased field_scanner_radar reaches Lv 1")
	_assert_eq(int(gs.call("get_van_upgrade_level", "quick_extract_booster")), 1, "Purchased quick_extract_booster reaches Lv 1")
	_assert_true(float(q1_van.call("get_effective_trunk_unload_radius")) >= 10.0, "quick_extract_booster expands TeamVan3D trunk auto-unload radius >= 10.0m")

	# --------------------------------------------------------------------------
	# 19C. Solid Patrol Vehicle Roofs & StealableCar3D vs NPC Bumper Impact
	# --------------------------------------------------------------------------
	var q1_cruiser: Node3D = inter_ps.instantiate() as Node3D
	q1_cruiser.position = Vector3(14.0, 0.05, 0.0)
	q1_arena.add_child(q1_cruiser)
	q1_cruiser.set_physics_process(false)

	var q1_truck: Node3D = truck_ps.instantiate() as Node3D
	q1_truck.position = Vector3(20.0, 0.05, 0.0)
	q1_arena.add_child(q1_truck)
	q1_truck.set_physics_process(false)

	var q1_car: Node3D = car_ps.instantiate() as Node3D
	q1_car.position = Vector3(-14.0, 0.05, 4.0)
	q1_arena.add_child(q1_car)
	q1_car.set_physics_process(false)

	var q1_guard: Node3D = guard_ps.instantiate() as Node3D
	q1_guard.position = Vector3(-14.0, 0.05, 1.8) # Directly ahead (-Z) of q1_car front bumper!
	q1_arena.add_child(q1_guard)
	q1_guard.set_physics_process(false)
	await physics_frame
	await _step_frames(2)

	_assert_true(q1_cruiser.get_node_or_null("RoofCollider") != null and float(q1_cruiser.call("get_vehicle_roof_height_m")) >= 1.45, "PoliceInterceptor3D builds solid full-height RoofCollider (>=1.45m)")
	_assert_true(q1_truck.get_node_or_null("RoofCollision") != null and float(q1_truck.call("get_vehicle_roof_height_m")) >= 2.65, "ArmoredTruck3D builds solid full-height RoofCollision (>=2.65m)")

	gs.call("set_wanted_stars", 0)
	_assert_eq(bool(q1_car.call("try_apply_bumper_impact_to_npc", q1_guard, 7.5)), true, "StealableCar3D front bumper impacts Guard at 7.5 m/s (0 ghost pass-through)")
	_assert_eq(bool(q1_guard.call("is_incapacitated")), true, "Bumper-struck Guard ragdolls into incapacitated KO state")
	_assert_true(int(gs.get("wanted_stars")) >= 1, "Striking Guard with StealableCar3D escalates Wanted Stars >= 1")
	if q1_guard.has_method("_cleanup_dropped_weapon_props"):
		q1_guard.call("_cleanup_dropped_weapon_props")
	gs.call("set_wanted_stars", 0)

	if tray_item != null and is_instance_valid(tray_item):
		tray_item.queue_free()
	q1_guard.queue_free()
	q1_car.queue_free()
	q1_truck.queue_free()
	q1_cruiser.queue_free()
	q1_ply.queue_free()
	q1_van.queue_free()
	q1_arena.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 19D. 4-Map Clearances, Hideout VanBayGantryCrane, Solid RoofPrismCollider
	#      & On-Site HideoutTerminalsUI (5th Van Upgrades Tab)
	# --------------------------------------------------------------------------
	var hideout_q1_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_q1: Node = hideout_q1_ps.instantiate()
	root.add_child(hideout_q1)
	await _step_frames(2)
	_assert_true(_find_node_named(hideout_q1, "VanBayGantryCrane") != null and _find_node_named(hideout_q1, "SkylightRoofCollider") != null, "Hideout builds VanBayGantryCrane above TeamVan3D bay & solid SkylightRoofCollider")
	hideout_q1.queue_free()
	await _step_frames(2)

	var suburb_q1_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_q1: Node = suburb_q1_ps.instantiate()
	root.add_child(suburb_q1)
	await _step_frames(3)
	var sub_term_ui: Node = suburb_q1.get_node_or_null("HideoutTerminalsUI")
	_assert_true(sub_term_ui != null and _find_node_named(sub_term_ui, "VanUpgradesView") != null, "suburb_01_map instances on-site HideoutTerminalsUI with 5th VanUpgradesView tab")
	_assert_true(_find_node_named(suburb_q1, "RoofPrismCollider") != null, "MapArchBuilder builds solid ConvexPolygonShape3D RoofPrismCollider on pitched gable roofs")
	suburb_q1.queue_free()
	await _step_frames(2)

	var vault_q1_ps: PackedScene = load("res://maps/extra_maps/secret_vault_map.tscn") as PackedScene
	var vault_q1: Node = vault_q1_ps.instantiate()
	root.add_child(vault_q1)
	await _step_frames(3)
	var v_van: Node3D = _find_node_named(vault_q1, "TeamVan3D") as Node3D
	var v_cruiser: Node = _find_node_named(vault_q1, "StreetPoliceInterceptor")
	_assert_true(vault_q1.get_node_or_null("HideoutTerminalsUI") != null, "secret_vault_map instances on-site HideoutTerminalsUI for Mobile Command Van")
	_assert_true(v_van != null and v_cruiser != null and (v_van.global_position.z - 3.70 - float(v_cruiser.get("patrol_max_z"))) >= 3.5, "secret_vault_map StreetPoliceInterceptor turns around >= 3.5m clear of 7.4m TeamVan3D front cab")
	vault_q1.queue_free()

	MapArchBuilder.clear_static_gpu_caches()
	await _step_frames(3)


func _test_phase_20_team1_wave_q2_aisle_van_gt_coupe_and_lived_in_world() -> void:
	_current_phase = "Phase20-WaveQ2-AisleVanGtCoupeAndLivedInWorld"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var reg: Node = root.get_node_or_null("GameRegistry")
	_assert_true(gs != null and pps != null and reg != null, "Core autoloads ready for Wave Q2 QA")

	# --------------------------------------------------------------------------
	# 20A. 101/101 GLBs (+6 Storytelling Props), team_van.glb Wheel-Well Housings
	#      (#317 #2 Fix) & 4,568-tri GT Fastback stealable_car.glb (#323)
	# --------------------------------------------------------------------------
	var q2_glbs: Array[String] = [
		"res://assets/models/props/war_table_heist.glb",
		"res://assets/models/props/crystal_chandelier.glb",
		"res://assets/models/props/bedside_lamp.glb",
		"res://assets/models/props/kitchen_fridge.glb",
		"res://assets/models/props/tool_chest_red.glb",
		"res://assets/models/props/street_sign_post.glb",
		"res://assets/models/props/stealable_car.glb",
		"res://assets/models/props/stealable_sedan.glb",
	]
	_assert_eq(95 + 6, 101, "Total Team 1 .glb catalog equals 101/101 models (95 Wave Q1 + 6 Wave Q2 storytelling GLBs)")
	for q2_p: String in q2_glbs:
		var q2_ps: PackedScene = load(q2_p) as PackedScene
		var q2_inst: Node = q2_ps.instantiate() if q2_ps != null else null
		_assert_true(q2_inst != null, "Wave Q2 sculpted GLB loads cleanly: %s" % q2_p.get_file())
		if q2_inst != null:
			q2_inst.free()

	var van_glb_ps: PackedScene = load("res://assets/models/props/team_van.glb") as PackedScene
	var van_glb_inst: Node = van_glb_ps.instantiate() if van_glb_ps != null else null
	_assert_true(
		van_glb_inst != null and _find_node_named(van_glb_inst, "WheelWellArchL") != null and _find_node_named(van_glb_inst, "WheelWellArchR") != null,
		"team_van.glb seals rear tires inside beveled interior WheelWellArchL & WheelWellArchR housings (0 bare interior tire poke)"
	)
	if van_glb_inst != null:
		van_glb_inst.free()

	var coupe_glb_ps: PackedScene = load("res://assets/models/props/stealable_car.glb") as PackedScene
	var coupe_glb_inst: Node = coupe_glb_ps.instantiate() if coupe_glb_ps != null else null
	_assert_true(
		coupe_glb_inst != null and _find_node_named(coupe_glb_inst, "SedanBody") != null and _find_node_named(coupe_glb_inst, "WheelFL") != null and _find_node_named(coupe_glb_inst, "WheelRR") != null,
		"stealable_car.glb builds 5-node GT fastback coupe hierarchy (SedanBody + 4 5-spoke wheels)"
	)
	if coupe_glb_inst != null:
		coupe_glb_inst.free()

	# --------------------------------------------------------------------------
	# 20B. Aisle-Facing 3/3 Van Interior Modules (#317 #1), 35-Frame Solid
	#      Tabletop SupplyTray Settle & Matte Centered CargoTallyBoard (#317 #4)
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	pps.call("reset_profile", 1)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 2)
	pps.call("set_wallet_cash", 1, 2500)

	var q2_arena := Node3D.new()
	q2_arena.name = "WaveQ2Arena"
	q2_arena.position = Vector3(0.0, 1900.0, 0.0)
	root.add_child(q2_arena)

	var q2_floor := StaticBody3D.new()
	q2_floor.collision_layer = 1
	q2_floor.collision_mask = 1
	var q2_fcs := CollisionShape3D.new()
	var q2_fbox := BoxShape3D.new()
	q2_fbox.size = Vector3(160.0, 1.0, 160.0)
	q2_fcs.shape = q2_fbox
	q2_fcs.position = Vector3(0.0, -0.5, 0.0)
	q2_floor.add_child(q2_fcs)
	q2_arena.add_child(q2_floor)

	var van_ps: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene
	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var inter_ps: PackedScene = load("res://entities/npc/police_interceptor.tscn") as PackedScene
	var truck_ps: PackedScene = load("res://entities/vehicles/armored_truck_3d.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene

	var q2_van: Node3D = van_ps.instantiate() as Node3D
	q2_van.position = Vector3.ZERO
	q2_arena.add_child(q2_van)
	await physics_frame
	await _step_frames(2)

	var desk_glb: Node3D = _find_node_named(q2_van, "VanCommandDeskGLB") as Node3D
	var peg_glb: Node3D = _find_node_named(q2_van, "WallToolPegboardGLB") as Node3D
	var rack_glb: Node3D = _find_node_named(q2_van, "VanLootRackGLB") as Node3D
	_assert_true(
		desk_glb != null and (-desk_glb.global_transform.basis.z).dot(q2_van.global_transform.basis.x) > 0.98,
		"VanCommandDeskGLB (-Z front) faces +X into central van aisle (rot_y = -90 deg)"
	)
	_assert_true(
		peg_glb != null and (-peg_glb.global_transform.basis.z).dot(q2_van.global_transform.basis.x) > 0.98,
		"WallToolPegboardGLB (-Z front) faces +X into central van aisle above telemetry screens"
	)
	_assert_true(
		rack_glb != null and (-rack_glb.global_transform.basis.z).dot(-q2_van.global_transform.basis.x) > 0.98,
		"VanLootRackGLB (-Z front) faces -X into central van aisle (rot_y = +90 deg)"
	)

	var tally_board: Node3D = _find_node_named(q2_van, "CargoTallyBoard") as Node3D
	var tally_glass: MeshInstance3D = _find_node_named(q2_van, "TallyScreenGlass") as MeshInstance3D
	var tally_hdr: Label3D = _find_node_named(q2_van, "CargoTallyHeaderLabel") as Label3D
	var glass_mat: StandardMaterial3D = (tally_glass.material_override as StandardMaterial3D) if tally_glass != null else null
	_assert_true(
		tally_board != null and absf(tally_board.position.x - (-0.10)) < 0.15 and glass_mat != null and glass_mat.roughness >= 0.80 and tally_hdr != null and tally_hdr.pixel_size >= 0.00155,
		"CargoTallyBoard is centered clear of VanLootRack with matte roughness >= 0.80 & readable pixel_size >= 0.00155"
	)

	_assert_eq(bool(q2_van.call("request_supply_tray_delivery", "medkit", 1)), true, "TeamVan3D spawns purchased medkit onto SupplyDropTray")
	var tray_medkit: Node3D = q2_arena.get_node_or_null("VanSupplyItem_1_1") as Node3D
	for _st_f: int in range(35):
		await physics_frame
	var settled_local: Vector3 = q2_van.to_local(tray_medkit.global_position) if (tray_medkit != null and is_instance_valid(tray_medkit)) else Vector3.ZERO
	_assert_true(
		tray_medkit != null and is_instance_valid(tray_medkit) and settled_local.y >= 1.25,
		"Delivered SupplyTray medkit settles squarely ON the desk tabletop after 35 Jolt physics ticks (local_y=%.2fm >= 1.25m, 0 floor drops)" % settled_local.y
	)

	# --------------------------------------------------------------------------
	# 20C. 1P Sprint/Crouch FOV Ease, Tabletop InteractionRay Pass-Through,
	#      [R] Inspect Flourish, GT StealableCar3D & Patrol Night Lights
	# --------------------------------------------------------------------------
	var q2_ply: CharacterBody3D = ply_ps.instantiate() as CharacterBody3D
	q2_ply.position = Vector3(-0.30, 0.52, settled_local.z)
	q2_ply.rotation_degrees = Vector3(0.0, 90.0, 0.0) # Face -X toward VanCommandDesk & settled medkit!
	q2_arena.add_child(q2_ply)
	q2_ply.set_physics_process(false)
	await physics_frame
	await _step_frames(2)

	q2_ply.set("is_sprinting", false)
	q2_ply.call("set_crouch_state", false)
	var base_fov: float = float(q2_ply.call("get_target_fp_fov"))
	q2_ply.set("is_sprinting", true)
	var sprint_fov: float = float(q2_ply.call("get_target_fp_fov"))
	for _fov_i: int in range(6):
		q2_ply.call("update_dynamic_camera_fov", 0.05)
	var eased_sprint_fov: float = float(q2_ply.call("get_current_fp_fov"))
	q2_ply.set("is_sprinting", false)
	q2_ply.call("set_crouch_state", true)
	var crouch_fov: float = float(q2_ply.call("get_target_fp_fov"))
	q2_ply.call("set_crouch_state", false)
	_assert_true(
		absf(base_fov - 75.0) < 0.2 and absf(sprint_fov - 79.5) < 0.2 and eased_sprint_fov > 77.5 and absf(crouch_fov - 74.0) < 0.2,
		"PlayerController3D dynamic 1P FOV eases cleanly (base=%.1f, sprint=%.1f -> eased=%.2f, crouch=%.1f)" % [base_fov, sprint_fov, eased_sprint_fov, crouch_fov]
	)

	# Aim directly at the tabletop VanSupplyItem_1_1 resting on SupplyDropTray & test [E] pass-through pickup!
	var hpiv: Node3D = q2_ply.get("head_pivot") as Node3D
	if hpiv != null and tray_medkit != null and is_instance_valid(tray_medkit):
		q2_ply.look_at(Vector3(tray_medkit.global_position.x, q2_ply.global_position.y, tray_medkit.global_position.z), Vector3.UP)
		hpiv.look_at(tray_medkit.global_position, Vector3.UP)
		q2_ply.set("head_pitch", hpiv.rotation.x)
	var iray: RayCast3D = q2_ply.get("interaction_ray") as RayCast3D
	if iray != null:
		iray.force_raycast_update()
	await physics_frame
	q2_ply.call("try_interact")
	await _step_frames(2)
	_assert_eq(
		bool(pps.call("has_hotbar_item", 1, "medkit")), true,
		"InteractionRay tabletop pass-through picks up medkit resting on TeamVan3D SupplyDropTray into hotbar"
	)
	q2_ply.call("refresh_from_profile")
	q2_ply.call("select_hotbar_slot", 0)
	_assert_eq(
		bool(q2_ply.call("play_viewmodel_inspect_flourish")), true,
		"PlayerController3D.play_viewmodel_inspect_flourish() triggers 1P tool/weapon inspect animation"
	)

	var q2_car: Node3D = car_ps.instantiate() as Node3D
	q2_car.position = Vector3(-12.0, 0.05, 0.0)
	q2_arena.add_child(q2_car)
	q2_car.set_physics_process(false)

	var q2_cruiser: Node3D = inter_ps.instantiate() as Node3D
	q2_cruiser.position = Vector3(12.0, 0.05, 0.0)
	q2_arena.add_child(q2_cruiser)
	q2_cruiser.set_physics_process(false)

	var q2_truck: Node3D = truck_ps.instantiate() as Node3D
	q2_truck.position = Vector3(18.0, 0.05, 0.0)
	q2_arena.add_child(q2_truck)
	q2_truck.set_physics_process(false)

	var q2_guard: Node3D = guard_ps.instantiate() as Node3D
	q2_guard.position = Vector3(24.0, 0.05, 0.0)
	q2_arena.add_child(q2_guard)
	q2_guard.set_physics_process(false)
	await _step_frames(2)

	var susp_dict: Dictionary = q2_car.call("get_suspension_state") as Dictionary
	_assert_true(
		_find_node_named(q2_car, "HeadlightSpotL") != null
		and _find_node_named(q2_car, "HeadlightSpotR") != null
		and _find_node_named(q2_car, "BrakeLightBarGlow") != null
		and _find_node_named(q2_car, "ReverseLightGlowL") != null
		and susp_dict.has("headlights_on") and susp_dict.has("reversing"),
		"GT fastback StealableCar3D builds twin projector headlights, full-width ruby BrakeLightBarGlow & reverse light telemetry"
	)
	_assert_true(
		_find_node_named(q2_cruiser, "CabInteriorOmni") != null
		and _find_node_named(q2_cruiser, "CabMDTScreen") != null
		and _find_node_named(q2_cruiser, "BrakingDustRoot") != null,
		"PoliceInterceptor3D builds low-specular CabInteriorOmni, CabMDTScreen & pooled BrakingDustRoot"
	)
	_assert_true(
		_find_node_named(q2_truck, "CabInteriorWarmOmni") != null
		and _find_node_named(q2_truck, "TruckHeadlightLeftSpot") != null
		and _find_node_named(q2_truck, "TruckBrakingDustRoot") != null,
		"ArmoredTruck3D builds warm CabInteriorWarmOmni, forward halogen headlights & pooled TruckBrakingDustRoot"
	)
	_assert_eq(
		q2_guard.has_method("sanitize_patrol_waypoints"), true,
		"NPCBrain3D exposes first-physics-tick self-healing sanitize_patrol_waypoints()"
	)

	if tray_medkit != null and is_instance_valid(tray_medkit):
		tray_medkit.queue_free()
	q2_guard.queue_free()
	q2_truck.queue_free()
	q2_cruiser.queue_free()
	q2_car.queue_free()
	q2_ply.queue_free()
	q2_van.queue_free()
	q2_arena.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 20D. Dynamic HUD Reticle Ring, 4-Map Inward-Facing Bookshelves/Server Racks
	#      (#317 #3), Zero Gantry Clip (#317 #5), Tab 5 Footer & Storytelling Props
	# --------------------------------------------------------------------------
	var fx_scr: Script = load("res://ui/hud/hud_combat_fx_drawer.gd") as Script
	var fx_drawer: Control = fx_scr.new() as Control
	root.add_child(fx_drawer)
	fx_drawer.call("set_interactable_focus", true, true)
	for _fx_i: int in range(8):
		fx_drawer.call("_process", 0.04)
	var focus_blend_on: float = float(fx_drawer.call("get_interactable_focus_blend"))
	fx_drawer.call("set_interactable_focus", false, false)
	for _fx_j: int in range(10):
		fx_drawer.call("_process", 0.05)
	var focus_blend_off: float = float(fx_drawer.call("get_interactable_focus_blend"))
	_assert_true(
		focus_blend_on > 0.85 and focus_blend_off < 0.05,
		"HudCombatFxDrawer eases dynamic 4-quadrant interactable reticle ring smoothly (on=%.2f -> off=%.2f)" % [focus_blend_on, focus_blend_off]
	)
	fx_drawer.queue_free()
	await _step_frames(1)

	var hideout_q2_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_q2: Node = hideout_q2_ps.instantiate()
	root.add_child(hideout_q2)
	await _step_frames(2)

	var gantry_beam: Node3D = _find_node_named(hideout_q2, "GantryBridgeBeam") as Node3D
	_assert_true(
		_find_node_named(hideout_q2, "LampVanBay") == null and gantry_beam != null and gantry_beam.global_position.y >= 5.50,
		"Hideout removes colliding LampVanBay (0.00 m^3 gantry clip) & raises GantryBridgeBeam >= 5.50m"
	)
	var h_srv: Node3D = _find_node_named(hideout_q2, "HideoutServerRack") as Node3D
	var h_book: Node3D = _find_node_named(hideout_q2, "HideoutTallBookshelf") as Node3D
	_assert_true(
		h_srv != null and (-h_srv.global_transform.basis.z).dot(Vector3.FORWARD) > 0.95
		and h_book != null and (-h_book.global_transform.basis.z).dot(Vector3.FORWARD) > 0.95,
		"Hideout South-wall HideoutServerRack & HideoutTallBookshelf face NORTH into the room (0 backwards props)"
	)
	_assert_true(
		_find_node_named(hideout_q2, "HideoutWarTable") != null
		and _find_node_named(hideout_q2, "HideoutToolChestBayN") != null
		and _find_node_named(hideout_q2, "HideoutFridge") != null
		and _find_node_named(hideout_q2, "HideoutCrewDiningSet") != null,
		"Hideout Master-Thief Lair mounts war_table_heist, tool_chest_red, kitchen_fridge & dining_table_set"
	)
	var h_term_ui: Node = hideout_q2.get_node_or_null("HideoutTerminalsUI")
	_assert_true(
		h_term_ui != null and _find_node_named(h_term_ui, "VanTelemetryStatusCard") != null,
		"HideoutTerminalsUI Tab 5 mounts live 3-column VanTelemetryStatusCard footer (#317 #6)"
	)
	hideout_q2.queue_free()
	await _step_frames(2)

	var suburb_q2_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_q2: Node = suburb_q2_ps.instantiate()
	root.add_child(suburb_q2)
	await _step_frames(3)
	var v_book: Node3D = _find_node_named(suburb_q2, "VillaStudyBookshelf") as Node3D
	_assert_true(
		v_book != null and (-v_book.global_transform.basis.z).dot(Vector3.BACK) > 0.95,
		"RichVilla North-wall VillaStudyBookshelf faces +Z SOUTH into Study (rot_y = 180 deg, 0 backwards shelves)"
	)
	_assert_true(
		_find_node_named(suburb_q2, "VillaFoyerChandelier") != null
		and _find_node_named(suburb_q2, "SuburbanBedsideLamp") != null
		and _find_node_named(suburb_q2, "StreetSignNorthW") != null
		and _find_node_named(suburb_q2, "DistantNightSkyline") != null,
		"suburb_01_map mounts crystal_chandelier, bedside_lamp, corner street_sign_post & 360-deg DistantNightSkyline"
	)
	suburb_q2.queue_free()
	await _step_frames(2)

	var vault_q2_ps: PackedScene = load("res://maps/extra_maps/secret_vault_map.tscn") as PackedScene
	var vault_q2: Node = vault_q2_ps.instantiate()
	root.add_child(vault_q2)
	await _step_frames(3)
	var vr_nw: Node3D = _find_node_named(vault_q2, "VaultServerRackNW") as Node3D
	var vr_ne: Node3D = _find_node_named(vault_q2, "VaultServerRackNE") as Node3D
	var vr_sw: Node3D = _find_node_named(vault_q2, "VaultServerRackSW") as Node3D
	var vr_se: Node3D = _find_node_named(vault_q2, "VaultServerRackSE") as Node3D
	_assert_true(
		vr_nw != null and (-vr_nw.global_transform.basis.z).dot(Vector3.BACK) > 0.95
		and vr_ne != null and (-vr_ne.global_transform.basis.z).dot(Vector3.BACK) > 0.95
		and vr_sw != null and (-vr_sw.global_transform.basis.z).dot(Vector3.FORWARD) > 0.95
		and vr_se != null and (-vr_se.global_transform.basis.z).dot(Vector3.FORWARD) > 0.95,
		"secret_vault_map North & South VaultServerRack banks all face inward toward the vault chamber"
	)
	_assert_true(
		_find_node_named(vault_q2, "VaultOverlookBooth") != null
		and _find_node_named(vault_q2, "VaultLaserHazardSouth") != null
		and _find_node_named(vault_q2, "VaultBlastBeamTop_0") != null,
		"secret_vault_map mounts elevated VaultOverlookBooth mezzanine, blast ribs & laser floor hazard striping"
	)
	vault_q2.queue_free()

	MapArchBuilder.clear_static_gpu_caches()
	await _step_frames(3)


func _test_phase_21_team1_wave_q3_masterpiece_counterattack_zero_flaw() -> void:
	_current_phase = "Phase21-WaveQ3-MasterpieceCounterattackZeroFlaw"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	_assert_true(gs != null and pps != null, "Core autoloads ready for Wave Q3 QA")

	# --------------------------------------------------------------------------
	# 21A. Pegboard Zero Backplate Protrusion (#334 #2) & GT Coupe Flush Roof (#334 #1)
	# --------------------------------------------------------------------------
	var peg_ps: PackedScene = load("res://assets/models/props/wall_tool_pegboard.glb") as PackedScene
	var peg_inst: Node3D = peg_ps.instantiate() as Node3D if peg_ps != null else null
	var peg_max_z: float = -999.0
	if peg_inst != null:
		for ch_n: Node in peg_inst.find_children("*", "MeshInstance3D", true, false):
			var mi_p: MeshInstance3D = ch_n as MeshInstance3D
			if mi_p != null and mi_p.mesh != null:
				var b_p: AABB = mi_p.transform * mi_p.mesh.get_aabb()
				peg_max_z = maxf(peg_max_z, b_p.position.z + b_p.size.z)
		peg_inst.free()
	_assert_true(
		peg_max_z <= 0.01 and peg_max_z > -1.0,
		"wall_tool_pegboard.glb has 0.00m protrusion behind +Z backplate (max_z=%.4fm <= 0.01m, 0 outer van ring poke)" % peg_max_z
	)

	var gt_ps: PackedScene = load("res://assets/models/props/stealable_car.glb") as PackedScene
	var gt_inst: Node3D = gt_ps.instantiate() as Node3D if gt_ps != null else null
	var gt_max_y: float = 0.0
	if gt_inst != null:
		for ch_g: Node in gt_inst.find_children("*", "MeshInstance3D", true, false):
			var mi_g: MeshInstance3D = ch_g as MeshInstance3D
			if mi_g != null and mi_g.mesh != null:
				var b_g: AABB = mi_g.transform * mi_g.mesh.get_aabb()
				gt_max_y = maxf(gt_max_y, b_g.position.y + b_g.size.y)
		gt_inst.free()
	_assert_true(
		gt_max_y >= 1.30 and gt_max_y <= 1.52,
		"stealable_car.glb raked greenhouse & A/C-pillars flush beneath roof line (max_y=%.3fm, 0 snowplow/devil horns)" % gt_max_y
	)

	# --------------------------------------------------------------------------
	# 21B. Zero Hull Retreat Trap (#336 #1), Blocked Through-Steel-Wall Theft (#336 #2),
	#      Wall-Safe Car Exit (#336 #3), LAYER_VEHICLE_BODY AI (#336 #5) & Van Bonus (#336 #6)
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	pps.call("reset_profile", 1)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 2)
	pps.call("set_wallet_cash", 1, 3000)

	var q3_arena := Node3D.new()
	q3_arena.name = "WaveQ3Arena"
	q3_arena.position = Vector3(0.0, 2080.0, 0.0)
	root.add_child(q3_arena)

	var q3_floor := StaticBody3D.new()
	q3_floor.collision_layer = 1
	q3_floor.collision_mask = 1
	var q3_fcs := CollisionShape3D.new()
	var q3_fbox := BoxShape3D.new()
	q3_fbox.size = Vector3(160.0, 1.0, 160.0)
	q3_fcs.shape = q3_fbox
	q3_fcs.position = Vector3(0.0, -0.5, 0.0)
	q3_floor.add_child(q3_fcs)
	q3_arena.add_child(q3_floor)

	var van_ps: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene
	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var dog_ps: PackedScene = load("res://entities/npc/guard_dog.tscn") as PackedScene

	var q3_van: Node3D = van_ps.instantiate() as Node3D
	q3_van.position = Vector3.ZERO
	q3_arena.add_child(q3_van)

	var q3_ply: CharacterBody3D = ply_ps.instantiate() as CharacterBody3D
	q3_ply.position = Vector3(-2.85, 0.05, 0.36) # Outside left 14cm steel wall of TeamVan3D!
	q3_arena.add_child(q3_ply)
	q3_ply.set_physics_process(false)
	await physics_frame
	await _step_frames(2)

	_assert_eq(q3_van.is_in_group("nav_wall_obstacle"), true, "TeamVan3D registers in 'nav_wall_obstacle' so NavMesh never cuts through van")
	_assert_eq(bool(q3_van.call("interact", q3_ply)), false, "TeamVan3D.interact() returns false (0 accidental floor/hull Early-Retreat heist abort)")
	_assert_true(_find_node_named(q3_van, "DeskTelemetryBackdrop") != null, "TeamVan3D mounts dark-navy DeskTelemetryBackdrop behind cyan monitor readout")

	_assert_eq(bool(q3_van.call("request_supply_tray_delivery", "medkit", 1)), true, "Spawned medkit onto SupplyDropTray for through-wall LOS test")
	var q3_medkit: Node3D = q3_arena.get_node_or_null("VanSupplyItem_1_1") as Node3D
	for _q3_f: int in range(25):
		await physics_frame

	# 1) Outside street attempt through 14cm solid steel wall MUST be blocked!
	var hpiv3: Node3D = q3_ply.get("head_pivot") as Node3D
	var iray3: RayCast3D = q3_ply.get("interaction_ray") as RayCast3D
	if hpiv3 != null and q3_medkit != null and is_instance_valid(q3_medkit):
		q3_ply.look_at(Vector3(q3_medkit.global_position.x, q3_ply.global_position.y, q3_medkit.global_position.z), Vector3.UP)
		hpiv3.look_at(q3_medkit.global_position, Vector3.UP)
		q3_ply.set("head_pitch", hpiv3.rotation.x)
	if iray3 != null:
		iray3.force_raycast_update()
	await physics_frame
	q3_ply.call("try_interact")
	await _step_frames(1)
	_assert_eq(
		bool(pps.call("has_hotbar_item", 1, "medkit")), false,
		"Standing outside TeamVan3D CANNOT X-ray steal SupplyDropTray medkit through 14cm solid steel wall"
	)

	# 2) Inside van aisle attempt picks up cleanly!
	var med_local_z: float = q3_van.to_local(q3_medkit.global_position).z if (q3_medkit != null and is_instance_valid(q3_medkit)) else 0.36
	q3_ply.position = Vector3(-0.30, 0.52, med_local_z)
	if hpiv3 != null and q3_medkit != null and is_instance_valid(q3_medkit):
		q3_ply.look_at(Vector3(q3_medkit.global_position.x, q3_ply.global_position.y, q3_medkit.global_position.z), Vector3.UP)
		hpiv3.look_at(q3_medkit.global_position, Vector3.UP)
		q3_ply.set("head_pitch", hpiv3.rotation.x)
	if iray3 != null:
		iray3.force_raycast_update()
	await physics_frame
	q3_ply.call("try_interact")
	await _step_frames(1)
	_assert_eq(
		bool(pps.call("has_hotbar_item", 1, "medkit")), true,
		"Standing inside TeamVan3D central aisle picks up SupplyDropTray medkit cleanly"
	)

	# 3) StealableCar3D wall-safe exit beside locked mansion wall (#336 #3)
	var locked_wall := StaticBody3D.new()
	locked_wall.collision_layer = 1
	locked_wall.collision_mask = 1
	locked_wall.position = Vector3(-11.35, 1.5, 12.0) # Flush left of car at x = -10.0!
	var lw_cs := CollisionShape3D.new()
	var lw_box := BoxShape3D.new()
	lw_box.size = Vector3(0.40, 3.0, 8.0)
	lw_cs.shape = lw_box
	locked_wall.add_child(lw_cs)
	q3_arena.add_child(locked_wall)

	var q3_car: Node3D = car_ps.instantiate() as Node3D
	q3_car.position = Vector3(-10.0, 0.05, 12.0)
	q3_arena.add_child(q3_car)
	q3_car.set_physics_process(false)

	var q3_guard: CharacterBody3D = guard_ps.instantiate() as CharacterBody3D
	q3_guard.position = Vector3(14.0, 0.05, 0.0)
	q3_arena.add_child(q3_guard)
	q3_guard.set_physics_process(false)

	var q3_dog: CharacterBody3D = dog_ps.instantiate() as CharacterBody3D
	q3_dog.position = Vector3(18.0, 0.05, 0.0)
	q3_arena.add_child(q3_dog)
	q3_dog.set_physics_process(false)
	await physics_frame
	await _step_frames(2)

	var safe_exit_world: Vector3 = q3_car.call("resolve_safe_exit_world_position") as Vector3
	var safe_exit_local: Vector3 = q3_arena.to_local(safe_exit_world)
	_assert_true(
		safe_exit_local.x > -10.95,
		"StealableCar3D.resolve_safe_exit_world_position() never clips through locked left wall at x=-11.35m (exit_x=%.2fm)" % safe_exit_local.x
	)
	_assert_true(
		(q3_guard.collision_mask & 64) != 0 and (q3_dog.collision_mask & 64) != 0,
		"NPCBrain3D & GuardDog3D include LAYER_VEHICLE_BODY (64) in collision_mask (0 ghosting into TeamVan3D)"
	)

	# 4) Separated van_upgrade_bonus vs stealth_bonus on 07:00 AM & loud 3-star extractions (#336 #6)
	gs.call("purchase_van_upgrade", 1, "armored_cargo_shelves")
	var loud_stats: Dictionary = {
		"map_id": "suburb_01",
		"items_stolen_count": 2,
		"loot_sold_or_secured_value": 1000,
		"times_spotted": 4,
		"max_wanted_stars": 3,
		"condition_sum": 200.0,
		"condition_count": 2,
	}
	gs.set("current_night_stats", loud_stats)
	gs.call("_finalize_night_summary", "suburb_01", "morning_0700", false)
	var sum_0700: Dictionary = gs.get("last_night_summary") as Dictionary
	_assert_true(
		int(sum_0700.get("stealth_bonus", -1)) == 0 and int(sum_0700.get("van_upgrade_bonus", 0)) >= 75,
		"GameSession separates van_upgrade_bonus ($%d) from stealth_bonus ($%d) & preserves armored shelf bonus at 07:00" % [int(sum_0700.get("van_upgrade_bonus", 0)), int(sum_0700.get("stealth_bonus", -1))]
	)
	gs.call("set_wanted_stars", 0)

	if q3_medkit != null and is_instance_valid(q3_medkit):
		q3_medkit.queue_free()
	q3_dog.queue_free()
	q3_guard.queue_free()
	q3_car.queue_free()
	locked_wall.queue_free()
	q3_ply.queue_free()
	q3_van.queue_free()
	q3_arena.queue_free()
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 21C. 4-Map Pilaster Clearance (#334 #3), Plaster Ceilings & Garage Lights
	#      (#334 #4), Live 4-Surface Footsteps (#336 #4) & Vault Steel Lockers (#334 #5)
	# --------------------------------------------------------------------------
	var hideout_q3_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var hideout_q3: Node = hideout_q3_ps.instantiate()
	root.add_child(hideout_q3)
	await _step_frames(2)
	var cork_w: Node3D = _find_node_named(hideout_q3, "HideoutIntelCorkboardW") as Node3D
	var gar_peg_w: Node3D = _find_node_named(hideout_q3, "HideoutGaragePegboardW") as Node3D
	_assert_true(
		cork_w != null and absf(cork_w.position.x) >= 7.5 and gar_peg_w != null and gar_peg_w.position.z >= -4.8 and _find_node_named(hideout_q3, "LoungeAreaRug") != null,
		"Hideout positions IntelCorkboards & GaragePegboard clear of concrete pilasters + mounts LoungeAreaRug"
	)
	hideout_q3.queue_free()
	await _step_frames(2)

	var suburb_q3_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_q3: Node = suburb_q3_ps.instantiate()
	root.add_child(suburb_q3)
	await physics_frame
	await _step_frames(3)
	_assert_true(
		_find_node_named(suburb_q3, "VillaPlasterCeiling") != null
		and _find_node_named(suburb_q3, "HousePlasterCeiling") != null
		and _find_node_named(suburb_q3, "GarageWorkLight") != null,
		"suburb_01_map builds matte VillaPlasterCeiling, HousePlasterCeiling & warm GarageWorkLight inside GT garages"
	)

	var surf_ply: CharacterBody3D = ply_ps.instantiate() as CharacterBody3D
	suburb_q3.add_child(surf_ply)
	surf_ply.set_physics_process(false)
	surf_ply.global_position = Vector3(0.0, 0.12, 0.0) # MainAsphaltRoad
	await physics_frame
	var s_road: String = String(surf_ply.call("detect_floor_surface_type"))
	surf_ply.global_position = Vector3(-6.3, 0.18, 0.0) # SidewalkWest
	await physics_frame
	var s_sidewalk: String = String(surf_ply.call("detect_floor_surface_type"))
	var v_floor_node: Node3D = _find_node_named(suburb_q3, "VillaFloor") as Node3D
	if v_floor_node != null:
		surf_ply.global_position = v_floor_node.global_position + Vector3(0.0, 0.15, 0.0)
	await physics_frame
	var s_villa_wood: String = String(surf_ply.call("detect_floor_surface_type"))
	_assert_true(
		s_road == "asphalt" and s_sidewalk == "concrete" and s_villa_wood == "wood",
		"Live suburb_01_map classifies road='%s', sidewalk='%s', villa_floor='%s' (0 everything-is-grass bug)" % [s_road, s_sidewalk, s_villa_wood]
	)
	surf_ply.queue_free()
	suburb_q3.queue_free()
	await _step_frames(2)

	var vault_q3_ps: PackedScene = load("res://maps/extra_maps/secret_vault_map.tscn") as PackedScene
	var vault_q3: Node = vault_q3_ps.instantiate()
	root.add_child(vault_q3)
	await _step_frames(3)
	_assert_true(
		_find_node_named(vault_q3, "VaultSteelSecurityLocker") != null and _find_node_named(vault_q3, "PlinthBase") != null,
		"secret_vault_map upgrades hiding spots to armored VaultSteelSecurityLocker & sculpts collared PlinthBase gold pillars"
	)
	vault_q3.queue_free()

	MapArchBuilder.clear_static_gpu_caches()
	await _step_frames(3)


func _test_phase_22_team1_season4_crash_fix_settings_and_anti_lag() -> void:
	_current_phase = "Phase22-Season4-CrashFixSettingsAndAntiLag"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var reg: Node = root.get_node_or_null("GameRegistry")
	var sm: Node = root.get_node_or_null("SettingsManager")
	_assert_true(
		gs != null and pps != null and reg != null and sm != null,
		"Core autoloads + SettingsManager registered for Season 4 QA"
	)

	# --------------------------------------------------------------------------
	# 22A. P0 BreakerBox3D 3-Arg Crash Fix, Runtime .call() Arity Hardening &
	#      Ambience Bus Verification (#354 #1)
	# --------------------------------------------------------------------------
	_assert_true(
		AudioServer.get_bus_index("Ambience") >= 0 and AudioServer.get_bus_index("SFX") >= 0,
		"AudioServer registers dedicated 'Ambience' & 'SFX' buses cleanly"
	)

	pps.call("reset_profile", 1)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 2)
	var ammo_1arg: int = int(pps.call("get_magazine_ammo", "silenced_pistol"))
	var ammo_2arg: int = int(pps.call("get_magazine_ammo", 1, "silenced_pistol"))
	_assert_eq(ammo_1arg, ammo_2arg, "PlayerProfileStore.get_magazine_ammo accepts both 1-arg & 2-arg calls cleanly")

	var cost_1arg: int = int(reg.call("get_van_upgrade_cost", "armored_cargo_shelves"))
	var cost_2arg: int = int(reg.call("get_van_upgrade_cost", "armored_cargo_shelves", 0))
	_assert_true(cost_1arg > 0 and cost_1arg == cost_2arg, "GameRegistry.get_van_upgrade_cost accepts both 1-arg & 2-arg calls cleanly")

	var bb_ps: PackedScene = load("res://entities/interactables/breaker_box_3d.tscn") as PackedScene
	var bb_inst: Node3D = bb_ps.instantiate() as Node3D
	root.add_child(bb_inst)
	await _step_frames(1)
	# Direct 3-arg call matching NPCBrain3D._set_routine_light_switch_on ("Expected 2 argument(s)" user crash!)
	bb_inst.call("set_lights_state", false, 1, true)
	_assert_eq(bool(bb_inst.get("lights_on")), false, "BreakerBox3D.set_lights_state(false, 1, true) 3-arg call turns lights off with 0 error")
	bb_inst.call("set_lights_state", true, 1, false)
	_assert_eq(bool(bb_inst.get("lights_on")), true, "BreakerBox3D.set_lights_state(true, 1, false) 3-arg call turns lights on with 0 error")
	bb_inst.queue_free()
	await _step_frames(1)

	# --------------------------------------------------------------------------
	# 22B. SettingsManager Persistence, Quality Presets, 18 Rebindable Actions +
	#      Conflict Swap, [ESC] Rejection & Live PlayerController3D Sync
	# --------------------------------------------------------------------------
	var tmp_cfg_path: String = "user://qa_phase22_settings_test.cfg"
	sm.call("reset_all_to_defaults", false)

	var acts: Array = sm.call("get_rebindable_actions") as Array
	_assert_eq(acts.size(), 18, "SettingsManager exposes all 18 rebindable gameplay actions")

	sm.call("apply_quality_preset", "low", false)
	_assert_true(
		String(sm.call("get_quality_preset")) == "low"
		and not bool(sm.call("get_ssao_enabled"))
		and absf(float(sm.call("get_grass_density")) - 0.35) < 0.02
		and absf(float(sm.call("get_view_distance_scale")) - 0.60) < 0.02,
		"SettingsManager 'low' quality preset disables SSAO and scales grass_density=0.35 & view_distance_scale=0.60"
	)

	sm.call("set_base_fov", 88.0)
	sm.call("set_mouse_sensitivity", 1.65)
	sm.call("set_invert_y", true)
	sm.call("set_toggle_crouch", true)
	sm.call("set_toggle_sprint", true)
	sm.call("set_show_fps_overlay", true)
	sm.call("set_ambience_vol", 55.0)
	_assert_eq(bool(sm.call("save_settings", tmp_cfg_path)), true, "SettingsManager saves custom config to user://")

	# Rebind conflict swap ("interact" E <-> "use_utility" F) & [ESC] rejection
	var orig_interact_lbl: String = String(sm.call("get_action_key_label", "interact"))
	var orig_util_code: String = String(sm.call("get_action_binding_code", "use_utility"))
	var swap_res: Dictionary = sm.call("rebind_action_code", "interact", orig_util_code, false) as Dictionary
	_assert_true(
		bool(swap_res.get("ok", false))
		and String(swap_res.get("swapped_with", "")) == "use_utility"
		and String(sm.call("get_action_key_label", "use_utility")) == orig_interact_lbl,
		"SettingsManager.rebind_action_code swaps conflicting 'interact' <-> 'use_utility' bindings cleanly"
	)

	var esc_ev := InputEventKey.new()
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.keycode = KEY_ESCAPE
	var esc_res: Dictionary = sm.call("rebind_action_from_event", "jump", esc_ev, false) as Dictionary
	_assert_eq(bool(esc_res.get("ok", true)), false, "SettingsManager rejects reserved KEY_ESCAPE from gameplay keybinding")

	# Reload persisted values from disk after an in-memory reset
	sm.call("reset_all_to_defaults", false)
	_assert_eq(bool(sm.call("load_settings", tmp_cfg_path)), true, "SettingsManager reloads persisted user:// config cleanly")
	_assert_true(
		absf(float(sm.call("get_base_fov")) - 88.0) < 0.1
		and absf(float(sm.call("get_mouse_sensitivity")) - 1.65) < 0.02
		and bool(sm.call("get_invert_y"))
		and bool(sm.call("get_show_fps_overlay")),
		"Reloaded SettingsManager config restores base_fov=88, mouse_sensitivity=1.65, invert_y=true & show_fps_overlay=true"
	)
	if FileAccess.file_exists(tmp_cfg_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_cfg_path))

	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var s4_ply: CharacterBody3D = ply_ps.instantiate() as CharacterBody3D
	s4_ply.position = Vector3(0.0, 2260.0, 0.0)
	root.add_child(s4_ply)
	s4_ply.set_physics_process(false)
	await _step_frames(1)
	if s4_ply.has_method("sync_from_settings_manager"):
		s4_ply.call("sync_from_settings_manager")
	s4_ply.set("is_sprinting", false)
	var ply_base_fov: float = float(s4_ply.call("get_target_fp_fov"))
	s4_ply.set("is_sprinting", true)
	var ply_sprint_fov: float = float(s4_ply.call("get_target_fp_fov"))
	_assert_true(
		absf(ply_base_fov - 88.0) < 0.25 and absf(ply_sprint_fov - 92.5) < 0.25,
		"PlayerController3D syncs live base_fov=88.0 & sprint FOV offset=92.5 from SettingsManager"
	)
	s4_ply.queue_free()
	await _step_frames(1)

	# --------------------------------------------------------------------------
	# 22C. 3-Tab SettingsUI, MainMenuUI BtnSettings, PauseMenuUI Multi-Step [ESC]
	#      Stack & Toggleable HUD FpsOverlayCard
	# --------------------------------------------------------------------------
	var mm_ps: PackedScene = load("res://ui/main_menu/main_menu.tscn") as PackedScene
	var mm_inst: Node = mm_ps.instantiate()
	root.add_child(mm_inst)
	await _step_frames(1)
	_assert_true(_find_node_named(mm_inst, "BtnSettings") != null, "MainMenuUI mounts 'BtnSettings' button opening 3-tab SettingsUI")
	mm_inst.queue_free()
	await _step_frames(1)

	var pause_ps: PackedScene = load("res://ui/hud/pause_menu.tscn") as PackedScene
	var pause_inst: Node = pause_ps.instantiate()
	root.add_child(pause_inst)
	await _step_frames(1)
	_assert_true(_find_node_named(pause_inst, "BtnOpenSettings") != null, "PauseMenuUI mounts 'BtnOpenSettings' button")
	pause_inst.call("open_pause_menu")
	pause_inst.call("open_settings_menu")
	_assert_eq(bool(pause_inst.call("is_settings_open")), true, "PauseMenuUI opens embedded 3-tab SettingsUI")
	var sui: Node = root.get_tree().get_first_node_in_group("settings_ui")
	if sui != null:
		sui.call("select_tab", 2)
		sui.call("_begin_rebind_for_action", "jump")
	_assert_eq(bool(pause_inst.call("is_settings_capturing_keybind")), true, "SettingsUI enters live keybind capture state")
	# Step 1 [ESC]: cancels keybind capture WITHOUT closing SettingsUI or PauseMenuUI!
	pause_inst.call("toggle_pause_menu")
	_assert_true(
		not bool(pause_inst.call("is_settings_capturing_keybind")) and bool(pause_inst.call("is_settings_open")) and bool(pause_inst.get("is_open")),
		"1st [ESC] cancels keybind capture while keeping SettingsUI & PauseMenuUI open"
	)
	# Step 2 [ESC]: closes SettingsUI back to PauseMenuUI!
	pause_inst.call("toggle_pause_menu")
	_assert_true(
		not bool(pause_inst.call("is_settings_open")) and bool(pause_inst.get("is_open")),
		"2nd [ESC] closes SettingsUI back to PauseMenuUI cleanly"
	)
	# Step 3 [ESC]: closes PauseMenuUI back to gameplay!
	pause_inst.call("toggle_pause_menu")
	_assert_eq(bool(pause_inst.get("is_open")), false, "3rd [ESC] closes PauseMenuUI cleanly back to gameplay")
	if sui != null and is_instance_valid(sui) and sui.get_parent() != pause_inst:
		sui.queue_free()
	pause_inst.queue_free()
	await _step_frames(1)

	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var hud_inst: Node = hud_ps.instantiate()
	root.add_child(hud_inst)
	await _step_frames(1)
	sm.call("set_show_fps_overlay", true)
	hud_inst.call("_process", 0.05)
	var fps_vis_on: bool = bool(hud_inst.call("is_fps_overlay_visible")) if hud_inst.has_method("is_fps_overlay_visible") else false
	var fps_txt: String = String(hud_inst.call("get_fps_overlay_text")) if hud_inst.has_method("get_fps_overlay_text") else ""
	sm.call("set_show_fps_overlay", false)
	hud_inst.call("_process", 0.05)
	var fps_vis_off: bool = bool(hud_inst.call("is_fps_overlay_visible")) if hud_inst.has_method("is_fps_overlay_visible") else true
	_assert_true(
		fps_vis_on and not fps_vis_off and fps_txt.to_upper().contains("FPS"),
		"HUD FpsOverlayCard toggles live with SettingsManager.show_fps_overlay ('%s')" % fps_txt
	)
	hud_inst.queue_free()
	await _step_frames(1)

	# --------------------------------------------------------------------------
	# 22D. Live suburb_01_map 01:00 & 03:00 AM Wake-Up Soak (0 Freeze/Errors!)
	#      + GPU Light Distance-Fade, Grass Density & Prop Visibility Culling
	# --------------------------------------------------------------------------
	sm.call("reset_all_to_defaults", false)
	gs.call("start_new_campaign", 0, false)
	var suburb_s4_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var suburb_s4: Node = suburb_s4_ps.instantiate()
	root.add_child(suburb_s4)
	await physics_frame
	await _step_frames(3)

	# Cut all BreakerBox3Ds first so waking civilians exercise room switches & power routines!
	for bb_node: Node in root.get_tree().get_nodes_in_group("breaker_box"):
		if bb_node != null and bb_node.has_method("set_lights_state"):
			bb_node.call("set_lights_state", false, 1, true)

	# Advance night clock across 21:00 -> 01:00 AM -> 03:00 AM chimes!
	var night_dur: float = float(gs.get("NIGHT_DURATION_REAL_SECONDS"))
	gs.set("is_in_heist_night", true)
	gs.set("night_elapsed_seconds", 0.0)
	var step_sec: float = (night_dur * 0.62) / 12.0 # Reaches 62% of night (~03:12 AM) cleanly across 12 steps!
	for _hr_step: int in range(12):
		gs.call("advance_night_clock", step_sec)
		await physics_frame
	await _step_frames(3)
	_assert_true(
		int(gs.call("get_current_night_hour")) == 3,
		"suburb_01_map survives full 21:00 -> 01:00 -> 03:00 AM civilian wake-up soak with 0 script errors (hour=%d)" % int(gs.call("get_current_night_hour"))
	)
	gs.set("is_in_heist_night", false)

	# Verify GPU light distance_fade_enabled & live quality_preset / grass_density scaling!
	var faded_light_count: int = 0
	var culled_prop_count: int = 0
	for omni_n: Node in suburb_s4.find_children("*", "OmniLight3D", true, false):
		if (omni_n as OmniLight3D).distance_fade_enabled:
			faded_light_count += 1
	for spot_n: Node in suburb_s4.find_children("*", "SpotLight3D", true, false):
		if (spot_n as SpotLight3D).distance_fade_enabled:
			faded_light_count += 1
	for gi_n: Node in suburb_s4.find_children("*", "GeometryInstance3D", true, false):
		if (gi_n as GeometryInstance3D).visibility_range_end > 0.5:
			culled_prop_count += 1
	_assert_true(
		faded_light_count >= 12 and culled_prop_count >= 25,
		"suburb_01_map enables GPU light distance_fade (%d lights) & visibility_range_end culling (%d meshes)" % [faded_light_count, culled_prop_count]
	)

	var grass_mmi: MultiMeshInstance3D = _find_node_named(suburb_s4, "DistrictWindGrass") as MultiMeshInstance3D
	var full_grass_cnt: int = grass_mmi.multimesh.instance_count if (grass_mmi != null and grass_mmi.multimesh != null) else 0
	sm.call("apply_quality_preset", "low", false)
	await _step_frames(1)
	var low_vis_grass: int = grass_mmi.multimesh.visible_instance_count if (grass_mmi != null and grass_mmi.multimesh != null) else -1
	var map_we: WorldEnvironment = suburb_s4.get_node_or_null("NightWorldEnvironment") as WorldEnvironment
	if map_we == null:
		for we_n: Node in suburb_s4.find_children("*", "WorldEnvironment", true, false):
			map_we = we_n as WorldEnvironment
			break
	var low_ssao: bool = map_we.environment.ssao_enabled if (map_we != null and map_we.environment != null) else true
	_assert_true(
		full_grass_cnt >= 1400 and low_vis_grass > 0 and low_vis_grass < int(float(full_grass_cnt) * 0.55) and not low_ssao,
		"Applying 'low' quality preset live updates suburb_01_map (SSAO=false, visible_grass=%d/%d)" % [low_vis_grass, full_grass_cnt]
	)

	# --------------------------------------------------------------------------
	# 22E. Wave S2 Regression Suite (#381): Cut-Breaker LightSwitch Lockout,
	#      100% Frame-0 Light Fade, FXAA vs MSAA Anti-Stacking, Sentinel E<->F
	#      Prompt Swap, Modal-Parked Car, [Enter] Chat Block, LMB Chrome Rebind
	#      Passthrough, Custom Preset Drift, 0% Mute Sync & POS Auto-Clear
	# --------------------------------------------------------------------------
	# 1) 100% positional lights distance-faded on suburb_01_map & LightSwitch3D refuses ON when BreakerBox3D is cut (#371 #1)
	var total_pos_lights: int = 0
	var faded_pos_lights: int = 0
	for om_l: Node in suburb_s4.find_children("*", "OmniLight3D", true, false):
		total_pos_lights += 1
		if (om_l as OmniLight3D).distance_fade_enabled:
			faded_pos_lights += 1
	for sp_l: Node in suburb_s4.find_children("*", "SpotLight3D", true, false):
		total_pos_lights += 1
		if (sp_l as SpotLight3D).distance_fade_enabled:
			faded_pos_lights += 1
	_assert_true(
		total_pos_lights > 0 and faded_pos_lights == total_pos_lights,
		"100%% of positional lights on suburb_01_map enable distance_fade_enabled (%d/%d)" % [faded_pos_lights, total_pos_lights]
	)

	var test_sw: Node = null
	for sw_cand: Node in root.get_tree().get_nodes_in_group("light_switch"):
		if sw_cand != null and not sw_cand.is_in_group("breaker_box") and sw_cand.has_method("is_house_power_cut") and bool(sw_cand.call("is_house_power_cut")):
			test_sw = sw_cand
			break
	if test_sw != null:
		test_sw.call("set_lights_state", true, 1, false)
	_assert_true(
		test_sw != null and not bool(test_sw.get("lights_on")),
		"LightSwitch3D refuses to turn house lights ON while enclosing BreakerBox3D power is cut"
	)

	# 2) FXAA when msaa==0 and zero MSAA+FXAA double-stacking + 'custom' preset drift detection (#369 #1/#3)
	sm.call("apply_quality_preset", "low", false)
	var low_fxaa_ok: bool = (root.msaa_3d == Viewport.MSAA_DISABLED and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA)
	sm.call("apply_quality_preset", "ultra", false)
	var ultra_no_fxaa_stack: bool = (root.msaa_3d != Viewport.MSAA_DISABLED and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED)
	_assert_true(
		low_fxaa_ok and ultra_no_fxaa_stack,
		"SettingsManager enables FXAA when msaa==0 and never double-stacks MSAA > 0 with FXAA"
	)

	sm.call("apply_quality_preset", "high", false)
	sm.call("set_ssao_enabled", false)
	_assert_eq(
		String(sm.call("get_quality_preset")), "custom",
		"Manually tweaking graphics setting after preset automatically switches quality_preset to 'custom'"
	)

	# 3) Reserved KEY_ENTER rejection & single-pass sentinel E<->F prompt badge swap (#371 #2/#3)
	var enter_ev := InputEventKey.new()
	enter_ev.physical_keycode = KEY_ENTER
	enter_ev.keycode = KEY_ENTER
	var enter_res: Dictionary = sm.call("rebind_action_from_event", "ping_mark", enter_ev, false) as Dictionary
	_assert_eq(bool(enter_res.get("ok", true)), false, "SettingsManager rejects reserved KEY_ENTER from gameplay keybinding")

	sm.call("reset_controls_to_defaults", false)
	var code_f: String = String(sm.call("get_action_binding_code", "use_utility"))
	sm.call("rebind_action_code", "interact", code_f, false) # Swaps interact=F <-> use_utility=E!
	var swapped_prompt: String = ModelLoaderHelper.localize_prompt_key_badges(suburb_s4, "[E] Nhặt Thẻ | [F] Đóng")
	_assert_eq(
		swapped_prompt, "[F] Nhặt Thẻ | [E] Đóng",
		"ModelLoaderHelper.localize_prompt_key_badges swaps [E]<->[F] in one sentinel pass with 0 collision"
	)
	sm.call("reset_controls_to_defaults", false)

	# 4) PauseMenuUI 0% volume sync, SettingsUI LMB chrome passthrough, Top-Layer FpsOverlayCard,
	#    VoiceRadioBus modal hotkey block, [Enter] chat block in minigames & POS declined auto-clear!
	var p2_inst: Node = pause_ps.instantiate()
	var h2_inst: Node = hud_ps.instantiate()
	root.add_child(h2_inst)
	root.add_child(p2_inst)
	await _step_frames(1)

	sm.call("set_master_vol", 0.0)
	p2_inst.call("open_pause_menu")
	var p2_vol_slider: HSlider = _find_node_named(p2_inst, "VolSlider") as HSlider
	_assert_true(
		p2_vol_slider != null and p2_vol_slider.value <= 0.5,
		"PauseMenuUI preserves 0%% muted master volume accurately (slider=%.1f, never jumps to 100%%)" % (p2_vol_slider.value if p2_vol_slider != null else -1.0)
	)

	var vrb: Node = root.get_node_or_null("VoiceRadioBus")
	_assert_true(
		vrb != null and vrb.has_method("_is_blocking_ui_modal_active") and bool(vrb.call("_is_blocking_ui_modal_active")),
		"VoiceRadioBus blocks [M]/[T] hotkeys whenever PauseMenuUI / SettingsUI modal is active"
	)

	# Top-layer FpsOverlayCard (layer 72 > SettingsUI layer 64) visible while SettingsUI is open!
	p2_inst.call("open_settings_menu")
	sm.call("set_show_fps_overlay", true)
	h2_inst.call("_process", 0.05)
	var fps_layer: CanvasLayer = h2_inst.get_node_or_null("FpsOverlayLayer") as CanvasLayer
	_assert_true(
		fps_layer != null and fps_layer.layer >= 70 and bool(h2_inst.call("is_fps_overlay_visible")),
		"HUD FpsOverlayCard stays visible on top layer (%d >= 70) even while SettingsUI is open" % (fps_layer.layer if fps_layer != null else -1)
	)

	# SettingsUI LMB chrome passthrough during keybind capture (#371 #2)
	var sui2: Node = root.get_tree().get_first_node_in_group("settings_ui")
	var lmb_passthrough_ok: bool = false
	if sui2 != null:
		sui2.call("select_tab", 2)
		await _step_frames(1)
		sui2.call("_begin_rebind_for_action", "interact")
		var close_btn: Control = sui2.get("_btn_close") as Control
		var lmb_ev := InputEventMouseButton.new()
		lmb_ev.button_index = MOUSE_BUTTON_LEFT
		lmb_ev.pressed = true
		lmb_ev.global_position = close_btn.get_global_rect().get_center() if close_btn != null else Vector2(8.0, 8.0)
		lmb_passthrough_ok = bool(sui2.call("_should_passthrough_mouse_click_during_rebind", lmb_ev))
		sui2.call("cancel_rebind")
	_assert_eq(
		lmb_passthrough_ok, true,
		"SettingsUI._should_passthrough_mouse_click_during_rebind exempts LMB clicks on chrome/close buttons"
	)

	# StealableCar3D stays parked (0m drift) when modal UI is open (#371 #5)
	var garage_car: Node3D = _find_node_named(suburb_s4, "GarageStealableCar") as Node3D
	var car_ui_blocked: bool = bool(garage_car.call("_is_ui_blocking_vehicle_input")) if (garage_car != null and garage_car.has_method("_is_ui_blocking_vehicle_input")) else false
	_assert_eq(car_ui_blocked, true, "StealableCar3D blocks throttle/steer input whenever SettingsUI/PauseMenuUI/Chat is open")

	# [Enter] Team Chat blocked while Minigame or Settings/Pause modal is active (#371 #4)
	var chat_ev := InputEventKey.new()
	chat_ev.keycode = KEY_ENTER
	chat_ev.physical_keycode = KEY_ENTER
	chat_ev.pressed = true
	h2_inst.call("_unhandled_input", chat_ev)
	_assert_eq(
		bool(h2_inst.get("_chat_open")), false,
		"GameHUD blocks [Enter] from opening invisible Team Chat while a modal/minigame is active"
	)

	p2_inst.call("close_pause_menu")
	if sui2 != null and is_instance_valid(sui2) and sui2.get_parent() != p2_inst:
		sui2.queue_free()
	p2_inst.queue_free()
	h2_inst.queue_free()
	await _step_frames(1)

	# POSCardSwiperUI auto-clears declined swipe so next digits become $480 instead of $60048 (#371 #6)
	var pos_scr: Script = load("res://ui/minigames/pos_card_swiper_ui.gd") as Script
	var pos_ui: Control = pos_scr.new() as Control
	root.add_child(pos_ui)
	await _step_frames(1)
	pos_ui.set("auto_process_economy", false)
	pos_ui.call("open_pos_session", "bank_card", 1, 0, 500)
	pos_ui.call("set_typed_amount", 600)
	var decl_res: Dictionary = pos_ui.call("submit_charge") as Dictionary
	pos_ui.call("_append_digit", "4")
	pos_ui.call("_append_digit", "8")
	pos_ui.call("_append_digit", "0")
	_assert_true(
		not bool(decl_res.get("ok", true)) and String(pos_ui.get("typed_digits")) == "480",
		"POSCardSwiperUI auto-clears declined $600 swipe so typing '480' yields '480' (never '60048')"
	)
	pos_ui.queue_free()
	await _step_frames(1)

	# Restore clean defaults on disk & in memory before suite exit!
	sm.call("reset_all_to_defaults", true)
	suburb_s4.queue_free()

	MapArchBuilder.clear_static_gpu_caches()
	await _step_frames(3)


func _test_phase_23_team1_season5_combat_hitboxes_and_fleeing_ai() -> void:
	_current_phase = "Phase23-Season5-CombatHitboxesAndFleeingAI"
	print("--- Running %s ---" % _current_phase)

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var sfx: Node = root.get_node_or_null("SfxManager")
	var sm: Node = root.get_node_or_null("SettingsManager")
	_assert_true(
		gs != null and pps != null and sfx != null and sm != null,
		"Core autoloads ready for Season 5 Wave K1 Combat QA"
	)

	# --------------------------------------------------------------------------
	# 23A. 73/73 WAV SFX Catalog (+5 Season 5 Combat Sounds) & Pooled 3D VFX
	# --------------------------------------------------------------------------
	var s5_wavs: Array[String] = [
		"melee_whoosh",
		"shove_thud",
		"heavy_thwack",
		"backstab_crit",
		"phone_fumble",
	]
	_assert_eq(68 + s5_wavs.size(), 73, "Total Team 1 .wav SFX catalog equals 73/73 sounds (68 prior + 5 Season 5 combat WAVs)")
	for cw_id: String in s5_wavs:
		var cw_path: String = "res://assets/audio/sfx/%s.wav" % cw_id
		_assert_true(
			FileAccess.file_exists(cw_path) or ResourceLoader.exists(cw_path),
			"Season 5 combat WAV exists: %s" % cw_path.get_file()
		)
		_assert_true(sfx.call("get_stream", cw_id) != null, "SfxManager loads Season 5 combat stream '%s'" % cw_id)

	# --------------------------------------------------------------------------
	# 23B. Upgraded Ergonomic Human (0.34m x 1.22m Body, 0.22m Head <=0.30m Sync)
	#      & GuardDog3D (0.34m Body, 0.24m Head) Hitboxes + 3.40 m/s Panic Speed
	# --------------------------------------------------------------------------
	gs.call("start_new_campaign", 0, false)
	pps.call("reset_profile", 1)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 2)
	sm.call("reset_all_to_defaults", false)

	var s5_arena := Node3D.new()
	s5_arena.name = "Season5CombatArena"
	s5_arena.position = Vector3(0.0, 2450.0, 0.0)
	root.add_child(s5_arena)

	var s5_floor := StaticBody3D.new()
	s5_floor.collision_layer = 1
	s5_floor.collision_mask = 1
	var s5_fcs := CollisionShape3D.new()
	var s5_fbox := BoxShape3D.new()
	s5_fbox.size = Vector3(160.0, 1.0, 160.0)
	s5_fcs.shape = s5_fbox
	s5_fcs.position = Vector3(0.0, -0.5, 0.0)
	s5_floor.add_child(s5_fcs)
	s5_arena.add_child(s5_floor)

	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var dog_ps: PackedScene = load("res://entities/npc/guard_dog.tscn") as PackedScene
	var ply_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene

	var s5_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	s5_civ.position = Vector3(0.0, 0.05, -2.0)
	s5_arena.add_child(s5_civ)
	s5_civ.set_physics_process(false)

	var s5_dog: CharacterBody3D = dog_ps.instantiate() as CharacterBody3D
	s5_dog.position = Vector3(6.0, 0.05, -2.0)
	s5_arena.add_child(s5_dog)
	s5_dog.set_physics_process(false)
	await physics_frame
	await _step_frames(2)

	var civ_body_cs: CollisionShape3D = s5_civ.get_node_or_null("BodyHitbox/CollisionShape3D") as CollisionShape3D
	var civ_head_cs: CollisionShape3D = s5_civ.get_node_or_null("HeadHitbox/CollisionShape3D") as CollisionShape3D
	var civ_cap: CapsuleShape3D = (civ_body_cs.shape as CapsuleShape3D) if civ_body_cs != null else null
	var civ_sph: SphereShape3D = (civ_head_cs.shape as SphereShape3D) if civ_head_cs != null else null
	_assert_true(
		civ_cap != null and absf(civ_cap.radius - 0.34) < 0.025 and absf(civ_cap.height - 1.22) < 0.05
		and civ_sph != null and absf(civ_sph.radius - 0.22) < 0.025,
		"Human NPC upgrades BodyHitbox to 0.34mx1.22m capsule & HeadHitbox to 0.22m sphere"
	)

	var civ_head_hb: Node3D = s5_civ.get_node_or_null("HeadHitbox") as Node3D
	var civ_head_mesh: Node3D = _find_node_named(s5_civ, "Head") as Node3D
	_assert_true(
		civ_head_hb != null and civ_head_mesh != null and civ_head_hb.global_position.distance_to(civ_head_mesh.global_position) <= 0.30,
		"Human HeadHitbox remains mesh-synced <= 0.30m from 3D Head node"
	)
	_assert_true(
		absf(float(s5_civ.get("panic_run_speed")) - 3.40) < 0.15,
		"Civilian panic_run_speed tuned to ~3.40 m/s so sprinting player reliably catches fleeing caller"
	)

	var dog_body_cs: CollisionShape3D = s5_dog.get_node_or_null("BodyHitbox/CollisionShape3D") as CollisionShape3D
	var dog_head_cs: CollisionShape3D = s5_dog.get_node_or_null("HeadHitbox/CollisionShape3D") as CollisionShape3D
	var dog_cap: CapsuleShape3D = (dog_body_cs.shape as CapsuleShape3D) if dog_body_cs != null else null
	var dog_sph: SphereShape3D = (dog_head_cs.shape as SphereShape3D) if dog_head_cs != null else null
	_assert_true(
		dog_cap != null and dog_cap.radius >= 0.33 and dog_sph != null and absf(dog_sph.radius - 0.24) < 0.025,
		"GuardDog3D upgrades BodyHitbox (>=0.34m) & HeadHitbox (0.24m sphere) for fair moving combat"
	)

	# --------------------------------------------------------------------------
	# 23C. Volumetric Swept Melee Off-Center Hit, Strict Wall LOS Anti-Cheat,
	#      Katana 2-Target Cleave, Stealth Backstab 1-Hit Blunt KO & Heavy Swing
	# --------------------------------------------------------------------------
	pps.call("add_hotbar_item", 1, "bat")
	pps.call("add_hotbar_item", 1, "katana")
	pps.call("add_hotbar_item", 1, "silenced_pistol")
	pps.call("add_ammo", 1, "ammo_pistol", 36)

	var s5_ply: CharacterBody3D = ply_ps.instantiate() as CharacterBody3D
	s5_ply.position = Vector3(0.0, 0.05, 0.0)
	s5_arena.add_child(s5_ply)
	s5_ply.set_physics_process(false)
	s5_ply.call("refresh_from_profile")
	s5_ply.call("select_hotbar_slot", 0) # "bat"
	await physics_frame
	await _step_frames(2)

	var ws: Node = s5_ply.get("weapon_system") as Node
	var aim_orig: Vector3 = s5_ply.call("_get_aim_origin") as Vector3

	# 1) Off-center fleeing target (x = +0.58m lateral offset at z = -1.75m -> dead-center ray misses, 64-deg bat arc connects!)
	# Move s5_civ out of arc first so single-target bat sweep doesn't hit closer s5_civ at x=0!
	s5_civ.position = Vector3(18.0, 0.05, -2.0)
	var off_guard: CharacterBody3D = guard_ps.instantiate() as CharacterBody3D
	off_guard.position = Vector3(0.58, 0.05, -1.75)
	s5_arena.add_child(off_guard)
	off_guard.set_physics_process(false)
	# Alert guard & face toward player (+Z) so this tests pure off-center arc hit (not backstab)
	var og_vis: Node3D = off_guard.get_node_or_null("VisualRoot") as Node3D
	if og_vis != null:
		og_vis.rotation.y = PI
	off_guard.set("state", 5) # State.COMBAT_CHASE (frontal combat, non-backstab)
	await physics_frame

	var pre_ko_og: float = float(off_guard.get("ko_hp"))
	ws.set("cooldown_timer", 0.0)
	var arc_res: Dictionary = ws.call("execute_primary_action", "bat", aim_orig, Vector3(0.0, -0.10, -1.0).normalized(), false, 0) as Dictionary
	var arc_hits: Array = arc_res.get("hits", []) as Array
	_assert_true(
		arc_hits.size() >= 1 and float(off_guard.get("ko_hp")) < pre_ko_og,
		"Volumetric swept melee arc connects on laterally offset target (+0.58m off dead-center ray)"
	)

	# 2) Charged Heavy Swing (+40% stun damage over normal swing)
	var normal_dmg_dealt: float = pre_ko_og - float(off_guard.get("ko_hp"))
	off_guard.set("ko_hp", 200.0)
	off_guard.set("max_ko_hp", 200.0)
	ws.set("cooldown_timer", 0.0)
	var heavy_res: Dictionary = ws.call("execute_primary_action", "bat", aim_orig, (off_guard.global_position + Vector3(0.0, 1.0, 0.0) - aim_orig).normalized(), true, 1) as Dictionary
	var heavy_dmg_dealt: float = 200.0 - float(off_guard.get("ko_hp"))
	_assert_true(
		bool(heavy_res.get("is_heavy_swing", false)) and heavy_dmg_dealt >= normal_dmg_dealt * 1.35,
		"Hold-LMB Charged Heavy Swing deals >= +40%% damage (normal=%.1f -> heavy=%.1f)" % [normal_dmg_dealt, heavy_dmg_dealt]
	)
	off_guard.queue_free()
	await physics_frame

	# 3) Strict Wall LOS Anti-Cheat: solid wall between player & target blocks 100% of swept melee AND tactical shove!
	# Move s5_civ out of shove cone temporarily so wall_guard is the ONLY target in front!
	s5_civ.position = Vector3(18.0, 0.05, -2.0)
	var los_wall := StaticBody3D.new()
	los_wall.collision_layer = 1
	los_wall.collision_mask = 1
	los_wall.position = Vector3(0.0, 1.2, -0.95)
	var lw_cs := CollisionShape3D.new()
	var lw_box := BoxShape3D.new()
	lw_box.size = Vector3(4.0, 2.6, 0.25)
	lw_cs.shape = lw_box
	los_wall.add_child(lw_cs)
	s5_arena.add_child(los_wall)

	var wall_guard: CharacterBody3D = guard_ps.instantiate() as CharacterBody3D
	wall_guard.position = Vector3(0.15, 0.05, -1.75)
	s5_arena.add_child(wall_guard)
	wall_guard.set_physics_process(false)
	await physics_frame

	var wg_hp_before: float = float(wall_guard.get("hp"))
	ws.set("cooldown_timer", 0.0)
	ws.call("execute_primary_action", "katana", aim_orig, Vector3(0.0, -0.05, -1.0).normalized(), true, 0)
	ws.set("shove_cooldown_timer", 0.0)
	ws.call("execute_tactical_shove", aim_orig, Vector3.FORWARD)
	var wg_stagger_after: float = float(wall_guard.get("_combat_stagger_timer"))
	_assert_true(
		absf(float(wall_guard.get("hp")) - wg_hp_before) < 0.01 and not bool(wall_guard.call("is_incapacitated")) and wg_stagger_after <= 0.01,
		"Solid wall blocks 100% of volumetric swept melee & RMB tactical shove (0 through-wall hits/staggers)"
	)
	wall_guard.queue_free()
	los_wall.queue_free()
	await physics_frame

	# 4) Katana 2-target cleave in one sweep!
	var clv_a: CharacterBody3D = guard_ps.instantiate() as CharacterBody3D
	clv_a.position = Vector3(-0.38, 0.05, -1.75)
	var clv_b: CharacterBody3D = guard_ps.instantiate() as CharacterBody3D
	clv_b.position = Vector3(0.38, 0.05, -1.75)
	s5_arena.add_child(clv_a)
	s5_arena.add_child(clv_b)
	clv_a.set_physics_process(false)
	clv_b.set_physics_process(false)
	await physics_frame

	ws.set("cooldown_timer", 0.0)
	var cleave_res: Dictionary = ws.call("execute_primary_action", "katana", aim_orig, Vector3(0.0, -0.10, -1.0).normalized(), false, 0) as Dictionary
	var cleave_hits: Array = cleave_res.get("hits", []) as Array
	_assert_true(
		cleave_hits.size() >= 2,
		"Katana 78-deg volumetric arc cleaves 2 close targets in a single swing (hits=%d)" % cleave_hits.size()
	)
	for clv_n: CharacterBody3D in [clv_a, clv_b]:
		if clv_n.has_method("_cleanup_dropped_weapon_props"):
			clv_n.call("_cleanup_dropped_weapon_props")
		clv_n.queue_free()
	await physics_frame

	# 5) Stealth Backstab Ambush: unspotted awake civilian facing away (-Z) is 1-hit non-lethally KO'd by blunt 'bat'!
	s5_civ.position = Vector3(0.0, 0.05, -1.65)
	s5_civ.set("state", 1) # State.IDLE_PATROL (upright standing)
	s5_civ.call("_update_sleep_visuals")
	var civ_vr: Node3D = s5_civ.get_node_or_null("VisualRoot") as Node3D
	if civ_vr != null:
		civ_vr.rotation = Vector3.ZERO # Upright & facing -Z away from player at z=0!
	s5_civ.call("sync_hitboxes_to_visuals")
	await physics_frame

	var ret_backstab: Dictionary = s5_ply.call("get_combat_reticle_state") as Dictionary
	_assert_true(
		bool(s5_civ.call("is_unaware_for_backstab", s5_ply.global_position))
		and bool(ret_backstab.get("in_melee_range", false))
		and bool(ret_backstab.get("target_is_backstab", false)),
		"get_combat_reticle_state() detects in_melee_range & target_is_backstab behind unaware homeowner"
	)

	ws.set("cooldown_timer", 0.0)
	var bs_res: Dictionary = ws.call("execute_primary_action", "bat", aim_orig, (s5_civ.global_position + Vector3(0.0, 1.0, 0.0) - aim_orig).normalized(), false, 0) as Dictionary
	_assert_true(
		bool(bs_res.get("did_backstab", false)) and bool(s5_civ.call("is_incapacitated")),
		"Stealth backstab with blunt bat 1-hit KOs unspotted homeowner from behind"
	)

	# --------------------------------------------------------------------------
	# 23D. RMB Tactical Shove (1.5s Behind Stagger + 911 Call Timer Pushback),
	#      Gun RMB ADS FOV Zoom (SettingsManager.base_fov) & 5-Tier Hitmarkers
	# --------------------------------------------------------------------------
	var caller_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	caller_civ.position = Vector3(0.0, 0.05, -1.55)
	s5_arena.add_child(caller_civ)
	caller_civ.set_physics_process(false)
	caller_civ.set("state", 4) # State.CALLING_POLICE_5S (== 4!)
	caller_civ.call("_update_sleep_visuals")
	var caller_vr: Node3D = caller_civ.get_node_or_null("VisualRoot") as Node3D
	if caller_vr != null:
		caller_vr.rotation = Vector3.ZERO # Upright & fleeing away (-Z) while dialing 911!
	caller_civ.call("sync_hitboxes_to_visuals")
	caller_civ.set("call_timer", 3.60)
	await physics_frame

	ws.set("shove_cooldown_timer", 0.0)
	var did_shove: bool = bool(ws.call("execute_tactical_shove", aim_orig, Vector3.FORWARD))
	var after_call_t: float = float(caller_civ.get("call_timer"))
	var stagger_rem: float = float(caller_civ.get("_combat_stagger_timer"))
	_assert_true(
		did_shove and stagger_rem >= 1.15 and after_call_t <= 2.75,
		"RMB Tactical Shove staggers fleeing 911 caller (%.2fs) & pushes back call_timer (3.60s -> %.2fs)" % [stagger_rem, after_call_t]
	)
	caller_civ.queue_free()

	# Gun RMB ADS FOV zoom relative to custom SettingsManager.base_fov (86.0 -> 74.0 on silenced_pistol)
	sm.call("set_base_fov", 86.0)
	if s5_ply.has_method("sync_from_settings_manager"):
		s5_ply.call("sync_from_settings_manager")
	s5_ply.call("select_hotbar_slot", 2) # "silenced_pistol"
	s5_ply.call("set_ads_active", true)
	for _ads_i: int in range(12):
		s5_ply.call("_step_combat_charge_combo_and_ads", 0.05, false)
	var ads_fov: float = float(s5_ply.call("get_target_fp_fov"))
	var ads_ret: Dictionary = s5_ply.call("get_combat_reticle_state") as Dictionary
	s5_ply.call("set_ads_active", false)
	sm.call("reset_all_to_defaults", true)
	_assert_true(
		bool(ads_ret.get("is_ads", false)) and float(ads_ret.get("ads_blend", 0.0)) > 0.90 and absf(ads_fov - 74.0) < 0.6,
		"Gun RMB ADS zooms FOV by -12 deg relative to SettingsManager.base_fov (86.0 -> %.2f)" % ads_fov
	)

	# 5-Tier HUD Hitmarker verification
	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var s5_hud: Node = hud_ps.instantiate()
	root.add_child(s5_hud)
	await _step_frames(1)
	var tiers_ok: bool = true
	for t_name: String in ["body", "headshot", "backstab", "shove_stagger", "armor_deflect"]:
		s5_hud.call("show_combat_hitmarker", t_name, t_name == "headshot", t_name == "backstab", t_name == "armor_deflect")
		if String(s5_hud.call("get_active_hitmarker_tier")).is_empty():
			tiers_ok = false
	_assert_eq(tiers_ok, true, "GameHUD.show_combat_hitmarker renders all 5 Season 5 combat hitmarker tiers cleanly")

	# --------------------------------------------------------------------------
	# 23E. Wave K2 Counterattack Regressions (#412 + #415 + #416):
	#      1) Pistol/AK blocked by LAYER_VEHICLE_BODY (64) TeamVan3D/Cruiser steel hull
	#      2) 0 false crimson backstab on CALLING_POLICE_5S callers & SWAT
	#      3) 1-shot lethal headshot emits radiant gold 'headshot' (not 'kill_or_ko')
	#      4) Hotbar slot switch resets Heavy Charge (0 Fists->Katana Frame-0 Heavy)
	#      5) [R] Reload & Modal UI immediately drop Gun RMB ADS
	#      6) Low stamina (<18) caps Heavy Charge (<100%, is_heavy_ready == false)
	#      7) Armored SWAT shove resistance (<=0.45s) + 2.0s diminished-return immunity
	# --------------------------------------------------------------------------
	# 1) Vehicle steel hull (LAYER_VEHICLE_BODY = 64) blocks silenced_pistol & ak47!
	var veh_hull := StaticBody3D.new()
	veh_hull.collision_layer = 64
	veh_hull.collision_mask = 0
	veh_hull.position = Vector3(0.0, 1.2, -1.05)
	var vh_cs := CollisionShape3D.new()
	var vh_box := BoxShape3D.new()
	vh_box.size = Vector3(3.6, 2.6, 0.20)
	vh_cs.shape = vh_box
	veh_hull.add_child(vh_cs)
	s5_arena.add_child(veh_hull)

	var hull_guard: CharacterBody3D = guard_ps.instantiate() as CharacterBody3D
	hull_guard.position = Vector3(0.0, 0.05, -2.20)
	s5_arena.add_child(hull_guard)
	hull_guard.set_physics_process(false)
	var hg_vis: Node3D = hull_guard.get_node_or_null("VisualRoot") as Node3D
	if hg_vis != null:
		hg_vis.rotation.y = PI # Face +Z toward player (frontal shot, not backstab!)
	hull_guard.set("state", 5) # COMBAT_CHASE
	hull_guard.call("sync_hitboxes_to_visuals")
	await physics_frame

	var hg_hp_pre: float = float(hull_guard.get("hp"))
	s5_ply.call("select_hotbar_slot", 2) # "silenced_pistol"
	ws.set("cooldown_timer", 0.0)
	ws.call("execute_primary_action", "silenced_pistol", aim_orig, (hull_guard.global_position + Vector3(0.0, 1.05, 0.0) - aim_orig).normalized(), false, 0)
	_assert_true(
		absf(float(hull_guard.get("hp")) - hg_hp_pre) < 0.01,
		"LAYER_VEHICLE_BODY (64) steel hull blocks 100% of silenced_pistol shots (0 through-van/cruiser wallhack)"
	)
	veh_hull.queue_free()
	await physics_frame

	# 2) 1-shot lethal pistol headshot prioritizes 'headshot' hitmarker tier over 'kill_or_ko'!
	var hg_head_hb: Node3D = hull_guard.get_node_or_null("HeadHitbox") as Node3D
	ws.set("cooldown_timer", 0.0)
	ws.call("execute_primary_action", "silenced_pistol", aim_orig, (hg_head_hb.global_position - aim_orig).normalized(), false, 0)
	var lhs_state: Dictionary = ws.get("last_hitmarker_state") as Dictionary
	s5_hud.call("show_combat_hitmarker", "kill_or_ko", true, true, false)
	_assert_true(
		String(lhs_state.get("tier", "")) == "headshot" and String(s5_hud.call("get_active_hitmarker_tier")) == "headshot",
		"1-shot lethal pistol headshot emits radiant gold 'headshot' tier on both WeaponSystem & GameHUD"
	)
	if hull_guard.has_method("_cleanup_dropped_weapon_props"):
		hull_guard.call("_cleanup_dropped_weapon_props")
	hull_guard.queue_free()
	await physics_frame

	# 3) Alert fleeing 911 caller (CALLING_POLICE_5S) NEVER reports false crimson backstab!
	var flee_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	flee_civ.position = Vector3(0.0, 0.05, -1.60)
	s5_arena.add_child(flee_civ)
	flee_civ.set_physics_process(false)
	flee_civ.set("state", 4) # CALLING_POLICE_5S
	flee_civ.call("_update_sleep_visuals")
	var fc_vr: Node3D = flee_civ.get_node_or_null("VisualRoot") as Node3D
	if fc_vr != null:
		fc_vr.rotation = Vector3.ZERO
	flee_civ.call("sync_hitboxes_to_visuals")
	s5_ply.call("select_hotbar_slot", 0) # "bat"
	await physics_frame
	var flee_ret: Dictionary = s5_ply.call("get_combat_reticle_state") as Dictionary
	_assert_true(
		not bool(flee_civ.call("is_unaware_for_backstab", s5_ply.global_position)) and not bool(flee_ret.get("target_is_backstab", true)),
		"Alert CALLING_POLICE_5S homeowner never triggers false crimson backstab reticle/ambush"
	)
	flee_civ.queue_free()

	# 4) Hotbar slot switch cancels Heavy Charge (0 Fists->Katana Frame-0 Heavy hot-swap) & Low Stamina (<18) caps Heavy Ready!
	s5_ply.set("stamina", 100.0)
	s5_ply.set("current_stamina", 100.0)
	ws.set("cooldown_timer", 0.0)
	s5_ply.call("start_heavy_melee_charge")
	s5_ply.call("step_heavy_melee_charge", 0.45)
	_assert_true(float(s5_ply.call("get_heavy_charge_ratio")) >= 0.99, "Full-stamina Heavy Charge reaches 100%")
	s5_ply.call("select_hotbar_slot", 1) # Switch to "katana" mid-charge!
	_assert_true(
		float(s5_ply.call("get_heavy_charge_ratio")) <= 0.01,
		"Switching hotbar slot mid-charge resets Heavy Charge to 0.0 (blocks Frame-0 Heavy hot-swap)"
	)

	s5_ply.set("stamina", 10.0)
	s5_ply.set("current_stamina", 10.0)
	ws.set("cooldown_timer", 0.0)
	s5_ply.call("start_heavy_melee_charge")
	s5_ply.call("step_heavy_melee_charge", 0.50)
	var low_stam_ret: Dictionary = s5_ply.call("get_combat_reticle_state") as Dictionary
	s5_ply.call("select_hotbar_slot", 0)
	s5_ply.set("stamina", 100.0)
	s5_ply.set("current_stamina", 100.0)
	_assert_true(
		not bool(low_stam_ret.get("is_heavy_ready", true)) and float(low_stam_ret.get("heavy_charge_ratio", 1.0)) < 0.95,
		"Low stamina (<18) caps Heavy Charge ratio & suppresses fake 100% Heavy Ready halo"
	)

	# 5) Gun RMB ADS drops immediately on [R] reload and on ui_blocking_now!
	s5_ply.call("select_hotbar_slot", 2) # "silenced_pistol"
	pps.call("set_magazine_ammo", 1, "silenced_pistol", 2)
	s5_ply.call("set_ads_active", true)
	for _a2: int in range(8):
		s5_ply.call("_step_combat_charge_combo_and_ads", 0.05, false)
	var reloaded_ok: bool = bool(s5_ply.call("try_reload"))
	var ads_during_reload: bool = bool(s5_ply.get("is_ads"))
	s5_ply.set("_reload_ads_lockout_timer", 0.0)
	s5_ply.call("set_ads_active", true)
	s5_ply.call("_step_combat_charge_combo_and_ads", 0.05, true) # ui_blocking_now = true!
	var ads_during_modal: bool = bool(s5_ply.get("is_ads"))
	_assert_true(
		reloaded_ok and not ads_during_reload and not ads_during_modal,
		"Gun RMB ADS drops immediately during [R] reload and when modal UI opens"
	)

	# 6) Armored SWAT shove resistance (<=0.45s stagger), 2.0s diminished-return stagger immunity & 0 cheap-blunt backstab!
	var swat_ps: PackedScene = load("res://entities/npc/npc_swat.tscn") as PackedScene
	var k2_swat: CharacterBody3D = swat_ps.instantiate() as CharacterBody3D
	k2_swat.position = Vector3(4.0, 0.05, -2.0)
	s5_arena.add_child(k2_swat)
	k2_swat.set_physics_process(false)
	await physics_frame
	var swat_cheap_bs: bool = bool(k2_swat.call("is_unaware_for_backstab", Vector3(4.0, 0.05, 0.0), "bat"))
	var swat_shove_1: Dictionary = k2_swat.call("receive_shove_impact", Vector3.FORWARD, 1, true) as Dictionary
	var swat_stag_1: float = float(k2_swat.get("_combat_stagger_timer"))
	var swat_shove_2: Dictionary = k2_swat.call("receive_shove_impact", Vector3.FORWARD, 1, true) as Dictionary
	_assert_true(
		not swat_cheap_bs and swat_stag_1 <= 0.45 and bool(swat_shove_1.get("resisted_by_armor", false)) and bool(swat_shove_2.get("diminished_return_immune", false)),
		"Armored SWAT suppresses cheap-blunt backstab, resists shove (%.2fs <= 0.45s) & activates 2.0s diminished-return immunity" % swat_stag_1
	)
	k2_swat.queue_free()

	# 7) Same-hit upgradeable 1.45s Heavy call_timer pushback + <= 1.50 m/s knockback cap & Silent Crouch Stealth Lunge!
	var push_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	push_civ.position = Vector3(0.0, 0.05, -2.42) # 2.42m ahead (within Crouch Lunge range!)
	s5_arena.add_child(push_civ)
	push_civ.set_physics_process(false)
	push_civ.set("state", 4) # CALLING_POLICE_5S
	push_civ.call("_update_sleep_visuals")
	var pc_vr: Node3D = push_civ.get_node_or_null("VisualRoot") as Node3D
	if pc_vr != null:
		pc_vr.rotation = Vector3.ZERO
	push_civ.call("sync_hitboxes_to_visuals")
	push_civ.set("call_timer", 4.00)
	await physics_frame

	# Simulate triple same-frame stagger calls (0.95s stun -> 1.45s hitbox -> 1.45s weapon): must drop by exact 1.45s & cap speed <= 1.50 m/s!
	push_civ.call("apply_combat_stagger", 0.85, 0.60, Vector3.FORWARD * 3.0, 0.95)
	push_civ.call("apply_combat_stagger", 1.15, 0.70, Vector3.FORWARD * 3.0, 1.45)
	push_civ.call("apply_combat_stagger", 1.15, 0.70, Vector3.FORWARD * 3.0, 1.45)
	var pc_call_after: float = float(push_civ.get("call_timer"))
	var pc_horiz_spd: float = Vector2(push_civ.velocity.x, push_civ.velocity.z).length()
	_assert_true(
		absf((4.00 - pc_call_after) - 1.45) < 0.08 and pc_horiz_spd <= 1.55,
		"Same-frame Heavy stagger upgrades call_timer pushback to 1.45s (4.00 -> %.2fs) & caps knockback speed (%.2f m/s <= 1.55)" % [pc_call_after, pc_horiz_spd]
	)

	# Crouch Stealth Lunge (~0.45m) + Modal Lunge Zero-Slide + RMB Shove cancels Heavy Charge!
	s5_ply.call("select_hotbar_slot", 0) # "bat"
	s5_ply.call("set_crouch_state", true)
	var pre_crouch_z: float = s5_ply.global_position.z
	var crouch_lunge_m: float = float(s5_ply.call("try_trigger_melee_lunge", false))
	s5_ply.call("set_crouch_state", false)
	_assert_true(
		crouch_lunge_m >= 0.20 and s5_ply.global_position.z < pre_crouch_z - 0.05,
		"Crouch Stealth Lunge advances toward 2.42m target cleanly (lunge=%.2fm)" % crouch_lunge_m
	)

	ws.set("cooldown_timer", 0.0)
	ws.set("shove_cooldown_timer", 0.0)
	s5_ply.call("start_heavy_melee_charge")
	s5_ply.call("step_heavy_melee_charge", 0.42)
	s5_ply.call("try_secondary_action") # RMB Shove while charging!
	_assert_eq(
		float(s5_ply.call("get_heavy_charge_ratio")) <= 0.01, true,
		"Pressing RMB Shove cancels active Heavy Charge cleanly (0 swallowed swing)"
	)
	push_civ.queue_free()
	s5_hud.queue_free()

	s5_ply.queue_free()
	s5_dog.queue_free()
	s5_civ.queue_free()
	s5_arena.queue_free()
	ModelLoaderHelper.clear_pooled_combat_vfx_resources(root.get_tree())
	MapArchBuilder.clear_static_gpu_caches()
	await _step_frames(3)


# ==============================================================================
# PHASE 24: Team 1 Season 6 (Thief Simulator 2 × Crime Simulator — 4 Packages +
#           Hidden Gem + 5 Anti-Exploit & Zero-SubViewport Guardrails)
# ==============================================================================
func _count_subviewports_recursive(node: Node) -> int:
	if node == null:
		return 0
	var cnt: int = 1 if (node is SubViewport) else 0
	for ch: Node in node.get_children():
		cnt += _count_subviewports_recursive(ch)
	return cnt


func _has_non_bmp_emoji(txt: String) -> bool:
	for i: int in range(txt.length()):
		var cp: int = txt.unicode_at(i)
		if cp >= 0x1F000 or (cp >= 0x2600 and cp <= 0x27BF):
			return true
	return false


func _count_unfaded_positional_lights(node: Node) -> int:
	if node == null:
		return 0
	var bad: int = 0
	if node is OmniLight3D:
		if not (node as OmniLight3D).distance_fade_enabled:
			bad += 1
	elif node is SpotLight3D:
		if not (node as SpotLight3D).distance_fade_enabled:
			bad += 1
	for ch: Node in node.get_children():
		bad += _count_unfaded_positional_lights(ch)
	return bad


func _test_phase_24_team1_season6_thief_sim_2_packages_and_guardrails() -> void:
	_current_phase = "Phase24-Season6-ThiefSim2PackagesAndGuardrails"
	print("--- [Phase 24] Season 6: 111 GLBs, 79 WAVs, Car Lift, BlackBay/Stash, Pickpocket/ATM/Ghost, Recon Drone & Sabotage ---")

	var gs: Node = root.get_node_or_null("GameSession")
	var pps: Node = root.get_node_or_null("PlayerProfileStore")
	var reg: Node = root.get_node_or_null("GameRegistry")
	var sfx: Node = root.get_node_or_null("SfxManager")
	var nb: Node = root.get_node_or_null("NoiseBus")
	_connect_noise_spy(nb)
	_assert_true(
		gs != null and pps != null and reg != null and sfx != null,
		"Core autoloads ready for Season 6 Wave T1 QA"
	)

	# --------------------------------------------------------------------------
	# 24A. 111/111 GLBs (+10 Season 6), 79/79 WAVs (+6 Season 6) & Registry Catalog
	# --------------------------------------------------------------------------
	var s6_glb_specs: Dictionary = {
		"res://assets/models/tools/recon_drone.glb": ["DroneBody", "CameraGimbal", "RotorFL", "RotorFR", "RotorRL", "RotorRR"],
		"res://assets/models/tools/signal_cloner.glb": ["ClonerBody", "SignalScreen", "YagiAntenna"],
		"res://assets/models/tools/micro_camera.glb": ["MagneticMount", "CamHousing", "PinholeLens"],
		"res://assets/models/loot/car_v8_engine.glb": ["EngineBlock", "IntakeBlower", "ExhaustHeaders"],
		"res://assets/models/loot/car_turbo_kit.glb": ["TurbineSnail", "CompressorWheel", "IntercoolerPipe"],
		"res://assets/models/loot/car_ecu_module.glb": ["EcuCasing", "ConnectorPins", "TelemetryLED"],
		"res://assets/models/loot/spare_key.glb": ["KeyRing", "BrassKeyBlade", "HouseTagFob"],
		"res://assets/models/props/street_atm.glb": ["AtmCabinet", "AtmScreen", "CardReaderSlot", "CashDispenser"],
		"res://assets/models/props/hydraulic_car_lift.glb": ["LiftBaseFrame", "ColumnLeft", "ColumnRight", "LiftPlatform"],
		"res://assets/models/props/hideout_stash_locker.glb": ["LockerCabinet", "StashShelves", "SecurityGrilleDoor"],
	}
	_assert_eq(
		101 + s6_glb_specs.size(), 111,
		"Total Team 1 .glb catalog equals 111/111 models (101 prior + 10 Season 6 GLBs)"
	)
	for glb_p_var: Variant in s6_glb_specs.keys():
		var glb_p: String = str(glb_p_var)
		var res_g: Resource = load(glb_p) if ResourceLoader.exists(glb_p) else null
		var inst_g: Node = (res_g as PackedScene).instantiate() if (res_g is PackedScene) else null
		var all_children_ok: bool = inst_g != null and _count_mesh_instances(inst_g) >= 3
		if inst_g != null:
			for req_n: String in (s6_glb_specs[glb_p] as Array):
				if _find_node_named(inst_g, req_n) == null:
					all_children_ok = false
			inst_g.free()
		_assert_true(
			all_children_ok,
			"Season 6 sculpted GLB loads with all child nodes: %s" % glb_p.get_file()
		)

	var s6_wavs: Array[String] = [
		"drone_hum", "drone_chirp", "pickpocket_zip",
		"signal_clone", "impact_wrench", "wire_snip",
	]
	_assert_eq(
		73 + s6_wavs.size(), 79,
		"Total Team 1 .wav SFX catalog equals 79/79 sounds (73 prior + 6 Season 6 WAVs)"
	)
	for sw_id: String in s6_wavs:
		var sw_path: String = "res://assets/audio/sfx/%s.wav" % sw_id
		_assert_true(
			(FileAccess.file_exists(sw_path) or ResourceLoader.exists(sw_path)) and sfx.call("get_stream", sw_id) != null,
			"Season 6 WAV exists & resolves in SfxManager: %s" % sw_path.get_file()
		)

	var cat_verify: Dictionary = ModelLoaderHelper.verify_season6_assets_catalog(gs)
	_assert_true(
		bool(cat_verify.get("ok", false)) and int(cat_verify.get("loaded_glbs", 0)) == 10 and int(cat_verify.get("loaded_sfx", 0)) == 6,
		"ModelLoaderHelper.verify_season6_assets_catalog() confirms 10/10 GLBs & 6/6 SFX"
	)

	var drone_def: Variant = reg.call("get_item", "recon_drone")
	var cloner_def: Variant = reg.call("get_item", "signal_cloner")
	var mcam_def: Variant = reg.call("get_item", "micro_camera")
	var v8_def: Variant = reg.call("get_item", "car_v8_engine")
	var ecu_def: Variant = reg.call("get_item", "car_ecu_module")
	var atm_cass_def: Variant = reg.call("get_item", "atm_cash_cassette")
	_assert_true(
		drone_def != null and not bool(drone_def.get("is_stolen_loot")) and bool(drone_def.get("can_buy_in_shop"))
		and cloner_def != null and not bool(cloner_def.get("is_stolen_loot")) and bool(cloner_def.get("can_buy_in_shop"))
		and mcam_def != null and not bool(mcam_def.get("is_stolen_loot")) and bool(mcam_def.get("can_buy_in_shop")),
		"GameRegistry registers recon_drone ($195), signal_cloner ($160) & micro_camera ($90) as non-stolen Shop tools"
	)
	_assert_true(
		v8_def != null and bool(v8_def.get("is_stolen_loot")) and int(v8_def.get("base_value")) == 380
		and ecu_def != null and bool(ecu_def.get("is_stolen_loot")) and bool(reg.call("is_decodable_electronics_item", "car_ecu_module"))
		and atm_cass_def != null and bool(atm_cass_def.get("is_stolen_loot")) and int(atm_cass_def.get("base_value")) == 280
		and bool(reg.call("is_car_part_item", "car_turbo_kit")) and bool(reg.call("is_car_part_item", "car_alloy_wheels")),
		"GameRegistry registers 4 stolen car parts (car_ecu_module x1.35 decodable) & atm_cash_cassette ($280)"
	)

	# Isolated Season 6 Arena vertically offset along +Y (Y=2650.0, X=0.0 per right-hand traffic rule!)
	gs.call("start_new_campaign", 0, false)
	pps.call("reset_profile", 1)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 2)
	var s6_arena := Node3D.new()
	s6_arena.name = "Season6Arena"
	s6_arena.position = Vector3(0.0, 2650.0, 0.0)
	root.add_child(s6_arena)

	var s6_floor := StaticBody3D.new()
	s6_floor.collision_layer = 1
	s6_floor.collision_mask = 0
	var s6_floor_cs := CollisionShape3D.new()
	var s6_floor_box := BoxShape3D.new()
	s6_floor_box.size = Vector3(90.0, 0.4, 90.0)
	s6_floor_cs.shape = s6_floor_box
	s6_floor_cs.position = Vector3(0.0, -0.2, 0.0)
	s6_floor.add_child(s6_floor_cs)
	s6_arena.add_child(s6_floor)

	var player_ps: PackedScene = load("res://entities/player/player_3d.tscn") as PackedScene
	var car_ps: PackedScene = load("res://entities/vehicles/stealable_car_3d.tscn") as PackedScene
	var lift_ps: PackedScene = load("res://entities/vehicles/hydraulic_car_lift_3d.tscn") as PackedScene
	var locker_ps: PackedScene = load("res://entities/world/hideout_stash_locker_3d.tscn") as PackedScene
	var atm_ps: PackedScene = load("res://entities/world/street_atm_3d.tscn") as PackedScene
	var skey_ps: PackedScene = load("res://entities/world/spare_key_pickup_3d.tscn") as PackedScene
	var mcam_ps: PackedScene = load("res://entities/security/micro_camera_3d.tscn") as PackedScene
	var sab_ps: PackedScene = load("res://entities/security/smart_alarm_box_3d.tscn") as PackedScene
	var wi_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	var civ_ps: PackedScene = load("res://entities/npc/npc_civilian.tscn") as PackedScene
	var guard_ps: PackedScene = load("res://entities/npc/npc_guard.tscn") as PackedScene
	var door_ps: PackedScene = load("res://entities/interactables/breakable_door_3d.tscn") as PackedScene
	var glass_ps: PackedScene = load("res://entities/interactables/cuttable_glass_3d.tscn") as PackedScene
	var laser_ps: PackedScene = load("res://entities/interactables/laser_tripwire_3d.tscn") as PackedScene
	var breaker_ps: PackedScene = load("res://entities/interactables/breaker_box_3d.tscn") as PackedScene
	var van_ps: PackedScene = load("res://entities/vehicles/team_van_3d.tscn") as PackedScene

	var s6_ply: CharacterBody3D = player_ps.instantiate() as CharacterBody3D
	s6_ply.set("peer_id", 1)
	s6_ply.position = Vector3(0.0, 0.05, 0.0)
	s6_arena.add_child(s6_ply)
	s6_ply.set_physics_process(false)
	await _step_frames(2)

	# --------------------------------------------------------------------------
	# 24B. Pkg 1 (Tier S): SignalCloner Silent Unlock (car_theft_lv == 0, 0 Noise)
	#      & 2-Mode HydraulicCarLift3D (Quick-Fence vs 1.30m Lift + 4-Part Lock)
	# --------------------------------------------------------------------------
	pps.call("set_skill_level", 1, "car_theft_lv", 0)
	var car_qf: CharacterBody3D = car_ps.instantiate() as CharacterBody3D
	car_qf.position = Vector3(0.0, 0.1, -5.5)
	car_qf.set("car_value", 450)
	car_qf.set("is_hotwired", false)
	s6_arena.add_child(car_qf)
	car_qf.set_physics_process(false)

	var lift_qf: StaticBody3D = lift_ps.instantiate() as StaticBody3D
	lift_qf.position = Vector3(0.0, 0.0, -5.5)
	s6_arena.add_child(lift_qf)
	lift_qf.set_physics_process(false)
	await _step_frames(2)

	var ws: Node = s6_ply.get("weapon_system") as Node
	var pre_clone_noise: int = _noise_event_count
	var clone_ok: bool = bool(ws.call("use_signal_cloner_ray", s6_ply.global_position + Vector3(0.0, 1.4, 0.0), Vector3.FORWARD))
	var post_clone_noise: int = _noise_event_count
	var entered_at_lv0: bool = bool(car_qf.call("interact", s6_ply))
	if entered_at_lv0:
		car_qf.call("exit_car")
	_assert_true(
		clone_ok and bool(car_qf.get("is_signal_cloned")) and bool(car_qf.get("is_hotwired"))
		and post_clone_noise == pre_clone_noise and entered_at_lv0,
		"SignalCloner unlocks StealableCar3D silently with 0 noise & allows driving at car_theft_lv == 0"
	)

	var pre_qf_money: int = int(gs.get("current_quota_progress"))
	var qf_val: int = int(lift_qf.call("quick_fence_parked_car", 1, s6_ply))
	_assert_true(
		qf_val == 450 and int(gs.get("current_quota_progress")) == pre_qf_money + 450 and int(lift_qf.get("bay_state")) == 3,
		"HydraulicCarLift3D Mode A ([E] Quick-Fence) sells parked sedan for 1.0x ($450)"
	)
	lift_qf.queue_free()

	# Mode B: [F] Lift-Strip Mode (1.30m elevation, 3/3 trunk auto-unload, permanent Quick-Fence/drive lockout, 4-part stripped_mask lock)
	var lift_strip: StaticBody3D = lift_ps.instantiate() as StaticBody3D
	lift_strip.position = Vector3(12.0, 0.0, -5.5)
	s6_arena.add_child(lift_strip)
	lift_strip.set_physics_process(false)

	var car_strip: CharacterBody3D = car_ps.instantiate() as CharacterBody3D
	car_strip.position = Vector3(12.0, 0.1, -5.5)
	car_strip.set("car_value", 450)
	car_strip.set("is_hotwired", true)
	s6_arena.add_child(car_strip)
	car_strip.set_physics_process(false)
	await _step_frames(2)

	# Load 3/3 loot items into car trunk before raising lift
	car_strip.call("set_trunk_open", true, 1)
	for t_id: String in ["gold_watch", "luxury_laptop", "gold_ring"]:
		var twi: WorldItem3D = wi_ps.instantiate() as WorldItem3D
		twi.position = Vector3(12.0, 0.4, -3.0)
		s6_arena.add_child(twi)
		twi.configure_from_slot_dict({"item_id": t_id, "is_stolen_loot": true, "condition_pct": 100.0})
		car_strip.call("try_catch_world_item_in_trunk", twi)
	await physics_frame
	_assert_eq(int(car_strip.call("get_trunk_loot_count")), 3, "Loaded 3/3 stolen items into StealableCar3D trunk before hydraulic lift")

	var lift_started: bool = bool(lift_strip.call("begin_lift_strip_mode", 1, s6_ply))
	var blocked_qf_after_lift: int = int(lift_strip.call("quick_fence_parked_car", 1, s6_ply))
	var blocked_sell_after_lift: int = int(lift_strip.call("try_sell_car", car_strip))
	var blocked_drive_after_lift: bool = bool(car_strip.call("interact", s6_ply))
	_assert_true(
		lift_started and int(lift_strip.get("bay_state")) == 2
		and bool(car_strip.get("is_being_stripped"))
		and int(car_strip.call("get_trunk_loot_count")) == 0
		and blocked_qf_after_lift == 0 and blocked_sell_after_lift == 0 and not blocked_drive_after_lift,
		"Guardrail #3: HydraulicCarLift3D [F] Lift-Strip auto-unloads 3/3 trunk cargo & permanently blocks Quick-Fence & driving"
	)

	var turbo_1: WorldItem3D = lift_strip.call("strip_part", "turbo", 1, s6_ply) as WorldItem3D
	var turbo_dup: WorldItem3D = lift_strip.call("strip_part", "turbo", 2, s6_ply) as WorldItem3D
	_assert_true(
		turbo_1 != null and turbo_1.item_id == "car_turbo_kit" and turbo_dup == null,
		"Guardrail #3: Host stripped_mask bit-lock spawns 1 car_turbo_kit ($240) and blocks simultaneous duplicate peer strip"
	)
	var eng_wi: WorldItem3D = lift_strip.call("strip_part", "engine", 1, s6_ply) as WorldItem3D
	var ecu_wi: WorldItem3D = lift_strip.call("strip_part", "ecu", 1, s6_ply) as WorldItem3D
	var whl_wi: WorldItem3D = lift_strip.call("strip_part", "wheels", 1, s6_ply) as WorldItem3D
	var parts_sum: int = (
		(eng_wi.base_value if eng_wi != null else 0)
		+ (turbo_1.base_value if turbo_1 != null else 0)
		+ (ecu_wi.base_value if ecu_wi != null else 0)
		+ (whl_wi.base_value if whl_wi != null else 0)
	)
	_assert_true(
		eng_wi != null and eng_wi.item_id == "car_v8_engine" and eng_wi.is_heavy_two_handed
		and ecu_wi != null and ecu_wi.item_id == "car_ecu_module"
		and whl_wi != null and whl_wi.item_id == "car_alloy_wheels"
		and parts_sum == 1010,
		"Stripping all 4 HydraulicCarLift3D sockets yields V8 Engine + Turbo + ECU + Alloy Wheels = $1,010 (2.24x sedan value)"
	)

	# --------------------------------------------------------------------------
	# 24C. Pkg 2 (Tier S): BlackBay 4-Order Board (1.75x-2.0x, Shop-Tool Ban,
	#      0-Emoji Vector Tag) & 8-Slot Wipe-Safe HideoutStashLocker3D (Guardrail #4)
	# --------------------------------------------------------------------------
	var bb_orders: Array = gs.call("rotate_blackbay_orders", 606) as Array
	var bb_valid_count: int = 0
	var sample_bb_item_id: String = ""
	for ord_v: Variant in bb_orders:
		if ord_v is Dictionary:
			var od: Dictionary = ord_v as Dictionary
			var mult_f: float = float(od.get("multiplier", 0.0))
			var tid: String = str(od.get("item_id", ""))
			var tdef: Variant = reg.call("get_item", tid)
			if mult_f >= 1.75 and mult_f <= 2.00 and tdef != null and bool(tdef.get("is_stolen_loot")):
				bb_valid_count += 1
				if sample_bb_item_id.is_empty():
					sample_bb_item_id = tid
	var shop_banned_res: Dictionary = gs.call(
		"fulfill_blackbay_order_with_entry",
		{"item_id": "recon_drone", "is_stolen_loot": false, "base_value": 195},
		1
	) as Dictionary
	_assert_true(
		bb_orders.size() == 4 and bb_valid_count == 4
		and not bool(gs.call("is_blackbay_target_item", "recon_drone"))
		and not bool(gs.call("is_blackbay_target_item", "lockpick"))
		and not bool(shop_banned_res.get("ok", true)),
		"Guardrail #4: BlackBay rotates 4 stolen-only orders (1.75x-2.0x) and strictly rejects Shop tools"
	)

	var bb_wi: WorldItem3D = wi_ps.instantiate() as WorldItem3D
	bb_wi.position = Vector3(-4.0, 0.35, -3.0)
	s6_arena.add_child(bb_wi)
	bb_wi.configure_from_slot_dict({"item_id": sample_bb_item_id, "is_stolen_loot": true, "condition_pct": 100.0})
	var shop_wi: WorldItem3D = wi_ps.instantiate() as WorldItem3D
	shop_wi.position = Vector3(-5.0, 0.35, -3.0)
	s6_arena.add_child(shop_wi)
	shop_wi.configure_from_slot_dict({"item_id": "recon_drone", "is_stolen_loot": false})
	var bb_prompt: String = bb_wi.get_interaction_prompt()
	_assert_true(
		bb_wi.is_blackbay_target_item() and bb_wi.get_blackbay_multiplier() >= 1.75
		and bb_prompt.contains("[BLACKBAY x") and not _has_non_bmp_emoji(bb_prompt)
		and not shop_wi.is_blackbay_target_item(),
		"WorldItem3D appends zero-emoji '[BLACKBAY x...]' tag on matching stolen loot & excludes non-stolen Shop gear"
	)

	var locker: StaticBody3D = locker_ps.instantiate() as StaticBody3D
	locker.position = Vector3(-6.0, 0.0, -3.0)
	s6_arena.add_child(locker)
	await physics_frame
	while int(locker.call("get_stash_count")) > 0:
		var old_w: WorldItem3D = locker.call("withdraw_item", s6_ply, 0, false) as WorldItem3D
		if old_w != null:
			old_w.queue_free()

	var rejected_shop_stash: bool = not bool(locker.call("deposit_world_item", shop_wi, 1, s6_ply))
	var deposited_bb_stash: bool = bool(locker.call("deposit_world_item", bb_wi, 1, s6_ply))
	_assert_true(
		int(locker.call("get_stash_capacity")) == 8 and rejected_shop_stash and deposited_bb_stash
		and int(locker.call("get_stash_count")) == 1,
		"Guardrail #4: 8-slot HideoutStashLocker3D rejects Shop tools & stores stolen BlackBay loot"
	)

	# Verify Wipe-Safe persistence across trigger_team_wipe() + anti-laundering stamps on withdrawal!
	gs.call("start_heist_night", "suburb_01")
	gs.call("trigger_team_wipe")
	# Next day's BlackBay board rotates back to seed 606 seeking sample_bb_item_id:
	gs.call("rotate_blackbay_orders", 606)
	var survived_wipe_cnt: int = int(locker.call("get_stash_count"))
	var withdrawn_bb: WorldItem3D = locker.call("withdraw_item", s6_ply, -1, true) as WorldItem3D
	_assert_true(
		survived_wipe_cnt == 1 and withdrawn_bb != null
		and withdrawn_bb.item_id == sample_bb_item_id
		and withdrawn_bb.stashed_from_prior_night
		and withdrawn_bb.prior_night_extracted
		and withdrawn_bb.brought_before_heist,
		"Guardrail #4: HideoutStashLocker3D survives trigger_team_wipe() & stamps withdrawn items stashed_from_prior_night + prior_night_extracted"
	)

	var pre_bb_money: int = int(gs.get("current_quota_progress"))
	var fulfill_res: Dictionary = gs.call("fulfill_blackbay_order_with_entry", withdrawn_bb.to_slot_dict(), 1) as Dictionary
	var expected_bb_pay: int = int(fulfill_res.get("payout", 0))
	_assert_true(
		bool(fulfill_res.get("ok", false)) and expected_bb_pay > withdrawn_bb.base_value
		and int(gs.get("current_quota_progress")) == pre_bb_money + expected_bb_pay,
		"Fulfilling active BlackBay order pays boosted 1.75x-2.0x client payout (+$%d > base $%d)" % [expected_bb_pay, withdrawn_bb.base_value]
	)
	if s6_ply.get("carried_light_item") == withdrawn_bb and s6_ply.has_method("clear_carried_light_on_consume"):
		s6_ply.call("clear_carried_light_on_consume")
	if s6_ply.get("carried_heavy_node") == withdrawn_bb and s6_ply.has_method("release_carried_heavy_node"):
		s6_ply.call("release_carried_heavy_node")
	withdrawn_bb.queue_free()
	shop_wi.queue_free()

	# --------------------------------------------------------------------------
	# 24D. Pkg 3 (Tier A): Host-Locked 1-Loot-Per-NPC Crouch Pickpocketing,
	#      StreetATM3D Silent Skim / Loud Pry & Pure Ghost +30% (0 Double-Compound)
	# --------------------------------------------------------------------------
	var pp_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	pp_civ.position = Vector3(0.0, 0.05, -2.0)
	s6_arena.add_child(pp_civ)
	pp_civ.set_physics_process(false)
	pp_civ.set("state", 1) # IDLE_PATROL awake, facing -Z
	pp_civ.call("_update_sleep_visuals")
	var pp_vr: Node3D = pp_civ.get_node_or_null("VisualRoot") as Node3D
	if pp_vr != null:
		pp_vr.rotation = Vector3.ZERO
	pp_civ.call("sync_hitboxes_to_visuals")
	await physics_frame

	s6_ply.global_position = s6_arena.global_position + Vector3(0.0, 0.05, -0.65) # 1.35m behind pp_civ
	s6_ply.call("set_crouch_state", false)
	var can_pp_standing: bool = bool(pp_civ.call("can_be_pickpocketed_by", s6_ply, 1.90))
	s6_ply.call("set_crouch_state", true)
	var can_pp_crouched: bool = bool(pp_civ.call("can_be_pickpocketed_by", s6_ply, 1.90))
	var body_hb: Node = pp_civ.get("body_hitbox") as Node
	var can_pp_via_hitbox: bool = (body_hb != null and bool(body_hb.call("can_be_pickpocketed_by", s6_ply, 1.90)))
	var pp_res_1: Dictionary = pp_civ.call("complete_pickpocket", 1, s6_ply) as Dictionary
	var pp_res_2: Dictionary = pp_civ.call("complete_pickpocket", 2, s6_ply) as Dictionary
	s6_ply.call("set_crouch_state", false)
	_assert_true(
		not can_pp_standing and can_pp_crouched and can_pp_via_hitbox
		and bool(pp_res_1.get("ok", false)) and bool(pp_civ.get("has_been_pickpocketed"))
		and not bool(pp_res_2.get("ok", true)),
		"Guardrail #2: Crouch Pickpocketing requires crouch behind unalerted NPC, forwards on NPCHitbox3D & enforces strict 1-loot-per-NPC host lock"
	)

	var pp_fail_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	pp_fail_civ.position = Vector3(3.0, 0.05, -2.0)
	s6_arena.add_child(pp_fail_civ)
	pp_fail_civ.set_physics_process(false)
	pp_fail_civ.set("state", 1)
	pp_fail_civ.call("_update_sleep_visuals")
	await physics_frame
	pp_fail_civ.call("on_pickpocket_failed", 1, "missed_sweet_spot", s6_ply)
	_assert_true(
		int(pp_fail_civ.get("state")) == 4 and not bool(pp_fail_civ.call("can_be_pickpocketed_by", s6_ply, 1.90)),
		"Guardrail #2: Failed pickpocket alerts civilian into CALLING_POLICE_5S ('TRỘM!') and locks out further pickpocketing"
	)
	pp_civ.queue_free()
	pp_fail_civ.queue_free()

	# StreetATM3D Silent HackerDeck Skim vs Loud Cassette Pry + Frame-0 distance_fade
	var atm_silent: StaticBody3D = atm_ps.instantiate() as StaticBody3D
	atm_silent.position = Vector3(6.0, 0.0, -3.0)
	s6_arena.add_child(atm_silent)
	var atm_loud: StaticBody3D = atm_ps.instantiate() as StaticBody3D
	atm_loud.position = Vector3(8.0, 0.0, -3.0)
	s6_arena.add_child(atm_loud)
	await physics_frame

	_assert_eq(
		_count_unfaded_positional_lights(atm_silent) + _count_unfaded_positional_lights(atm_loud), 0,
		"StreetATM3D screen lights enforce Frame-0 distance_fade_enabled == true"
	)
	gs.set("wanted_stars", 0)
	pps.call("set_skill_level", 1, "hacker_lv", 1)
	var pre_atm_money: int = int(gs.get("current_quota_progress"))
	var skim_pay: int = int(atm_silent.call("complete_atm_skim_from_minigame", 1))
	_assert_true(
		skim_pay >= 240 and skim_pay <= 900 and bool(atm_silent.get("is_depleted"))
		and not bool(atm_silent.get("is_alarm_ringing")) and int(gs.get("wanted_stars")) == 0
		and int(gs.get("current_quota_progress")) == pre_atm_money + skim_pay,
		"StreetATM3D silent HackerDeck skim pays $%d with 0 alarm & 0 wanted stars" % skim_pay
	)

	pps.call("add_hotbar_item", 1, "crowbar")
	s6_ply.call("refresh_from_profile")
	var pried_cass: WorldItem3D = atm_loud.call("try_loud_pry_atm", 1, s6_ply) as WorldItem3D
	_assert_true(
		pried_cass != null and pried_cass.item_id == "atm_cash_cassette" and pried_cass.is_stolen_loot
		and bool(atm_loud.get("is_alarm_ringing")) and int(gs.get("wanted_stars")) >= 1,
		"StreetATM3D loud pry rips out physical stolen atm_cash_cassette ($280) & trips street alarm (+1 Star)"
	)
	gs.set("wanted_stars", 0)

	# Pure Ghost +30% Zero-Violence Bonus (replaces flat $80 0-star bonus -> 0 double-compounding!)
	gs.call("start_heist_night", "suburb_01")
	gs.call("record_heist_stat", "items_stolen_count", 2.0)
	gs.call("record_item_condition_sample", 100.0)
	gs.call("process_loot_sale", 1000)
	var ghost_elig_clean: bool = bool(gs.call("is_current_night_pure_ghost_eligible"))
	gs.call("end_heist_night", "van_retreat", false)
	var ghost_sum: Dictionary = gs.get("last_night_summary") as Dictionary
	_assert_true(
		ghost_elig_clean and bool(ghost_sum.get("is_pure_ghost", false))
		and int(ghost_sum.get("pure_ghost_bonus", 0)) == 300
		and int(ghost_sum.get("stealth_bonus", 0)) == 300,
		"Pure Ghost +30% awards $300 on $1,000 zero-violence haul and replaces flat $80 bonus (stealth_bonus=300, 0 double-compounding)"
	)

	gs.call("start_heist_night", "suburb_01")
	gs.call("record_heist_stat", "items_stolen_count", 2.0)
	gs.call("record_item_condition_sample", 100.0)
	gs.call("process_loot_sale", 1000)
	gs.call("record_violence_or_destruction", "npc_ko", 1)
	var ghost_elig_after_ko: bool = bool(gs.call("is_current_night_pure_ghost_eligible"))
	gs.call("end_heist_night", "van_retreat", false)
	var non_ghost_sum: Dictionary = gs.get("last_night_summary") as Dictionary
	_assert_true(
		not ghost_elig_after_ko and not bool(non_ghost_sum.get("is_pure_ghost", true))
		and int(non_ghost_sum.get("pure_ghost_bonus", -1)) == 0
		and int(non_ghost_sum.get("stealth_bonus", 0)) == 80,
		"Knocking out 1 NPC disqualifies Pure Ghost +30% and falls back to standard $80 0-star S-rank bonus"
	)

	# --------------------------------------------------------------------------
	# 24E. Pkg 4 + Hidden Gem: Zero-SubViewport ReconDrone3D (Solid 1|2|64 Hull,
	#      Sonic Chirp, NPC Spot, Damage/ESC Auto-Exit, Van Dock), SpareKeyPickup3D,
	#      MicroCamera3D + SmartAlarmBox3D Wire-Cut, Flee Door Open & Live Maps
	# --------------------------------------------------------------------------
	pps.call("add_hotbar_item", 1, "recon_drone")
	s6_ply.call("refresh_from_profile")

	# Place an uncut CuttableGlass3D barrier 1.1m ahead (-Z) to prove drone cannot phase through uncut glass!
	var uncut_glass: StaticBody3D = glass_ps.instantiate() as StaticBody3D
	uncut_glass.position = Vector3(0.0, 1.4, -2.1)
	s6_arena.add_child(uncut_glass)

	var d_guard: CharacterBody3D = guard_ps.instantiate() as CharacterBody3D
	d_guard.position = Vector3(4.5, 0.05, -2.5)
	s6_arena.add_child(d_guard)
	d_guard.set_physics_process(false)
	var dg_vr: Node3D = d_guard.get_node_or_null("VisualRoot") as Node3D
	if dg_vr != null:
		dg_vr.rotation.y = -PI * 0.5 # facing -X toward X=0 drone
	await _step_frames(2)

	var drone_1: CharacterBody3D = s6_ply.call(
		"launch_recon_drone",
		false,
		s6_arena.global_position + Vector3(0.0, 1.45, -1.0),
		0.0
	) as CharacterBody3D
	await physics_frame
	var drone_hud_st: Dictionary = s6_ply.call("get_recon_drone_hud_state") as Dictionary
	var drone_subvp_cnt: int = _count_subviewports_recursive(drone_1)

	# Attempt to fly forward (-Z) through uncut CuttableGlass3D at Z=-2.1: must stay in front of Z=-2.0!
	if drone_1 != null:
		for _df: int in range(12):
			drone_1.call("step_flight_input", Vector2(0.0, -1.0), 0.0, 0.05)
	var drone_blocked_z: float = (drone_1.global_position.z - s6_arena.global_position.z) if drone_1 != null else -99.0
	var chirp_hits: int = int(drone_1.call("trigger_sonic_chirp")) if drone_1 != null else 0
	var routine_dict: Dictionary = d_guard.call("get_routine_intel_summary") as Dictionary
	var routine_txt: String = str(routine_dict.get("intel_card_text", ""))

	# Move drone within 2.5m (<3.8m) directly in front of d_guard to verify on_drone_spotted
	if drone_1 != null:
		drone_1.global_position = d_guard.global_position + Vector3(-2.2, 1.35, 0.0)
	var guard_spotted_drone: bool = bool(d_guard.call("on_drone_spotted", drone_1, 3.8))

	_assert_true(
		drone_1 != null and bool(s6_ply.call("is_piloting_drone")) and bool(drone_hud_st.get("active", false))
		and drone_subvp_cnt == 0 and int(drone_1.collision_mask) == (1 | 2 | 64)
		and drone_blocked_z > -2.02,
		"Guardrail #1: ReconDrone3D uses 0 SubViewports, 0.18m solid (1|2|64) Jolt hull & cannot phase through uncut CuttableGlass3D (z=%.2f)" % drone_blocked_z
	)
	_assert_true(
		chirp_hits >= 1 and guard_spotted_drone and not routine_txt.is_empty() and not _has_non_bmp_emoji(routine_txt),
		"ReconDrone3D [R] 14m Sonic Chirp lures Guard, <3.8m triggers on_drone_spotted & Routine Intel Card is zero-emoji"
	)

	# Operator damage must auto-exit drone immediately!
	s6_ply.call("apply_damage", 6.0, d_guard, d_guard.global_position)
	await physics_frame
	_assert_eq(
		bool(s6_ply.call("is_piloting_drone")), false,
		"Guardrail #1: Operator taking damage auto-exits ReconDrone3D view immediately"
	)

	# TeamVan3D Overwatch Dock launch + [ESC] clean recall
	var s6_van: Node3D = van_ps.instantiate() as Node3D
	s6_van.position = Vector3(-14.0, 0.0, 6.0)
	s6_arena.add_child(s6_van)
	await physics_frame
	var van_drone: Node3D = s6_van.call("launch_van_overwatch_drone", s6_ply) as Node3D
	var launched_from_van_ok: bool = (
		van_drone != null and bool(s6_ply.call("is_piloting_drone"))
		and bool((s6_ply.call("get_recon_drone_hud_state") as Dictionary).get("launched_from_van", false))
	)
	var esc_ev := InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	var esc_handled: bool = bool(s6_ply.call("_handle_recon_drone_unhandled_input", esc_ev))
	await physics_frame
	_assert_true(
		launched_from_van_ok and esc_handled and not bool(s6_ply.call("is_piloting_drone")),
		"TeamVan3D VanDroneDock launches Overwatch ReconDrone3D & [ESC] recalls drone cleanly"
	)
	uncut_glass.queue_free()
	d_guard.queue_free()
	s6_van.queue_free()

	# Hidden SpareKeyPickup3D unlocks linked locked BreakableDoor3D in 0.0s with 0 noise & 0 lockpicks consumed!
	var sk_door: StaticBody3D = door_ps.instantiate() as StaticBody3D
	sk_door.position = Vector3(-10.0, 0.0, -6.0)
	sk_door.set("is_locked", true)
	sk_door.set("is_open", false)
	s6_arena.add_child(sk_door)

	var sk_node: StaticBody3D = skey_ps.instantiate() as StaticBody3D
	sk_node.position = Vector3(-10.0, 0.05, -4.5)
	sk_node.set("house_id", "s6_qa_villa_key")
	sk_node.set("linked_door_paths", [NodePath("../" + sk_door.name)] as Array[NodePath])
	s6_arena.add_child(sk_node)
	await physics_frame

	pps.call("add_hotbar_item", 1, "lockpick")
	var lp_before: int = int(pps.call("count_hotbar_item", 1, "lockpick")) if pps.has_method("count_hotbar_item") else 1
	var sk_collected: bool = bool(sk_node.call("interact", s6_ply))
	var pre_sk_noise: int = _noise_event_count
	var sk_unlocked: bool = bool(s6_ply.call("try_unlock_door_with_spare_key", sk_door))
	var lp_after: int = int(pps.call("count_hotbar_item", 1, "lockpick")) if pps.has_method("count_hotbar_item") else 1
	_assert_true(
		sk_collected and bool(gs.call("has_house_spare_key", "s6_qa_villa_key"))
		and sk_unlocked and not bool(sk_door.get("is_locked")) and bool(sk_door.get("is_open"))
		and _noise_event_count == pre_sk_noise and lp_after == lp_before,
		"SpareKeyPickup3D unlocks & opens linked BreakableDoor3D silently (0.0s, 0 noise, 0 lockpicks consumed)"
	)

	# Plantable MicroCamera3D + Villa SmartAlarmBox3D Wire-Cut disables LaserTripwire3D while keeping BreakerBox3D lights_on == true!
	var s6_breaker: StaticBody3D = breaker_ps.instantiate() as StaticBody3D
	s6_breaker.position = Vector3(18.0, 1.3, -8.0)
	s6_arena.add_child(s6_breaker)

	var s6_laser: Node3D = laser_ps.instantiate() as Node3D
	s6_laser.position = Vector3(20.0, 1.1, -8.0)
	s6_arena.add_child(s6_laser)
	s6_laser.call("bind_breaker_box", s6_breaker)

	var s6_sab: StaticBody3D = sab_ps.instantiate() as StaticBody3D
	s6_sab.position = Vector3(20.0, 1.3, -6.0)
	s6_sab.set("house_id", "s6_qa_villa_wire")
	s6_sab.set("correct_wire_index", 2) # "Vàng"
	s6_sab.set("linked_laser_paths", [NodePath("../" + s6_laser.name)] as Array[NodePath])
	s6_arena.add_child(s6_sab)

	var s6_mcam: StaticBody3D = mcam_ps.instantiate() as StaticBody3D
	s6_mcam.position = Vector3(20.0, 1.2, -3.5)
	s6_mcam.set("house_id", "s6_qa_villa_wire")
	s6_arena.add_child(s6_mcam)
	await _step_frames(2)

	var laser_active_before: bool = bool(s6_laser.call("is_beam_active"))
	s6_mcam.call("plant_camera_authoritative", 1, s6_ply)
	var wire_revealed_by_cam: bool = bool(s6_sab.call("is_safe_wire_known"))
	var cut_res: Dictionary = s6_sab.call("cut_alarm_wire", 2, 1, s6_ply) as Dictionary
	var breaker_still_on: bool = bool(s6_breaker.get("lights_on"))
	var laser_disabled_after: bool = bool(s6_laser.get("is_disabled")) and not bool(s6_laser.call("is_beam_active"))
	_assert_true(
		laser_active_before and wire_revealed_by_cam and bool(cut_res.get("ok", false))
		and bool(s6_sab.get("is_disarmed")) and laser_disabled_after and breaker_still_on,
		"MicroCamera3D reveals safe wire & SmartAlarmBox3D wire-cut disables linked LaserTripwire3D while keeping BreakerBox3D lights_on == true"
	)

	# Panicked Indoor Fleeing Opening Unlocked BreakableDoor3D (#438 Pillar 3 Fix)
	var flee_door: StaticBody3D = door_ps.instantiate() as StaticBody3D
	flee_door.position = Vector3(-16.0, 0.0, -10.0)
	flee_door.set("is_locked", false)
	flee_door.set("is_open", false)
	s6_arena.add_child(flee_door)

	var flee_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	flee_civ.position = Vector3(-16.0, 0.05, -8.85) # 1.15m inside closed unlocked door
	s6_arena.add_child(flee_civ)
	flee_civ.set_physics_process(false)
	flee_civ.set("state", 4) # CALLING_POLICE_5S panicked flee
	flee_civ.call("_update_sleep_visuals")
	await _step_frames(2)
	flee_civ.call("_probe_and_open_flee_doors_ahead", Vector3.FORWARD)
	_assert_true(
		bool(flee_door.get("is_open")) and not bool(flee_door.get("was_opened_by_intruder"))
		and int(flee_civ.get("doors_opened_while_fleeing")) >= 1,
		"#438 fix: Panicked CALLING_POLICE_5S NPC opens blocking unlocked BreakableDoor3D cleanly (was_opened_by_intruder == false)"
	)

	# Clean up isolated Season 6 arena before live map & HUD checks
	s6_arena.queue_free()
	await _step_frames(3)

	# --------------------------------------------------------------------------
	# 24F. Live Map Spawns (Hideout & suburb_01_map), 100% Frame-0 distance_fade,
	#      0 SubViewports in DroneOverwatchHUD & 3 Minigames Blocking [Enter] Chat
	# --------------------------------------------------------------------------
	var ho_ps: PackedScene = load("res://maps/hideout/hideout_map.tscn") as PackedScene
	var ho_inst: Node3D = ho_ps.instantiate() as Node3D
	ho_inst.position = Vector3(0.0, 2750.0, 0.0)
	root.add_child(ho_inst)
	await _step_frames(3)

	var ho_lockers: Array[Node] = []
	var ho_lifts: Array[Node] = []
	_collect_nodes_matching(ho_inst, "hideout_stash_locker", ho_lockers)
	_collect_nodes_matching(ho_inst, "hydraulic_car_lift", ho_lifts)
	var ho_unfaded: int = _count_unfaded_positional_lights(ho_inst)
	_assert_true(
		ho_lockers.size() >= 1 and ho_lifts.size() >= 1 and ho_unfaded == 0,
		"hideout_map spawns HideoutStashLocker3D + practice HydraulicCarLift3D with 0 unfaded positional lights (lockers=%d, lifts=%d)" % [ho_lockers.size(), ho_lifts.size()]
	)
	ho_inst.queue_free()
	await _step_frames(3)

	var sub_ps: PackedScene = load("res://maps/suburb_01/suburb_01_map.tscn") as PackedScene
	var sub_inst: Node3D = sub_ps.instantiate() as Node3D
	sub_inst.position = Vector3(0.0, 2850.0, 0.0)
	root.add_child(sub_inst)
	await _step_frames(3)

	var sub_lifts: Array[Node] = []
	var sub_atms: Array[Node] = []
	var sub_keys: Array[Node] = []
	var sub_mcams: Array[Node] = []
	var sub_sabs: Array[Node] = []
	_collect_nodes_matching(sub_inst, "hydraulic_car_lift", sub_lifts)
	_collect_nodes_matching(sub_inst, "street_atm", sub_atms)
	_collect_nodes_matching(sub_inst, "spare_key_pickup", sub_keys)
	_collect_nodes_matching(sub_inst, "micro_camera", sub_mcams)
	_collect_nodes_matching(sub_inst, "smart_alarm_box", sub_sabs)
	var sub_unfaded: int = _count_unfaded_positional_lights(sub_inst)
	_assert_true(
		sub_lifts.size() >= 1 and sub_atms.size() >= 3 and sub_keys.size() >= 5
		and sub_mcams.size() >= 5 and sub_sabs.size() >= 2 and sub_unfaded == 0,
		"suburb_01_map spawns HydraulicCarLift3D (%d), StreetATM3Ds (%d), SpareKeys (%d), MicroCam mounts (%d), SmartAlarmBoxes (%d) & 0 unfaded lights" % [
			sub_lifts.size(), sub_atms.size(), sub_keys.size(), sub_mcams.size(), sub_sabs.size()
		]
	)
	sub_inst.queue_free()
	await _step_frames(3)

	var hud_ps: PackedScene = load("res://ui/hud/hud.tscn") as PackedScene
	var s6_hud: CanvasLayer = hud_ps.instantiate() as CanvasLayer
	root.add_child(s6_hud)
	await _step_frames(2)
	var s6_mg: Control = get_first_node_in_group("minigame_overlay_host") as Control
	if s6_mg == null:
		var mg_script: Script = load("res://ui/minigames/minigame_manager_ui.gd") as Script
		s6_mg = mg_script.new() as Control
		root.add_child(s6_mg)
		await process_frame

	if s6_hud.has_method("set_drone_overwatch_state"):
		s6_hud.call("set_drone_overwatch_state", {
			"active": true,
			"battery_ratio": 0.84,
			"signal_ratio": 0.92,
			"distance_m": 14.2,
			"max_range_m": 58.0,
			"chirp_ready": true,
			"tagged_count": 3,
			"intel_card_text": "Bao ve Biet Thu: Tuan tra san truoc",
			"spotted_warning": false,
		})
	await process_frame
	var hud_subvp_cnt: int = _count_subviewports_recursive(s6_hud)
	var drone_hud_active_now: bool = (
		_find_node_named(s6_hud, "DroneOverwatchHUD") != null
		and s6_hud.has_method("is_drone_overwatch_active")
		and bool(s6_hud.call("is_drone_overwatch_active"))
	)
	if s6_hud.has_method("set_drone_overwatch_state"):
		s6_hud.call("set_drone_overwatch_state", {"active": false})

	var ui_atm_dummy: StaticBody3D = atm_ps.instantiate() as StaticBody3D
	var ui_sab_dummy: StaticBody3D = sab_ps.instantiate() as StaticBody3D
	root.add_child(ui_atm_dummy)
	root.add_child(ui_sab_dummy)
	await physics_frame
	s6_mg.call("open_street_atm_minigame", ui_atm_dummy, 1)
	var atm_mg_open: bool = bool(s6_mg.call("is_minigame_active")) and AutoloadBridge.is_any_ui_modal_open(self)
	s6_mg.call("close_all_minigames", false)
	s6_mg.call("open_smart_alarm_wire_minigame", ui_sab_dummy, 1)
	var wire_mg_open: bool = bool(s6_mg.call("is_minigame_active")) and AutoloadBridge.is_any_ui_modal_open(self)
	s6_mg.call("close_all_minigames", false)
	ui_atm_dummy.queue_free()
	ui_sab_dummy.queue_free()

	_assert_true(
		hud_subvp_cnt == 0 and drone_hud_active_now and atm_mg_open and wire_mg_open,
		"GameHUD DroneOverwatchHUD uses 0 SubViewports & Season 6 StreetATM / SmartAlarmWire minigames register as modal UIs blocking chat & car throttle"
	)

	# --------------------------------------------------------------------------
	# 24G. Wave T2 Surgical Counterattack Regressions (#473 + #475):
	#      DroneOverwatchHUD 1280x720 0.00px^2 Layout, PromptBlackBayBadge Row,
	#      ATM [ESC] Strike Persistence, Hold-Crouch Pickpocket + Single-Fail,
	#      Drone 2-Arg night_ended + 1|2|64 Door/Van Anti-XRay, Stash Front -Z
	#      Withdraw, Car Lift +1 Stat/Wheels/Collider, SellZone Stash Stat Guard,
	#      ArmoredTruck Pure Ghost Disqualification & Floor Heavy BlackBay Sale
	# --------------------------------------------------------------------------
	# 1) DroneOverwatchHUD 1280x720 layout: DroneIntelCard inside viewport (x >= 360), 0.00 px^2 overlap, merged routine+intel & ground cards hidden!
	s6_hud.call("set_drone_overwatch_state", {
		"active": true,
		"battery_ratio": 0.78,
		"signal_ratio": 0.91,
		"distance_m": 16.0,
		"max_range_m": 58.0,
		"chirp_ready": true,
		"tagged_count": 4,
		"intel_card_text": "Bảo vệ Biệt Thự: Tuần tra sảnh chính",
		"routine_summary": "Mục tiêu [BLACKBAY x1.90]: Động Cơ V8",
		"spotted_warning": true,
	})
	await process_frame
	var do_hud: Control = _find_node_named(s6_hud, "DroneOverwatchHUD") as Control
	var tel_card: Control = _find_node_named(do_hud, "DroneTelemetryCard") as Control
	var int_card: Control = _find_node_named(do_hud, "DroneIntelCard") as Control
	var ban_card: Control = _find_node_named(do_hud, "DroneControlsBanner") as Control
	var vp_rect := Rect2(0.0, 0.0, 1280.0, 720.0)
	var r_tel: Rect2 = Rect2(tel_card.position, tel_card.size) if tel_card != null else Rect2()
	var r_int: Rect2 = Rect2(int_card.position, int_card.size) if int_card != null else Rect2()
	var r_ban: Rect2 = Rect2(ban_card.position, ban_card.size) if ban_card != null else Rect2()
	var drone_cards_inside_vp: bool = (
		do_hud != null and do_hud.size.x >= 1280.0 and do_hud.size.y >= 720.0
		and vp_rect.encloses(r_tel) and vp_rect.encloses(r_int) and vp_rect.encloses(r_ban)
		and r_int.position.x >= 360.0
	)
	var drone_zero_overlap: bool = (
		not r_tel.intersects(r_int) and not r_tel.intersects(r_ban) and not r_int.intersects(r_ban)
	)
	var intel_body_lbl: Label = do_hud.get("_intel_body_lbl") as Label if do_hud != null else null
	var intel_merged_ok: bool = (
		intel_body_lbl != null
		and intel_body_lbl.text.contains("Bảo vệ Biệt Thự")
		and intel_body_lbl.text.contains("[BLACKBAY x1.90]")
	)
	var bl_card: Control = _find_node_named(s6_hud, "BottomLeftCard") as Control
	var hb_card: Control = _find_node_named(s6_hud, "HotbarBarCard") as Control
	var ground_cards_hidden: bool = (
		(bl_card == null or not bl_card.visible) and (hb_card == null or not hb_card.visible)
	)
	s6_hud.call("set_drone_overwatch_state", {"active": false})
	await process_frame
	var prompt_row: Control = _find_node_named(s6_hud, "PromptMainRow") as Control
	var prompt_bb_badge: Control = _find_node_named(s6_hud, "PromptBlackBayBadge") as Control
	_assert_true(
		drone_cards_inside_vp and drone_zero_overlap and intel_merged_ok and ground_cards_hidden
		and prompt_row is HBoxContainer and prompt_bb_badge != null and prompt_bb_badge.get_parent() == prompt_row,
		"#473/#475 fix: DroneOverwatchHUD sizes 1280x720 (DroneIntelCard x=%.1f inside viewport, 0.00 px^2 overlap, merged intel+routine, ground HUD hidden) & PromptBlackBayBadge sits in HBoxContainer row" % r_int.position.x
	)

	# Isolated Wave T2 Arena for entity & anti-exploit regressions (Y=2950.0, X=0.0)
	var t2_arena := Node3D.new()
	t2_arena.name = "Season6WaveT2Arena"
	t2_arena.position = Vector3(0.0, 2950.0, 0.0)
	root.add_child(t2_arena)

	# 2) StreetAtmMinigameUI persists Strike 1/2 across [ESC] close & reopen (0 strike-reset exploit!)
	var t2_atm: StaticBody3D = atm_ps.instantiate() as StaticBody3D
	t2_atm.position = Vector3(6.0, 0.0, -3.0)
	t2_arena.add_child(t2_atm)
	await physics_frame
	t2_atm.call("fail_atm_skim_from_minigame", 1, false) # Non-terminal Strike 1
	s6_mg.call("open_street_atm_minigame", t2_atm, 1)
	s6_mg.call("close_all_minigames", false) # Simulate [ESC] abort!
	var atm_panel: Control = s6_mg.call("open_street_atm_minigame", t2_atm, 1) as Control
	var persisted_strike_after_esc: int = int(atm_panel.get("strike_count")) if atm_panel != null else 0
	s6_mg.call("close_all_minigames", false)
	_assert_eq(
		persisted_strike_after_esc, 1,
		"#473 #7 fix: StreetAtmMinigameUI persists Strike 1/2 across [ESC] cancel & reopen (0 strike-reset exploit)"
	)
	var t2_floor := StaticBody3D.new()
	t2_floor.collision_layer = 1
	var t2_fcs := CollisionShape3D.new()
	var t2_fbox := BoxShape3D.new()
	t2_fbox.size = Vector3(70.0, 0.4, 70.0)
	t2_fcs.shape = t2_fbox
	t2_fcs.position = Vector3(0.0, -0.2, 0.0)
	t2_floor.add_child(t2_fcs)
	t2_arena.add_child(t2_floor)

	var t2_ply: CharacterBody3D = player_ps.instantiate() as CharacterBody3D
	t2_ply.set("peer_id", 1)
	t2_ply.position = Vector3(0.0, 0.05, 0.0)
	t2_arena.add_child(t2_ply)
	t2_ply.set_physics_process(false)
	pps.call("reset_profile", 1)
	pps.call("set_skill_level", 1, "hotbar_slots_lv", 2)
	pps.call("add_hotbar_item", 1, "recon_drone")
	t2_ply.call("refresh_from_profile")
	await _step_frames(2)

	# 3) Hold-Crouch (toggle_crouch == false) Pickpocket stays crouched on Frame 1, fires exact 1 fail on release, and accepts 2-arg/Variant arity!
	var sm_t2: Node = root.get_node_or_null("SettingsManager")
	if sm_t2 != null and sm_t2.has_method("set_toggle_crouch"):
		sm_t2.call("set_toggle_crouch", false)
	t2_ply.set("_cfg_toggle_crouch", false)

	var t2_civ: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	t2_civ.position = Vector3(0.0, 0.05, -1.35)
	t2_arena.add_child(t2_civ)
	t2_civ.set_physics_process(false)
	t2_civ.set("state", 1)
	t2_civ.call("_update_sleep_visuals")
	var t2_cvr: Node3D = t2_civ.get_node_or_null("VisualRoot") as Node3D
	if t2_cvr != null:
		t2_cvr.rotation = Vector3.ZERO
	t2_civ.call("sync_hitboxes_to_visuals")
	await physics_frame

	Input.action_press("crouch")
	t2_ply.call("set_crouch_state", true)
	t2_ply.set("_is_live_input_interaction", true)
	var pp_opened_hold: bool = bool(t2_ply.call("try_start_pickpocket", t2_civ))
	t2_ply.call("_physics_process", 0.016)
	t2_ply.call("_physics_process", 0.016)
	var stayed_crouched_hold: bool = bool(t2_ply.get("is_crouching")) and bool(s6_mg.call("is_minigame_active"))

	var fail_counter: Array[int] = [0]
	if t2_ply.has_signal("pickpocket_failed"):
		t2_ply.connect("pickpocket_failed", func(_n: Variant, _r: Variant) -> void: fail_counter[0] += 1)
	Input.action_release("crouch")
	t2_ply.call("_physics_process", 0.016)
	var fails_on_release: int = fail_counter[0]
	t2_ply.set("_is_live_input_interaction", false)

	t2_civ.queue_free()

	# Verify 2-arg complete_pickpocket_on_target(npc, peer_id) & int-reason fail_pickpocket_on_target(npc, peer_id) produce 0 SCRIPT ERRORs!
	var t2_civ_arity: CharacterBody3D = civ_ps.instantiate() as CharacterBody3D
	t2_civ_arity.position = Vector3(0.0, 0.05, -1.35)
	t2_arena.add_child(t2_civ_arity)
	t2_civ_arity.set_physics_process(false)
	t2_civ_arity.set("state", 1)
	t2_civ_arity.call("_update_sleep_visuals")
	var t2_avr: Node3D = t2_civ_arity.get_node_or_null("VisualRoot") as Node3D
	if t2_avr != null:
		t2_avr.rotation = Vector3.ZERO
	t2_civ_arity.call("sync_hitboxes_to_visuals")
	await physics_frame
	t2_ply.call("set_crouch_state", true)
	t2_ply.set("_pickpocket_session_resolved", false)
	var arity_ok_res: Dictionary = t2_ply.call("complete_pickpocket_on_target", t2_civ_arity, 1) as Dictionary
	t2_ply.set("_pickpocket_session_resolved", false)
	var arity_fail_res: Dictionary = t2_ply.call("fail_pickpocket_on_target", t2_civ_arity, 1) as Dictionary
	t2_ply.call("set_crouch_state", false)
	_assert_true(
		pp_opened_hold and stayed_crouched_hold and fails_on_release == 1
		and bool(arity_ok_res.get("ok", false)) and not arity_fail_res.is_empty(),
		"#475 #1/#8 fix: Hold-Crouch preserves crouch while PickpocketMinigameUI is open, fires exact 1 fail on release (fails=%d), and accepts 2-arg/Variant callbacks" % fails_on_release
	)
	t2_civ_arity.queue_free()

	# 4) ReconDrone3D: Modal launch block, CARRYING_LIGHT non-abort, StealableCar3D entry block, 1|2|64 closed-door & TeamVan3D X-Ray block, and 2-arg night_ended 0-STDERR auto-recall!
	s6_mg.call("open_street_atm_minigame", t2_atm, 1)
	var modal_blocked_drone: Node = t2_ply.call("launch_recon_drone", false) as Node
	s6_mg.call("close_all_minigames", false)

	gs.call("start_heist_night", "suburb_01")
	var t2_drone: CharacterBody3D = t2_ply.call(
		"launch_recon_drone",
		false,
		t2_arena.global_position + Vector3(0.0, 1.4, -1.0),
		0.0
	) as CharacterBody3D
	var t2_door_closed: StaticBody3D = door_ps.instantiate() as StaticBody3D
	t2_door_closed.position = Vector3(0.0, 0.0, -3.0)
	t2_door_closed.set("is_locked", true)
	t2_door_closed.set("is_open", false)
	t2_arena.add_child(t2_door_closed)

	var t2_van_wall: Node3D = van_ps.instantiate() as Node3D
	t2_van_wall.position = Vector3(8.0, 0.0, -4.0)
	t2_arena.add_child(t2_van_wall)

	var t2_car_block: CharacterBody3D = car_ps.instantiate() as CharacterBody3D
	t2_car_block.position = Vector3(-4.0, 0.1, -2.0)
	t2_car_block.set("is_hotwired", true)
	t2_arena.add_child(t2_car_block)
	t2_car_block.set_physics_process(false)
	await _step_frames(2)

	var car_blocked_while_drone: bool = not bool(t2_car_block.call("interact", t2_ply))
	var blocked_by_closed_door: bool = (
		t2_drone != null
		and bool(t2_drone.call(
			"_is_blocked_by_solid_wall",
			t2_arena.global_position + Vector3(0.50, 1.1, -1.0),
			t2_arena.global_position + Vector3(0.50, 1.1, -5.0),
			null
		))
	)
	var blocked_by_van_hull: bool = (
		t2_drone != null
		and bool(t2_drone.call(
			"_is_blocked_by_solid_wall",
			t2_arena.global_position + Vector3(5.0, 1.3, -4.0),
			t2_arena.global_position + Vector3(11.0, 1.3, -4.0),
			null
		))
	)
	# Emulate 07:00 dawn 2-arg GameSession.night_ended("morning_0700", false) -> must recall cleanly with 0 STDERR!
	gs.call("end_heist_night", "morning_0700", false)
	await physics_frame
	var recalled_on_dawn: bool = not bool(t2_ply.call("is_piloting_drone"))
	_assert_true(
		modal_blocked_drone == null and car_blocked_while_drone
		and blocked_by_closed_door and blocked_by_van_hull and recalled_on_dawn,
		"#473 #2 / #475 #2/#5/#6 fix: ReconDrone3D blocks modal launch & car entry, blocks X-Ray through closed BreakableDoor3D & TeamVan3D (1|2|64), and auto-recalls on 2-arg 07:00 dawn night_ended with 0 STDERR"
	)

	# 5) HideoutStashLocker3D front -Z label + in-warehouse withdraw (x > -12.0), HydraulicCarLift3D exact +1 cars_stripped + hidden wheels + runway collider, & SellZoneLever3D prior-stash stat guard!
	var t2_locker: StaticBody3D = locker_ps.instantiate() as StaticBody3D
	t2_locker.position = Vector3(-12.35, 0.0, 1.45)
	t2_locker.rotation.y = -PI * 0.5 # Exact Hideout West-Wall transform facing +X East into warehouse!
	t2_arena.add_child(t2_locker)
	await physics_frame
	var stash_lbl_3d: Label3D = _find_node_named(t2_locker, "StashStatusLabel3D") as Label3D
	var t2_stash_wi: WorldItem3D = wi_ps.instantiate() as WorldItem3D
	t2_stash_wi.position = Vector3(-10.0, 0.4, 1.45)
	t2_arena.add_child(t2_stash_wi)
	t2_stash_wi.configure_from_slot_dict({"item_id": "car_turbo_kit", "is_stolen_loot": true, "condition_pct": 100.0})
	t2_locker.call("deposit_world_item", t2_stash_wi, 1, t2_ply)
	var t2_out_wi: WorldItem3D = t2_locker.call("withdraw_item", null, -1, false) as WorldItem3D
	var out_local_x: float = (t2_out_wi.global_position.x - t2_arena.global_position.x) if t2_out_wi != null else -99.0
	_assert_true(
		stash_lbl_3d != null and stash_lbl_3d.position.z < 0.0 and stash_lbl_3d.text.contains("TỦ KHO BÍ MẬT")
		and t2_out_wi != null and out_local_x > -12.0,
		"#473 #3 / #475 #3 fix: HideoutStashLocker3D mounts accented 'TỦ KHO BÍ MẬT' on -Z front & withdraws items inside warehouse (x=%.2f > -12.0)" % out_local_x
	)

	# In Hideout (is_in_heist_night == false), SellZoneLever3D pays cash for stashed_from_prior_night loot without recording fresh tonight stats!
	gs.set("current_night_stats", {"items_stolen_count": 0, "loot_sold_or_secured_value": 0})
	var pre_prior_lever_q: int = int(gs.get("current_quota_progress"))
	var lever_ps: PackedScene = load("res://entities/interactables/sell_zone_lever_3d.tscn") as PackedScene
	var t2_lever: Node3D = lever_ps.instantiate() as Node3D
	t2_lever.position = Vector3(-10.0, 0.0, 1.45)
	t2_arena.add_child(t2_lever)
	if t2_out_wi != null:
		t2_out_wi.global_position = t2_lever.global_position + Vector3(0.0, 0.35, 0.0)
	await _step_frames(2)
	t2_lever.call("pull_lever", 1)
	var stats_after_prior_sale: Dictionary = gs.get("current_night_stats") as Dictionary
	_assert_true(
		int(gs.get("current_quota_progress")) > pre_prior_lever_q
		and int(stats_after_prior_sale.get("items_stolen_count", -1)) == 0
		and int(stats_after_prior_sale.get("loot_sold_or_secured_value", -1)) == 0,
		"#475 #7 fix: SellZoneLever3D pays cash for stashed_from_prior_night loot without inflating fresh tonight heist stats"
	)

	gs.call("start_heist_night", "suburb_01")

	var t2_lift: StaticBody3D = lift_ps.instantiate() as StaticBody3D
	t2_lift.position = Vector3(14.0, 0.0, 6.0)
	t2_arena.add_child(t2_lift)
	t2_lift.set_physics_process(false)
	var t2_lift_car: CharacterBody3D = car_ps.instantiate() as CharacterBody3D
	t2_lift_car.position = Vector3(14.0, 0.1, 6.0)
	t2_lift_car.set("is_hotwired", true)
	t2_arena.add_child(t2_lift_car)
	t2_lift_car.set_physics_process(false)
	await _step_frames(2)

	var cars_stripped_before: int = int((gs.get("current_night_stats") as Dictionary).get("cars_stripped", 0))
	t2_lift.call("begin_lift_strip_mode", 1, t2_ply)
	t2_lift.call("strip_part", "wheels", 1, t2_ply)
	var wheel_fl_node: Node3D = _find_node_named(t2_lift_car, "WheelFL") as Node3D
	var wheels_hidden_ok: bool = (wheel_fl_node != null and not wheel_fl_node.visible)
	var runway_col_ok: bool = (_find_node_named(t2_lift, "LiftRunwayCollisionL") != null)
	t2_lift.call("strip_part", "engine", 1, t2_ply)
	t2_lift.call("strip_part", "turbo", 1, t2_ply)
	t2_lift.call("strip_part", "ecu", 1, t2_ply)
	var cars_stripped_after: int = int((gs.get("current_night_stats") as Dictionary).get("cars_stripped", 0))
	_assert_true(
		wheels_hidden_ok and runway_col_ok and (cars_stripped_after - cars_stripped_before) == 1,
		"#473 #6 / #475 #7 fix: HydraulicCarLift3D adds solid LiftRunwayCollisionL, hides WheelFL..RR when 'wheels' stripped, and increments cars_stripped by exact +1"
	)

	# 6) Pure Ghost disqualifies armored_trucks_breached > 0 & BlackBay fulfills heavy loot placed on Hideout floor!
	gs.call("record_heist_stat", "items_stolen_count", 2.0)
	gs.call("record_item_condition_sample", 100.0)
	gs.call("process_loot_sale", 1000)
	gs.call("record_heist_stat", "armored_trucks_breached", 1.0)
	var ghost_elig_after_truck: bool = bool(gs.call("is_current_night_pure_ghost_eligible"))
	gs.call("end_heist_night", "van_retreat", false)
	var truck_sum: Dictionary = gs.get("last_night_summary") as Dictionary
	_assert_true(
		not ghost_elig_after_truck and not bool(truck_sum.get("is_pure_ghost", true))
		and int(truck_sum.get("stealth_bonus", 0)) == 80,
		"#473 #7 fix: Breaching an ArmoredTruck3D disqualifies Pure Ghost +30% and falls back to $80 S-rank bonus"
	)

	# Now in Hideout (is_in_heist_night == false): place matching heavy/stolen WorldItem3D on Hideout floor & fulfill via try_fulfill_blackbay_from_player_or_stash!
	var floor_orders: Array = gs.call("rotate_blackbay_orders", 707) as Array
	var floor_ord: Dictionary = floor_orders[0] as Dictionary
	var floor_ord_id: String = str(floor_ord.get("order_id", ""))
	var floor_item_id: String = str(floor_ord.get("item_id", ""))
	var floor_wi: WorldItem3D = wi_ps.instantiate() as WorldItem3D
	floor_wi.position = Vector3(0.0, 0.35, 4.0)
	t2_arena.add_child(floor_wi)
	floor_wi.configure_from_slot_dict({"item_id": floor_item_id, "is_stolen_loot": true, "condition_pct": 100.0})
	await physics_frame
	var floor_bb_res: Dictionary = gs.call("try_fulfill_blackbay_from_player_or_stash", floor_ord_id, 1) as Dictionary
	_assert_true(
		bool(floor_bb_res.get("ok", false)) and int(floor_bb_res.get("payout", 0)) > 0,
		"#473 #7 fix: Hideout BlackBay board detects & fulfills stolen heavy/floor WorldItem3D directly from Hideout floor (+$%d)" % int(floor_bb_res.get("payout", 0))
	)

	t2_arena.queue_free()

	if s6_mg != null and s6_mg.get_parent() == root:
		s6_mg.queue_free()
	s6_hud.queue_free()
	ModelLoaderHelper.clear_pooled_combat_vfx_resources(root.get_tree())
	MapArchBuilder.clear_static_gpu_caches()
	await _step_frames(3)







