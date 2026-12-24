class_name KeptTap
extends RefCounted
## A tap that came a little too early. When only money is missing it is
## remembered and carried out the moment the price is there, once, as if it was
## tapped then. The newest one counts. Nothing of it goes into a save.

const SECONDS := 20.0
const UNDO_KEY := &"kept"

## The card it was, or &"".
var id: StringName = &""

var _deck: ControlDeck
var _cost: Dictionary = {}
var _left: float = 0.0


func _init(deck: ControlDeck) -> void:
	_deck = deck


func keep(card: StringName, title: String, cost: Dictionary) -> void:
	id = card
	_cost = cost.duplicate()
	_left = SECONDS
	_deck.undo.push("%s, waiting" % title, SECONDS, forget, UNDO_KEY)


## The price fell while it waited.
func lower(cost: Dictionary) -> void:
	_cost = cost.duplicate()


func forget() -> void:
	id = &""
	_deck.undo.remove(UNDO_KEY)


## Returns the card to tap now, once, or &"".
func advance(seconds: float) -> StringName:
	if not _deck.undo.has(UNDO_KEY):
		id = &""  # What cannot be taken back any more is not done either.
	if id == &"":
		return &""
	_left -= seconds
	var due: StringName = id if ResourceManager.can_afford(0, _cost) else &""
	if due != &"" or _left <= 0.0:
		forget()
	return due
