shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, cull_disabled;

// The soft shade under a small animal that stands close to the ground (scripts/rock_crabs.gd):
// the sun's shadow map is too coarse for something of this size and drew it as a stipple.
// A flat quad on the ground, drawn a little toward the eye so that uneven rock does not cut it.

uniform float strength = 0.7;

void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v.xyz -= normalize(v.xyz) * 0.012;
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	ALBEDO = vec3(0.012, 0.014, 0.02);
	ALPHA = strength * (1.0 - smoothstep(0.1, 1.0, r));
}
