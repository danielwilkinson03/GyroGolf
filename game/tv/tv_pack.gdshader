shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Lays a picture out as TvPicture.kt reads it: all the light first, then colour for every second pixel
// of every second row. Four bytes go in each pixel drawn, so this is a quarter as wide as the picture
// and half as tall again. BT.709, full range.

uniform sampler2D picture : filter_nearest, repeat_disable;

vec3 at(ivec2 p) {
	return texelFetch(picture, p, 0).rgb;
}

float brightness(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec2 colour(ivec2 p) {
	vec3 c = (at(p) + at(p + ivec2(1, 0)) + at(p + ivec2(0, 1)) + at(p + ivec2(1, 1))) * 0.25;
	float y = brightness(c);
	return vec2((c.b - y) / 1.8556, (c.r - y) / 1.5748) + 128.0 / 255.0;
}

void fragment() {
	ivec2 size = textureSize(picture, 0);
	ivec2 here = ivec2(UV * vec2(float(size.x / 4), float(size.y * 3 / 2)));
	if (here.y < size.y) {
		ivec2 p = ivec2(here.x * 4, here.y);
		COLOR = vec4(brightness(at(p)), brightness(at(p + ivec2(1, 0))), brightness(at(p + ivec2(2, 0))), brightness(at(p + ivec2(3, 0))));
	} else {
		// A row of colour has half as many places, with two numbers each: as wide as a row of light.
		ivec2 p = ivec2(here.x * 4, (here.y - size.y) * 2);
		COLOR = vec4(colour(p), colour(p + ivec2(2, 0)));
	}
}
