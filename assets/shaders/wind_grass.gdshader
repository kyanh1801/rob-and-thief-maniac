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
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float height_t = clamp(VERTEX.y / max(blade_height, 0.01), 0.0, 1.0);
	float bend = height_t * height_t;
	float phase_a = TIME * wind_speed + world_origin.x * wind_scale + world_origin.z * (wind_scale * 0.83);
	float phase_b = TIME * (wind_speed * 1.41) - world_origin.z * (wind_scale * 1.17) + world_origin.x * 0.29;
	float gust = 0.72 + 0.28 * sin(TIME * 0.65 + (world_origin.x + world_origin.z) * 0.15);
	VERTEX.x += (sin(phase_a) * 0.75 + cos(phase_b) * 0.25) * wind_strength * gust * bend;
	VERTEX.z += (cos(phase_a * 0.88) * 0.65 + sin(phase_b) * 0.35) * wind_strength * gust * bend;
	VERTEX.y -= abs(sin(phase_a)) * wind_strength * 0.16 * bend;
}

void fragment() {
	ALBEDO = COLOR.rgb * albedo_color.rgb;
	ROUGHNESS = roughness;
	SPECULAR = specular;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
