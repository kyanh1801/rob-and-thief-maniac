class_name MapArchBuilder
extends RefCounted

const LAYER_WORLD_WALL: int = 1 << 0

static var _tex_cache: Dictionary = {}
static var _insider_ping_shader_cache: Shader = null
static var _dust_mesh_cache: Mesh = null
static var _dust_mat_cache: ShaderMaterial = null


## Releases all static Texture2D, Shader, Material, and Mesh caches prior to SceneTree exit so D3D12 RenderingDevice leaks 0 RIDs.
static func clear_static_gpu_caches() -> void:
	_tex_cache.clear()
	_wet_asphalt_shader_cache = null
	_stylized_glass_shader_cache = null
	_volumetric_beam_shader_cache = null
	_insider_ping_shader_cache = null
	_grass_mesh_cache = null
	_grass_mat_cache = null
	_firefly_mesh_cache = null
	_firefly_mat_cache = null
	_dust_mesh_cache = null
	_dust_mat_cache = null


static func clear_static_caches() -> void:
	clear_static_gpu_caches()


## Explicitly detaches Sky & Environment resources from all WorldEnvironment descendants so Godot 4.6 D3D12 SkyRD frees all 7 radiance mip views cleanly!
static func release_world_environments_recursive(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is WorldEnvironment:
		var we: WorldEnvironment = node as WorldEnvironment
		if we.environment != null:
			we.environment.sky = null
			we.environment = null
	elif node is ReflectionProbe:
		(node as ReflectionProbe).visible = false
	for ch: Node in node.get_children():
		release_world_environments_recursive(ch)


static func register_tree_exit_cleanup(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var cb: Callable = Callable(MapArchBuilder, "clear_static_gpu_caches")
	if not tree.root.tree_exiting.is_connected(cb):
		tree.root.tree_exiting.connect(cb)


## Enables GPU Forward+ clustered-light distance fade on an OmniLight3D / SpotLight3D (`22..32m` begin, `8..12m` fade) and records base distances for live `SettingsManager.view_distance_scale` scaling.
static func configure_light_distance_fade(light: Light3D, fade_begin: float = 28.0, fade_length: float = 10.0) -> void:
	if light == null or light is DirectionalLight3D:
		return
	light.distance_fade_enabled = true
	light.distance_fade_begin = fade_begin
	light.distance_fade_length = fade_length
	light.distance_fade_shadow = maxf(14.0, fade_begin * 0.72)
	light.set_meta("base_light_fade_begin", fade_begin)
	light.set_meta("base_light_fade_length", fade_length)


## Applies smart GPU `visibility_range_end` culling recursively across all `GeometryInstance3D` descendants of a prop/MultiMesh without compiling extra dither shader RIDs.
static func apply_visibility_range_recursive(node: Node, max_dist: float) -> void:
	if node == null or max_dist <= 0.01:
		return
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		gi.visibility_range_end = max_dist
		gi.visibility_range_end_margin = 0.0
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		gi.set_meta("base_visibility_range_end", max_dist)
	for ch: Node in node.get_children():
		apply_visibility_range_recursive(ch, max_dist)


const SCENE_VISUAL_KEYS: Array[String] = [
	"quality_preset",
	"shadow_quality",
	"ssao_enabled",
	"glow_enabled",
	"ssr_enabled",
	"view_distance_scale",
	"grass_density",
	"all",
]


## Returns true only when a `SettingsManager.settings_changed(section, key, ...)` event affects 3D map nodes (`0` walks on `base_fov`, `show_fps_overlay`, `render_scale`, `msaa`, `fps_cap`, `vsync`).
static func is_scene_visual_setting(section: String, key: String, sm: Node = null) -> bool:
	if sm != null and "_applying_preset" in sm and bool(sm.get("_applying_preset")):
		return false
	if section == "all":
		return true
	if section != "graphics":
		return false
	return SCENE_VISUAL_KEYS.has(key)


## Fast O(1) group update for firefly/dust motes when `SettingsManager.apply_graphics_to_scene(tree.current_scene)` has ALREADY performed the single 1x 3D scene walk.
static func sync_motes_fast_after_manager_pass(scene_root: Node) -> void:
	if scene_root == null or not is_instance_valid(scene_root) or not scene_root.is_inside_tree():
		return
	var tree: SceneTree = scene_root.get_tree()
	if tree == null:
		return
	var sm: Node = AutoloadBridge.get_autoload(tree, "SettingsManager")
	var grass_dens: float = 1.0
	var view_scale: float = 1.0
	if sm != null:
		if "grass_density" in sm:
			grass_dens = clampf(float(sm.get("grass_density")), 0.20, 1.00)
		if "view_distance_scale" in sm:
			view_scale = clampf(float(sm.get("view_distance_scale")), 0.50, 1.25)
	for grp: String in ["firefly_motes", "ambient_dust_motes"]:
		for n: Node in tree.get_nodes_in_group(grp):
			if n is MultiMeshInstance3D and (n == scene_root or scene_root.is_ancestor_of(n)):
				var mmi: MultiMeshInstance3D = n as MultiMeshInstance3D
				if mmi.multimesh != null and mmi.multimesh.instance_count > 0:
					mmi.multimesh.visible_instance_count = (
						mmi.multimesh.instance_count
						if grass_dens >= 0.995
						else clampi(roundi(float(mmi.multimesh.instance_count) * grass_dens), 1, mmi.multimesh.instance_count)
					)
				if mmi.has_meta("base_visibility_range_end"):
					mmi.visibility_range_end = maxf(8.0, float(mmi.get_meta("base_visibility_range_end")) * view_scale)
					mmi.visibility_range_end_margin = 0.0
					mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


## Synchronizes live 3D map GPU settings in a single `1x` recursive pass (light distance fade scaling + grass/mote MultiMesh density + directional shadow splits + D3D12 zero-RID-leak ReflectionProbe guard).
static func apply_live_scene_graphics(scene_root: Node) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return
	var tree: SceneTree = scene_root.get_tree() if scene_root.is_inside_tree() else null
	var sm: Node = AutoloadBridge.get_autoload(tree, "SettingsManager") if tree != null else null

	var view_scale: float = 1.0
	var grass_dens: float = 1.0
	var ssao_on: bool = true
	var glow_on: bool = true
	var ssr_on: bool = false
	var shad_q: int = 2
	if sm != null:
		if "view_distance_scale" in sm:
			view_scale = clampf(float(sm.get("view_distance_scale")), 0.50, 1.25)
		if "grass_density" in sm:
			grass_dens = clampf(float(sm.get("grass_density")), 0.20, 1.00)
		if "ssao_enabled" in sm:
			ssao_on = bool(sm.get("ssao_enabled"))
		if "glow_enabled" in sm:
			glow_on = bool(sm.get("glow_enabled"))
		if "ssr_enabled" in sm:
			ssr_on = bool(sm.get("ssr_enabled"))
		if "shadow_quality" in sm:
			shad_q = int(sm.get("shadow_quality"))

	var is_d3d12: bool = RenderingServer.get_current_rendering_driver_name().to_lower().contains("d3d12")
	var is_secret_vault: bool = (
		("map_preset" in scene_root and str(scene_root.get("map_preset")) == "secret_vault")
		or scene_root.name.to_lower().contains("secretvault")
		or scene_root.name.to_lower().contains("secret_vault")
	)
	_sync_map_gpu_budgets_recursive(
		scene_root,
		view_scale,
		grass_dens,
		is_d3d12,
		sm != null,
		ssao_on,
		glow_on,
		ssr_on,
		shad_q,
		is_secret_vault
	)


static func _sync_map_gpu_budgets_recursive(
	node: Node,
	view_scale: float,
	grass_dens: float,
	is_d3d12: bool,
	has_sm: bool,
	ssao_on: bool,
	glow_on: bool,
	ssr_on: bool,
	shad_q: int,
	is_secret_vault: bool
) -> void:
	if node == null or not is_instance_valid(node):
		return

	if node is ReflectionProbe:
		if is_d3d12:
			(node as ReflectionProbe).visible = false
	elif node is WorldEnvironment and has_sm:
		var we: WorldEnvironment = node as WorldEnvironment
		if we.environment != null:
			we.environment.ssao_enabled = ssao_on
			we.environment.glow_enabled = glow_on
			we.environment.ssr_enabled = false if is_secret_vault else ssr_on
	elif node is DirectionalLight3D and has_sm:
		var dl: DirectionalLight3D = node as DirectionalLight3D
		if shad_q <= 0:
			dl.shadow_enabled = false
		else:
			dl.shadow_enabled = true
			if shad_q == 1:
				dl.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
				dl.directional_shadow_max_distance = 50.0
			elif shad_q == 2:
				dl.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				dl.directional_shadow_max_distance = 72.0
			else:
				dl.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				dl.directional_shadow_max_distance = 110.0
	elif node is OmniLight3D or node is SpotLight3D:
		var lt: Light3D = node as Light3D
		if has_sm:
			if not lt.has_meta("base_shadow_enabled"):
				lt.set_meta("base_shadow_enabled", lt.shadow_enabled)
			var orig_shad: bool = bool(lt.get_meta("base_shadow_enabled", false))
			lt.shadow_enabled = false if shad_q <= 1 else orig_shad
		var lname_lt: String = lt.name.to_lower()
		var is_player_flashlight: bool = lname_lt.contains("playerflashlight") or lname_lt.contains("fpflashlight")
		if not is_player_flashlight:
			if not lt.has_meta("base_light_fade_begin"):
				var auto_range: float = 10.0
				if lt is OmniLight3D:
					auto_range = (lt as OmniLight3D).omni_range
				elif lt is SpotLight3D:
					auto_range = (lt as SpotLight3D).spot_range
				var default_begin: float = clampf(maxf(22.0, auto_range * 2.0), 22.0, 32.0)
				configure_light_distance_fade(lt, default_begin, 10.0)
			var base_b: float = float(lt.get_meta("base_light_fade_begin", 28.0))
			var base_l: float = float(lt.get_meta("base_light_fade_length", 10.0))
			var scaled_b: float = maxf(12.0, base_b * view_scale)
			lt.distance_fade_enabled = true
			lt.distance_fade_begin = scaled_b
			lt.distance_fade_length = maxf(5.0, base_l * view_scale)
			lt.distance_fade_shadow = maxf(10.0, scaled_b * 0.72)
	elif node is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = node as MultiMeshInstance3D
		var lname: String = mmi.name.to_lower()
		var is_scalable_foliage_or_motes: bool = (
			not lname.contains("starfield")
			and (
				lname.contains("grass")
				or mmi.is_in_group("wind_grass")
				or mmi.has_meta("is_wind_grass")
				or mmi.is_in_group("firefly_motes")
				or mmi.is_in_group("ambient_dust_motes")
			)
		)
		if is_scalable_foliage_or_motes and mmi.multimesh != null and mmi.multimesh.instance_count > 0:
			if grass_dens >= 0.995:
				mmi.multimesh.visible_instance_count = mmi.multimesh.instance_count
			else:
				mmi.multimesh.visible_instance_count = clampi(
					roundi(float(mmi.multimesh.instance_count) * grass_dens),
					1,
					mmi.multimesh.instance_count
				)
		if mmi.has_meta("base_visibility_range_end"):
			var base_mm_end: float = float(mmi.get_meta("base_visibility_range_end"))
			mmi.visibility_range_end = maxf(8.0, base_mm_end * view_scale)
			mmi.visibility_range_end_margin = 0.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	elif node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		if gi.has_meta("base_visibility_range_end"):
			var base_gi_end: float = float(gi.get_meta("base_visibility_range_end"))
			gi.visibility_range_end = maxf(6.0, base_gi_end * view_scale)
			if gi.material_override is ShaderMaterial or gi is Label3D:
				gi.visibility_range_end_margin = 0.0
				gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

	for ch: Node in node.get_children():
		_sync_map_gpu_budgets_recursive(
			ch,
			view_scale,
			grass_dens,
			is_d3d12,
			has_sm,
			ssao_on,
			glow_on,
			ssr_on,
			shad_q,
			is_secret_vault
		)


static func make_insider_ping_material() -> ShaderMaterial:
	var sh: Shader = _insider_ping_shader_cache
	if sh == null:
		var ping_path: String = "res://assets/shaders/insider_ping.gdshader"
		if ResourceLoader.exists(ping_path):
			sh = load(ping_path) as Shader
			_insider_ping_shader_cache = sh
		elif FileAccess.file_exists(ping_path):
			var p_code: String = FileAccess.get_file_as_string(ping_path)
			if not p_code.is_empty():
				sh = Shader.new()
				sh.code = p_code
				_insider_ping_shader_cache = sh

	if sh == null:
		sh = Shader.new()
		sh.code = """shader_type spatial;
render_mode blend_mix, depth_test_disabled, depth_draw_never, cull_back, unshaded;
uniform vec4 rim_color : source_color = vec4(0.24, 0.96, 0.86, 0.35);
void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.2);
	float pulse = 0.82 + 0.18 * sin(TIME * 4.2);
	ALBEDO = mix(rim_color.rgb, vec3(1.0, 0.86, 0.34), fresnel * 0.42);
	ALPHA = clamp((0.06 + rim_color.a * fresnel) * pulse, 0.04, 0.42);
}
"""
		_insider_ping_shader_cache = sh
	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = sh
	return smat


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


static func _strip_texture_base_stem(tex_filename: String) -> String:
	var fname: String = tex_filename.get_file()
	var dot_i: int = fname.rfind(".")
	var stem: String = fname.substr(0, dot_i) if dot_i > 0 else fname
	if stem.ends_with("_albedo"):
		stem = stem.trim_suffix("_albedo")
	return stem


static func make_textured_mat(
	tex_filename: String,
	albedo_tint: Color = Color(1.0, 1.0, 1.0, 1.0),
	uv_scale: float = 0.42,
	roughness: float = 0.86,
	metallic: float = 0.04,
	emission: Color = Color(0.0, 0.0, 0.0, 1.0),
	emission_energy: float = 1.0,
	normal_scale_val: float = 0.88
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

		var stem: String = _strip_texture_base_stem(tex_filename)
		var norm_tex: Texture2D = load_stylized_texture("%s_normal.png" % stem)
		if norm_tex != null:
			mat.normal_enabled = true
			mat.normal_texture = norm_tex
			mat.normal_scale = normal_scale_val

		var rough_tex: Texture2D = load_stylized_texture("%s_rough.png" % stem)
		if rough_tex != null:
			mat.roughness_texture = rough_tex
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	return mat


static var _wet_asphalt_shader_cache: Shader = null


## Builds a rain-damp Neo-Noir asphalt material (`res://assets/shaders/wet_asphalt.gdshader` with procedural fBm puddle specular reflections).
static func make_wet_asphalt_material(albedo_tint: Color = Color(0.24, 0.26, 0.31), uv_scale: float = 0.28) -> Material:
	var sh: Shader = _wet_asphalt_shader_cache
	var disk_path: String = "res://assets/shaders/wet_asphalt.gdshader"
	if sh == null or sh.get_meta("is_fallback_wet_shader", false):
		if ResourceLoader.exists(disk_path):
			var loaded_sh: Shader = load(disk_path) as Shader
			if loaded_sh != null:
				sh = loaded_sh
				_wet_asphalt_shader_cache = sh
		elif FileAccess.file_exists(disk_path):
			var d_code: String = FileAccess.get_file_as_string(disk_path)
			if not d_code.is_empty():
				sh = Shader.new()
				sh.code = d_code
				_wet_asphalt_shader_cache = sh

	if sh == null:
		sh = Shader.new()
		sh.code = """shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
uniform vec4 asphalt_tint : source_color = vec4(0.24, 0.26, 0.31, 1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float uv_tile = 0.28;
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.44;
uniform float has_normal_map = 0.0;
varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}
float fbm_puddle(vec2 p) {
	float v = 0.0;
	v += 0.55 * vnoise(p);
	v += 0.30 * vnoise(p * 2.13 + vec2(4.7, 1.9));
	v += 0.15 * vnoise(p * 4.37 - vec2(2.3, 6.1));
	return v;
}
void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 wuv = v_world_pos.xz * uv_tile;
	vec3 base_tex = texture(albedo_tex, wuv).rgb;
	float base_r = texture(rough_tex, wuv).r;
	float n_val = fbm_puddle(v_world_pos.xz * 0.21);
	// Roadside gutter & tire-track pooling
	float gutter_bias = smoothstep(2.6, 5.1, abs(v_world_pos.x)) * 0.16;
	float puddle = smoothstep(1.0 - puddle_coverage, 1.0 - puddle_coverage + 0.17, n_val + gutter_bias);
	ALBEDO = mix(base_tex * asphalt_tint.rgb, base_tex * asphalt_tint.rgb * 0.52, puddle);
	ROUGHNESS = mix(clamp(base_r * 0.88, 0.62, 0.92), 0.075, puddle);
	METALLIC = mix(0.03, 0.14, puddle);
	SPECULAR = mix(0.45, 0.88, puddle);
	if (has_normal_map > 0.5) {
		NORMAL_MAP = texture(normal_tex, wuv).rgb;
		NORMAL_MAP_DEPTH = mix(0.85, 0.10, puddle);
	}
}
"""
		sh.set_meta("is_fallback_wet_shader", true)
		_wet_asphalt_shader_cache = sh

	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = sh
	var alb_tex: Texture2D = load_stylized_texture("asphalt_road.png")
	var nrm_tex: Texture2D = load_stylized_texture("asphalt_road_normal.png")
	var rgh_tex: Texture2D = load_stylized_texture("asphalt_road_rough.png")
	var wet_tint: Color = Color(albedo_tint.r * 0.44, albedo_tint.g * 0.46, albedo_tint.b * 0.52, 1.0)
	for u_info: Dictionary in sh.get_shader_uniform_list():
		var u_name: String = str(u_info.get("name", ""))
		if u_name in ["dry_albedo", "asphalt_tint", "albedo_tint", "base_color", "tint_color"]:
			smat.set_shader_parameter(u_name, albedo_tint)
		elif u_name == "wet_albedo":
			smat.set_shader_parameter(u_name, wet_tint)
		elif u_name in ["uv_world_scale", "uv_tile", "uv_scale", "tile_scale"]:
			smat.set_shader_parameter(u_name, uv_scale)
		elif u_name == "use_textures":
			smat.set_shader_parameter(u_name, alb_tex != null)
		elif alb_tex != null and u_name in ["albedo_tex", "asphalt_albedo", "tex_albedo"]:
			smat.set_shader_parameter(u_name, alb_tex)
		elif nrm_tex != null and u_name in ["normal_tex", "asphalt_normal", "tex_normal"]:
			smat.set_shader_parameter(u_name, nrm_tex)
		elif rgh_tex != null and u_name in ["rough_tex", "asphalt_rough", "roughness_tex", "tex_rough"]:
			smat.set_shader_parameter(u_name, rgh_tex)
		elif u_name == "has_normal_map":
			smat.set_shader_parameter(u_name, 1.0 if nrm_tex != null else 0.0)
	return smat


static var _stylized_glass_shader_cache: Shader = null


## Builds a stylized Fresnel architectural glass material (`res://assets/shaders/stylized_glass.gdshader`) for skylights & transoms.
static func make_stylized_glass_material(
	glass_tint: Color = Color(0.16, 0.28, 0.40, 0.28),
	rim_tint: Color = Color(0.60, 0.86, 1.00, 1.0)
) -> Material:
	var sh: Shader = _stylized_glass_shader_cache
	var disk_path: String = "res://assets/shaders/stylized_glass.gdshader"
	if sh == null:
		if ResourceLoader.exists(disk_path):
			sh = load(disk_path) as Shader
			_stylized_glass_shader_cache = sh
		elif FileAccess.file_exists(disk_path):
			var d_code: String = FileAccess.get_file_as_string(disk_path)
			if not d_code.is_empty():
				sh = Shader.new()
				sh.code = d_code
				_stylized_glass_shader_cache = sh
	if sh != null:
		var smat: ShaderMaterial = ShaderMaterial.new()
		smat.shader = sh
		smat.set_shader_parameter("glass_tint", glass_tint)
		smat.set_shader_parameter("rim_tint", rim_tint)
		return smat
	var fallback_glass: StandardMaterial3D = StandardMaterial3D.new()
	fallback_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fallback_glass.albedo_color = glass_tint
	fallback_glass.roughness = 0.08
	fallback_glass.metallic = 0.25
	return fallback_glass


## Adds a real-time / once-baked box `ReflectionProbe` so metallic gunmetal, gold statues, wet puddles & vehicles gleam naturally!
static func add_box_reflection_probe(
	parent: Node3D,
	node_name: String,
	center_pos: Vector3,
	extents_size: Vector3,
	is_interior: bool = true,
	intensity_val: float = 0.72,
	ambient_col: Color = Color(0.16, 0.22, 0.34)
) -> ReflectionProbe:
	var probe: ReflectionProbe = ReflectionProbe.new()
	probe.name = node_name
	probe.position = center_pos
	probe.size = extents_size
	probe.box_projection = true
	probe.interior = is_interior
	probe.intensity = intensity_val
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR if is_interior else ReflectionProbe.AMBIENT_ENVIRONMENT
	probe.ambient_color = ambient_col
	probe.ambient_color_energy = 0.42
	probe.cull_mask = 0xFFFFF
	if RenderingServer.get_current_rendering_driver_name().to_lower().contains("d3d12"):
		# Godot 4.6.1 D3D12 LightStorage ReflectionAtlas leaks 7 cubemap mip-view RD::Texture RIDs on exit; use real-time SSR + Sky reflection on D3D12!
		probe.visible = false
	parent.add_child(probe)
	return probe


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


## Tags a floor StaticBody3D with explicit `footstep_surface` & `surface_type` metadata (`asphalt`, `concrete`, `wood`, `grass`, `metal`).
static func tag_footstep_surface(node: Node, surface_kind: String) -> Node:
	if node != null and not surface_kind.is_empty():
		node.set_meta("footstep_surface", surface_kind)
		node.set_meta("surface_type", surface_kind)
	return node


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

	# Solid ConvexPolygonShape3D gable roof collider so pitched roofs are 100% solid (0 thin/hollow attic pass-through!)
	var roof_body: StaticBody3D = StaticBody3D.new()
	roof_body.name = "RoofPrismCollider"
	roof_body.collision_layer = LAYER_WORLD_WALL
	roof_body.collision_mask = 0
	var roof_cs: CollisionShape3D = CollisionShape3D.new()
	var roof_conv: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	var hx: float = span_x * 0.5
	var hz: float = span_z * 0.5
	roof_conv.points = PackedVector3Array([
		Vector3(-hx, 0.0, -hz),
		Vector3(hx, 0.0, -hz),
		Vector3(0.0, ridge_h, -hz),
		Vector3(-hx, 0.0, hz),
		Vector3(hx, 0.0, hz),
		Vector3(0.0, ridge_h, hz),
	])
	roof_cs.shape = roof_conv
	roof_body.add_child(roof_cs)
	roof_root.add_child(roof_body)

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

	apply_visibility_range_recursive(body, 36.0)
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

		if not glb_path.ends_with("_tree.glb"):
			apply_visibility_range_recursive(body, 38.0)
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
	if not glb_path.ends_with("_tree.glb"):
		apply_visibility_range_recursive(holder, 38.0)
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

	if glb_path.ends_with("street_hydrant.glb"):
		var hyd_mat: StandardMaterial3D = make_flat_mat(Color(0.78, 0.16, 0.14), 0.46, 0.36)
		var cap_mat: StandardMaterial3D = make_flat_mat(Color(0.78, 0.82, 0.86), 0.38, 0.72)
		var h_mi: MeshInstance3D = MeshInstance3D.new()
		var h_cyl: CylinderMesh = CylinderMesh.new()
		h_cyl.top_radius = 0.13
		h_cyl.bottom_radius = 0.15
		h_cyl.height = 0.68
		h_cyl.radial_segments = 10
		h_mi.mesh = h_cyl
		h_mi.position = Vector3(0.0, 0.34, 0.0)
		h_mi.material_override = hyd_mat
		root_f.add_child(h_mi)
		add_static_box(root_f, "HydrantNozzleBar", Vector3(0.0, 0.46, 0.0), Vector3(0.38, 0.10, 0.10), cap_mat, false)
		add_static_box(root_f, "HydrantBonnet", Vector3(0.0, 0.72, 0.0), Vector3(0.16, 0.10, 0.16), cap_mat, false)
		return

	if glb_path.ends_with("potted_plant.glb"):
		var pot_mat: StandardMaterial3D = make_flat_mat(Color(0.58, 0.32, 0.20), 0.78, 0.04)
		var plant_mat: StandardMaterial3D = make_flat_mat(Color(0.20, 0.50, 0.26), 0.82, 0.02)
		add_static_box(root_f, "PotBase", Vector3(0.0, 0.20, 0.0), Vector3(0.36, 0.40, 0.36), pot_mat, false)
		add_static_box(root_f, "FoliageCrown", Vector3(0.0, 0.62, 0.0), Vector3(0.46, 0.52, 0.46), plant_mat, false)
		return

	if glb_path.ends_with("bookshelf_tall.glb"):
		var shelf_wood: StandardMaterial3D = make_textured_mat("wood_planks.png", Color(0.40, 0.26, 0.16), 0.85, 0.78, 0.05)
		var book_red: StandardMaterial3D = make_flat_mat(Color(0.68, 0.20, 0.22), 0.82, 0.02)
		var book_blue: StandardMaterial3D = make_flat_mat(Color(0.20, 0.38, 0.64), 0.82, 0.02)
		var book_gold: StandardMaterial3D = make_flat_mat(Color(0.84, 0.68, 0.28), 0.55, 0.35)
		add_static_box(root_f, "BackPanel", Vector3(0.0, 1.0, 0.17), Vector3(1.14, 1.96, 0.04), shelf_wood, false)
		add_static_box(root_f, "SideL", Vector3(-0.55, 1.0, 0.0), Vector3(0.05, 1.98, 0.38), shelf_wood, false)
		add_static_box(root_f, "SideR", Vector3(0.55, 1.0, 0.0), Vector3(0.05, 1.98, 0.38), shelf_wood, false)
		for sy: float in [0.06, 0.46, 0.86, 1.26, 1.64, 1.96]:
			add_static_box(root_f, "Shelf_%d" % int(sy * 100.0), Vector3(0.0, sy, 0.0), Vector3(1.14, 0.04, 0.38), shelf_wood, false)
		add_static_box(root_f, "BookBankA", Vector3(-0.24, 1.04, -0.02), Vector3(0.42, 0.26, 0.24), book_red, false)
		add_static_box(root_f, "BookBankB", Vector3(0.22, 1.44, -0.02), Vector3(0.44, 0.26, 0.24), book_blue, false)
		add_static_box(root_f, "BookBankC", Vector3(-0.18, 0.64, -0.02), Vector3(0.48, 0.25, 0.24), book_gold, false)
		return

	if glb_path.ends_with("server_rack.glb"):
		var cab_mat: StandardMaterial3D = make_flat_mat(Color(0.13, 0.16, 0.21), 0.56, 0.62)
		var led_cyan: StandardMaterial3D = make_flat_mat(Color(0.24, 0.86, 0.98), 0.35, 0.1, Color(0.20, 0.78, 0.95), 1.15)
		var led_amber: StandardMaterial3D = make_flat_mat(Color(0.98, 0.74, 0.22), 0.35, 0.1, Color(0.95, 0.68, 0.18), 1.05)
		add_static_box(root_f, "RackBody", Vector3(0.0, 0.98, 0.02), Vector3(0.72, 1.96, 0.74), cab_mat, false)
		for bi: int in range(6):
			var by: float = 0.32 + float(bi) * 0.26
			add_static_box(root_f, "BladeLed_%d" % bi, Vector3(0.16, by, -0.36), Vector3(0.18, 0.025, 0.02), led_cyan if (bi % 2 == 0) else led_amber, false)
		return

	if glb_path.ends_with("war_table_heist.glb"):
		var wt_wood: StandardMaterial3D = make_textured_mat("wood_planks.png", Color(0.36, 0.24, 0.15), 0.8, 0.76, 0.06)
		var wt_steel: StandardMaterial3D = make_flat_mat(Color(0.18, 0.21, 0.26), 0.48, 0.72)
		var wt_map: StandardMaterial3D = make_flat_mat(Color(0.14, 0.32, 0.54), 0.78, 0.04, Color(0.08, 0.20, 0.36), 0.45)
		var wt_pin: StandardMaterial3D = make_flat_mat(Color(0.95, 0.24, 0.22), 0.45, 0.1, Color(0.88, 0.18, 0.16), 0.95)
		add_static_box(root_f, "TableTop", Vector3(0.0, 0.82, 0.0), Vector3(2.10, 0.08, 1.24), wt_wood, false)
		for lx: float in [-0.90, 0.90]:
			for lz: float in [-0.48, 0.48]:
				add_static_box(root_f, "Leg_%d_%d" % [int(lx * 10.0), int(lz * 10.0)], Vector3(lx, 0.40, lz), Vector3(0.09, 0.80, 0.09), wt_steel, false)
		add_static_box(root_f, "BlueprintSheet", Vector3(0.0, 0.868, 0.0), Vector3(1.62, 0.016, 0.92), wt_map, false)
		add_static_box(root_f, "DioramaVaultBlock", Vector3(-0.22, 0.93, -0.08), Vector3(0.34, 0.11, 0.26), wt_steel, false)
		add_static_box(root_f, "RoutePinA", Vector3(-0.22, 1.00, -0.08), Vector3(0.04, 0.05, 0.04), wt_pin, false)
		add_static_box(root_f, "RoutePinB", Vector3(0.38, 0.90, 0.14), Vector3(0.04, 0.05, 0.04), wt_pin, false)
		return

	if glb_path.ends_with("crystal_chandelier.glb"):
		var ch_gold: StandardMaterial3D = make_flat_mat(Color(0.94, 0.76, 0.26), 0.28, 0.86)
		var ch_bulb: StandardMaterial3D = make_flat_mat(Color(1.0, 0.90, 0.64), 0.22, 0.08, Color(1.0, 0.84, 0.48), 1.65)
		add_static_box(root_f, "Canopy", Vector3(0.0, 0.89, 0.0), Vector3(0.22, 0.06, 0.22), ch_gold, false)
		add_static_box(root_f, "Stem", Vector3(0.0, 0.56, 0.0), Vector3(0.05, 0.62, 0.05), ch_gold, false)
		var ring_mi: MeshInstance3D = MeshInstance3D.new()
		var ring_cyl: CylinderMesh = CylinderMesh.new()
		ring_cyl.top_radius = 0.38
		ring_cyl.bottom_radius = 0.34
		ring_cyl.height = 0.08
		ring_cyl.radial_segments = 12
		ring_mi.mesh = ring_cyl
		ring_mi.position = Vector3(0.0, 0.30, 0.0)
		ring_mi.material_override = ch_gold
		root_f.add_child(ring_mi)
		for ang_i: int in range(6):
			var ang: float = float(ang_i) * TAU / 6.0
			add_static_box(root_f, "Candle_%d" % ang_i, Vector3(cos(ang) * 0.36, 0.40, sin(ang) * 0.36), Vector3(0.05, 0.12, 0.05), ch_bulb, false)
		return

	if glb_path.ends_with("bedside_lamp.glb"):
		var ns_wood: StandardMaterial3D = make_textured_mat("wood_planks.png", Color(0.42, 0.28, 0.18), 0.9, 0.80, 0.04)
		var ns_shade: StandardMaterial3D = make_flat_mat(Color(1.0, 0.88, 0.62), 0.60, 0.04, Color(0.96, 0.76, 0.40), 1.15)
		var ns_brass: StandardMaterial3D = make_flat_mat(Color(0.86, 0.70, 0.28), 0.32, 0.84)
		add_static_box(root_f, "NightstandBody", Vector3(0.0, 0.29, 0.0), Vector3(0.50, 0.58, 0.42), ns_wood, false)
		add_static_box(root_f, "DrawerPull", Vector3(0.0, 0.40, -0.22), Vector3(0.14, 0.03, 0.03), ns_brass, false)
		add_static_box(root_f, "LampStem", Vector3(0.0, 0.69, 0.0), Vector3(0.05, 0.22, 0.05), ns_brass, false)
		add_static_box(root_f, "LampShade", Vector3(0.0, 0.86, 0.0), Vector3(0.24, 0.20, 0.24), ns_shade, false)
		return

	if glb_path.ends_with("kitchen_fridge.glb"):
		var fr_steel: StandardMaterial3D = make_flat_mat(Color(0.74, 0.78, 0.82), 0.38, 0.62)
		var fr_dark: StandardMaterial3D = make_flat_mat(Color(0.18, 0.20, 0.24), 0.52, 0.45)
		add_static_box(root_f, "FridgeCabinet", Vector3(0.0, 0.94, 0.02), Vector3(0.84, 1.86, 0.72), fr_steel, false)
		add_static_box(root_f, "HandleUpper", Vector3(-0.32, 1.50, -0.37), Vector3(0.03, 0.36, 0.04), fr_dark, false)
		add_static_box(root_f, "HandleLower", Vector3(-0.32, 0.78, -0.37), Vector3(0.03, 0.64, 0.04), fr_dark, false)
		add_static_box(root_f, "DispenserRecess", Vector3(0.18, 1.02, -0.35), Vector3(0.20, 0.26, 0.03), fr_dark, false)
		return

	if glb_path.ends_with("tool_chest_red.glb"):
		var tc_red: StandardMaterial3D = make_flat_mat(Color(0.76, 0.16, 0.16), 0.42, 0.38)
		var tc_chrome: StandardMaterial3D = make_flat_mat(Color(0.80, 0.84, 0.88), 0.30, 0.82)
		add_static_box(root_f, "ChestCabinet", Vector3(0.0, 0.58, 0.0), Vector3(0.96, 1.12, 0.50), tc_red, false)
		for dy_i: int in range(5):
			add_static_box(root_f, "DrawerTrim_%d" % dy_i, Vector3(0.0, 0.22 + float(dy_i) * 0.20, -0.26), Vector3(0.84, 0.03, 0.02), tc_chrome, false)
		return

	if glb_path.ends_with("dining_table_set.glb"):
		var dt_wood: StandardMaterial3D = make_textured_mat("wood_planks.png", Color(0.44, 0.29, 0.18), 0.85, 0.78, 0.05)
		var dt_cloth: StandardMaterial3D = make_flat_mat(Color(0.88, 0.84, 0.76), 0.88, 0.02)
		add_static_box(root_f, "DiningTop", Vector3(0.0, 0.74, 0.0), Vector3(1.58, 0.06, 0.94), dt_wood, false)
		add_static_box(root_f, "TableRunner", Vector3(0.0, 0.775, 0.0), Vector3(1.28, 0.01, 0.28), dt_cloth, false)
		for lx: float in [-0.68, 0.68]:
			for lz: float in [-0.38, 0.38]:
				add_static_box(root_f, "TableLeg_%d_%d" % [int(lx * 10.0), int(lz * 10.0)], Vector3(lx, 0.36, lz), Vector3(0.06, 0.72, 0.06), dt_wood, false)
		for cz: float in [-0.52, 0.52]:
			for cx: float in [-0.40, 0.40]:
				add_static_box(root_f, "ChairSeat_%d_%d" % [int(cx * 10.0), int(cz * 10.0)], Vector3(cx, 0.44, cz), Vector3(0.40, 0.04, 0.38), dt_wood, false)
		return

	if glb_path.ends_with("street_sign_post.glb"):
		var sp_pole: StandardMaterial3D = make_flat_mat(Color(0.18, 0.21, 0.26), 0.46, 0.72)
		var sp_green: StandardMaterial3D = make_flat_mat(Color(0.12, 0.44, 0.28), 0.52, 0.18)
		var sp_bol: StandardMaterial3D = make_flat_mat(Color(0.92, 0.72, 0.16), 0.55, 0.16)
		add_static_box(root_f, "SignPole", Vector3(0.0, 1.22, 0.0), Vector3(0.07, 2.44, 0.07), sp_pole, false)
		add_static_box(root_f, "BladeEW", Vector3(0.0, 2.24, 0.0), Vector3(0.64, 0.14, 0.03), sp_green, false)
		add_static_box(root_f, "BladeNS", Vector3(0.0, 2.06, 0.0), Vector3(0.03, 0.14, 0.64), sp_green, false)
		add_static_box(root_f, "CornerBollard", Vector3(0.26, 0.42, 0.0), Vector3(0.14, 0.84, 0.14), sp_bol, false)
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
	var matboard_mat: StandardMaterial3D = make_flat_mat(Color(0.92, 0.90, 0.85), 0.88, 0.02)
	var brass_mat: StandardMaterial3D = make_flat_mat(Color(0.84, 0.68, 0.30), 0.32, 0.84)
	var canvas_mat: StandardMaterial3D = make_flat_mat(canvas_color, 0.85, 0.02)
	var accent_mat: StandardMaterial3D = make_flat_mat(accent_color, 0.75, 0.05)

	add_static_box(art, "FrameBack", Vector3.ZERO, Vector3(size_wh.x, size_wh.y, 0.04), frame_mat, false)
	add_static_box(art, "Matboard", Vector3(0.0, 0.0, 0.014), Vector3(size_wh.x - 0.08, size_wh.y - 0.08, 0.016), matboard_mat, false)
	add_static_box(art, "Canvas", Vector3(0.0, 0.0, 0.020), Vector3(size_wh.x - 0.16, size_wh.y - 0.16, 0.016), canvas_mat, false)
	add_static_box(art, "ArtAccent", Vector3(0.0, -size_wh.y * 0.13, 0.026), Vector3(size_wh.x - 0.22, size_wh.y * 0.26, 0.014), accent_mat, false)
	add_static_box(art, "GalleryBrassBar", Vector3(0.0, size_wh.y * 0.5 + 0.06, 0.06), Vector3(size_wh.x * 0.46, 0.03, 0.04), brass_mat, false)
	apply_visibility_range_recursive(art, 32.0)
	return art


## Non-colliding pleated fabric window drapes + brass curtain rod & finials flanking an X-axis window (0 raycast obstruction on CuttableGlass3D!).
static func add_window_curtains_x(
	parent: Node3D,
	node_name: String,
	wall_pos: Vector3,
	win_center_x: float,
	win_width: float,
	win_sill_y: float,
	win_top_y: float,
	wall_thick: float,
	interior_z_sign: float,
	drape_color: Color = Color(0.48, 0.20, 0.22),
	rod_color: Color = Color(0.78, 0.64, 0.30)
) -> Node3D:
	var c_root: Node3D = Node3D.new()
	c_root.name = node_name
	c_root.position = Vector3(wall_pos.x + win_center_x, 0.0, wall_pos.z + interior_z_sign * (wall_thick * 0.5 + 0.055))
	parent.add_child(c_root)

	var fabric_mat: StandardMaterial3D = make_textured_mat("fabric_rug.png", drape_color, 1.35, 0.90, 0.02)
	var rod_mat: StandardMaterial3D = make_flat_mat(rod_color, 0.34, 0.82)
	var rod_span: float = win_width + 0.78
	var rod_y: float = win_top_y + 0.14
	var drape_top: float = win_top_y + 0.10
	var drape_bot: float = maxf(0.18, win_sill_y - 0.14)
	var drape_h: float = maxf(0.45, drape_top - drape_bot)
	var drape_mid_y: float = (drape_top + drape_bot) * 0.5

	add_static_box(c_root, "CurtainRod", Vector3(0.0, rod_y, 0.0), Vector3(rod_span, 0.036, 0.036), rod_mat, false)
	for side_s: float in [-1.0, 1.0]:
		var s_tag: String = "L" if side_s < 0.0 else "R"
		add_static_box(c_root, "RodFinial_%s" % s_tag, Vector3(side_s * (rod_span * 0.5 + 0.03), rod_y, 0.0), Vector3(0.065, 0.065, 0.065), rod_mat, false)
		var base_x: float = side_s * (win_width * 0.5 + 0.18)
		for pleat_i: int in range(3):
			var px: float = base_x + side_s * (float(pleat_i) * 0.075 - 0.075)
			var pz: float = 0.012 if (pleat_i % 2 == 0) else -0.008
			add_static_box(
				c_root,
				"DrapePleat_%s_%d" % [s_tag, pleat_i],
				Vector3(px, drape_mid_y, pz),
				Vector3(0.082, drape_h, 0.042),
				fabric_mat,
				false
			)
	apply_visibility_range_recursive(c_root, 32.0)
	return c_root


## Spawns a Jolt `PhysicsClutterProp3D` (`traffic_cone`, `cardboard_box`, `glass_bottle`, `ceramic_mug`, `trash_bin`) with safe sleeping fallback.
static func spawn_physics_clutter_prop(
	parent: Node3D,
	node_name: String,
	prop_kind: String,
	local_pos: Vector3,
	rot_y_deg: float = 0.0
) -> Node3D:
	var inst: Node3D = null
	var scene_p: String = "res://entities/interactables/physics_clutter_prop_3d.tscn"
	var script_p: String = "res://entities/interactables/physics_clutter_prop_3d.gd"
	if ResourceLoader.exists(scene_p):
		var ps: PackedScene = load(scene_p) as PackedScene
		if ps != null:
			inst = ps.instantiate() as Node3D
	if inst == null and ResourceLoader.exists(script_p):
		var scr: GDScript = load(script_p) as GDScript
		if scr != null:
			var obj: Variant = scr.new()
			if obj is Node3D:
				inst = obj as Node3D

	if inst != null:
		inst.name = node_name
		inst.position = local_pos
		inst.rotation_degrees.y = rot_y_deg
		if "prop_kind" in inst:
			inst.set("prop_kind", prop_kind)
		parent.add_child(inst)
		if inst.has_method("set_prop_kind"):
			inst.call("set_prop_kind", prop_kind)
		elif inst.has_method("configure_prop_kind"):
			inst.call("configure_prop_kind", prop_kind)
		if inst is RigidBody3D:
			var rb_inst: RigidBody3D = inst as RigidBody3D
			rb_inst.can_sleep = true
			rb_inst.sleeping = true
		apply_visibility_range_recursive(inst, 32.0)
		return inst

	# Safe sleeping RigidBody3D fallback if physics_clutter_prop_3d is not yet compiled on disk
	var rb: RigidBody3D = RigidBody3D.new()
	rb.name = node_name
	rb.position = local_pos
	rb.rotation_degrees.y = rot_y_deg
	rb.collision_layer = 1 << 5
	rb.collision_mask = (1 << 0) | (1 << 1) | (1 << 5) | (1 << 6)
	rb.mass = 1.4
	rb.sleeping = true
	rb.add_to_group("physics_clutter")
	rb.set_meta("prop_kind", prop_kind)
	var bsize: Vector3 = Vector3(0.42, 0.44, 0.42)
	var glb_p: String = "res://assets/models/props/%s.glb" % prop_kind
	match prop_kind:
		"traffic_cone":
			bsize = Vector3(0.36, 0.68, 0.36)
		"cardboard_box":
			bsize = Vector3(0.50, 0.42, 0.46)
		"glass_bottle":
			bsize = Vector3(0.11, 0.32, 0.11)
		"ceramic_mug":
			bsize = Vector3(0.12, 0.13, 0.12)
		"trash_bin":
			bsize = Vector3(0.48, 0.86, 0.48)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = bsize
	cs.shape = box
	cs.position = Vector3(0.0, bsize.y * 0.5, 0.0)
	rb.add_child(cs)
	var glb_n: Node3D = _try_instantiate_glb(glb_p)
	if glb_n != null:
		rb.add_child(glb_n)
	else:
		add_static_box(rb, "ClutterFallbackMesh", Vector3(0.0, bsize.y * 0.5, 0.0), bsize, make_flat_mat(Color(0.76, 0.46, 0.20), 0.72, 0.08), false)
	rb.can_sleep = true
	apply_visibility_range_recursive(rb, 32.0)
	parent.add_child(rb)
	return rb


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
	configure_light_distance_fade(spot, 30.0, 10.0)
	fixture.add_child(spot)

	var fill: OmniLight3D = OmniLight3D.new()
	fill.name = "BounceFill"
	fill.position = Vector3(0.0, -drop_len - 0.78, 0.0)
	fill.light_color = light_color
	fill.light_energy = spot_energy * 0.14
	fill.omni_range = spot_range * 0.50
	fill.omni_attenuation = 1.45
	configure_light_distance_fade(fill, 24.0, 8.0)
	fixture.add_child(fill)

	apply_visibility_range_recursive(fixture, 44.0)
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
	configure_light_distance_fade(spot, 32.0, 12.0)
	root_n.add_child(spot)

	var omni: OmniLight3D = OmniLight3D.new()
	omni.name = "LampLight"
	omni.position = Vector3(arm_dir * 0.65, 4.3, 0.0)
	omni.light_color = light_color
	omni.light_energy = 0.85
	omni.omni_range = 12.5
	configure_light_distance_fade(omni, 30.0, 10.0)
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
	apply_visibility_range_recursive(halo_mi, 44.0)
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
	mmi.add_to_group("wind_grass")
	mmi.set_meta("is_wind_grass", true)
	mmi.set_meta("grass_transforms", valid_xforms)
	apply_visibility_range_recursive(mmi, 36.0)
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
	apply_visibility_range_recursive(mmi, 26.0)
	parent.add_child(mmi)
	return mmi


## Populates subtle drifting golden sunbeam / spotlight dust motes inside Hideout Warehouse or SecretVaultComplex.
static func populate_ambient_dust_motes_multimesh(
	parent: Node3D,
	node_name: String,
	volume_aabb: AABB,
	target_count: int = 80,
	rng_seed: int = 4109,
	mote_tint: Color = Color(1.0, 0.92, 0.74)
) -> MultiMeshInstance3D:
	if _dust_mesh_cache == null:
		var sp: SphereMesh = SphereMesh.new()
		sp.radius = 0.022
		sp.height = 0.044
		sp.radial_segments = 5
		sp.rings = 3
		_dust_mesh_cache = sp

	if _dust_mat_cache == null:
		var d_sh: Shader = Shader.new()
		d_sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;
uniform vec3 dust_color = vec3(1.0, 0.92, 0.74);
varying float v_alpha;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float ph = dot(wp, vec3(2.13, 1.67, 1.91));
	VERTEX.x += sin(TIME * 0.42 + ph) * 0.16;
	VERTEX.y += cos(TIME * 0.31 + ph * 1.2) * 0.14;
	VERTEX.z += cos(TIME * 0.38 + ph * 0.8) * 0.16;
	vec3 vp = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float cam_fade = smoothstep(0.65, 2.2, length(vp)) * (1.0 - smoothstep(16.0, 26.0, length(vp)));
	v_alpha = (0.35 + 0.45 * (0.5 + 0.5 * sin(TIME * 1.35 + ph))) * cam_fade;
}
void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	ALBEDO = dust_color;
	ALPHA = clamp(pow(ndv, 1.6) * v_alpha * 0.48, 0.0, 0.55);
}
"""
		var smat: ShaderMaterial = ShaderMaterial.new()
		smat.shader = d_sh
		_dust_mat_cache = smat

	var inst_mat: ShaderMaterial = _dust_mat_cache.duplicate() as ShaderMaterial
	inst_mat.set_shader_parameter("dust_color", Vector3(mote_tint.r, mote_tint.g, mote_tint.b))

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _dust_mesh_cache
	mm.instance_count = target_count
	for i: int in range(target_count):
		var px: float = rng.randf_range(volume_aabb.position.x, volume_aabb.end.x)
		var py: float = rng.randf_range(volume_aabb.position.y, volume_aabb.end.y)
		var pz: float = rng.randf_range(volume_aabb.position.z, volume_aabb.end.z)
		var sc: float = rng.randf_range(0.75, 1.35)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), Vector3(px, py, pz)))

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = inst_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.add_to_group("ambient_dust_motes")
	apply_visibility_range_recursive(mmi, 26.0)
	parent.add_child(mmi)
	return mmi


static func create_daytime_hideout_environment(parent: Node3D) -> void:
	if parent != null and parent.is_inside_tree():
		register_tree_exit_cleanup(parent.get_tree())
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.name = "DaytimeWorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.26, 0.54, 0.90)
	sky_mat.sky_horizon_color = Color(0.76, 0.85, 0.94)
	sky_mat.ground_bottom_color = Color(0.36, 0.40, 0.45)
	sky_mat.ground_horizon_color = Color(0.72, 0.80, 0.88)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.50
	env.ambient_light_color = Color(1.0, 0.95, 0.86)
	env.ambient_light_energy = 0.56
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ssr_enabled = false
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


static func create_night_heist_environment(parent: Node3D, fog_density_val: float = 0.0085) -> void:
	if parent != null and parent.is_inside_tree():
		register_tree_exit_cleanup(parent.get_tree())
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.name = "NightWorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.018, 0.036, 0.095)
	sky_mat.sky_horizon_color = Color(0.055, 0.105, 0.215)
	sky_mat.ground_bottom_color = Color(0.01, 0.02, 0.04)
	sky_mat.ground_horizon_color = Color(0.04, 0.07, 0.14)
	sky_mat.sun_angle_max = 3.2
	sky_mat.sun_curve = 0.065
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.34
	env.ambient_light_color = Color(0.18, 0.24, 0.38)
	env.ambient_light_energy = 0.58
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Keep SSR conservative/off on normal-mapped concrete tile seams to prevent white SSR firefly speckles (#262 #4); wet_asphalt puddles reflect real lights via GGX specular!
	env.ssr_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.ssao_radius = 1.15
	env.ssao_intensity = 2.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.09, 0.18)
	env.fog_density = fog_density_val
	env.fog_aerial_perspective = 0.36
	env.fog_sky_affect = 0.24
	env.glow_enabled = true
	env.glow_intensity = 0.50
	env.glow_bloom = 0.13
	env_node.environment = env
	parent.add_child(env_node)

	var moon: DirectionalLight3D = DirectionalLight3D.new()
	moon.name = "CrispMoonLight"
	moon.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
	moon.light_color = Color(0.68, 0.82, 1.0)
	moon.light_energy = 0.78
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	moon.light_angular_distance = 0.55
	moon.shadow_blur = 1.35
	parent.add_child(moon)


static func add_night_sky_moon_and_stars(parent: Node3D) -> Node3D:
	if parent.get_node_or_null("NightCelestialDome") != null:
		return parent.get_node_or_null("NightCelestialDome") as Node3D
	var dome: Node3D = Node3D.new()
	dome.name = "NightCelestialDome"
	parent.add_child(dome)

	# Wave G2 (#245 #4): 28 deg street-level framing elevation & -24 deg azimuth offset (completely clear of top-center WantedBar!)
	var moon_el: float = deg_to_rad(28.0)
	var moon_az: float = deg_to_rad(-24.0)
	var moon_dir: Vector3 = Vector3(cos(moon_el) * sin(moon_az), sin(moon_el), -cos(moon_el) * cos(moon_az)).normalized()
	var moon_pos: Vector3 = moon_dir * 215.0

	var moon_mi: MeshInstance3D = MeshInstance3D.new()
	moon_mi.name = "CelestialMoonDisc"
	var moon_sp: SphereMesh = SphereMesh.new()
	moon_sp.radius = 7.6
	moon_sp.height = 15.2
	moon_sp.radial_segments = 20
	moon_sp.rings = 10
	moon_mi.mesh = moon_sp
	moon_mi.position = moon_pos
	moon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var moon_mat: StandardMaterial3D = StandardMaterial3D.new()
	moon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	moon_mat.disable_fog = true
	moon_mat.albedo_color = Color(0.94, 0.97, 1.0, 1.0)
	moon_mi.material_override = moon_mat
	dome.add_child(moon_mi)

	# Soft Radial Fresnel MoonCoronaHalo framing CelestialMoonDisc (0 hard outer rim, fades smoothly at dawn)
	var halo_mi: MeshInstance3D = MeshInstance3D.new()
	halo_mi.name = "MoonCoronaHalo"
	var halo_sp: SphereMesh = SphereMesh.new()
	halo_sp.radius = 18.2
	halo_sp.height = 36.4
	halo_sp.radial_segments = 20
	halo_sp.rings = 10
	halo_mi.mesh = halo_sp
	halo_mi.position = moon_pos
	halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo_sh: Shader = Shader.new()
	halo_sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;
uniform float dawn_fade : hint_range(0.0, 1.0) = 1.0;
void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float corona = pow(ndv, 3.35);
	ALBEDO = mix(vec3(0.36, 0.56, 0.92), vec3(0.84, 0.92, 1.0), corona);
	ALPHA = clamp(corona * 0.42 * dawn_fade, 0.0, 0.48);
}
"""
	var halo_smat: ShaderMaterial = ShaderMaterial.new()
	halo_smat.shader = halo_sh
	halo_mi.material_override = halo_smat
	dome.add_child(halo_mi)

	# Subtle non-blooming starry sky MultiMeshInstance3D across upper hemisphere (`y >= 55m`)
	var star_sp: SphereMesh = SphereMesh.new()
	star_sp.radius = 0.34
	star_sp.height = 0.68
	star_sp.radial_segments = 5
	star_sp.rings = 3

	var star_sh: Shader = Shader.new()
	star_sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;
uniform float dawn_fade : hint_range(0.0, 1.0) = 1.0;
varying float v_twinkle;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float ph = dot(wp, vec3(0.13, 0.27, 0.19));
	v_twinkle = (0.52 + 0.48 * sin(TIME * 1.85 + ph)) * dawn_fade;
}
void fragment() {
	ALBEDO = vec3(0.78, 0.88, 1.0);
	ALPHA = clamp(v_twinkle * 0.76, 0.0, 1.0);
}
"""
	var star_smat: ShaderMaterial = ShaderMaterial.new()
	star_smat.shader = star_sh

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9421
	var star_cnt: int = 165
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = star_sp
	mm.instance_count = star_cnt
	for i: int in range(star_cnt):
		var az: float = rng.randf_range(0.0, TAU)
		var el: float = rng.randf_range(deg_to_rad(18.0), deg_to_rad(78.0))
		var dist: float = rng.randf_range(225.0, 260.0)
		var dir: Vector3 = Vector3(cos(el) * cos(az), sin(el), cos(el) * sin(az))
		var sc: float = rng.randf_range(0.55, 1.35)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), dir * dist))

	var star_mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	star_mmi.name = "CelestialStarfield"
	star_mmi.multimesh = mm
	star_mmi.material_override = star_smat
	star_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.add_child(star_mmi)
	return dome


## Stacked slatted Euro shipping pallets (`1.20 x 0.14 x 0.80m`) with optional strapped cargo crate for warehouse corners.
static func add_wooden_pallet_stack(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	rot_y_deg: float,
	pallet_tiers: int,
	with_strapped_crate: bool,
	wood_mat: Material,
	strap_mat: Material
) -> Node3D:
	var tiers: int = maxi(pallet_tiers, 1)
	var p_root: Node3D = Node3D.new()
	p_root.name = node_name
	p_root.position = pos
	p_root.rotation_degrees.y = rot_y_deg
	parent.add_child(p_root)

	var tier_h: float = 0.14
	for t_i: int in range(tiers):
		var base_y: float = float(t_i) * tier_h
		for sx: float in [-0.50, 0.0, 0.50]:
			add_static_box(p_root, "Stringer_%d_%d" % [t_i, int((sx + 1.0) * 10.0)], Vector3(sx, base_y + 0.05, 0.0), Vector3(0.10, 0.10, 0.80), wood_mat, false)
		for slat_i: int in range(5):
			var sz: float = -0.32 + float(slat_i) * 0.16
			add_static_box(p_root, "DeckSlat_%d_%d" % [t_i, slat_i], Vector3(0.0, base_y + 0.12, sz), Vector3(1.20, 0.036, 0.11), wood_mat, false)

	var total_h: float = float(tiers) * tier_h
	if with_strapped_crate:
		var crate_h: float = 0.68
		add_static_box(p_root, "CargoCrate", Vector3(0.0, total_h + crate_h * 0.5, 0.0), Vector3(0.96, crate_h, 0.66), wood_mat, false)
		for strap_x: float in [-0.28, 0.28]:
			add_static_box(p_root, "SteelStrap_%s" % ("L" if strap_x < 0.0 else "R"), Vector3(strap_x, total_h + crate_h * 0.5, 0.0), Vector3(0.035, crate_h + 0.03, 0.68), strap_mat, false)
		total_h += crate_h

	var col_body: StaticBody3D = StaticBody3D.new()
	col_body.name = "PalletCollider"
	col_body.collision_layer = LAYER_WORLD_WALL
	col_body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(1.22, total_h, 0.82)
	cs.shape = box
	cs.position = Vector3(0.0, total_h * 0.5, 0.0)
	col_body.add_child(cs)
	p_root.add_child(col_body)
	apply_visibility_range_recursive(p_root, 38.0)
	return p_root


## Ribbed 200L cylindrical steel industrial oil drum (`r = 0.29m, h = 0.88m`) with rolling hoops & bung cap.
static func add_industrial_oil_drum(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	drum_color: Color = Color(0.18, 0.34, 0.52),
	rim_color: Color = Color(0.68, 0.72, 0.78)
) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = LAYER_WORLD_WALL
	body.collision_mask = 0
	parent.add_child(body)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var cyl_shape: CylinderShape3D = CylinderShape3D.new()
	cyl_shape.radius = 0.30
	cyl_shape.height = 0.88
	cs.shape = cyl_shape
	cs.position = Vector3(0.0, 0.44, 0.0)
	body.add_child(cs)

	var drum_mat: StandardMaterial3D = make_flat_mat(drum_color, 0.48, 0.45)
	var rim_mat: StandardMaterial3D = make_flat_mat(rim_color, 0.36, 0.78)

	var cyl_mi: MeshInstance3D = MeshInstance3D.new()
	cyl_mi.name = "DrumShell"
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 0.285
	cyl.bottom_radius = 0.285
	cyl.height = 0.86
	cyl.radial_segments = 14
	cyl_mi.mesh = cyl
	cyl_mi.position = Vector3(0.0, 0.43, 0.0)
	cyl_mi.material_override = drum_mat
	body.add_child(cyl_mi)

	for ry: float in [0.03, 0.30, 0.57, 0.85]:
		var hoop_mi: MeshInstance3D = MeshInstance3D.new()
		var hoop: CylinderMesh = CylinderMesh.new()
		hoop.top_radius = 0.298
		hoop.bottom_radius = 0.298
		hoop.height = 0.032
		hoop.radial_segments = 14
		hoop_mi.mesh = hoop
		hoop_mi.position = Vector3(0.0, ry, 0.0)
		hoop_mi.material_override = rim_mat
		body.add_child(hoop_mi)

	add_static_box(body, "BungPlug", Vector3(0.14, 0.875, -0.06), Vector3(0.06, 0.03, 0.06), rim_mat, false)
	apply_visibility_range_recursive(body, 38.0)
	return body


## Heavy yellow-and-black striped industrial safety bollard (`h = 0.94m`) with bolted base flange.
static func add_safety_bollard(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	yellow_mat: Material,
	dark_mat: Material
) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = LAYER_WORLD_WALL
	body.collision_mask = 0
	parent.add_child(body)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var cyl_s: CylinderShape3D = CylinderShape3D.new()
	cyl_s.radius = 0.10
	cyl_s.height = 0.94
	cs.shape = cyl_s
	cs.position = Vector3(0.0, 0.47, 0.0)
	body.add_child(cs)

	add_static_box(body, "BaseFlange", Vector3(0.0, 0.02, 0.0), Vector3(0.28, 0.04, 0.28), dark_mat, false)
	var post_mi: MeshInstance3D = MeshInstance3D.new()
	post_mi.name = "BollardPost"
	var post_cyl: CylinderMesh = CylinderMesh.new()
	post_cyl.top_radius = 0.088
	post_cyl.bottom_radius = 0.092
	post_cyl.height = 0.90
	post_cyl.radial_segments = 12
	post_mi.mesh = post_cyl
	post_mi.position = Vector3(0.0, 0.47, 0.0)
	post_mi.material_override = yellow_mat
	body.add_child(post_mi)

	for band_y: float in [0.56, 0.76]:
		var band_mi: MeshInstance3D = MeshInstance3D.new()
		var band_cyl: CylinderMesh = CylinderMesh.new()
		band_cyl.top_radius = 0.094
		band_cyl.bottom_radius = 0.094
		band_cyl.height = 0.085
		band_cyl.radial_segments = 12
		band_mi.mesh = band_cyl
		band_mi.position = Vector3(0.0, band_y, 0.0)
		band_mi.material_override = dark_mat
		body.add_child(band_mi)
	apply_visibility_range_recursive(body, 38.0)
	return body


## Non-colliding galvanized steel wall conduit pipe + saddle clamps & junction box along X or Z walls.
static func add_wall_conduit_pipe_run(
	parent: Node3D,
	node_name: String,
	start_pos: Vector3,
	end_pos: Vector3,
	pipe_mat: Material,
	clamp_mat: Material
) -> Node3D:
	var run_root: Node3D = Node3D.new()
	run_root.name = node_name
	parent.add_child(run_root)

	var mid: Vector3 = (start_pos + end_pos) * 0.5
	var diff: Vector3 = end_pos - start_pos
	var pipe_d: float = 0.055
	var sz: Vector3 = Vector3(
		maxf(absf(diff.x), pipe_d),
		maxf(absf(diff.y), pipe_d),
		maxf(absf(diff.z), pipe_d)
	)
	add_static_box(run_root, "ConduitPipe", mid, sz, pipe_mat, false)
	add_static_box(run_root, "JunctionStart", start_pos, Vector3(0.16, 0.18, 0.11), clamp_mat, false)
	add_static_box(run_root, "JunctionEnd", end_pos, Vector3(0.14, 0.14, 0.10), clamp_mat, false)
	for t_clamp: float in [0.25, 0.50, 0.75]:
		var cp: Vector3 = start_pos.lerp(end_pos, t_clamp)
		add_static_box(run_root, "SaddleClamp_%d" % int(t_clamp * 100.0), cp, Vector3(0.085, 0.085, 0.085), clamp_mat, false)
	apply_visibility_range_recursive(run_root, 36.0)
	return run_root


## Flush street-facing architectural window along a Z-axis wall with warm backlit curtain glow & low-specular lawn light spill.
static func add_backlit_facade_window_z(
	parent: Node3D,
	node_name: String,
	center_pos: Vector3,
	face_sign_x: float,
	win_w_z: float,
	win_h_y: float,
	frame_mat: Material,
	glow_color: Color = Color(1.0, 0.78, 0.44),
	spawn_spill_light: bool = true
) -> Node3D:
	var w_root: Node3D = Node3D.new()
	w_root.name = node_name
	w_root.position = center_pos
	parent.add_child(w_root)

	var pane_mat: StandardMaterial3D = make_flat_mat(
		glow_color.darkened(0.10),
		0.86,
		0.02,
		glow_color,
		0.95
	)
	var shade_top_mat: StandardMaterial3D = make_flat_mat(
		glow_color.darkened(0.42),
		0.90,
		0.02,
		glow_color.darkened(0.35),
		0.42
	)
	var out_x: float = face_sign_x * 0.035

	add_static_box(w_root, "WarmGlassPane", Vector3(out_x, 0.0, 0.0), Vector3(0.03, win_h_y, win_w_z), pane_mat, false)
	add_static_box(w_root, "UpperCurtainValance", Vector3(out_x + face_sign_x * 0.008, win_h_y * 0.28, 0.0), Vector3(0.025, win_h_y * 0.36, win_w_z - 0.04), shade_top_mat, false)
	add_static_box(w_root, "FrameTop", Vector3(out_x + face_sign_x * 0.02, win_h_y * 0.5 + 0.055, 0.0), Vector3(0.09, 0.11, win_w_z + 0.22), frame_mat, false)
	add_static_box(w_root, "SillLedge", Vector3(out_x + face_sign_x * 0.03, -win_h_y * 0.5 - 0.045, 0.0), Vector3(0.13, 0.09, win_w_z + 0.24), frame_mat, false)
	for side_z: float in [-1.0, 1.0]:
		add_static_box(
			w_root,
			"Jamb_%s" % ("N" if side_z < 0.0 else "S"),
			Vector3(out_x + face_sign_x * 0.018, 0.0, side_z * (win_w_z * 0.5 + 0.045)),
			Vector3(0.08, win_h_y + 0.04, 0.09),
			frame_mat,
			false
		)
	add_static_box(w_root, "MullionV", Vector3(out_x + face_sign_x * 0.018, 0.0, 0.0), Vector3(0.04, win_h_y, 0.045), frame_mat, false)
	add_static_box(w_root, "MullionH", Vector3(out_x + face_sign_x * 0.018, -0.04, 0.0), Vector3(0.04, 0.045, win_w_z), frame_mat, false)

	if spawn_spill_light:
		var spill: OmniLight3D = OmniLight3D.new()
		spill.name = "WindowWarmSpill"
		spill.position = Vector3(face_sign_x * 0.62, -0.10, 0.0)
		spill.light_color = glow_color
		spill.light_energy = 0.36
		spill.light_specular = 0.10
		spill.omni_range = 3.8
		spill.omni_attenuation = 1.35
		configure_light_distance_fade(spill, 24.0, 8.0)
		w_root.add_child(spill)
	return w_root


## Wrought-iron porch wall sconce lantern mounted on a Z-axis front facade.
static func add_porch_wall_sconce_z(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	face_sign_x: float,
	iron_mat: Material,
	glow_color: Color = Color(1.0, 0.84, 0.52)
) -> Node3D:
	var sc_root: Node3D = Node3D.new()
	sc_root.name = node_name
	sc_root.position = pos
	parent.add_child(sc_root)

	var glass_mat: StandardMaterial3D = make_flat_mat(glow_color, 0.35, 0.05, glow_color, 1.45)
	add_static_box(sc_root, "WallBackplate", Vector3(0.0, 0.0, 0.0), Vector3(0.03, 0.24, 0.14), iron_mat, false)
	add_static_box(sc_root, "BracketArm", Vector3(face_sign_x * 0.09, -0.04, 0.0), Vector3(0.18, 0.035, 0.04), iron_mat, false)
	add_static_box(sc_root, "LanternGlass", Vector3(face_sign_x * 0.16, 0.05, 0.0), Vector3(0.12, 0.18, 0.12), glass_mat, false)
	add_static_box(sc_root, "LanternCap", Vector3(face_sign_x * 0.16, 0.16, 0.0), Vector3(0.17, 0.04, 0.17), iron_mat, false)

	var omni: OmniLight3D = OmniLight3D.new()
	omni.name = "SconceWarmLight"
	omni.position = Vector3(face_sign_x * 0.38, 0.02, 0.0)
	omni.light_color = glow_color
	omni.light_energy = 0.48
	omni.light_specular = 0.12
	omni.omni_range = 4.2
	configure_light_distance_fade(omni, 25.0, 9.0)
	sc_root.add_child(omni)
	return sc_root


## Collidable painted wood picket front-yard fence span along the Z axis (leaves wide open front walkway gate).
static func add_picket_fence_segment_z(
	parent: Node3D,
	node_name: String,
	fence_x: float,
	z_start: float,
	z_end: float,
	picket_mat: Material
) -> Node3D:
	var z_min: float = minf(z_start, z_end)
	var z_max: float = maxf(z_start, z_end)
	var span_z: float = z_max - z_min
	if span_z < 0.25:
		return null
	var mid_z: float = (z_min + z_max) * 0.5

	var f_body: StaticBody3D = StaticBody3D.new()
	f_body.name = node_name
	f_body.position = Vector3(fence_x, 0.0, mid_z)
	f_body.collision_layer = LAYER_WORLD_WALL
	f_body.collision_mask = 0
	f_body.add_to_group("nav_wall_obstacle")
	f_body.set_meta("nav_box_size", Vector3(0.16, 0.88, span_z))
	parent.add_child(f_body)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(0.14, 0.88, span_z)
	cs.shape = box
	cs.position = Vector3(0.0, 0.44, 0.0)
	f_body.add_child(cs)

	for end_s: float in [-1.0, 1.0]:
		add_static_box(f_body, "FencePost_%s" % ("N" if end_s < 0.0 else "S"), Vector3(0.0, 0.47, end_s * span_z * 0.5), Vector3(0.13, 0.94, 0.13), picket_mat, false)
	add_static_box(f_body, "RailLower", Vector3(0.0, 0.24, 0.0), Vector3(0.05, 0.06, span_z), picket_mat, false)
	add_static_box(f_body, "RailUpper", Vector3(0.0, 0.68, 0.0), Vector3(0.05, 0.06, span_z), picket_mat, false)

	var p_cnt: int = maxi(int(floor(span_z / 0.28)), 2)
	for p_i: int in range(1, p_cnt):
		var local_pz: float = -span_z * 0.5 + (float(p_i) / float(p_cnt)) * span_z
		add_static_box(f_body, "Picket_%d" % p_i, Vector3(0.02, 0.43, local_pz), Vector3(0.028, 0.82, 0.085), picket_mat, false)
	return f_body


## Collidable luxury wrought-iron & stone-pillar estate fence span along the Z axis (leaves wide open driveway & foyer gates).
static func add_wrought_iron_fence_segment_z(
	parent: Node3D,
	node_name: String,
	fence_x: float,
	z_start: float,
	z_end: float,
	iron_mat: Material,
	pillar_mat: Material,
	cap_mat: Material
) -> Node3D:
	var z_min: float = minf(z_start, z_end)
	var z_max: float = maxf(z_start, z_end)
	var span_z: float = z_max - z_min
	if span_z < 0.35:
		return null
	var mid_z: float = (z_min + z_max) * 0.5

	var f_body: StaticBody3D = StaticBody3D.new()
	f_body.name = node_name
	f_body.position = Vector3(fence_x, 0.0, mid_z)
	f_body.collision_layer = LAYER_WORLD_WALL
	f_body.collision_mask = 0
	f_body.add_to_group("nav_wall_obstacle")
	f_body.set_meta("nav_box_size", Vector3(0.28, 1.34, span_z))
	parent.add_child(f_body)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(0.22, 1.34, span_z)
	cs.shape = box
	cs.position = Vector3(0.0, 0.67, 0.0)
	f_body.add_child(cs)

	for end_s: float in [-1.0, 1.0]:
		var p_tag: String = "N" if end_s < 0.0 else "S"
		var pz_off: float = end_s * span_z * 0.5
		add_static_box(f_body, "StonePillar_%s" % p_tag, Vector3(0.0, 0.68, pz_off), Vector3(0.32, 1.36, 0.32), pillar_mat, false)
		add_static_box(f_body, "GoldCap_%s" % p_tag, Vector3(0.0, 1.40, pz_off), Vector3(0.38, 0.08, 0.38), cap_mat, false)

	add_static_box(f_body, "StonePlinth", Vector3(0.0, 0.11, 0.0), Vector3(0.22, 0.22, span_z), pillar_mat, false)
	add_static_box(f_body, "IronRailLow", Vector3(0.0, 0.30, 0.0), Vector3(0.05, 0.05, span_z), iron_mat, false)
	add_static_box(f_body, "IronRailTop", Vector3(0.0, 1.18, 0.0), Vector3(0.05, 0.05, span_z), iron_mat, false)

	var bar_cnt: int = maxi(int(floor(span_z / 0.26)), 3)
	for b_i: int in range(1, bar_cnt):
		var bz: float = -span_z * 0.5 + (float(b_i) / float(bar_cnt)) * span_z
		add_static_box(f_body, "IronSpear_%d" % b_i, Vector3(0.0, 0.76, bz), Vector3(0.032, 1.06, 0.032), iron_mat, false)
	return f_body


## Flush non-colliding stone/marble stepping walkway slabs connecting front porch to sidewalk along X.
static func add_stone_walkway_slabs_x(
	parent: Node3D,
	node_name: String,
	x_from: float,
	x_to: float,
	center_z: float,
	width_z: float,
	stone_mat: Material,
	border_mat: Material = null
) -> Node3D:
	var w_root: Node3D = Node3D.new()
	w_root.name = node_name
	parent.add_child(w_root)

	var x_min: float = minf(x_from, x_to)
	var x_max: float = maxf(x_from, x_to)
	var span_x: float = x_max - x_min
	if span_x < 0.25:
		return w_root

	var slab_cnt: int = maxi(int(round(span_x / 0.72)), 2)
	var step_x: float = span_x / float(slab_cnt)
	for s_i: int in range(slab_cnt):
		var sx: float = x_min + (float(s_i) + 0.5) * step_x
		add_static_box(w_root, "WalkSlab_%d" % s_i, Vector3(sx, 0.018, center_z), Vector3(step_x * 0.84, 0.024, width_z), stone_mat, false)
	if border_mat != null:
		for bz_s: float in [-1.0, 1.0]:
			add_static_box(
				w_root,
				"WalkCurb_%s" % ("N" if bz_s < 0.0 else "S"),
				Vector3((x_min + x_max) * 0.5, 0.020, center_z + bz_s * (width_z * 0.5 + 0.05)),
				Vector3(span_x, 0.028, 0.07),
				border_mat,
				false
			)
	return w_root


## Flush non-colliding amber-and-charcoal hazard floor striping framing dual-beam security laser gates.
static func add_laser_hazard_floor_striping(
	parent: Node3D,
	node_name: String,
	gate_center: Vector3,
	span_along_z: bool,
	span_len: float,
	offset_from_beam: float = 0.54
) -> Node3D:
	var h_root: Node3D = Node3D.new()
	h_root.name = node_name
	h_root.position = Vector3(gate_center.x, 0.025, gate_center.z)
	parent.add_child(h_root)

	var dark_plate_mat: StandardMaterial3D = make_flat_mat(Color(0.10, 0.11, 0.14), 0.78, 0.16)
	var amber_stripe_mat: StandardMaterial3D = make_flat_mat(
		Color(0.98, 0.74, 0.16), 0.62, 0.12, Color(0.86, 0.56, 0.08), 0.36
	)

	var stripe_cnt: int = maxi(int(floor(span_len / 0.42)), 4)
	for side_s: float in [-1.0, 1.0]:
		var s_tag: String = "A" if side_s < 0.0 else "B"
		if span_along_z:
			add_static_box(h_root, "HazardPlate_%s" % s_tag, Vector3(side_s * offset_from_beam, 0.0, 0.0), Vector3(0.30, 0.010, span_len), dark_plate_mat, false)
			for i: int in range(stripe_cnt):
				var pz: float = -span_len * 0.5 + (float(i) + 0.5) * (span_len / float(stripe_cnt))
				add_static_box(h_root, "AmberBar_%s_%d" % [s_tag, i], Vector3(side_s * offset_from_beam, 0.004, pz), Vector3(0.24, 0.012, 0.20), amber_stripe_mat, false)
		else:
			add_static_box(h_root, "HazardPlate_%s" % s_tag, Vector3(0.0, 0.0, side_s * offset_from_beam), Vector3(span_len, 0.010, 0.30), dark_plate_mat, false)
			for i: int in range(stripe_cnt):
				var px: float = -span_len * 0.5 + (float(i) + 0.5) * (span_len / float(stripe_cnt))
				add_static_box(h_root, "AmberBar_%s_%d" % [s_tag, i], Vector3(px, 0.004, side_s * offset_from_beam), Vector3(0.20, 0.012, 0.24), amber_stripe_mat, false)
	apply_visibility_range_recursive(h_root, 32.0)
	return h_root


## Non-colliding 360-degree distant multi-tier city skyline & pine ridge silhouettes (`|x| = 68..92m, |z| = 88..112m`) with subtle scattered window grids.
static func add_distant_night_horizon_ring(parent: Node3D) -> Node3D:
	if parent.get_node_or_null("DistantNightSkyline") != null:
		return parent.get_node_or_null("DistantNightSkyline") as Node3D
	var sky_ring: Node3D = Node3D.new()
	sky_ring.name = "DistantNightSkyline"
	parent.add_child(sky_ring)

	var tower_dark_mat: StandardMaterial3D = make_flat_mat(Color(0.035, 0.052, 0.098), 0.94, 0.06)
	var tower_mid_mat: StandardMaterial3D = make_flat_mat(Color(0.052, 0.078, 0.142), 0.92, 0.08)
	var ridge_mat: StandardMaterial3D = make_flat_mat(Color(0.032, 0.068, 0.060), 0.96, 0.0)
	var win_amber_mat: StandardMaterial3D = make_flat_mat(
		Color(0.95, 0.76, 0.44), 0.86, 0.02, Color(0.92, 0.68, 0.34), 0.46
	)
	var win_cyan_mat: StandardMaterial3D = make_flat_mat(
		Color(0.44, 0.76, 0.96), 0.86, 0.02, Color(0.32, 0.66, 0.88), 0.42
	)
	var beacon_red_mat: StandardMaterial3D = make_flat_mat(
		Color(0.94, 0.20, 0.22), 0.55, 0.05, Color(0.90, 0.16, 0.18), 1.15
	)

	# Distant West & East rolling ridge embankments + pine treeline silhouettes
	add_static_box(sky_ring, "HorizonRidgeWest", Vector3(-54.0, 2.1, -4.0), Vector3(11.0, 5.0, 158.0), ridge_mat, false)
	add_static_box(sky_ring, "HorizonRidgeEast", Vector3(54.0, 2.3, -4.0), Vector3(11.0, 5.4, 158.0), ridge_mat, false)
	for tr_i: int in range(8):
		var tz: float = -54.0 + float(tr_i) * 15.5
		add_scenic_prop(sky_ring, "HorizonPineW_%d" % tr_i, Vector3(-45.5 - float(tr_i % 2) * 2.5, 0.0, tz), float(tr_i * 41), "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.6, 0.5), Color(0.10, 0.28, 0.16), false, false, 1.55)
		add_scenic_prop(sky_ring, "HorizonPineE_%d" % tr_i, Vector3(45.5 + float((tr_i + 1) % 2) * 2.5, 0.0, tz + 5.0), float(tr_i * 29), "res://assets/models/props/pine_tree.glb", Vector3(0.5, 2.6, 0.5), Color(0.10, 0.28, 0.16), false, false, 1.55)

	# Multi-tier stepped downtown skyscrapers pushed deep onto the fogged horizon (varied heights, setbacks & scattered small office windows — 0 barcode bars!)
	var tower_specs: Array[Dictionary] = [
		{"pos": Vector3(-34.0, 0.0, -92.0), "size": Vector3(8.5, 19.0, 8.0), "face_z": 1.0, "cyan": false},
		{"pos": Vector3(-19.5, 0.0, -98.0), "size": Vector3(10.5, 31.0, 9.5), "face_z": 1.0, "cyan": true},
		{"pos": Vector3(-4.5, 0.0, -106.0), "size": Vector3(12.5, 42.0, 10.5), "face_z": 1.0, "cyan": false},
		{"pos": Vector3(12.0, 0.0, -96.0), "size": Vector3(9.5, 27.0, 9.0), "face_z": 1.0, "cyan": true},
		{"pos": Vector3(28.5, 0.0, -89.0), "size": Vector3(8.0, 17.5, 7.8), "face_z": 1.0, "cyan": false},
		{"pos": Vector3(-28.0, 0.0, 92.0), "size": Vector3(9.0, 21.0, 8.5), "face_z": -1.0, "cyan": true},
		{"pos": Vector3(-10.5, 0.0, 102.0), "size": Vector3(11.5, 35.0, 9.5), "face_z": -1.0, "cyan": false},
		{"pos": Vector3(8.5, 0.0, 96.0), "size": Vector3(10.0, 26.0, 9.0), "face_z": -1.0, "cyan": true},
		{"pos": Vector3(25.0, 0.0, 88.0), "size": Vector3(8.2, 16.5, 8.0), "face_z": -1.0, "cyan": false},
		{"pos": Vector3(-74.0, 0.0, -32.0), "size": Vector3(9.0, 25.0, 10.5), "face_x": 1.0, "cyan": false},
		{"pos": Vector3(-82.0, 0.0, -4.0), "size": Vector3(11.0, 36.0, 11.5), "face_x": 1.0, "cyan": true},
		{"pos": Vector3(-72.0, 0.0, 24.0), "size": Vector3(8.5, 19.5, 9.5), "face_x": 1.0, "cyan": false},
		{"pos": Vector3(74.0, 0.0, -26.0), "size": Vector3(9.5, 28.0, 10.5), "face_x": -1.0, "cyan": true},
		{"pos": Vector3(84.0, 0.0, 4.0), "size": Vector3(11.5, 38.0, 11.5), "face_x": -1.0, "cyan": false},
		{"pos": Vector3(72.0, 0.0, 28.0), "size": Vector3(8.5, 18.5, 9.5), "face_x": -1.0, "cyan": true},
	]
	for t_i: int in range(tower_specs.size()):
		var spec: Dictionary = tower_specs[t_i]
		var tpos: Vector3 = spec["pos"] as Vector3
		var tsz: Vector3 = spec["size"] as Vector3
		var tmat: Material = tower_mid_mat if (t_i % 2 == 0) else tower_dark_mat
		var alt_mat: Material = tower_dark_mat if (t_i % 2 == 0) else tower_mid_mat
		# Lower architectural podium + main tower shaft + recessed upper penthouse tier
		add_static_box(sky_ring, "SkylinePodium_%d" % t_i, tpos + Vector3(0.0, tsz.y * 0.18 - 0.5, 0.0), Vector3(tsz.x * 1.24, tsz.y * 0.36, tsz.z * 1.22), alt_mat, false)
		add_static_box(sky_ring, "SkylineTower_%d" % t_i, tpos + Vector3(0.0, tsz.y * 0.5 - 0.5, 0.0), tsz, tmat, false)
		var crown_h: float = tsz.y * 0.18
		var crown_off_x: float = (0.12 if (t_i % 3 == 0) else (-0.10 if (t_i % 3 == 1) else 0.0)) * tsz.x
		add_static_box(
			sky_ring, "SkylineCrown_%d" % t_i,
			tpos + Vector3(crown_off_x, tsz.y + crown_h * 0.5 - 0.55, 0.0),
			Vector3(tsz.x * 0.64, crown_h, tsz.z * 0.64),
			alt_mat, false
		)

		# Scattered small individual lit office window panes across a staggered grid (no horizontal barcode bars!)
		var floor_rows: int = clampi(int(tsz.y / 4.6), 3, 7)
		if spec.has("face_z"):
			var fz: float = float(spec["face_z"])
			var wz_face: float = tpos.z + fz * (tsz.z * 0.5 + 0.06)
			for r_i: int in range(floor_rows):
				var wy: float = tsz.y * (0.34 + float(r_i) * (0.56 / float(maxi(floor_rows, 1))))
				for c_i: int in range(-2, 3):
					if ((t_i * 7 + r_i * 5 + c_i * 3 + 11) % 3) != 0:
						continue
					var wx_pane: float = tpos.x + float(c_i) * (tsz.x * 0.17)
					var p_mat: Material = win_cyan_mat if (((r_i + c_i + t_i) % 4 == 0) and bool(spec.get("cyan", false))) else win_amber_mat
					add_static_box(sky_ring, "SkyPaneZ_%d_%d_%d" % [t_i, r_i, c_i + 2], Vector3(wx_pane, wy, wz_face), Vector3(0.92, 0.56, 0.07), p_mat, false)
		elif spec.has("face_x"):
			var fx: float = float(spec["face_x"])
			var wx_face: float = tpos.x + fx * (tsz.x * 0.5 + 0.06)
			for r_i: int in range(floor_rows):
				var wy2: float = tsz.y * (0.34 + float(r_i) * (0.56 / float(maxi(floor_rows, 1))))
				for c_i: int in range(-2, 3):
					if ((t_i * 5 + r_i * 7 + c_i * 3 + 13) % 3) != 0:
						continue
					var wz_pane: float = tpos.z + float(c_i) * (tsz.z * 0.17)
					var p_mat2: Material = win_cyan_mat if (((r_i + c_i + t_i) % 4 == 0) and bool(spec.get("cyan", false))) else win_amber_mat
					add_static_box(sky_ring, "SkyPaneX_%d_%d_%d" % [t_i, r_i, c_i + 2], Vector3(wx_face, wy2, wz_pane), Vector3(0.07, 0.56, 0.92), p_mat2, false)

		if tsz.y >= 30.0:
			add_static_box(sky_ring, "TowerSpire_%d" % t_i, tpos + Vector3(crown_off_x, tsz.y + crown_h + 1.8, 0.0), Vector3(0.20, 4.4, 0.20), tower_mid_mat, false)
			add_static_box(sky_ring, "TowerBeacon_%d" % t_i, tpos + Vector3(crown_off_x, tsz.y + crown_h + 4.1, 0.0), Vector3(0.30, 0.30, 0.30), beacon_red_mat, false)
	return sky_ring
