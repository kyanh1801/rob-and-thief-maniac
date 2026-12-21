class_name NPCProjectile3D
extends Node3D

## Physical 3D projectile for Police Taser darts and SWAT Rifle bullets.
## Sweeps Jolt raycasts each physics step against Walls, Doors, Vehicles, and Players
## so shots can NEVER pass through cover, emit near-miss bullet_whiz SFX, and deliver
## exact shooter_origin coordinates for directional player damage indicators!

enum ProjectileKind {
	TASER_DART = 0,
	SWAT_RIFLE_BULLET = 1,
}

const LAYER_WORLD_WALL: int = 1 << 0
const LAYER_DOOR_BREAKABLE: int = 1 << 1
const LAYER_PLAYER_BODY: int = 1 << 2
const LAYER_VEHICLE_BODY: int = 1 << 6

const MASK_PROJECTILE_SWEEP: int = (
	LAYER_WORLD_WALL
	| LAYER_DOOR_BREAKABLE
	| LAYER_PLAYER_BODY
	| LAYER_VEHICLE_BODY
)
const MASK_OBSTACLE_ONLY: int = (
	LAYER_WORLD_WALL
	| LAYER_DOOR_BREAKABLE
	| LAYER_VEHICLE_BODY
)

signal projectile_hit_player(player: Node3D, hit_pos: Vector3)
signal projectile_blocked(blocker: Object, hit_pos: Vector3)

var kind: ProjectileKind = ProjectileKind.SWAT_RIFLE_BULLET
var direction: Vector3 = Vector3.FORWARD
var speed: float = 48.0
var max_range: float = 24.0
var damage: float = 22.0
var applies_taser_slow: bool = false
var taser_slow_ratio: float = 0.35
var taser_slow_duration: float = 1.5

var shooter_origin: Vector3 = Vector3.ZERO
var shooter_chest_pos: Vector3 = Vector3.INF
var shooter_node: Node3D = null
var excluded_rids: Array[RID] = []
var is_cosmetic_only: bool = false

var distance_traveled: float = 0.0
var has_impacted: bool = false
var hit_player_node: Node3D = null
var blocked_by_collider: Object = null

var _visual_built: bool = false
var _checked_muzzle_clearance: bool = false
var _whizzed_peers: Dictionary = {}


static func spawn_projectile(
	parent_container: Node,
	proj_kind: ProjectileKind,
	muzzle_pos: Vector3,
	aim_dir: Vector3,
	shooter: Node3D = null,
	chest_safety_pos: Vector3 = Vector3.INF,
	cosmetic_only: bool = false
) -> NPCProjectile3D:
	if parent_container == null:
		return null
	var proj := NPCProjectile3D.new()
	proj.top_level = true
	proj.configure(proj_kind, muzzle_pos, aim_dir, shooter, chest_safety_pos, cosmetic_only)
	parent_container.add_child(proj)
	if proj.is_inside_tree():
		proj.global_position = muzzle_pos
		var look_target: Vector3 = muzzle_pos + proj.direction
		if muzzle_pos.distance_squared_to(look_target) > 0.0001 and absf(proj.direction.dot(Vector3.UP)) < 0.99:
			proj.look_at(look_target, Vector3.UP)
	spawn_muzzle_flash(parent_container, muzzle_pos, proj_kind == ProjectileKind.TASER_DART)
	return proj


func configure(
	proj_kind: ProjectileKind,
	muzzle_pos: Vector3,
	aim_dir: Vector3,
	shooter: Node3D = null,
	chest_safety_pos: Vector3 = Vector3.INF,
	cosmetic_only: bool = false
) -> void:
	kind = proj_kind
	direction = aim_dir.normalized() if aim_dir.length_squared() > 0.0001 else Vector3.FORWARD
	position = muzzle_pos
	shooter_node = shooter
	is_cosmetic_only = cosmetic_only

	if shooter != null and is_instance_valid(shooter):
		shooter_origin = shooter.global_position if shooter.is_inside_tree() else shooter.position
		if shooter is CollisionObject3D:
			excluded_rids.append((shooter as CollisionObject3D).get_rid())
	else:
		shooter_origin = muzzle_pos

	shooter_chest_pos = chest_safety_pos

	if kind == ProjectileKind.TASER_DART:
		speed = 34.0
		max_range = 7.5
		damage = 16.0
		applies_taser_slow = true
		taser_slow_ratio = 0.35
		taser_slow_duration = 1.5
	else:
		speed = 48.0
		max_range = 24.0
		damage = 22.0
		applies_taser_slow = false


func _ready() -> void:
	add_to_group("npc_projectile")
	if not _visual_built:
		_build_projectile_visuals()


func _physics_process(delta: float) -> void:
	if has_impacted:
		return
	step_projectile(delta)


func step_projectile(delta: float) -> Dictionary:
	if has_impacted or delta <= 0.0:
		return {"impacted": has_impacted}
	if not is_inside_tree() or get_world_3d() == null:
		return {"impacted": false}

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return {"impacted": false}

	var from_pos: Vector3 = global_position

	# Guard against gun barrel clipping into an adjacent wall/door/van OR point-blank player on frame 0!
	if not _checked_muzzle_clearance:
		_checked_muzzle_clearance = true
		if shooter_chest_pos != Vector3.INF and shooter_chest_pos.distance_squared_to(from_pos) > 0.0004:
			var barrel_q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				shooter_chest_pos,
				from_pos,
				MASK_PROJECTILE_SWEEP
			)
			barrel_q.collide_with_areas = false
			barrel_q.collide_with_bodies = true
			barrel_q.exclude = excluded_rids
			var barrel_hit: Dictionary = space.intersect_ray(barrel_q)
			if not barrel_hit.is_empty():
				var b_pos: Vector3 = barrel_hit["position"] as Vector3
				var b_nrm: Vector3 = barrel_hit.get("normal", -direction) as Vector3
				var b_col: Object = barrel_hit.get("collider")
				if _is_player_collider(b_col):
					var pb_ply: Node3D = b_col as Node3D
					_on_hit_player(pb_ply, b_pos, b_nrm)
					return {"impacted": true, "hit_player": pb_ply, "position": b_pos}
				_on_hit_obstacle(b_col, b_pos, b_nrm)
				return {"impacted": true, "blocked": true, "collider": b_col, "position": b_pos}

	var remaining: float = max_range - distance_traveled
	var step_dist: float = minf(speed * delta, remaining)
	if step_dist <= 0.0001:
		has_impacted = true
		queue_free()
		return {"impacted": true, "expired": true}

	var to_pos: Vector3 = from_pos + direction * step_dist
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from_pos,
		to_pos,
		MASK_PROJECTILE_SWEEP
	)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.exclude = excluded_rids

	var hit: Dictionary = space.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"] as Vector3
		var hit_normal: Vector3 = hit.get("normal", -direction) as Vector3
		var collider: Object = hit.get("collider")

		if _is_player_collider(collider):
			var ply: Node3D = collider as Node3D
			_on_hit_player(ply, hit_pos, hit_normal)
			return {"impacted": true, "hit_player": ply, "position": hit_pos}
		else:
			_on_hit_obstacle(collider, hit_pos, hit_normal)
			return {"impacted": true, "blocked": true, "collider": collider, "position": hit_pos}

	_check_bullet_whiz_near_players(from_pos, to_pos, space)

	global_position = to_pos
	distance_traveled += step_dist
	if distance_traveled >= max_range - 0.001:
		has_impacted = true
		queue_free()
		return {"impacted": true, "expired": true}

	return {"impacted": false, "position": to_pos}


func _is_player_collider(collider: Object) -> bool:
	if collider == null or not (collider is Node3D):
		return false
	var n: Node = collider as Node
	if n.is_in_group("breakable_door") or n.is_in_group("team_van") or n.is_in_group("stealable_car"):
		return false
	if n.is_in_group("player") or n.is_in_group("players"):
		return true
	return (n is CharacterBody3D) and n.has_method("apply_damage") and not n.is_in_group("npc")


func _on_hit_player(player: Node3D, hit_pos: Vector3, hit_normal: Vector3) -> void:
	has_impacted = true
	hit_player_node = player
	var parent_fx: Node = get_parent() if get_parent() != null else get_tree().current_scene
	spawn_impact_spark(parent_fx, hit_pos, hit_normal, kind == ProjectileKind.TASER_DART)

	if not is_cosmetic_only and player != null and is_instance_valid(player):
		_deliver_damage_with_direction(player)
		if applies_taser_slow:
			_deliver_taser_slow(player)

	projectile_hit_player.emit(player, hit_pos)
	queue_free()


func _on_hit_obstacle(collider: Object, hit_pos: Vector3, hit_normal: Vector3) -> void:
	has_impacted = true
	blocked_by_collider = collider
	var parent_fx: Node = get_parent() if get_parent() != null else get_tree().current_scene
	spawn_impact_spark(parent_fx, hit_pos, hit_normal, kind == ProjectileKind.TASER_DART)
	var sfx_id: String = "taser_zap" if kind == ProjectileKind.TASER_DART else "armor_deflect"
	_play_sfx_3d(sfx_id, hit_pos, -6.5)
	projectile_blocked.emit(collider, hit_pos)
	queue_free()


func _deliver_damage_with_direction(player: Node3D) -> void:
	if player.has_method("apply_damage"):
		var argc: int = _get_method_arg_count(player, "apply_damage")
		if argc >= 3:
			player.call("apply_damage", damage, shooter_node, shooter_origin)
		elif argc == 2:
			player.call("apply_damage", damage, shooter_node)
		else:
			player.call("apply_damage", damage)
	elif player.has_method("take_damage"):
		player.call("take_damage", damage)


func _deliver_taser_slow(player: Node3D) -> void:
	if player.has_method("apply_movement_slow"):
		player.call("apply_movement_slow", taser_slow_ratio, taser_slow_duration)
	elif player.has_method("apply_taser_slow"):
		player.call("apply_taser_slow", taser_slow_ratio, taser_slow_duration)


func _check_bullet_whiz_near_players(seg_a: Vector3, seg_b: Vector3, space: PhysicsDirectSpaceState3D) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var ab: Vector3 = seg_b - seg_a
	var ab_len_sq: float = ab.length_squared()
	if ab_len_sq < 0.00001:
		return

	for g: String in ["players", "player"]:
		for n: Node in get_tree().get_nodes_in_group(g):
			if not (n is Node3D):
				continue
			var p: Node3D = n as Node3D
			var pid: int = int(p.get("peer_id")) if "peer_id" in p else p.get_instance_id()
			if _whizzed_peers.has(pid):
				continue
			var head_pos: Vector3 = p.global_position + Vector3(0.0, 1.48, 0.0)
			var t: float = clampf((head_pos - seg_a).dot(ab) / ab_len_sq, 0.0, 1.0)
			var closest: Vector3 = seg_a + ab * t
			var dist: float = closest.distance_to(head_pos)
			if dist <= 1.4 and dist > 0.05:
				var oq: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					closest,
					head_pos,
					MASK_OBSTACLE_ONLY
				)
				oq.collide_with_areas = false
				oq.collide_with_bodies = true
				if space.intersect_ray(oq).is_empty():
					_whizzed_peers[pid] = true
					_play_sfx_3d("bullet_whiz", closest, -3.5)


func _build_projectile_visuals() -> void:
	_visual_built = true
	if kind == ProjectileKind.TASER_DART:
		var dart_mat := StandardMaterial3D.new()
		dart_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dart_mat.albedo_color = Color(0.22, 0.96, 1.0, 1.0)

		var dart_head := MeshInstance3D.new()
		dart_head.name = "TaserDartCore"
		var dbox := BoxMesh.new()
		dbox.size = Vector3(0.055, 0.055, 0.20)
		dart_head.mesh = dbox
		dart_head.material_override = dart_mat
		add_child(dart_head)

		var trail_mat := StandardMaterial3D.new()
		trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		trail_mat.albedo_color = Color(0.30, 0.88, 1.0, 0.82)

		var trail := MeshInstance3D.new()
		trail.name = "TaserWireTrail"
		var tbox := BoxMesh.new()
		tbox.size = Vector3(0.02, 0.02, 1.05)
		trail.mesh = tbox
		trail.position = Vector3(0.0, 0.0, 0.58)
		trail.material_override = trail_mat
		add_child(trail)
	else:
		var core_mat := StandardMaterial3D.new()
		core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		core_mat.albedo_color = Color(1.0, 0.96, 0.76, 1.0)

		var core := MeshInstance3D.new()
		core.name = "BulletCore"
		var cbox := BoxMesh.new()
		cbox.size = Vector3(0.045, 0.045, 0.24)
		core.mesh = cbox
		core.material_override = core_mat
		add_child(core)

		var tracer_mat := StandardMaterial3D.new()
		tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tracer_mat.albedo_color = Color(1.0, 0.68, 0.16, 0.90)

		var tracer := MeshInstance3D.new()
		tracer.name = "BulletTracer"
		var tr_box := BoxMesh.new()
		tr_box.size = Vector3(0.026, 0.026, 1.35)
		tracer.mesh = tr_box
		tracer.position = Vector3(0.0, 0.0, 0.72)
		tracer.material_override = tracer_mat
		add_child(tracer)


static func spawn_muzzle_flash(parent_world: Node, world_pos: Vector3, is_taser: bool = false) -> void:
	if parent_world == null or not is_instance_valid(parent_world) or not parent_world.is_inside_tree():
		return
	var fx := _TransientAutoFreeFX.new()
	fx.top_level = true
	fx.lifetime = 0.07
	parent_world.add_child(fx)
	fx.global_position = world_pos

	var flash_col: Color = Color(0.25, 0.92, 1.0, 0.95) if is_taser else Color(1.0, 0.78, 0.24, 0.95)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = flash_col

	var puff := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.14, 0.14, 0.18) if not is_taser else Vector3(0.10, 0.10, 0.12)
	puff.mesh = box
	puff.material_override = mat
	fx.add_child(puff)

	var light := OmniLight3D.new()
	light.shadow_enabled = false
	light.light_color = flash_col
	light.light_energy = 1.6 if is_taser else 2.4
	light.omni_range = 2.6 if is_taser else 4.2
	light.distance_fade_enabled = true
	light.distance_fade_begin = 24.0
	light.distance_fade_length = 8.0
	fx.add_child(light)


static func spawn_impact_spark(parent_world: Node, hit_pos: Vector3, hit_normal: Vector3, is_taser: bool = false) -> void:
	if parent_world == null or not is_instance_valid(parent_world) or not parent_world.is_inside_tree():
		return
	var fx := _TransientAutoFreeFX.new()
	fx.top_level = true
	fx.lifetime = 0.16
	fx.expand_speed = 1.8
	parent_world.add_child(fx)
	var nrm: Vector3 = hit_normal.normalized() if hit_normal.length_squared() > 0.0004 else Vector3.UP
	fx.global_position = hit_pos + nrm * 0.03

	var spark_col: Color = Color(0.30, 0.95, 1.0, 0.95) if is_taser else Color(1.0, 0.76, 0.22, 0.95)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = spark_col

	var offsets: Array[Vector3] = [
		Vector3(0.05, 0.04, 0.0),
		Vector3(-0.05, 0.03, 0.03),
		Vector3(0.02, -0.04, -0.04),
	]
	for off: Vector3 in offsets:
		var shard := MeshInstance3D.new()
		var sbox := BoxMesh.new()
		sbox.size = Vector3(0.045, 0.045, 0.045)
		shard.mesh = sbox
		shard.position = off
		shard.material_override = mat
		fx.add_child(shard)


func _get_method_arg_count(obj: Object, method_name: String) -> int:
	var arity: Vector2i = NPCBrain3D.get_cached_method_arity(obj, method_name)
	return arity.y if arity.y >= 0 else 1


func _play_sfx_3d(sfx_id: String, pos: Vector3, vol_db: float = -3.0) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var sfx: Node = get_tree().root.get_node_or_null("SfxManager")
	if sfx != null and sfx.has_method("play_3d"):
		sfx.call("play_3d", sfx_id, pos, vol_db, 0.07, false)


class _TransientAutoFreeFX extends Node3D:
	var lifetime: float = 0.12
	var expand_speed: float = 0.0
	var _elapsed: float = 0.0

	func _process(delta: float) -> void:
		_elapsed += delta
		if expand_speed > 0.0:
			scale += Vector3.ONE * (expand_speed * delta)
		if _elapsed >= lifetime:
			queue_free()
