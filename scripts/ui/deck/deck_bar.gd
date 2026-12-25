class_name DeckBar
extends DeckPanel
## A row or rows of cards along the bottom. Override `build()`: add the cards,
## then name their order in `rows`. No card ever moves. The place of one that is
## not there stays free: one sees the map there, and a tap between its neighbours
## does nothing.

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
var _open_since: int = 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		_open_since = Time.get_ticks_msec()


## The player opened the bar: only what comes later comes unasked.
func comes_unasked() -> bool:
	return super() and Time.get_ticks_msec() - _open_since >= TOGETHER_MSEC


func layout(geo: Dictionary) -> void:
	var counts: Array[int] = []
	var ids: Array[StringName] = []
	for row: Array in rows:
		counts.append(row.size())
		for id: StringName in row:
			ids.append(id)
	var places: Dictionary = DeckGeometry.bar(geo, counts)
	take_places(places)
	for index: int in ids.size():
		cards[ids[index]].place(places["slots"][index])


func take_places(places: Dictionary) -> void:
	place(places["area"])
	line_rect = places["line"]
	lesson_rect = places.get("lesson", line_rect)
	above = places.get("above", Rect2())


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


## `point`, of the screen, lies between two cards of a row.
func spans(point: Vector2) -> bool:
	if not is_visible_in_tree() or alone != &"":
		return false
	return rows.any(func(row: Array) -> bool:
		var across: Rect2 = Rect2()
		for id: StringName in row:
			if cards[id].visible and cards[id].is_here():
				var rect := Rect2(global_position + cards[id].position, cards[id].size)
				across = rect if not across.has_area() else across.merge(rect)
		return across.has_point(point))


## What takes touches, in the bar's own units: every card, the gap around it,
## and under the lowest row everything down to the edge. While one card waits
## for its place on the map it is only that card.
func _touch_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var only: bool = alone != &"" and Time.get_ticks_msec() >= _closed_until
	for card: DeckCard in cards.values():
		if not card.visible or not card.is_here() or only and card.id != alone:
			continue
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
