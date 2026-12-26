shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Aldabra giant tortoise carapace. The relief is real: mesh and maps come from
// tools/tortoise_shell.py, which works out the plates (scutes), their cushions, growth rings and
// seams. normal_map holds the normal in the model's own space (the shell does not bend), mask_map
// R the growth rings (light and dark years), G the pale horn in the seams, B scuffs and wear.
// Mesh: forward = -Z, up = +Y, origin on the ground. UV2.x = 1 on the lip and the underside.

uniform sampler2D normal_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D mask_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 base_color : source_color = vec3(0.235, 0.227, 0.218);
uniform vec3 horn_color : source_color = vec3(0.41, 0.385, 0.35);
uniform vec3 seam_color : source_color = vec3(0.68, 0.585, 0.44);
uniform vec3 scuff_color : source_color = vec3(0.56, 0.52, 0.46);
uniform vec3 dust_color : source_color = vec3(0.5, 0.41, 0.31);

varying vec3 o_nrm;
varying vec3 o_pos;

void vertex() {
	o_nrm = NORMAL;
	o_pos = VERTEX;
}

void fragment() {
	vec3 m = texture(mask_map, UV).rgb;
	vec3 n = normalize(texture(normal_map, UV).rgb * 2.0 - 1.0);
	float under = smoothstep(0.1, 0.9, UV2.x);
	n = normalize(mix(n, normalize(o_nrm), smoothstep(0.0, 0.3, UV2.x)));
	NORMAL = normalize((MODEL_NORMAL_MATRIX * n));
	NORMAL = normalize((VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float years = clamp((m.r - 0.5) * 2.0, -1.0, 1.0);
	vec3 c = mix(base_color, horn_color, clamp(0.2 + years * 0.45, 0.0, 1.0));
	c *= 1.0 + 0.3 * min(years, 0.0);
	c = mix(c, scuff_color, m.b * 0.38);
	// dust lies in the seams and on what looks up near the ground
	float low = 1.0 - smoothstep(0.24, 0.5, o_pos.y);
	c = mix(c, seam_color * (0.8 + 0.4 * m.r), m.g * 0.72);
	c = mix(c, dust_color, low * 0.3 * (0.4 + m.r));
	c = mix(c, vec3(0.1, 0.082, 0.062), under);
	ALBEDO = c;
	ROUGHNESS = clamp(0.62 - 0.12 * m.b + 0.2 * m.g + 0.2 * low + 0.25 * under, 0.0, 1.0);
	SPECULAR = 0.35;
	AO = 1.0 - 0.35 * m.g;
	AO_LIGHT_AFFECT = 0.2;
}
