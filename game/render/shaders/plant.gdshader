shader_type spatial;
// Reeds, flowers, stones and resting geese: painted with vertex colours and moved by the same wind as the grass.
render_mode cull_disabled, diffuse_lambert, specular_disabled;

#include "course.gdshaderinc"

uniform float animal = 0.0;        // 1: uv.y is how much a point moves with the head

varying float cloud;
varying float through;
varying float open;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = origin.x * 1.7 + origin.z * 2.3;
	if (animal > 0.5) {
		// Now and then the head turns or dips.
		float t = TIME * 0.5 + phase;
		float turn = smoothstep(0.2, 0.9, sin(t)) * sin(t * 2.7) * UV.y * 0.5;
		vec2 d = w.xz - origin.xz;
		w.xz = origin.xz + vec2(d.x * cos(turn) - d.y * sin(turn), d.x * sin(turn) + d.y * cos(turn));
		w.y -= smoothstep(0.5, 1.0, sin(t * 0.7 + 2.0)) * UV.y * 0.06;
		through = 0.0;
	} else {
		float gust = textureLod(course_noise, origin.xz * 0.03 - course_wind.xy * TIME * 0.11, 0.0).g;
		w.xz += course_wind.xy * UV.x * (0.04 + course_wind.z * (gust * 0.9 + 0.12 * sin(TIME * 2.6 + phase + VERTEX.x * 9.0))) * 0.55;
		through = UV.y;
	}
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	cloud = cloud_shadow(origin.xz);
	open = textureLod(course_shade, shade_uv(origin.xz), 0.0).r;
	// Pure white is the part that takes the colour of this one plant.
	COLOR.rgb = mix(COLOR.rgb, INSTANCE_CUSTOM.rgb, step(0.99, min(COLOR.r, min(COLOR.g, COLOR.b))));
}

void fragment() {
	vec3 c = mix(COLOR.rgb, dot(COLOR.rgb, vec3(0.3, 0.6, 0.1)) * vec3(1.9, 1.55, 0.9), course_season.w * 0.8 * (1.0 - animal));
	ALBEDO = mix(c, vec3(0.50, 0.54, 0.60), course_look.z * 0.5 * (1.0 - animal)) * (1.0 - 0.2 * course_look.y);
	ROUGHNESS = 1.0;
	AO = open;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float shine = (pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 4.0) * 0.9 + 0.2) * through;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * cloud * (clamp(ndl * 0.85 + 0.15, 0.0, 1.0) + vec3(1.0, 1.1, 0.55) * shine) / PI;
}
