shader_type spatial;
uniform sampler2D bark_a : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_n : hint_normal, filter_linear_mipmap, repeat_enable;
void fragment() {
	ALBEDO = texture(bark_a, UV * vec2(1.0, 4.0)).rgb * 0.75;
	NORMAL_MAP = texture(bark_n, UV * vec2(1.0, 4.0)).rgb;
	ROUGHNESS = 0.95;
}
