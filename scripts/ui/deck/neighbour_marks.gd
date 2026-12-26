class_name NeighbourMarks
extends Node2D
## A gold line between buildings that help each other, the gold square where a new
## one would, and small plates with a picture of what it brings. It only draws what
## BuildOrders found.

const GOLD := Color("ffd98a")
const WIDTH := 3.0
const SQUARE_WIDTH := 2.5
const INK_MORE := 2.5
const DASH := 9.0
const KNOT := 5.0
const PLATE := 24.0
const PLATE_ICON := 19.0
const PLATE_TEXT := 17
const PLATE_EDGE := 5.0

## [from, to] in world units.
var links: Array[PackedVector2Array] = []
## The four corners of the free place, or empty.
var square := PackedVector2Array()
## {"at": Vector2 in world units, "icon": Texture2D, "text": "+25%" or ""}
var plates: Array[Dictionary] = []


func _init() -> void:
	name = "NeighbourMarks"
	z_index = BuildDrag.LAYER


func show_marks(new_links: Array[PackedVector2Array], new_square: PackedVector2Array, new_plates: Array[Dictionary] = []) -> void:
	if new_links != links or new_square != square or new_plates != plates:
		links = new_links
		square = new_square
		plates = new_plates
		queue_redraw()


## The corners of these tiles on the ground.
static func corners(place: Rect2i, map: Node2D) -> PackedVector2Array:
	if not place.has_area():
		return PackedVector2Array()
	var first: Vector2 = map.tile_to_world(place.position)
	var right: Vector2 = map.tile_to_world(place.position + Vector2i.RIGHT) - first
	var down: Vector2 = map.tile_to_world(place.position + Vector2i.DOWN) - first
	first -= (right + down) * 0.5
	return PackedVector2Array([first, first + right * place.size.x, first + right * place.size.x + down * place.size.y, first + down * place.size.y])


func _draw() -> void:
	var pixel: float = 1.0 / maxf(0.1, get_canvas_transform().x.length())
	if not square.is_empty():
		draw_colored_polygon(square, Color(GOLD, 0.22))
		draw_polyline(square + PackedVector2Array([square[0]]), Color(VFX.MARK_INK, 0.7), (SQUARE_WIDTH + INK_MORE) * pixel, true)
		draw_polyline(square + PackedVector2Array([square[0]]), GOLD, SQUARE_WIDTH * pixel, true)
	for link: PackedVector2Array in links:
		draw_line(link[0], link[1], Color(VFX.MARK_INK, 0.7), (WIDTH + INK_MORE) * pixel, true)
		draw_dashed_line(link[0], link[1], GOLD, WIDTH * pixel, DASH * pixel, true, true)
		for end: Vector2 in link:
			draw_circle(end, (KNOT + INK_MORE * 0.5) * pixel, Color(VFX.MARK_INK, 0.7))
			draw_circle(end, KNOT * pixel, GOLD)
	for plate: Dictionary in plates:
		_draw_plate(plate, pixel)


## Always the same size on the screen, however far away the map is.
func _draw_plate(plate: Dictionary, pixel: float) -> void:
	var text: String = plate["text"]
	var words: float = 0.0 if text.is_empty() else DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PLATE_TEXT).x + 3.0
	var room := Vector2(PLATE_ICON + PLATE_EDGE * 2.0 + words, PLATE)
	draw_set_transform(plate["at"], 0.0, Vector2.ONE * pixel)
	var ground := StyleBoxFlat.new()
	ground.bg_color = KingdomTheme.INK_PANEL
	ground.border_color = GOLD
	ground.set_border_width_all(1)
	ground.set_corner_radius_all(roundi(PLATE * 0.5))
	draw_style_box(ground, Rect2(-room * 0.5, room))
	var icon: Texture2D = plate["icon"]
	var drawn: Vector2 = icon.get_size() * PLATE_ICON / maxf(icon.get_width(), icon.get_height())
	draw_texture_rect(icon, Rect2(Vector2(-room.x * 0.5 + PLATE_EDGE + PLATE_ICON * 0.5, 0) - drawn * 0.5, drawn), false)
	if not text.is_empty():
		var line: float = (DeckCard.FACE.get_ascent(PLATE_TEXT) - DeckCard.FACE.get_descent(PLATE_TEXT)) * 0.5
		draw_string(DeckCard.FACE, Vector2(-room.x * 0.5 + PLATE_EDGE + PLATE_ICON + 3.0, line), text, HORIZONTAL_ALIGNMENT_LEFT, -1, PLATE_TEXT, KingdomTheme.PARCHMENT)
	draw_set_transform(Vector2.ZERO)
