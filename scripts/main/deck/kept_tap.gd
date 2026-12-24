class_name KeptTap
extends RefCounted
## A tap that came a little too early. When only money or a free building is
## missing it is remembered and carried out the moment the price is there, once, as if it was
## tapped then. DeckOrders holds a few of them, the oldest first. Nothing of it
## goes into a save.

const SECONDS := 20.0
## A second tap this soon after the first belongs to it.
const SAME_TAP_MSEC := 400
## How its entry on Undo ends. The button shows a clock instead.
const WAITS := ", waiting"

static var _made: int = 0

## The card it was, or &"" once it is over.
var id: StringName
## What the tap carries besides: {"tile", "crew"} for a building placed by hand.
var args: Dictionary = {}
var title: String

var _deck: ControlDeck
var _cost: Dictionary = {}
var _left: float = 0.0
## Asked besides the price.
var _ready: Callable = Callable()
var _tapped_at: int = Time.get_ticks_msec()
var _number: int = 0


## With `seconds` INF, for the next age, it stays until it is paid or undone.
func _init(deck: ControlDeck, card: StringName, for_title: String, cost: Dictionary, seconds: float = SECONDS, with: Dictionary = {}, ready: Callable = Callable()) -> void:
	_deck = deck
	id = card
	args = with
	title = for_title
	_cost = cost.duplicate()
	_left = seconds
	_ready = ready
	_made += 1
	_number = _made
	_deck.undo.push(title + WAITS, INF, forget, _undo_key())


func is_same_tap() -> bool:
	return Time.get_ticks_msec() - _tapped_at < SAME_TAP_MSEC


## What it still lacks beyond `promised`, {} once it could be paid.
func lacks(promised: Dictionary = {}) -> Dictionary:
	return ResourceManager.get_missing_resources(0, _with(promised))


## The price fell while it waited.
func lower(cost: Dictionary) -> void:
	_cost = cost.duplicate()


func forget() -> void:
	if id != &"":
		_deck.undo.remove(_undo_key())
		id = &""


## Returns the card to tap now, once, or &"". One that waited too long says so.
## `promised` is what the older ones wait for: it is not for this one, and its
## time stands still behind them. It adds its own price as long as it waits.
func advance(seconds: float, promised: Dictionary = {}) -> StringName:
	if id == &"":
		return &""
	if not _cost.keys().any(func(kind: String) -> bool: return promised.has(kind)):
		_left -= seconds
	var due: StringName = id if is_due(promised) else &""
	# What cannot be taken back any more is not done either.
	if not _deck.undo.has(_undo_key()):
		due = &""
		_left = 0.0
	if due == &"" and _left <= 0.0:
		_deck.say("%s no longer waits" % title)
	if due != &"" or _left <= 0.0:
		forget()
	else:
		promise(promised)
	return due


## Where its Undo stands among the others.
func undo_place() -> int:
	return _deck.undo.place_of(_undo_key())


func is_due(promised: Dictionary = {}) -> bool:
	return ResourceManager.can_afford(0, _with(promised)) and (not _ready.is_valid() or _ready.call())


## One that waits without an end promises nothing: it would stop all the others.
func promise(promised: Dictionary) -> void:
	if _left != INF:
		promised.merge(_with(promised), true)


func _with(promised: Dictionary) -> Dictionary:
	var total: Dictionary = {}
	for kind: String in _cost:
		total[kind] = int(_cost[kind]) + int(promised.get(kind, 0))
	return total


func _undo_key() -> StringName:
	return StringName("kept:%d" % _number)
