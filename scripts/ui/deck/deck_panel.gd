class_name DeckPanel
extends Control
## A group of cards with fixed places. It draws what the snapshot says and
## reports what was asked. It never touches the match.
## Only its visible cards and 6 units around them take touches, and what lies
## between them and the edge of the screen: the place of a card that is not there
## belongs to the map.

signal order(id: StringName, args: Dictionary)

const TOUCH_MARGIN := 6.0
## Below what stands at the top edge of the screen the ground begins at once.
const MARGIN_BELOW_TOP := 2.0

var cards: Dictionary[StringName, DeckCard] = {}
## The host, set before `build()`. For `deck.say()` and `deck.bar_name` only.
var deck: ControlDeck
var margin_below: float = TOUCH_MARGIN


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(_event: InputEvent) -> void:
	accept_event()


func _has_point(point: Vector2) -> bool:
	for card: DeckCard in cards.values():
		if card.visible and card.mouse_filter != MOUSE_FILTER_IGNORE and _touched(card).has_point(point):
			return true
	return false


## Override: create the cards once.
func build() -> void:
	pass


## Override: place the panel and its cards. `geo` is DeckGeometry.solve().
func layout(_geo: Dictionary) -> void:
	pass


## Override: about 5 times a second and right after every order.
func refresh(_snapshot: Dictionary) -> void:
	pass


## Override: the id under which a tap on this card is remembered (snapshot["kept"]).
func order_of(id: StringName) -> StringName:
	return id


## Override: the sentence shown while nothing else is being said.
func line_text() -> String:
	return ""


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


## The panel's own rectangle, in viewport units. Place it before its cards.
func place(area: Rect2) -> void:
	if is_visible_in_tree() and not area.position.is_equal_approx(global_position):
		for card: DeckCard in cards.values():
			if card.visible:
				card._leave_place()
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


## What takes touches now, in viewport units. Empty while hidden. A panel that
## draws itself overrides this together with `_has_point`.
func get_bounds() -> Array[Rect2]:
	var bounds: Array[Rect2] = []
	if is_visible_in_tree():
		for card: DeckCard in cards.values():
			if card.visible and card.mouse_filter != MOUSE_FILTER_IGNORE:
				bounds.append(Rect2(global_position + _touched(card).position, _touched(card).size))
	return bounds


## In the panel's own units.
func _touched(card: DeckCard) -> Rect2:
	return Rect2(card.position, card.size).grow_individual(maxf(TOUCH_MARGIN, card.beyond.x), maxf(TOUCH_MARGIN, card.beyond.y),
		maxf(TOUCH_MARGIN, card.beyond.z), maxf(margin_below, card.beyond.w))
