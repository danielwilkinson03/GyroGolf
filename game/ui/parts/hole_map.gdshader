shader_type canvas_item;
// The hole from above, drawn from the same surface grid the ball lands on.

uniform sampler2D grid : filter_nearest, repeat_disable;
uniform vec2 grid_origin;      // world x, z of the grid corner
uniform float grid_cell;
uniform vec2 centre;
uniform vec2 forward;
uniform float px_per_m;
uniform vec2 size;
uniform vec3 colors[11] : source_color;

int surface(ivec2 c) {
	ivec2 n = textureSize(grid, 0);
	if (c.x < 0 || c.y < 0 || c.x >= n.x || c.y >= n.y) {
		return 0;
	}
	return clamp(int(texelFetch(grid, c, 0).r * 255.0 + 0.5), 0, 10);
}

void fragment() {
	vec2 d = (UV - 0.5) * size / px_per_m;
	vec2 world = centre - forward * d.y + vec2(-forward.y, forward.x) * d.x;
	vec2 g = (world - grid_origin) / grid_cell - 0.5;
	ivec2 i = ivec2(floor(g + 0.5));
	// The surface with the most weight nearby wins, which rounds off the grid's stairs.
	float weight[11];
	for (int k = 0; k < 11; k++) {
		weight[k] = 0.0;
	}
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			ivec2 at = i + ivec2(x, y);
			vec2 away = g - vec2(at);
			weight[surface(at)] += exp(-dot(away, away) * 0.9);
		}
	}
	int first = 0;
	int second = 1;
	for (int k = 1; k < 11; k++) {
		if (weight[k] > weight[first]) {
			second = first;
			first = k;
		} else if (weight[k] > weight[second]) {
			second = k;
		}
	}
	float lead = weight[first] - weight[second];
	vec3 c = mix(colors[second], colors[first], clamp(0.5 + lead / max(fwidth(lead), 0.0001) * 0.5, 0.0, 1.0));
	COLOR = vec4(c, 1.0);
	vec2 q = abs((UV - 0.5) * size) - size * 0.5 + 8.0;
	COLOR.a = clamp(8.5 - length(max(q, 0.0)), 0.0, 1.0);
}
