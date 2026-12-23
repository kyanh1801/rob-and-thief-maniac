extends Node

# GameRegistry Autoload ("*res://data/registry.gd")
# Central catalog of all Weapons, Items, Loot, Clues, Maps, Skills, and Armor tiers.

const REQUIRED_INPUT_KEYS: Dictionary = {
	"move_forward": 87,
	"move_back": 83,
	"move_left": 65,
	"move_right": 68,
	"jump": 32,
	"sprint": 4194325,
	"crouch": 4194326,
	"interact": 69,
	"drop_throw": 71,
	"pocket_item": 66,
	"use_utility": 70,
	"ping_mark": 81,
	"toggle_camera": 86,
	"push_to_radio": 84,
	"reload_weapon": 82,
	"toggle_mic_mute": 77,
	"pause_menu": 4194305,
	"slot_1": 49,
	"slot_2": 50,
	"slot_3": 51,
	"slot_4": 52,
	"slot_5": 53,
	"slot_6": 54,
	"slot_7": 55,
	"slot_8": 56,
	"slot_9": 57,
	"slot_0": 48,
}

var weapons: Dictionary = {}
var items: Dictionary = {}
var maps: Dictionary = {}
var skills_meta: Dictionary = {}
var armor_tiers_meta: Dictionary = {}
var _initialized: bool = false


func _init() -> void:
	_ensure_initialized()


func _ready() -> void:
	_ensure_initialized()
	_ensure_input_actions()


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_register_weapons()
	_register_items()
	_register_maps()
	_register_skills_and_armor()


func _ensure_input_actions() -> void:
	for action_key: Variant in REQUIRED_INPUT_KEYS.keys():
		var action_name: String = String(action_key)
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)
			var ev: InputEventKey = InputEventKey.new()
			ev.physical_keycode = int(REQUIRED_INPUT_KEYS[action_name]) as Key
			InputMap.action_add_event(action_name, ev)
	if not InputMap.has_action("primary_attack"):
		InputMap.add_action("primary_attack")
		var mb_left: InputEventMouseButton = InputEventMouseButton.new()
		mb_left.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("primary_attack", mb_left)
	if not InputMap.has_action("aim_secondary"):
		InputMap.add_action("aim_secondary")
		var mb_right: InputEventMouseButton = InputEventMouseButton.new()
		mb_right.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("aim_secondary", mb_right)


func _register_weapons() -> void:
	weapons.clear()
	_add_weapon({
		"id": "fists",
		"display_name_vi": "Tay Không (Đấm)",
		"description_vi": "Đấm tay không gây choáng chậm (~1 phút), tiếng động nhỏ, không hỏng.",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": false,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": false,
		"headshot_oneshot": false,
		"oneshot_anywhere": false,
		"headshot_multiplier": 1.0,
		"standing_damage": 25.0,
		"knockout_duration": 60.0,
		"hits_to_ko": 4,
		"hits_to_kill": 0,
		"door_hits_to_break": 0,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 2.25,
		"cooldown_sec": 0.42,
		"noise_radius": 2.0,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 0,
		"model_path": "res://assets/models/characters/fp_hands.glb",
	})
	_add_weapon({
		"id": "bat",
		"display_name_vi": "Gậy Bóng Chày",
		"description_vi": "Vũ khí đánh ngất ragdoll ~60 giây, sải đánh khá.",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": false,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": false,
		"headshot_oneshot": false,
		"oneshot_anywhere": false,
		"headshot_multiplier": 1.25,
		"standing_damage": 50.0,
		"knockout_duration": 60.0,
		"hits_to_ko": 2,
		"hits_to_kill": 0,
		"door_hits_to_break": 0,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 2.3,
		"cooldown_sec": 0.55,
		"noise_radius": 4.5,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 60,
		"model_path": "res://assets/models/weapons/bat.glb",
	})
	_add_weapon({
		"id": "pan",
		"display_name_vi": "Chảo Gang",
		"description_vi": "Đập ngất ragdoll ~60 giây kèm tiếng boong vui nhộn.",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": false,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": false,
		"headshot_oneshot": false,
		"oneshot_anywhere": false,
		"headshot_multiplier": 1.25,
		"standing_damage": 50.0,
		"knockout_duration": 60.0,
		"hits_to_ko": 2,
		"hits_to_kill": 0,
		"door_hits_to_break": 0,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 2.30,
		"cooldown_sec": 0.50,
		"noise_radius": 3.8,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 70,
		"model_path": "res://assets/models/weapons/pan.glb",
	})
	_add_weapon({
		"id": "crowbar",
		"display_name_vi": "Xà Beng",
		"description_vi": "Đánh ngất ~60 giây và nạy bung cửa gỗ nhanh nhưng rất ồn.",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": false,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": false,
		"headshot_oneshot": false,
		"oneshot_anywhere": false,
		"headshot_multiplier": 1.25,
		"standing_damage": 50.0,
		"knockout_duration": 60.0,
		"hits_to_ko": 2,
		"hits_to_kill": 0,
		"door_hits_to_break": 2,
		"can_pry_doors": true,
		"wall_penetration_count": 0,
		"range_m": 2.2,
		"cooldown_sec": 0.55,
		"noise_radius": 7.5,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 110,
		"model_path": "res://assets/models/weapons/crowbar.glb",
	})
	_add_weapon({
		"id": "hammer",
		"display_name_vi": "Búa Tạ (Hammer)",
		"description_vi": "1 phát bay cửa gỗ; đập người đứng = ngất ngay; đập bồi người đang ngất = khử thẳng!",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": false,
		"knockout_on_standing": true,
		"lethal_on_knocked_out": true,
		"headshot_oneshot": false,
		"oneshot_anywhere": false,
		"headshot_multiplier": 1.0,
		"standing_damage": 110.0,
		"knockout_duration": 60.0,
		"hits_to_ko": 1,
		"hits_to_kill": 1,
		"door_hits_to_break": 1,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 2.2,
		"cooldown_sec": 0.68,
		"noise_radius": 11.0,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 210,
		"model_path": "res://assets/models/weapons/hammer.glb",
	})
	_add_weapon({
		"id": "knife",
		"display_name_vi": "Dao Găm (Knife)",
		"description_vi": "Tốc độ đâm cực nhanh, rất êm, 3 nhát thân hoặc 2 nhát đầu khử mục tiêu.",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": true,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": true,
		"headshot_oneshot": false,
		"oneshot_anywhere": false,
		"headshot_multiplier": 2.0,
		"standing_damage": 34.0,
		"knockout_duration": 0.0,
		"hits_to_ko": 0,
		"hits_to_kill": 3,
		"door_hits_to_break": 0,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 2.25,
		"cooldown_sec": 0.28,
		"noise_radius": 2.2,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 140,
		"model_path": "res://assets/models/weapons/knife.glb",
	})
	_add_weapon({
		"id": "axe",
		"display_name_vi": "Rìu Cứu Hỏa (Axe)",
		"description_vi": "2 nhát bổ khử mục tiêu, 1 nhát bổ bay cửa gỗ.",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": true,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": true,
		"headshot_oneshot": false,
		"oneshot_anywhere": false,
		"headshot_multiplier": 1.0,
		"standing_damage": 75.0,
		"knockout_duration": 0.0,
		"hits_to_ko": 0,
		"hits_to_kill": 2,
		"door_hits_to_break": 1,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 2.35,
		"cooldown_sec": 0.62,
		"noise_radius": 9.5,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 190,
		"model_path": "res://assets/models/weapons/axe.glb",
	})
	_add_weapon({
		"id": "katana",
		"display_name_vi": "Kiếm Katana",
		"description_vi": "Tầm chém trung bình rộng, 1 nhát khử ngay tức khắc, 2 chém vỡ cửa.",
		"is_ranged": false,
		"is_automatic": false,
		"is_lethal": true,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": true,
		"headshot_oneshot": true,
		"oneshot_anywhere": true,
		"headshot_multiplier": 1.0,
		"standing_damage": 100.0,
		"knockout_duration": 0.0,
		"hits_to_ko": 0,
		"hits_to_kill": 1,
		"door_hits_to_break": 2,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 2.85,
		"cooldown_sec": 0.45,
		"noise_radius": 4.5,
		"ammo_type": "",
		"mag_size": 0,
		"shop_price": 350,
		"model_path": "res://assets/models/weapons/katana.glb",
	})
	_add_weapon({
		"id": "silenced_pistol",
		"display_name_vi": "Súng Lục Giảm Thanh",
		"description_vi": "Tiếng nổ êm ái; 2 viên vào thân hoặc 1 viên Headshot khử ngay.",
		"is_ranged": true,
		"is_automatic": false,
		"is_lethal": true,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": true,
		"headshot_oneshot": true,
		"oneshot_anywhere": false,
		"headshot_multiplier": 2.0,
		"standing_damage": 50.0,
		"knockout_duration": 0.0,
		"hits_to_ko": 0,
		"hits_to_kill": 2,
		"door_hits_to_break": 0,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 48.0,
		"cooldown_sec": 0.26,
		"noise_radius": 4.0,
		"ammo_type": "ammo_pistol",
		"mag_size": 12,
		"shop_price": 320,
		"model_path": "res://assets/models/weapons/silenced_pistol.glb",
	})
	_add_weapon({
		"id": "ak47",
		"display_name_vi": "Súng Trường AK-47",
		"description_vi": "Xả liên thanh cực mạnh, bắn nát cửa mỏng; 2 viên thân / 1 Headshot khử.",
		"is_ranged": true,
		"is_automatic": true,
		"is_lethal": true,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": true,
		"headshot_oneshot": true,
		"oneshot_anywhere": false,
		"headshot_multiplier": 2.0,
		"standing_damage": 50.0,
		"knockout_duration": 0.0,
		"hits_to_ko": 0,
		"hits_to_kill": 2,
		"door_hits_to_break": 3,
		"can_pry_doors": false,
		"wall_penetration_count": 0,
		"range_m": 70.0,
		"cooldown_sec": 0.12,
		"noise_radius": 28.0,
		"ammo_type": "ammo_rifle",
		"mag_size": 30,
		"shop_price": 520,
		"model_path": "res://assets/models/weapons/ak47.glb",
	})
	_add_weapon({
		"id": "barrett_50cal",
		"display_name_vi": "Đại Liên Bắn Tỉa Barrett .50 Cal",
		"description_vi": "1 viên Oneshot mọi vị trí, đục xuyên tường & xuyên nhiều mục tiêu (kết hợp Ping 5s)!",
		"is_ranged": true,
		"is_automatic": false,
		"is_lethal": true,
		"knockout_on_standing": false,
		"lethal_on_knocked_out": true,
		"headshot_oneshot": true,
		"oneshot_anywhere": true,
		"headshot_multiplier": 2.0,
		"standing_damage": 250.0,
		"knockout_duration": 0.0,
		"hits_to_ko": 0,
		"hits_to_kill": 1,
		"door_hits_to_break": 1,
		"can_pry_doors": false,
		"wall_penetration_count": 99,
		"range_m": 130.0,
		"cooldown_sec": 1.05,
		"noise_radius": 45.0,
		"ammo_type": "ammo_50bmg",
		"mag_size": 5,
		"shop_price": 950,
		"model_path": "res://assets/models/weapons/barrett_50cal.glb",
	})


func _add_weapon(d: Dictionary) -> void:
	var w: WeaponDef = WeaponDef.new()
	w.id = String(d.get("id", ""))
	w.display_name_vi = String(d.get("display_name_vi", ""))
	w.description_vi = String(d.get("description_vi", ""))
	w.is_ranged = bool(d.get("is_ranged", false))
	w.is_automatic = bool(d.get("is_automatic", false))
	w.is_lethal = bool(d.get("is_lethal", false))
	w.knockout_on_standing = bool(d.get("knockout_on_standing", false))
	w.lethal_on_knocked_out = bool(d.get("lethal_on_knocked_out", false))
	w.headshot_oneshot = bool(d.get("headshot_oneshot", false))
	w.oneshot_anywhere = bool(d.get("oneshot_anywhere", false))
	w.headshot_multiplier = float(d.get("headshot_multiplier", 1.0))
	w.standing_damage = float(d.get("standing_damage", 25.0))
	w.knockout_duration = float(d.get("knockout_duration", 60.0))
	w.hits_to_ko = int(d.get("hits_to_ko", 0))
	w.hits_to_kill = int(d.get("hits_to_kill", 0))
	w.door_hits_to_break = int(d.get("door_hits_to_break", 0))
	w.can_pry_doors = bool(d.get("can_pry_doors", false))
	w.wall_penetration_count = int(d.get("wall_penetration_count", 0))
	w.range_m = float(d.get("range_m", 2.0))
	w.cooldown_sec = float(d.get("cooldown_sec", 0.5))
	w.noise_radius = float(d.get("noise_radius", 3.0))
	w.ammo_type = String(d.get("ammo_type", ""))
	w.mag_size = int(d.get("mag_size", 0))
	w.has_durability = false
	w.shop_price = int(d.get("shop_price", 0))
	w.model_path = String(d.get("model_path", ""))
	weapons[w.id] = w


func _register_items() -> void:
	items.clear()
	# 1. Register weapon items (Shop items -> is_stolen_loot MUST be false!)
	for w_key: Variant in weapons.keys():
		var w_id: String = String(w_key)
		var w: WeaponDef = weapons[w_id] as WeaponDef
		_add_item({
			"id": w.id,
			"display_name_vi": w.display_name_vi,
			"description_vi": w.description_vi,
			"category": "weapon",
			"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
			"base_value": 0,
			"shop_price": w.shop_price,
			"can_buy_in_shop": w.id != "fists",
			"shop_stack_amount": 1,
			"is_stolen_loot": false,
			"is_heavy_two_hand": false,
			"occupies_hotbar": w.id != "fists",
			"required_hacker_lv": 0,
			"special_clue_tag": "",
			"weapon_id": w.id,
			"mass_kg": 2.5,
			"drop_noise_radius": 4.0,
			"model_path": w.model_path,
		})

	# 2. Consumables (Shop items -> is_stolen_loot = false)
	_add_item({
		"id": "medkit",
		"display_name_vi": "Bộ Sơ Cứu (Medkit)",
		"description_vi": "Tự băng bó khi đang bò lết hoặc cứu đồng đội đứng dậy chiến đấu tiếp.",
		"category": "consumable",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 65,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 1.2,
		"drop_noise_radius": 2.5,
		"model_path": "res://assets/models/tools/medkit.glb",
	})
	_add_item({
		"id": "lockpick",
		"display_name_vi": "Kẹp Cạy Khóa (Lockpick)",
		"description_vi": "Vật phẩm tiêu hao ở ô phụ trợ dùng cạy cửa khóa & buồng giam.",
		"category": "consumable",
		"weight_class": ItemDef.WeightClass.UTILITY_CONSUMABLE,
		"base_value": 0,
		"shop_price": 20,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": false,
		"mass_kg": 0.3,
		"drop_noise_radius": 1.5,
		"model_path": "res://assets/models/tools/lockpick.glb",
	})
	_add_item({
		"id": "ziptie",
		"display_name_vi": "Dây Rút Nhựa (Zip-tie)",
		"description_vi": "Vật phẩm tiêu hao ở ô phụ trợ dùng trói cố định NPC đang bất tỉnh.",
		"category": "consumable",
		"weight_class": ItemDef.WeightClass.UTILITY_CONSUMABLE,
		"base_value": 0,
		"shop_price": 25,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": false,
		"mass_kg": 0.3,
		"drop_noise_radius": 1.5,
		"model_path": "res://assets/models/tools/ziptie.glb",
	})
	_add_item({
		"id": "ammo_pistol",
		"display_name_vi": "Hộp Đạn Súng Lục (x12)",
		"description_vi": "Đạn tiêu hao cho Súng Lục Giảm Thanh.",
		"category": "consumable",
		"weight_class": ItemDef.WeightClass.UTILITY_CONSUMABLE,
		"base_value": 0,
		"shop_price": 35,
		"can_buy_in_shop": true,
		"shop_stack_amount": 12,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": false,
		"mass_kg": 0.8,
		"drop_noise_radius": 2.0,
		"model_path": "res://assets/models/weapons/silenced_pistol.glb",
	})
	_add_item({
		"id": "ammo_rifle",
		"display_name_vi": "Băng Đạn Trường AK (x30)",
		"description_vi": "Đạn tiêu hao cho Súng Trường AK-47.",
		"category": "consumable",
		"weight_class": ItemDef.WeightClass.UTILITY_CONSUMABLE,
		"base_value": 0,
		"shop_price": 75,
		"can_buy_in_shop": true,
		"shop_stack_amount": 30,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": false,
		"mass_kg": 1.2,
		"drop_noise_radius": 2.5,
		"model_path": "res://assets/models/weapons/ak47.glb",
	})
	_add_item({
		"id": "ammo_50bmg",
		"display_name_vi": "Đạn Xuyên Phá .50 BMG (x5)",
		"description_vi": "Đạn cỡ lớn đục xuyên tường cho Barrett .50 Cal.",
		"category": "consumable",
		"weight_class": ItemDef.WeightClass.UTILITY_CONSUMABLE,
		"base_value": 0,
		"shop_price": 90,
		"can_buy_in_shop": true,
		"shop_stack_amount": 5,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": false,
		"mass_kg": 1.5,
		"drop_noise_radius": 2.8,
		"model_path": "res://assets/models/weapons/barrett_50cal.glb",
	})

	# 3. Permanent Utility (is_stolen_loot = false)
	_add_item({
		"id": "glass_cutter",
		"display_name_vi": "Dao Cắt Kính Vĩnh Viễn",
		"description_vi": "Mua 1 lần dùng mãi ở ô phụ trợ để cắt cửa kính không gây tiếng động.",
		"category": "utility",
		"weight_class": ItemDef.WeightClass.UTILITY_PERMANENT,
		"base_value": 0,
		"shop_price": 150,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": false,
		"mass_kg": 0.6,
		"drop_noise_radius": 2.0,
		"model_path": "res://assets/models/tools/glass_cutter.glb",
	})
	_add_item({
		"id": "stethoscope",
		"display_name_vi": "Ống Nghe Phá Két (dB)",
		"description_vi": "Dụng cụ vĩnh viễn ở ô phụ trợ giúp nghe đỉnh âm thanh dB khi xoay mã két sắt.",
		"category": "utility",
		"weight_class": ItemDef.WeightClass.UTILITY_PERMANENT,
		"base_value": 0,
		"shop_price": 130,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": false,
		"mass_kg": 0.5,
		"drop_noise_radius": 1.6,
		"model_path": "res://assets/models/tools/stethoscope.glb",
	})

	# 4. Hotbar Gear (is_stolen_loot = false)
	_add_item({
		"id": "walkie_talkie",
		"display_name_vi": "Bộ Đàm (Walkie-Talkie)",
		"description_vi": "Bấm giữ [T] để liên lạc giọng nói xuyên bản đồ với đồng đội có bộ đàm.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 80,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 0.9,
		"drop_noise_radius": 2.5,
		"model_path": "res://assets/models/tools/walkie_talkie.glb",
	})
	_add_item({
		"id": "hacker_deck",
		"display_name_vi": "Máy Tính Công Nghệ Cao (Hacker Deck)",
		"description_vi": "Yêu cầu Hacker Cấp 1: Tắt Camera, rút Thẻ NH, Ping đỏ 5s; Cấp 2: Hack Ví Crypto & Báo động giả.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 280,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"required_hacker_lv": 1,
		"mass_kg": 1.8,
		"drop_noise_radius": 3.5,
		"model_path": "res://assets/models/tools/hacker_deck.glb",
	})
	_add_item({
		"id": "ac_sleep_gas",
		"display_name_vi": "Bình Khí Mê Điều Hòa",
		"description_vi": "Bơm vào cục nóng điều hòa ngoài sân để ru ngủ toàn bộ người trong nhà.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 140,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 1.6,
		"drop_noise_radius": 2.8,
		"model_path": "res://assets/models/tools/ac_sleep_gas.glb",
	})
	_add_item({
		"id": "blowtorch",
		"display_name_vi": "Đèn Khò Cắt Két & Xe Bọc Thép",
		"description_vi": "Khò cắt két sắt gắn tường và phá khóa cửa hậu Xe Bọc Thép (phát tiếng ồn lớn).",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 165,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 1.8,
		"drop_noise_radius": 3.2,
		"model_path": "res://assets/models/tools/blowtorch.glb",
	})
	_add_item({
		"id": "decoy_lure",
		"display_name_vi": "Đồng Hồ Dụ Cảnh Sát",
		"description_vi": "Ném ra hẹn giờ 2 giây rồi reo chuông lớn kéo Bảo vệ và Cảnh sát rời vị trí.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 45,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 0.7,
		"drop_noise_radius": 2.2,
		"model_path": "res://assets/models/tools/decoy_alarm_clock.glb",
	})
	_add_item({
		"id": "sleep_meat",
		"display_name_vi": "Bả Thịt Gây Mê Chó",
		"description_vi": "Miếng thịt tẩm thảo dược gây mê dùng ném dụ chó nghiệp vụ ngủ say.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 55,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 0.6,
		"drop_noise_radius": 1.8,
		"model_path": "res://assets/models/tools/sleep_meat.glb",
	})
	_add_item({
		"id": "tactical_duffle",
		"display_name_vi": "Túi Duffle Chiến Thuật (4 Ngăn)",
		"description_vi": "Túi vải bạt chuyên dụng: bấm [F] nhét tối đa 4 chiến lợi phẩm nhẹ, bấm [G] quăng cả túi qua cửa sổ vào cốp xe.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 125,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 1.1,
		"drop_noise_radius": 2.4,
		"model_path": "res://assets/models/tools/tactical_duffle.glb",
	})
	_add_item({
		"id": "spike_strip",
		"display_name_vi": "Bàn Đinh Chặn Xe (Spike Strip)",
		"description_vi": "Rải ngang mặt đường làm nổ lốp chặn đứng đoàn Xe Bọc Thép chở vàng.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 140,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 2.2,
		"drop_noise_radius": 3.0,
		"model_path": "res://assets/models/tools/spike_strip.glb",
	})
	_add_item({
		"id": "recon_drone",
		"display_name_vi": "Flycam Trinh Sát (Recon Drone)",
		"description_vi": "Triển khai từ tay hoặc Bàn Chỉ Huy Xe Tải để bay trinh sát, đánh dấu NPC/Camera/Đồ BlackBay và phát sóng âm dụ địch [R].",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 195,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 1.1,
		"drop_noise_radius": 2.4,
		"model_path": "res://assets/models/tools/recon_drone.glb",
	})
	_add_item({
		"id": "signal_cloner",
		"display_name_vi": "Máy Sao Chép Sóng Xe (Signal Cloner)",
		"description_vi": "Đứng trong bán kính 5m quanh Chủ Nhà VIP để sao chép chìa khóa thông minh, mở khóa xe sang trong 0.5s không hú còi.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 160,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 0.65,
		"drop_noise_radius": 2.0,
		"model_path": "res://assets/models/tools/signal_cloner.glb",
	})
	_add_item({
		"id": "micro_camera",
		"display_name_vi": "Camera Siêu Nhỏ (Micro-Camera)",
		"description_vi": "Gắn lên Hộp Thư hoặc Hiên Nhà để tự động theo dõi lịch sinh hoạt chủ nhà và lộ màu dây Hộp Báo Động Thông Minh.",
		"category": "gear",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 0,
		"shop_price": 90,
		"can_buy_in_shop": true,
		"shop_stack_amount": 1,
		"is_stolen_loot": false,
		"is_heavy_two_hand": false,
		"occupies_hotbar": true,
		"mass_kg": 0.35,
		"drop_noise_radius": 1.5,
		"model_path": "res://assets/models/tools/micro_camera.glb",
	})

	# 5. Stolen Light Loot (is_stolen_loot = true)
	_add_item({
		"id": "gold_ring",
		"display_name_vi": "Nhẫn Vàng Kim Cương",
		"description_vi": "Đồ trang sức nhẹ dễ bỏ túi Hotbar.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 60,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"mass_kg": 0.4,
		"drop_noise_radius": 2.0,
		"model_path": "res://assets/models/loot/gold_ring.glb",
	})
	_add_item({
		"id": "gold_watch",
		"display_name_vi": "Đồng Hồ Vàng Thuỵ Sĩ",
		"description_vi": "Đồng hồ mạ vàng lấp lánh giá trị khá.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 95,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"mass_kg": 0.5,
		"drop_noise_radius": 2.2,
		"model_path": "res://assets/models/loot/gold_watch.glb",
	})
	_add_item({
		"id": "cash_bundle",
		"display_name_vi": "Cọc Tiền Đô La",
		"description_vi": "Xấp tiền mặt mệnh giá lớn buộc đai tìm thấy trong ngăn kéo và két sắt.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 115,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"mass_kg": 0.35,
		"drop_noise_radius": 1.6,
		"model_path": "res://assets/models/loot/cash_bundle.glb",
	})
	_add_item({
		"id": "arcade_voucher",
		"display_name_vi": "Vé Thùng Máy Arcade",
		"description_vi": "Phiếu thưởng hiếm dùng quay Perk đặc quyền miễn phí tại máy Arcade Căn cứ.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 50,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"mass_kg": 0.15,
		"drop_noise_radius": 1.2,
		"model_path": "res://assets/models/loot/bank_card.glb",
	})
	_add_item({
		"id": "debit_card",
		"display_name_vi": "Thẻ Ghi Nợ Nội Địa",
		"description_vi": "Thẻ ngân hàng phổ thông; bán ở căn cứ hoặc quẹt rút trên máy POS Hacker.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 85,
		"card_min_balance": 110,
		"card_max_balance": 260,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"required_hacker_lv": 1,
		"mass_kg": 0.3,
		"drop_noise_radius": 1.8,
		"model_path": "res://assets/models/loot/bank_card.glb",
	})
	_add_item({
		"id": "bank_card",
		"display_name_vi": "Thẻ Ngân Hàng Hạng Đen",
		"description_vi": "Bán ở căn cứ hoặc dùng Máy Tính Hacker (Cấp 1) quẹt rút tiền nóng ngay.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 130,
		"card_min_balance": 180,
		"card_max_balance": 420,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"required_hacker_lv": 1,
		"mass_kg": 0.3,
		"drop_noise_radius": 1.8,
		"model_path": "res://assets/models/loot/bank_card.glb",
	})
	_add_item({
		"id": "gold_card",
		"display_name_vi": "Thẻ Tín Dụng Hạng Vàng",
		"description_vi": "Thẻ hạng vàng hạn mức cao; quẹt rút trên máy POS Hacker thưởng đậm.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 210,
		"card_min_balance": 320,
		"card_max_balance": 720,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"required_hacker_lv": 1,
		"mass_kg": 0.3,
		"drop_noise_radius": 1.8,
		"model_path": "res://assets/models/loot/bank_card.glb",
	})
	_add_item({
		"id": "black_card",
		"display_name_vi": "Thẻ Đen Quyền Lực",
		"description_vi": "Thẻ thượng lưu VIP chứa số dư khổng lồ khi giải ngân qua POS Hacker.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 380,
		"card_min_balance": 600,
		"card_max_balance": 1350,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"required_hacker_lv": 1,
		"mass_kg": 0.3,
		"drop_noise_radius": 1.8,
		"model_path": "res://assets/models/loot/bank_card.glb",
	})
	_add_item({
		"id": "crypto_wallet",
		"display_name_vi": "Ví Lạnh Crypto",
		"description_vi": "Chứa tài sản số lớn; dùng Máy Tính Hacker (Cấp 2) giải mã thưởng cực đậm.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 320,
		"is_fragile": true,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"required_hacker_lv": 2,
		"mass_kg": 0.6,
		"drop_noise_radius": 2.4,
		"model_path": "res://assets/models/loot/crypto_wallet.glb",
	})
	_add_item({
		"id": "luxury_laptop",
		"display_name_vi": "Laptop Doanh Nhân Mã Hóa",
		"description_vi": "Máy tính xách tay cao cấp dễ móp vỡ khi va đập mạnh.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 240,
		"is_fragile": true,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"required_hacker_lv": 1,
		"mass_kg": 1.6,
		"drop_noise_radius": 2.8,
		"model_path": "res://assets/models/loot/luxury_laptop.glb",
	})
	_add_item({
		"id": "secret_dossier_1",
		"display_name_vi": "Hồ Sơ Mật #1 (Sơ Đồ Đường Hầm)",
		"description_vi": "Manh mối 1/3 để mở khóa Kho Bạc Ngầm Bí Mật.",
		"category": "clue",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 200,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"special_clue_tag": "secret_dossier_1",
		"mass_kg": 0.8,
		"drop_noise_radius": 2.0,
		"model_path": "res://assets/models/loot/secret_dossier.glb",
	})
	_add_item({
		"id": "secret_dossier_2",
		"display_name_vi": "Hồ Sơ Mật #2 (Mã Khóa Vòm Thép)",
		"description_vi": "Manh mối 2/3 để mở khóa Kho Bạc Ngầm Bí Mật.",
		"category": "clue",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 200,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"special_clue_tag": "secret_dossier_2",
		"mass_kg": 0.8,
		"drop_noise_radius": 2.0,
		"model_path": "res://assets/models/loot/secret_dossier.glb",
	})
	_add_item({
		"id": "secret_dossier_3",
		"display_name_vi": "Hồ Sơ Mật #3 (Danh Sách Lịch Trực)",
		"description_vi": "Manh mối 3/3 để mở khóa Kho Bạc Ngầm Bí Mật.",
		"category": "clue",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 200,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"special_clue_tag": "secret_dossier_3",
		"mass_kg": 0.8,
		"drop_noise_radius": 2.0,
		"model_path": "res://assets/models/loot/secret_dossier.glb",
	})
	_add_item({
		"id": "car_turbo_kit",
		"display_name_vi": "Bộ Tăng Áp Kép (Twin-Turbo Kit)",
		"description_vi": "Phụ tùng độ công suất tháo từ Cầu Nâng Xe Thủy Lực; khách hàng chợ đen BlackBay săn lùng giá cao.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 240,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"mass_kg": 4.2,
		"drop_noise_radius": 3.4,
		"model_path": "res://assets/models/loot/car_turbo_kit.glb",
	})
	_add_item({
		"id": "car_ecu_module",
		"display_name_vi": "Hộp Đen ECU Xe Sang Mã Hóa",
		"description_vi": "Bộ điều khiển điện tử dễ móp vỡ tháo từ xe sang; giải mã tại Trạm Hacker Căn Cứ tăng x1.35 giá trị.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 210,
		"is_fragile": true,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"required_hacker_lv": 1,
		"mass_kg": 1.4,
		"drop_noise_radius": 2.6,
		"model_path": "res://assets/models/loot/car_ecu_module.glb",
	})
	_add_item({
		"id": "car_alloy_wheels",
		"display_name_vi": "Bộ Mâm Đúc Hợp Kim Thể Thao",
		"description_vi": "Bộ mâm hợp kim cao cấp tháo từ xe hơi trên Cầu Nâng Thủy Lực.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 180,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"mass_kg": 5.5,
		"drop_noise_radius": 3.8,
		"model_path": "res://assets/models/loot/car_turbo_kit.glb",
	})
	_add_item({
		"id": "atm_cash_cassette",
		"display_name_vi": "Hộc Tiền Mặt Cây ATM",
		"description_vi": "Khay đựng tiền niêm phong cạy nóng từ Cây ATM Đường Phố.",
		"category": "loot_light",
		"weight_class": ItemDef.WeightClass.LIGHT_SLOT,
		"base_value": 280,
		"is_stolen_loot": true,
		"occupies_hotbar": true,
		"mass_kg": 2.8,
		"drop_noise_radius": 3.5,
		"model_path": "res://assets/models/loot/cash_bundle.glb",
	})

	# 6. Heavy 2-Hand Stolen Loot (is_stolen_loot = true, requires heavy_lift_lv >= 1)
	_add_item({
		"id": "flat_tv",
		"display_name_vi": "TV Màn Hình Phẳng 65 Inch",
		"description_vi": "Vật nặng dễ vỡ bê 2 tay (cần Khuân Nặng Cấp 1), va đập mạnh làm giảm độ mới.",
		"category": "loot_heavy",
		"weight_class": ItemDef.WeightClass.HEAVY_TWO_HAND,
		"base_value": 220,
		"is_fragile": true,
		"is_stolen_loot": true,
		"is_heavy_two_hand": true,
		"occupies_hotbar": false,
		"mass_kg": 18.0,
		"drop_noise_radius": 13.0,
		"model_path": "res://assets/models/loot/flat_tv.glb",
	})
	_add_item({
		"id": "microwave",
		"display_name_vi": "Lò Vi Sóng Cao Cấp",
		"description_vi": "Vật nặng 2 tay dễ móp méo trong bếp nhà dân & biệt thự.",
		"category": "loot_heavy",
		"weight_class": ItemDef.WeightClass.HEAVY_TWO_HAND,
		"base_value": 160,
		"is_fragile": true,
		"is_stolen_loot": true,
		"is_heavy_two_hand": true,
		"occupies_hotbar": false,
		"mass_kg": 16.0,
		"drop_noise_radius": 11.5,
		"model_path": "res://assets/models/loot/microwave.glb",
	})
	_add_item({
		"id": "heavy_safe",
		"display_name_vi": "Két Sắt Nguyên Khối",
		"description_vi": "Vật siêu nặng giá trị cao trong Nhà Giàu (cần Khuân Nặng Cấp 1).",
		"category": "loot_heavy",
		"weight_class": ItemDef.WeightClass.HEAVY_TWO_HAND,
		"base_value": 480,
		"is_stolen_loot": true,
		"is_heavy_two_hand": true,
		"occupies_hotbar": false,
		"mass_kg": 55.0,
		"drop_noise_radius": 18.0,
		"model_path": "res://assets/models/loot/heavy_safe.glb",
	})
	_add_item({
		"id": "gold_statue",
		"display_name_vi": "Tượng Vàng Ròng Nghệ Thuật",
		"description_vi": "Chiến lợi phẩm 2 tay đắt giá bậc nhất của giới thượng lưu.",
		"category": "loot_heavy",
		"weight_class": ItemDef.WeightClass.HEAVY_TWO_HAND,
		"base_value": 600,
		"is_stolen_loot": true,
		"is_heavy_two_hand": true,
		"occupies_hotbar": false,
		"mass_kg": 38.0,
		"drop_noise_radius": 15.0,
		"model_path": "res://assets/models/loot/gold_statue.glb",
	})
	_add_item({
		"id": "bullion_crate",
		"display_name_vi": "Thùng Vàng Thỏi Niêm Phong",
		"description_vi": "Thùng vàng thỏi kho bạc chở trên Xe Bọc Thép (cần Khuân Nặng Cấp 1 bê 2 tay).",
		"category": "loot_heavy",
		"weight_class": ItemDef.WeightClass.HEAVY_TWO_HAND,
		"base_value": 540,
		"is_stolen_loot": true,
		"is_heavy_two_hand": true,
		"occupies_hotbar": false,
		"mass_kg": 42.0,
		"drop_noise_radius": 16.0,
		"model_path": "res://assets/models/loot/bullion_crate.glb",
	})
	_add_item({
		"id": "car_v8_engine",
		"display_name_vi": "Khối Động Cơ V8 Siêu Xe",
		"description_vi": "Động cơ V8 hạng nặng tháo từ Cầu Nâng Thủy Lực (cần Khuân Nặng Cấp 1 bê 2 tay); món hời lớn trên BlackBay.",
		"category": "loot_heavy",
		"weight_class": ItemDef.WeightClass.HEAVY_TWO_HAND,
		"base_value": 380,
		"is_stolen_loot": true,
		"is_heavy_two_hand": true,
		"occupies_hotbar": false,
		"mass_kg": 46.0,
		"drop_noise_radius": 16.5,
		"model_path": "res://assets/models/loot/car_v8_engine.glb",
	})


func _add_item(d: Dictionary) -> void:
	var item: ItemDef = ItemDef.new()
	item.id = String(d.get("id", ""))
	item.display_name_vi = String(d.get("display_name_vi", ""))
	item.description_vi = String(d.get("description_vi", ""))
	item.category = String(d.get("category", "loot_light"))
	item.weight_class = int(d.get("weight_class", ItemDef.WeightClass.LIGHT_SLOT))
	item.base_value = int(d.get("base_value", 0))
	item.shop_price = int(d.get("shop_price", 0))
	item.can_buy_in_shop = bool(d.get("can_buy_in_shop", false))
	item.shop_stack_amount = int(d.get("shop_stack_amount", 1))
	item.is_stolen_loot = bool(d.get("is_stolen_loot", false))
	item.is_heavy_two_hand = bool(d.get("is_heavy_two_hand", item.weight_class == ItemDef.WeightClass.HEAVY_TWO_HAND))
	item.occupies_hotbar = bool(d.get("occupies_hotbar", not item.is_heavy_two_hand and not item.is_utility_belt_item()))
	item.required_hacker_lv = int(d.get("required_hacker_lv", 0))
	item.special_clue_tag = String(d.get("special_clue_tag", ""))
	item.weapon_id = String(d.get("weapon_id", ""))
	item.mass_kg = float(d.get("mass_kg", 1.5))
	item.drop_noise_radius = float(d.get("drop_noise_radius", 3.0))
	item.is_fragile = bool(d.get("is_fragile", false))
	item.card_min_balance = int(d.get("card_min_balance", 0))
	item.card_max_balance = int(d.get("card_max_balance", 0))
	item.material_physics_class = String(
		d.get("material_physics_class", _infer_material_physics_class(item.id, item.category, item.is_fragile, item.is_heavy()))
	)
	item.model_path = String(d.get("model_path", ""))
	items[item.id] = item


func _infer_material_physics_class(
	item_id: String,
	category: String,
	is_fragile_flag: bool,
	is_heavy_flag: bool
) -> String:
	if item_id in ["gold_ring", "gold_watch"]:
		return "jewelry"
	if item_id in [
		"tactical_duffle",
		"duffle_bag",
		"cash_bundle",
		"medkit",
		"sleep_meat",
		"arcade_voucher",
		"ziptie",
		"secret_dossier_1",
		"secret_dossier_2",
		"secret_dossier_3",
		"classified_dossier",
	]:
		return "fabric"
	if item_id in ["bat"]:
		return "wood"
	if is_fragile_flag or item_id in [
		"flat_tv",
		"microwave",
		"luxury_laptop",
		"crypto_wallet",
		"hacker_deck",
		"walkie_talkie",
		"debit_card",
		"bank_card",
		"gold_card",
		"black_card",
		"glass_cutter",
		"decoy_lure",
		"recon_drone",
		"signal_cloner",
		"micro_camera",
		"car_ecu_module",
	]:
		return "glass_electronics"
	if is_heavy_flag or category == "weapon":
		return "metal"
	return "metal"


func _register_maps() -> void:
	maps.clear()
	_add_map({
		"id": "hideout",
		"display_name_vi": "Căn Cứ Bí Mật (Hideout)",
		"description_vi": "Nơi tập kết ban ngày: Khu Bán Đồ có Cần Gạt, Máy tính Shop, Bảng Skill và Gara Xe Tải.",
		"scene_path": "res://maps/hideout/hideout_map.tscn",
		"is_hideout": true,
		"unlocked_by_default": true,
		"quota_milestone_required": 0,
		"unlock_cost": 0,
		"required_clue_ids": PackedStringArray(),
		"is_special_clue_map": false,
		"difficulty_stars": 0,
	})
	_add_map({
		"id": "suburb_01",
		"display_name_vi": "Khu Ngoại Ô Nhỏ",
		"description_vi": "Mở sẵn từ đầu: 3 nhà dân ngủ say, 2 Nhà Giàu có Gara xe & Bảo vệ, cuối phố có Đồn Cảnh Sát.",
		"scene_path": "res://maps/suburb_01/suburb_01_map.tscn",
		"is_hideout": false,
		"unlocked_by_default": true,
		"quota_milestone_required": 0,
		"unlock_cost": 0,
		"required_clue_ids": PackedStringArray(),
		"is_special_clue_map": false,
		"difficulty_stars": 1,
	})
	_add_map({
		"id": "mansion_district",
		"display_name_vi": "Khu Biệt Thự Cao Cấp",
		"description_vi": "Yêu cầu vượt Mốc Quota 1 và góp 800$ để mở khóa. Nhiều xe sang, két sắt và Hồ Sơ Mật #2, #3.",
		"scene_path": "res://maps/extra_maps/mansion_district_map.tscn",
		"is_hideout": false,
		"unlocked_by_default": false,
		"quota_milestone_required": 1,
		"unlock_cost": 800,
		"required_clue_ids": PackedStringArray(),
		"is_special_clue_map": false,
		"difficulty_stars": 2,
	})
	_add_map({
		"id": "secret_vault",
		"display_name_vi": "Kho Bạc Ngầm Bí Mật",
		"description_vi": "Map Đặc Biệt: Chỉ mở khóa khi thu thập đủ trọn bộ 3 Hồ Sơ Mật (#1, #2, #3)!",
		"scene_path": "res://maps/extra_maps/secret_vault_map.tscn",
		"is_hideout": false,
		"unlocked_by_default": false,
		"quota_milestone_required": 0,
		"unlock_cost": 0,
		"required_clue_ids": PackedStringArray(["secret_dossier_1", "secret_dossier_2", "secret_dossier_3"]),
		"is_special_clue_map": true,
		"difficulty_stars": 3,
	})


func _add_map(d: Dictionary) -> void:
	var m: MapDef = MapDef.new()
	m.id = String(d.get("id", ""))
	m.display_name_vi = String(d.get("display_name_vi", ""))
	m.description_vi = String(d.get("description_vi", ""))
	m.scene_path = String(d.get("scene_path", ""))
	m.is_hideout = bool(d.get("is_hideout", false))
	m.unlocked_by_default = bool(d.get("unlocked_by_default", false))
	m.quota_milestone_required = int(d.get("quota_milestone_required", 0))
	m.unlock_cost = int(d.get("unlock_cost", 0))
	m.required_clue_ids = d.get("required_clue_ids", PackedStringArray()) as PackedStringArray
	m.is_special_clue_map = bool(d.get("is_special_clue_map", m.required_clue_ids.size() > 0))
	m.difficulty_stars = int(d.get("difficulty_stars", 1))
	maps[m.id] = m


func _register_skills_and_armor() -> void:
	skills_meta = {
		"heavy_lift_lv": {
			"id": "heavy_lift_lv",
			"display_name_vi": "Khuân Nặng",
			"description_vi": "Cấp 1: Bê vật nặng 2 tay, bế xác NPC & đồng đội gục. Cấp 2: Chạy nước rút khi bê nặng.",
			"max_level": 2,
			"costs": [150, 320],
		},
		"stamina_lv": {
			"id": "stamina_lv",
			"display_name_vi": "Chạy Khỏe (Stamina)",
			"description_vi": "+25% Stamina mỗi cấp (tối đa +100% ở Cấp 4).",
			"max_level": 4,
			"costs": [80, 140, 220, 320],
		},
		"move_speed_lv": {
			"id": "move_speed_lv",
			"display_name_vi": "Tốc Độ Di Chuyển",
			"description_vi": "+12.5% tốc độ di chuyển mỗi cấp (tối đa +50% ở Cấp 4).",
			"max_level": 4,
			"costs": [100, 170, 260, 380],
		},
		"lockpick_lv": {
			"id": "lockpick_lv",
			"display_name_vi": "Bẻ Khóa Điêu Luyện",
			"description_vi": "Cấp 1: Bẻ khóa nhanh hơn +50%. Cấp 2: Bẻ khóa êm tuyệt đối (0 tiếng ồn).",
			"max_level": 2,
			"costs": [120, 260],
		},
		"hotbar_slots_lv": {
			"id": "hotbar_slots_lv",
			"display_name_vi": "Mở Rộng Túi Đồ",
			"description_vi": "+1 ô Hotbar mỗi cấp (từ 5 ô gốc lên tối đa 10 ô).",
			"max_level": 5,
			"costs": [90, 150, 220, 300, 400],
		},
		"cut_bonus_lv": {
			"id": "cut_bonus_lv",
			"display_name_vi": "Đàm Phán Hoa Hồng",
			"description_vi": "Tăng % hoa hồng Ví riêng từ 20% gốc thêm +5%/cấp (trần tối đa 40% ở Cấp 4).",
			"max_level": 4,
			"costs": [120, 200, 300, 450],
		},
		"car_theft_lv": {
			"id": "car_theft_lv",
			"display_name_vi": "Trộm Xe Hơi",
			"description_vi": "Cho phép nối điện nổ máy xe hơi nhà giàu đem bán tại Điểm Thu Mua Xe.",
			"max_level": 1,
			"costs": [240],
		},
		"hacker_lv": {
			"id": "hacker_lv",
			"display_name_vi": "Chuyên Gia Hacker",
			"description_vi": "Cấp 1: Mở mua Máy Tính Hacker (tắt Camera, rút Thẻ NH, Ping 5s). Cấp 2: Hack Crypto & Báo động giả.",
			"max_level": 2,
			"costs": [200, 380],
		},
	}
	armor_tiers_meta = {
		0: {"tier": 0, "display_name_vi": "Không Mặc Giáp", "damage_reduction": 0.0, "shop_price": 0},
		1: {"tier": 1, "display_name_vi": "Áo Giáp Nhẹ Cấp 1 (-15% ST)", "damage_reduction": 0.15, "shop_price": 140},
		2: {"tier": 2, "display_name_vi": "Áo Giáp Kevlar Cấp 2 (-30% ST)", "damage_reduction": 0.30, "shop_price": 300},
		3: {"tier": 3, "display_name_vi": "Áo Giáp Hạng Nặng Cấp 3 (-45% ST)", "damage_reduction": 0.45, "shop_price": 520},
	}


func _resolve_item_alias(item_id: String) -> String:
	if item_id == "signal_hijacker":
		return "signal_cloner"
	return item_id


func get_item(item_id: String) -> ItemDef:
	_ensure_initialized()
	var resolved_id: String = _resolve_item_alias(item_id)
	if items.has(resolved_id):
		return items[resolved_id] as ItemDef
	return null


func get_weapon(weapon_id: String) -> WeaponDef:
	_ensure_initialized()
	if weapons.has(weapon_id):
		return weapons[weapon_id] as WeaponDef
	return null


func get_map(map_id: String) -> MapDef:
	_ensure_initialized()
	if maps.has(map_id):
		return maps[map_id] as MapDef
	return null


func has_item(item_id: String) -> bool:
	_ensure_initialized()
	return items.has(_resolve_item_alias(item_id))


func has_weapon(weapon_id: String) -> bool:
	_ensure_initialized()
	return weapons.has(weapon_id)


func has_map(map_id: String) -> bool:
	_ensure_initialized()
	return maps.has(map_id)


func is_weapon(id: String) -> bool:
	_ensure_initialized()
	return weapons.has(id)


func is_stolen_loot(item_id: String) -> bool:
	var def: ItemDef = get_item(item_id)
	if def == null:
		return false
	return def.is_stolen_loot


func is_heavy_item(item_id: String) -> bool:
	var def: ItemDef = get_item(item_id)
	if def == null:
		return false
	return def.is_heavy()


func is_light_carryable_loot(item_id: String) -> bool:
	var def: ItemDef = get_item(item_id)
	if def == null:
		return false
	return def.is_light_carryable_loot()


const DECODED_VALUE_MULTIPLIER: float = 1.35
const DECODABLE_ELECTRONICS_IDS: Array[String] = [
	"debit_card",
	"bank_card",
	"gold_card",
	"black_card",
	"crypto_wallet",
	"luxury_laptop",
	"classified_dossier",
	"car_ecu_module",
]
const CAR_PART_ITEM_IDS: Array[String] = [
	"car_v8_engine",
	"car_turbo_kit",
	"car_ecu_module",
	"car_alloy_wheels",
]


func is_car_part_item(item_id: String) -> bool:
	return _resolve_item_alias(item_id) in CAR_PART_ITEM_IDS


func is_bank_card_item(item_id: String) -> bool:
	if item_id in ["debit_card", "bank_card", "gold_card", "black_card"]:
		return true
	var def: ItemDef = get_item(item_id)
	if def == null:
		return false
	return def.is_bank_card()


func is_decodable_electronics_item(item_id: String) -> bool:
	if item_id in DECODABLE_ELECTRONICS_IDS:
		return true
	var def: ItemDef = get_item(item_id)
	if def != null and def.is_bank_card():
		return true
	return false


func compute_effective_loot_value(
	item_id: String,
	condition_pct: float = 100.0,
	is_decoded_boosted: bool = false
) -> int:
	var def: ItemDef = get_item(item_id)
	if def == null or not def.is_stolen_loot:
		return 0
	var cond_mult: float = clampf(condition_pct / 100.0, 0.25, 1.0)
	var boost_mult: float = DECODED_VALUE_MULTIPLIER if is_decoded_boosted else 1.0
	return maxi(roundi(float(maxi(def.base_value, 0)) * cond_mult * boost_mult), 0)


func is_fragile_item(item_id: String) -> bool:
	var def: ItemDef = get_item(item_id)
	if def == null:
		return false
	return def.is_fragile


func roll_card_hidden_balance(item_id: String, rng_seed: int = -1) -> int:
	var def: ItemDef = get_item(item_id)
	if def == null or def.card_max_balance <= 0:
		return 0
	var low: int = maxi(def.card_min_balance, 1)
	var high: int = maxi(def.card_max_balance, low)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if rng_seed >= 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	return rng.randi_range(low, high)


func get_shop_items() -> Array[ItemDef]:
	_ensure_initialized()
	var result: Array[ItemDef] = []
	for k: Variant in items.keys():
		var def: ItemDef = items[String(k)] as ItemDef
		if def != null and def.can_buy_in_shop:
			result.append(def)
	return result


func get_all_weapons() -> Array[WeaponDef]:
	_ensure_initialized()
	var result: Array[WeaponDef] = []
	for k: Variant in weapons.keys():
		var def: WeaponDef = weapons[String(k)] as WeaponDef
		if def != null:
			result.append(def)
	return result


func get_all_maps() -> Array[MapDef]:
	_ensure_initialized()
	var result: Array[MapDef] = []
	for k: Variant in maps.keys():
		var def: MapDef = maps[String(k)] as MapDef
		if def != null:
			result.append(def)
	return result


func get_heist_maps() -> Array[MapDef]:
	_ensure_initialized()
	var result: Array[MapDef] = []
	for k: Variant in maps.keys():
		var def: MapDef = maps[String(k)] as MapDef
		if def != null and not def.is_hideout:
			result.append(def)
	return result


func get_skill_ids() -> Array[String]:
	_ensure_initialized()
	var result: Array[String] = []
	for k: Variant in skills_meta.keys():
		result.append(String(k))
	return result


func get_skill_meta(skill_id: String) -> Dictionary:
	_ensure_initialized()
	if skills_meta.has(skill_id):
		return skills_meta[skill_id] as Dictionary
	return {}


func get_skill_max_level(skill_id: String) -> int:
	var meta: Dictionary = get_skill_meta(skill_id)
	return int(meta.get("max_level", 0))


func get_skill_upgrade_cost(skill_id: String, current_lv: int = 0) -> int:
	var meta: Dictionary = get_skill_meta(skill_id)
	if meta.is_empty():
		return -1
	var costs: Array = meta.get("costs", []) as Array
	if current_lv < 0 or current_lv >= costs.size():
		return -1
	return int(costs[current_lv])


func get_armor_meta(tier: int) -> Dictionary:
	_ensure_initialized()
	var clamped: int = clampi(tier, 0, 3)
	return armor_tiers_meta[clamped] as Dictionary


func get_armor_price(tier: int) -> int:
	var meta: Dictionary = get_armor_meta(tier)
	return int(meta.get("shop_price", 0))


func get_armor_damage_reduction(tier: int) -> float:
	var meta: Dictionary = get_armor_meta(tier)
	return float(meta.get("damage_reduction", 0.0))


func get_material_physics_class(item_id: String) -> String:
	_ensure_initialized()
	var def: ItemDef = get_item(item_id)
	if def != null and not def.material_physics_class.is_empty():
		return def.material_physics_class
	return _infer_material_physics_class(item_id, "", false, false)


func get_item_physics_profile(item_id: String) -> Dictionary:
	_ensure_initialized()
	var def: ItemDef = get_item(item_id)
	var mat_class: String = get_material_physics_class(item_id)
	var is_heavy_flag: bool = def.is_heavy() if def != null else false
	var item_mass: float = def.mass_kg if def != null else 1.5
	var friction_val: float = 0.72
	var bounce_val: float = 0.14
	var linear_damp_val: float = 0.12
	var angular_damp_val: float = 0.45
	var throw_spin_rad: float = 3.2
	var impact_sfx_id: String = "clutter_rattle"

	if mat_class == "metal":
		if is_heavy_flag:
			friction_val = 0.86
			bounce_val = 0.08
			linear_damp_val = 0.22
			angular_damp_val = 0.88
			throw_spin_rad = 1.15
			impact_sfx_id = "metallic_safe_thud"
		else:
			friction_val = 0.68
			bounce_val = 0.18
			linear_damp_val = 0.12
			angular_damp_val = 0.48
			throw_spin_rad = 4.2
			impact_sfx_id = "clutter_rattle"
	elif mat_class == "glass_electronics":
		friction_val = 0.52
		bounce_val = 0.18
		linear_damp_val = 0.10
		angular_damp_val = 0.38
		throw_spin_rad = 2.4 if not is_heavy_flag else 1.25
		impact_sfx_id = "electronics_dent" if (def != null and def.is_fragile) else "clutter_rattle"
	elif mat_class == "jewelry":
		friction_val = 0.44
		bounce_val = 0.32
		linear_damp_val = 0.08
		angular_damp_val = 0.30
		throw_spin_rad = 5.4
		impact_sfx_id = "jewelry_clink"
	elif mat_class == "fabric":
		friction_val = 0.90
		bounce_val = 0.14
		linear_damp_val = 0.18
		angular_damp_val = 0.82
		throw_spin_rad = 2.2
		impact_sfx_id = "fabric_duffle_thud"
	elif mat_class == "wood":
		friction_val = 0.74
		bounce_val = 0.20
		linear_damp_val = 0.12
		angular_damp_val = 0.50
		throw_spin_rad = 4.6
		impact_sfx_id = "wood_splinter_crack"

	return {
		"item_id": item_id,
		"material_physics_class": mat_class,
		"is_heavy": is_heavy_flag,
		"mass": clampf(item_mass, 0.15, 80.0),
		"friction": friction_val,
		"bounce": bounce_val,
		"linear_damp": linear_damp_val,
		"angular_damp": angular_damp_val,
		"throw_spin": throw_spin_rad,
		"impact_sfx": impact_sfx_id,
	}


const CLUTTER_PHYSICS_PROFILES: Dictionary = {
	"traffic_cone": {
		"prop_kind": "traffic_cone",
		"display_name_vi": "Cọc Tiêu Giao Thông",
		"material_physics_class": "rubber_plastic",
		"model_path": "res://assets/models/props/traffic_cone.glb",
		"mass": 2.4,
		"friction": 0.82,
		"bounce": 0.24,
		"linear_damp": 0.16,
		"angular_damp": 0.62,
		"noise_radius": 7.0,
		"shatters_on_hard_hit": false,
		"shatter_speed_threshold": 99.0,
		"impact_sfx": "rubber_cone_thud",
	},
	"cardboard_box": {
		"prop_kind": "cardboard_box",
		"display_name_vi": "Thùng Carton Kho",
		"material_physics_class": "fabric",
		"model_path": "res://assets/models/props/cardboard_box.glb",
		"mass": 1.6,
		"friction": 0.78,
		"bounce": 0.12,
		"linear_damp": 0.22,
		"angular_damp": 0.74,
		"noise_radius": 6.5,
		"shatters_on_hard_hit": false,
		"shatter_speed_threshold": 99.0,
		"impact_sfx": "cardboard_thud",
	},
	"glass_bottle": {
		"prop_kind": "glass_bottle",
		"display_name_vi": "Chai Thủy Tinh Dễ Vỡ",
		"material_physics_class": "glass",
		"model_path": "res://assets/models/props/glass_bottle.glb",
		"mass": 0.75,
		"friction": 0.44,
		"bounce": 0.30,
		"linear_damp": 0.08,
		"angular_damp": 0.28,
		"noise_radius": 11.0,
		"shatters_on_hard_hit": true,
		"shatter_speed_threshold": 5.0,
		"impact_sfx": "glass_shard_tinkle",
	},
	"ceramic_mug": {
		"prop_kind": "ceramic_mug",
		"display_name_vi": "Cốc Sứ Bàn Làm Việc",
		"material_physics_class": "ceramic",
		"model_path": "res://assets/models/props/ceramic_mug.glb",
		"mass": 0.45,
		"friction": 0.50,
		"bounce": 0.26,
		"linear_damp": 0.10,
		"angular_damp": 0.34,
		"noise_radius": 8.0,
		"shatters_on_hard_hit": false,
		"shatter_speed_threshold": 99.0,
		"impact_sfx": "ceramic_clink",
	},
	"trash_bin": {
		"prop_kind": "trash_bin",
		"display_name_vi": "Thùng Rác Tôn Mạ Kẽm",
		"material_physics_class": "metal",
		"model_path": "res://assets/models/props/trash_bin.glb",
		"mass": 6.5,
		"friction": 0.70,
		"bounce": 0.18,
		"linear_damp": 0.14,
		"angular_damp": 0.52,
		"noise_radius": 10.5,
		"shatters_on_hard_hit": false,
		"shatter_speed_threshold": 99.0,
		"impact_sfx": "clutter_rattle",
	},
}


func get_clutter_prop_kinds() -> Array[String]:
	var out: Array[String] = []
	for k: Variant in CLUTTER_PHYSICS_PROFILES.keys():
		out.append(String(k))
	return out


func get_clutter_physics_profile(prop_kind: String) -> Dictionary:
	var clean_kind: String = prop_kind.strip_edges().to_lower()
	if CLUTTER_PHYSICS_PROFILES.has(clean_kind):
		return (CLUTTER_PHYSICS_PROFILES[clean_kind] as Dictionary).duplicate(true)
	return {
		"prop_kind": clean_kind if not clean_kind.is_empty() else "cardboard_box",
		"display_name_vi": "Đồ Vật Cản",
		"material_physics_class": "metal",
		"model_path": "res://assets/models/props/cardboard_box.glb",
		"mass": 2.0,
		"friction": 0.72,
		"bounce": 0.18,
		"linear_damp": 0.14,
		"angular_damp": 0.55,
		"noise_radius": 7.5,
		"shatters_on_hard_hit": false,
		"shatter_speed_threshold": 99.0,
		"impact_sfx": "clutter_rattle",
	}


const VAN_UPGRADES_META: Dictionary = {
	"armored_cargo_shelves": {
		"id": "armored_cargo_shelves",
		"display_name_vi": "Giá Đỡ Đệm Chống Sốc & Gia Cố Khoang Hàng",
		"max_level": 2,
		"costs": [160, 280],
		"description_vi": "Cấp 1: Phục hồi +15% độ mới cho đồ dễ vỡ chất lên Xe Tải + thưởng +8% hàng rút an toàn | Cấp 2: Phục hồi +30% độ mới, thưởng +15% & Hộc Khóa Bọc Thép giữ lại 1 món giá trị nhất khi cả đội bị bắt!",
	},
	"field_scanner_radar": {
		"id": "field_scanner_radar",
		"display_name_vi": "Radar Quét Tần Số Cảnh Sát & Nội Gián Dã Chiến",
		"max_level": 2,
		"costs": [175, 310],
		"description_vi": "Cấp 1: Anten mái xe rút ngắn thời gian cắt đuôi Sao Truy Nã nhanh hơn +20% & hiện Telemetry Truy Nã trong xe | Cấp 2: Cắt đuôi nhanh hơn +35% & tự động kích hoạt Mật Báo Nội Gián miễn phí mỗi đêm!",
	},
	"quick_extract_booster": {
		"id": "quick_extract_booster",
		"display_name_vi": "Động Cơ Tăng Áp & Tời Bốc Hàng Nhanh",
		"max_level": 2,
		"costs": [150, 270],
		"description_vi": "Cấp 1: Mở rộng bán kính hút đồ cốp xe hơi sang Xe Tải (6.5m -> 10.5m) + thưởng +$45 Rút Lui Nhanh | Cấp 2: Bán kính tời hút cốp xe 14.5m, bật Đèn Pha Hậu Sân Bốc Hàng & thưởng +$95 Rút Lui Nhanh!",
	},
}


func get_van_upgrade_ids() -> Array[String]:
	return [
		"armored_cargo_shelves",
		"field_scanner_radar",
		"quick_extract_booster",
	]


func get_van_upgrade_defs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for uid: String in get_van_upgrade_ids():
		if VAN_UPGRADES_META.has(uid):
			out.append((VAN_UPGRADES_META[uid] as Dictionary).duplicate(true))
	return out


func get_van_upgrade_meta(upgrade_id: String) -> Dictionary:
	var key: String = upgrade_id.strip_edges().to_lower()
	if VAN_UPGRADES_META.has(key):
		return (VAN_UPGRADES_META[key] as Dictionary).duplicate(true)
	return {}


func get_van_upgrade_cost(upgrade_id: String, current_lv: int = 0) -> int:
	var meta: Dictionary = get_van_upgrade_meta(upgrade_id)
	if meta.is_empty():
		return -1
	var costs: Array = meta.get("costs", []) as Array
	if current_lv < 0 or current_lv >= costs.size():
		return -1
	return int(costs[current_lv])
