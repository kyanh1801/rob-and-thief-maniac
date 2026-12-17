class_name DecoyLure3D
extends RigidBody3D

## Throwable Wind-Up Alarm Clock / Electronic Lure ("decoy_alarm_clock.glb").
## After a 2.0s fuse, rings ("decoy_ring") and emits 22.0m "audio_decoy_lure" noise waves
## for 6.0s to lure awake Guards, Police, and Civilians away from entry points!

signal decoy_started_ringing(world_pos: Vector3, radius: float)
signal decoy_pulse_emitted(world_pos: Vector3, radius: float, pulse_index: int)
signal decoy_expired(world_pos: Vector3)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_LOOT_LIGHT: int = 1 << 5
const LAYER_VEHICLE_BODY: int = 1 << 6

@export var fuse_sec: float = 2.0
@export var ring_duration_sec: float = 6.0
@export var ring_noise_radius: float = 22.0
@export var pulse_interval_sec: float = 0.85
@export var auto_free_on_expire: bool = true

var thrower_peer_id: int = 1
var fuse_remaining: float = 2.0
var ring_remaining: float = 6.0
var is_armed: bool = true
var is_ringing: bool = false
var is_expired: bool = false
var ring_pulses_emitted: int = 0

var _pulse_accum: float = 0.0
var _tick_accum: float = 0.0
var _jitter_phase: float = 0.0

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D


func _ready() -> void:
	add_to_group("decoy_lure")
	add_to_group("pingable")
	collision_layer = LAYER_LOOT_LIGHT
	collision_mask = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE | LAYER_VEHICLE_BODY
	mass = 0.85
	linear_damp = 0.14
	angular_damp = 0.62
	var pmat := PhysicsMaterial.new()
	pmat.friction = 0.54
	pmat.bounce = 0.26
	physics_material_override = pmat
	fuse_remaining = fuse_sec
	ring_remaining = ring_duration_sec
	_ensure_nodes_and_visuals()


func _process(delta: float) -> void:
	if visual_root == null:
		return
	if is_ringing and not is_expired:
		_jitter_phase += delta * 46.0
		visual_root.rotation.z = deg_to_rad(11.0) * sin(_jitter_phase)
		visual_root.position.y = 0.025 * absf(sin(_jitter_phase * 0.7))
	else:
		visual_root.rotation.z = move_toward(visual_root.rotation.z, 0.0, delta * 8.0)
		visual_root.position.y = move_toward(visual_root.position.y, 0.0, delta * 2.0)


func _physics_process(delta: float) -> void:
	if is_armed and not is_expired:
		step_decoy(delta)


func arm_and_toss(by_peer_id: int = 1, impulse: Vector3 = Vector3.ZERO) -> void:
	thrower_peer_id = by_peer_id
	is_armed = true
	is_ringing = false
	is_expired = false
	fuse_remaining = maxf(fuse_sec, 0.05)
	ring_remaining = maxf(ring_duration_sec, 0.2)
	ring_pulses_emitted = 0
	_pulse_accum = 0.0
	_tick_accum = 0.0
	freeze = false
	if impulse.length_squared() > 0.001:
		apply_central_impulse(impulse)
		var spin_axis: Vector3 = impulse.cross(Vector3.UP)
		if spin_axis.length_squared() < 0.001:
			spin_axis = Vector3.RIGHT
		else:
			spin_axis = (spin_axis.normalized() + Vector3(0.25, 0.15, 0.0)).normalized()
		apply_torque_impulse(spin_axis * 0.016)


func step_decoy(delta: float) -> void:
	if not is_armed or is_expired:
		return
	var dt: float = maxf(delta, 0.0)
	if dt <= 0.0:
		return

	var pos: Vector3 = global_position if is_inside_tree() else position

	if not is_ringing:
		fuse_remaining -= dt
		_tick_accum += dt
		if fuse_remaining > 0.0:
			if _tick_accum >= 0.48:
				_tick_accum = 0.0
				ModelLoaderHelper.play_sfx_3d(self, "safe_dial_tick", pos, -3.5, 0.05, false)
			return

		var overshoot: float = maxf(0.0, -fuse_remaining)
		fuse_remaining = 0.0
		is_ringing = true
		_pulse_accum = 0.0
		_emit_lure_ring_pulse(pos)
		decoy_started_ringing.emit(pos, ring_noise_radius)
		if overshoot > 0.0:
			_step_active_ring(overshoot, pos)
		return

	_step_active_ring(dt, pos)


func _step_active_ring(dt: float, pos: Vector3) -> void:
	_pulse_accum += dt
	var interval: float = maxf(pulse_interval_sec, 0.2)
	while _pulse_accum >= interval and ring_remaining > 0.0:
		_pulse_accum -= interval
		_emit_lure_ring_pulse(pos)

	ring_remaining = maxf(0.0, ring_remaining - dt)
	if ring_remaining <= 0.0:
		is_ringing = false
		is_expired = true
		decoy_expired.emit(pos)
		if auto_free_on_expire and is_inside_tree():
			queue_free()


func _emit_lure_ring_pulse(pos: Vector3) -> void:
	ring_pulses_emitted += 1
	ModelLoaderHelper.play_sfx_3d(self, "decoy_ring", pos, 1.5, 0.05, false)
	if ModelLoaderHelper.is_host_authority(self):
		ModelLoaderHelper.emit_world_noise(self, pos, ring_noise_radius, "audio_decoy_lure", thrower_peer_id)
	decoy_pulse_emitted.emit(pos, ring_noise_radius, ring_pulses_emitted)


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.24, 0.24, 0.16)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.12, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if visual_root.get_child_count() == 0:
		var glb: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/tools/decoy_alarm_clock.glb"
		])
		if glb != null:
			glb.name = "DecoyClockGLB"
			visual_root.add_child(glb)
		else:
			_build_procedural_fallback()


func _build_procedural_fallback() -> void:
	var brass_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.92, 0.72, 0.22), 0.85, 0.25)
	var face_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.95, 0.94, 0.88), 0.05, 0.45)

	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.09
	cyl.bottom_radius = 0.09
	cyl.height = 0.07
	cyl.radial_segments = 12
	body.mesh = cyl
	body.rotation_degrees.x = 90.0
	body.position = Vector3(0.0, 0.11, 0.0)
	body.material_override = brass_mat
	visual_root.add_child(body)

	var dial := MeshInstance3D.new()
	var dc := CylinderMesh.new()
	dc.top_radius = 0.072
	dc.bottom_radius = 0.072
	dc.height = 0.075
	dc.radial_segments = 10
	dial.mesh = dc
	dial.rotation_degrees.x = 90.0
	dial.position = Vector3(0.0, 0.11, 0.0)
	dial.material_override = face_mat
	visual_root.add_child(dial)

	for sx: int in [-1, 1]:
		var bell := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.034
		sm.height = 0.05
		bell.mesh = sm
		bell.position = Vector3(0.068 * float(sx), 0.195, 0.0)
		bell.material_override = brass_mat
		visual_root.add_child(bell)
