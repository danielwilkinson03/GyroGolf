shader_type spatial;
// The inside of cloth and hair, facing inwards and a little darker for lack of light in there.
render_mode cull_front, specular_disabled;

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color;

void fragment() {
	vec4 c = texture(picture, UV);
	if (c.a < 0.4) {
		discard;
	}
	ALBEDO = c.rgb * tint * 0.6;
	ROUGHNESS = 1.0;
	NORMAL = -NORMAL;
}
