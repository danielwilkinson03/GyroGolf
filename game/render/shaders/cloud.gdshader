shader_type spatial;
// Drifting clouds, modelled and lit in Blender. The picture holds the same cloud lit from the left (red), from behind
// the viewer (green) and from behind the cloud (blue); they are mixed for wherever the sun stands.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "course.gdshaderinc"

uniform sampler2D picture : filter_linear_mipmap, repeat_disable;
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 sunlight = vec3(1.0);
uniform vec3 skylight = vec3(0.5);
uniform vec3 haze = vec3(0.7);

varying vec3 weights;
varying float strength;
varying float far_off;
varying vec3 warm;
varying float glow;

void vertex() {
	// Where the cloud is, seen from the camera. INSTANCE_CUSTOM: which cloud, half its width, mirrored or not, fade.
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 dir = normalize(at);
	vec3 right = normalize(vec3(-dir.z, 0.0, dir.x));
	vec3 up = cross(right, dir);
	float wide = INSTANCE_CUSTOM.y;
	vec3 p = at + right * VERTEX.x * 2.0 * wide + up * (VERTEX.y + 0.3) * wide;
	vec4 clip = PROJECTION_MATRIX * vec4(mat3(VIEW_MATRIX) * p, 1.0);
	POSITION = vec4(clip.xy, CLIP_SPACE_FAR * clip.w, clip.w);        // behind everything but the sky
	vec2 uv = vec2(INSTANCE_CUSTOM.z > 0.5 ? 1.0 - UV.x : UV.x, UV.y);
	UV = (uv * 0.98 + 0.01 + vec2(mod(INSTANCE_CUSTOM.x, 2.0), floor(INSTANCE_CUSTOM.x * 0.5))) * vec2(0.5, 0.25);
	vec2 s = normalize(to_sun.xz + 1e-4);
	vec2 d = normalize(dir.xz);
	float ahead = dot(s, d);
	weights = vec3(1.0 - ahead * ahead, max(-ahead, 0.0) * -ahead, max(ahead, 0.0) * ahead);
	strength = INSTANCE_CUSTOM.w;
	far_off = clamp(length(at) / 6500.0, 0.0, 1.0);
	// A cloud near the sun glows, most at its edges.
	glow = pow(clamp(dot(dir, to_sun), 0.0, 1.0), 6.0);
	warm = sunlight * (1.0 + 1.6 * glow);
}

void fragment() {
	vec4 t = texture(picture, UV);
	float lit = dot(t.rgb * t.rgb * vec3(2.0, 2.1, 1.35), weights);       // each channel to the same brightness
	float sun = smoothstep(0.10, 0.90, lit);
	vec3 c = mix(skylight + warm * glow * 0.45, warm, sun);
	ALBEDO = paint(mix(c, haze, far_off * 0.55));
	ALPHA = t.a * strength;
}
