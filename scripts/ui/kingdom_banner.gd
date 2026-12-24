extends Button
## The whole illustration is a single choice. Keep the unit on the same side
## and at the same scale as its peers so a glance compares all three armies.

const OAK := preload("res://assets/resources/company_oak.svg")
const PINE := preload("res://assets/resources/company_pine.svg")
const CLOTH := [Color("294659"), Color("603c35"), Color("395047")]
const SKY := [Color("88bfd9"), Color("afd0bc"), Color("eca16f")]
const HORIZON := [Color("f4e4bd"), Color("ffdf9e"), Color("fddd98")]
const RIDGE := [Color("83a396"), Color("749783"), Color("c38356")]
const GRASS := [Color("aec17c"), Color("96ad72"), Color("d3b368")]

var kingdom: int
var hero: Texture2D
var town: Texture2D
var _crest: Texture2D
var _sky: GradientTexture2D
var _name: String
var _caption: String
var _frame: StyleBoxFlat
var _compact := false
var _hop: Tween
var _lift := 0.0
## Only the scene, for a key that brings its own words.
var bare := false


func setup(id: int) -> void:
	kingdom = id
	var definition := CivilizationData.get_definition(id)
	_name = definition.name
	_caption = definition.caption
	_crest = load(str(definition.icon_path))
	town = load(KingdomArt.building_path(id, BuildingData.BuildingType.TOWN_CENTER))
	for role: int in definition.unit_overrides:
		if not CivilizationData.get_unit_ability(id, role).is_empty():
			hero = load(KingdomArt.unit_path(id, role))
			break
	_sky = GradientTexture2D.new()
	_sky.width = 4
	_sky.height = 64
	_sky.gradient = Gradient.new()
	_sky.gradient.colors = PackedColorArray([SKY[id], HORIZON[id]])
	_sky.fill_to = Vector2(0, 0.7)
	_frame = KingdomTheme.panel_style(CLOTH[id], KingdomTheme.BORDER, 14)
	_frame.set_content_margin_all(0)
	name = "Civilization%d" % id
	accessibility_name = "%s. %s." % [_name, _caption]
	toggle_mode = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	custom_minimum_size = Vector2(0, 48)
	# Draw the frame and focus ring around the art, with no caption-sized
	# minimum width. Button still owns touch, tab, accept and pressed state.
	for state: String in ["normal", "pressed", "hover", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())


func show_compact(compact: bool) -> void:
	_compact = compact
	queue_redraw()


## The hero answers the tap that chose him.
func hop() -> void:
	if GameManager.reduced_motion:
		return
	if _hop != null:
		_hop.kill()
	_hop = create_tween()
	_hop.tween_method(_raise, 0.0, 1.0, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hop.tween_method(_raise, 1.0, 0.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _raise(lift: float) -> void:
	_lift = lift
	queue_redraw()


func _draw() -> void:
	if bare:
		_landscape(Rect2(Vector2.ZERO, size))
		return
	if size.x < 64 or size.y < 40 or _frame == null:
		return
	var chosen := button_pressed
	var focused := has_focus() or is_hovered()
	_frame.bg_color = KingdomTheme.GOLD if chosen else CLOTH[kingdom]
	_frame.border_color = KingdomTheme.PARCHMENT if focused else (KingdomTheme.GOLD if chosen else Color("748376"))
	_frame.set_border_width_all(2 if focused or chosen else 1)
	draw_style_box(_frame, Rect2(Vector2.ZERO, size))
	var ink := KingdomTheme.INK if chosen else KingdomTheme.PARCHMENT
	var small := size.x < 184
	var compact := _compact or size.y < 97
	var header := size.y if compact else clampf(size.y * 0.2, 29.0, 39.0)
	var badge := minf(header - 5.0, 24.0 if small else 30.0)
	draw_texture_rect(_crest, Rect2(8, (header - badge) * 0.5, badge, badge), false)
	_center_text(_name, KingdomTheme.FONT_HEADING, 15 if small else 18, header * 0.5, ink)
	if chosen:
		var p := Vector2(size.x - (17 if small else 22), header * 0.5)
		draw_polyline(PackedVector2Array([p + Vector2(-6, 0), p + Vector2(-2, 4), p + Vector2(6, -5)]), ink, 2.8, true)
	if compact:
		return
	var footer := clampf(size.y * 0.17, 24.0, 33.0)
	var scene := Rect2(4, header, size.x - 8, size.y - header - footer)
	_landscape(scene)
	_center_text(_caption, KingdomTheme.FONT_MEDIUM, 14 if small else 16, size.y - footer * 0.5, ink)


func _center_text(line: String, font: Font, px: int, y: float, ink: Color) -> void:
	var baseline := roundf(y + (font.get_ascent(px) - font.get_descent(px)) * 0.5)
	draw_string(font, Vector2(0, baseline), line, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, ink)


func _landscape(rect: Rect2) -> void:
	var w := rect.size.x
	var h := rect.size.y
	draw_texture_rect(_sky, rect, false)
	draw_set_transform(rect.position)
	var sun := Vector2(w * 0.45, h * 0.31)
	var radius := minf(w * 0.11, h * 0.19)
	draw_circle(sun, radius * 1.4, Color(1, 0.96, 0.72, 0.23), true, -1, true)
	draw_circle(sun, radius, Color("fff1bd"), true, -1, true)
	var steppe := kingdom == CivilizationData.Civilization.SUNSTRIDE_CLANS
	var hills := PackedVector2Array([Vector2(0, h * 0.38), Vector2(w * 0.16, h * 0.28),
		Vector2(w * 0.42, h * 0.50), Vector2(w * 0.73, h * (0.32 if steppe else 0.12)),
		Vector2(w, h * 0.4), Vector2(w, h), Vector2(0, h)])
	draw_colored_polygon(hills, RIDGE[kingdom])
	draw_colored_polygon(PackedVector2Array([Vector2(0, h * 0.54), Vector2(w * 0.28, h * 0.43),
		Vector2(w * 0.66, h * 0.59), Vector2(w, h * 0.49), Vector2(w, h), Vector2(0, h)]), GRASS[kingdom])
	# An ochre track leads out of the town and behind the rider.
	draw_colored_polygon(PackedVector2Array([Vector2(w * 0.23, h * 0.73), Vector2(w * 0.3, h * 0.73),
		Vector2(w * 0.63, h), Vector2(w * 0.34, h)]), Color("eed197"))
	if not steppe:
		var tree := OAK if kingdom == CivilizationData.Civilization.CROWNLANDS else PINE
		_stamp(tree, Vector2(0.11 * w, 0.72 * h), Vector2(w * 0.20, h * 0.40))
		_stamp(tree, Vector2(0.90 * w, 0.64 * h), Vector2(w * 0.16, h * 0.29))
	_stamp(town, Vector2(w * 0.29, h * 0.78), Vector2(w * 0.44, h * 0.58))
	_stamp(hero, Vector2(w * 0.68, h * (0.98 - 0.08 * _lift)), Vector2(w * 0.56, h * 0.96))
	draw_set_transform(Vector2.ZERO)


func _stamp(texture: Texture2D, foot: Vector2, bounds: Vector2) -> void:
	var dimensions := texture.get_size()
	dimensions *= minf(bounds.x / dimensions.x, bounds.y / dimensions.y)
	draw_texture_rect(texture, Rect2(foot - Vector2(dimensions.x * 0.5, dimensions.y), dimensions), false)
