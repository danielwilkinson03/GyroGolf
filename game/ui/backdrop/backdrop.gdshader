shader_type canvas_item;
// A golf hole from the air in low evening sun, for behind the menus. Drawn once, not every frame.

uniform float aspect = 2.2;
uniform float left = 1.36;                // the part of the scene an upright phone shows
uniform float across = 0.45;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.03;
		a *= 0.5;
	}
	return v;
}

// Distance to the middle of the fairway, a gentle S running up the right half.
float centre_x(float y) {
	return aspect - 0.62 + 0.16 * sin(y * 3.6 + 0.4);
}

float blob(vec2 p, vec2 c, vec2 r, float rough) {
	vec2 d = (p - c) / r;
	return (length(d) - 1.0 + (fbm(p * 14.0) - 0.5) * rough) * min(r.x, r.y);
}

float fairway(vec2 p) {
	float w = (0.125 + 0.03 * sin(p.y * 7.0 + 1.0)) * smoothstep(0.2, 0.42, p.y);
	float body = abs(p.x - centre_x(p.y)) - w + (fbm(p * 6.0) - 0.5) * 0.05;
	return max(max(body, 0.3 - p.y), p.y - 1.08);
}

const vec2 GREEN = vec2(-0.55, 0.185);     // x is measured from the right edge

// Two or three overlapping lobes, the way bunkers are cut.
float bunker(vec2 p, vec2 c, float r, float turn) {
	vec2 a = vec2(cos(turn), sin(turn)) * r;
	float d = length(p - c) - r;
	d = min(d, length(p - c - a * 1.15) - r * 0.78);
	d = min(d, length(p - c + a * 0.95 + vec2(a.y, -a.x) * 0.45) - r * 0.66);
	return d + (fbm(p * 30.0) - 0.5) * r * 0.5;
}

float bunkers(vec2 p) {
	float d = bunker(p, vec2(aspect + GREEN.x - 0.165, 0.2), 0.036, 1.3);
	d = min(d, bunker(p, vec2(aspect + GREEN.x + 0.16, 0.265), 0.034, -0.5));
	d = min(d, bunker(p, vec2(centre_x(0.56) - 0.2, 0.55), 0.04, 1.9));
	return min(d, bunker(p, vec2(centre_x(0.66) + 0.19, 0.68), 0.032, 1.2));
}

// Height of the tree canopy at p, 0 where there are no trees.
float canopy(vec2 p, out float tint) {
	float open = min(min(fairway(p), bunkers(p)), length(p - vec2(aspect + GREEN.x, GREEN.y)) - 0.14);
	float best = 0.0;
	tint = 0.0;
	for (int layer = 0; layer < 2; layer++) {
		float cell = layer == 0 ? 0.052 : 0.034;
		vec2 q = p / cell + float(layer) * 7.3;
		vec2 id = floor(q);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 c = id + vec2(float(x), float(y));
				vec2 at = c + 0.2 + 0.6 * vec2(hash(c), hash(c + 17.0));
				vec2 w = (at - float(layer) * 7.3) * cell;
				float o = min(min(fairway(w), bunkers(w)), length(w - vec2(aspect + GREEN.x, GREEN.y)) - 0.14);
				float dense = smoothstep(0.035, 0.2, o) * 1.25 * smoothstep(0.25, 0.6, fbm(w * 3.0) + 0.1);
				if (hash(c + 5.0) > dense) continue;
				float r = 0.45 + 0.3 * hash(c + 9.0);
				float d = length(q - at) / r + (noise(p * 160.0) - 0.5) * 0.3;
				float h = sqrt(max(1.0 - d * d, 0.0)) * r * cell * 20.0;
				if (h > best) {
					best = h;
					tint = hash(c + 31.0);
				}
			}
		}
	}
	return best;
}

void fragment() {
	vec2 p = vec2(left + UV.x * across, UV.y);
	vec2 sun = normalize(vec2(-0.8, -0.45));
	float grain = fbm(p * 90.0);
	float broad = fbm(p * 4.0);

	vec3 c = mix(vec3(0.13, 0.2, 0.085), vec3(0.24, 0.29, 0.12), broad * 0.8 + grain * 0.3);
	float fw = fairway(p);
	float stripe = smoothstep(-0.15, 0.15, sin((p.x - centre_x(p.y)) * 110.0));
	vec3 mown = mix(vec3(0.2, 0.36, 0.11), vec3(0.28, 0.45, 0.15), stripe) * (0.88 + 0.24 * grain);
	c = mix(c, mix(c, mown, 0.5), smoothstep(0.022, 0.018, fw));
	c = mix(c, mown, smoothstep(0.003, -0.003, fw));

	vec2 gp = p - vec2(aspect + GREEN.x, GREEN.y);
	float gd = blob(p, vec2(aspect + GREEN.x, GREEN.y), vec2(0.115, 0.088), 0.35);
	vec3 fringe = vec3(0.25, 0.42, 0.14) * (0.9 + 0.2 * grain);
	float check = smoothstep(-0.1, 0.1, sin(dot(gp, vec2(0.7, 0.7)) * 210.0));
	vec3 green = mix(vec3(0.33, 0.53, 0.2), vec3(0.38, 0.59, 0.23), check) * (0.95 + 0.1 * broad);
	c = mix(c, fringe, smoothstep(0.018, 0.014, gd));
	c = mix(c, green, smoothstep(0.002, -0.002, gd));

	float b = bunkers(p);
	float lip = bunkers(p + sun * 0.012);
	vec3 sand = mix(vec3(0.86, 0.75, 0.53), vec3(0.93, 0.84, 0.64), grain);
	sand *= mix(0.55, 1.0, smoothstep(0.004, -0.006, lip));
	c = mix(c, c * 0.6, smoothstep(0.008, 0.0, b));
	c = mix(c, sand, smoothstep(0.001, -0.002, b));

	// Long shadows: look back toward the sun for something tall.
	float shade = 0.0;
	float t;
	for (int i = 1; i <= 9; i++) {
		float back = float(i) * 0.0085;
		shade = max(shade, smoothstep(0.0, 0.25, canopy(p + sun * back, t) - back * 7.0));
	}
	c *= mix(vec3(1.0), vec3(0.34, 0.42, 0.5), shade * 0.9);

	float tint;
	float h = canopy(p, tint);
	if (h > 0.02) {
		float towards = canopy(p + sun * 0.004, t);
		float light = clamp(0.55 + (h - towards) * 2.2, 0.12, 1.25);
		vec3 leaf = mix(vec3(0.1, 0.17, 0.06), vec3(0.3, 0.32, 0.1), tint * tint);
		c = leaf * light * (0.65 + 0.7 * noise(p * 260.0)) * 1.25;
	}

	// The flag and its long shadow.
	vec2 f = gp - vec2(0.02, -0.01);
	float along = dot(f, -sun);
	float pole = smoothstep(0.0022, 0.0008, abs(dot(f, vec2(-sun.y, sun.x)))) * step(0.0, along) * step(along, 0.085);
	c = mix(c, c * 0.45, pole);
	c = mix(c, vec3(1.0), smoothstep(0.0055, 0.004, length(f)));

	c = mix(vec3(dot(c, vec3(0.3, 0.6, 0.1))), c, 0.86) * vec3(1.12, 1.03, 0.9);
	COLOR = vec4(c, 1.0);
}
