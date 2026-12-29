shader_type spatial;
// A shaft of sunlight that falls through a tree crown to the ground. A strip that turns to face the camera.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "course.gdshaderinc"

uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 tint = vec3(1.0);

varying float power;
varying float seed;

void vertex() {
	// INSTANCE_CUSTOM: length, width, random, strength. The origin is the top of the shaft.
	vec3 top = MODEL_MATRIX[3].xyz;
	vec3 p = top - to_sun * (UV.y * INSTANCE_CUSTOM.x);
	vec3 middle = top - to_sun * (0.5 * INSTANCE_CUSTOM.x);
	vec3 look = normalize(middle - CAMERA_POSITION_WORLD);       // one direction for the whole strip keeps it straight
	vec3 side = normalize(cross(to_sun, look) + vec3(1e-5));
	p += side * (UV.x - 0.5) * INSTANCE_CUSTOM.y;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(p, 1.0));
	seed = INSTANCE_CUSTOM.z;
	float toward = clamp(dot(look, to_sun), 0.0, 1.0);
	float edge_on = length(cross(to_sun, look));
	float dist = distance(top, CAMERA_POSITION_WORLD);
	power = INSTANCE_CUSTOM.w * (0.10 + 0.9 * pow(toward, 3.0)) * smoothstep(0.1, 0.5, edge_on) * smoothstep(5.0, 16.0, dist) * smoothstep(130.0, 80.0, dist);
	power *= cloud_shadow(top.xz);
}

void fragment() {
	// Leaves move, so the streaks in the shaft shift slowly.
	float streak = texture(course_noise, vec2(UV.x * 0.07 + seed * 3.0, seed + TIME * 0.006)).b;
	float across = smoothstep(0.0, 0.5, UV.x) * smoothstep(1.0, 0.5, UV.x);
	float along = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.45, UV.y);
	// Not through paint(): OpenGL adds it to a finished picture, where the full amount would be glaring.
	ALBEDO = tint * power * across * along * smoothstep(0.25, 0.85, streak);
}
