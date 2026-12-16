class_name SleepMeatBait3D
extends RigidBody3D

## Throwable Sedative Steak Bait ("sleep_meat.glb", group "dog_sleep_bait").
## Tossed via LMB / [F] while equipping "sleep_meat"; attracts any GuardDog3D within 11.0m,
## putting the dog into 75.0s silent sleep ("meat_chomp_sleep") when eaten!

signal bait_tossed(world_pos: Vector3, attract_radius: float, peer_id: int)
signal bait_consumed(by_dog: Node, world_pos: Vector3)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6

@export var attract_radius: float = 11.0
@export var sleep_duration_sec: float = 75.0
@export var auto_free_on_consume: bool = true

var is_consumed: bool = false
var thrower_peer_id: int = 1
var claimed_by_dog: Node = null

var _aroma_phase: float = 0.0
var _aroma_motes: Array[MeshInstance3D] = []

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("dog_sleep_bait")
	add_to_group("sleep_meat_bait")
	add_to_group("pingable")
	collision_layer = LAYER_LOOT_LIGHT
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	mass = 0.65
	linear_damp = 1.8
	angular_damp = 2.8
	var pmat := PhysicsMaterial.new()
	pmat.friction = 0.90
	pmat.bounce = 0.08
	physics_material_override = pmat
	_ensure_nodes_and_visuals()


func _process(delta: float) -> void:
	if is_consumed or _aroma_motes.is_empty():
		return
	_aroma_phase += delta * 2.4
	for i: int in range(_aroma_motes.size()):
		var mote: MeshInstance3D = _aroma_motes[i]
		if mote == null or not is_instance_valid(mote):
			continue
		var phase_i: float = _aroma_phase + float(i) * 1.85
		var cycle_t: float = fmod(phase_i, TAU) / TAU
		mote.position = Vector3(
			sin(phase_i * 1.3) * 0.055,
			0.08 + cycle_t * 0.22,
			cos(phase_i * 1.1) * 0.055
		)
		var s: float = sin(cycle_t * PI) * 0.9
		mote.scale = Vector3.ONE * maxf(s, 0.05)


func arm_and_toss(by_peer_id: int = 1, impulse: Vector3 = Vector3.ZERO) -> void:
	thrower_peer_id = by_peer_id
	is_consumed = false
	claimed_by_dog = null
	freeze = false
	if impulse.length_squared() > 0.001:
		apply_central_impulse(impulse)
	var pos: Vector3 = global_position if is_inside_tree() else position
	bait_tossed.emit(pos, attract_radius, by_peer_id)


func can_be_eaten() -> bool:
	return not is_consumed


func is_available() -> bool:
	return not is_consumed


func is_within_attract_range(world_pos: Vector3) -> bool:
	if is_consumed:
		return false
	var my_pos: Vector3 = global_position if is_inside_tree() else position
	return my_pos.distance_to(world_pos) <= attract_radius


func consume_bait(by_dog: Node = null) -> bool:
	if is_consumed:
		return false
	is_consumed = true
	claimed_by_dog = by_dog
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "meat_chomp_sleep", pos, 0.5, 0.05, true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self) and is_inside_tree():
		_rpc_sync_bait_consumed.rpc()
	bait_consumed.emit(by_dog, pos)
	_hide_and_retire()
	return true


func consume(by_dog: Node = null) -> bool:
	return consume_bait(by_dog)


func eat_bait(by_dog: Node = null) -> bool:
	return consume_bait(by_dog)


func mark_consumed(by_dog: Node = null) -> bool:
	return consume_bait(by_dog)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_bait_consumed() -> void:
	if is_consumed:
		return
	is_consumed = true
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "meat_chomp_sleep", pos, 0.5, 0.05, false)
	bait_consumed.emit(null, pos)
	_hide_and_retire()


func _hide_and_retire() -> void:
	visible = false
	freeze = true
	collision_layer = 0
	collision_mask = 0
	if auto_free_on_consume and is_inside_tree():
		queue_free()


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.24, 0.10, 0.18)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.05, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/tools/sleep_meat.glb"
		])
		if glb != null:
			glb.name = "SleepMeatGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()

		if DisplayServer.get_name() != "headless":
			var herb_mote_mat := StandardMaterial3D.new()
			herb_mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			herb_mote_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			herb_mote_mat.albedo_color = Color(0.35, 0.96, 0.48, 0.72)
			var mote_box := BoxMesh.new()
			mote_box.size = Vector3(0.022, 0.022, 0.022)
			for i: int in range(2):
				var mi := MeshInstance3D.new()
				mi.name = "SedativeAromaMote_%d" % i
				mi.mesh = mote_box
				mi.material_override = herb_mote_mat
				visual_root.add_child(mi)
				_aroma_motes.append(mi)


func _build_procedural_fallback() -> void:
	var meat_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.72, 0.20, 0.18), 0.05, 0.72)
	var bone_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.93, 0.90, 0.82), 0.08, 0.55)
	var herb_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(
		Color(0.26, 0.88, 0.42), 0.05, 0.45, Color(0.18, 0.65, 0.28)
	)

	var steak := MeshInstance3D.new()
	steak.name = "SteakMeat"
	var sm := BoxMesh.new()
	sm.size = Vector3(0.20, 0.055, 0.14)
	steak.mesh = sm
	steak.position = Vector3(0.0, 0.035, 0.0)
	steak.material_override = meat_mat
	visual_root.add_child(steak)

	var bone_stem := MeshInstance3D.new()
	bone_stem.name = "BoneT"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.032, 0.060, 0.15)
	bone_stem.mesh = bm
	bone_stem.position = Vector3(-0.02, 0.036, 0.0)
	bone_stem.material_override = bone_mat
	visual_root.add_child(bone_stem)

	var bone_cross := MeshInstance3D.new()
	var bcm := BoxMesh.new()
	bcm.size = Vector3(0.14, 0.060, 0.028)
	bone_cross.mesh = bcm
	bone_cross.position = Vector3(0.02, 0.0, -0.055)
	bone_cross.material_override = bone_mat
	bone_stem.add_child(bone_cross)

	for offset_v: Vector3 in [
		Vector3(0.04, 0.066, 0.02),
		Vector3(-0.06, 0.066, -0.02),
		Vector3(0.02, 0.066, -0.04),
	]:
		var fleck := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.022, 0.010, 0.022)
		fleck.mesh = fm
		fleck.position = offset_v
		fleck.material_override = herb_mat
		visual_root.add_child(fleck)
