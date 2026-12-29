shader_type spatial;
render_mode world_vertex_coords, cull_back;

#include "course.gdshaderinc"

uniform sampler2D albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal : hint_normal, filter_linear_mipmap, repeat_enable;

uniform float changes = 0.0;       // as in leaves.gdshader

varying float open;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	open = changes > 0.0 ? mix(COLOR.r, 1.0, 0.7 * tree_season(INSTANCE_CUSTOM.a, changes).y) : COLOR.r;
	float gust = textureLod(course_noise, origin.xz * 0.006 - course_wind.xy * TIME * 0.05, 0.0).g;
	vec3 w = VERTEX;
	w.xz += course_wind.xy * course_wind.z * gust * (w.y - origin.y) * 0.035;
	VERTEX = w;
}

void fragment() {
	ALBEDO = texture(albedo, UV).rgb * (1.0 - 0.35 * course_look.y);
	NORMAL_MAP = texture(normal, UV).rgb;
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	AO = open;
	AO_LIGHT_AFFECT = 0.6;
}
