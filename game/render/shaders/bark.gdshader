shader_type spatial;
render_mode cull_back;

#include "course.gdshaderinc"

uniform sampler2D albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal : hint_normal, filter_linear_mipmap, repeat_enable;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float gust = textureLod(course_noise, origin.xz * 0.006 - course_wind.xy * TIME * 0.05, 0.0).g;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w.xz += course_wind.xy * course_wind.z * gust * (w.y - origin.y) * 0.035;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
}

void fragment() {
	ALBEDO = paint(painted(texture(albedo, UV).rgb) * (1.0 - 0.35 * course_look.y));
	NORMAL_MAP = texture(normal, UV).rgb;
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	AO = COLOR.r;
	AO_LIGHT_AFFECT = 0.6;
}
