shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

// The American cockroach (scripts/cockroach_model.gd builds it, scripts/cockroaches.gd moves it).
// It runs forward (-Z) on y = 0. Three legs at a time carry it: front and hind of one side with
// the middle one of the other. Each foot is planted and the knee put where the leg's two parts
// meet (as in crab.gdshader). The feelers sweep slowly, one after the other.

instance uniform float gait = 0.0;     // step cycle (radians)
instance uniform float stride = 0.0;   // 0 standing .. 1 at a run
instance uniform float sweep = 1.0;    // how lively the feelers are

// (the same numbers as in cockroach_model.gd: keep the two in step)
const float HIP_X = 0.0042;
const float HIP_Y = 0.0042;
const float HIP_Z[3] = float[3](-0.0085, -0.002, 0.004);
const float FAN[3] = float[3](0.75, -0.3, -0.95);
const float REACH[3] = float[3](0.0125, 0.0165, 0.0235);
const float L1[3] = float[3](0.0085, 0.0105, 0.0135);
const float L2[3] = float[3](0.0095, 0.0125, 0.0175);

varying vec3 o_pos;
varying vec2 wing;

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	o_pos = VERTEX;
	wing = UV;
	float part = COLOR.r;
	if (part > 0.2) {
		int id = int(COLOR.g * 2.0 + 0.5);
		float side = COLOR.b > 0.5 ? 1.0 : -1.0;
		vec3 hip = vec3(side * HIP_X, HIP_Y, HIP_Z[id]);
		vec3 tip = hip + vec3(side * cos(FAN[id]), 0.0, -sin(FAN[id])) * REACH[id];
		tip.y = 0.0;
		float ph = gait + PI * mod(float(id) + (side > 0.0 ? 1.0 : 0.0), 2.0);
		tip.z -= sin(ph) * 0.0055 * stride;
		tip.y += max(cos(ph), 0.0) * 0.0025 * stride;
		vec3 d = tip - hip;
		float dist = clamp(length(d), 0.004, L1[id] + L2[id] - 0.0003);
		vec3 dir = normalize(d);
		vec3 u = normalize(vec3(0.0, 1.0, 0.0) - dir * dir.y);
		float a = (L1[id] * L1[id] - L2[id] * L2[id] + dist * dist) / (2.0 * dist);
		vec3 knee = hip + dir * a + u * sqrt(max(L1[id] * L1[id] - a * a, 0.0));
		vec3 w = normalize(cross(dir, u));
		vec3 org = part < 0.4 ? hip : knee;
		vec3 e = part < 0.4 ? normalize(knee - hip) : normalize(hip + dir * dist - knee);
		vec3 v = cross(w, e);
		VERTEX = org + e * UV.x + v * UV.y + w * UV2.x;
		NORMAL = normalize(e * NORMAL.x + v * NORMAL.y + w * NORMAL.z);
	} else if (COLOR.a > 0.2 && COLOR.a < 0.4) {
		float side = VERTEX.x > 0.0 ? 1.0 : -1.0;
		float me = MODEL_MATRIX[3].x * 3.0 + side * 1.7;
		float t = UV2.y;
		float s = sin(TIME * 2.3 + me - t * 1.2) * 0.6 + sin(TIME * 5.1 + me * 2.0 - t * 2.0) * 0.4;
		VERTEX.x += s * 0.011 * t * t * sweep;
		VERTEX.y += (0.5 + 0.5 * sin(TIME * 3.1 + me * 1.3)) * 0.008 * t * t * sweep;
	}
}

void fragment() {
	float a = COLOR.a;
	vec3 c;
	float rough = 0.35;
	if (a < 0.1) {
		c = vec3(0.004);
		rough = 0.15;
	} else if (a < 0.4) {
		c = vec3(0.13, 0.045, 0.016);
		rough = 0.6;
	} else if (a < 0.6) {
		c = mix(vec3(0.085, 0.026, 0.009), vec3(0.17, 0.062, 0.02), smoothstep(0.0, 0.006, abs(o_pos.x)));
	} else if (a < 0.9) {
		// the shield: ocher yellow with two large dark blotches that run together
		float x = abs(o_pos.x);
		float z = o_pos.z + 0.0116;
		float blot = 1.0 - smoothstep(0.0021, 0.0029, length(vec2((x - 0.0021) * 0.8, z)));
		blot = max(blot, (1.0 - smoothstep(0.0006, 0.0012, x)) * step(-0.001, z));
		c = mix(vec3(0.42, 0.2, 0.06), vec3(0.06, 0.017, 0.007), blot);
		c = mix(c, vec3(0.09, 0.03, 0.01), smoothstep(0.0058, 0.0066, length(vec2(x, z * 1.35))) * 0.7);
		rough = 0.28;
	} else {
		// the wings: glossy red-brown, a net of fine veins that fan out from the shoulder, the
		// left one lying over the right
		float s = wing.x;
		float t = wing.y;
		float seam = 0.12 * (1.0 - t);
		float own = s > seam ? s - seam : seam - s;
		float veins = abs(fract((own * (1.6 - 0.7 * t) + 0.12 * t) * 9.0) - 0.5);
		float near = 1.0 - smoothstep(0.15, 0.5, fwidth(own) * 9.0);
		c = mix(vec3(0.115, 0.029, 0.008), vec3(0.2, 0.062, 0.018), smoothstep(0.1, 0.9, own));
		c *= mix(1.0, 0.74 + 0.4 * smoothstep(0.05, 0.2, veins), near);
		c *= 1.0 - 0.55 * (1.0 - smoothstep(0.0, 0.05, abs(s - seam)));
		c = mix(c, vec3(0.3, 0.12, 0.035), smoothstep(0.82, 1.0, abs(s)) * 0.6);
		rough = 0.24;
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
}
