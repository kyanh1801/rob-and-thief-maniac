class_name MapArchBuilder
extends RefCounted

const LAYER_WORLD_WALL: int = 1 << 0

static var _tex_cache: Dictionary = {}


static func load_stylized_texture(tex_filename: String) -> Texture2D:
	if tex_filename.is_empty():
		return null
	if _tex_cache.has(tex_filename):
		return _tex_cache[tex_filename] as Texture2D

	var res_path: String = tex_filename if tex_filename.begins_with("res://") else ("res://assets/textures/%s" % tex_filename)
	if ResourceLoader.exists(res_path):
		var loaded: Resource = load(res_path)
		if loaded is Texture2D:
			_tex_cache[tex_filename] = loaded
			return loaded as Texture2D

	if FileAccess.file_exists(res_path):
		var global_p: String = ProjectSettings.globalize_path(res_path)
		var img: Image = Image.load_from_file(global_p)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			var itex: ImageTexture = ImageTexture.create_from_image(img)
			if itex != null:
				_tex_cache[tex_filename] = itex
				return itex

	return null


static func make_flat_mat(
	albedo: Color,
	roughness: float = 0.86,
	metallic: float = 0.05,
	emission: Color = Color(0.0, 0.0, 0.0, 1.0),
	emission_energy: float = 1.0
) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = roughness
	mat.metallic = metallic
	if emission.r > 0.001 or emission.g > 0.001 or emission.b > 0.001:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emission_energy
	return mat


static func make_textured_mat(
	tex_filename: String,
	albedo_tint: Color = Color(1.0, 1.0, 1.0, 1.0),
	uv_scale: float = 0.42,
	roughness: float = 0.86,
	metallic: float = 0.04,
	emission: Color = Color(0.0, 0.0, 0.0, 1.0),
	emission_energy: float = 1.0
) -> StandardMaterial3D:
	var mat: StandardMaterial3D = make_flat_mat(albedo_tint, roughness, metallic, emission, emission_energy)
	var tex: Texture2D = load_stylized_texture(tex_filename)
	if tex != null:
		mat.albedo_texture = tex
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_triplanar_sharpness = 4.0
		mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return mat


static func add_static_box(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	size: Vector3,
	mat: Material,
	collidable: bool = true,
	blocks_nav: bool = true
) -> Node3D:
	if collidable:
		var body: StaticBody3D = StaticBody3D.new()
		body.name = node_name
		body.position = pos
		body.collision_layer = LAYER_WORLD_WALL
		body.collision_mask = 0
		if blocks_nav and size.y >= 0.45 and (pos.y - size.y * 0.5) < 1.5 and (pos.y + size.y * 0.5) > 0.3:
			body.add_to_group("nav_wall_obstacle")
			body.set_meta("nav_box_size", size)

		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		body.add_child(cs)

		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "MeshInstance3D"
		var bm: BoxMesh = BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		body.add_child(mi)

		parent.add_child(body)
		return body

	var mesh_only: MeshInstance3D = MeshInstance3D.new()
	mesh_only.name = node_name
	mesh_only.position = pos
	var bm2: BoxMesh = BoxMesh.new()
	bm2.size = size
	mesh_only.mesh = bm2
	mesh_only.material_override = mat
	parent.add_child(mesh_only)
	return mesh_only


## Adds a pitched triangular gable roof (`PrismMesh`) with overhanging eaves, ridge cap, and optional brick chimney!
static func add_pitched_gable_roof(
	parent: Node3D,
	prefix: String,
	base_y: float,
	span_x: float,
	ridge_h: float,
	span_z: float,
	roof_mat: Material,
	trim_mat: Material,
	chimney_mat: Material = null,
	chimney_local_xz: Vector2 = Vector2.ZERO
) -> Node3D:
	var roof_root: Node3D = Node3D.new()
	roof_root.name = "%s_GableRoof" % prefix
	roof_root.position = Vector3(0.0, base_y, 0.0)
	parent.add_child(roof_root)

	var prism_mi: MeshInstance3D = MeshInstance3D.new()
	prism_mi.name = "RoofPrism"
	var pm: PrismMesh = PrismMesh.new()
	pm.left_to_right = 0.5
	pm.size = Vector3(span_x, ridge_h, span_z)
	prism_mi.mesh = pm
	prism_mi.position = Vector3(0.0, ridge_h * 0.5, 0.0)
	prism_mi.material_override = roof_mat
	roof_root.add_child(prism_mi)

	# Overhanging eave fascia & ridge beam
	add_static_box(roof_root, "EaveLeft", Vector3(-span_x * 0.5, 0.06, 0.0), Vector3(0.18, 0.16, span_z + 0.16), trim_mat, false)
	add_static_box(roof_root, "EaveRight", Vector3(span_x * 0.5, 0.06, 0.0), Vector3(0.18, 0.16, span_z + 0.16), trim_mat, false)
	add_static_box(roof_root, "RidgeCap", Vector3(0.0, ridge_h + 0.02, 0.0), Vector3(0.28, 0.14, span_z + 0.18), trim_mat, false)

	if chimney_mat != null:
		var ch_h: float = ridge_h + 0.85
		add_static_box(
			roof_root,
			"ChimneyStack",
			Vector3(chimney_local_xz.x, ch_h * 0.5, chimney_local_xz.y),
			Vector3(0.78, ch_h, 0.78),
			chimney_mat,
			false
		)
		add_static_box(
			roof_root,
			"ChimneyCrown",
			Vector3(chimney_local_xz.x, ch_h + 0.07, chimney_local_xz.y),
			Vector3(0.94, 0.14, 0.94),
			trim_mat,
			false
		)

	return roof_root


## Non-colliding window frame jambs, header lintel, and exterior sill ledge (preserves 100% crouch traversal!).
static func add_window_frame_trim_x(
	parent: Node3D,
	prefix: String,
	center_base_pos: Vector3,
	win_offset_x: float,
	win_w: float,
	sill_h: float,
	win_h: float,
	thick: float,
	trim_mat: Material
) -> void:
	var frame_d: float = thick + 0.08
	var jamb_w: float = 0.08
	var cx: float = center_base_pos.x + win_offset_x
	var cz: float = center_base_pos.z
	var mid_y: float = center_base_pos.y + sill_h + win_h * 0.5
	add_static_box(parent, "%s_TrimL" % prefix, Vector3(cx - win_w * 0.5 - jamb_w * 0.5, mid_y, cz), Vector3(jamb_w, win_h + 0.14, frame_d), trim_mat, false)
	add_static_box(parent, "%s_TrimR" % prefix, Vector3(cx + win_w * 0.5 + jamb_w * 0.5, mid_y, cz), Vector3(jamb_w, win_h + 0.14, frame_d), trim_mat, false)
	add_static_box(parent, "%s_TrimTop" % prefix, Vector3(cx, center_base_pos.y + sill_h + win_h + 0.06, cz), Vector3(win_w + 0.28, 0.10, frame_d + 0.04), trim_mat, false)
	add_static_box(parent, "%s_SillLedge" % prefix, Vector3(cx, center_base_pos.y + maxf(sill_h - 0.03, 0.04), cz), Vector3(win_w + 0.24, 0.06, frame_d + 0.08), trim_mat, false)


## Non-colliding doorway casing jambs, header lintel, and light-sealing rabbet stop along a Z-axis wall.
static func add_door_frame_trim_z(
	parent: Node3D,
	prefix: String,
	center_base_pos: Vector3,
	door_offset_z: float,
	door_w: float,
	door_h: float,
	thick: float,
	trim_mat: Material
) -> void:
	var frame_d: float = thick + 0.08
	var jamb_w: float = 0.09
	var rabbet_w: float = 0.036
	var cx: float = center_base_pos.x
	var cz: float = center_base_pos.z + door_offset_z
	add_static_box(parent, "%s_JambA" % prefix, Vector3(cx, door_h * 0.5, cz - door_w * 0.5 - jamb_w * 0.5), Vector3(frame_d, door_h + 0.08, jamb_w), trim_mat, false)
	add_static_box(parent, "%s_JambB" % prefix, Vector3(cx, door_h * 0.5, cz + door_w * 0.5 + jamb_w * 0.5), Vector3(frame_d, door_h + 0.08, jamb_w), trim_mat, false)
	add_static_box(parent, "%s_HeaderTrim" % prefix, Vector3(cx, door_h + 0.07, cz), Vector3(frame_d + 0.04, 0.12, door_w + 0.28), trim_mat, false)
	add_static_box(parent, "%s_RabbetA" % prefix, Vector3(cx, door_h * 0.5, cz - door_w * 0.5 + rabbet_w * 0.35), Vector3(thick + 0.02, door_h + 0.02, rabbet_w), trim_mat, false)
	add_static_box(parent, "%s_RabbetB" % prefix, Vector3(cx, door_h * 0.5, cz + door_w * 0.5 - rabbet_w * 0.35), Vector3(thick + 0.02, door_h + 0.02, rabbet_w), trim_mat, false)
	add_static_box(parent, "%s_RabbetTop" % prefix, Vector3(cx, door_h - rabbet_w * 0.35, cz), Vector3(thick + 0.02, rabbet_w, door_w + 0.04), trim_mat, false)


## Non-colliding doorway casing jambs, header lintel, and light-sealing rabbet stop along an X-axis wall.
static func add_door_frame_trim_x(
	parent: Node3D,
	prefix: String,
	center_base_pos: Vector3,
	door_offset_x: float,
	door_w: float,
	door_h: float,
	thick: float,
	trim_mat: Material
) -> void:
	var frame_d: float = thick + 0.08
	var jamb_w: float = 0.09
	var rabbet_w: float = 0.036
	var cx: float = center_base_pos.x + door_offset_x
	var cz: float = center_base_pos.z
	add_static_box(parent, "%s_JambL" % prefix, Vector3(cx - door_w * 0.5 - jamb_w * 0.5, door_h * 0.5, cz), Vector3(jamb_w, door_h + 0.08, frame_d), trim_mat, false)
	add_static_box(parent, "%s_JambR" % prefix, Vector3(cx + door_w * 0.5 + jamb_w * 0.5, door_h * 0.5, cz), Vector3(jamb_w, door_h + 0.08, frame_d), trim_mat, false)
	add_static_box(parent, "%s_HeaderTrim" % prefix, Vector3(cx, door_h + 0.07, cz), Vector3(door_w + 0.28, 0.12, frame_d + 0.04), trim_mat, false)
	add_static_box(parent, "%s_RabbetL" % prefix, Vector3(cx - door_w * 0.5 + rabbet_w * 0.35, door_h * 0.5, cz), Vector3(rabbet_w, door_h + 0.02, thick + 0.02), trim_mat, false)
	add_static_box(parent, "%s_RabbetR" % prefix, Vector3(cx + door_w * 0.5 - rabbet_w * 0.35, door_h * 0.5, cz), Vector3(rabbet_w, door_h + 0.02, thick + 0.02), trim_mat, false)
	add_static_box(parent, "%s_RabbetTop" % prefix, Vector3(cx, door_h - rabbet_w * 0.35, cz), Vector3(door_w + 0.04, rabbet_w, thick + 0.02), trim_mat, false)


## Adds a gentle climbable sill ramp on both sides of a window sill so a crouched
## player (1.05m capsule) smoothly crouch-walks right through broken/cut windows!
static func add_window_walk_ramps_x(parent: Node3D, prefix: String, win_base_pos: Vector3, win_w: float, sill_h: float, mat: Material) -> void:
	for side: int in [-1, 1]:
		var ramp: StaticBody3D = StaticBody3D.new()
		ramp.name = "%s_StepRamp_%s" % [prefix, "In" if side < 0 else "Out"]
		ramp.position = win_base_pos + Vector3(0.0, sill_h * 0.5 - 0.09, float(side) * 0.44)
		ramp.rotation_degrees.x = 19.0 * float(side)
		ramp.collision_layer = LAYER_WORLD_WALL
		ramp.collision_mask = 0

		var cs: CollisionShape3D = CollisionShape3D.new()
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(win_w - 0.04, 0.16, 0.96)
		cs.shape = box
		ramp.add_child(cs)

		var mi: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(win_w - 0.04, 0.14, 0.92)
		mi.mesh = bm
		mi.material_override = mat
		ramp.add_child(mi)
		parent.add_child(ramp)


static func add_wall_with_doorway_x(
	parent: Node3D,
	prefix: String,
	center_base_pos: Vector3,
	length_x: float,
	wall_h: float,
	thick: float,
	door_offset_x: float,
	door_w: float,
	door_h: float,
	mat: Material
) -> void:
	var half_len: float = length_x * 0.5
	var left_edge: float = -half_len
	var right_edge: float = half_len
	var door_left: float = door_offset_x - door_w * 0.5
	var door_right: float = door_offset_x + door_w * 0.5

	var left_w: float = door_left - left_edge
	if left_w > 0.05:
		add_static_box(
			parent,
			"%s_Left" % prefix,
			center_base_pos + Vector3(left_edge + left_w * 0.5, wall_h * 0.5, 0.0),
			Vector3(left_w, wall_h, thick),
			mat
		)

	var right_w: float = right_edge - door_right
	if right_w > 0.05:
		add_static_box(
			parent,
			"%s_Right" % prefix,
			center_base_pos + Vector3(door_right + right_w * 0.5, wall_h * 0.5, 0.0),
			Vector3(right_w, wall_h, thick),
			mat
		)

	var lintel_h: float = wall_h - door_h
	if lintel_h > 0.05:
		add_static_box(
			parent,
			"%s_Lintel" % prefix,
			center_base_pos + Vector3(door_offset_x, door_h + lintel_h * 0.5, 0.0),
			Vector3(door_w, lintel_h, thick),
			mat,
			true,
			false
		)


static func add_wall_with_doorway_z(
	parent: Node3D,
	prefix: String,
	center_base_pos: Vector3,
	length_z: float,
	wall_h: float,
	thick: float,
	door_offset_z: float,
	door_w: float,
	door_h: float,
	mat: Material
) -> void:
	var half_len: float = length_z * 0.5
	var back_edge: float = -half_len
	var front_edge: float = half_len
	var door_min: float = door_offset_z - door_w * 0.5
	var door_max: float = door_offset_z + door_w * 0.5

	var seg1: float = door_min - back_edge
	if seg1 > 0.05:
		add_static_box(
			parent,
			"%s_SegA" % prefix,
			center_base_pos + Vector3(0.0, wall_h * 0.5, back_edge + seg1 * 0.5),
			Vector3(thick, wall_h, seg1),
			mat
		)

	var seg2: float = front_edge - door_max
	if seg2 > 0.05:
		add_static_box(
			parent,
			"%s_SegB" % prefix,
			center_base_pos + Vector3(0.0, wall_h * 0.5, door_max + seg2 * 0.5),
			Vector3(thick, wall_h, seg2),
			mat
		)

	var lintel_h: float = wall_h - door_h
	if lintel_h > 0.05:
		add_static_box(
			parent,
			"%s_Lintel" % prefix,
			center_base_pos + Vector3(0.0, door_h + lintel_h * 0.5, door_offset_z),
			Vector3(thick, lintel_h, door_w),
			mat,
			true,
			false
		)


static func add_wall_with_window_x(
	parent: Node3D,
	prefix: String,
	center_base_pos: Vector3,
	length_x: float,
	wall_h: float,
	thick: float,
	win_offset_x: float,
	win_w: float,
	sill_h: float,
	win_h: float,
	mat: Material
) -> void:
	var half_len: float = length_x * 0.5
	var left_edge: float = -half_len
	var right_edge: float = half_len
	var w_min: float = win_offset_x - win_w * 0.5
	var w_max: float = win_offset_x + win_w * 0.5

	var seg_l: float = w_min - left_edge
	if seg_l > 0.05:
		add_static_box(
			parent,
			"%s_SideL" % prefix,
			center_base_pos + Vector3(left_edge + seg_l * 0.5, wall_h * 0.5, 0.0),
			Vector3(seg_l, wall_h, thick),
			mat
		)

	var seg_r: float = right_edge - w_max
	if seg_r > 0.05:
		add_static_box(
			parent,
			"%s_SideR" % prefix,
			center_base_pos + Vector3(w_max + seg_r * 0.5, wall_h * 0.5, 0.0),
			Vector3(seg_r, wall_h, thick),
			mat
		)

	if sill_h > 0.05:
		add_static_box(
			parent,
			"%s_Sill" % prefix,
			center_base_pos + Vector3(win_offset_x, sill_h * 0.5, 0.0),
			Vector3(win_w, sill_h, thick),
			mat,
			true,
			true
		)

	var top_h: float = wall_h - (sill_h + win_h)
	if top_h > 0.05:
		add_static_box(
			parent,
			"%s_Header" % prefix,
			center_base_pos + Vector3(win_offset_x, sill_h + win_h + top_h * 0.5, 0.0),
			Vector3(win_w, top_h, thick),
			mat,
			true,
			false
		)

	add_window_walk_ramps_x(parent, prefix, center_base_pos + Vector3(win_offset_x, 0.0, 0.0), win_w, sill_h, mat)


## Spawns a solid StaticBody3D furniture prop using `.glb` model with stylized multi-part fallback mesh.
static func add_furniture_prop(
	parent: Node3D,
	node_name: String,
	base_pos: Vector3,
	rot_y_deg: float,
	glb_path: String,
	collider_size: Vector3,
	fallback_color: Color
) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = base_pos
	body.rotation_degrees.y = rot_y_deg
	body.collision_layer = LAYER_WORLD_WALL
	body.collision_mask = 0
	body.add_to_group("nav_wall_obstacle")
	body.set_meta("nav_box_size", collider_size)

	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var box: BoxShape3D = BoxShape3D.new()
	box.size = collider_size
	cs.shape = box
	cs.position = Vector3(0.0, collider_size.y * 0.5, 0.0)
	body.add_child(cs)

	var loaded_glb: Node3D = _try_instantiate_glb(glb_path)
	if loaded_glb != null:
		loaded_glb.name = "PropGLB"
		body.add_child(loaded_glb)
	else:
		_build_procedural_prop_fallback(body, glb_path, collider_size, fallback_color)

	parent.add_child(body)
	return body


## Spawns landscaping/scenic `.glb` props (trees, mailboxes, trash bins, lamps) with optional trunk/body collision.
static func add_scenic_prop(
	parent: Node3D,
	node_name: String,
	base_pos: Vector3,
	rot_y_deg: float,
	glb_path: String,
	collider_size: Vector3,
	fallback_color: Color = Color(0.22, 0.48, 0.26),
	collidable: bool = true,
	blocks_nav: bool = false,
	uniform_scale: float = 1.0
) -> Node3D:
	if collidable:
		var body: StaticBody3D = StaticBody3D.new()
		body.name = node_name
		body.position = base_pos
		body.rotation_degrees.y = rot_y_deg
		body.collision_layer = LAYER_WORLD_WALL
		body.collision_mask = 0
		if blocks_nav:
			body.add_to_group("nav_wall_obstacle")
			body.set_meta("nav_box_size", collider_size)

		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var box: BoxShape3D = BoxShape3D.new()
		box.size = collider_size
		cs.shape = box
		cs.position = Vector3(0.0, collider_size.y * 0.5, 0.0)
		body.add_child(cs)

		var glb_inst: Node3D = _try_instantiate_glb(glb_path)
		if glb_inst != null:
			glb_inst.name = "PropGLB"
			glb_inst.scale = Vector3.ONE * uniform_scale
			body.add_child(glb_inst)
		else:
			_build_procedural_prop_fallback(body, glb_path, collider_size * uniform_scale, fallback_color)

		parent.add_child(body)
		return body

	var holder: Node3D = Node3D.new()
	holder.name = node_name
	holder.position = base_pos
	holder.rotation_degrees.y = rot_y_deg
	var glb_vis: Node3D = _try_instantiate_glb(glb_path)
	if glb_vis != null:
		glb_vis.name = "PropGLB"
		glb_vis.scale = Vector3.ONE * uniform_scale
		holder.add_child(glb_vis)
	else:
		_build_procedural_prop_fallback(holder, glb_path, collider_size * uniform_scale, fallback_color)
	parent.add_child(holder)
	return holder


static func _try_instantiate_glb(glb_path: String) -> Node3D:
	if glb_path.is_empty():
		return null
	if ResourceLoader.exists(glb_path):
		var res: Resource = load(glb_path)
		if res is PackedScene:
			var inst: Node = (res as PackedScene).instantiate()
			if inst is Node3D:
				return inst as Node3D
	return null


static func _build_procedural_prop_fallback(parent: Node3D, glb_path: String, csize: Vector3, base_col: Color) -> void:
	var root_f: Node3D = Node3D.new()
	root_f.name = "FallbackPropVisual"
	parent.add_child(root_f)

	if glb_path.ends_with("pine_tree.glb"):
		var trunk_mat: StandardMaterial3D = make_textured_mat("wood_planks.png", Color(0.36, 0.24, 0.14), 0.8, 0.92, 0.0)
		var leaf_mat: StandardMaterial3D = make_flat_mat(Color(0.14, 0.36, 0.20), 0.88, 0.02)
		var cyl_mi: MeshInstance3D = MeshInstance3D.new()
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 0.16
		cyl.bottom_radius = 0.24
		cyl.height = 1.6
		cyl.radial_segments = 7
		cyl_mi.mesh = cyl
		cyl_mi.position = Vector3(0.0, 0.8, 0.0)
		cyl_mi.material_override = trunk_mat
		root_f.add_child(cyl_mi)
		for tier: int in range(3):
			var cone_mi: MeshInstance3D = MeshInstance3D.new()
			var cone: CylinderMesh = CylinderMesh.new()
			cone.top_radius = 0.04
			cone.bottom_radius = 1.45 - float(tier) * 0.34
			cone.height = 1.55
			cone.radial_segments = 7
			cone_mi.mesh = cone
			cone_mi.position = Vector3(0.0, 1.85 + float(tier) * 1.05, 0.0)
			cone_mi.material_override = leaf_mat
			root_f.add_child(cone_mi)
		return

	if glb_path.ends_with("oak_tree.glb"):
		var trunk_mat2: StandardMaterial3D = make_textured_mat("wood_planks.png", Color(0.40, 0.27, 0.16), 0.8, 0.92, 0.0)
		var canopy_mat: StandardMaterial3D = make_flat_mat(Color(0.20, 0.44, 0.22), 0.86, 0.02)
		var tr_mi: MeshInstance3D = MeshInstance3D.new()
		var tr_cyl: CylinderMesh = CylinderMesh.new()
		tr_cyl.top_radius = 0.18
		tr_cyl.bottom_radius = 0.28
		tr_cyl.height = 2.0
		tr_cyl.radial_segments = 7
		tr_mi.mesh = tr_cyl
		tr_mi.position = Vector3(0.0, 1.0, 0.0)
		tr_mi.material_override = trunk_mat2
		root_f.add_child(tr_mi)
		for puff_off: Vector3 in [Vector3(0.0, 2.8, 0.0), Vector3(-0.55, 2.45, 0.35), Vector3(0.55, 2.5, -0.3)]:
			var sp_mi: MeshInstance3D = MeshInstance3D.new()
			var sp: SphereMesh = SphereMesh.new()
			sp.radius = 1.05
			sp.height = 1.85
			sp.radial_segments = 8
			sp.rings = 5
			sp_mi.mesh = sp
			sp_mi.position = puff_off
			sp_mi.material_override = canopy_mat
			root_f.add_child(sp_mi)
		return

	if glb_path.ends_with("sofa_couch.glb"):
		var fab_mat: StandardMaterial3D = make_textured_mat("fabric_rug.png", base_col, 1.2, 0.90, 0.02)
		add_static_box(root_f, "Seat", Vector3(0.0, 0.24, 0.04), Vector3(csize.x, 0.36, csize.z * 0.82), fab_mat, false)
		add_static_box(root_f, "Backrest", Vector3(0.0, 0.56, -csize.z * 0.34), Vector3(csize.x, 0.58, 0.22), fab_mat, false)
		add_static_box(root_f, "ArmL", Vector3(-csize.x * 0.44, 0.40, 0.0), Vector3(0.18, 0.46, csize.z * 0.86), fab_mat, false)
		add_static_box(root_f, "ArmR", Vector3(csize.x * 0.44, 0.40, 0.0), Vector3(0.18, 0.46, csize.z * 0.86), fab_mat, false)
		return

	if glb_path.ends_with("floor_lamp.glb"):
		var stand_mat: StandardMaterial3D = make_flat_mat(Color(0.22, 0.20, 0.18), 0.45, 0.72)
		var shade_mat: StandardMaterial3D = make_flat_mat(Color(1.0, 0.88, 0.64), 0.55, 0.05, Color(0.95, 0.74, 0.38), 1.4)
		add_static_box(root_f, "Base", Vector3(0.0, 0.03, 0.0), Vector3(0.34, 0.06, 0.34), stand_mat, false)
		add_static_box(root_f, "Stem", Vector3(0.0, 0.78, 0.0), Vector3(0.06, 1.48, 0.06), stand_mat, false)
		var sh_mi: MeshInstance3D = MeshInstance3D.new()
		var sh_cyl: CylinderMesh = CylinderMesh.new()
		sh_cyl.top_radius = 0.16
		sh_cyl.bottom_radius = 0.28
		sh_cyl.height = 0.34
		sh_cyl.radial_segments = 10
		sh_mi.mesh = sh_cyl
		sh_mi.position = Vector3(0.0, 1.52, 0.0)
		sh_mi.material_override = shade_mat
		root_f.add_child(sh_mi)
		return

	var fallback_mat: StandardMaterial3D = make_textured_mat("wood_planks.png", base_col, 0.75, 0.82, 0.08)
	add_static_box(root_f, "Body", Vector3(0.0, csize.y * 0.5, 0.0), csize, fallback_mat, false)


static func add_framed_wall_art(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	rot_y_deg: float,
	size_wh: Vector2,
	canvas_color: Color,
	accent_color: Color
) -> Node3D:
	var art: Node3D = Node3D.new()
	art.name = node_name
	art.position = pos
	art.rotation_degrees.y = rot_y_deg
	parent.add_child(art)

	var frame_mat: StandardMaterial3D = make_textured_mat("wood_planks.png", Color(0.32, 0.21, 0.13), 1.2, 0.75, 0.08)
	var canvas_mat: StandardMaterial3D = make_flat_mat(canvas_color, 0.85, 0.02)
	var accent_mat: StandardMaterial3D = make_flat_mat(accent_color, 0.75, 0.05)

	add_static_box(art, "FrameBack", Vector3.ZERO, Vector3(size_wh.x, size_wh.y, 0.04), frame_mat, false)
	add_static_box(art, "Canvas", Vector3(0.0, 0.0, 0.016), Vector3(size_wh.x - 0.12, size_wh.y - 0.12, 0.02), canvas_mat, false)
	add_static_box(art, "ArtAccent", Vector3(0.0, -size_wh.y * 0.14, 0.024), Vector3(size_wh.x - 0.18, size_wh.y * 0.28, 0.015), accent_mat, false)
	return art


static func add_hanging_industrial_lamp(
	parent: Node3D,
	node_name: String,
	ceiling_pos: Vector3,
	drop_len: float = 1.2,
	light_color: Color = Color(1.0, 0.90, 0.72),
	spot_energy: float = 2.1,
	spot_range: float = 13.5,
	spot_angle: float = 52.0
) -> Node3D:
	var fixture: Node3D = Node3D.new()
	fixture.name = node_name
	fixture.position = ceiling_pos
	parent.add_child(fixture)

	var metal_mat: StandardMaterial3D = make_flat_mat(Color(0.16, 0.18, 0.22), 0.48, 0.72)
	var bulb_mat: StandardMaterial3D = make_flat_mat(light_color, 0.2, 0.05, light_color, 2.6)

	add_static_box(fixture, "Cord", Vector3(0.0, -drop_len * 0.5, 0.0), Vector3(0.04, drop_len, 0.04), metal_mat, false)

	var shade_mi: MeshInstance3D = MeshInstance3D.new()
	shade_mi.name = "MetalShade"
	var shade_cyl: CylinderMesh = CylinderMesh.new()
	shade_cyl.top_radius = 0.12
	shade_cyl.bottom_radius = 0.42
	shade_cyl.height = 0.26
	shade_cyl.radial_segments = 10
	shade_mi.mesh = shade_cyl
	shade_mi.position = Vector3(0.0, -drop_len, 0.0)
	shade_mi.material_override = metal_mat
	fixture.add_child(shade_mi)

	add_static_box(fixture, "WarmBulb", Vector3(0.0, -drop_len - 0.10, 0.0), Vector3(0.22, 0.10, 0.22), bulb_mat, false)

	var spot: SpotLight3D = SpotLight3D.new()
	spot.name = "PoolSpotLight"
	spot.position = Vector3(0.0, -drop_len - 0.12, 0.0)
	spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spot.light_color = light_color
	spot.light_energy = spot_energy
	spot.spot_range = spot_range
	spot.spot_angle = spot_angle
	spot.spot_attenuation = 1.15
	spot.shadow_enabled = false
	fixture.add_child(spot)

	var fill: OmniLight3D = OmniLight3D.new()
	fill.name = "BounceFill"
	fill.position = Vector3(0.0, -drop_len - 0.78, 0.0)
	fill.light_color = light_color
	fill.light_energy = spot_energy * 0.14
	fill.omni_range = spot_range * 0.50
	fill.omni_attenuation = 1.45
	fixture.add_child(fill)

	return fixture


## Mounted flat non-billboard architectural fascia plaque (never floats in air, zero emojis).
static func add_architectural_wall_plaque(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	rot_y_deg: float,
	plate_size: Vector2,
	stencil_text: String,
	text_color: Color = Color(0.88, 0.94, 1.0, 1.0),
	pixel_size: float = 0.0052
) -> Node3D:
	var plaque: Node3D = Node3D.new()
	plaque.name = node_name
	plaque.position = pos
	plaque.rotation_degrees.y = rot_y_deg
	parent.add_child(plaque)

	var plate_mat: StandardMaterial3D = make_flat_mat(Color(0.10, 0.13, 0.18), 0.55, 0.65)
	var border_mat: StandardMaterial3D = make_flat_mat(text_color.darkened(0.25), 0.35, 0.45, text_color, 0.85)
	add_static_box(plaque, "PlaqueBacking", Vector3.ZERO, Vector3(plate_size.x, plate_size.y, 0.06), plate_mat, false)
	add_static_box(plaque, "PlaqueAccentBar", Vector3(0.0, -plate_size.y * 0.42, 0.035), Vector3(plate_size.x - 0.12, 0.05, 0.02), border_mat, false)

	var lbl: Label3D = Label3D.new()
	lbl.name = "StencilText"
	lbl.position = Vector3(0.0, 0.03, 0.042)
	lbl.text = stencil_text
	lbl.modulate = text_color
	lbl.outline_modulate = Color(0.02, 0.04, 0.08, 0.95)
	lbl.outline_size = 6
	lbl.font_size = 36
	lbl.pixel_size = pixel_size
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	plaque.add_child(lbl)

	return plaque


static func add_street_lamp(parent: Node3D, node_name: String, pos: Vector3, light_color: Color = Color(1.0, 0.86, 0.62)) -> Node3D:
	var root_n: Node3D = Node3D.new()
	root_n.name = node_name
	root_n.position = pos
	parent.add_child(root_n)

	var pole_mat: StandardMaterial3D = make_flat_mat(Color(0.18, 0.21, 0.26), 0.48, 0.72)
	var base_mat: StandardMaterial3D = make_textured_mat("concrete_floor.png", Color(0.32, 0.35, 0.40), 0.8, 0.88, 0.05)
	add_static_box(root_n, "Pedestal", Vector3(0.0, 0.22, 0.0), Vector3(0.36, 0.44, 0.36), base_mat, true)
	add_static_box(root_n, "Pole", Vector3(0.0, 2.5, 0.0), Vector3(0.15, 4.6, 0.15), pole_mat, true)
	var arm_dir: float = -1.0 if pos.x > 0.0 else 1.0
	add_static_box(root_n, "MastArm", Vector3(arm_dir * 0.42, 4.78, 0.0), Vector3(0.95, 0.10, 0.12), pole_mat, false)

	var bulb_mat: StandardMaterial3D = make_flat_mat(light_color, 0.2, 0.1, light_color, 2.2)
	add_static_box(root_n, "BulbHead", Vector3(arm_dir * 0.78, 4.70, 0.0), Vector3(0.46, 0.16, 0.34), bulb_mat, false)

	var spot: SpotLight3D = SpotLight3D.new()
	spot.name = "StreetPoolSpot"
	spot.position = Vector3(arm_dir * 0.78, 4.62, 0.0)
	spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spot.light_color = light_color
	spot.light_energy = 2.0
	spot.spot_range = 15.0
	spot.spot_angle = 58.0
	root_n.add_child(spot)

	var omni: OmniLight3D = OmniLight3D.new()
	omni.name = "LampLight"
	omni.position = Vector3(arm_dir * 0.65, 4.3, 0.0)
	omni.light_color = light_color
	omni.light_energy = 0.85
	omni.omni_range = 12.5
	root_n.add_child(omni)

	# Subtle warm volumetric light-shaft cone halo under streetlamp (Fresnel + camera near-fade shader -> 0 hard clipping!)
	var halo_mi: MeshInstance3D = MeshInstance3D.new()
	halo_mi.name = "VolumetricLampHalo"
	var halo_cyl: CylinderMesh = CylinderMesh.new()
	halo_cyl.top_radius = 0.22
	halo_cyl.bottom_radius = 2.65
	halo_cyl.height = 4.55
	halo_cyl.radial_segments = 32
	halo_cyl.rings = 4
	halo_cyl.cap_top = false
	halo_cyl.cap_bottom = false
	halo_mi.mesh = halo_cyl
	halo_mi.position = Vector3(arm_dir * 0.78, 2.36, 0.0)
	halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo_mi.material_override = make_volumetric_beam_material(light_color)
	root_n.add_child(halo_mi)
	return root_n


static var _volumetric_beam_shader_cache: Shader = null


static func make_volumetric_beam_material(light_color: Color = Color(1.0, 0.86, 0.62)) -> ShaderMaterial:
	var sh: Shader = _volumetric_beam_shader_cache
	if sh == null:
		var beam_path: String = "res://assets/shaders/volumetric_beam.gdshader"
		if ResourceLoader.exists(beam_path):
			sh = load(beam_path) as Shader
			_volumetric_beam_shader_cache = sh
		elif FileAccess.file_exists(beam_path):
			var code_disk: String = FileAccess.get_file_as_string(beam_path)
			if not code_disk.is_empty():
				sh = Shader.new()
				sh.code = code_disk
				_volumetric_beam_shader_cache = sh

	if sh == null:
		sh = Shader.new()
		sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
uniform vec4 beam_color : source_color = vec4(1.0, 0.86, 0.62, 0.085);
void fragment() {
	float fresnel = pow(clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.85);
	float cam_fade = smoothstep(0.65, 2.35, length(VERTEX));
	float v_fade = smoothstep(0.0, 0.14, UV.y) * (1.0 - smoothstep(0.18, 1.0, UV.y));
	ALBEDO = beam_color.rgb;
	ALPHA = beam_color.a * fresnel * cam_fade * v_fade;
}
"""

	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = sh
	for u_info: Dictionary in sh.get_shader_uniform_list():
		var u_name: String = str(u_info.get("name", ""))
		if u_name in ["beam_color", "light_color", "halo_color", "tint_color"]:
			var cur_v: Variant = smat.get_shader_parameter(u_name)
			var alpha_keep: float = (cur_v as Color).a if (cur_v is Color and (cur_v as Color).a > 0.001) else 0.085
			smat.set_shader_parameter(u_name, Color(light_color.r, light_color.g, light_color.b, alpha_keep))
	return smat


static var _grass_mesh_cache: Mesh = null
static var _grass_mat_cache: Material = null


static func _get_or_build_grass_mesh_and_mat() -> Dictionary:
	if _grass_mesh_cache == null:
		var glb_inst: Node3D = _try_instantiate_glb("res://assets/models/props/grass_tuft.glb")
		if glb_inst != null:
			var found_mi: MeshInstance3D = _find_first_mesh_instance(glb_inst)
			if found_mi != null and found_mi.mesh != null:
				_grass_mesh_cache = found_mi.mesh
			glb_inst.free()
		if _grass_mesh_cache == null:
			_grass_mesh_cache = _build_fallback_grass_tuft_mesh()

	if _grass_mat_cache == null:
		var shader_path: String = "res://assets/shaders/wind_grass.gdshader"
		var sh: Shader = null
		if ResourceLoader.exists(shader_path):
			sh = load(shader_path) as Shader
		elif FileAccess.file_exists(shader_path):
			var s_code: String = FileAccess.get_file_as_string(shader_path)
			if not s_code.is_empty():
				sh = Shader.new()
				sh.code = s_code
		if sh != null:
			var smat: ShaderMaterial = ShaderMaterial.new()
			smat.shader = sh
			_grass_mat_cache = smat
		else:
			var fmat: StandardMaterial3D = make_flat_mat(Color(0.24, 0.56, 0.28), 0.88, 0.02)
			fmat.vertex_color_use_as_albedo = true
			fmat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_grass_mat_cache = fmat

	return {"mesh": _grass_mesh_cache, "mat": _grass_mat_cache}


static func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for ch: Node in node.get_children():
		var res: MeshInstance3D = _find_first_mesh_instance(ch)
		if res != null:
			return res
	return null


static func _build_fallback_grass_tuft_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base_c: Color = Color(0.12, 0.28, 0.14, 1.0)
	var tip_c: Color = Color(0.32, 0.68, 0.30, 1.0)
	for b_i: int in range(4):
		var ang: float = float(b_i) * (TAU / 4.0) + 0.35
		var dx: float = cos(ang) * 0.05
		var dz: float = sin(ang) * 0.05
		var tx: float = cos(ang + 0.4) * 0.10
		var tz: float = sin(ang + 0.4) * 0.10
		st.set_normal(Vector3(0.0, 1.0, 0.0))
		st.set_color(base_c)
		st.add_vertex(Vector3(-dz, 0.0, dx))
		st.set_color(base_c)
		st.add_vertex(Vector3(dz, 0.0, -dx))
		st.set_color(tip_c)
		st.add_vertex(Vector3(tx, 0.32, tz))
	return st.commit()


## Scatters faceted wind-animated `grass_tuft.glb` (`wind_grass.gdshader`) via a single GPU `MultiMeshInstance3D`!
## Strictly skips `absf(x) <= min_abs_x` (roads/sidewalks) and all `excluded_rects` (house/garage footprints).
static func populate_lawn_grass_multimesh(
	parent: Node3D,
	node_name: String,
	area_bounds: Rect2,
	excluded_rects: Array[Rect2],
	target_count: int = 380,
	rng_seed: int = 1337,
	min_abs_x: float = 7.9
) -> MultiMeshInstance3D:
	var pair: Dictionary = _get_or_build_grass_mesh_and_mat()
	var g_mesh: Mesh = pair["mesh"] as Mesh
	var g_mat: Material = pair["mat"] as Material

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed

	var valid_xforms: Array[Transform3D] = []
	var max_attempts: int = maxi(target_count * 12, 400)
	var attempts: int = 0
	while valid_xforms.size() < target_count and attempts < max_attempts:
		attempts += 1
		var px: float = rng.randf_range(area_bounds.position.x, area_bounds.end.x)
		if min_abs_x > 0.01 and absf(px) <= min_abs_x:
			continue
		var pz: float = rng.randf_range(area_bounds.position.y, area_bounds.end.y)
		var pt2: Vector2 = Vector2(px, pz)
		var blocked: bool = false
		for ex: Rect2 in excluded_rects:
			if ex.has_point(pt2):
				blocked = true
				break
		if blocked:
			continue

		var yaw: float = rng.randf_range(0.0, TAU)
		var sc_xz: float = rng.randf_range(1.15, 1.60)
		var sc_y: float = rng.randf_range(1.15, 1.60)
		var basis: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(sc_xz, sc_y, sc_xz))
		valid_xforms.append(Transform3D(basis, Vector3(px, 0.0, pz)))

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = g_mesh
	mm.instance_count = valid_xforms.size()
	for i: int in range(valid_xforms.size()):
		mm.set_instance_transform(i, valid_xforms[i])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = g_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.set_meta("grass_transforms", valid_xforms)
	parent.add_child(mmi)
	return mmi


static var _firefly_mesh_cache: Mesh = null
static var _firefly_mat_cache: ShaderMaterial = null


## Scatters drifting bioluminescent night fireflies (`DistrictFireflyMotes`) via a single GPU `MultiMeshInstance3D`!
static func populate_firefly_motes_multimesh(
	parent: Node3D,
	node_name: String,
	area_bounds: Rect2,
	excluded_rects: Array[Rect2],
	target_count: int = 160,
	rng_seed: int = 777,
	min_abs_x: float = 7.9
) -> MultiMeshInstance3D:
	if _firefly_mesh_cache == null:
		var sp: SphereMesh = SphereMesh.new()
		sp.radius = 0.048
		sp.height = 0.096
		sp.radial_segments = 6
		sp.rings = 3
		_firefly_mesh_cache = sp

	if _firefly_mat_cache == null:
		var f_sh: Shader = Shader.new()
		f_sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;
varying float v_twinkle;
varying float v_cam_fade;
void vertex() {
	vec3 w_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = dot(w_origin, vec3(1.73, 2.41, 1.37));
	VERTEX.x += cos(TIME * 1.15 + phase) * 0.22;
	VERTEX.y += sin(TIME * 1.65 + phase * 1.3) * 0.26;
	VERTEX.z += sin(TIME * 0.95 + phase * 0.8) * 0.22;
	v_twinkle = 0.42 + 0.58 * pow(0.5 + 0.5 * sin(TIME * 2.8 + phase * 2.1), 1.6);
	vec3 view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_fade = smoothstep(0.55, 2.1, length(view_pos));
}
void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float core = pow(ndv, 1.5);
	ALBEDO = mix(vec3(0.68, 1.0, 0.34), vec3(1.0, 0.94, 0.52), core);
	ALPHA = clamp(core * v_twinkle * v_cam_fade * 0.86, 0.0, 1.0);
}
"""
		var smat: ShaderMaterial = ShaderMaterial.new()
		smat.shader = f_sh
		_firefly_mat_cache = smat

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed

	var valid_xforms: Array[Transform3D] = []
	var max_attempts: int = maxi(target_count * 12, 400)
	var attempts: int = 0
	while valid_xforms.size() < target_count and attempts < max_attempts:
		attempts += 1
		var px: float = rng.randf_range(area_bounds.position.x, area_bounds.end.x)
		if min_abs_x > 0.01 and absf(px) <= min_abs_x:
			continue
		var pz: float = rng.randf_range(area_bounds.position.y, area_bounds.end.y)
		var pt2: Vector2 = Vector2(px, pz)
		var blocked: bool = false
		for ex: Rect2 in excluded_rects:
			if ex.has_point(pt2):
				blocked = true
				break
		if blocked:
			continue
		var py: float = rng.randf_range(0.62, 2.45)
		var sc: float = rng.randf_range(0.82, 1.35)
		valid_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), Vector3(px, py, pz)))

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _firefly_mesh_cache
	mm.instance_count = valid_xforms.size()
	for i: int in range(valid_xforms.size()):
		mm.set_instance_transform(i, valid_xforms[i])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = _firefly_mat_cache
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.add_to_group("firefly_motes")
	parent.add_child(mmi)
	return mmi


static func create_daytime_hideout_environment(parent: Node3D) -> void:
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.name = "DaytimeWorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.26, 0.54, 0.90)
	sky_mat.sky_horizon_color = Color(0.76, 0.85, 0.94)
	sky_mat.ground_bottom_color = Color(0.20, 0.22, 0.25)
	sky_mat.ground_horizon_color = Color(0.56, 0.60, 0.65)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.50
	env.ambient_light_color = Color(1.0, 0.95, 0.86)
	env.ambient_light_energy = 0.56
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 1.8
	env.glow_enabled = true
	env.glow_intensity = 0.34
	env.glow_bloom = 0.08
	env_node.environment = env
	parent.add_child(env_node)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "MorningSunLight"
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 1.08
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.light_angular_distance = 0.5
	sun.shadow_blur = 1.2
	parent.add_child(sun)


static func create_night_heist_environment(parent: Node3D, fog_density_val: float = 0.009) -> void:
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.name = "NightWorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.02, 0.04, 0.10)
	sky_mat.sky_horizon_color = Color(0.06, 0.11, 0.22)
	sky_mat.ground_bottom_color = Color(0.01, 0.02, 0.04)
	sky_mat.ground_horizon_color = Color(0.04, 0.07, 0.14)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.18, 0.24, 0.38)
	env.ambient_light_energy = 0.54
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 1.8
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.09, 0.18)
	env.fog_density = fog_density_val
	env.glow_enabled = true
	env.glow_intensity = 0.65
	env.glow_bloom = 0.16
	env_node.environment = env
	parent.add_child(env_node)

	var moon: DirectionalLight3D = DirectionalLight3D.new()
	moon.name = "CrispMoonLight"
	moon.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
	moon.light_color = Color(0.66, 0.80, 1.0)
	moon.light_energy = 0.76
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	moon.light_angular_distance = 0.5
	moon.shadow_blur = 1.2
	parent.add_child(moon)
