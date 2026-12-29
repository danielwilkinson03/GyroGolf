shader_type spatial;
// Spectators. Each point of a person carries how far it moves in four poses (art/crowd/people.py), so hundreds of
// people clap, cheer and turn their heads without a skeleton between them.
render_mode cull_disabled, specular_disabled, diffuse_lambert;

#include "course.gdshaderinc"

uniform sampler2DArray picture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 watching = vec3(0.0);      // what they look at, in the world
uniform float clapping = 0.0;           // 0 nobody .. 1 everybody
uniform float cheering = 0.0;
uniform float sorry = 0.0;              // a missed putt: they sink a little
uniform float still = 0.0;              // 1 while a player putts
uniform float chilly = 0.0;             // 1 in the cold: darker, warmer clothes

varying flat float layer;
varying flat float kind;
varying flat float own;
varying float shade;

const float SKIN = 1.0;
const float SHIRT = 2.0;
const float TROUSERS = 3.0;
const float HAIR = 4.0;
const float CAP = 5.0;
const float SHOES_LAYER = 10.0;

float pick(float n) {
	return fract(own * n + n * 0.37);
}

vec3 turned(vec3 p, float a) {
	return vec3(p.x * cos(a) + p.z * sin(a), p.y, p.z * cos(a) - p.x * sin(a));
}

void vertex() {
	// Instance data: a random number, skin tone 0 to 3, 1 for a seat, how lively this person is.
	own = INSTANCE_CUSTOM.x;
	kind = floor(COLOR.g * 8.0 + 0.5);
	layer = floor(COLOR.r * 32.0 + 0.5) + (kind == SKIN ? INSTANCE_CUSTOM.y : 0.0);
	vec3 seated = CUSTOM0.xyz;
	vec3 apart = vec3(CUSTOM0.w, CUSTOM1.xy);
	vec3 together = vec3(CUSTOM1.zw, CUSTOM2.x);
	vec3 up = CUSTOM2.yzw;
	float shy = 1.0 - INSTANCE_CUSTOM.w;
	float claps = smoothstep(shy * 0.7, shy * 0.7 + 0.3, clapping);
	float cheers = smoothstep(shy * 0.8, shy * 0.8 + 0.2, cheering);
	claps *= 1.0 - cheers;
	float t = TIME + own * 40.0;
	float beat = 0.5 + 0.5 * sin(t * (17.0 + 6.0 * own));
	// Some stand with their hands held higher, so a row doesn't look like one person copied.
	vec3 idle = together * 0.45 * step(fract(own * 7.0), 0.4) * (1.0 - claps) * (1.0 - cheers);
	vec3 p = VERTEX + seated * INSTANCE_CUSTOM.z + idle + mix(apart, together, beat) * claps + up * cheers;
	float tall = clamp(VERTEX.y / 1.6, 0.0, 1.0);
	p.x += sin(t * 0.8) * 0.022 * tall * tall * (1.0 - 0.8 * still);
	p.x += sin(t * 5.0) * 0.05 * tall * cheers;
	p.y += abs(sin(t * 5.5)) * 0.07 * cheers * (1.0 - INSTANCE_CUSTOM.z);
	p.y -= 0.03 * tall * sorry;
	p.z += 0.05 * tall * tall * sorry;
	// Heads follow the ball, shoulders a little. Now and then someone looks at a neighbour, but not during a putt.
	vec3 to = (inverse(MODEL_MATRIX) * vec4(watching, 1.0)).xyz;
	float yaw = clamp(atan(-to.x, -to.z), -1.1, 1.1);
	yaw += (1.0 - still) * smoothstep(0.75, 0.95, sin(t * 0.23)) * (fract(own * 9.0) < 0.5 ? 0.9 : -0.9);
	float head = COLOR.b;
	vec3 neck = seated * INSTANCE_CUSTOM.z * step(0.5, head);
	p = mix(p, turned(p - neck, yaw * 0.85) + neck, head);
	p = turned(p, yaw * 0.22 * (1.0 - INSTANCE_CUSTOM.z) * (1.0 - head));
	NORMAL = turned(NORMAL, yaw * 0.85 * head);
	// Nobody may stand in front of the lens.
	if (distance(MODEL_MATRIX[3].xz, CAMERA_POSITION_WORLD.xz) < 2.6 && CAMERA_POSITION_WORLD.y - MODEL_MATRIX[3].y < 3.0) {
		p = vec3(0.0);
	}
	VERTEX = p;
	shade = mix(0.55, 1.0, smoothstep(0.0, 0.9, VERTEX.y));
}

vec3 cloth(float n) {
	if (n < 0.24) { return vec3(0.66, 0.66, 0.64); }
	if (n < 0.36) { return vec3(0.03, 0.05, 0.12); }
	if (n < 0.47) { return vec3(0.22, 0.34, 0.52); }
	if (n < 0.55) { return vec3(0.42, 0.05, 0.05); }
	if (n < 0.63) { return vec3(0.06, 0.20, 0.10); }
	if (n < 0.71) { return vec3(0.55, 0.30, 0.33); }
	if (n < 0.79) { return vec3(0.58, 0.44, 0.10); }
	if (n < 0.88) { return vec3(0.20, 0.21, 0.23); }
	return vec3(0.12, 0.32, 0.34);
}

void fragment() {
	vec4 t = texture(picture, vec3(UV, layer));
	vec3 c = t.rgb;
	if (kind == HAIR) {
		if (t.a < 0.35) {
			discard;
		}
		float n = pick(5.3);
		c *= n < 0.35 ? vec3(0.07, 0.05, 0.035) : n < 0.65 ? vec3(0.16, 0.09, 0.045) : n < 0.82 ? vec3(0.42, 0.29, 0.14) : vec3(0.42, 0.40, 0.38);
	} else if (kind == SHIRT) {
		c *= mix(cloth(pick(3.7)), mix(cloth(pick(3.7)), vec3(0.09, 0.10, 0.12), 0.6), chilly) * 1.25;
	} else if (kind == TROUSERS) {
		float n = pick(8.9);
		c *= n < 0.3 ? vec3(0.42, 0.35, 0.24) : n < 0.55 ? vec3(0.05, 0.07, 0.12) : n < 0.8 ? vec3(0.10, 0.16, 0.27) : vec3(0.13, 0.13, 0.14);
	} else if (kind == CAP) {
		c *= pick(6.1) < 0.5 ? vec3(0.75) : cloth(pick(2.9));
	} else if (layer > SHOES_LAYER - 0.5 && layer < SHOES_LAYER + 0.5) {
		// The picture is of red shoes: keep its light and dark.
		float n = pick(4.3);
		c = vec3(c.r) * (n < 0.45 ? vec3(1.1) : n < 0.75 ? vec3(0.10, 0.10, 0.11) : vec3(0.34, 0.21, 0.12));
	}
	ALBEDO = c * (1.0 - 0.15 * course_look.y);
	ROUGHNESS = 0.9;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	AO = shade;
	AO_LIGHT_AFFECT = 0.35;
}
