class_name LeftPlaces
extends Control
## Where a card was a moment ago, in every panel and bar. It takes the tap that
## was already on its way there, or that would send the army to a button that is
## gone.

## Rect2 in viewport units -> until when (msec of real time).
var _places: Dictionary[Rect2, int] = {}


func _init() -> void:
	name = "LeftPlaces"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


## A notice that fades has held its place for a while already.
func keep(place: Rect2, was_inert: bool = false) -> void:
	_places[place.grow(DeckPanel.TOUCH_MARGIN)] = Time.get_ticks_msec() + ControlDeck.LEAVE_MSEC - (NoticeLane.LEAVE_MSEC if was_inert else 0)


## All of it, for a picture that has just jumped under the finger.
func keep_all(msec: int) -> void:
	_places[Rect2(Vector2.ZERO, size)] = Time.get_ticks_msec() + msec


func clear() -> void:
	_places.clear()


func rects() -> Array[Rect2]:
	var now: int = Time.get_ticks_msec()
	var held: Array[Rect2] = []
	for place: Rect2 in _places.keys():
		if _places[place] > now:
			held.append(place)
		else:
			_places.erase(place)
	return held


func _has_point(point: Vector2) -> bool:
	if _places.is_empty():
		return false
	var at: Vector2 = get_global_transform() * point
	return rects().any(func(place: Rect2) -> bool: return place.has_point(at))


func _gui_input(_event: InputEvent) -> void:
	accept_event()
