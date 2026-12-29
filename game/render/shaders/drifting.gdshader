shader_type spatial;
// Loose leaves on the wind and bright specks of pollen in low sun, in a box that goes along with the camera.
render_mode cull_disabled, shadows_disabled, diffuse_lambert, specular_disabled;

#include "course.gdshaderinc"

uniform float leaves = 1.0;        // 0 for specks
uniform float box = 26.0;
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 glow = vec3(0.0);

varying vec3 shine;

void vertex() {
	vec3 seed = INSTANCE_CUSTOM.rgb;
	vec3 cam = CAMERA_POSITION_WORLD;
	float air = 0.3 + 3.2 * course_wind.z;
	vec3 move = vec3(course_wind.x, 0.0, course_wind.y) * air * mix(0.35, 1.3, leaves) * (0.7 + 0.6 * seed.x);
	move.y = mix(0.05, -0.75 - 0.4 * seed.y, leaves);
	vec3 p = seed * box + move * TIME + vec3(sin(TIME * 0.9 + seed.x * 40.0), 0.4 * sin(TIME * 1.3 + seed.z * 40.0), cos(TIME * 0.8 + seed.y * 40.0)) * 0.5;
	p = mod(p - cam, vec3(box)) - vec3(box * 0.5);
	float dist = length(p);
	float size = mix(0.0045, 0.016, leaves) * (0.7 + 0.6 * seed.z);
	size *= 1.0 + 0.5 * course_season.x * leaves;
	size *= smoothstep(3.0, 5.0, dist) * smoothstep(box * 0.5, box * 0.4, dist);
	float spin = TIME * (2.0 + 3.0 * seed.x) + seed.y * 40.0;
	vec3 e1 = normalize(vec3(cos(spin), 0.6 * sin(spin * 0.7), sin(spin)));
	vec3 e2 = normalize(cross(e1, vec3(sin(spin * 0.6), 1.0, 0.3)));
	if (leaves < 0.5) {
		e1 = (INV_VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz;
		e2 = (INV_VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	}
	vec3 w = cam + p + (e1 * VERTEX.x + e2 * VERTEX.y * 1.7) * size * 2.0;
	w.y = max(w.y, ground_height(w.xz) + 0.01);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	NORMAL = cross(e1, e2);
	shine = glow * pow(clamp(dot(p / max(dist, 0.1), to_sun), 0.0, 1.0), 2.0);
	COLOR.rgb = mix(vec3(0.24, 0.27, 0.05), vec3(0.42, 0.22, 0.05), seed.y) * leaves;
	COLOR.rgb = mix(COLOR.rgb, mix(vec3(0.40, 0.23, 0.03), vec3(0.34, 0.10, 0.02), seed.y), course_season.x * leaves);
}

void fragment() {
	if (length(UV - 0.5) > 0.5) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	EMISSION = shine;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
