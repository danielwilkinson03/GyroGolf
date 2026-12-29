shader_type spatial;
// The whole course surface. Patches of one flat grid are lifted to the ground height; neighbours of a
// different size blend into each other near the edge ("morph"), so there are no cracks or pops.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "course.gdshaderinc"

uniform sampler2DArray ground_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray ground_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 water_color : source_color = vec3(0.10, 0.17, 0.15);

varying vec3 world;
varying float baked_sun;
varying float far_away;

const float FAIRWAY = 0.0;
const float GREEN = 1.0;
const float ROUGH = 2.0;
const float SAND = 3.0;
const float WOODS = 4.0;
const float PATH = 5.0;
const float DRY = 6.0;

void vertex() {
	float size = INSTANCE_CUSTOM.x;
	float range = INSTANCE_CUSTOM.y;
	vec2 grid = VERTEX.xz * 32.0;
	vec2 p = MODEL_MATRIX[3].xz + VERTEX.xz * size;
	vec3 cam = CAMERA_POSITION_WORLD;
	float dist = length(vec3(p.x - cam.x, INSTANCE_CUSTOM.z, p.y - cam.z));       // z: how high the camera is above the ground
	float morph = clamp((dist / range - 0.72) / 0.24, 0.0, 1.0);
	p -= mod(grid, 2.0) * (size / 32.0) * morph;
	world = vec3(p.x, ground_height(p), p.y);
	VERTEX = world - MODEL_MATRIX[3].xyz;         // patches are moved, never turned
	NORMAL = vec3(0.0, 1.0, 0.0);
}

// What still water mirrors besides the sky: walks along the mirrored line of sight until it meets a bank or a tree.
// Returns the colour of it, and in a how much of the sky it hides.
vec4 mirrored(vec3 from, vec3 dir, float jitter) {
	float t = 3.0 * (1.0 + 0.15 * jitter);
	for (int i = 0; i < 26; i++) {
		vec3 q = from + dir * t;
		float bank = textureLod(course_height, course_uv(q.xz), 0.0).r;
		float top = bank + textureLod(course_shade, shade_uv(q.xz), 0.0).b * 255.0 * 0.16;
		float over = (top - q.y) / (0.3 + 0.02 * t);
		if (over > 0.0) {
			float leaf = smoothstep(0.0, 1.5, top - bank) * step(bank, q.y);
			vec3 c = mix(vec3(0.060, 0.092, 0.026), mix(vec3(0.030, 0.048, 0.016), vec3(0.055, 0.045, 0.032), course_season.y), leaf);
			return vec4(c, min(over, 1.0));
		}
		t *= 1.15;
	}
	return vec4(0.0);
}

struct Layer { vec3 color; vec3 normal; float height; };

Layer read_layer(float layer, vec2 uv, vec2 dx, vec2 dy) {
	Layer l;
	l.color = textureGrad(ground_albedo, vec3(uv, layer), dx, dy).rgb;
	vec3 d = textureGrad(ground_detail, vec3(uv, layer), dx, dy).rgb;
	l.normal = vec3(d.rg * 2.0 - 1.0, 1.0);
	l.height = d.b;
	return l;
}

// Two differently turned copies of a tile, swapped by noise, hide the repeats.
Layer untiled(float layer, vec2 p, vec4 slope, float metres, float pick) {
	vec2 uv = p / metres;
	// A little sharper than the default, which blurs turf seen at a low angle.
	vec2 dx = slope.xy * 0.65 / metres;
	vec2 dy = slope.zw * 0.65 / metres;
	const mat2 R = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819));
	float w = smoothstep(0.42, 0.58, pick);
	Layer a = read_layer(layer, uv, dx, dy);
	if (w > 0.01) {
		Layer b = read_layer(layer, R * uv * 0.87 + 0.31, R * dx * 0.87, R * dy * 0.87);
		a.color = mix(a.color, b.color, w);
		a.normal = mix(a.normal, b.normal, w);
		a.height = mix(a.height, b.height, w);
	}
	return a;
}

void lay(inout Layer base, Layer top, float distance_in, float soft, float rough_edge) {
	// Grass blades cross an edge unevenly, so the texture height decides who wins near the line.
	float w = smoothstep(-soft, soft, distance_in + (top.height - base.height) * rough_edge);
	base.color = mix(base.color, top.color, w);
	base.normal = mix(base.normal, top.normal, w);
	base.height = mix(base.height, top.height, w);
}

void fragment() {
	vec2 p = world.xz;
	if (distance(p, course_cup.xy) < course_cup.z) {
		discard;
	}
	vec2 uv = course_uv(p);
	vec2 zuv = zone_uv(p);
	vec4 za = zone_a(zuv);
	vec4 zb = zone_b(zuv);
	float dist = length(world - CAMERA_POSITION_WORLD);
	float pick = texture(course_noise, p * 0.07).b;
	float wobble = (texture(course_noise, p * 0.23).a - 0.5);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 up = ground_normal(p);
	float px = clamp(dist * 0.0012, 0.02, 1.5);        // edge softness of about one pixel
	float rough = 0.92;
	float spec = 0.25;

	vec4 slope = vec4(dFdx(p), dFdy(p));
	vec2 drift_here = turf_noise(p);
	// Reading the pictures is most of the cost, so skip every layer that lies fully under another one.
	float over_fairway = max(za.g, max(za.a, zb.r));
	float over_rough = max(over_fairway, max(za.r, max(za.b, zb.g)));
	float full = 0.7 + px;

	Layer g = Layer(vec3(0.05, 0.08, 0.02), vec3(0.0, 0.0, 1.0), 0.5);
	float clump = texture(course_noise, p * 0.11).a;
	if (over_rough < full) {
		// Rough, with longer, paler grass in the deep parts.
		g = untiled(ROUGH, p, slope, 1.8, pick);
		float deep = smoothstep(-1.5, 1.0, zb.b + wobble * 3.0);
		g.color *= mix(1.0, 0.72 + 0.6 * clump, 0.35 + 0.65 * deep);
		g.color = turf_tone(drift_here, g.color, 1.0);
		if (deep > 0.01) {
			Layer d = untiled(DRY, p, slope, 2.4, pick);
			g.color = mix(g.color, mix(g.color * vec3(1.35, 1.15, 0.8), d.color, 0.55 * clump), deep);
		}
		// In a desert nothing is watered beyond the rough: bare ground with dry tufts.
		float bare = course_grid.w * max(deep, smoothstep(-2.5, 1.5, zb.a)) * smoothstep(0.75, 0.45, clump);
		if (bare > 0.01) {
			Layer e = untiled(SAND, p, slope, 3.1, pick);
			e.color *= course_sand * vec3(0.95, 0.82, 0.72) / vec3(0.62, 0.52, 0.37) * 0.42;
			// Low scrub in patches, so it reads as desert and not as a beach.
			float scrub = smoothstep(-0.12, 0.22, drift_here.x * 0.6 + drift_here.y + (clump - 0.5) * 0.3);
			e.color = mix(e.color, vec3(0.13, 0.115, 0.055), scrub * 0.5);
			lay(g, e, (bare - 0.5) * 3.0, 0.8, 0.5);
		}
		float woods = smoothstep(-2.5, 1.5, zb.a + wobble * 5.0) * (1.0 - course_grid.w);
		if (woods > 0.01) {
			Layer w = untiled(WOODS, p, slope, 2.2, pick);
			float keep = smoothstep(0.35, 0.7, clump + 0.25 * (1.0 - woods));   // grass survives in patches
			w.color = mix(w.color, g.color * 0.8, keep * 0.75);
			lay(g, w, (woods - 0.5) * 3.0, 0.8, 0.6);
		}

		if (course_season.x + course_season.y > 0.05) {
			// Fallen leaves lie thick under the trees and thin out beside them.
			float under = 1.0 - textureLod(course_shade, shade_uv(p), 0.0).a;
			float speck = texture(course_noise, p * 1.7).a * 0.6 + texture(course_noise, p * 0.31 + 0.2).b * 0.4;
			float lie = max(course_season.x * 0.7, course_season.y) * under * (1.0 - course_look.z);
			float leaf = smoothstep(1.0 - lie * 0.62, 1.12 - lie * 0.62, speck + 0.22);
			vec3 fresh = mix(vec3(0.21, 0.115, 0.025), vec3(0.15, 0.055, 0.02), clump);
			g.color = mix(g.color, mix(fresh, vec3(0.10, 0.068, 0.038), course_season.y * 0.7) * (0.6 + 0.8 * g.height), leaf * 0.85);
		}

		g.color *= mix(0.62, 1.0, smoothstep(3.0, 26.0, dist));      // shaded by the standing blades drawn near the camera
	}

	// Mown turf.
	vec2 mow = texture(course_mow, uv).rg * 2.0 - 1.0;
	float stripes = length(mow) > 0.3 ? 1.0 : 0.3;      // very short means faint, as on a links
	stripes *= 1.0 - 0.6 * course_season.w * (1.0 - course_sown);             // brown grass barely shows them
	float stripe_width = length(mow) > 0.75 || length(mow) < 0.3 ? 5.5 : 1.3;
	mow = length(mow) > 0.03 ? normalize(mow) : vec2(0.0, 1.0);
	vec2 cross_mow = vec2(-mow.y, mow.x);
	vec2 flat_view = normalize(view.xz + 1e-4);
	vec2 lean = vec2(0.0);
	float first_cut = za.r + 1.8;
	if (first_cut > -0.5 && over_rough < full) {                             // a shorter collar around the fairway
		Layer c = untiled(FAIRWAY, p, slope, 1.5, pick);
		c.color = turf_tone(drift_here, c.color, 0.9) * 0.93;
		lay(g, c, first_cut, max(0.10, px), 0.25);
	}
	if (za.r > -0.5 && over_fairway < full) {
		Layer f = untiled(FAIRWAY, p, slope, 1.1, pick);
		float across = dot(p, cross_mow) / stripe_width;
		float edge = clamp(fwidth(across) * 1.5, 0.02, 0.5);
		float s = abs(fract(across * 0.5) * 2.0 - 1.0);
		float stripe = smoothstep(0.5 - edge, 0.5 + edge, s) * 2.0 - 1.0;
		// The last pass follows the edge, so stripes never end in a point there.
		stripe = mix(-0.25, stripe, smoothstep(1.7, 2.0, za.r)) * stripes;
		float in_fairway = smoothstep(-0.1, 0.1, za.r);
		lean = mow * stripe * in_fairway;
		f.color = turf_tone(drift_here, f.color, 0.65) * vec3(1.16, 1.14, 1.0);
		// Grass bent away from you shows its bright side, bent towards you its dark tips.
		f.color *= 1.0 - 0.13 * dot(flat_view, mow) * stripe + 0.05 * stripe;
		lay(g, f, za.r, max(0.05, px), 0.12);
	}
	// Painted in the same order as Surface.PAINT_ORDER: a path never crosses a green.
	if (zb.g > -0.3) {
		Layer c = untiled(PATH, p, slope, 2.6, pick);
		c.color *= vec3(0.50, 0.49, 0.47) * (0.8 + 0.4 * texture(course_noise, p * 0.05).g);
		lay(g, c, zb.g + wobble * 0.12, max(0.04, px), 0.1);
		rough = mix(rough, 0.85, smoothstep(0.0, 0.1, zb.g));
		lean *= smoothstep(0.1, -0.1, zb.g);
	}
	if (za.b > -0.5) {
		Layer c = untiled(FAIRWAY, p, slope, 0.9, pick);
		c.color = turf_tone(drift_here, c.color, 0.5) * vec3(1.02, 1.04, 0.95);
		lay(g, c, za.b, max(0.05, px), 0.12);
		lean *= smoothstep(0.1, -0.1, za.b);
	}
	if (za.g > -0.5) {
		Layer t = untiled(GREEN, p, slope, 0.55, pick);
		float a1 = abs(fract(dot(p, normalize(mow + cross_mow)) / 2.6) * 2.0 - 1.0);
		float e1 = clamp(fwidth(dot(p, mow)) * 1.2, 0.03, 0.5);
		float stripe = smoothstep(0.5 - e1, 0.5 + e1, a1) * 2.0 - 1.0;
		stripe = mix(-0.25, stripe, smoothstep(0.9, 1.1, za.g)) * stripes;
		t.color = turf_tone(drift_here, t.color, 0.32) * mix(vec3(1.10, 1.24, 1.04), vec3(1.05, 1.02, 0.92), course_season.w);
		t.color *= 1.0 + 0.14 * stripe * (0.5 + dot(flat_view, normalize(mow + cross_mow)));
		t.normal *= vec3(0.5, 0.5, 1.0);
		lay(g, t, za.g, max(0.03, px), 0.06);
		rough = mix(rough, 0.8, smoothstep(0.0, 0.3, za.g));
	}

	if (za.a > -0.6) {
		Layer s = untiled(SAND, p, slope, 1.9, pick);
		s.color *= course_sand / vec3(0.62, 0.52, 0.37) * 0.58;
		// Raked lines, slightly wavy, fading out before they shimmer.
		vec2 rake = normalize(vec2(0.8, 0.6));
		float line = (dot(p, rake) + 0.5 * texture(course_noise, p * 0.006).g + 0.012 * wobble) * TAU / 0.085;
		float near = clamp(1.0 - dist / 16.0, 0.0, 1.0) * smoothstep(0.3, 0.8, za.a);
		s.normal.xy = s.normal.xy * 0.4 + vec2(rake.x, -rake.y) * cos(line) * 0.22 * near;
		s.color *= 1.0 + 0.035 * sin(line) * near;
		// The face under the lip is in its own shade and darker with damp soil.
		float lip = smoothstep(0.55, 0.0, za.a);
		s.color *= mix(vec3(1.0), vec3(0.62, 0.55, 0.45), lip * 0.8);
		lay(g, s, za.a, max(0.03, px), 0.10);
		g.color *= 1.0 - 0.35 * smoothstep(0.35, 0.0, abs(za.a + 0.12)) * (1.0 - smoothstep(-0.05, 0.05, za.a));
		rough = mix(rough, 0.95, smoothstep(0.0, 0.1, za.a));
		lean *= 1.0 - smoothstep(-0.1, 0.1, za.a);
	}

	// Mown grass is never even: tufts a hand wide, then patches a stride wide. Fades where it would shimmer.
	float mown = max(smoothstep(-0.1, 0.1, max(za.r, za.b)), 0.6 * smoothstep(-0.05, 0.05, za.g)) * (1.0 - smoothstep(-0.1, 0.1, za.a));
	if (mown > 0.01) {
		float tufts = texture(course_noise, p * 0.9).a + texture(course_noise, p * 2.3 + 0.4).b - 1.0;
		float patches = texture(course_noise, p * 0.19 + 0.7).a - 0.5;
		g.color *= 1.0 + mown * (tufts * 0.45 * clamp(1.0 - dist / 40.0, 0.0, 1.0) + patches * 0.30 * clamp(1.3 - dist / 90.0, 0.0, 1.0));
		g.color *= mix(1.0, 0.72 + 0.56 * g.height, mown * clamp(1.0 - dist / 14.0, 0.0, 1.0));
	}

	vec3 n = up;
	if (za.a > 0.0) {
		// The sand rises to the lip on every side. The height grid is too coarse to show it, so lean the light.
		vec2 step_uv = vec2(1.0) / course_sizes.xy;
		vec2 inward = vec2(zone_a(zuv + vec2(step_uv.x, 0.0)).a - zone_a(zuv - vec2(step_uv.x, 0.0)).a,
				zone_a(zuv + vec2(0.0, step_uv.y)).a - zone_a(zuv - vec2(0.0, step_uv.y)).a) * 0.5;
		n = normalize(n + vec3(inward.x, 0.0, inward.y) * 0.75 * (1.0 - smoothstep(0.2, 2.6, za.a)));
	}
	float detail = clamp(1.4 - dist / 45.0, 0.25, 1.0);
	n = normalize(n + (vec3(g.normal.x, 0.0, -g.normal.y) * 0.55 * detail) + vec3(lean.x, 0.0, lean.y) * 0.10);

	// Rain darkens and polishes everything but the sand, snow covers it.
	g.color *= 1.0 - 0.25 * course_look.y;
	rough = mix(rough, rough * 0.72, course_look.y);
	float snow = course_look.z * smoothstep(0.25, 0.6, up.y - g.height * 0.25 + wobble * 0.5);
	// A thin fall: mown turf, sand and paths still show through, so you can read the hole.
	float swept = max(max(smoothstep(-0.1, 0.1, za.r) * 0.35, smoothstep(-0.05, 0.05, za.g) * 0.55), max(smoothstep(-0.05, 0.05, za.a) * 0.45, smoothstep(-0.05, 0.05, zb.g) * 0.6));
	snow *= 1.0 - swept * (0.7 + 0.6 * clump);
	g.color = mix(g.color, vec3(0.50, 0.54, 0.60), snow);

	if (zb.r > -0.7) {
		float bank = smoothstep(-0.7, 0.0, zb.r);
		g.color = mix(g.color, vec3(0.07, 0.055, 0.035), bank * 0.75);      // wet mud at the waterline
		rough = mix(rough, 0.45, bank);
		float w = smoothstep(0.0, max(0.04, px), zb.r);
		if (w > 0.0) {
			float t = TIME * 0.035 * (0.6 + course_wind.z);
			vec2 drift = course_wind.xy * t;
			vec2 r1 = texture(course_noise, p * 0.09 - drift).ba - 0.5;
			vec2 r2 = texture(course_noise, p.yx * 0.23 - drift.yx * 1.7).ab - 0.5;
			float calm = (0.04 + 0.16 * course_wind.z) * clamp(35.0 / dist, 0.12, 1.0) * smoothstep(0.0, 2.0, zb.r + 0.4);
			vec3 wn = normalize(vec3((r1 + r2 * 0.7).x * calm, 1.0, (r1 + r2 * 0.7).y * calm));
			vec3 deep_color = mix(water_color * 1.7 + vec3(0.02, 0.02, 0.0), water_color, smoothstep(0.0, 3.5, zb.r));
			g.color = mix(g.color, deep_color * 0.55, w);
			n = normalize(mix(n, wn, w));
			rough = mix(rough, 0.06 + 0.08 * course_wind.z, w);
			spec = mix(spec, 0.5, w);
			if (course_look.w > 60.0) {                 // not on low quality
				vec3 mirror = reflect(-view, normalize(vec3(wn.x, 1.0, wn.z)));
				float jitter = fract((r1.x + r2.y) * 3.0);       // broken up by the ripples, not by a pattern
				vec4 seen = mirrored(world, vec3(mirror.x, max(mirror.y, 0.01), mirror.z), jitter);
				float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(view, wn), 0.0, 1.0), 5.0);
				spec *= 1.0 - seen.a * 0.92 * w;
				g.color += seen.rgb * seen.a * w * sqrt(fresnel) * 0.75;
			}
		}
	}

	vec4 shade = texture(course_shade, shade_uv(p));
	float inside = step(abs(uv.x - 0.5), 0.5) * step(abs(uv.y - 0.5), 0.5);
	float open = mix(1.0, shade.r, inside);
	baked_sun = mix(1.0, shade.g, inside);
	far_away = smoothstep(0.73, 0.96, dist / course_look.w);
	ALBEDO = g.color;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = open * mix(1.0, 0.55 + 0.45 * g.height, 0.6 * detail);
	AO_LIGHT_AFFECT = 0.0;
}

void light() {
	// Real shadows near the camera, precomputed tree shadows farther out where real ones would be too slow.
	float sun = ATTENUATION * mix(1.0, baked_sun, far_away) * cloud_shadow(world.xz);
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * sun * ndl / PI;
	vec3 h = normalize(VIEW + LIGHT);
	float a = max(ROUGHNESS * ROUGHNESS, 0.004);
	float a2 = a * a;
	float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
	float ndv = clamp(dot(NORMAL, VIEW), 0.001, 1.0);
	float q = ndh * ndh * (a2 - 1.0) + 1.0;
	float f = 0.04 + 0.96 * pow(1.0 - clamp(dot(VIEW, h), 0.0, 1.0), 5.0);
	SPECULAR_LIGHT += LIGHT_COLOR * sun * ndl * min(a2 / (PI * q * q) * f / (4.0 * mix(max(ndl, ndv), 1.0, 0.5)), 6.0) * SPECULAR_AMOUNT;
}
