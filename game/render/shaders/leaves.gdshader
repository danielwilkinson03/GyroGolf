shader_type spatial;
// Tree crowns: pictures of leafy branches, lit softly as one round mass, with sunlight glowing through.
render_mode cull_disabled, specular_disabled;

#include "course.gdshaderinc"

uniform sampler2D albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal : hint_normal, filter_linear_mipmap, repeat_disable;

uniform sampler2D bare : source_color, filter_linear_mipmap_anisotropic, repeat_disable;     // the same twigs in winter
uniform float changes = 0.0;       // share of these trees that lose their leaves
uniform float fill = 0.3;          // how much the picture thickens as it gets smaller: thin needles need more

varying vec3 tint;
varying float cloud;
varying float open;
varying flat float state;
varying flat vec2 season;
varying flat float own;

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
	open = COLOR.r;
	own = INSTANCE_CUSTOM.a;
	season = vec2(0.0);
	state = 0.0;
	if (changes > 0.0) {
		season = tree_season(own, changes);
		state = card_state(COLOR.b, season.y);
		if (state > 1.5) {
			VERTEX = vec3(0.0);                      // fallen: the picture shrinks to nothing
		}
	}
	cloud = cloud_shadow(origin.xz);
}

void fragment() {
	bool twigs = state > 0.5;
	vec4 t;
	if (twigs) {
		t = texture(bare, UV, -0.6);
	} else {
		t = texture(albedo, UV, -0.6);
	}
	// Coverage shrinks in the smaller copies of the picture, so sharpen and lift it with distance.
	// Worked out by hand: the OpenGL renderer that the emulator uses has no textureQueryLod.
	vec2 texels = vec2(textureSize(albedo, 0));
	vec2 dx = dFdx(UV) * texels;
	vec2 dy = dFdy(UV) * texels;
	float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-6));
	float a = t.a * (1.0 + max(0.0, lod) * (twigs ? 0.0 : fill));
	if (a < (twigs ? twig_limit(UV * texels, lod) : 0.42)) {
		discard;
	}
	// The smaller copies of the picture lose the gaps between leaves, so bring that contrast back.
	float light_and_dark = dot(t.rgb, vec3(0.35, 0.55, 0.1)) / 0.085;
	vec3 c = t.rgb * tint * vec3(0.72, 0.82, 0.80) * mix(1.0, clamp(light_and_dark, 0.25, 2.0), 0.75);
	if (twigs) {
		c = t.rgb * mix(vec3(1.0), tint, 0.4) * vec3(0.50, 0.52, 0.54);
	} else if (changes > 0.0) {
		c = leaf_color(c, own, season.x, changes);
	}
	c = mix(c, vec3(0.52, 0.56, 0.62), course_look.z * 0.55 * COLOR.r);
	ALBEDO = c;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 d = texture(normal, UV).xyz * 2.0 - 1.0;
	NORMAL = normalize(n + (TANGENT * d.x + BINORMAL * d.y) * 0.9);
	AO = mix(mix(0.3, 0.75, season.y), 1.0, COLOR.r);
	AO_LIGHT_AFFECT = 0.55;
	ROUGHNESS = 0.9;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float sun = mix(0.22, 1.0, ATTENUATION) * cloud;      // thousands of small gaps let some light through
	float through = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 3.0) * 0.6 + 0.10;
	DIFFUSE_LIGHT += LIGHT_COLOR * sun * (clamp(ndl * 0.85 + 0.15, 0.0, 1.0) + vec3(0.95, 1.1, 0.35) * through * open) / PI;
	vec3 h = normalize(VIEW + LIGHT);
	SPECULAR_LIGHT += LIGHT_COLOR * sun * pow(clamp(dot(NORMAL, h), 0.0, 1.0), 14.0) * 0.012;
}
