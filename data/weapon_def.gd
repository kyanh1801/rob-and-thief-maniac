class_name WeaponDef
extends Resource

@export var id: String = ""
@export var display_name_vi: String = ""
@export var description_vi: String = ""
@export var is_ranged: bool = false
@export var is_automatic: bool = false
@export var is_lethal: bool = false
@export var knockout_on_standing: bool = false
@export var lethal_on_knocked_out: bool = false
@export var headshot_oneshot: bool = false
@export var oneshot_anywhere: bool = false
@export var headshot_multiplier: float = 1.0
@export var standing_damage: float = 25.0
@export var knockout_duration: float = 60.0
@export var hits_to_ko: int = 0
@export var hits_to_kill: int = 0
@export var door_hits_to_break: int = 0
@export var can_pry_doors: bool = false
@export var wall_penetration_count: int = 0
@export var range_m: float = 2.0
@export var cooldown_sec: float = 0.5
@export var noise_radius: float = 3.0
@export var ammo_type: String = ""
@export var mag_size: int = 0
@export var has_durability: bool = false
@export var shop_price: int = 0
@export var model_path: String = ""


func can_break_doors() -> bool:
	return door_hits_to_break > 0 or can_pry_doors


func penetrates_walls() -> bool:
	return wall_penetration_count > 0


func build_hit_info(
	attacker_peer_id: int = 1,
	is_headshot: bool = false,
	hit_dir: Vector3 = Vector3.FORWARD,
	hit_pos: Vector3 = Vector3.ZERO
) -> Dictionary:
	var computed_damage: float = standing_damage
	if is_headshot:
		if headshot_oneshot:
			computed_damage = maxf(standing_damage * headshot_multiplier, 100.0)
		else:
			computed_damage = standing_damage * headshot_multiplier
	return {
		"weapon_id": id,
		"attacker_peer_id": attacker_peer_id,
		"damage": computed_damage,
		"standing_damage": standing_damage,
		"is_headshot": is_headshot,
		"is_ranged": is_ranged,
		"is_lethal": is_lethal,
		"knockout_on_standing": knockout_on_standing,
		"lethal_on_knocked_out": lethal_on_knocked_out,
		"headshot_oneshot": headshot_oneshot,
		"oneshot_anywhere": oneshot_anywhere,
		"knockout_duration": knockout_duration,
		"hits_to_ko": hits_to_ko,
		"hits_to_kill": hits_to_kill,
		"door_hits_to_break": door_hits_to_break,
		"can_pry_doors": can_pry_doors,
		"wall_penetration_count": wall_penetration_count,
		"noise_radius": noise_radius,
		"hit_dir": hit_dir,
		"hit_pos": hit_pos,
	}
