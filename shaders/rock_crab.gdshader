shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
#include "res://shaders/sea_light.gdshaderinc"
#include "res://shaders/world.gdshaderinc"

// The rock crab (scripts/rock_crab_model.gd builds it, scripts/rock_crabs.gd moves it). It runs
// sideways along x, its front is +z, the rock is y = 0. Each leg tip is planted on the rock and
// moved through its step, and the knee is put where the leg's two parts meet above the line
// from hip to tip (as in crab.gdshader). `low` presses the animal down onto the rock with the
// legs spread: so it withstands the waves, and so it goes under water.

instance uniform float gait = 0.0;    // step cycle (radians); backward when it runs to its -x side
instance uniform float reach = 0.0;   // half the length of a step (m, in the model's size)
instance uniform float low = 0.3;     // 0 standing tall .. 1 pressed to the rock
instance uniform float feed = 0.0;    // the claws scrape the rock and go to the mouth in turn
instance uniform float wet = 0.0;     // 1: just out of the water
instance uniform float tone = 0.0;    // each animal's own: 0 green and black .. 1 reddish brown
instance uniform float young = 0.0;   // 1: a young one, paler and more spotted

// (the same numbers as in rock_crab_model.gd: keep the two in step)
const float HIP_X[4] = float[4](0.0265, 0.029, 0.0275, 0.0215);
const float HIP_Y = 0.0165;
const float LEG_Z[4] = float[4](0.0165, 0.006, -0.0065, -0.0175);
const float LEG_FAN[4] = float[4](0.72, 0.24, -0.24, -0.72);
const float LEG_REACH[4] = float[4](0.055, 0.066, 0.068, 0.058);
const float L1 = 0.036;
const float L2 = 0.044;

varying vec3 o_pos;
varying vec3 w_pos;
varying vec3 w_nrm;
varying vec3 leg;      // along (m from the hip), across, which leg

float rc_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float rc_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(rc_hash(i), rc_hash(i + vec2(1.0, 0.0)), f.x), mix(rc_hash(i + vec2(0.0, 1.0)), rc_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// scattered spots of uneven size
float rc_spots(vec2 p, float share) {
	p += 0.55 * (vec2(rc_noise(p * 0.9 + 3.1), rc_noise(p * 0.9 + 17.7)) - 0.5) + 0.3 * (vec2(rc_noise(p * 2.7), rc_noise(p * 2.7 + 9.0)) - 0.5);
	vec2 i = floor(p);
	float s = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = i + vec2(float(x), float(y));
			float h = rc_hash(g + 7.7);
			if (h < share) {
				vec2 c = g + 0.2 + 0.6 * vec2(rc_hash(g + 1.3), rc_hash(g + 4.1));
				float r = 0.14 + 0.3 * h / share;
				s = max(s, 1.0 - smoothstep(r * 0.6, r, length(p - c)));
			}
		}
	}
	return s;
}

void vertex() {
	o_pos = VERTEX;
	leg = vec3(0.0);
	float part = COLOR.r;
	float sink = low * 0.0065;
	float bob = sin(gait * 2.0) * 0.0008 * smoothstep(0.004, 0.016, reach);
	if (part > 0.2 && part < 0.6) {
		int id = int(COLOR.g * 3.0 + 0.5);
		float side = COLOR.b > 0.5 ? 1.0 : -1.0;
		vec3 hip = vec3(side * HIP_X[id], HIP_Y - sink + bob, LEG_Z[id]);
		vec3 out_dir = vec3(side * cos(LEG_FAN[id]), 0.0, sin(LEG_FAN[id]));
		vec3 tip = hip + out_dir * LEG_REACH[id] * (1.0 + 0.1 * low);
		tip.y = 0.0;
		// alternating tetrapods: legs 1 and 3 of one side step together with 2 and 4 of the other
		float ph = gait + PI * mod(float(id) + (side > 0.0 ? 1.0 : 0.0), 2.0);
		tip.x += sin(ph) * reach;
		tip.y += max(cos(ph), 0.0) * min(reach * 0.7, 0.009);
		vec3 d = tip - hip;
		float dist = clamp(length(d), 0.015, L1 + L2 - 0.001);
		vec3 dir = normalize(d);
		vec3 u = normalize(vec3(0.0, 1.0, 0.0) - dir * dir.y);
		float a = (L1 * L1 - L2 * L2 + dist * dist) / (2.0 * dist);
		vec3 knee = hip + dir * a + u * sqrt(max(L1 * L1 - a * a, 0.0));
		vec3 w = normalize(cross(dir, u));
		vec3 org = part < 0.4 ? hip : knee;
		vec3 e = part < 0.4 ? normalize(knee - hip) : normalize(hip + dir * dist - knee);
		vec3 v = cross(w, e);
		VERTEX = org + e * UV.x + v * UV.y + w * UV2.x;
		NORMAL = normalize(e * NORMAL.x + v * NORMAL.y + w * NORMAL.z);
		leg = vec3(UV.x + (part < 0.4 ? 0.0 : L1), UV2.x, float(id) + side * 5.0 + 6.0);
	} else {
		VERTEX.y += bob - sink;
		if (part > 0.6) {
			// one claw reaches down and scrapes while the other is at the mouth
			float side = sign(VERTEX.x);
			float s = sin(TIME * 2.7 + tone * 20.0) * side;
			vec3 down = vec3(-0.001 * side, -0.0045 + sink * 0.8, 0.0045);
			vec3 mouth = vec3(-0.0035 * side, 0.0055, -0.0125);
			VERTEX += (down * smoothstep(-0.1, 0.9, s) + mouth * smoothstep(-0.1, 0.9, -s)) * feed * UV2.y;
		}
	}
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float own = tone * 37.0;
	float a = COLOR.a;
	float rough = 0.5;
	vec3 green = vec3(0.009, 0.0145, 0.0105);
	vec3 brown = vec3(0.034, 0.0125, 0.0095);
	vec3 pale = vec3(0.2, 0.225, 0.145);
	vec3 c;
	if (a < 0.1) {
		c = vec3(0.012, 0.009, 0.007);        // the eyes
		rough = 0.12;
	} else if (leg.z > 0.5) {
		// legs: reddish brown marbled with dark green, pale flecks, the points paler
		vec2 q = vec2(leg.x * 260.0, leg.y * 330.0) + leg.z * 9.1 + own;
		float m = rc_noise(q * 0.55) * 0.65 + rc_noise(q * 1.3) * 0.35;
		c = mix(green * 0.9, mix(brown, brown * vec3(1.5, 1.2, 1.1), tone), smoothstep(0.36, 0.62, m + tone * 0.12));
		c = mix(c, pale, rc_spots(q * 0.8, 0.26 + 0.2 * young) * 0.45);
		// (a paler edge along the blade)
		c = mix(c, pale * 0.6, smoothstep(0.0048, 0.0072, abs(leg.y)) * 0.45);
		if (a < 0.9) { c = mix(c, vec3(0.2, 0.07, 0.04), 0.6); }
	} else if (a < 0.4) {
		c = mix(vec3(0.095, 0.015, 0.02), vec3(0.14, 0.028, 0.02), tone);    // the claws: red outside
		c = mix(c, pale, rc_spots(o_pos.xy * 420.0 + own, 0.3) * 0.35);
	} else if (a < 0.6) {
		c = vec3(0.36, 0.33, 0.25);           // the underside
	} else if (a < 0.9) {
		c = vec3(0.62, 0.56, 0.5);            // the claws' white fingertips
	} else {
		// the shell: nearly black, green or purple-brown, fine slanting ridges toward the sides
		// and pale marks strewn over it
		vec2 q = vec2(o_pos.x, o_pos.z - (o_pos.y - 0.02) * smoothstep(0.02, 0.028, o_pos.z) * 1.5);
		float m = rc_noise(q * 150.0 + own) * 0.6 + rc_noise(q * 420.0 + own) * 0.4;
		c = mix(green * 0.8, mix(vec3(0.022, 0.0095, 0.0145), brown, tone * 0.7), smoothstep(0.3, 0.7, m));
		float x = abs(q.x);
		float ridge = sin((x * 0.75 + q.y) * 2300.0) * 0.5 + 0.5;
		float where = smoothstep(0.011, 0.024, x) * smoothstep(0.5, 0.35, abs(m - 0.5) * 0.9);
		float fine = 1.0 - smoothstep(0.0006, 0.002, fwidth(q.x) + fwidth(q.y));
		c = mix(c, pale * 0.75, where * mix(0.22, smoothstep(0.72, 0.95, ridge) * 0.7, fine));
		c = mix(c, pale, rc_spots(q * 330.0 + own, 0.3 + 0.25 * young) * (0.42 + 0.25 * young));
		c = mix(c, pale * 0.8, smoothstep(0.55, 0.75, rc_noise(q * 95.0 + own + 3.0)) * 0.22);
		rough = 0.42;
	}
	c = mix(c, c * 1.7 + vec3(0.012, 0.014, 0.008), young * 0.6);
	float shine = max(wet, 1.0 - smoothstep(sea_level - 0.02, sea_level + 0.1, w_pos.y));
	ALBEDO = c * mix(1.0, 0.8, shine);
	// (a dark shell under a bright sky: with the full gloss it mirrored so much of it that it looked silver)
	ROUGHNESS = mix(rough + 0.12, 0.34, shine * 0.85);
	SPECULAR = mix(0.16, 0.24, shine);
	EMISSION = ALBEDO * sea_light(w_pos, w_nrm, world_time) * 2.0;
}
