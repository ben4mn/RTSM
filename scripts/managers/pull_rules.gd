class_name PullRules
extends RefCounted
## Reads the one finger on the map. A short, quick and nearly straight stroke
## is an order for the place where it began: up "go there next", down "run
## there". A tap that slipped is still a tap. Everything else looks round.
## Distances are viewport units, times real milliseconds.

enum Stroke { LOOK, TAP, UP, DOWN }

## A finger that never got this far from its place did not move.
const STILL := 12.0
## A tap may slip this far, and a slow thumb is this slow.
const SLIP := 22.0
const SLIP_MSEC := 600
## Longer than this is a look round. A thumb's own short stroke is 40 to 100.
const LONGEST := 110.0
## But a frightened thumb that pulls down from its men in a fight goes this far,
## and as far to the side as down.
const LONGEST_FLIGHT := 200.0
const SLANT_FLIGHT := 1.0
## From the moment it leaves its place until it lifts. After a rest a stroke up
## may take its time, it means "next" as the rest does; a slow one down is a box.
const PULL_MSEC := 400
## Sideways at most this part of the way up or down: 31 degrees.
const SLANT := 0.6
## A finger that comes back this far changed its mind.
const KEPT := 0.7
## Strokes from the top and bottom edge belong to the phone.
const EDGE := 40.0
## A stroke down from a button: "those fall back". Buttons lie at the bottom, so a
## stroke that ends at the edge of the screen may be shorter.
const BUTTON_STROKE := 30.0
const BUTTON_STROKE_AT_EDGE := 16.0
const BUTTON_MSEC := 500
## A stroke up from a type button: "one more of these". One that goes farther is on
## its way to the map.
const BUTTON_RISE := 90.0
## On the small map a stroke is shorter, and quicker than a look round.
const SMALL_LONGEST := 90.0
const SMALL_MSEC := 300

var from: Vector2
var _at: Vector2
var _farthest: float = 0.0
var _pressed_msec: int = 0
var _left_msec: int = 0
var _spoiled: bool = true
## It began at soldiers in a fight: a stroke down may be long and askew.
var flees: bool = false


func press(at: Vector2, msec: int) -> void:
	from = at
	_at = at
	_farthest = 0.0
	_pressed_msec = msec
	_left_msec = 0
	_spoiled = false
	flees = false


func move(at: Vector2, msec: int) -> void:
	_at = at
	_farthest = maxf(_farthest, from.distance_to(at))
	if _left_msec == 0 and _farthest >= STILL:
		_left_msec = msec


## A second finger, a call, a menu: this finger gives no order any more.
func spoil() -> void:
	_spoiled = true


func is_spoiled() -> bool:
	return _spoiled


## Down, but only as a flight neither too long nor too much askew.
func is_rough_down() -> bool:
	return _at.y > from.y and (_farthest > LONGEST or absf(_at.x - from.x) > (_at.y - from.y) * SLANT)


## A quick and nearly straight stroke down that is too long for an order: a look round,
## or a frightened thumb that has missed its men.
func is_hasty_down(msec: int) -> bool:
	var way: Vector2 = _at - from
	return not _spoiled and way.y > LONGEST and absf(way.x) <= way.y * SLANT and _farthest <= LONGEST_FLIGHT and msec - _left_msec <= PULL_MSEC


## What lifting the finger now means. `held`: it rested before it moved.
func read(msec: int, height: float, held: bool = false) -> Stroke:
	if _spoiled:
		return Stroke.LOOK
	if _farthest < STILL or (_farthest < SLIP and not held and msec - _pressed_msec <= SLIP_MSEC):
		return Stroke.TAP
	return Stroke.LOOK if why_not(msec, height, held) != "" else (Stroke.UP if _at.y < from.y else Stroke.DOWN)


## The same on the small map, where no edge belongs to the phone and a slow finger
## looks round.
func read_small(msec: int) -> Stroke:
	if _farthest < STILL:
		return Stroke.TAP if msec - _pressed_msec <= SLIP_MSEC else Stroke.LOOK
	var way: Vector2 = _at - from
	if _spoiled or absf(way.x) > absf(way.y) * SLANT or _farthest > SMALL_LONGEST or way.length() < _farthest * KEPT or msec - _left_msec > SMALL_MSEC:
		return Stroke.LOOK
	return Stroke.UP if way.y < 0.0 else Stroke.DOWN


## The first thing that makes this stroke a look round, for the play records.
func why_not(msec: int, height: float, held: bool = false) -> String:
	var way: Vector2 = (_at - from).abs()
	var flight: bool = flees and _at.y > from.y
	if _spoiled:
		return "spoiled"
	if way.x > way.y * (SLANT_FLIGHT if flight else SLANT):
		return "slanted"
	if _farthest > (LONGEST_FLIGHT if flight else LONGEST):
		return "long"
	if from.y < EDGE or from.y > height - EDGE:
		return "edge"
	if way.y < SLIP or from.distance_to(_at) < _farthest * KEPT:
		return "short"
	if msec - _left_msec > PULL_MSEC and not (held and _at.y < from.y):
		return "late"
	return ""


## The finger landed on a button. True while lifting it means "fall back".
func is_pull_off_button(msec: int, height: float) -> bool:
	var enough: float = BUTTON_STROKE_AT_EDGE if _at.y >= height - 2.0 else BUTTON_STROKE
	return _at.y - from.y >= enough and _farthest <= LONGEST and _is_quick_and_straight(msec)


## The same, up: lifting it means "one more of these".
func is_rise_off_button(msec: int) -> bool:
	return from.y - _at.y >= BUTTON_STROKE and _farthest <= BUTTON_RISE and _is_quick_and_straight(msec)


func _is_quick_and_straight(msec: int) -> bool:
	var way: Vector2 = _at - from
	return not _spoiled and absf(way.x) <= absf(way.y) * SLANT and way.length() >= _farthest * KEPT and msec - _left_msec <= BUTTON_MSEC


## A slip on a button too short to mean anything.
func is_slip_on_button() -> bool:
	return not _spoiled and _farthest < BUTTON_STROKE
