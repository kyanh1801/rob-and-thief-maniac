class_name MapArchBuilder
extends RefCounted

const LAYER_WORLD_WALL: int = 1 << 0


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


static func add_static_box(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	size: Vector3,
	mat: Material,
	collidable: bool = true
) -> Node3D:
	if collidable:
		var body: StaticBody3D = StaticBody3D.new()
		body.name = node_name
		body.position = pos
		body.collision_layer = LAYER_WORLD_WALL
		body.collision_mask = 0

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


## Builds a wall along local X axis (width `length_x`, height `wall_h`, thickness `thick`)
## with a centered doorway cutout (`door_w` x `door_h`) so players & NPCs walk through cleanly.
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
			mat
		)


## Builds a wall along local Z axis with a doorway cutout (`door_w` x `door_h`).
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
			mat
		)


## Builds a wall along local Z axis with a window opening (`win_w` x `win_h` at `sill_h`)
## so players can cut `CuttableGlass3D` and climb/crouch right inside!
static func add_wall_with_window_z(
	parent: Node3D,
	prefix: String,
	center_base_pos: Vector3,
	length_z: float,
	wall_h: float,
	thick: float,
	win_offset_z: float,
	win_w: float,
	sill_h: float,
	win_h: float,
	mat: Material
) -> void:
	var half_len: float = length_z * 0.5
	var back_edge: float = -half_len
	var front_edge: float = half_len
	var w_min: float = win_offset_z - win_w * 0.5
	var w_max: float = win_offset_z + win_w * 0.5

	var seg1: float = w_min - back_edge
	if seg1 > 0.05:
		add_static_box(
			parent,
			"%s_SideA" % prefix,
			center_base_pos + Vector3(0.0, wall_h * 0.5, back_edge + seg1 * 0.5),
			Vector3(thick, wall_h, seg1),
			mat
		)

	var seg2: float = front_edge - w_max
	if seg2 > 0.05:
		add_static_box(
			parent,
			"%s_SideB" % prefix,
			center_base_pos + Vector3(0.0, wall_h * 0.5, w_max + seg2 * 0.5),
			Vector3(thick, wall_h, seg2),
			mat
		)

	if sill_h > 0.05:
		add_static_box(
			parent,
			"%s_Sill" % prefix,
			center_base_pos + Vector3(0.0, sill_h * 0.5, win_offset_z),
			Vector3(thick, sill_h, win_w),
			mat
		)

	var top_h: float = wall_h - (sill_h + win_h)
	if top_h > 0.05:
		add_static_box(
			parent,
			"%s_Header" % prefix,
			center_base_pos + Vector3(0.0, sill_h + win_h + top_h * 0.5, win_offset_z),
			Vector3(thick, top_h, win_w),
			mat
		)


static func add_label_3d(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	text_vi: String,
	color: Color = Color(1.0, 0.86, 0.28, 1.0),
	pixel_size: float = 0.0085,
	font_size: int = 40
) -> Label3D:
	var lbl: Label3D = Label3D.new()
	lbl.name = node_name
	lbl.position = pos
	lbl.text = text_vi
	lbl.modulate = color
	lbl.outline_modulate = Color(0.02, 0.03, 0.05, 0.96)
	lbl.outline_size = 10
	lbl.font_size = font_size
	lbl.pixel_size = pixel_size
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(lbl)
	return lbl


static func add_street_lamp(parent: Node3D, node_name: String, pos: Vector3, light_color: Color = Color(1.0, 0.86, 0.62)) -> Node3D:
	var root_n: Node3D = Node3D.new()
	root_n.name = node_name
	root_n.position = pos
	parent.add_child(root_n)

	var pole_mat: StandardMaterial3D = make_flat_mat(Color(0.20, 0.23, 0.28), 0.5, 0.7)
	add_static_box(root_n, "Pole", Vector3(0.0, 2.4, 0.0), Vector3(0.18, 4.8, 0.18), pole_mat, true)

	var bulb_mat: StandardMaterial3D = make_flat_mat(light_color, 0.2, 0.1, light_color, 2.4)
	add_static_box(root_n, "BulbHead", Vector3(0.0, 4.85, 0.0), Vector3(0.55, 0.22, 0.55), bulb_mat, false)

	var omni: OmniLight3D = OmniLight3D.new()
	omni.name = "LampLight"
	omni.position = Vector3(0.0, 4.5, 0.0)
	omni.light_color = light_color
	omni.light_energy = 1.65
	omni.omni_range = 15.0
	root_n.add_child(omni)
	return root_n


static func create_daytime_hideout_environment(parent: Node3D) -> void:
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.name = "DaytimeWorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.56, 0.92)
	sky_mat.sky_horizon_color = Color(0.76, 0.86, 0.96)
	sky_mat.ground_bottom_color = Color(0.22, 0.24, 0.26)
	sky_mat.ground_horizon_color = Color(0.62, 0.66, 0.70)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.ambient_light_color = Color(1.0, 0.96, 0.88)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.15
	env_node.environment = env
	parent.add_child(env_node)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "MorningSunLight"
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.84)
	sun.light_energy = 1.45
	sun.shadow_enabled = true
	parent.add_child(sun)


static func create_night_heist_environment(parent: Node3D, fog_density_val: float = 0.011) -> void:
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.name = "NightWorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.02, 0.04, 0.10)
	sky_mat.sky_horizon_color = Color(0.06, 0.10, 0.20)
	sky_mat.ground_bottom_color = Color(0.01, 0.02, 0.04)
	sky_mat.ground_horizon_color = Color(0.04, 0.07, 0.14)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.16, 0.22, 0.36)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.09, 0.18)
	env.fog_density = fog_density_val
	env.glow_enabled = true
	env.glow_intensity = 0.95
	env.glow_bloom = 0.28
	env_node.environment = env
	parent.add_child(env_node)

	var moon: DirectionalLight3D = DirectionalLight3D.new()
	moon.name = "CrispMoonLight"
	moon.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
	moon.light_color = Color(0.62, 0.76, 1.0)
	moon.light_energy = 0.68
	moon.shadow_enabled = true
	parent.add_child(moon)
