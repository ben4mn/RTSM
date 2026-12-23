class_name DeckPanel
extends Control
## A group of cards with fixed places. It draws what the snapshot says and
## reports what was asked. It never touches the match.
## Touches in the gaps between its cards stop here.

signal order(id: StringName, args: Dictionary)

var cards: Dictionary[StringName, DeckCard] = {}
## The host, set before `build()`. For `deck.say()` and `deck.bar_name` only.
var deck: ControlDeck


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(_event: InputEvent) -> void:
	accept_event()


## Override: create the cards once.
func build() -> void:
	pass


## Override: place the panel and its cards. `geo` is DeckGeometry.solve().
func layout(_geo: Dictionary) -> void:
	pass


## Override: about 5 times a second and right after every order.
func refresh(_snapshot: Dictionary) -> void:
	pass


## Override: the sentence shown while nothing else is being said.
func line_text() -> String:
	return ""


## Override: undo one step inside the panel (a lit card, an armed drag).
## Return true when there was one; X then goes no further.
func back() -> bool:
	return false


## Creates a card. `state` takes any DeckCard field, for example
## {"caption": "Idle", "layout": DeckCard.Layout.PAD, "hold": DeckCard.Hold.ONCE}.
func add_card(id: StringName, state: Dictionary = {}) -> DeckCard:
	assert(not cards.has(id), "Two cards named %s" % id)
	var card := DeckCard.new(id)
	card.apply(state)
	card.acted.connect(order.emit)
	cards[id] = card
	add_child(card)
	return card


## The panel's own rectangle, in viewport units: everything here is swallowed.
func place(area: Rect2) -> void:
	global_position = area.position
	size = area.size


func ignore_presses(msec: int) -> void:
	for card: DeckCard in cards.values():
		card.ignore_presses(msec)


func cancel_presses() -> void:
	for card: DeckCard in cards.values():
		card.cancel_press()


## Points at one card, or at none with &"". Returns true when it is here.
func highlight(id: StringName) -> bool:
	for key: StringName in cards:
		cards[key].pointed = key == id
	return cards.has(id)


## What the panel covers now, in viewport units. Empty while hidden.
func get_bounds() -> Array[Rect2]:
	var bounds: Array[Rect2] = []
	if is_visible_in_tree() and size.x > 0.0 and size.y > 0.0:
		bounds.append(get_global_rect())
	return bounds
