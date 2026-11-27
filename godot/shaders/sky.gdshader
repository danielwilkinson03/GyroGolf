// Clear-ish afternoon sky: scattering gradient, sun with glow, soft cumulus from noise.
shader_type sky;
uniform vec3 zenith : source_color = vec3(0.23, 0.45, 0.82);
uniform vec3 horizon : source_color = vec3(0.72, 0.82, 0.92);
uniform vec3 ground : source_color = vec3(0.35, 0.4, 0.32);
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform float coverage = 0.48;

void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	vec3 col = mix(horizon, zenith, pow(up, 0.55));
	vec3 sdir = LIGHT0_DIRECTION;
	float sd = max(dot(d, sdir), 0.0);
	col += LIGHT0_COLOR * (pow(sd, 6.0) * 0.12 + pow(sd, 120.0) * 0.6);
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.12) * 0.22;
		float c = texture(clouds, uv).r * 0.65 + texture(clouds, uv * 2.7 + 0.3).r * 0.35;
		c = smoothstep(coverage, coverage + 0.28, c) * smoothstep(0.0, 0.18, d.y);
		vec3 cc = mix(vec3(0.78, 0.8, 0.85), vec3(1.0), clamp(pow(sd, 3.0) + 0.5, 0.0, 1.0));
		col = mix(col, cc, c * 0.92);
	} else {
		col = mix(horizon, ground, clamp(-d.y * 4.0, 0.0, 1.0));
	}
	if (AT_CUBEMAP_PASS == false) col += LIGHT0_COLOR * smoothstep(0.9994, 0.9998, sd) * 8.0;
	COLOR = col;
}
