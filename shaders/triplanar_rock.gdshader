shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://shaders/sea_light.gdshaderinc"

// World-space triplanar material used for granite boulders and bark.

#include "res://shaders/world.gdshaderinc"
#include "res://shaders/weather.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// A surface with maps of its own (tools/pbr.py): the normals (OpenGL), and in one picture
// occlusion (r), roughness (g) and height (b). Without them the bumps are guessed from how bright
// the picture is, which takes every dark grain for a dent.
uniform bool maps = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orh_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float relief = 2.4;
uniform float scale = 0.35;
uniform vec3 tint : source_color = vec3(1.0);
uniform float roughness = 0.75;
uniform float bump = 0.6;
uniform float waterline_effects = 1.0;
uniform float moss = 0.0;
uniform vec3 moss_color : source_color = vec3(0.12, 0.17, 0.05);
// The rain's shadow under the grotto's boulders (weather.gd: _bake_roofs; the same map as in
// rain.gdshader): rock that has rock over it, the way the rain falls, stays dry.
uniform bool rain_roofs = false;
uniform sampler2D rain_roof_map : filter_linear, repeat_disable;
uniform vec4 rain_roof_rect;       // the map's corner (x, z), one over its size
uniform vec4 rain_roof_slants;     // three slants (r, g, b), and the map's level
uniform vec2 rain_lee;             // where the rain is blown to
// (the rest of the island: weather.gd: _isle_mark; rock only, on the level isle_level)
uniform bool isles = false;
uniform sampler2D isle_map : filter_linear, repeat_disable;
uniform vec4 isle_rect;
uniform float isle_level = 0.0;

// Bark goes around a limb, not onto it from the world's sides: the trunks' meshes carry where a
// point is on its limb (tools/bark_uv.py): UV the cosine and sine of the angle around it, UV2 the
// way along it and its circumference, in meters. `scale`: pictures to the meter.
uniform bool limb = false;
// a palm's ring scars, how many to the meter of trunk (0: none). They are drawn here and not
// in the picture: so they run true around a leaning trunk, at distances that never repeat.
uniform float rings = 0.0;

varying flat float limb_seed;
varying vec3 w_pos;
varying vec3 w_nrm;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	limb_seed = fract(dot(MODEL_MATRIX[3].xyz, vec3(0.173, 0.337, 0.219)) + UV2.y * 7.31);
}

vec3 tri_sample(sampler2D tex, vec3 p, vec3 bw) {
	vec3 x = texture(tex, p.zy).rgb;
	vec3 y = texture(tex, p.xz).rgb;
	vec3 z = texture(tex, p.xy).rgb;
	return x * bw.x + y * bw.y + z * bw.z;
}

float tri_noise(vec3 p, vec3 bw) {
	return texture(noise_tex, p.zy).r * bw.x + texture(noise_tex, p.xz).r * bw.y + texture(noise_tex, p.xy).r * bw.z;
}

// The slope of the surface in the world's axes from its normal map, laid on from three sides.
// (The map's green points up the picture, and the picture's rows run along +y and +z: hence the minus.)
vec3 tri_tilt(vec3 p, vec3 bw) {
	vec2 x = texture(normal_tex, p.zy).xy * 2.0 - 1.0;
	vec2 y = texture(normal_tex, p.xz).xy * 2.0 - 1.0;
	vec2 z = texture(normal_tex, p.xy).xy * 2.0 - 1.0;
	return vec3(0.0, -x.y, x.x) * bw.x + vec3(y.x, 0.0, -y.y) * bw.y + vec3(z.x, -z.y, 0.0) * bw.z;
}

float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

float hash1(float x) { return fract(sin(x * 127.1 + 3.7) * 43758.5453); }

// The height (x) of a palm's ring scars at `y` rings along the trunk, and how dark it is there (y):
// each a broad step, worn soft, with a shadowed hollow under it; they wander a little, stand close
// here and wide there, and fade out part of the way around.
vec2 ring_scar(float y, vec2 around) {
	float n1 = texture(noise_tex, around * 0.11 + vec2(y * 0.013, limb_seed)).r - 0.5;
	float n2 = texture(noise_tex, around * 0.53 + vec2(y * 0.06, limb_seed * 1.7)).r - 0.5;
	float t = y + n1 * 1.1 + n2 * 0.32 + around.x * 0.12;
	vec2 sum = vec2(0.0);
	for (int i = -1; i <= 0; i++) {
		float k = floor(t) + float(i);
		float at = k + 0.12 + 0.76 * hash1(k + limb_seed * 91.0);
		float d = t - at;
		// (which side of the trunk it is strongest on, and how much of the way around it goes)
		float turn = hash1(k * 2.3 + limb_seed * 17.0) * TAU;
		float strong = (0.25 + 0.75 * hash1(k * 1.7 + limb_seed * 37.0)) * smoothstep(-1.1, 0.5, dot(around, vec2(cos(turn), sin(turn))) + n2 * 1.6);
		// (a worn step: it rises over a third of the way to the next scar and falls off slowly. Until it
		// was seen from a hand's breadth away in the sun it was so steep that it stood there as an ink line)
		float lip = smoothstep(-0.12, 0.16, d) * (1.0 - smoothstep(0.16, 1.0, d));
		float hollow = smoothstep(-0.42, -0.07, d) * (1.0 - smoothstep(-0.07, 0.13, d));
		sum += vec2(lip - hollow * 0.4, hollow) * strong;
	}
	return sum;
}

void fragment() {
	vec3 n = normalize(w_nrm);
	vec3 bw = pow(abs(n), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec3 p = w_pos * scale;
	vec3 c;
	vec3 c2;
	vec2 luv = vec2(0.0);
	vec2 lx = vec2(0.0);
	vec2 ly = vec2(0.0);
	if (limb) {
		// (as many whole pictures around the limb as fit, and along it at the same measure)
		float reps = max(1.0, round(UV2.y * scale));
		float per_m = reps / max(UV2.y, 0.01);
		float q = max(dot(UV, UV), 1e-4);
		luv = vec2(atan(UV.y, UV.x) / TAU * reps + limb_seed, -UV2.x * per_m + limb_seed * 3.0);
		// (the angle jumps by a whole turn at one place: the change from pixel to pixel is taken from
		// the cosine and sine, which do not, or a seam would show there)
		lx = vec2((UV.x * dFdx(UV.y) - UV.y * dFdx(UV.x)) / q / TAU * reps, -dFdx(UV2.x) * per_m);
		ly = vec2((UV.x * dFdy(UV.y) - UV.y * dFdy(UV.x)) / q / TAU * reps, -dFdy(UV2.x) * per_m);
		c = textureGrad(albedo_tex, luv, lx, ly).rgb;
		c2 = textureGrad(albedo_tex, vec2(luv.x, luv.y * 0.37 + 0.3), vec2(lx.x, lx.y * 0.37), vec2(ly.x, ly.y * 0.37)).rgb;
	} else {
		c = tri_sample(albedo_tex, p, bw);
		c2 = tri_sample(albedo_tex, p * 0.31 + 0.5, bw);
	}
	float macro = tri_noise(w_pos * 0.05, bw);
	c = mix(c, c2, 0.35) * tint * mix(0.8, 1.15, macro);

	vec3 nn;
	vec3 orh = vec3(1.0, roughness, 0.5);
	if (limb) {
		// the limb's own axes on this surface, from how its coordinates change on the screen
		vec3 px = dFdx(w_pos);
		vec3 py = dFdy(w_pos);
		vec3 r1 = cross(py, n);
		vec3 r2 = cross(n, px);
		float way = sign(dot(px, r1));
		vec3 tu = (r1 * lx.x + r2 * ly.x) * way;
		vec3 tv = (r1 * lx.y + r2 * ly.y) * way;
		float big = max(max(dot(tu, tu), dot(tv, tv)), 1e-20);
		tu *= inversesqrt(big);
		tv *= inversesqrt(big);
		// (twigs a few pixels wide: no relief, it would only flicker)
		float fine = 1.0 - smoothstep(0.02, 0.12, max(length(lx), length(ly)));
		vec2 m = (textureGrad(normal_tex, luv, lx, ly).xy * 2.0 - 1.0) * fine;
		vec3 t = tu * m.x - tv * m.y;
		orh = textureGrad(orh_tex, luv, lx, ly).rgb;
		c *= mix(1.0, orh.r, 0.6);
		if (rings > 0.0) {
			float ry = UV2.x * rings + limb_seed * 50.0;
			float rfar = 1.0 - smoothstep(0.12, 0.5, fwidth(UV2.x) * rings);
			vec2 r0 = ring_scar(ry, UV);
			float slope = (ring_scar(ry + 0.04, UV).x - r0.x) / 0.04;
			t += tv * clamp(slope, -5.0, 5.0) * 0.03 * rfar;         // (tv runs down the limb, against ry)
			// (the hollow holds a little dirt, brown and broken up by the grain of the bark, not black)
			float dirt = min(r0.y, 1.0) * (0.45 + 0.9 * (1.0 - smoothstep(0.3, 0.8, orh.b)));
			c *= mix(vec3(1.0), mix(vec3(1.0), vec3(0.74, 0.68, 0.61), min(dirt, 1.0)) * (1.0 + 0.16 * clamp(r0.x, 0.0, 1.0)), rfar);
		}
		nn = normalize(n + t * relief);
	} else if (maps) {
		// (twice: the surface as it is, and three times as large and fainter for the broad forms, which
		// also keeps the eye from finding the pattern again)
		vec3 t = tri_tilt(p, bw) + tri_tilt(p * 0.31 + 0.5, bw) * 0.8;
		// close up: the crystals, the picture again nearly four times finer, in color and relief
		float close = smoothstep(14.0, 1.5, length(VERTEX));
		if (close > 0.0) {
			vec3 q = p * 3.7 + 0.2;
			vec3 fine = tri_sample(albedo_tex, q, bw);
			c *= mix(1.0, clamp(lum(fine) / max(lum(c2), 0.05), 0.45, 1.6), 0.55 * close);
			t += tri_tilt(q, bw) * 0.7 * close;
		}
		t -= n * dot(t, n);
		nn = normalize(n + t * relief);
		orh = tri_sample(orh_tex, p, bw);
		c *= mix(1.0, orh.r, 0.5);
	} else {
	// bump from luminance gradient (cheap)
	float e = 0.02;
	float l0 = lum(tri_sample(albedo_tex, p, bw));
	float lx = lum(tri_sample(albedo_tex, p + vec3(e, 0.0, 0.0), bw));
	float ly = lum(tri_sample(albedo_tex, p + vec3(0.0, e, 0.0), bw));
	float lz = lum(tri_sample(albedo_tex, p + vec3(0.0, 0.0, e), bw));
	vec3 g = vec3(lx - l0, ly - l0, lz - l0) / e;
	g -= n * dot(g, n);
	nn = normalize(n - g * bump * 0.05);
	}

	// streaks of weathering running down the rock
	float streak = texture(noise_tex, vec2(w_pos.x * 0.6 + w_pos.z * 0.6, w_pos.y * 0.05)).r;
	c *= mix(1.0, 0.75, smoothstep(0.55, 0.8, streak) * (1.0 - bw.y));

	float rough = maps || limb ? clamp(roughness + (orh.g - 0.6) * 0.6, 0.35, 1.0) : roughness;
	if (waterline_effects > 0.5) {
		float h = w_pos.y;
		// wet, dark band near the water + algae below
		float wet = 1.0 - smoothstep(0.1, 0.9 + macro * 0.5, h);
		c = mix(c, c * vec3(0.45, 0.43, 0.38), wet);
		float algae = 1.0 - smoothstep(-0.4, 0.15, h);
		c = mix(c, vec3(0.13, 0.15, 0.08), algae * 0.6);
		rough = mix(rough, 0.3, wet * (1.0 - algae));
	}
	// moss / dirt on top surfaces
	float up = smoothstep(0.55, 0.95, n.y) * moss * smoothstep(0.4, 0.6, macro);
	c = mix(c, moss_color, up);

	// wet from the rain: darker, with a sheen (the tops and the weather side most)
	float rw = rain_wet * smoothstep(-0.3, 0.5, n.y) * step(0.05, w_pos.y);
	if (rw > 0.0 && (rain_roofs || isles)) {
		// (wet where the rain reaches it at any of the three slants)
		float reached = 0.0;
		for (int k = 0; k < 3; k++) {
			vec2 ruv = (w_pos.xz + rain_lee * rain_roof_slants[k] * (w_pos.y - rain_roof_slants.w) - rain_roof_rect.xy) * rain_roof_rect.zw;
			vec2 iuv = (w_pos.xz + rain_lee * rain_roof_slants[k] * (w_pos.y - isle_level) - isle_rect.xy) * isle_rect.zw;
			if (rain_roofs && ruv.x > 0.0 && ruv.x < 1.0 && ruv.y > 0.0 && ruv.y < 1.0) {
				reached = max(reached, 1.0 - smoothstep(0.35, 1.0, textureLod(rain_roof_map, ruv, 0.0)[k] - w_pos.y));
			} else if (isles && iuv.x > 0.0 && iuv.x < 1.0 && iuv.y > 0.0 && iuv.y < 1.0) {
				reached = max(reached, 1.0 - smoothstep(0.45, 1.1, textureLod(isle_map, iuv, 0.0)[k] - w_pos.y));
			} else {
				reached = 1.0;
			}
		}
		rw *= reached;
	}
	c *= mix(1.0, 0.6, rw);
	rough = mix(rough, 0.28, rw * 0.8);
	ALBEDO = c;
	// the net of light from the rippled surface (shaders/sea_light.gdshaderinc)
	EMISSION += ALBEDO * sea_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, world_time) * 2.0;
	ROUGHNESS = rough;
	AO = maps || limb ? orh.r : 1.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(nn, 0.0)).xyz);
}
