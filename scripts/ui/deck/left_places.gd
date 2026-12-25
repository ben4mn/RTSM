class_name LeftPlaces
extends Control
## Where a card was a moment ago, in every panel and bar. It takes the tap that
## was already on its way there, or that would send the army to a button that is
## gone. An enemy there is meant himself by whoever has soldiers in the hand.

## A finger came down here and was taken along.
signal caught(point: Vector2)

## The finger that means the place itself comes this much sooner than one that is late:
## for a row the player has closed himself, and for a notice that has faded.
const SOON_MSEC := 300
## So long after that a card was here which somebody may still look for.
const AFTER_MSEC := 1300

## (point of the screen) -> bool: soldiers are picked, and an enemy stands there.
var means_enemy: Callable = Callable()
## Whatever leaves now makes room for a finger that is already on its way to the map.
var is_soon: bool = false

## Rect2 in viewport units -> until when (msec of real time).
var _places: Dictionary[Rect2, int] = {}


func _init() -> void:
	name = "LeftPlaces"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


## A notice that fades has held its place for a while already.
func keep(place: Rect2, was_inert: bool = false) -> void:
	_places[place.grow(DeckPanel.TOUCH_MARGIN)] = Time.get_ticks_msec() + ControlDeck.LEAVE_MSEC - (SOON_MSEC if was_inert or is_soon else 0)


func clear() -> void:
	_places.clear()


## A tap at this point of the screen was meant for the card that has just gone.
func holds(point: Vector2) -> bool:
	return _is_left(point, 0) and not (means_enemy.is_valid() and bool(means_enemy.call(point)))


## A card was here a moment ago, or a little longer.
func was_here(point: Vector2) -> bool:
	return _is_left(point, AFTER_MSEC)


## The next tap there counts.
func forget(point: Vector2) -> void:
	for place: Rect2 in _places.keys():
		if place.has_point(point):
			_places.erase(place)


func _is_left(point: Vector2, after: int) -> bool:
	var now: int = Time.get_ticks_msec()
	for place: Rect2 in _places.keys():
		if _places[place] + AFTER_MSEC <= now:
			_places.erase(place)
		elif _places[place] + after > now and place.has_point(point):
			return true
	return false


func _has_point(point: Vector2) -> bool:
	return not _places.is_empty() and holds(get_global_transform() * point)


func _gui_input(event: InputEvent) -> void:
	accept_event()
	if event is InputEventScreenTouch and event.pressed:
		caught.emit(get_global_transform() * event.position)
