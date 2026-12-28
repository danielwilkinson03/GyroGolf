shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;
// A line that always faces the camera and never gets too thin to see from far away.
// NORMAL = direction of the line, UV.x = position along it, UV.y = side (-1 or 1).

uniform vec4 color : source_color = vec4(1.0);
uniform float screen_width = 0.004;    // smallest width, as a share of the picture's height
uniform float world_width = 0.0;       // width in metres when close
uniform float head = 1e9;              // nothing is drawn past this UV.x
uniform float tail = 0.0;              // fades out this far behind the head; 0 = never
uniform float dash = 0.0;              // dash length in UV.x; 0 = solid
uniform float toward_camera = 0.0;     // share of the distance it is pulled forward, to sit on top of the ground
uniform float near_fade = 0.0;         // metres from the camera at which it is fully visible

varying float dist;

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 along = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);
	vec3 side = cross(along, normalize(p));
	side /= max(length(side), 0.05);
	float view_height = 2.0 * abs(p.z) / abs(PROJECTION_MATRIX[1][1]);
	p += side * UV.y * 0.5 * max(world_width, screen_width * view_height);
	dist = length(p);
	VERTEX = p * (1.0 - toward_camera);
}

void fragment() {
	if (UV.x > head) {
		discard;
	}
	float a = color.a * (1.0 - smoothstep(0.45, 1.0, abs(UV.y)));
	if (tail > 0.0) {
		a *= clamp(1.0 - (head - UV.x) / tail, 0.0, 1.0);
	}
	if (dash > 0.0) {
		a *= smoothstep(0.42, 0.5, abs(fract(UV.x / dash) - 0.5) + 0.2);
	}
	if (near_fade > 0.0) {
		a *= smoothstep(near_fade * 0.25, near_fade, dist);
	}
	ALBEDO = color.rgb;
	ALPHA = a;
}
