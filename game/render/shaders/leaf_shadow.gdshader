shader_type spatial;
// Only casts the shadow of a tree crown: the cheapest thing that still has gaps between the leaves.
render_mode cull_disabled, unshaded;

uniform sampler2D albedo : source_color, filter_linear_mipmap, repeat_disable;

void fragment() {
	if (texture(albedo, UV).a < 0.35) {
		discard;
	}
}
