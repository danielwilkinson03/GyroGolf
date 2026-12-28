shader_type spatial;
// Tree crowns: pictures of leafy branches, lit softly as one round mass, with sunlight glowing through.
render_mode cull_disabled, depth_prepass_alpha, specular_disabled;

#include "course.gdshaderinc"

uniform sampler2D albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal : hint_normal, filter_linear_mipmap, repeat_disable;

varying vec3 tint;
varying float cloud;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = origin.x * 0.7 + origin.z * 0.9 + COLOR.b * 6.0;
	float gust = textureLod(course_noise, origin.xz * 0.006 - course_wind.xy * TIME * 0.05, 0.0).g;
	float s = course_wind.z;
	w.xz += course_wind.xy * s * gust * (w.y - origin.y) * 0.035;
	w += COLOR.g * s * vec3(sin(TIME * 2.3 + phase), 0.6 * sin(TIME * 3.1 + phase * 1.7), cos(TIME * 1.9 + phase)) * 0.09;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	tint = INSTANCE_CUSTOM.rgb * (0.86 + 0.28 * COLOR.b);
	cloud = cloud_shadow(origin.xz);
}

void fragment() {
	vec4 t = texture(albedo, UV);
	// Coverage shrinks in the smaller copies of the picture, so sharpen and lift it with distance.
	float lod = textureQueryLod(albedo, UV).x;
	float a = t.a * (1.0 + max(0.0, lod) * 0.28);
	if (a < 0.42) {
		discard;
	}
	ALPHA = 1.0;
	vec3 c = t.rgb * tint;
	c = mix(c, vec3(0.8, 0.84, 0.9), course_look.z * 0.55 * COLOR.r);
	ALBEDO = c;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 d = texture(normal, UV).xyz * 2.0 - 1.0;
	NORMAL = normalize(n + (TANGENT * d.x + BINORMAL * d.y) * 0.55);
	AO = COLOR.r;
	AO_LIGHT_AFFECT = 0.55;
	ROUGHNESS = 0.9;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float sun = ATTENUATION * cloud;
	float through = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 3.0) * 0.85 + 0.10;
	DIFFUSE_LIGHT += LIGHT_COLOR * sun * (clamp(ndl * 0.85 + 0.15, 0.0, 1.0) + vec3(1.1, 1.2, 0.35) * through) / PI;
	vec3 h = normalize(VIEW + LIGHT);
	SPECULAR_LIGHT += LIGHT_COLOR * sun * pow(clamp(dot(NORMAL, h), 0.0, 1.0), 14.0) * 0.012;
}
