class_name CuttableGlass3D
extends StaticBody3D

## Window / display glass pane supporting silent removal with permanent Glass Cutter
## or loud smashing when attacked with any weapon.

signal glass_cut_silently(peer_id: int)
signal glass_smashed_loudly(peer_id: int)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var smash_noise_radius: float = 24.0

var is_broken: bool = false
var is_cut_silently: bool = false
var was_smashed_loudly: bool = false

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var glass_mesh: MeshInstance3D = get_node_or_null("GlassMesh") as MeshInstance3D


func _ready() -> void:
	add_to_group("cuttable_glass")
	add_to_group("interactable")
	collision_layer = LAYER_DOOR_BREAKABLE
	collision_mask = (1 << 0) | (1 << 2) | (1 << 4) | (1 << 5)
	_ensure_nodes()
	_sync_visuals()


func get_interaction_prompt(player: Node = null) -> String:
	if is_broken:
		return ""
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if ModelLoaderHelper.has_glass_cutter(self, peer_id):
		return "[E / F] Cắt kính êm ái (Dao cắt kính)"
	return "Cửa kính (Cần Dao cắt kính hoặc Đập vỡ gây ồn)"


func interact(player: Node) -> bool:
	return _attempt_player_cut(player)


func use_utility(player: Node) -> bool:
	return _attempt_player_cut(player)


func _attempt_player_cut(player: Node) -> bool:
	if is_broken:
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var ok: bool = try_cut_glass(peer_id)
	if not ok and player != null and player.has_method("notify_message"):
		player.call("notify_message", "Cần Dao cắt kính để mở êm (hoặc đánh đập vỡ)")
	return ok


func cut_silently(peer_id: int = 1) -> bool:
	return try_cut_glass(peer_id)


func try_cut_glass(peer_id: int = 1) -> bool:
	if is_broken:
		return false
	if not ModelLoaderHelper.has_glass_cutter(self, peer_id):
		return false
	# Glass cutter is permanent -> NOT consumed! Zero noise emitted!
	is_broken = true
	is_cut_silently = true
	was_smashed_loudly = false
	_sync_visuals()
	glass_cut_silently.emit(peer_id)
	return true


func take_weapon_hit(hit_info: Dictionary) -> bool:
	if is_broken:
		return false
	var peer_id: int = int(hit_info.get("attacker_peer_id", 1))
	smash_glass(peer_id)
	return true


func smash_glass(peer_id: int = 1) -> void:
	if is_broken:
		return
	is_broken = true
	is_cut_silently = false
	was_smashed_loudly = true
	ModelLoaderHelper.emit_world_noise(self, global_position, smash_noise_radius, "glass_smash", peer_id)
	_sync_visuals()
	glass_smashed_loudly.emit(peer_id)


func _ensure_nodes() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.4, 1.4, 0.06)
		collision_shape.shape = box
		add_child(collision_shape)
	if glass_mesh == null:
		glass_mesh = MeshInstance3D.new()
		glass_mesh.name = "GlassMesh"
		var bm := BoxMesh.new()
		bm.size = Vector3(1.4, 1.4, 0.04)
		glass_mesh.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.55, 0.82, 0.95, 0.38)
		mat.metallic = 0.25
		mat.roughness = 0.08
		glass_mesh.material_override = mat
		add_child(glass_mesh)


func _sync_visuals() -> void:
	if collision_shape != null:
		collision_shape.disabled = is_broken
	collision_layer = 0 if is_broken else LAYER_DOOR_BREAKABLE
	if glass_mesh != null:
		glass_mesh.visible = not is_broken
