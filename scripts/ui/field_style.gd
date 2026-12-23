class_name FieldStyle
extends RefCounted
## Quiet cloth surfaces and tactile silhouettes for the illustrated battlefield.
## Decoration only: hit rectangles, input ownership and game actions stay intact.

const CLOTH := KingdomTheme.INK_PANEL
const CLOTH_LIGHT := KingdomTheme.INK_LIGHT
const STITCH := KingdomTheme.BORDER


static func surface(radius: int = 14) -> StyleBoxFlat:
	var style := KingdomTheme.panel_style(CLOTH, STITCH, radius + 6)
	style.border_color = STITCH
	style.shadow_color = Color(0.04, 0.08, 0.07, 0.22)
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 2)
	return style


static func soften(button: Button, radius: int = 12, cloth: bool = false) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var original: StyleBox = button.get_theme_stylebox(state)
		if not original is StyleBoxFlat:
			continue
		var style := original.duplicate() as StyleBoxFlat
		style.set_corner_radius_all(KingdomTheme.soft_radius(radius))
		if cloth and state in ["normal", "hover"]:
			style.bg_color = CLOTH_LIGHT if state == "hover" else CLOTH
			style.border_color = KingdomTheme.GOLD if state == "hover" else STITCH
		button.add_theme_stylebox_override(state, style)
