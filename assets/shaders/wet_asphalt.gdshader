shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 dry_albedo : source_color = vec4(0.18, 0.20, 0.23, 1.0);
uniform vec4 wet_albedo : source_color = vec4(0.08, 0.10, 0.13, 1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform bool use_textures = true;
uniform float uv_world_scale : hint_range(0.05, 2.0) = 0.36;
uniform float normal_strength : hint_range(0.0, 2.5) = 0.85;
uniform float puddle_scale : hint_range(0.02, 1.0) = 0.14;
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.44;
uniform float dry_roughness : hint_range(0.2, 1.0) = 0.86;
uniform float puddle_roughness : hint_range(0.02, 0.4) = 0.08;
uniform float puddle_metallic : hint_range(0.0, 0.5) = 0.14;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float puddle_fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.54;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(p);
		p = rot * p * 2.03 + vec2(11.7, 5.3);
		amp *= 0.50;
	}
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 wuv = v_world_pos.xz * uv_world_scale;
	vec3 tex_col = use_textures ? texture(albedo_tex, wuv).rgb : vec3(0.55);
	float tex_rough = use_textures ? texture(rough_tex, wuv).r : dry_roughness;

	// Procedural fBm + tire-track depression mask along +/-2.6m street traffic lanes
	float n = puddle_fbm(v_world_pos.xz * puddle_scale);
	float lane_track_w = exp(-pow((abs(v_world_pos.x) - 2.6) * 0.95, 2.0)) * 0.14;
	float thresh = 1.0 - puddle_coverage;
	float puddle_mask = smoothstep(thresh - 0.14, thresh + 0.16, n + lane_track_w);

	vec3 base_dry = dry_albedo.rgb * mix(vec3(1.0), tex_col * 2.1, 0.72);
	vec3 base_wet = wet_albedo.rgb * mix(vec3(1.0), tex_col * 1.65, 0.55);
	ALBEDO = mix(base_dry, base_wet, puddle_mask);

	float final_rough = mix(mix(dry_roughness, tex_rough, 0.55), puddle_roughness, puddle_mask);
	ROUGHNESS = clamp(final_rough, 0.04, 1.0);
	METALLIC = mix(0.03, puddle_metallic, puddle_mask);
	SPECULAR = mix(0.45, 0.88, puddle_mask);

	if (use_textures) {
		// Unpack [-1..1] tangent-space normal, blend with mirror-flat puddle sheet normal, normalize & repack!
		vec3 dry_nrm = normalize(texture(normal_tex, wuv).rgb * 2.0 - 1.0);
		vec3 flat_puddle_nrm = vec3(0.0, 0.0, 1.0);
		vec3 blended_nrm = normalize(mix(dry_nrm, flat_puddle_nrm, puddle_mask * 0.90));
		NORMAL_MAP = blended_nrm * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = normal_strength * (1.0 - puddle_mask * 0.84);
	}
}
