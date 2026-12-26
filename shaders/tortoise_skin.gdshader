shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Skin of the Aldabra giant tortoises, on the mesh of tools/tortoise_body.py, which works out plates,
// folds and grain. mask_map: R tone (very dark in the mouth and nostrils), G seams and creases, where
// dust sits, B horn (beak, claws, the large plates). UV2.x = 1 marks the eyes; there UV2.y is the
// angle from the middle of the eye in half turns.

uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D mask_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 skin_color : source_color = vec3(0.40, 0.37, 0.335);
uniform vec3 plate_color : source_color = vec3(0.285, 0.28, 0.275);
uniform vec3 dust_color : source_color = vec3(0.60, 0.49, 0.37);
uniform vec3 iris_color : source_color = vec3(0.17, 0.11, 0.065);
uniform float dust = 1.0;

varying vec3 o_pos;

void vertex() {
	o_pos = VERTEX;
}

void fragment() {
	vec3 m = texture(mask_map, UV).rgb;
	if (UV2.x > 0.5) {
		// nearly black, a dark brown iris around the pupil
		float r = UV2.y;
		ALBEDO = mix(vec3(0.004), iris_color * 0.55, smoothstep(0.085, 0.10, r) * (1.0 - smoothstep(0.16, 0.21, r)));
		ROUGHNESS = 0.06;
		SPECULAR = 0.6;
	} else {
		float tone = m.r * 2.0;
		vec3 c = mix(skin_color, plate_color, m.b) * tone;
		// dust: in the seams and folds, more of it toward the ground
		float low = 1.0 - smoothstep(0.02, 0.36, o_pos.y);
		float open = smoothstep(0.1, 0.4, m.r);
		c = mix(c, dust_color * (0.55 + 0.45 * tone), clamp(m.g * (0.5 + 0.3 * low) + 0.16 * low * (1.0 - 0.6 * m.b), 0.0, 0.85) * dust * open);
		ALBEDO = c;
		NORMAL_MAP = texture(normal_map, UV).rgb;
		NORMAL_MAP_DEPTH = 1.0;
		ROUGHNESS = clamp(0.86 - 0.34 * m.b + 0.1 * m.g, 0.0, 1.0);
		SPECULAR = 0.35;
		AO = mix(1.0, 0.72, m.g) * mix(0.4, 1.0, open);
		AO_LIGHT_AFFECT = 0.25;
	}
}
