class_name SiteMarker
extends Control
## Shows at the edge of the screen where a new building goes up while its
## place is out of view. It takes no touches.

const SECONDS := 8.0
const RADIUS := 19.0
const LIMIT := 3
## Middle to middle of two markers.
const APART := RADIUS * 2.0 + 6.0
## Room for the arrow between the disc and the edge of the free area.
const INSET := 32.0

var _deck: ControlDeck
var _entries: Array[Dictionary] = []


func _init(deck: ControlDeck) -> void:
	name = "SiteMarker"
	_deck = deck
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_process(false)


func point_to(world: Vector2, picture: Texture2D) -> void:
	_entries.append({"world": world, "picture": picture, "left": SECONDS})
	if _entries.size() > LIMIT:
		_entries.pop_front()
	set_process(true)


func forget(world: Vector2) -> void:
	_entries = _entries.filter(func(entry: Dictionary) -> bool: return entry["world"] != world)
	queue_redraw()


## Where the marker for `world` stands now, or INF while the place is in view.
func place_of(world: Vector2) -> Vector2:
	var spot: Vector2 = get_viewport().get_canvas_transform() * world
	if get_viewport().get_visible_rect().has_point(spot) or _deck.geometry.is_empty():
		return Vector2.INF
	var free: Rect2 = _deck.geometry["safe"]
	free = free.grow_individual(-INSET, -INSET - DeckGeometry.TOP_HEIGHT - DeckGeometry.MARGIN, -INSET, -INSET)
	var middle: Vector2 = free.get_center()
	var at: Vector2 = spot.clamp(free.position, free.end)
	# Off the cards, the sentence, the minimap and Undo, along the line to the middle.
	var taken: Array = _deck.get_occlusion_rects()
	taken.append_array([_deck.geometry["minimap"], _deck.geometry["undo"], (_deck.get_node("Line") as Control).get_global_rect()])
	for step: int in 12:
		if not taken.any(func(rect: Rect2) -> bool: return rect.grow(RADIUS).has_point(at)):
			break
		at = at.lerp(middle, 0.15)
	return at


func _process(delta: float) -> void:
	for entry: Dictionary in _entries:
		entry["left"] -= delta / maxf(0.01, Engine.time_scale)
	_entries = _entries.filter(func(entry: Dictionary) -> bool: return entry["left"] > 0.0)
	set_process(not _entries.is_empty())
	queue_redraw()


## Where each marker is drawn, INF for a place in view. Two buildings beyond
## the same edge stand side by side, not on top of each other.
func places() -> Array[Vector2]:
	var spots: Array[Vector2] = []
	var middle: Vector2 = get_viewport().get_visible_rect().get_center()
	for entry: Dictionary in _entries:
		var at: Vector2 = place_of(entry["world"])
		# Along the edge, towards its middle.
		var off: Vector2 = (middle - at) / middle
		var aside := Vector2(0, APART if off.y > 0.0 else -APART) if absf(off.x) > absf(off.y) else Vector2(APART if off.x > 0.0 else -APART, 0)
		while at.is_finite() and spots.any(func(other: Vector2) -> bool: return at.distance_to(other) < APART - 1.0):
			at += aside
		spots.append(at)
	return spots


func _draw() -> void:
	var spots: Array[Vector2] = places()
	for index: int in _entries.size():
		var entry: Dictionary = _entries[index]
		var at: Vector2 = spots[index]
		if not at.is_finite():
			continue
		var out: Vector2 = (get_viewport().get_canvas_transform() * (entry["world"] as Vector2) - at).normalized()
		var side: Vector2 = out.orthogonal()
		draw_colored_polygon(PackedVector2Array([at + out * (RADIUS + 11.0), at + out * (RADIUS - 2.0) + side * 9.0, at + out * (RADIUS - 2.0) - side * 9.0]), KingdomTheme.PARCHMENT)
		draw_circle(at, RADIUS + 1.5, KingdomTheme.PARCHMENT, true, -1.0, true)
		draw_circle(at, RADIUS, KingdomTheme.INK_PANEL, true, -1.0, true)
		var picture: Texture2D = entry["picture"]
		var ink: Rect2 = KingdomArt.ink_rect(picture)
		var box: Vector2 = ink.size * minf((RADIUS * 1.5) / ink.size.x, (RADIUS * 1.5) / ink.size.y)
		draw_texture_rect_region(picture, Rect2(at - box * 0.5, box), ink)
