shader_type spatial;
// Rays that fan out from the sun behind broken cloud and turn slowly. A picture of its own and not part of the sky:
// a sky that changes has its reflections worked out again for every frame.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "course.gdshaderinc"

uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 tint = vec3(1.0);
uniform float strength = 0.0;

void vertex() {
	vec3 side = normalize(cross(to_sun, vec3(0.0, 1.0, 0.0)));
	vec3 p = to_sun + (side * VERTEX.x + cross(side, to_sun) * VERTEX.y) * 2.4;
	vec4 clip = PROJECTION_MATRIX * vec4(mat3(VIEW_MATRIX) * p, 1.0);
	POSITION = vec4(clip.xy, CLIP_SPACE_FAR * clip.w, clip.w);
}

void fragment() {
	vec2 d = (UV - 0.5) * 2.0;
	float away = length(d);
	float around = atan(d.y, d.x) / TAU;
	float fan = textureLod(course_noise, vec2(around, TIME * 0.0011), 0.0).b * 0.6 + textureLod(course_noise, vec2(around * 2.0, 0.4 - TIME * 0.0017), 0.0).b * 0.4;
	// Not through paint(): OpenGL adds it to a finished picture, where the full amount would be glaring.
	ALBEDO = tint * strength * smoothstep(0.42, 0.70, fan) * exp(-away * 2.6) * smoothstep(1.0, 0.6, away) * smoothstep(0.02, 0.15, away);
}
