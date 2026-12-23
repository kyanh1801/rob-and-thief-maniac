class_name ModelLoaderHelper
extends RefCounted

## Utility helper for loading .glb models with procedural MeshInstance3D fallbacks,
## SfxManager playback, persisted magazine_ammo, and safe multiplayer authority bridging.


const DEFAULT_ITEM_CATALOG: Dictionary = {
	# Weapons (Shop gear -> is_stolen_loot = false)
	"fists": {
		"display_name_vi": "Tay không",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": [],
		"color": Color(0.85, 0.72, 0.60),
		"size": Vector3(0.20, 0.20, 0.20),
	},
	"bat": {
		"display_name_vi": "Gậy bóng chày",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/bat.glb"],
		"color": Color(0.65, 0.45, 0.24),
		"size": Vector3(0.12, 0.12, 0.85),
	},
	"pan": {
		"display_name_vi": "Chảo gang",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/pan.glb"],
		"color": Color(0.20, 0.22, 0.25),
		"size": Vector3(0.32, 0.08, 0.52),
	},
	"crowbar": {
		"display_name_vi": "Xà beng",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/crowbar.glb"],
		"color": Color(0.78, 0.18, 0.16),
		"size": Vector3(0.12, 0.14, 0.78),
	},
	"hammer": {
		"display_name_vi": "Búa",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/hammer.glb"],
		"color": Color(0.45, 0.48, 0.52),
		"size": Vector3(0.22, 0.16, 0.50),
	},
	"knife": {
		"display_name_vi": "Dao găm",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/knife.glb"],
		"color": Color(0.75, 0.78, 0.82),
		"size": Vector3(0.08, 0.08, 0.36),
	},
	"axe": {
		"display_name_vi": "Rìu",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/axe.glb"],
		"color": Color(0.70, 0.16, 0.14),
		"size": Vector3(0.26, 0.14, 0.72),
	},
	"katana": {
		"display_name_vi": "Thanh Katana",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/katana.glb"],
		"color": Color(0.86, 0.88, 0.94),
		"size": Vector3(0.10, 0.10, 1.05),
	},
	"silenced_pistol": {
		"display_name_vi": "Súng lục giảm thanh",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/silenced_pistol.glb"],
		"color": Color(0.22, 0.24, 0.27),
		"size": Vector3(0.10, 0.18, 0.38),
	},
	"ak47": {
		"display_name_vi": "Súng trường AK-47",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/ak47.glb"],
		"color": Color(0.36, 0.26, 0.18),
		"size": Vector3(0.12, 0.24, 0.88),
	},
	"barrett_50cal": {
		"display_name_vi": "Súng bắn tỉa Barrett .50 Cal",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": true,
		"glb_paths": ["res://assets/models/weapons/barrett_50cal.glb"],
		"color": Color(0.24, 0.26, 0.28),
		"size": Vector3(0.16, 0.26, 1.28),
	},
	# Tools, Consumables & Gadgets (Shop gear -> is_stolen_loot = false)
	"medkit": {
		"display_name_vi": "Hộp cứu thương (Medkit)",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/medkit.glb", "res://assets/models/tools_gadgets/medkit.glb"],
		"color": Color(0.92, 0.20, 0.20),
		"size": Vector3(0.30, 0.20, 0.24),
	},
	"lockpick": {
		"display_name_vi": "Kẹp cạy khóa",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "lockpick",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/lockpick.glb", "res://assets/models/tools_gadgets/lockpick.glb"],
		"color": Color(0.72, 0.75, 0.80),
		"size": Vector3(0.12, 0.06, 0.22),
	},
	"ziptie": {
		"display_name_vi": "Dây rút trói người",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "ziptie",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/ziptie.glb", "res://assets/models/tools_gadgets/ziptie.glb"],
		"color": Color(0.92, 0.92, 0.90),
		"size": Vector3(0.16, 0.06, 0.22),
	},
	"glass_cutter": {
		"display_name_vi": "Dao cắt kính",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "glass_cutter",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/glass_cutter.glb", "res://assets/models/tools_gadgets/glass_cutter.glb"],
		"color": Color(0.20, 0.78, 0.88),
		"size": Vector3(0.12, 0.10, 0.26),
	},
	"walkie_talkie": {
		"display_name_vi": "Bộ đàm từ xa",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/walkie_talkie.glb", "res://assets/models/tools_gadgets/walkie_talkie.glb"],
		"color": Color(0.18, 0.22, 0.20),
		"size": Vector3(0.12, 0.26, 0.08),
	},
	"hacker_deck": {
		"display_name_vi": "Máy tính công nghệ cao",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/hacker_deck.glb", "res://assets/models/tools_gadgets/hacker_deck.glb"],
		"color": Color(0.14, 0.82, 0.45),
		"size": Vector3(0.32, 0.08, 0.24),
	},
	"ac_sleep_gas": {
		"display_name_vi": "Bình Khí Mê Điều Hòa",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/ac_sleep_gas.glb"],
		"color": Color(0.20, 0.86, 0.92),
		"size": Vector3(0.18, 0.32, 0.18),
	},
	"stethoscope": {
		"display_name_vi": "Ống Nghe Phá Két (dB)",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "stethoscope",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/stethoscope.glb"],
		"color": Color(0.82, 0.86, 0.90),
		"size": Vector3(0.20, 0.08, 0.24),
	},
	"blowtorch": {
		"display_name_vi": "Đèn Khò Cắt Két (Ồn)",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/blowtorch.glb"],
		"color": Color(0.22, 0.56, 0.92),
		"size": Vector3(0.16, 0.28, 0.22),
	},
	"spike_strip": {
		"display_name_vi": "Bàn Đinh Chặn Xe (Spike Strip)",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/spike_strip.glb"],
		"color": Color(0.90, 0.72, 0.14),
		"size": Vector3(1.60, 0.08, 0.34),
	},
	"recon_drone": {
		"display_name_vi": "Drone Trinh Sát Neon Bot",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/recon_drone.glb"],
		"color": Color(0.18, 0.86, 0.96),
		"size": Vector3(0.34, 0.11, 0.34),
	},
	"signal_cloner": {
		"display_name_vi": "Máy Sao Chép Sóng Khóa Xe",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/signal_cloner.glb"],
		"color": Color(0.22, 0.78, 0.92),
		"size": Vector3(0.14, 0.07, 0.28),
	},
	"micro_camera": {
		"display_name_vi": "Camera Siêu Nhỏ Gắn Hòm Thư",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/micro_camera.glb"],
		"color": Color(0.16, 0.20, 0.24),
		"size": Vector3(0.09, 0.07, 0.10),
	},
	"ammo_pistol": {
		"display_name_vi": "Băng đạn súng lục",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": [],
		"color": Color(0.75, 0.65, 0.25),
		"size": Vector3(0.14, 0.10, 0.18),
	},
	"ammo_rifle": {
		"display_name_vi": "Băng đạn súng trường",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": [],
		"color": Color(0.68, 0.52, 0.20),
		"size": Vector3(0.18, 0.14, 0.22),
	},
	"ammo_50bmg": {
		"display_name_vi": "Đạn xuyên phá .50 BMG",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": [],
		"color": Color(0.88, 0.68, 0.18),
		"size": Vector3(0.22, 0.14, 0.26),
	},
	# Stolen Light Loot (is_stolen_loot = true)
	"gold_ring": {
		"display_name_vi": "Nhẫn vàng",
		"base_value": 60,
		"is_stolen_loot": true,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/gold_ring.glb"],
		"color": Color(1.0, 0.80, 0.18),
		"size": Vector3(0.16, 0.12, 0.16),
	},
	"gold_watch": {
		"display_name_vi": "Đồng hồ vàng",
		"base_value": 95,
		"is_stolen_loot": true,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/gold_watch.glb"],
		"color": Color(1.0, 0.78, 0.20),
		"size": Vector3(0.20, 0.10, 0.20),
	},
	"debit_card": {
		"display_name_vi": "Thẻ Ghi Nợ Nội Địa",
		"base_value": 85,
		"card_min_balance": 110,
		"card_max_balance": 260,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/bank_card.glb"],
		"color": Color(0.26, 0.72, 0.54),
		"size": Vector3(0.18, 0.04, 0.12),
	},
	"bank_card": {
		"display_name_vi": "Thẻ ngân hàng",
		"base_value": 130,
		"card_min_balance": 180,
		"card_max_balance": 420,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/bank_card.glb"],
		"color": Color(0.20, 0.56, 0.95),
		"size": Vector3(0.18, 0.04, 0.12),
	},
	"gold_card": {
		"display_name_vi": "Thẻ Tín Dụng Hạng Vàng",
		"base_value": 210,
		"card_min_balance": 320,
		"card_max_balance": 720,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/bank_card.glb"],
		"color": Color(0.96, 0.78, 0.20),
		"size": Vector3(0.18, 0.04, 0.12),
	},
	"black_card": {
		"display_name_vi": "Thẻ Đen Quyền Lực",
		"base_value": 380,
		"card_min_balance": 600,
		"card_max_balance": 1350,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/bank_card.glb"],
		"color": Color(0.14, 0.15, 0.18),
		"size": Vector3(0.18, 0.04, 0.12),
	},
	"crypto_wallet": {
		"display_name_vi": "Ví lạnh Crypto",
		"base_value": 320,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": true,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/crypto_wallet.glb"],
		"color": Color(0.18, 0.92, 0.65),
		"size": Vector3(0.20, 0.06, 0.14),
	},
	"cash_bundle": {
		"display_name_vi": "Cọc Tiền Đô La",
		"base_value": 115,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/cash_bundle.glb"],
		"color": Color(0.26, 0.72, 0.34),
		"size": Vector3(0.20, 0.09, 0.12),
	},
	"arcade_voucher": {
		"display_name_vi": "Vé Thùng Máy Arcade",
		"base_value": 50,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/bank_card.glb"],
		"color": Color(0.98, 0.76, 0.22),
		"size": Vector3(0.18, 0.04, 0.12),
	},
	"decoy_lure": {
		"display_name_vi": "Đồng Hồ Dụ Cảnh Sát",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/decoy_alarm_clock.glb"],
		"color": Color(0.92, 0.72, 0.22),
		"size": Vector3(0.22, 0.22, 0.14),
	},
	"sleep_meat": {
		"display_name_vi": "Bả Thịt Gây Mê Chó",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/sleep_meat.glb"],
		"color": Color(0.76, 0.24, 0.22),
		"size": Vector3(0.22, 0.08, 0.16),
	},
	"tactical_duffle": {
		"display_name_vi": "Túi Duffle Chiến Thuật (4 Ngăn)",
		"base_value": 0,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/tools/tactical_duffle.glb"],
		"color": Color(0.18, 0.24, 0.20),
		"size": Vector3(0.42, 0.24, 0.24),
	},
	"luxury_laptop": {
		"display_name_vi": "Laptop Doanh Nhân Mã Hóa",
		"base_value": 240,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": true,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/luxury_laptop.glb", "res://assets/models/tools/hacker_deck.glb"],
		"color": Color(0.72, 0.75, 0.80),
		"size": Vector3(0.32, 0.08, 0.24),
	},
	"secret_dossier_1": {
		"display_name_vi": "Hồ sơ mật #1",
		"base_value": 200,
		"is_stolen_loot": true,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "secret_dossier_1",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/secret_dossier.glb"],
		"color": Color(0.90, 0.28, 0.22),
		"size": Vector3(0.28, 0.06, 0.36),
	},
	"secret_dossier_2": {
		"display_name_vi": "Hồ sơ mật #2",
		"base_value": 200,
		"is_stolen_loot": true,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "secret_dossier_2",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/secret_dossier.glb"],
		"color": Color(0.90, 0.28, 0.22),
		"size": Vector3(0.28, 0.06, 0.36),
	},
	"secret_dossier_3": {
		"display_name_vi": "Hồ sơ mật #3",
		"base_value": 200,
		"is_stolen_loot": true,
		"is_heavy": false,
		"utility_type": "",
		"special_clue_id": "secret_dossier_3",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/secret_dossier.glb"],
		"color": Color(0.90, 0.28, 0.22),
		"size": Vector3(0.28, 0.06, 0.36),
	},
	# Stolen Heavy Two-Handed Loot (is_stolen_loot = true, is_heavy = true)
	"flat_tv": {
		"display_name_vi": "TV Màn hình phẳng",
		"base_value": 220,
		"is_stolen_loot": true,
		"is_heavy": true,
		"is_fragile": true,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/flat_tv.glb"],
		"color": Color(0.14, 0.16, 0.20),
		"size": Vector3(0.88, 0.50, 0.14),
	},
	"microwave": {
		"display_name_vi": "Lò vi sóng",
		"base_value": 160,
		"is_stolen_loot": true,
		"is_heavy": true,
		"is_fragile": true,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/microwave.glb"],
		"color": Color(0.82, 0.84, 0.88),
		"size": Vector3(0.58, 0.34, 0.42),
	},
	"heavy_safe": {
		"display_name_vi": "Két sắt hạng nặng",
		"base_value": 480,
		"is_stolen_loot": true,
		"is_heavy": true,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/heavy_safe.glb"],
		"color": Color(0.28, 0.31, 0.35),
		"size": Vector3(0.58, 0.52, 0.54),
	},
	"gold_statue": {
		"display_name_vi": "Tượng vàng nguyên khối",
		"base_value": 600,
		"is_stolen_loot": true,
		"is_heavy": true,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/gold_statue.glb"],
		"color": Color(1.0, 0.80, 0.16),
		"size": Vector3(0.46, 0.64, 0.46),
	},
	"bullion_crate": {
		"display_name_vi": "Thùng Vàng Thỏi Niêm Phong",
		"base_value": 540,
		"is_stolen_loot": true,
		"is_heavy": true,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/bullion_crate.glb"],
		"color": Color(0.98, 0.80, 0.18),
		"size": Vector3(0.62, 0.36, 0.44),
	},
	# Season 6 Thief Simulator 2 x Crime Simulator Stolen Car Parts, ATM Cassette & Keys
	"car_v8_engine": {
		"display_name_vi": "Khối Động Cơ V8 Siêu Xe",
		"base_value": 380,
		"is_stolen_loot": true,
		"is_heavy": true,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/car_v8_engine.glb"],
		"color": Color(0.76, 0.14, 0.16),
		"size": Vector3(0.56, 0.48, 0.58),
	},
	"car_turbo_kit": {
		"display_name_vi": "Bộ Tăng Áp Kép Twin-Turbo",
		"base_value": 240,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/car_turbo_kit.glb"],
		"color": Color(0.82, 0.86, 0.92),
		"size": Vector3(0.30, 0.22, 0.26),
	},
	"car_ecu_module": {
		"display_name_vi": "Bộ Vi Xử Lý ECU Độ",
		"base_value": 210,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": true,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/car_ecu_module.glb"],
		"color": Color(0.22, 0.72, 0.88),
		"size": Vector3(0.24, 0.07, 0.20),
	},
	"car_alloy_wheels": {
		"display_name_vi": "Bộ Mâm Đúc Hợp Kim GT",
		"base_value": 180,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/car_turbo_kit.glb"],
		"color": Color(0.95, 0.78, 0.22),
		"size": Vector3(0.36, 0.24, 0.36),
	},
	"atm_cash_cassette": {
		"display_name_vi": "Hộp Két Tiền Máy ATM",
		"base_value": 280,
		"is_stolen_loot": true,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/cash_bundle.glb"],
		"color": Color(0.22, 0.74, 0.42),
		"size": Vector3(0.30, 0.14, 0.22),
	},
	"spare_key": {
		"display_name_vi": "Chìa Khóa Dự Phòng Biệt Thự",
		"base_value": 45,
		"is_stolen_loot": false,
		"is_heavy": false,
		"is_fragile": false,
		"utility_type": "",
		"special_clue_id": "",
		"is_weapon": false,
		"glb_paths": ["res://assets/models/loot/spare_key.glb"],
		"color": Color(0.96, 0.78, 0.24),
		"size": Vector3(0.14, 0.03, 0.19),
	},
}

const SEASON6_WAVE_T1_GLB_PATHS: Array[String] = [
	"res://assets/models/tools/recon_drone.glb",
	"res://assets/models/tools/signal_cloner.glb",
	"res://assets/models/tools/micro_camera.glb",
	"res://assets/models/loot/car_v8_engine.glb",
	"res://assets/models/loot/car_turbo_kit.glb",
	"res://assets/models/loot/car_ecu_module.glb",
	"res://assets/models/loot/spare_key.glb",
	"res://assets/models/props/street_atm.glb",
	"res://assets/models/props/hydraulic_car_lift.glb",
	"res://assets/models/props/hideout_stash_locker.glb",
]

const SEASON6_WAVE_T1_SFX_IDS: Array[String] = [
	"drone_hum",
	"drone_chirp",
	"pickpocket_zip",
	"signal_clone",
	"impact_wrench",
	"wire_snip",
]


const COMBAT_WAVE_K1_SFX_IDS: Array[String] = [
	"melee_whoosh",
	"shove_thud",
	"heavy_thwack",
	"backstab_crit",
	"phone_fumble",
]

const COMBAT_SFX_ALIASES: Dictionary = {
	"shove_tackle": "shove_thud",
	"heavy_impact": "heavy_thwack",
	"melee_slash_whoosh": "melee_whoosh",
	"ambush_backstab": "backstab_crit",
	"call_interrupted": "phone_fumble",
	"drone_rotor_hum": "drone_hum",
	"drone_sonic_chirp": "drone_chirp",
	"signal_hijack": "signal_clone",
	"chop_lift_wrench": "impact_wrench",
	"alarm_wire_cut": "wire_snip",
}

static var _cached_method_arity: Dictionary = {}
static var _cached_method_args_meta: Dictionary = {}
static var _pooled_combat_vfx_resources: Dictionary = {}
static var _combat_vfx_exit_hook_tree_id: int = 0
static var _combat_vfx_cleanup_callbacks: Array[Callable] = []


static func clear_method_caches() -> void:
	_cached_method_arity.clear()
	_cached_method_args_meta.clear()


## Releases all static pooled 3D combat VFX materials, meshes, transient nodes & custom cleanup hooks before SceneTree/D3D12 teardown (`0` leaked RIDs).
static func clear_pooled_combat_vfx_resources(tree: SceneTree = null) -> void:
	var st: SceneTree = tree
	if st == null and Engine.get_main_loop() is SceneTree:
		st = Engine.get_main_loop() as SceneTree
	if st != null:
		for n: Node in st.get_nodes_in_group("combat_vfx_transient"):
			if n != null and is_instance_valid(n):
				if n is MeshInstance3D:
					(n as MeshInstance3D).material_override = null
					(n as MeshInstance3D).mesh = null
				n.queue_free()
	_pooled_combat_vfx_resources.clear()
	var cbs: Array[Callable] = _combat_vfx_cleanup_callbacks.duplicate()
	_combat_vfx_cleanup_callbacks.clear()
	_combat_vfx_exit_hook_tree_id = 0
	for cb: Callable in cbs:
		if cb.is_valid():
			cb.call()


static func clear_combat_vfx_pools(tree: SceneTree = null) -> void:
	clear_pooled_combat_vfx_resources(tree)


static func clear_static_caches(tree: SceneTree = null) -> void:
	clear_method_caches()
	clear_pooled_combat_vfx_resources(tree)


static func clear_static_gpu_caches() -> void:
	clear_pooled_combat_vfx_resources()


static func register_combat_vfx_cleanup_callback(cb: Callable, context: Node = null) -> void:
	if cb.is_valid() and not _combat_vfx_cleanup_callbacks.has(cb):
		_combat_vfx_cleanup_callbacks.append(cb)
	ensure_combat_vfx_exit_cleanup(context)


static func register_pooled_combat_vfx_resource(cache_key: String, res: Resource, context: Node = null) -> Resource:
	if not cache_key.is_empty() and res != null:
		_pooled_combat_vfx_resources[cache_key] = res
		ensure_combat_vfx_exit_cleanup(context)
	return res


static func get_pooled_combat_vfx_resource(cache_key: String) -> Resource:
	if _pooled_combat_vfx_resources.has(cache_key):
		return _pooled_combat_vfx_resources[cache_key] as Resource
	return null


static func ensure_combat_vfx_exit_cleanup(context: Node = null) -> void:
	var st: SceneTree = null
	if context != null and is_instance_valid(context) and context.is_inside_tree():
		st = context.get_tree()
	elif Engine.get_main_loop() is SceneTree:
		st = Engine.get_main_loop() as SceneTree
	if st == null or st.root == null:
		return
	var tid: int = st.get_instance_id()
	if _combat_vfx_exit_hook_tree_id == tid:
		return
	var cb: Callable = Callable(ModelLoaderHelper, "clear_static_gpu_caches")
	if not st.root.tree_exiting.is_connected(cb):
		st.root.tree_exiting.connect(cb)
	_combat_vfx_exit_hook_tree_id = tid


## Pooled unshaded additive 3D melee slash-ribbon material (`cull_disabled`, `blend_add`, `depth_draw_never`) automatically freed on exit.
static func get_pooled_combat_slash_material(
	style_key: String = "light",
	tint: Color = Color(0.95, 0.96, 1.0, 0.72),
	context: Node = null
) -> StandardMaterial3D:
	var full_key: String = "slash_mat::" + style_key
	var cached: Resource = get_pooled_combat_vfx_resource(full_key)
	if cached is StandardMaterial3D:
		return cached as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = tint
	register_pooled_combat_vfx_resource(full_key, mat, context)
	return mat


## Pooled unshaded distance-faded 3D KO dizzy-star / stagger spark material (`0` duplicate per-NPC material RIDs, automatically freed on exit).
static func get_pooled_ko_star_material(
	style_key: String = "ko_gold",
	tint: Color = Color(1.0, 0.84, 0.24, 0.94),
	context: Node = null
) -> StandardMaterial3D:
	var full_key: String = "ko_star_mat::" + style_key
	var cached: Resource = get_pooled_combat_vfx_resource(full_key)
	if cached is StandardMaterial3D:
		return cached as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = tint
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_max_distance = 18.0
	mat.distance_fade_min_distance = 24.0
	register_pooled_combat_vfx_resource(full_key, mat, context)
	return mat


## Pooled sculpted 3D crescent melee slash-ribbon `ArrayMesh` with vertex-alpha tip taper (`0` per-swing Mesh RID churn, automatically freed on exit).
static func get_pooled_slash_ribbon_mesh(
	arc_radius: float = 0.62,
	thickness: float = 0.12,
	arc_deg: float = 74.0,
	segments: int = 10,
	context: Node = null
) -> ArrayMesh:
	var segs: int = maxi(4, segments)
	var full_key: String = "slash_ribbon::%.3f_%.3f_%.1f_%d" % [arc_radius, thickness, arc_deg, segs]
	var cached: Resource = get_pooled_combat_vfx_resource(full_key)
	if cached is ArrayMesh:
		return cached as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_rad: float = deg_to_rad(arc_deg) * 0.5
	for i: int in range(segs):
		var t0: float = float(i) / float(segs)
		var t1: float = float(i + 1) / float(segs)
		var a0: float = lerpf(-half_rad, half_rad, t0)
		var a1: float = lerpf(-half_rad, half_rad, t1)
		var w0: float = sin(t0 * PI)
		var w1: float = sin(t1 * PI)
		var r_in0: float = maxf(0.05, arc_radius - thickness * (0.25 + 0.75 * w0))
		var r_in1: float = maxf(0.05, arc_radius - thickness * (0.25 + 0.75 * w1))
		var p_out0 := Vector3(sin(a0) * arc_radius, 0.0, -cos(a0) * arc_radius)
		var p_in0 := Vector3(sin(a0) * r_in0, 0.0, -cos(a0) * r_in0)
		var p_out1 := Vector3(sin(a1) * arc_radius, 0.0, -cos(a1) * arc_radius)
		var p_in1 := Vector3(sin(a1) * r_in1, 0.0, -cos(a1) * r_in1)
		var c_out0 := Color(1.0, 1.0, 1.0, clampf(w0 * 0.95, 0.04, 1.0))
		var c_in0 := Color(1.0, 1.0, 1.0, clampf(w0 * 0.18, 0.0, 0.4))
		var c_out1 := Color(1.0, 1.0, 1.0, clampf(w1 * 0.95, 0.04, 1.0))
		var c_in1 := Color(1.0, 1.0, 1.0, clampf(w1 * 0.18, 0.0, 0.4))
		st.set_normal(Vector3.UP)
		st.set_color(c_in0)
		st.add_vertex(p_in0)
		st.set_color(c_out0)
		st.add_vertex(p_out0)
		st.set_color(c_out1)
		st.add_vertex(p_out1)
		st.set_color(c_in0)
		st.add_vertex(p_in0)
		st.set_color(c_out1)
		st.add_vertex(p_out1)
		st.set_color(c_in1)
		st.add_vertex(p_in1)
	var mesh: ArrayMesh = st.commit()
	register_pooled_combat_vfx_resource(full_key, mesh, context)
	return mesh


## Pooled sculpted 3D 5-point star `ArrayMesh` for orbiting non-lethal KO dizzy stars (`0` per-hit Mesh RID churn, automatically freed on exit).
static func get_pooled_ko_star_mesh(context: Node = null) -> Mesh:
	var full_key: String = "ko_star_mesh::star5_v1"
	var cached: Resource = get_pooled_combat_vfx_resource(full_key)
	if cached is Mesh:
		return cached as Mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer_r: float = 0.064
	var inner_r: float = 0.027
	var half_d: float = 0.014
	var ring: Array[Vector3] = []
	for i: int in range(10):
		var ang: float = (TAU * float(i)) / 10.0 - PI * 0.5
		var rad: float = outer_r if (i % 2 == 0) else inner_r
		ring.append(Vector3(cos(ang) * rad, sin(ang) * rad, 0.0))
	var front_c := Vector3(0.0, 0.0, half_d)
	var back_c := Vector3(0.0, 0.0, -half_d)
	for i: int in range(10):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 10]
		var nf: Vector3 = (a - front_c).cross(b - front_c).normalized()
		st.set_normal(nf if nf.length_squared() > 0.01 else Vector3.BACK)
		st.add_vertex(front_c)
		st.add_vertex(a)
		st.add_vertex(b)
		var nb: Vector3 = (b - back_c).cross(a - back_c).normalized()
		st.set_normal(nb if nb.length_squared() > 0.01 else Vector3.FORWARD)
		st.add_vertex(back_c)
		st.add_vertex(b)
		st.add_vertex(a)
	var mesh: ArrayMesh = st.commit()
	register_pooled_combat_vfx_resource(full_key, mesh, context)
	return mesh


static func has_combat_sfx(context: Node, sfx_id: String) -> bool:
	var resolved_id: String = resolve_combat_sfx_id(sfx_id)
	if resolved_id.is_empty():
		return false
	var wav_path: String = "res://assets/audio/sfx/%s.wav" % resolved_id
	if FileAccess.file_exists(wav_path) or ResourceLoader.exists(wav_path):
		var sfx_node: Node = get_autoload(context, "SfxManager")
		if sfx_node != null and sfx_node.has_method("get_stream"):
			return sfx_node.call("get_stream", resolved_id) != null
		return true
	return false


static func resolve_combat_sfx_id(sfx_id: String) -> String:
	var clean_id: String = sfx_id.strip_edges().trim_suffix(".wav")
	if COMBAT_SFX_ALIASES.has(clean_id):
		return String(COMBAT_SFX_ALIASES[clean_id])
	return clean_id


static func verify_combat_sfx_catalog(context: Node = null) -> Dictionary:
	var sfx_node: Node = get_autoload(context, "SfxManager")
	var missing: Array[String] = []
	var loaded: int = 0
	for sid: String in COMBAT_WAVE_K1_SFX_IDS:
		var wav_path: String = "res://assets/audio/sfx/%s.wav" % sid
		var file_ok: bool = FileAccess.file_exists(wav_path) or ResourceLoader.exists(wav_path)
		var stream_ok: bool = true
		if sfx_node != null and sfx_node.has_method("get_stream"):
			stream_ok = sfx_node.call("get_stream", sid) != null
		if file_ok and stream_ok:
			loaded += 1
		else:
			missing.append(sid)
	return {
		"ok": missing.is_empty(),
		"loaded": loaded,
		"expected": COMBAT_WAVE_K1_SFX_IDS.size(),
		"missing": missing,
	}


static func verify_season6_assets_catalog(context: Node = null) -> Dictionary:
	var sfx_node: Node = get_autoload(context, "SfxManager")
	var missing_glbs: Array[String] = []
	var loaded_glbs: int = 0
	for gp: String in SEASON6_WAVE_T1_GLB_PATHS:
		if FileAccess.file_exists(gp) or ResourceLoader.exists(gp):
			loaded_glbs += 1
		else:
			missing_glbs.append(gp)
	var missing_sfx: Array[String] = []
	var loaded_sfx: int = 0
	for sid: String in SEASON6_WAVE_T1_SFX_IDS:
		var wp: String = "res://assets/audio/sfx/%s.wav" % sid
		var file_ok: bool = FileAccess.file_exists(wp) or ResourceLoader.exists(wp)
		var stream_ok: bool = true
		if sfx_node != null and sfx_node.has_method("get_stream"):
			stream_ok = sfx_node.call("get_stream", sid) != null
		if file_ok and stream_ok:
			loaded_sfx += 1
		else:
			missing_sfx.append(sid)
	return {
		"ok": missing_glbs.is_empty() and missing_sfx.is_empty(),
		"loaded_glbs": loaded_glbs,
		"expected_glbs": SEASON6_WAVE_T1_GLB_PATHS.size(),
		"loaded_sfx": loaded_sfx,
		"expected_sfx": SEASON6_WAVE_T1_SFX_IDS.size(),
		"missing_glbs": missing_glbs,
		"missing_sfx": missing_sfx,
	}


static func _make_method_cache_key(obj: Object, method_name: String) -> String:
	var scr: Variant = obj.get_script()
	if scr is Resource and scr != null:
		var rpath: String = (scr as Resource).resource_path
		if not rpath.is_empty():
			return "%s::%s" % [rpath, method_name]
		return "scr_%d::%s" % [(scr as Object).get_instance_id(), method_name]
	return "%s::%s" % [obj.get_class(), method_name]


static func get_cached_method_arg_count(obj: Object, method_name: String) -> int:
	if obj == null or not is_instance_valid(obj):
		return -1
	var key: String = _make_method_cache_key(obj, method_name)
	if _cached_method_arity.has(key):
		return int(_cached_method_arity[key])
	var argc: int = -1
	for md: Dictionary in obj.get_method_list():
		if str(md.get("name", "")) == method_name:
			argc = (md.get("args", []) as Array).size()
			break
	_cached_method_arity[key] = argc
	return argc


static func get_cached_method_args_meta(obj: Object, method_name: String) -> Array:
	if obj == null or not is_instance_valid(obj):
		return []
	var key: String = _make_method_cache_key(obj, method_name)
	if _cached_method_args_meta.has(key):
		return _cached_method_args_meta[key] as Array
	for md: Dictionary in obj.get_method_list():
		if str(md.get("name", "")) == method_name:
			var args_arr: Array = (md.get("args", []) as Array).duplicate(true)
			_cached_method_args_meta[key] = args_arr
			_cached_method_arity[key] = args_arr.size()
			return args_arr
	_cached_method_args_meta[key] = []
	return []


static func call_target_prompt_safe(target: Object, player: Node) -> String:
	if target == null or not is_instance_valid(target) or not target.has_method("get_interaction_prompt"):
		return ""
	var argc: int = get_cached_method_arg_count(target, "get_interaction_prompt")
	if argc >= 1:
		return str(target.call("get_interaction_prompt", player))
	return str(target.call("get_interaction_prompt"))


static func call_target_bool_safe(target: Object, method_name: String, player: Node) -> bool:
	if target == null or not is_instance_valid(target) or not target.has_method(method_name):
		return false
	var argc: int = get_cached_method_arg_count(target, method_name)
	if argc >= 1:
		return bool(target.call(method_name, player))
	return bool(target.call(method_name))


static func read_setting(context: Node, section: String, key: String, default_val: Variant) -> Variant:
	var sm: Node = get_autoload(context, "SettingsManager")
	if sm == null:
		return default_val
	var getter_name: String = "get_" + key
	if sm.has_method(getter_name) and get_cached_method_arg_count(sm, getter_name) == 0:
		var gval: Variant = sm.call(getter_name)
		if gval != null:
			return gval
	if key in sm:
		var pval: Variant = sm.get(key)
		if pval != null:
			return pval
	if sm.has_method("get_setting"):
		var argc: int = get_cached_method_arg_count(sm, "get_setting")
		if argc >= 3:
			return sm.call("get_setting", section, key, default_val)
		elif argc == 2:
			return sm.call("get_setting", section, key)
		elif argc == 1:
			return sm.call("get_setting", key)
	if "settings" in sm:
		var raw_s: Variant = sm.get("settings")
		if raw_s is Dictionary:
			var sd: Dictionary = raw_s as Dictionary
			if sd.has(section) and sd[section] is Dictionary and (sd[section] as Dictionary).has(key):
				return (sd[section] as Dictionary)[key]
			if sd.has(key):
				return sd[key]
	return default_val


static func get_action_key_badge(context: Node, action_name: String, fallback_key: String) -> String:
	var sm: Node = get_autoload(context, "SettingsManager")
	var resolved_action: String = action_name
	if not InputMap.has_action(resolved_action) and action_name == "reload" and InputMap.has_action("reload_weapon"):
		resolved_action = "reload_weapon"
	elif not InputMap.has_action(resolved_action) and action_name == "reload_weapon" and InputMap.has_action("reload"):
		resolved_action = "reload"
	if InputMap.has_action(resolved_action):
		for ev: InputEvent in InputMap.action_get_events(resolved_action):
			if sm != null and sm.has_method("input_event_to_binding_code") and sm.has_method("format_binding_code_label"):
				var bcode: String = str(sm.call("input_event_to_binding_code", ev)).strip_edges()
				if not bcode.is_empty():
					var blbl: String = str(sm.call("format_binding_code_label", bcode)).strip_edges()
					if not blbl.is_empty():
						return "[%s]" % blbl if not blbl.begins_with("[") else blbl
			if ev is InputEventKey:
				var ek: InputEventKey = ev as InputEventKey
				var kc: Key = ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
				if kc != KEY_NONE:
					var kstr: String = OS.get_keycode_string(kc).strip_edges()
					if not kstr.is_empty():
						return "[%s]" % kstr
			elif ev is InputEventMouseButton:
				var mb: InputEventMouseButton = ev as InputEventMouseButton
				if mb.button_index == MOUSE_BUTTON_LEFT:
					return "[LMB]"
				elif mb.button_index == MOUSE_BUTTON_RIGHT:
					return "[RMB]"
				elif mb.button_index == MOUSE_BUTTON_MIDDLE:
					return "[MMB]"
				return "[M%d]" % int(mb.button_index)
	if sm != null and sm.has_method("get_action_key_label"):
		var lbl: String = str(sm.call("get_action_key_label", action_name)).strip_edges()
		if not lbl.is_empty() and lbl != "?":
			return "[%s]" % lbl if not lbl.begins_with("[") else lbl
	return "[%s]" % fallback_key


static func _is_action_using_default_key(action_name: String, expected_key: Key) -> bool:
	if not InputMap.has_action(action_name):
		return true
	for ev: InputEvent in InputMap.action_get_events(action_name):
		if ev is InputEventKey:
			var ek: InputEventKey = ev as InputEventKey
			var kc: Key = ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
			return kc == expected_key
		elif ev is InputEventMouseButton:
			return false
	return true


static func localize_prompt_key_badges(context: Node, raw_prompt: String) -> String:
	if raw_prompt.is_empty() or not raw_prompt.contains("["):
		return raw_prompt
	var rep_e: bool = raw_prompt.contains("[E]") and not _is_action_using_default_key("interact", KEY_E)
	var rep_f: bool = raw_prompt.contains("[F]") and not _is_action_using_default_key("use_utility", KEY_F)
	var rep_b: bool = raw_prompt.contains("[B]") and not _is_action_using_default_key("pocket_item", KEY_B)
	var rep_g: bool = raw_prompt.contains("[G]") and not _is_action_using_default_key("drop_throw", KEY_G)
	var rep_v: bool = raw_prompt.contains("[V]") and not _is_action_using_default_key("toggle_camera", KEY_V)
	var rep_r: bool = raw_prompt.contains("[R]") and not _is_action_using_default_key("reload", KEY_R)
	var rep_ctrl: bool = raw_prompt.contains("[Ctrl]") and not _is_action_using_default_key("crouch", KEY_CTRL)
	var rep_wasd: bool = raw_prompt.contains("[WASD]") and (
		not _is_action_using_default_key("move_forward", KEY_W)
		or not _is_action_using_default_key("move_left", KEY_A)
		or not _is_action_using_default_key("move_back", KEY_S)
		or not _is_action_using_default_key("move_right", KEY_D)
	)
	if not (rep_e or rep_f or rep_b or rep_g or rep_v or rep_r or rep_ctrl or rep_wasd):
		return raw_prompt

	# Stage 1: Replace original default tokens with unique placeholder sentinels so cyclic swaps (e.g. E <-> F) never collide!
	var out: String = raw_prompt
	if rep_e:
		out = out.replace("[E]", "\u0001__TOK_E__\u0002")
	if rep_f:
		out = out.replace("[F]", "\u0001__TOK_F__\u0002")
	if rep_b:
		out = out.replace("[B]", "\u0001__TOK_B__\u0002")
	if rep_g:
		out = out.replace("[G]", "\u0001__TOK_G__\u0002")
	if rep_v:
		out = out.replace("[V]", "\u0001__TOK_V__\u0002")
	if rep_r:
		out = out.replace("[R]", "\u0001__TOK_R__\u0002")
	if rep_ctrl:
		out = out.replace("[Ctrl]", "\u0001__TOK_CTRL__\u0002")
	if rep_wasd:
		out = out.replace("[WASD]", "\u0001__TOK_WASD__\u0002")

	# Stage 2: Resolve each placeholder sentinel to its live bound key badge in one conflict-free pass
	if rep_e:
		out = out.replace("\u0001__TOK_E__\u0002", get_action_key_badge(context, "interact", "E"))
	if rep_f:
		out = out.replace("\u0001__TOK_F__\u0002", get_action_key_badge(context, "use_utility", "F"))
	if rep_b:
		out = out.replace("\u0001__TOK_B__\u0002", get_action_key_badge(context, "pocket_item", "B"))
	if rep_g:
		out = out.replace("\u0001__TOK_G__\u0002", get_action_key_badge(context, "drop_throw", "G"))
	if rep_v:
		out = out.replace("\u0001__TOK_V__\u0002", get_action_key_badge(context, "toggle_camera", "V"))
	if rep_r:
		out = out.replace("\u0001__TOK_R__\u0002", get_action_key_badge(context, "reload", "R"))
	if rep_ctrl:
		out = out.replace("\u0001__TOK_CTRL__\u0002", get_action_key_badge(context, "crouch", "Ctrl"))
	if rep_wasd:
		var kw: String = get_action_key_badge(context, "move_forward", "W").trim_prefix("[").trim_suffix("]")
		var ka: String = get_action_key_badge(context, "move_left", "A").trim_prefix("[").trim_suffix("]")
		var ks: String = get_action_key_badge(context, "move_back", "S").trim_prefix("[").trim_suffix("]")
		var kd: String = get_action_key_badge(context, "move_right", "D").trim_prefix("[").trim_suffix("]")
		out = out.replace("\u0001__TOK_WASD__\u0002", "[%s/%s/%s/%s]" % [kw, ka, ks, kd])
	return out


static func to_bool_safe(val: Variant, fallback: bool = false) -> bool:
	var t: int = typeof(val)
	if t == TYPE_BOOL:
		return val as bool
	if t == TYPE_INT:
		return (val as int) != 0
	if t == TYPE_FLOAT:
		return not is_zero_approx(val as float)
	return fallback


static func to_float_safe(val: Variant, fallback: float = 0.0) -> float:
	var t: int = typeof(val)
	if t == TYPE_FLOAT:
		return val as float
	if t == TYPE_INT:
		return float(val as int)
	return fallback


static func get_view_distance_scale(context: Node) -> float:
	var val: Variant = read_setting(context, "graphics", "view_distance_scale", 1.0)
	return clampf(to_float_safe(val, 1.0), 0.35, 2.0)


static func apply_visibility_range_recursive(
	node: Node,
	end_dist_m: float,
	fade_margin_m: float = 4.0,
	base_unscaled_dist_m: float = -1.0
) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		if end_dist_m > 0.0:
			var base_meta: float = base_unscaled_dist_m if base_unscaled_dist_m > 0.0 else end_dist_m
			gi.set_meta("base_visibility_range_end", base_meta)
			gi.visibility_range_end = end_dist_m
			gi.visibility_range_end_margin = clampf(fade_margin_m, 0.5, end_dist_m * 0.25)
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		else:
			if gi.has_meta("base_visibility_range_end"):
				gi.remove_meta("base_visibility_range_end")
			gi.visibility_range_end = 0.0
	for ch: Node in node.get_children():
		apply_visibility_range_recursive(ch, end_dist_m, fade_margin_m, base_unscaled_dist_m)


static func get_autoload(context: Node, autoload_name: String) -> Node:
	if context != null and context.is_inside_tree():
		var tree: SceneTree = context.get_tree()
		if tree != null and tree.root != null:
			return tree.root.get_node_or_null(autoload_name)
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		var st: SceneTree = main_loop as SceneTree
		if st.root != null:
			return st.root.get_node_or_null(autoload_name)
	return null


static func is_online_multiplayer(context: Node) -> bool:
	var nm: Node = get_autoload(context, "NetworkManager")
	if nm == null or not ("is_online_multiplayer" in nm) or not bool(nm.get("is_online_multiplayer")):
		return false
	if context != null and context.is_inside_tree() and context.multiplayer != null:
		return context.multiplayer.multiplayer_peer != null
	return false


static func is_host_authority(context: Node) -> bool:
	if not is_online_multiplayer(context):
		return true
	var nm: Node = get_autoload(context, "NetworkManager")
	if nm != null and nm.has_method("is_host"):
		return bool(nm.call("is_host"))
	if context != null and context.is_inside_tree() and context.multiplayer != null:
		return context.multiplayer.is_server()
	return true


static func find_player_by_peer_id(context: Node, target_peer_id: int) -> Node3D:
	var st: SceneTree = null
	if context != null and context.is_inside_tree():
		st = context.get_tree()
	elif Engine.get_main_loop() is SceneTree:
		st = Engine.get_main_loop() as SceneTree
	if st == null:
		return null
	for p in st.get_nodes_in_group("players"):
		if p is Node3D and "peer_id" in p and int(p.get("peer_id")) == target_peer_id:
			return p as Node3D
	for p2 in st.get_nodes_in_group("player"):
		if p2 is Node3D and "peer_id" in p2 and int(p2.get("peer_id")) == target_peer_id:
			return p2 as Node3D
	return null


static func play_sfx_3d(
	context: Node,
	sfx_id: String,
	world_pos: Vector3,
	vol_db: float = 0.0,
	pitch_jitter: float = 0.06,
	sync_rpc: bool = false
) -> void:
	var resolved_id: String = resolve_combat_sfx_id(sfx_id)
	if resolved_id.is_empty():
		return
	var sfx: Node = get_autoload(context, "SfxManager")
	if sfx == null or not sfx.has_method("play_3d"):
		return
	var argc: int = get_cached_method_arg_count(sfx, "play_3d")
	if argc >= 0 and argc <= 2:
		sfx.call("play_3d", resolved_id, world_pos)
	elif argc == 3:
		sfx.call("play_3d", resolved_id, world_pos, vol_db)
	elif argc == 4:
		sfx.call("play_3d", resolved_id, world_pos, vol_db, pitch_jitter)
	else:
		sfx.call("play_3d", resolved_id, world_pos, vol_db, pitch_jitter, sync_rpc)


static func play_sfx_ui(context: Node, sfx_id: String, vol_db: float = 0.0) -> void:
	var resolved_id: String = resolve_combat_sfx_id(sfx_id)
	if resolved_id.is_empty():
		return
	var sfx: Node = get_autoload(context, "SfxManager")
	if sfx == null:
		return
	if sfx.has_method("play_ui"):
		sfx.call("play_ui", resolved_id, vol_db)


static func get_magazine_ammo(context: Node, peer_id: int, weapon_id: String) -> int:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null or weapon_id.is_empty():
		return 0
	if store.has_method("get_magazine_ammo"):
		return int(store.call("get_magazine_ammo", peer_id, weapon_id))
	if store.has_method("get_mag_ammo"):
		return int(store.call("get_mag_ammo", peer_id, weapon_id))
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary:
			var d: Dictionary = prof as Dictionary
			if d.has("magazine_ammo") and d["magazine_ammo"] is Dictionary:
				return maxi(0, int((d["magazine_ammo"] as Dictionary).get(weapon_id, 0)))
	return 0


static func set_magazine_ammo(context: Node, peer_id: int, weapon_id: String, count: int) -> void:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null or weapon_id.is_empty():
		return
	var clamped: int = maxi(0, count)
	if store.has_method("set_magazine_ammo"):
		store.call("set_magazine_ammo", peer_id, weapon_id, clamped)
		return
	if store.has_method("set_mag_ammo"):
		store.call("set_mag_ammo", peer_id, weapon_id, clamped)
		return
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary:
			var d: Dictionary = prof as Dictionary
			var mag_dict: Dictionary = {}
			if d.has("magazine_ammo") and d["magazine_ammo"] is Dictionary:
				mag_dict = d["magazine_ammo"] as Dictionary
			mag_dict[weapon_id] = clamped
			d["magazine_ammo"] = mag_dict


static func instantiate_glb_or_null(candidate_paths: Array) -> Node3D:
	for raw_path in candidate_paths:
		var path: String = str(raw_path)
		if path.is_empty():
			continue
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				if inst is Node3D:
					return inst as Node3D
	return null


static func make_flat_material(
	albedo: Color,
	metallic: float = 0.1,
	roughness: float = 0.85,
	emissive: Color = Color(0.0, 0.0, 0.0)
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.metallic = metallic
	mat.roughness = roughness
	if emissive.r > 0.01 or emissive.g > 0.01 or emissive.b > 0.01:
		mat.emission_enabled = true
		mat.emission = emissive
		mat.emission_energy_multiplier = 1.2
	return mat


static func is_light_carryable_loot(
	context: Node,
	item_id: String,
	fallback_stolen: bool = false,
	fallback_heavy: bool = false,
	fallback_utility: String = ""
) -> bool:
	if item_id.is_empty():
		return false
	var registry: Node = get_autoload(context, "GameRegistry")
	if registry != null and registry.has_method("is_light_carryable_loot"):
		if not registry.has_method("has_item") or bool(registry.call("has_item", item_id)):
			return bool(registry.call("is_light_carryable_loot", item_id))
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store != null and store.has_method("is_light_carryable_loot"):
		return bool(store.call("is_light_carryable_loot", item_id))
	if DEFAULT_ITEM_CATALOG.has(item_id):
		var meta: Dictionary = DEFAULT_ITEM_CATALOG[item_id] as Dictionary
		return (
			bool(meta.get("is_stolen_loot", false))
			and not bool(meta.get("is_heavy", false))
			and str(meta.get("utility_type", "")).is_empty()
			and not bool(meta.get("is_weapon", false))
		)
	return fallback_stolen and (not fallback_heavy) and fallback_utility.is_empty()


static func resolve_item_metadata(context: Node, item_id: String) -> Dictionary:
	var fallback: Dictionary = {}
	if DEFAULT_ITEM_CATALOG.has(item_id):
		fallback = (DEFAULT_ITEM_CATALOG[item_id] as Dictionary).duplicate(true)
	else:
		var inferred_clue: String = item_id if item_id.begins_with("secret_dossier_") else ""
		fallback = {
			"display_name_vi": item_id,
			"base_value": 50,
			"is_stolen_loot": not item_id.begins_with("ammo_"),
			"is_heavy": item_id in ["flat_tv", "microwave", "heavy_safe", "gold_statue", "bullion_crate", "car_v8_engine"],
			"utility_type": item_id if item_id in ["lockpick", "ziptie", "glass_cutter"] else "",
			"special_clue_id": inferred_clue,
			"is_weapon": false,
			"glb_paths": [],
			"color": Color(0.75, 0.75, 0.75),
			"size": Vector3(0.28, 0.22, 0.28),
		}

	var registry: Node = get_autoload(context, "GameRegistry")
	if registry != null:
		var def_obj: Variant = null
		if registry.has_method("get_item_def"):
			def_obj = registry.call("get_item_def", item_id)
		elif registry.has_method("get_item"):
			def_obj = registry.call("get_item", item_id)
		elif "items" in registry:
			var items_dict: Variant = registry.get("items")
			if items_dict is Dictionary and (items_dict as Dictionary).has(item_id):
				def_obj = (items_dict as Dictionary)[item_id]

		if def_obj != null and def_obj is Object:
			var obj: Object = def_obj as Object
			if "display_name_vi" in obj:
				fallback["display_name_vi"] = str(obj.get("display_name_vi"))
			if "base_value" in obj:
				fallback["base_value"] = int(obj.get("base_value"))
			if "is_stolen_loot" in obj:
				fallback["is_stolen_loot"] = bool(obj.get("is_stolen_loot"))
			if "special_clue_tag" in obj and not str(obj.get("special_clue_tag")).is_empty():
				fallback["special_clue_id"] = str(obj.get("special_clue_tag"))
			if "model_path" in obj and not str(obj.get("model_path")).is_empty():
				var paths: Array = fallback.get("glb_paths", [])
				var mp: String = str(obj.get("model_path"))
				if not paths.has(mp):
					paths.push_front(mp)
				fallback["glb_paths"] = paths
			if "is_fragile" in obj:
				fallback["is_fragile"] = bool(obj.get("is_fragile"))
			if "card_min_balance" in obj:
				fallback["card_min_balance"] = int(obj.get("card_min_balance"))
			if "card_max_balance" in obj:
				fallback["card_max_balance"] = int(obj.get("card_max_balance"))
			if "weight_class" in obj:
				var wc: int = int(obj.get("weight_class"))
				if wc == 3:
					fallback["is_heavy"] = true

	return fallback


static func emit_world_noise(
	context: Node,
	world_pos: Vector3,
	radius: float,
	source_type: String,
	peer_id: int = 1
) -> void:
	if radius <= 0.0:
		return
	var bus: Node = get_autoload(context, "NoiseBus")
	if bus == null:
		return
	if bus.has_method("emit_noise"):
		bus.call("emit_noise", world_pos, radius, source_type, peer_id)


static func get_skill_level(context: Node, peer_id: int, skill_key: String) -> int:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return 0
	if store.has_method("get_skill_level"):
		return int(store.call("get_skill_level", peer_id, skill_key))
	var direct_getter: String = "get_" + skill_key
	if store.has_method(direct_getter):
		return int(store.call(direct_getter, peer_id))
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary:
			var d: Dictionary = prof as Dictionary
			if d.has(skill_key):
				return int(d[skill_key])
			if d.has("skills") and d["skills"] is Dictionary:
				var sk: Dictionary = d["skills"] as Dictionary
				if sk.has(skill_key):
					return int(sk[skill_key])
	return 0


static func get_armor_tier(context: Node, peer_id: int) -> int:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return 0
	if store.has_method("get_armor_tier"):
		return int(store.call("get_armor_tier", peer_id))
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary and (prof as Dictionary).has("armor_tier"):
			return int((prof as Dictionary)["armor_tier"])
	return 0


static func get_lockpick_count(context: Node, peer_id: int) -> int:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return 0
	if store.has_method("get_lockpick_count"):
		return int(store.call("get_lockpick_count", peer_id))
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary and (prof as Dictionary).has("lockpick_count"):
			return int((prof as Dictionary)["lockpick_count"])
	return 0


static func consume_lockpick(context: Node, peer_id: int) -> bool:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return false
	if store.has_method("consume_lockpick"):
		return bool(store.call("consume_lockpick", peer_id))
	if store.has_method("use_lockpick"):
		return bool(store.call("use_lockpick", peer_id))
	if store.has_method("add_lockpicks"):
		if get_lockpick_count(context, peer_id) <= 0:
			return false
		store.call("add_lockpicks", peer_id, -1)
		return true
	return false


static func add_utility_item(context: Node, peer_id: int, utility_type: String, amount: int = 1) -> bool:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return false
	if utility_type == "lockpick":
		if store.has_method("add_lockpicks"):
			store.call("add_lockpicks", peer_id, amount)
			return true
		if store.has_method("add_utility"):
			store.call("add_utility", peer_id, "lockpick", amount)
			return true
	elif utility_type == "ziptie":
		if store.has_method("add_zipties"):
			store.call("add_zipties", peer_id, amount)
			return true
		if store.has_method("add_utility"):
			store.call("add_utility", peer_id, "ziptie", amount)
			return true
	elif utility_type == "glass_cutter":
		if store.has_method("set_has_glass_cutter"):
			store.call("set_has_glass_cutter", peer_id, true)
			return true
		if store.has_method("grant_glass_cutter"):
			store.call("grant_glass_cutter", peer_id)
			return true
	elif utility_type == "stethoscope":
		if store.has_method("set_has_stethoscope"):
			store.call("set_has_stethoscope", peer_id, true)
			return true
	return false


static func get_ziptie_count(context: Node, peer_id: int) -> int:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return 0
	if store.has_method("get_ziptie_count"):
		return int(store.call("get_ziptie_count", peer_id))
	return 0


static func consume_ziptie(context: Node, peer_id: int) -> bool:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return false
	if store.has_method("consume_ziptie"):
		return bool(store.call("consume_ziptie", peer_id))
	return false


static func has_glass_cutter(context: Node, peer_id: int) -> bool:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return false
	if store.has_method("get_has_glass_cutter"):
		return bool(store.call("get_has_glass_cutter", peer_id))
	if store.has_method("has_glass_cutter_tool"):
		return bool(store.call("has_glass_cutter_tool", peer_id))
	if store.has_method("has_glass_cutter"):
		return bool(store.call("has_glass_cutter", peer_id))
	if store.has_method("has_hotbar_item") and bool(store.call("has_hotbar_item", peer_id, "glass_cutter")):
		return true
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary and (prof as Dictionary).has("has_glass_cutter"):
			return bool((prof as Dictionary)["has_glass_cutter"])
	return false


static func has_stethoscope(context: Node, peer_id: int) -> bool:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return false
	if store.has_method("get_has_stethoscope"):
		return bool(store.call("get_has_stethoscope", peer_id))
	if store.has_method("has_stethoscope_tool"):
		return bool(store.call("has_stethoscope_tool", peer_id))
	if store.has_method("has_stethoscope"):
		return bool(store.call("has_stethoscope", peer_id))
	if store.has_method("has_hotbar_item") and bool(store.call("has_hotbar_item", peer_id, "stethoscope")):
		return true
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary and (prof as Dictionary).has("has_stethoscope"):
			return bool((prof as Dictionary)["has_stethoscope"])
	return false


static func is_bank_card_item(context: Node, item_id: String) -> bool:
	if item_id.is_empty():
		return false
	var reg: Node = get_autoload(context, "GameRegistry")
	if reg != null and reg.has_method("is_bank_card_item"):
		return bool(reg.call("is_bank_card_item", item_id))
	return item_id in ["debit_card", "bank_card", "gold_card", "black_card"]


static func record_heist_stat(context: Node, stat_key: String, delta_amount: float = 1.0) -> void:
	var session: Node = get_autoload(context, "GameSession")
	if session != null and session.has_method("record_heist_stat"):
		session.call("record_heist_stat", stat_key, delta_amount)


static func record_item_condition_sample(context: Node, cond_pct: float) -> void:
	var session: Node = get_autoload(context, "GameSession")
	if session != null and session.has_method("record_item_condition_sample"):
		session.call("record_item_condition_sample", cond_pct)


static func process_loot_sale(context: Node, amount: int) -> void:
	if amount <= 0:
		return
	var session: Node = get_autoload(context, "GameSession")
	if session == null:
		return
	if session.has_method("process_loot_sale"):
		session.call("process_loot_sale", amount)
	elif session.has_method("process_loot_batch_sale"):
		session.call("process_loot_batch_sale", amount)


static func register_special_clue(context: Node, clue_id: String) -> void:
	if clue_id.is_empty():
		return
	var session: Node = get_autoload(context, "GameSession")
	if session == null:
		return
	if session.has_method("register_collected_clue"):
		session.call("register_collected_clue", clue_id)
	elif session.has_method("register_clue"):
		session.call("register_clue", clue_id)
	elif session.has_method("collect_clue"):
		session.call("collect_clue", clue_id)
	elif session.has_method("add_collected_clue"):
		session.call("add_collected_clue", clue_id)


static func trigger_early_retreat(context: Node) -> void:
	var session: Node = get_autoload(context, "GameSession")
	if session == null:
		return
	if session.has_method("trigger_early_retreat"):
		session.call("trigger_early_retreat")


static func add_wanted_stars(context: Node, stars: int, set_minimum: bool = false) -> void:
	if stars <= 0:
		return
	var session: Node = get_autoload(context, "GameSession")
	if session == null:
		return
	if set_minimum and stars >= 3 and session.has_method("report_lethal_corpse_discovered"):
		session.call("report_lethal_corpse_discovered")
	elif set_minimum and session.has_method("add_wanted_stars"):
		session.call("add_wanted_stars", stars, stars)
	elif session.has_method("add_wanted_stars"):
		session.call("add_wanted_stars", stars)
	elif session.has_method("set_wanted_stars"):
		var cur: int = int(session.get("wanted_stars")) if "wanted_stars" in session else 0
		session.call("set_wanted_stars", clampi(maxi(cur, stars) if set_minimum else cur + stars, 0, 3))


static func is_duffle_bag_item(item_id: String) -> bool:
	return item_id in ["tactical_duffle", "duffle_bag"]


static func is_decodable_electronics_item(context: Node, item_id: String) -> bool:
	if item_id.is_empty():
		return false
	var reg: Node = get_autoload(context, "GameRegistry")
	if reg != null and reg.has_method("is_decodable_electronics_item"):
		return bool(reg.call("is_decodable_electronics_item", item_id))
	return item_id in [
		"debit_card",
		"bank_card",
		"gold_card",
		"black_card",
		"crypto_wallet",
		"luxury_laptop",
		"car_ecu_module",
		"classified_dossier",
		"secret_dossier_1",
		"secret_dossier_2",
		"secret_dossier_3",
	]


static func compute_slot_dict_effective_value(context: Node, entry: Dictionary) -> int:
	var item_id_str: String = str(entry.get("item_id", ""))
	var raw_base: int = int(entry.get("base_value", -1))
	if raw_base < 0 and not item_id_str.is_empty():
		var meta: Dictionary = resolve_item_metadata(context, item_id_str)
		raw_base = int(meta.get("base_value", 0))
	raw_base = maxi(0, raw_base)
	if raw_base <= 0:
		return maxi(0, int(entry.get("effective_value", 0)))
	var cond: float = clampf(float(entry.get("condition_pct", 100.0)), 25.0, 100.0)
	var val_f: float = float(raw_base)
	if cond < 99.95:
		val_f *= (cond / 100.0)
	if bool(entry.get("is_decoded_boosted", false)):
		val_f *= 1.35
	return maxi(1, roundi(val_f))


static func record_tactical_counterplay(context: Node, kind: String) -> void:
	if kind.is_empty():
		return
	var session: Node = get_autoload(context, "GameSession")
	if session != null and session.has_method("record_tactical_counterplay"):
		session.call("record_tactical_counterplay", kind)


static func record_armored_truck_breached(context: Node, amount: int = 1) -> void:
	var session: Node = get_autoload(context, "GameSession")
	if session == null:
		return
	if session.has_method("record_armored_truck_breached"):
		session.call("record_armored_truck_breached", maxi(amount, 1))
	elif session.has_method("record_heist_stat"):
		session.call("record_heist_stat", "armored_trucks_breached", float(maxi(amount, 1)))


static func get_duffle_items(context: Node, peer_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return out
	if store.has_method("get_duffle_items"):
		var raw: Variant = store.call("get_duffle_items", peer_id)
		if raw is Array:
			for e: Variant in (raw as Array):
				if e is Dictionary:
					out.append((e as Dictionary).duplicate(true))
		return out
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary and (prof as Dictionary).has("duffle_items") and (prof as Dictionary)["duffle_items"] is Array:
			for e2: Variant in ((prof as Dictionary)["duffle_items"] as Array):
				if e2 is Dictionary:
					out.append((e2 as Dictionary).duplicate(true))
	return out


static func get_duffle_total_value(context: Node, peer_id: int) -> int:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store != null and store.has_method("get_duffle_total_value"):
		return int(store.call("get_duffle_total_value", peer_id))
	var sum_val: int = 0
	for entry: Dictionary in get_duffle_items(context, peer_id):
		sum_val += compute_slot_dict_effective_value(context, entry)
	return sum_val


static func pack_item_into_duffle(context: Node, peer_id: int, item_dict: Dictionary, max_cap: int = 4) -> bool:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return false
	var clean_dict: Dictionary = item_dict.duplicate(true)
	clean_dict["effective_value"] = compute_slot_dict_effective_value(context, clean_dict)
	if store.has_method("pack_item_into_duffle"):
		var argc: int = get_cached_method_arg_count(store, "pack_item_into_duffle")
		if argc >= 3:
			return bool(store.call("pack_item_into_duffle", peer_id, str(clean_dict.get("item_id", "")), clean_dict))
		return bool(store.call("pack_item_into_duffle", peer_id, clean_dict))
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary:
			var d: Dictionary = prof as Dictionary
			var arr: Array = []
			if d.has("duffle_items") and d["duffle_items"] is Array:
				arr = d["duffle_items"] as Array
			if arr.size() >= max_cap:
				return false
			arr.append(clean_dict)
			d["duffle_items"] = arr
			return true
	return false


static func unpack_one_from_duffle(context: Node, peer_id: int) -> Dictionary:
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store == null:
		return {}
	if store.has_method("unpack_one_from_duffle"):
		var res: Variant = store.call("unpack_one_from_duffle", peer_id)
		if res is Dictionary:
			return (res as Dictionary).duplicate(true)
		return {}
	if store.has_method("get_profile"):
		var prof: Variant = store.call("get_profile", peer_id)
		if prof is Dictionary:
			var d: Dictionary = prof as Dictionary
			if d.has("duffle_items") and d["duffle_items"] is Array:
				var arr: Array = d["duffle_items"] as Array
				if not arr.is_empty():
					var popped: Variant = arr.pop_back()
					if popped is Dictionary:
						return (popped as Dictionary).duplicate(true)
	return {}


static func clear_duffle_items(context: Node, peer_id: int) -> Array[Dictionary]:
	var existing: Array[Dictionary] = get_duffle_items(context, peer_id)
	var store: Node = get_autoload(context, "PlayerProfileStore")
	if store != null:
		if store.has_method("clear_duffle_items"):
			store.call("clear_duffle_items", peer_id)
		elif store.has_method("get_profile"):
			var prof: Variant = store.call("get_profile", peer_id)
			if prof is Dictionary:
				(prof as Dictionary)["duffle_items"] = []
	return existing
