shader_type canvas_item;

#include "res://assets/shaders/team_cloth.gdshaderinc"

void fragment() {
	COLOR.rgb = dyed(COLOR.rgb);
}
