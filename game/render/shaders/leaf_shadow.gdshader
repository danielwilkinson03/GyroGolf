shader_type spatial;
// Only casts the shadow of a tree crown: the cheapest thing that still has gaps between the leaves.
render_mode cull_disabled, unshaded;

#include "course.gdshaderinc"

uniform sampler2D albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bare : source_color, filter_linear_mipmap, repeat_disable;
uniform float changes = 0.0;

varying flat float state;

void vertex() {
	state = changes > 0.0 ? card_state(COLOR.b, tree_season(INSTANCE_CUSTOM.a, changes).y) : 0.0;
	if (state > 1.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	float a;
	if (state > 0.5) {
		a = texture(bare, UV).a;
	} else {
		a = texture(albedo, UV).a;
	}
	if (a < 0.35) {
		discard;
	}
}
