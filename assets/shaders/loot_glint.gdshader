shader_type spatial;
render_mode blend_add, depth_draw_never, unshaded, cull_back;

uniform vec4 glint_color : source_color = vec4(1.0, 0.92, 0.68, 1.0);
uniform float glint_intensity : hint_range(0.0, 1.0) = 0.18;
uniform float cycle_speed : hint_range(0.1, 4.0) = 0.85;
uniform float band_sharpness : hint_range(4.0, 48.0) = 18.0;
uniform float fresnel_power : hint_range(1.0, 8.0) = 3.4;

varying float v_diag;
varying float v_sweep_pos;
varying float v_pulse;

void vertex() {
	v_diag = VERTEX.x * 3.2 + VERTEX.y * 4.1 + VERTEX.z * 2.7;
	float sweep_t = fract(TIME * cycle_speed * 0.35);
	v_sweep_pos = mix(-1.8, 2.6, sweep_t);
	v_pulse = 0.75 + 0.25 * sin(TIME * 2.2);
}

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);
	float band = exp(-abs(v_diag - v_sweep_pos) * band_sharpness);
	float energy = glint_intensity * (band * 0.95 + fresnel * 0.42 * v_pulse);
	ALBEDO = glint_color.rgb * energy;
	ALPHA = clamp(energy, 0.0, 1.0);
}
