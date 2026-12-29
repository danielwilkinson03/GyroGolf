shader_type spatial;
// Real blades near the camera. Every blade asks the course what grows where it stands, so it is short on the
// fairway, long in the rough and missing on greens, sand and water.
render_mode cull_disabled, diffuse_lambert, specular_disabled;

#include "course.gdshaderinc"

uniform float reach = 12.0;        // metres where this ring has faded out
uniform float inner = 0.0;         // metres where it starts
uniform float width_scale = 1.0;

varying vec3 tint;
varying float along;
varying vec3 root_world;
varying float sun_open;
varying float glow;

void vertex() {
	vec2 cell = MODEL_MATRIX[3].xz;
	vec2 s = UV - 0.5;                                  // where the blade stands in its square metre
	// Turn each square differently so the pattern does not repeat.
	float turn = floor(fract(sin(dot(floor(cell + 0.5), vec2(12.9898, 78.233))) * 43758.5) * 4.0) * 1.5708;
	mat2 r = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn)));
	s = r * s;
	vec2 off = r * VERTEX.xz;
	vec2 side = r * (UV2 - 0.5);
	vec2 root = cell + s;
	along = COLOR.r;
	float rnd = COLOR.g;
	vec2 uv = zone_uv(root);
	vec4 za = zone_a(uv);
	vec4 zb = zone_b(uv);
	float clump = textureLod(course_noise, root * 0.11, 0.0).a;
	float tuft = textureLod(course_noise, root * 0.9, 0.0).a;
	float height = 0.088 * (0.55 + 0.9 * tuft);                                 // rough
	float deep = smoothstep(-1.0, 0.6, zb.b + (clump - 0.5) * 3.0);
	height = mix(height, 0.16 + 0.34 * clump * clump * 1.6, deep);
	float woods = smoothstep(-1.5, 1.0, zb.a);
	height *= mix(1.0, 1.3 * smoothstep(0.45, 0.65, clump), woods);
	height *= 1.0 - course_grid.w * max(deep, woods) * smoothstep(0.70, 0.55, clump);      // desert: bare between tufts
	float bunker_lip = smoothstep(-0.45, -0.1, za.a);
	height = mix(height, 0.026, smoothstep(-1.85, -1.7, za.r));                 // first cut
	height = mix(height, 0.013, smoothstep(-0.04, 0.04, za.r));                 // fairway
	height = mix(height, 0.014, smoothstep(-0.04, 0.04, za.b));                 // fringe
	height = max(height, 0.085 * bunker_lip * (0.6 + 0.6 * rnd));
	float none = max(max(smoothstep(-0.03, 0.0, za.g), step(0.0, za.a)), max(step(-0.25, zb.r), step(-0.05, zb.g)));
	float far = distance(root, CAMERA_POSITION_WORLD.xz);
	float ring = (1.0 - smoothstep(reach * 0.72, reach, far + rnd * reach * 0.12)) * smoothstep(inner * 0.8 - 0.01, inner, far + rnd * inner * 0.1);
	height *= (1.0 - none) * ring * (0.7 + 0.6 * rnd);
	height *= 1.0 - 0.6 * course_look.z;
	height *= step(0.02, height + 0.02 * step(far, 5.0));        // mown blades are smaller than a pixel farther out
	float bend = min(height, 0.3);
	float gust = textureLod(course_noise, root * 0.03 - course_wind.xy * TIME * 0.11, 0.0).g - 0.35;
	vec2 sway = course_wind.xy * (gust * 1.2 + 0.15 * sin(TIME * 3.0 + rnd * 40.0)) * course_wind.z;
	float w = width_scale * mix(1.0, 0.45, smoothstep(0.03, 0.012, height)) ;
	vec2 at = root + off * bend + side * w * step(0.0005, height);
	at += sway * along * along * height * 1.6;
	root_world = vec3(root.x, ground_height(root), root.y);
	vec3 wpos = vec3(at.x, root_world.y - 0.004 + VERTEX.y * height, at.y);
	VERTEX = wpos - MODEL_MATRIX[3].xyz;            // squares are moved, never turned

	vec3 base = vec3(0.060, 0.092, 0.021);
	// The same amounts as the ground below, so blades and ground go brown together.
	float amount = mix(1.0, 0.9, smoothstep(-1.85, -1.7, za.r));
	amount = mix(amount, 0.65, smoothstep(-0.04, 0.04, za.r));
	amount = mix(amount, 0.5, smoothstep(-0.04, 0.04, za.b));
	base = turf_tone(turf_noise(root), base, amount);
	base = mix(base, base * vec3(1.1, 1.1, 1.0), smoothstep(-0.05, 0.05, max(za.r, za.b)));
	vec3 straw = vec3(0.21, 0.175, 0.08);
	base = mix(base, straw * (0.6 + 0.6 * rnd), clamp(deep * smoothstep(0.25, 0.8, clump + rnd * 0.4) * 0.8 + step(0.975, rnd) * 0.6 * smoothstep(0.03, 0.06, height), 0.0, 1.0));
	float tall = smoothstep(0.015, 0.05, height);          // mown tips are smaller than a pixel: keep them even or they sparkle
	glow = along * mix(0.15, 1.0, tall);
	tint = base * mix(1.0, (0.75 + 0.5 * rnd) * (0.72 + 0.56 * tuft), 0.25 + 0.75 * tall) * mix(mix(0.8, 0.4, tall), mix(1.05, 1.55, tall), along);
	tint = mix(tint, vec3(0.50, 0.54, 0.60), course_look.z * 0.6);
	tint *= 1.0 - 0.2 * course_look.y;
	vec4 shade = textureLod(course_shade, shade_uv(root), 0.0);
	sun_open = shade.r;
	NORMAL = normalize(ground_normal(root) + vec3(off.x, 0.0, off.y) * 0.5);
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 1.0;
	AO = sun_open * mix(0.45, 1.0, along);
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	BACKLIGHT = vec3(0.0);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float sun = ATTENUATION * cloud_shadow(root_world.xz);
	// Light also comes through a blade, warmer and strongest when you look towards the sun.
	float through = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 4.0) * 0.9 + 0.12;
	DIFFUSE_LIGHT += LIGHT_COLOR * sun * (clamp(ndl * 0.8 + 0.2, 0.0, 1.0) + vec3(1.0, 1.15, 0.5) * through * glow) / PI;
}
