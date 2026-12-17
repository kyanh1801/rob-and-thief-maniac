class_name ItemDef
extends Resource

enum WeightClass {
	LIGHT_SLOT = 0,
	UTILITY_CONSUMABLE = 1,
	UTILITY_PERMANENT = 2,
	HEAVY_TWO_HAND = 3,
}

@export var id: String = ""
@export var display_name_vi: String = ""
@export var description_vi: String = ""
@export var category: String = "loot_light"
@export var weight_class: int = WeightClass.LIGHT_SLOT
@export var base_value: int = 0
@export var shop_price: int = 0
@export var can_buy_in_shop: bool = false
@export var shop_stack_amount: int = 1
@export var is_stolen_loot: bool = false
@export var is_heavy_two_hand: bool = false
@export var occupies_hotbar: bool = true
@export var required_hacker_lv: int = 0
@export var special_clue_tag: String = ""
@export var weapon_id: String = ""
@export var mass_kg: float = 1.5
@export var drop_noise_radius: float = 3.0
@export var is_fragile: bool = false
@export var card_min_balance: int = 0
@export var card_max_balance: int = 0
@export var material_physics_class: String = "metal"
@export var model_path: String = ""


func is_heavy() -> bool:
	return weight_class == WeightClass.HEAVY_TWO_HAND or is_heavy_two_hand


func is_utility_belt_item() -> bool:
	return weight_class == WeightClass.UTILITY_CONSUMABLE or weight_class == WeightClass.UTILITY_PERMANENT


func can_sell_in_zone() -> bool:
	return is_stolen_loot and base_value > 0


func is_light_carryable_loot() -> bool:
	return is_stolen_loot and not is_heavy() and not is_utility_belt_item()


func is_bank_card() -> bool:
	return card_max_balance > 0 or id in ["debit_card", "bank_card", "gold_card", "black_card"]
