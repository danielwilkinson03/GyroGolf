shader_type spatial;
// Far trees: one upright picture each, chosen from 8 sides, lit with its own normals.
render_mode cull_disabled, specular_disabled, shadows_disabled;

#include "course.gdshaderinc"

uniform sampler2DArray albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray normal : filter_linear_mipmap, repeat_disable;
uniform float near = 180.0;        // closer trees are drawn as models

varying flat float layer;
varying flat float own;
varying flat float turned;
varying flat float share;
varying flat float view_index;
varying vec3 tint;
varying vec2 at;
varying flat vec2 right;
varying float cloud;

uniform float bushes = 0.6;        // as Trees.BUSHES_THAT_CHANGE
const float OWN = 0.96;            // as in Trees.gd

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
	layer = floor(INSTANCE_CUSTOM.a);
	own = fract(INSTANCE_CUSTOM.a) / OWN;
	share = layer < 3.5 ? 1.0 : layer > 9.5 ? bushes : 0.0;
	turned = 0.0;
	if (share > 0.0) {
		vec2 season = tree_season(own, share);
		turned = season.x;
		if (season.y > 0.55) {                      // the bare trees come after the others, broadleaf first, then bushes
			layer = layer < 3.5 ? layer + 12.0 : layer + 6.0;
			turned = -1.0;
		}
	}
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
	vec2 texels = vec2(textureSize(albedo, 0).xy);
	vec2 dx = dFdx(at) * texels * vec2(0.125, 1.0);
	float lod = 0.5 * log2(max(dot(dx, dx), 1e-6));
	if (t.a < (turned < 0.0 ? twig_limit(uv * texels, max(lod, 1.0)) : 0.38)) {
		discard;
	}
	vec3 n = texture(normal, vec3(uv, layer)).rgb * 2.0 - 1.0;
	vec3 wn = vec3(right.x, 0.0, right.y) * n.x + vec3(0.0, 1.0, 0.0) * n.y + vec3(-right.y, 0.0, right.x) * n.z;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	vec3 c = t.rgb * tint * vec3(0.95, 1.08, 1.05);
	if (turned < 0.0) {
		c = t.rgb * mix(vec3(1.0), tint, 0.4) * vec3(0.50, 0.52, 0.54);
	} else if (share > 0.0) {
		c = leaf_color(c, own, turned, share);
	}
	ALBEDO = mix(c, vec3(0.52, 0.56, 0.62), course_look.z * 0.5);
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
