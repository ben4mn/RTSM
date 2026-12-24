class_name DeckBar
extends DeckPanel
## A row or rows of cards along the bottom. Override `build()`: add the cards,
## then name their order in `rows`. No card ever moves, and an empty place of an
## open bar is not the map: it takes the touch as a card does.

const FADE_SECONDS := 0.12

## Card ids, top row first.
var rows: Array[Array] = []
## Where the sentence goes while this bar is open, in viewport units.
var line_rect: Rect2
## The one card that stays while a place on the map is chosen: the others
## fade and their places belong to the map. &"" brings them back.
var alone: StringName = &"": set = _set_alone

## As line_rect, for the plate of a lesson: above everything in the bar.
var lesson_rect: Rect2
## What stands above its rows at one side, or nothing, in viewport units.
var above: Rect2
var _closed_until: int = 0
var _fade: Tween
## The places of all cards, in the bar's own units.
var _places: Array[Rect2] = []


func layout(geo: Dictionary) -> void:
	var counts: Array[int] = []
	var ids: Array[StringName] = []
	for row: Array in rows:
		counts.append(row.size())
		for id: StringName in row:
			ids.append(id)
	var places: Dictionary = DeckGeometry.bar(geo, counts)
	take_places(places, places["slots"])
	for index: int in ids.size():
		cards[ids[index]].place(places["slots"][index])


func take_places(places: Dictionary, slots: Array[Rect2]) -> void:
	place(places["area"])
	line_rect = places["line"]
	lesson_rect = places.get("lesson", line_rect)
	above = places.get("above", Rect2())
	_places.clear()
	for slot: Rect2 in slots:
		_places.append(Rect2(slot.position - (places["area"] as Rect2).position, slot.size))


## For a card lit by a tap: the places of the others still swallow a tap this
## long, or a player who changes his mind builds right there.
func keep_closed(msec: int) -> void:
	_closed_until = Time.get_ticks_msec() + msec


## In a gap of a bar a fast finger must not buy anything.
func _card_beside(_point: Vector2) -> DeckCard:
	return null


## The card under a point of the screen that takes touches now, or null.
func card_at(point: Vector2) -> DeckCard:
	for card: DeckCard in cards.values():
		if card.is_visible_in_tree() and card.mouse_filter != MOUSE_FILTER_IGNORE and card.touch_rect().grow(DeckGeometry.GAP * 0.5).has_point(point):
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


## What takes touches, in the bar's own units: every place, the gap around it,
## and under the lowest row everything down to the edge. While one card waits
## for its place on the map it is only that card.
func _touch_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var only: bool = alone != &"" and Time.get_ticks_msec() >= _closed_until
	for place_of: Rect2 in ([Rect2(cards[alone].position, cards[alone].size)] as Array[Rect2]) if only else _places:
		var rect: Rect2 = place_of.grow(TOUCH_MARGIN)
		if rect.end.y + place_of.size.y > size.y:
			rect.end.y = maxf(rect.end.y, size.y)
		rects.append(rect)
	return rects


func _set_alone(id: StringName) -> void:
	if id == alone:
		return
	alone = id
	_closed_until = 0
	if _fade != null:
		_fade.kill()
	_fade = create_tween().set_parallel() if is_visible_in_tree() else null
	for key: StringName in cards:
		var card: DeckCard = cards[key]
		var stays: bool = id == &"" or key == id
		card.mouse_filter = Control.MOUSE_FILTER_STOP if stays else Control.MOUSE_FILTER_IGNORE
		if not stays:
			card.cancel_press()
		if _fade != null:
			_fade.tween_property(card, "modulate:a", 1.0 if stays else 0.0, FADE_SECONDS)
		else:
			card.modulate.a = 1.0 if stays else 0.0
