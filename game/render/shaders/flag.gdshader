shader_type spatial;
// Flag cloth: hangs from the pole when it is calm, streams and ripples when the wind blows.
render_mode cull_disabled;

#include "course.gdshaderinc"

uniform sampler2D albedo : source_color;

void vertex() {
	float out_from_pole = UV.x;
	float strength = clamp(course_wind.z * 1.8, 0.0, 1.0);
	float t = TIME * (4.0 + 9.0 * strength);
	float wave = sin(out_from_pole * 9.0 - t + VERTEX.y * 3.0) * 0.6 + sin(out_from_pole * 17.0 - t * 1.7) * 0.25;
	float hang = (1.0 - strength) * 1.25;
	float reach = VERTEX.x;
	VERTEX.x = reach * cos(hang);
	VERTEX.y -= reach * sin(hang) * (1.0 + 0.1 * wave * out_from_pole);
	VERTEX.z += wave * out_from_pole * mix(0.035, 0.07, strength);
	NORMAL = normalize(vec3(-cos(out_from_pole * 9.0 - t + VERTEX.y * 3.0) * 0.55 * out_from_pole, 0.0, 1.0));
}

void fragment() {
	ALBEDO = paint(painted(texture(albedo, UV).rgb) * 0.4);
	ROUGHNESS = 0.85;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	BACKLIGHT = ALBEDO * 0.2;
}
