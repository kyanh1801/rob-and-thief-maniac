shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 cone_color : source_color = vec4(1.00, 0.14, 0.16, 0.13);
uniform float cone_intensity : hint_range(0.0, 3.0) = 1.0;
uniform float fresnel_power : hint_range(0.5, 6.0) = 1.9;
uniform float near_fade_min : hint_range(0.0, 5.0) = 0.45;
uniform float near_fade_max : hint_range(0.2, 10.0) = 1.85;
uniform float cone_height : hint_range(0.4, 16.0) = 3.8;
uniform float pulse_speed : hint_range(0.0, 8.0) = 2.4;

varying float v_h01;

void vertex() {
	// CylinderMesh local Y runs from -cone_height*0.5 (far open base) to +cone_height*0.5 (camera lens apex)
	v_h01 = clamp((VERTEX.y / max(cone_height, 0.1)) + 0.5, 0.0, 1.0);
}

void fragment() {
	// Grazing Fresnel roll-off eliminates harsh 12-sided polygon facets on ScanConeMesh
	float ndotv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float edge_rolloff = pow(ndotv, fresnel_power);

	// Squared camera near-distance fade in view space (avoids per-pixel sqrt in length(VERTEX))
	float cam_fade = smoothstep(near_fade_min * near_fade_min, near_fade_max * near_fade_max, dot(VERTEX, VERTEX));

	float h01 = clamp(v_h01, 0.0, 1.0);
	float far_fade = smoothstep(0.0, 0.40, h01);
	float apex_fade = 1.0 - smoothstep(0.93, 1.0, h01);
	float axial_atten = far_fade * apex_fade * mix(0.28, 1.0, h01);

	// Subtle optical scan ripple down the beam
	float scan_ripple = 0.88 + 0.12 * sin(h01 * 18.0 - TIME * pulse_speed);

	float alpha = cone_color.a * cone_intensity * edge_rolloff * cam_fade * axial_atten * scan_ripple;
	ALBEDO = cone_color.rgb;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
