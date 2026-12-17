shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 glass_tint : source_color = vec4(0.14, 0.24, 0.34, 0.34);
uniform vec4 rim_tint : source_color = vec4(0.56, 0.84, 1.00, 1.0);
uniform float fresnel_power : hint_range(0.8, 8.0) = 2.8;
uniform float rim_strength : hint_range(0.0, 1.5) = 0.42;
uniform float glass_roughness : hint_range(0.0, 0.5) = 0.08;
uniform float glass_metallic : hint_range(0.0, 1.0) = 0.25;
uniform float sheen_band_intensity : hint_range(0.0, 0.6) = 0.14;

varying vec3 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	vec3 nrm = FRONT_FACING ? normalize(NORMAL) : -normalize(NORMAL);
	float ndotv = clamp(abs(dot(nrm, normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);

	// Subtle diagonal architectural glass reflection streak
	float streak_coord = fract((v_local_pos.x * 1.45 + v_local_pos.y * 1.85) * 0.85);
	float streak = smoothstep(0.42, 0.50, streak_coord) * (1.0 - smoothstep(0.50, 0.58, streak_coord));

	vec3 col = mix(glass_tint.rgb, rim_tint.rgb, clamp(fresnel * rim_strength + streak * sheen_band_intensity, 0.0, 1.0));
	float alpha = clamp(glass_tint.a + fresnel * 0.38 + streak * (sheen_band_intensity * 0.55), 0.10, 0.88);

	ALBEDO = col;
	ROUGHNESS = glass_roughness;
	METALLIC = glass_metallic;
	SPECULAR = 0.90;
	EMISSION = rim_tint.rgb * (fresnel * rim_strength * 0.18 + streak * sheen_band_intensity * 0.12);
	ALPHA = alpha;
}
