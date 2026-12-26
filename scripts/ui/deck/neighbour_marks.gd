class_name NeighbourMarks
extends Node2D
## A gold line between buildings that help each other, and the gold square where
## a new one would. It only draws what BuildOrders found.

const GOLD := Color("ffd98a")
const WIDTH := 3.0
const SQUARE_WIDTH := 2.5
const INK_MORE := 2.5
const DASH := 9.0
const KNOT := 5.0

## [from, to] in world units.
var links: Array[PackedVector2Array] = []
## The four corners of the free place, or empty.
var square := PackedVector2Array()


func _init() -> void:
	name = "NeighbourMarks"
	z_index = BuildDrag.LAYER


func show_marks(new_links: Array[PackedVector2Array], new_square: PackedVector2Array) -> void:
	if new_links != links or new_square != square:
		links = new_links
		square = new_square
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
