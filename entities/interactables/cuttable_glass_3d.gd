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


func _spawn_glass_shards(gentle_cut: bool) -> void:
	if not is_inside_tree():
		return
	var burst := _GlassShardBurst3D.new()
	burst.gentle_cut = gentle_cut
	burst.top_level = true
	add_child(burst)
	burst.global_position = global_position


class _GlassShardBurst3D extends Node3D:
	var gentle_cut: bool = false
	var _elapsed: float = 0.0
	var _shards: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.58, 0.88, 0.98, 0.68)
		mat.metallic = 0.35
		mat.roughness = 0.08
		var mesh := PrismMesh.new()
		mesh.size = Vector3(0.14, 0.16, 0.025)
		var count: int = 5 if gentle_cut else 9
		var spd: float = 0.9 if gentle_cut else 2.8
		for i: int in range(count):
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = mat
			var ang: float = float(i) * (TAU / float(count))
			mi.position = Vector3(cos(ang) * 0.28, sin(ang) * 0.28, 0.0)
			mi.rotation = Vector3(ang, ang * 0.6, ang * 1.2)
			add_child(mi)
			_shards.append(mi)
			_vels.append(Vector3(cos(ang) * 0.6, 0.5 + sin(ang) * 0.4, (1.0 if i % 2 == 0 else -1.0) * 0.9) * spd)

	func _process(delta: float) -> void:
		_elapsed += delta
		var fade: float = clampf(1.0 - (_elapsed / 0.36), 0.08, 1.0)
		for i: int in range(_shards.size()):
			_vels[i].y -= 11.0 * delta
			_shards[i].position += _vels[i] * delta
			_shards[i].rotate_z(7.5 * delta)
			_shards[i].scale = Vector3.ONE * fade
		if _elapsed >= 0.36:
			queue_free()
