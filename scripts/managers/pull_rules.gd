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
## Longer than this is a look round. A thumb's own short stroke is 40 to 130.
const LONGEST := 140.0
## From the moment it leaves its place until it lifts. A finger that rested
## first (it holds the ground) may take its time.
const PULL_MSEC := 400
## Sideways at most this part of the way up or down: 31 degrees.
const SLANT := 0.6
## A finger that comes back this far changed its mind.
const KEPT := 0.7
## Strokes from the top and bottom edge belong to the phone.
const EDGE := 40.0
## A stroke down from a button: "those run home". Buttons lie at the bottom, so a
## stroke that ends at the edge of the screen may be shorter.
const BUTTON_STROKE := 30.0
const BUTTON_STROKE_AT_EDGE := 16.0
const BUTTON_MSEC := 500

var from: Vector2
var _at: Vector2
var _farthest: float = 0.0
var _pressed_msec: int = 0
var _left_msec: int = 0
var _spoiled: bool = true


func press(at: Vector2, msec: int) -> void:
	from = at
	_at = at
	_farthest = 0.0
	_pressed_msec = msec
	_left_msec = 0
	_spoiled = false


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


## What lifting the finger now means. `held`: it rested before it moved.
func read(msec: int, height: float, held: bool = false) -> Stroke:
	if _spoiled:
		return Stroke.LOOK
	if _farthest < STILL or (_farthest < SLIP and not held and msec - _pressed_msec <= SLIP_MSEC):
		return Stroke.TAP
	return Stroke.LOOK if why_not(msec, height, held) != "" else (Stroke.UP if _at.y < from.y else Stroke.DOWN)


## The first thing that makes this stroke a look round, for the play records.
func why_not(msec: int, height: float, held: bool = false) -> String:
	var way: Vector2 = (_at - from).abs()
	if _spoiled:
		return "spoiled"
	if way.x > way.y * SLANT:
		return "slanted"
	if _farthest > LONGEST:
		return "long"
	if from.y < EDGE or from.y > height - EDGE:
		return "edge"
	if way.y < SLIP or from.distance_to(_at) < _farthest * KEPT:
		return "short"
	if not held and msec - _left_msec > PULL_MSEC:
		return "late"
	return ""


## The finger landed on a button. True while lifting it means "run home".
func is_pull_off_button(msec: int, height: float) -> bool:
	var way: Vector2 = _at - from
	var enough: float = BUTTON_STROKE_AT_EDGE if _at.y >= height - 2.0 else BUTTON_STROKE
	return not _spoiled and way.y >= enough and absf(way.x) <= way.y * SLANT and _farthest <= LONGEST \
		and way.length() >= _farthest * KEPT and msec - _left_msec <= BUTTON_MSEC


## A slip on a button too short to mean anything.
func is_slip_on_button() -> bool:
	return not _spoiled and _farthest < BUTTON_STROKE


## Milliseconds between the touch and its first real move, -1 without one.
func rested_msec() -> int:
	return _left_msec - _pressed_msec if _left_msec > 0 else -1
