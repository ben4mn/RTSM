class_name DeckBar
extends DeckPanel
## A row or rows of cards along the bottom. Override `build()`: add the cards,
## then name their order in `rows`. A hidden card leaves its place empty, so
## the others never move. An open bar takes every touch on its rectangle.

const FADE_SECONDS := 0.12

## Card ids, top row first.
var rows: Array[Array] = []
## Where the sentence goes while this bar is open, in viewport units.
var line_rect: Rect2
## The one card that stays while a place on the map is chosen: the others
## fade and their places belong to the map. &"" brings them back.
var alone: StringName = &"": set = _set_alone

var _closed_until: int = 0


func layout(geo: Dictionary) -> void:
	var counts: Array[int] = []
	var ids: Array[StringName] = []
	for row: Array in rows:
		counts.append(row.size())
		for id: StringName in row:
			ids.append(id)
	var places: Dictionary = DeckGeometry.bar(geo, counts)
	place(places["area"])
	line_rect = places["line"]
	for index: int in ids.size():
		cards[ids[index]].place(places["slots"][index])


## For a card lit by a tap: the places of the others still swallow a tap this
## long, or a player who changes his mind builds right there.
func keep_closed(msec: int) -> void:
	_closed_until = Time.get_ticks_msec() + msec


func _is_open_to_map() -> bool:
	return alone != &"" and Time.get_ticks_msec() >= _closed_until


func _has_point(point: Vector2) -> bool:
	return super(point) if _is_open_to_map() else Rect2(Vector2.ZERO, size).has_point(point)


func get_bounds() -> Array[Rect2]:
	if _is_open_to_map():
		return super()
	var bounds: Array[Rect2] = []
	if is_visible_in_tree() and size.x > 0.0:
		bounds.append(get_global_rect())
	return bounds


func _set_alone(id: StringName) -> void:
	if id == alone:
		return
	alone = id
	_closed_until = 0
	for key: StringName in cards:
		var card: DeckCard = cards[key]
		var stays: bool = id == &"" or key == id
		card.mouse_filter = Control.MOUSE_FILTER_STOP if stays else Control.MOUSE_FILTER_IGNORE
		if not stays:
			card.cancel_press()
		if is_visible_in_tree():
			create_tween().tween_property(card, "modulate:a", 1.0 if stays else 0.0, FADE_SECONDS)
		else:
			card.modulate.a = 1.0 if stays else 0.0
