shader_type spatial;
render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_back, unshaded;

uniform vec4 cyan_color : source_color = vec4(0.18, 0.94, 0.96, 1.0);
uniform vec4 gold_color : source_color = vec4(1.00, 0.82, 0.26, 1.0);
uniform float rim_alpha : hint_range(0.0, 1.0) = 0.35;
uniform float fill_alpha : hint_range(0.0, 0.5) = 0.06;
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.1;
uniform float pulse_speed : hint_range(0.2, 8.0) = 2.6;
uniform float scan_speed : hint_range(0.0, 6.0) = 1.4;

varying vec3 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);

	float pulse = 0.80 + 0.20 * sin(TIME * pulse_speed);
	float scan_wave = 0.5 + 0.5 * sin(v_local_pos.y * 14.0 - TIME * scan_speed * 3.2);
	float scan_band = pow(scan_wave, 6.0);

	float gold_mix = clamp(fresnel * 0.48 + scan_band * 0.52, 0.0, 1.0);
	vec3 col = mix(cyan_color.rgb, gold_color.rgb, gold_mix);

	float alpha = (fill_alpha + (rim_alpha - fill_alpha) * fresnel + 0.07 * scan_band) * pulse;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, rim_alpha);
}
