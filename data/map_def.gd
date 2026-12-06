class_name MapDef
extends Resource

@export var id: String = ""
@export var display_name_vi: String = ""
@export var description_vi: String = ""
@export var scene_path: String = ""
@export var is_hideout: bool = false
@export var unlocked_by_default: bool = false
@export var quota_milestone_required: int = 0
@export var unlock_cost: int = 0
@export var required_clue_ids: PackedStringArray = PackedStringArray()
@export var is_special_clue_map: bool = false
@export var difficulty_stars: int = 1


func requires_clues() -> bool:
	return required_clue_ids.size() > 0 or is_special_clue_map
