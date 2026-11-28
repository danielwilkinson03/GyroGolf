// Course ground: CC0 photo-scanned turf/soil/sand (ambientCG) blended by the course's surface map.
// Course coordinates: x = east, y = north; Godot: X = east, Z = -north.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D splat_a : filter_linear_mipmap, repeat_disable; // R fairway, G green, B fringe, A bunker (mipmapped: blurred copies give lips and collars)
uniform sampler2D splat_b : filter_linear, repeat_disable; // R water bed, G deep rough, B woods floor, A out of bounds
uniform sampler2D splat_c : filter_linear, repeat_disable; // R cart path, G tee box
uniform vec4 surf_rect; // minX, minY, width (m), height (m)

uniform sampler2D grass_fine_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_fine_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable; // large-scale colour variation

instance uniform vec2 stripe_dir = vec2(0.0, 1.0); // mowing direction (course xy) of the nearest hole

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Two scales of the same texture, rotated, so tiling never shows.
vec3 detail(sampler2D tex, vec2 p, float s) {
	vec3 a = texture(tex, p * s).rgb;
	vec2 q = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * p * s * 0.27 + 0.37;
	vec3 b = texture(tex, q).rgb;
	return mix(a, b, 0.4);
}
vec3 nmap(sampler2D tex, vec2 p, float s) {
	return texture(tex, p * s).rgb;
}

void fragment() {
	vec2 cxy = vec2(v_world.x, -v_world.z);
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	// Crisp but natural edges: a small wobble, then the 1 m surface map sharpened to ~25 cm.
	vec2 wob = (texture(macro_noise, cxy * 0.08).rg - 0.5) * 0.45;
	vec2 uv = (cxy + wob - surf_rect.xy) / surf_rect.zw;
	vec4 a = texture(splat_a, uv);
	vec4 b = texture(splat_b, uv);
	vec4 cc = texture(splat_c, uv);
	a = smoothstep(vec4(0.32), vec4(0.68), a);
	b = smoothstep(vec4(0.32), vec4(0.68), b);
	cc = smoothstep(vec4(0.3), vec4(0.7), cc);
	// Blurred copies (mip 2 ≈ 4 m) find the ground just outside bunkers and greens.
	vec4 near = textureLod(splat_a, uv, 2.0);
	float lip = clamp(near.a * 2.6, 0.0, 1.0) * (1.0 - a.a);      // grass lip/face around bunkers
	float collar = clamp(near.g * 2.2, 0.0, 1.0) * (1.0 - a.g);   // collar around greens
	float macro = texture(macro_noise, cxy * 0.006).r;
	float macro2 = texture(macro_noise, cxy * 0.021).g;

	// --- each surface
	vec3 rough_c = detail(grass_rough_a, cxy, 0.33) * mix(0.72, 1.1, macro) * mix(0.9, 1.05, macro2) * vec3(0.86, 1.06, 0.62);
	vec3 fine = detail(grass_fine_a, cxy, 0.55);
	float along = dot(cxy, normalize(stripe_dir));
	float across = dot(cxy, vec2(-stripe_dir.y, stripe_dir.x) / max(length(stripe_dir), 0.001));
	float stripe = step(0.5, fract(across / 14.0)) * 2.0 - 1.0; // fairway: 7 m mowing bands
	vec3 fair_c = fine * vec3(0.7, 0.86, 0.52) * (1.0 + 0.1 * stripe) * mix(0.93, 1.05, macro2);
	float gs = (step(0.5, fract(across / 5.0)) * 2.0 - 1.0) * 0.6 + (step(0.5, fract(along / 5.0)) * 2.0 - 1.0) * 0.4;
	vec3 green_c = detail(grass_fine_a, cxy, 1.4) * vec3(0.68, 0.88, 0.52) * (1.04 + 0.05 * gs);
	vec3 fringe_c = mix(fair_c, green_c, 0.5) * 0.97;
	vec3 sand_c = detail(sand_a, cxy, 0.5) * vec3(1.08, 1.02, 0.92);
	vec3 forest_c = detail(forest_a, cxy, 0.3) * 0.85;
	vec3 deep_c = mix(rough_c, forest_c, 0.35) * vec3(0.9, 0.95, 0.8);
	vec3 bed_c = vec3(0.16, 0.17, 0.11);
	vec3 out_c = rough_c * vec3(1.0, 0.95, 0.8);

	vec3 path_c = vec3(0.62, 0.6, 0.55) * mix(0.85, 1.05, texture(macro_noise, cxy * 0.5).r);
	vec3 tee_c = fair_c * vec3(0.95, 1.03, 0.92);
	float w_path = cc.r, w_tee = cc.g;
	float w_fair = a.r, w_green = a.g, w_fringe = a.b, w_sand = a.a;
	float w_bed = b.r, w_deep = b.g, w_forest = b.b, w_out = b.a;
	float total = w_fair + w_green + w_fringe + w_sand + w_bed + w_deep + w_forest + w_out + w_path + w_tee;
	float w_rough = max(0.0, 1.0 - total);
	float norm = 1.0 / max(1.0, total + w_rough);
	vec3 col = (rough_c * w_rough + fair_c * w_fair + green_c * w_green + fringe_c * w_fringe + sand_c * w_sand
		+ bed_c * w_bed + deep_c * w_deep + forest_c * w_forest + out_c * w_out + path_c * w_path + tee_c * w_tee) * norm;
	// Bunker lips: darker, shaggier grass; green collars: a lighter, finer band.
	col = mix(col, col * vec3(0.72, 0.8, 0.66), lip * 0.75);
	col = mix(col, fringe_c * 1.06, collar * 0.55 * (1.0 - w_sand));
	// Concrete edging along cart paths.
	col = mix(col, vec3(0.75, 0.74, 0.7), clamp(w_path * (1.0 - w_path) * 3.0, 0.0, 1.0) * 0.6);
	// Distant ground reads a touch lighter/bluer (aerial perspective is added by the fog).
	col *= mix(1.0, 1.06, smoothstep(150.0, 900.0, dist));
	ALBEDO = col;

	vec3 n_grass = nmap(grass_rough_n, cxy, 0.33);
	vec3 n_fine = nmap(grass_fine_n, cxy, 0.55);
	vec3 n_sand = nmap(sand_n, cxy, 0.5);
	vec3 n_forest = nmap(forest_n, cxy, 0.3);
	vec3 n = (n_grass * (w_rough + w_deep + w_out) + n_fine * (w_fair + w_green + w_fringe + w_tee) + n_sand * w_sand + n_forest * (w_forest + w_bed) + vec3(0.5, 0.5, 1.0) * w_path) * norm;
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = mix(1.0, 0.25, smoothstep(30.0, 220.0, dist)); // calmer far away (no shimmer)
	ROUGHNESS = 0.92 - 0.12 * (w_green + w_fair * 0.6) + 0.05 * lip;
	SPECULAR = 0.3;
}
