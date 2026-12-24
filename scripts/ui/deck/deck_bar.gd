class_name DeckBar
extends DeckPanel
## A row or rows of cards along the bottom. Override `build()`: add the cards,
## then name their order in `rows`. A hidden card leaves its place empty, so
## the others never move, and that place belongs to the map.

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


## The card under a point of the screen that takes touches now, or null.
func card_at(point: Vector2) -> DeckCard:
	for card: DeckCard in cards.values():
		if card.is_visible_in_tree() and card.mouse_filter != MOUSE_FILTER_IGNORE and card.get_global_rect().grow(DeckGeometry.GAP * 0.5).has_point(point):
			return card
	return null


## A finger lies on one of its cards, or one waits for a place on the map.
func is_in_use() -> bool:
	return alone != &"" or cards.values().any(func(card: DeckCard) -> bool: return card.is_held())


func _has_point(point: Vector2) -> bool:
	return _touch_rects().any(func(rect: Rect2) -> bool: return rect.has_point(point))


func get_bounds() -> Array[Rect2]:
	var bounds: Array[Rect2] = []
	if is_visible_in_tree():
		for rect: Rect2 in _touch_rects():
			bounds.append(Rect2(global_position + rect.position, rect.size))
	return bounds


## What takes touches, in the bar's own units: each card that is there, the gap
## around it, and under the lowest row everything down to the edge.
func _touch_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var closed: bool = Time.get_ticks_msec() < _closed_until
	for card: DeckCard in cards.values():
		if card.visible and (closed or card.mouse_filter != Control.MOUSE_FILTER_IGNORE):
			var rect: Rect2 = Rect2(card.position, card.size).grow(TOUCH_MARGIN)
			if rect.end.y + card.size.y > size.y:
				rect.end.y = maxf(rect.end.y, size.y)
			rects.append(rect)
	return rects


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
