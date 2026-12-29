// The shaders here reckon with amounts of light. Vulkan hands them pictures that way; OpenGL, which browsers use,
// hands them colours as a screen shows them and wants ALBEDO, EMISSION and the sky's COLOR back the same way.
// Wrap every `source_color` you read in `painted` and every colour you write in `paint`.

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 painted(vec3 c) {
	// The same sum as the engine's own.
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

vec3 paint(vec3 c) {
	return max(1.055 * pow(max(c, vec3(0.0)), vec3(0.416666667)) - 0.055, vec3(0.0));
}
#else
vec3 painted(vec3 c) {
	return c;
}

vec3 paint(vec3 c) {
	return c;
}
#endif
