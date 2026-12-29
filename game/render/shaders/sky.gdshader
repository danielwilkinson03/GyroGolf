shader_type sky;
render_mode use_half_res_pass;

#include "paint.gdshaderinc"

uniform sampler2D picture : filter_linear, repeat_enable;      // sun in the middle, 90 to -8 degrees
uniform float sun_azimuth = 0.0;       // radians clockwise from north
uniform float brightness = 1.0;
uniform vec3 haze : source_color = vec3(0.7, 0.78, 0.86);
uniform float fogginess = 0.0;
uniform vec3 sun_disc = vec3(0.0);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);

vec3 photo(vec3 d) {
	float u = 0.5 + (atan(d.x, -d.z) - sun_azimuth) / TAU;
	float down = degrees(acos(clamp(d.y, -1.0, 1.0)));
	vec3 c = textureLod(picture, vec2(u, clamp(down / 98.0, 0.001, 0.999)), 0.0).rgb;
	c = pow(c, vec3(2.2));
	return c / max(1.0 - c, 0.02);
}

void sky() {
	vec3 d = EYEDIR;
	vec3 mist = painted(haze);
	vec3 c = photo(vec3(d.x, max(d.y, 0.004), d.z)) * brightness;
	float low = 1.0 - smoothstep(0.0, 0.10 + fogginess * 0.8, d.y);
	c = mix(c, mist, max(low * (0.35 + 0.65 * fogginess), fogginess * 0.85));
	c = mix(c, mist * 0.55, smoothstep(0.0, -0.12, d.y));
	if (!AT_CUBEMAP_PASS) {
		float a = acos(clamp(dot(d, sun_dir), -1.0, 1.0));
		c += sun_disc * (smoothstep(0.0062, 0.0045, a) * 40.0 + 0.35 * exp(-a * 26.0)) * (1.0 - fogginess);
	}
	// The mirror image of the sky that lights the course holds no more than this in OpenGL.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	c = min(c, vec3(4.0));
#endif
	COLOR = paint(c);
}
