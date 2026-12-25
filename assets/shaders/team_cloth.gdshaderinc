// Dyes the painted cloth and roofs of one side when both play the same kingdom.
// 0 leaves them, 1 turns blue into red, 2 turns red into blue. Wood, straw,
// fire and stone keep their colours.
uniform int dye = 0;

vec3 dyed(vec3 ink) {
	if (dye == 1) {
		float cloth = smoothstep(0.05, 0.16, ink.b - max(ink.r, ink.g));
		return mix(ink, vec3(ink.b * 1.05, mix(ink.r, ink.g, 0.25) * 0.85, ink.r * 0.95), cloth);
	}
	if (dye == 2) {
		float cloth = smoothstep(0.24, 0.38, ink.r - max(ink.g, ink.b)) * (1.0 - smoothstep(0.08, 0.16, ink.g - ink.b));
		return mix(ink, vec3(ink.b, ink.g + (ink.r - ink.g) * 0.35, ink.r * 0.95), cloth);
	}
	return ink;
}
