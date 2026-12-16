class_name MountedSafe3D
extends StaticBody3D

## Fixed beveled steel safe ("wall_safe.glb") crackable silently via rotary 0..99 dial
## (with Stethoscope dB spike + persisted unlocked_stage on ESC) OR loudly via Blowtorch!

signal safe_stage_advanced(unlocked_stage: int, total_stages: int, peer_id: int)
signal safe_unlocked(peer_id: int, method: String)

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1

@export var combo_digits: PackedInt32Array = PackedInt32Array([24, 68, 15])
@export var contained_item_ids: PackedStringArray = PackedStringArray()
@export var blowtorch_duration_sec: float = 1.0
@export var display_name_vi: String = "Két Sắt Âm Tường"

var unlocked_stage: int = 0
var is_unlocked: bool = false
var blowtorch_progress: float = 0.0
var current_dial_value: int = 0

var _spawned_items: Array[WorldItem3D] = []
var _safe_door_node: Node3D = null
var _dial_wheel_node: Node3D = null
var _door_tween: Tween = null
var _torch_noise_cooldown: float = 0.0
var _last_live_blowtorch_usec: int = 0

@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
@onready var visual_root: Node3D = get_node_or_null("VisualRoot") as Node3D
@onready var loot_anchor: Node3D = get_node_or_null("LootAnchor") as Node3D


func _ready() -> void:
	add_to_group("mounted_safe")
	add_to_group("interactable")
	collision_layer = LAYER_WORLD_WALL | LAYER_DOOR_BREAKABLE
	collision_mask = LAYER_WORLD_WALL
	if combo_digits.is_empty():
		combo_digits = PackedInt32Array([24, 68, 15])
	_ensure_nodes_and_visuals()
	_spawn_safe_loot_if_needed()
	_apply_safe_visual_state(false)


func _process(delta: float) -> void:
	if _torch_noise_cooldown > 0.0:
		_torch_noise_cooldown = maxf(0.0, _torch_noise_cooldown - delta)


func get_interaction_prompt(player: Node = null) -> String:
	if is_unlocked:
		var items: Array[WorldItem3D] = get_spawned_items()
		if not items.is_empty():
			var aimed: WorldItem3D = null
			if player != null and player.has_method("_get_aim_origin") and player.has_method("_get_aim_direction"):
				aimed = find_aimed_contained_item(
					player.call("_get_aim_origin") as Vector3,
					player.call("_get_aim_direction") as Vector3
				)
			if aimed == null:
				aimed = items[0]
			return aimed.get_interaction_prompt()
		return "%s (Đã mở khóa)" % display_name_vi
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	if player != null and player.has_method("get_equipped_item_id") and str(player.call("get_equipped_item_id")) == "blowtorch":
		return "[E] Khò cắt khóa %s (%d%% — Ồn 16m)" % [display_name_vi, roundi(blowtorch_progress * 100.0)]
	var stage_txt: String = "%d/%d số" % [unlocked_stage, combo_digits.size()]
	if player_has_stethoscope(peer_id):
		return "[E] Xoay mã %s (%s — Đã có Ống nghe dB)" % [display_name_vi, stage_txt]
	return "[E] Xoay mã %s (%s — Mua Ống nghe để dò dB)" % [display_name_vi, stage_txt]


func player_has_stethoscope(peer_id: int = 1) -> bool:
	return ModelLoaderHelper.has_stethoscope(self, peer_id)


func get_target_digit_for_stage(stage_idx: int = -1) -> int:
	if combo_digits.is_empty():
		return 0
	var idx: int = stage_idx if stage_idx >= 0 else unlocked_stage
	idx = clampi(idx, 0, combo_digits.size() - 1)
	return posmod(int(combo_digits[idx]), 100)


func get_expected_direction_for_stage(stage_idx: int = -1) -> int:
	var idx: int = stage_idx if stage_idx >= 0 else unlocked_stage
	# Classic D -> A -> D alternating direction (+1, -1, +1)
	return -1 if (idx % 2 == 1) else 1


func set_dial_angle_from_value(dial_val: int) -> void:
	current_dial_value = posmod(dial_val, 100)
	if _dial_wheel_node != null:
		_dial_wheel_node.rotation.z = -TAU * (float(current_dial_value) / 100.0)


func get_acoustic_db_at_dial(dial_val: int, has_stethoscope: bool = true) -> float:
	if is_unlocked:
		return 18.0
	var target: int = get_target_digit_for_stage(unlocked_stage)
	var wrapped: int = posmod(dial_val, 100)
	var diff: int = mini(absi(wrapped - target), 100 - absi(wrapped - target))
	if has_stethoscope:
		if diff == 0:
			return 30.0
		if diff <= 5:
			return 24.0
		return 18.0
	if diff == 0:
		return 20.0
	return 18.0


func interact(player: Node = null) -> bool:
	if is_unlocked:
		var items: Array[WorldItem3D] = get_spawned_items()
		if not items.is_empty() and player != null:
			var target_item: WorldItem3D = null
			if player.has_method("_get_aim_origin") and player.has_method("_get_aim_direction"):
				target_item = find_aimed_contained_item(
					player.call("_get_aim_origin") as Vector3,
					player.call("_get_aim_direction") as Vector3
				)
			if target_item == null:
				target_item = items[0]
			if target_item != null:
				return target_item.interact(player)
		return false
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1

	# Equipped blowtorch cuts the safe directly!
	if player != null and player.has_method("get_equipped_item_id"):
		if str(player.call("get_equipped_item_id")) == "blowtorch":
			var is_live_torch: bool = bool(player.get("_is_live_input_interaction")) if ("_is_live_input_interaction" in player) else false
			if is_live_torch:
				return try_blowtorch_from_player(player)
			var torch_res: Dictionary = apply_blowtorch_step(peer_id, blowtorch_duration_sec)
			return bool(torch_res.get("ok", false))

	var is_live: bool = (
		player != null
		and ("_is_live_input_interaction" in player)
		and bool(player.get("_is_live_input_interaction"))
	)
	if is_live and is_inside_tree() and get_tree() != null:
		var mg: Node = get_tree().get_first_node_in_group("minigame_overlay_host")
		if mg != null and _open_safe_minigame_on_host(mg, player, peer_id):
			return true

	return false


func _open_safe_minigame_on_host(mg: Node, player: Node, peer_id: int) -> bool:
	for fn_name: String in ["open_safe_crack_minigame", "open_safe_crack", "start_safe_crack_minigame"]:
		if mg.has_method(fn_name):
			var args_meta: Array = _get_method_args_meta(mg, fn_name)
			if args_meta.size() >= 2:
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


func submit_dial_digit(peer_id: int, dial_val: int) -> Dictionary:
	var wrapped: int = posmod(dial_val, 100)
	set_dial_angle_from_value(wrapped)
	if is_unlocked:
		return {
			"ok": true,
			"matched": true,
			"unlocked_stage": combo_digits.size(),
			"is_unlocked": true,
			"unlocked": true,
		}

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_submit_digit.rpc_id(1, peer_id, wrapped)
		var client_target: int = get_target_digit_for_stage(unlocked_stage)
		var client_match: bool = (wrapped == client_target)
		var client_unlocked: bool = (unlocked_stage + (1 if client_match else 0)) >= combo_digits.size()
		return {
			"ok": client_match,
			"matched": client_match,
			"unlocked_stage": unlocked_stage + (1 if client_match else 0),
			"is_unlocked": client_unlocked,
			"unlocked": client_unlocked,
		}

	var target: int = get_target_digit_for_stage(unlocked_stage)
	var pos: Vector3 = global_position if is_inside_tree() else position
	if wrapped == target:
		unlocked_stage += 1
		ModelLoaderHelper.play_sfx_3d(self, "safe_dial_tick", pos, -1.5, 0.03, true)
		safe_stage_advanced.emit(unlocked_stage, combo_digits.size(), peer_id)
		if unlocked_stage >= combo_digits.size():
			unlock_safe(peer_id, "stethoscope_dial")
		elif ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
			_rpc_sync_safe_state.rpc(unlocked_stage, is_unlocked, blowtorch_progress, peer_id, "stage")
		return {
			"ok": true,
			"matched": true,
			"unlocked_stage": unlocked_stage,
			"is_unlocked": is_unlocked,
			"unlocked": is_unlocked,
		}

	ModelLoaderHelper.play_sfx_3d(self, "ui_click", pos, -5.0, 0.05, false)
	return {
		"ok": false,
		"matched": false,
		"unlocked_stage": unlocked_stage,
		"is_unlocked": false,
		"unlocked": false,
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_submit_digit(requester_peer_id: int, dial_val: int) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		submit_dial_digit(sender if sender > 0 else requester_peer_id, dial_val)


func try_blowtorch_from_player(player: Node) -> bool:
	if is_unlocked:
		return true
	var peer_id: int = int(player.get("peer_id")) if (player != null and "peer_id" in player) else 1
	var now_usec: int = Time.get_ticks_usec()
	var step_dt: float = 0.05
	if _last_live_blowtorch_usec > 0:
		var elapsed_sec: float = float(now_usec - _last_live_blowtorch_usec) / 1000000.0
		step_dt = 0.05 if elapsed_sec > 0.35 else clampf(elapsed_sec, 0.0, 0.15)
	_last_live_blowtorch_usec = now_usec
	if step_dt <= 0.0005:
		return false
	var res: Dictionary = apply_blowtorch_step(peer_id, step_dt)
	return bool(res.get("ok", false))


func apply_blowtorch_step(peer_id: int, delta: float) -> Dictionary:
	if is_unlocked:
		return {"ok": true, "progress": 1.0, "is_unlocked": true, "unlocked": true}
	if delta <= 0.0:
		return {"ok": false, "progress": blowtorch_progress, "is_unlocked": false, "unlocked": false}

	if ModelLoaderHelper.is_online_multiplayer(self) and not ModelLoaderHelper.is_host_authority(self):
		_rpc_request_blowtorch_step.rpc_id(1, peer_id, delta)
		var pred: float = clampf(blowtorch_progress + delta / maxf(blowtorch_duration_sec, 0.1), 0.0, 1.0)
		return {"ok": true, "progress": pred, "is_unlocked": pred >= 0.9999, "unlocked": pred >= 0.9999}

	blowtorch_progress = clampf(blowtorch_progress + (delta / maxf(blowtorch_duration_sec, 0.1)), 0.0, 1.0)
	var pos: Vector3 = global_position if is_inside_tree() else position

	if _torch_noise_cooldown <= 0.0:
		_torch_noise_cooldown = 0.32
		ModelLoaderHelper.emit_world_noise(self, pos, 16.0, "blowtorch_safe", peer_id)
		ModelLoaderHelper.play_sfx_3d(self, "blowtorch_loop", pos, -1.0, 0.05, true)
		_spawn_torch_sparks()

	if blowtorch_progress >= 0.9999:
		unlock_safe(peer_id, "blowtorch")
	elif ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_safe_state.rpc(unlocked_stage, is_unlocked, blowtorch_progress, peer_id, "torch")

	return {
		"ok": true,
		"progress": blowtorch_progress,
		"is_unlocked": is_unlocked,
		"unlocked": is_unlocked,
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_blowtorch_step(requester_peer_id: int, delta: float) -> void:
	if ModelLoaderHelper.is_host_authority(self):
		var sender: int = multiplayer.get_remote_sender_id() if multiplayer != null else requester_peer_id
		apply_blowtorch_step(sender if sender > 0 else requester_peer_id, delta)


func unlock_safe(peer_id: int = 1, method: String = "stethoscope_dial") -> bool:
	if is_unlocked:
		return true
	is_unlocked = true
	unlocked_stage = combo_digits.size()
	blowtorch_progress = 1.0
	var pos: Vector3 = global_position if is_inside_tree() else position
	ModelLoaderHelper.play_sfx_3d(self, "safe_unlock_clunk", pos, 0.0, 0.04, true)
	ModelLoaderHelper.record_heist_stat(self, "safes_cracked", 1.0)
	_apply_safe_visual_state(true)
	if ModelLoaderHelper.is_online_multiplayer(self) and ModelLoaderHelper.is_host_authority(self):
		_rpc_sync_safe_state.rpc(unlocked_stage, true, 1.0, peer_id, method)
	safe_unlocked.emit(peer_id, method)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_safe_state(
	stage_now: int,
	unlocked_now: bool,
	torch_now: float,
	peer_id: int,
	method: String
) -> void:
	var was_unlocked: bool = is_unlocked
	unlocked_stage = stage_now
	is_unlocked = unlocked_now
	blowtorch_progress = torch_now
	if unlocked_now and not was_unlocked:
		var pos: Vector3 = global_position if is_inside_tree() else position
		ModelLoaderHelper.play_sfx_3d(self, "safe_unlock_clunk", pos, 0.0, 0.04, false)
		_apply_safe_visual_state(true)
		safe_unlocked.emit(peer_id, method)


func get_spawned_items() -> Array[WorldItem3D]:
	var out: Array[WorldItem3D] = []
	for wi: WorldItem3D in _spawned_items:
		if (
			wi != null
			and is_instance_valid(wi)
			and not wi.is_sold_or_consumed
			and not wi.is_being_carried
			and not wi.detached_from_container
		):
			out.append(wi)
	return out


func find_aimed_contained_item(ray_origin: Vector3, ray_dir: Vector3, max_perp_dist: float = 0.48) -> WorldItem3D:
	if not is_unlocked:
		return null
	var items: Array[WorldItem3D] = get_spawned_items()
	if items.is_empty():
		return null
	var norm_dir: Vector3 = ray_dir.normalized()
	if norm_dir.length_squared() < 0.0001:
		return items[0]
	var best_item: WorldItem3D = null
	var best_perp: float = max_perp_dist
	for wi: WorldItem3D in items:
		if wi._pickup_locked or not wi.visible:
			continue
		var item_pos: Vector3 = wi.global_position if wi.is_inside_tree() else wi.position
		var to_item: Vector3 = item_pos - ray_origin
		var along: float = to_item.dot(norm_dir)
		if along < -0.15 or along > 4.0:
			continue
		var closest_pt: Vector3 = ray_origin + norm_dir * clampf(along, 0.0, 4.0)
		var perp_base: float = item_pos.distance_to(closest_pt)
		var perp_mid: float = (item_pos + Vector3(0.0, 0.06, 0.0)).distance_to(closest_pt)
		var perp: float = minf(perp_base, perp_mid)
		if perp <= best_perp:
			best_perp = perp
			best_item = wi
	return best_item


func _spawn_safe_loot_if_needed() -> void:
	if not _spawned_items.is_empty() or contained_item_ids.is_empty():
		return
	var item_ps: PackedScene = load("res://entities/items/world_item_3d.tscn") as PackedScene
	if item_ps == null or loot_anchor == null:
		return
	var total: int = contained_item_ids.size()
	for idx: int in range(total):
		var raw_id: String = String(contained_item_ids[idx]).strip_edges()
		if raw_id.is_empty():
			continue
		var wi: WorldItem3D = item_ps.instantiate() as WorldItem3D
		if wi == null:
			continue
		wi.name = "SafeLoot_%d_%s" % [idx, raw_id]
		loot_anchor.add_child(wi)
		wi.setup_from_item_id(raw_id, false)
		var off_x: float = (float(idx) - float(maxi(total - 1, 0)) * 0.5) * 0.16
		wi.position = Vector3(clampf(off_x, -0.18, 0.18), 0.24, 0.14)
		wi.freeze = true
		_spawned_items.append(wi)


func _apply_safe_visual_state(animate: bool) -> void:
	if _door_tween != null and _door_tween.is_valid():
		_door_tween.kill()
	if _safe_door_node != null:
		var hinge_dir: float = 1.0 if _safe_door_node.position.x >= 0.0 else -1.0
		var target_yaw: float = (hinge_dir * deg_to_rad(106.0)) if is_unlocked else 0.0
		if animate and is_inside_tree():
			_door_tween = create_tween()
			_door_tween.tween_property(_safe_door_node, "rotation:y", target_yaw, 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			_safe_door_node.rotation.y = target_yaw

	for wi: WorldItem3D in _spawned_items:
		if (
			wi == null
			or not is_instance_valid(wi)
			or wi.is_sold_or_consumed
			or wi.is_being_carried
			or wi.detached_from_container
		):
			continue
		if wi.get_parent() != loot_anchor:
			continue
		if is_unlocked:
			wi.visible = true
			wi._pickup_locked = false
			wi.freeze = true
			wi.position.z = 0.20
			wi._apply_physics_layers()
		else:
			wi.visible = false
			wi._pickup_locked = true
			wi.freeze = true
			wi.position.z = 0.14
			wi.collision_layer = 0
			wi.collision_mask = 0


func _spawn_torch_sparks() -> void:
	if not is_inside_tree():
		return
	var fx := _SafeTorchSparkFX.new()
	fx.position = Vector3(0.0, 0.30, 0.34)
	add_child(fx)


func _ensure_nodes_and_visuals() -> void:
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(0.64, 0.62, 0.56)
		collision_shape.shape = box
		collision_shape.position = Vector3(0.0, 0.31, 0.0)
		add_child(collision_shape)

	if visual_root == null:
		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

	if loot_anchor == null:
		loot_anchor = Node3D.new()
		loot_anchor.name = "LootAnchor"
		add_child(loot_anchor)

	if visual_root.get_child_count() == 0:
		var inst: Node3D = ModelLoaderHelper.instantiate_glb_or_null([
			"res://assets/models/props/wall_safe.glb",
		])
		if inst != null:
			inst.name = "WallSafeGLB"
			visual_root.add_child(inst)
		else:
			_build_procedural_safe_fallback()

	_safe_door_node = visual_root.find_child("SafeDoor", true, false) as Node3D
	_dial_wheel_node = visual_root.find_child("DialWheel", true, false) as Node3D


func _build_procedural_safe_fallback() -> void:
	var steel_dark: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.18, 0.20, 0.24), 0.72, 0.36)
	var steel_door: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.25, 0.28, 0.33), 0.76, 0.32)
	var brass_mat: StandardMaterial3D = ModelLoaderHelper.make_flat_material(Color(0.88, 0.72, 0.24), 0.88, 0.24)

	var housing := MeshInstance3D.new()
	housing.name = "SafeHousing"
	var hm := BoxMesh.new()
	hm.size = Vector3(0.62, 0.58, 0.50)
	housing.mesh = hm
	housing.position = Vector3(0.0, 0.29, -0.02)
	housing.material_override = steel_dark
	visual_root.add_child(housing)

	var door_hinge := Node3D.new()
	door_hinge.name = "SafeDoor"
	door_hinge.position = Vector3(-0.27, 0.29, 0.24)
	visual_root.add_child(door_hinge)

	var door_panel := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.54, 0.50, 0.05)
	door_panel.mesh = dm
	door_panel.position = Vector3(0.27, 0.0, 0.0)
	door_panel.material_override = steel_door
	door_hinge.add_child(door_panel)

	var dial := MeshInstance3D.new()
	dial.name = "DialWheel"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.075
	cyl.bottom_radius = 0.085
	cyl.height = 0.04
	cyl.radial_segments = 12
	dial.mesh = cyl
	dial.rotation.x = deg_to_rad(90.0)
	dial.position = Vector3(0.27, 0.02, 0.04)
	dial.material_override = brass_mat
	door_hinge.add_child(dial)


func _get_method_args_meta(obj: Object, method_name: String) -> Array:
	for md: Dictionary in obj.get_method_list():
		if String(md.get("name", "")) == method_name:
			return md.get("args", []) as Array
	return []


class _SafeTorchSparkFX extends Node3D:
	var _elapsed: float = 0.0
	var _shards: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.76, 0.22, 0.95)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.025, 0.025, 0.06)
		for dir_v: Vector3 in [
			Vector3(0.8, 0.7, 1.2),
			Vector3(-0.8, 0.6, 1.1),
			Vector3(0.3, -0.4, 1.3),
			Vector3(-0.4, 0.9, 0.9),
		]:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.material_override = mat
			add_child(mi)
			_shards.append(mi)
			_vels.append(dir_v * 2.4)

	func _process(delta: float) -> void:
		_elapsed += delta
		for i: int in range(_shards.size()):
			_vels[i].y -= 8.0 * delta
			_shards[i].position += _vels[i] * delta
		if _elapsed >= 0.16:
			queue_free()
