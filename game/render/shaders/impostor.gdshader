shader_type spatial;
// Far trees: one upright picture each, chosen from 8 sides, lit with its own normals.
render_mode cull_disabled, specular_disabled, shadows_disabled;

#include "course.gdshaderinc"

uniform sampler2DArray albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray normal : filter_linear_mipmap, repeat_disable;
uniform float near = 180.0;        // closer trees are drawn as models

varying flat float layer;
varying flat float view_index;
varying vec3 tint;
varying vec2 at;
varying flat vec2 right;
varying float cloud;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec2 to = CAMERA_POSITION_WORLD.xz - origin.xz;
	float dist = length(to);
	to /= max(dist, 0.01);
	right = vec2(to.y, -to.x);
	float width = length(MODEL_MATRIX[0].xyz);
	float height = length(MODEL_MATRIX[1].xyz);
	float turn = atan(MODEL_MATRIX[2].x, MODEL_MATRIX[2].z);
	float a = atan(to.x, to.y) - turn;
	view_index = mod(floor(a / TAU * 8.0 + 0.5) + 8.0, 8.0);
	layer = INSTANCE_CUSTOM.a;
	tint = INSTANCE_CUSTOM.rgb;
	at = vec2(UV.x, UV.y);
	vec3 w = origin;
	w.xz += right * (UV.x - 0.5) * width;
	w.y += (1.0 - UV.y) * height;
	w = mix(origin, w, step(near, dist));
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	cloud = cloud_shadow(origin.xz);
}

void fragment() {
	vec2 uv = vec2((view_index + clamp(at.x, 0.01, 0.99)) / 8.0, at.y);
	vec4 t = texture(albedo, vec3(uv, layer));
	if (t.a < 0.38) {
		discard;
	}
	vec3 n = texture(normal, vec3(uv, layer)).rgb * 2.0 - 1.0;
	vec3 wn = vec3(right.x, 0.0, right.y) * n.x + vec3(0.0, 1.0, 0.0) * n.y + vec3(-right.y, 0.0, right.x) * n.z;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = paint(mix(painted(t.rgb) * tint * vec3(0.95, 1.08, 1.05), vec3(0.52, 0.56, 0.62), course_look.z * 0.5));
	ROUGHNESS = 1.0;
	AO = 0.8;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float through = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 3.0) * 0.5 + 0.08;
	// The crown shades itself: without real shadows this has to darken the far side.
	float s = clamp(ndl * 0.85 + 0.15, 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * cloud * (s * s * 0.85 + vec3(0.95, 1.1, 0.35) * through) / PI;
}
