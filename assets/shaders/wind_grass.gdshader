shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float wind_speed : hint_range(0.0, 6.0) = 1.85;
uniform float wind_strength : hint_range(0.0, 0.35) = 0.075;
uniform float wind_scale : hint_range(0.05, 2.0) = 0.42;
uniform float blade_height : hint_range(0.05, 1.5) = 0.32;
uniform float roughness : hint_range(0.0, 1.0) = 0.88;
uniform float specular : hint_range(0.0, 1.0) = 0.12;

void vertex() {
	vec3 world_origin = MODEL_MATRIX[3].xyz;
	float height_t = clamp(VERTEX.y / max(blade_height, 0.01), 0.0, 1.0);
	float bend = height_t * height_t * wind_strength;
	float phase_a = TIME * wind_speed + world_origin.x * wind_scale + world_origin.z * (wind_scale * 0.83);
	float phase_b = TIME * (wind_speed * 1.41) - world_origin.z * (wind_scale * 1.17) + world_origin.x * 0.29;
	float gust = 0.72 + 0.28 * sin(TIME * 0.65 + (world_origin.x + world_origin.z) * 0.15);
	float sa = sin(phase_a);
	float ca = cos(phase_a);
	float sb = sin(phase_b);
	float cb = cos(phase_b);
	VERTEX.x += (sa * 0.75 + cb * 0.25) * gust * bend;
	VERTEX.z += (ca * 0.65 + sb * 0.35) * gust * bend;
	VERTEX.y -= abs(sa) * 0.16 * bend;
}

void fragment() {
	ALBEDO = COLOR.rgb * albedo_color.rgb;
	ROUGHNESS = roughness;
	SPECULAR = specular;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
