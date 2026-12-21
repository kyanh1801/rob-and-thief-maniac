shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 beam_color : source_color = vec4(1.00, 0.86, 0.62, 0.068);
uniform float beam_intensity : hint_range(0.0, 3.0) = 1.0;
uniform float fresnel_power : hint_range(0.5, 6.0) = 1.8;
uniform float near_fade_min : hint_range(0.0, 5.0) = 0.6;
uniform float near_fade_max : hint_range(0.2, 10.0) = 2.2;
uniform float cone_height : hint_range(0.2, 16.0) = 4.55;

varying float v_vert_atten;

void vertex() {
	// Precompute vertical attenuation per-vertex (CylinderMesh local Y -> interpolated smoothly across cone)
	float h01 = clamp((VERTEX.y / max(cone_height, 0.1)) + 0.5, 0.0, 1.0);
	float bottom_fade = smoothstep(0.0, 0.34, h01);
	float top_fade = 1.0 - smoothstep(0.86, 1.0, h01);
	v_vert_atten = bottom_fade * top_fade * mix(0.35, 1.0, h01);
}

void fragment() {
	// Grazing silhouette roll-off eliminates hard CylinderMesh polygon edges from every angle
	float ndotv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float edge_rolloff = pow(ndotv, fresnel_power);

	// Squared view-space camera distance fade (avoids per-pixel sqrt in length(VERTEX) on integrated GPUs)
	float cam_fade = smoothstep(near_fade_min * near_fade_min, near_fade_max * near_fade_max, dot(VERTEX, VERTEX));

	float alpha = beam_color.a * beam_intensity * edge_rolloff * cam_fade * v_vert_atten;
	ALBEDO = beam_color.rgb;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
