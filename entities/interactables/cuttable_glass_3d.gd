class_name CuttableGlass3D
extends StaticBody3D

## Window / display glass pane supporting silent removal with permanent Glass Cutter
## or loud smashing when attacked with any weapon, with Co-op RPC sync & SFX.

signal glass_cut_silently(peer_id: int)
signal glass_smashed_loudly(peer_id: int)

const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var smash_noise_radius: float = 22.0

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
	if not ModelLoaderHelper.has_glass_cutter(self, peer_id):
		if player != null and player.has_method("notify_message"):
			player.call("notify_message", "Cần Dao cắt kính để mở êm (hoặc đấm/đập vỡ kính rồi ngồi [Ctrl] chui qua!)")
		return false

	if _try_dispatch_live_glass_cut_minigame(player, peer_id):
		return true

	return try_cut_glass(peer_id)


func _try_dispatch_live_glass_cut_minigame(player: Node, peer_id: int) -> bool:
	if player == null or not ("_is_live_input_interaction" in player) or not bool(player.get("_is_live_input_interaction")):
		return false
	if not is_inside_tree() or get_tree() == null:
		return false
	var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
	if mg == null:
		return false

	var weak_self: WeakRef = weakref(self)
	var on_done := func() -> void:
		var g_obj: Object = weak_self.get_ref()
		if g_obj is Node and is_instance_valid(g_obj) and g_obj.has_method("complete_glass_cut_from_minigame"):
			g_obj.call("complete_glass_cut_from_minigame", peer_id)

	for fn_name: String in ["open_glass_cut_minigame", "open_glass_cut", "start_glass_cut_minigame"]:
		if mg.has_method(fn_name):
			var args_meta: Array = _get_method_args_meta(mg, fn_name)
			if args_meta.size() >= 3:
				mg.call(fn_name, self, peer_id, on_done)
			elif args_meta.size() == 2:
				var arg1: Dictionary = args_meta[1] as Dictionary
				if int(arg1.get("type", 0)) == TYPE_INT or String(arg1.get("name", "")).contains("peer"):
					mg.call(fn_name, self, peer_id)
				else:
					mg.call(fn_name, self, player)
			elif args_meta.size() == 1:
				mg.call(fn_name, self)
			else:
				mg.call(fn_name)
			return true
	return false


func complete_glass_cut_from_minigame(peer_id: int = 1) -> bool:
	return try_cut_glass(peer_id)


func _get_method_args_meta(obj: Object, method_name: String) -> Array:
	for md: Dictionary in obj.get_method_list():
		if String(md.get("name", "")) == method_name:
			return md.get("args", []) as Array
	return []


func cut_silently(peer_id: int = 1) -> bool:
	return try_cut_glass(peer_id)


func try_cut_glass(peer_id: int = 1) -> bool:
	if is_broken:
		return false
	if not ModelLoaderHelper.has_glass_cutter(self, peer_id):
		return false

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_cut_glass.rpc_id(1, peer_id)
		return true

	# Glass cutter is permanent -> NOT consumed! Zero noise emitted!
	is_broken = true
	is_cut_silently = true
	was_smashed_loudly = false
	ModelLoaderHelper.play_sfx_3d(self, "glass_cut", global_position, -3.0, 0.05, false)
	_spawn_glass_shards(true)
	_sync_visuals()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_glass_state.rpc(true, true, peer_id)
	glass_cut_silently.emit(peer_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_cut_glass(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		try_cut_glass(sender if sender > 0 else requester_peer_id)


func take_weapon_hit(hit_info: Dictionary) -> bool:
	if is_broken:
		return false
	var peer_id: int = int(hit_info.get("attacker_peer_id", 1))
	smash_glass(peer_id)
	return true


func smash_loudly(peer_id: int = 1) -> void:
	smash_glass(peer_id)


func smash_glass(peer_id: int = 1) -> void:
	if is_broken:
		return
	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_smash_glass.rpc_id(1, peer_id)
		return

	is_broken = true
	is_cut_silently = false
	was_smashed_loudly = true
	ModelLoaderHelper.emit_world_noise(self, global_position, smash_noise_radius, "glass_smash", peer_id)
	ModelLoaderHelper.play_sfx_3d(self, "glass_break", global_position, 1.0, 0.06, false)
	ModelLoaderHelper.play_sfx_3d(self, "glass_shard_tinkle", global_position, -0.5, 0.08, false)
	_spawn_glass_shards(false)
	_sync_visuals()
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_glass_state.rpc(true, false, peer_id)
	glass_smashed_loudly.emit(peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_smash_glass(requester_peer_id: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		smash_glass(sender if sender > 0 else requester_peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_glass_state(broken_now: bool, silent_now: bool, peer_id: int) -> void:
	is_broken = broken_now
	is_cut_silently = silent_now
	was_smashed_loudly = broken_now and not silent_now
	if broken_now:
		_spawn_glass_shards(silent_now)
	_sync_visuals()
	ModelLoaderHelper.play_sfx_3d(self, "glass_cut" if silent_now else "glass_break", global_position, -1.0, 0.06, false)
	if silent_now:
		glass_cut_silently.emit(peer_id)
	else:
		glass_smashed_loudly.emit(peer_id)


func _ensure_nodes() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(1.4, 1.48, 0.06)
		collision_shape.shape = box
		add_child(collision_shape)
	if glass_mesh == null:
		glass_mesh = MeshInstance3D.new()
		glass_mesh.name = "GlassMesh"
		var bm := BoxMesh.new()
		bm.size = Vector3(1.4, 1.48, 0.04)
		glass_mesh.mesh = bm
		add_child(glass_mesh)
	if glass_mesh != null:
		glass_mesh.material_override = _make_stylized_glass_material(false)


static func _make_stylized_glass_material(is_shard: bool = false) -> Material:
	if ResourceLoader.exists("res://assets/shaders/stylized_glass.gdshader"):
		var sh: Shader = load("res://assets/shaders/stylized_glass.gdshader") as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("glass_tint", Color(0.18, 0.32, 0.44, 0.56 if is_shard else 0.34))
			sm.set_shader_parameter("rim_tint", Color(0.62, 0.90, 1.0, 1.0))
			sm.set_shader_parameter("fresnel_power", 2.4 if is_shard else 2.8)
			sm.set_shader_parameter("rim_strength", 0.58 if is_shard else 0.44)
			return sm
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.58, 0.86, 0.98, 0.64 if is_shard else 0.38)
	mat.metallic = 0.32
	mat.roughness = 0.07
	return mat


func _sync_visuals() -> void:
	if collision_shape != null:
		collision_shape.disabled = is_broken
	collision_layer = 0 if is_broken else LAYER_DOOR_BREAKABLE
	if glass_mesh != null:
		glass_mesh.visible = not is_broken


func _spawn_glass_shards(gentle_cut: bool) -> void:
	if not is_inside_tree():
		return
	if gentle_cut:
		var lift := _SilentCutGlassLift3D.new()
		lift.name = "SilentCutGlassLift3D"
		var pane_sz := Vector3(1.4, 1.48, 0.04)
		if glass_mesh != null and glass_mesh.mesh is BoxMesh:
			pane_sz = (glass_mesh.mesh as BoxMesh).size
		lift.pane_size = pane_sz
		lift.top_level = true
		add_child(lift)
		lift.global_position = global_position
		lift.global_rotation = global_rotation
		return
	var burst := _GlassShardBurst3D.new()
	burst.name = "GlassShardBurst3D"
	burst.gentle_cut = false
	burst.top_level = true
	add_child(burst)
	burst.global_position = global_position
	burst.global_rotation = global_rotation
	burst.spawn_physics_shards()


class _SilentCutGlassLift3D extends Node3D:
	const LIFETIME_SEC: float = 0.28
	var pane_size: Vector3 = Vector3(1.4, 1.48, 0.04)
	var _elapsed: float = 0.0
	var _pane_mi: MeshInstance3D = null

	func _ready() -> void:
		_pane_mi = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = pane_size * 0.92
		_pane_mi.mesh = bm
		_pane_mi.material_override = CuttableGlass3D._make_stylized_glass_material(false)
		add_child(_pane_mi)

	func _process(delta: float) -> void:
		_elapsed += delta
		var t: float = clampf(_elapsed / LIFETIME_SEC, 0.0, 1.0)
		if _pane_mi != null and is_instance_valid(_pane_mi):
			_pane_mi.position = Vector3(0.0, -0.18 * t, 0.14 * t)
			_pane_mi.rotation.x = deg_to_rad(18.0 * t)
			_pane_mi.scale = Vector3.ONE * lerpf(0.96, 0.18, t * t)
		if _elapsed >= LIFETIME_SEC:
			queue_free()


class _GlassShardBurst3D extends Node3D:
	const LIFETIME_SEC: float = 4.2
	var gentle_cut: bool = false
	var _elapsed: float = 0.0
	var _rigid_shards: Array[RigidBody3D] = []
	var _shard_meshes: Array[MeshInstance3D] = []

	func _ready() -> void:
		add_to_group("glass_shard_burst")

	func spawn_physics_shards() -> void:
		var shard_mat: Material = CuttableGlass3D._make_stylized_glass_material(true)
		var phys_mat := PhysicsMaterial.new()
		phys_mat.friction = 0.36
		phys_mat.bounce = 0.38

		var shard_mesh := PrismMesh.new()
		shard_mesh.size = Vector3(0.16, 0.19, 0.028)
		var shard_shape := BoxShape3D.new()
		shard_shape.size = Vector3(0.14, 0.16, 0.032)

		var count: int = 4 if gentle_cut else 10
		var launch_spd: float = 1.05 if gentle_cut else 4.25
		var basis_world: Basis = global_transform.basis

		for i: int in range(count):
			var ang: float = float(i) * (TAU / float(count))
			var rb := RigidBody3D.new()
			rb.name = "GlassShardRB_%d" % i
			rb.collision_layer = 0
			rb.collision_mask = 1 | 2 | 64
			rb.mass = 0.22
			rb.linear_damp = 0.08
			rb.angular_damp = 0.26
			rb.physics_material_override = phys_mat
			var ring_r: float = 0.22 if gentle_cut else (0.18 + float(i % 3) * 0.14)
			rb.position = Vector3(cos(ang) * ring_r, sin(ang) * ring_r, (0.04 if i % 2 == 0 else -0.04))
			rb.rotation = Vector3(ang, ang * 0.65, ang * 1.15)

			var cs := CollisionShape3D.new()
			cs.shape = shard_shape
			rb.add_child(cs)

			var mi := MeshInstance3D.new()
			mi.mesh = shard_mesh
			mi.material_override = shard_mat
			rb.add_child(mi)

			add_child(rb)
			var z_side: float = 1.0 if (i % 2 == 0) else -1.0
			if gentle_cut:
				z_side = 0.35
			var local_dir := Vector3(cos(ang) * 0.55, 0.35 + sin(ang) * 0.38, z_side * 0.95).normalized()
			var world_dir: Vector3 = (basis_world * local_dir).normalized()
			rb.apply_central_impulse(world_dir * (rb.mass * launch_spd))
			var spin_vec := Vector3(sin(ang) * 6.5, cos(ang) * 4.5, z_side * 7.2) * (0.35 if gentle_cut else 1.0)
			rb.apply_torque_impulse((basis_world * spin_vec) * 0.008)
			_rigid_shards.append(rb)
			_shard_meshes.append(mi)

	func get_active_rigid_shard_count() -> int:
		return _rigid_shards.size()

	func _process(delta: float) -> void:
		_elapsed += delta
		if _elapsed > LIFETIME_SEC - 0.55:
			var shrink: float = clampf((LIFETIME_SEC - _elapsed) / 0.55, 0.05, 1.0)
			for sm: MeshInstance3D in _shard_meshes:
				if sm != null and is_instance_valid(sm):
					sm.scale = Vector3.ONE * shrink
		if _elapsed >= LIFETIME_SEC:
			queue_free()
