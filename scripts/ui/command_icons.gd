class_name CommandIcons
extends RefCounted
## Original, shared command glyphs. Button behavior belongs to the caller.

const ICON_KEYS: PackedStringArray = [
	"build", "base", "economy", "army", "food", "wood", "gold", "population",
	"pause", "resume", "view", "select_area", "clear", "more", "back",
	"zoom_in", "zoom_out", "reset", "center", "move", "attack", "stop",
	"patrol", "stance", "idle", "repeat", "queue", "age_up", "info", "close",
	"check", "group_save", "group_recall", "find", "undo", "rally", "sacred", "farm",
	"research", "bell", "garrison", "repair", "hurt", "run_home", "half", "charge",
]
const BADGE_NODE_NAME := "CommandIconBadge"
const GLYPH_SIZE := 24
const GAP := 6
const CORNER_RADIUS := 16
static var _textures: Dictionary = {}


static func get_icon(key: String) -> Texture2D:
	if key not in ICON_KEYS:
		return null
	if not _textures.has(key):
		_textures[key] = load("res://assets/ui/icons/%s.svg" % key) as Texture2D
	return _textures[key] as Texture2D


static func apply(button: Button, key: String, accessible_label: String, caption: String = "", labeled: bool = false) -> void:
	button.icon = get_icon(key)
	button.text = caption
	button.tooltip_text = accessible_label
	button.accessibility_name = accessible_label
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if labeled or caption.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP if labeled else VERTICAL_ALIGNMENT_CENTER
	button.expand_icon = false
	var width: int = 20 if labeled else GLYPH_SIZE
	var gap: int = 1 if labeled else GAP
	if button.get_theme_constant("icon_max_width") != width: button.add_theme_constant_override("icon_max_width", width)
	if button.get_theme_constant("h_separation") != gap: button.add_theme_constant_override("h_separation", gap)
	if labeled and button.get_theme_font_size("font_size") != 10: button.add_theme_font_size_override("font_size", 10)
	var horizontal: float = 3.0 if labeled else 6.0
	var vertical: float = 2.0 if labeled else 4.0
	# Before tree entry, Control lookups can still return the engine fallback
	# even when theme is assigned. Read that resource directly for entries the
	# caller has not overridden; otherwise decoration would freeze the fallback.
	var pending_theme: Theme = button.theme if not button.is_inside_tree() else null
	# Match the theme's pressed/disabled contrast, including primary actions.
	for state: String in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		var font_key: String = "font_color" if state == "normal" else "font_%s_color" % state
		var font_color: Color = button.get_theme_color(font_key)
		if pending_theme != null and not button.has_theme_color_override(font_key) and pending_theme.has_color(font_key, "Button"):
			font_color = pending_theme.get_color(font_key, "Button")
		if button.get_theme_color("icon_%s_color" % state) != font_color:
			button.add_theme_color_override("icon_%s_color" % state, font_color)
		var style: StyleBox = button.get_theme_stylebox(state)
		if pending_theme != null and not button.has_theme_stylebox_override(state) and pending_theme.has_stylebox(state, "Button"):
			style = pending_theme.get_stylebox(state, "Button")
		var corner_radius: int = 24 if key in ["close", "back", "info", "pause", "resume", "zoom_in", "zoom_out", "more", "repeat"] else CORNER_RADIUS
		if style.get_content_margin(SIDE_LEFT) == horizontal and style.get_content_margin(SIDE_RIGHT) == horizontal and style.get_content_margin(SIDE_TOP) == vertical and style.get_content_margin(SIDE_BOTTOM) == vertical and style is StyleBoxFlat and (style as StyleBoxFlat).corner_radius_top_left == corner_radius:
			continue
		var compact: StyleBox = style.duplicate()
		compact.set_content_margin(SIDE_LEFT, horizontal)
		compact.set_content_margin(SIDE_RIGHT, horizontal)
		compact.set_content_margin(SIDE_TOP, vertical)
		compact.set_content_margin(SIDE_BOTTOM, vertical)
		if compact is StyleBoxFlat:
			(compact as StyleBoxFlat).set_corner_radius_all(corner_radius)
		button.add_theme_stylebox_override(state, compact)


static func apply_labeled(button: Button, key: String, accessible_label: String, caption: String) -> void:
	# Decorate directly at the final size. Repeated live count/caption updates
	# must not alternate compact styles and rebuild twelve resources per button.
	apply(button, key, accessible_label, caption, true)
