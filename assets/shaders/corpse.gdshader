shader_type canvas_item;

// Fallen figures keep their silhouette but lose colour and light, so they read
// as ground detail and never compete with living units. `sunk`: how far they
// have become part of the ground, 0 to 1.
uniform float sunk = 0.0;

void fragment() {
	vec4 ink = COLOR;
	float grey = dot(ink.rgb, vec3(0.30, 0.59, 0.11));
	ink.rgb = mix(ink.rgb, vec3(grey), mix(0.5, 0.85, sunk)) * mix(vec3(0.80, 0.76, 0.72), vec3(0.50, 0.48, 0.45), sunk);
	ink.a *= mix(0.92, 0.42, sunk);
	COLOR = ink;
}
