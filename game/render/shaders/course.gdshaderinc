// What every course shader shares: where the ground is, what grows on it, and how light and shade fall.
// Set as global shader parameters by GroundData and SkyLight, so all materials agree.

global uniform sampler2D course_height : repeat_disable, filter_nearest;      // metres, one texel per height point
global uniform sampler2D course_normal : repeat_disable, filter_linear;       // x, z of the ground normal
global uniform sampler2D course_zone_a : repeat_disable, filter_linear;       // distance to: fairway+tee, green, fringe, bunker
global uniform sampler2D course_zone_b : repeat_disable, filter_linear;       // distance to: water, path, deep rough, woods
global uniform sampler2D course_shade : repeat_disable, filter_linear;        // under trees: open sky, sun, height of the treetops, fallen leaves (1 = none)
global uniform sampler2D course_mow : repeat_disable, filter_nearest;         // mowing direction
global uniform sampler2D course_noise : repeat_enable, filter_linear_mipmap;
global uniform vec4 course_rect;                                              // min x, min z, size x, size z
global uniform vec4 course_grid;                                              // height points across, down, metres between, 1 for desert
global uniform vec4 course_sizes;                                             // metres covered by the zone (x, z) and shade (x, z) pictures
global uniform vec4 course_wind;                                              // direction x, z, strength 0..1, cloud shadow 0..1
global uniform vec4 course_look;                                              // dryness, wetness, snow, metres that real shadows reach
global uniform float course_sown;                                             // 1 = mown grass is kept green through the winter
global uniform vec4 course_season;                                            // leaves turned, leaves fallen, spring green, brown grass (Season.gd)
global uniform float course_evergreen;                                        // share of broadleaf trees that never change
global uniform vec3 course_grass_tint;
global uniform vec3 course_sand;
global uniform vec3 course_cup;                                               // x, z, radius

const float ZONE_REACH = 4.0;     // zone textures hold distances up to this many metres, inside positive

float far_hills(vec2 p) {
	// Gentle hills beyond the mapped ground, but the sea stays flat. Trees.gd has the same sum: keep them equal.
	vec2 lo = course_rect.xy;
	vec2 hi = lo + course_rect.zw;
	float away = length(max(max(lo - p, p - hi), vec2(0.0)));
	if (away <= 0.0) {
		return 0.0;
	}
	float land = 1.0 - smoothstep(0.35, 0.55, textureLod(course_zone_b, (p - course_rect.xy) / course_sizes.xy, 0.0).r);
	float w = clamp(away / 500.0, 0.0, 1.0);
	return land * w * w * (14.0 + 11.0 * sin(p.x * 0.0061 + 1.3) * sin(p.y * 0.0052) + 7.0 * sin(p.x * 0.0137 + p.y * 0.0093));
}

float ground_height(vec2 p) {
	// The same bilinear rule as CourseData.height_at, so what you see is what you hit.
	vec2 g = clamp((p - course_rect.xy) / course_grid.z, vec2(0.0), course_grid.xy - 1.001);
	ivec2 i = ivec2(g);
	g -= vec2(i);
	float a = texelFetch(course_height, i, 0).r;
	float b = texelFetch(course_height, i + ivec2(1, 0), 0).r;
	float c = texelFetch(course_height, i + ivec2(0, 1), 0).r;
	float d = texelFetch(course_height, i + ivec2(1, 1), 0).r;
	return mix(mix(a, b, g.x), mix(c, d, g.x), g.y) + far_hills(p);
}

vec2 course_uv(vec2 p) {
	return (p - course_rect.xy) / course_rect.zw;
}

vec2 zone_uv(vec2 p) {
	return (p - course_rect.xy) / course_sizes.xy;
}

vec2 shade_uv(vec2 p) {
	return (p - course_rect.xy) / course_sizes.zw;
}

vec3 ground_normal(vec2 p) {
	vec2 at = (p - course_rect.xy) / course_grid.z + 0.5;
	vec2 n = texture(course_normal, at / course_grid.xy).rg * 2.0 - 1.0;
	return vec3(n.x, sqrt(max(0.05, 1.0 - dot(n, n))), n.y);
}

vec4 zone_a(vec2 uv) {
	return (textureLod(course_zone_a, uv, 0.0) - 0.5) * 2.0 * ZONE_REACH;
}

vec4 zone_b(vec2 uv) {
	return (textureLod(course_zone_b, uv, 0.0) - 0.5) * 2.0 * ZONE_REACH;
}

// Shadows of the drifting clouds: soft patches a hundred metres wide that cross the course at a walking pace or faster.
float cloud_shadow(vec2 p) {
	vec2 drift = course_wind.xy * TIME * (2.0 + 7.0 * course_wind.z);
	float n = textureLod(course_noise, (p - drift) * 0.0023, 0.0).r;
	return 1.0 - course_wind.w * smoothstep(0.545, 0.625, n);
}

// Slow colour drift over tens of metres: real turf is never one green.
vec2 turf_noise(vec2 p) {
	return vec2(textureLod(course_noise, p * 0.0047, 0.0).g, textureLod(course_noise, p * 0.031 + 0.37, 0.0).b) - 0.5;
}

vec3 turf_tone(vec2 noise, vec3 color, float amount) {
	float v = (noise.x * 0.9 + noise.y * 0.7) * amount;
	color *= 1.0 + v * 0.75;
	color = mix(color, color * vec3(1.35, 1.10, 0.75), clamp(v * 1.1 + course_look.x * 0.5, 0.0, 0.85));
	color *= course_grass_tint;
	// Winter: straw where the grass is left to itself, but greens are kept alive all year.
	float brown = course_season.w * smoothstep(0.38, 0.62, amount) * (1.0 - course_sown * smoothstep(0.97, 0.93, amount)) * clamp(0.85 + noise.y * 0.9 + noise.x * 0.6, 0.0, 1.0);
	return mix(color, dot(color, vec3(0.3, 0.6, 0.1)) * vec3(2.20, 1.82, 1.10), brown * 0.85);
}

// How far this one tree has turned and shed its leaves: neighbours are days apart. `own` is its random number,
// `share` how many of its kind change at all.
vec2 tree_season(float own, float share) {
	float changes = step(1.0 - share * (1.0 - course_evergreen), fract(own * 7.31));
	return changes * smoothstep(vec2(own * 0.5), vec2(own * 0.5 + 0.5), course_season.xy);
}

vec3 leaf_color(vec3 c, float own, float turned, float share) {
	float pick = fract(own * 13.7);
	float light = dot(c, vec3(0.35, 0.55, 0.1)) / 0.085;
	vec3 hue = pick < 0.40 ? vec3(0.36, 0.215, 0.022) : pick < 0.66 ? vec3(0.34, 0.125, 0.018) : pick < 0.92 ? vec3(0.19, 0.085, 0.028) : vec3(0.23, 0.045, 0.020);
	c = mix(c, hue * clamp(light, 0.15, 1.9), turned * 0.94);
	float fresh = course_season.z * share * (1.0 - turned);
	c *= mix(vec3(1.0), vec3(1.30, 1.22, 0.80), fresh);
	return mix(c, mix(vec3(0.62, 0.36, 0.42), vec3(0.66, 0.62, 0.58), step(0.5, fract(pick * 40.0))) * clamp(light, 0.4, 1.3), fresh * step(0.94, pick) * 0.85);      // blossom
}

const float BARE_CARDS = 0.24;    // share of the leaf pictures that turn into bare twigs; impostors.py has the same number

// How solid a pixel of a picture of twigs must be to be drawn. In a small copy of the picture the twigs and the sky
// between them have run together, so there it varies from dot to dot: a fine haze, not a solid ball.
float twig_limit(vec2 texel, float lod) {
	vec2 dot_at = floor(texel / exp2(floor(max(lod, 0.0) + 0.5)));
	float vary = fract(sin(dot(dot_at, vec2(12.99, 78.23))) * 437.58);
	return mix(0.42, 0.12 + 0.85 * vary, clamp(lod, 0.0, 1.0));
}

// What a leafy picture on this tree shows: 0 leaves, 1 bare twigs, 2 nothing.
float card_state(float tone, float fallen) {
	return fract(tone * 5.3) >= fallen ? 0.0 : tone <= BARE_CARDS ? 1.0 : 2.0;
}
