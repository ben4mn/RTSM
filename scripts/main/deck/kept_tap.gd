class_name KeptTap
extends RefCounted
## A tap that came a little too early. When only money is missing it is
## remembered and carried out the moment the price is there, once, as if it was
## tapped then. The newest one counts. Nothing of it goes into a save.

const SECONDS := 20.0

## The card it was, or &"".
var id: StringName = &""
## What the tap carries besides: {"tile", "crew"} for a building placed by hand.
var args: Dictionary = {}

var _deck: ControlDeck
var _undo_key: StringName
var _title: String = ""
var _cost: Dictionary = {}
var _left: float = 0.0
## Asked besides the price.
var _ready: Callable = Callable()


func _init(deck: ControlDeck, undo_key: StringName = &"kept") -> void:
	_deck = deck
	_undo_key = undo_key


## With `seconds` INF it stays until it is paid or undone.
func keep(card: StringName, title: String, cost: Dictionary, seconds: float = SECONDS, with: Dictionary = {}, ready: Callable = Callable()) -> void:
	id = card
	args = with
	_title = title
	_cost = cost.duplicate()
	_left = seconds
	_ready = ready
	_deck.undo.push("%s, waiting" % title, INF, forget, _undo_key)


## The price fell while it waited.
func lower(cost: Dictionary) -> void:
	_cost = cost.duplicate()


func forget() -> void:
	id = &""
	_deck.undo.remove(_undo_key)


## Returns the card to tap now, once, or &"". One that waited too long says so.
func advance(seconds: float) -> StringName:
	if id == &"":
		return &""
	_left -= seconds
	var due: StringName = id if ResourceManager.can_afford(0, _cost) and (not _ready.is_valid() or _ready.call()) else &""
	# What cannot be taken back any more is not done either.
	if not _deck.undo.has(_undo_key):
		due = &""
		_left = 0.0
	if due == &"" and _left <= 0.0:
		_deck.say("%s no longer waits" % _title)
	if due != &"" or _left <= 0.0:
		forget()
	return due
