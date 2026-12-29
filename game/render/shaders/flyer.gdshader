shader_type spatial;
// Birds, ducks and butterflies that follow a round path and beat their wings, with no work for the processor.
// INSTANCE_CUSTOM: seconds behind the leader, wing beats a second (0 soars), radius of the path, speed along it.
render_mode cull_disabled, diffuse_lambert, specular_disabled;

#include "course.gdshaderinc"

uniform float beat = 0.7;          // how far the wings swing, in radians
uniform float lift = 0.05;         // wings held above level
uniform float flutter = 0.0;       // 1 for a butterfly's wandering path
uniform float banks = 1.0;
uniform float level = 0.0;         // 1 on water
uniform float rests = 0.0;         // 1 for birds that glide between beats

varying float cloud;

vec3 path(float t, float radius, float speed) {
	float a = t * speed / radius;
	vec3 p = vec3(cos(a), 0.0, 0.62 * sin(a)) * radius;
	p.y = (1.0 - level) * radius * (0.05 + 0.25 * flutter) * sin(a * 2.3 + 1.0);
	p += flutter * radius * 0.35 * vec3(sin(a * 5.1), 0.6 * sin(a * 7.7), cos(a * 4.3));
	return p;
}

void vertex() {
	float t = TIME + 1000.0 - INSTANCE_CUSTOM.x;
	float radius = INSTANCE_CUSTOM.z;
	float speed = INSTANCE_CUSTOM.w;
	vec3 at = path(t, radius, speed);
	vec3 go = path(t + 0.15, radius, speed) - at;
	vec3 ahead = normalize(vec3(go.x, go.y * 0.6, go.z) + vec3(1e-5));
	vec3 right = normalize(cross(ahead, vec3(0.0, 1.0, 0.0)));
	vec3 up = cross(right, ahead);
	float lean = -sign(speed) * 0.35 * banks;
	vec3 r2 = right * cos(lean) + up * sin(lean);
	up = up * cos(lean) - right * sin(lean);
	right = r2;
	float glide = rests * smoothstep(0.1, 0.5, sin(t * 1.1 + INSTANCE_CUSTOM.x * 9.0));
	float swing = beat * (1.0 - glide) * sin((t * INSTANCE_CUSTOM.y + INSTANCE_CUSTOM.x * 3.7) * TAU - UV.x * 0.9) + lift;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	if (UV.x > 0.0) {
		float a = swing * (0.6 + 0.4 * UV.x) * sign(v.x);
		mat2 m = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
		v.xy = m * v.xy;
		n.xy = m * n.xy;
	}
	float size = length(MODEL_MATRIX[1].xyz);
	vec3 w = MODEL_MATRIX[3].xyz + at + (right * v.x + up * v.y - ahead * v.z) * size;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	VERTEX = (inverse(MODELVIEW_MATRIX) * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * (right * n.x + up * n.y - ahead * n.z));
	cloud = cloud_shadow(w.xz);
}

void fragment() {
	ALBEDO = paint(COLOR.rgb);
	ROUGHNESS = 1.0;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * cloud * (clamp(ndl, 0.0, 1.0) + 0.25 * clamp(-ndl, 0.0, 1.0)) / PI;
}
