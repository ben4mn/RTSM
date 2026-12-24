class_name DeckPanel
extends Control
## A group of cards with fixed places. It draws what the snapshot says and
## reports what was asked. It never touches the match.
## Only its visible cards and 6 units around them take touches, and what lies
## between them and the edge of the screen: the place of a card that is not there
## belongs to the map.

signal order(id: StringName, args: Dictionary)

const TOUCH_MARGIN := 6.0
## What is shown within this time belongs together.
const TOGETHER_MSEC := 100

var cards: Dictionary[StringName, DeckCard] = {}
## The host, set before `build()`. For `deck.say()` and `deck.bar_name` only.
var deck: ControlDeck
## Finger -> the card whose edge it landed on, and the step from there onto it.
var _beside: Dictionary[int, DeckCard] = {}
var _onto: Dictionary[int, Vector2] = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


## A finger that lands on the narrow edge round a card presses that card as if
## it had landed on its rim.
func _gui_input(event: InputEvent) -> void:
	accept_event()
	var finger: int = event.index if event is InputEventScreenTouch or event is InputEventScreenDrag else -1
	if event is InputEventScreenTouch and event.pressed:
		_beside[finger] = _card_beside(event.position)
		if _beside[finger] != null:
			var place_of := Rect2(_beside[finger].position, _beside[finger].size)
			_onto[finger] = (event.position as Vector2).clamp(place_of.position, place_of.end) - event.position
	var card: DeckCard = _beside.get(finger)
	if card != null:
		card._gui_input(event.xformed_by(Transform2D(0.0, _onto[finger] - card.position)))
	if event is InputEventScreenTouch and not event.pressed:
		_beside.erase(finger)


func _card_beside(point: Vector2) -> DeckCard:
	var nearest: DeckCard = null
	var least: float = INF
	for card: DeckCard in cards.values():
		var away: float = point.distance_to(point.clamp(card.position, card.position + card.size))
		if _is_touched(card, point) and away < least:
			least = away
			nearest = card
	return nearest


func _has_point(point: Vector2) -> bool:
	return cards.values().any(_is_touched.bind(point))


func _is_touched(card: DeckCard, point: Vector2) -> bool:
	return card.visible and card.mouse_filter != MOUSE_FILTER_IGNORE and card.is_here() and _touched(card).has_point(point) and not card.passes(global_position + point)


## The same for a point of the screen.
func takes(point: Vector2) -> bool:
	return get_bounds().any(func(rect: Rect2) -> bool: return rect.has_point(point))


## A card that appears now does so without the player: its place was the map's.
func comes_unasked() -> bool:
	return deck != null and not deck.was_just_shown()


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
			if card.visible and card.mouse_filter != MOUSE_FILTER_IGNORE and card.is_here():
				bounds.append(Rect2(global_position + _touched(card).position, _touched(card).size))
	return bounds


## In the panel's own units.
func _touched(card: DeckCard) -> Rect2:
	return Rect2(card.position, card.size).grow_individual(maxf(TOUCH_MARGIN, card.beyond.x), maxf(TOUCH_MARGIN, card.beyond.y),
		maxf(TOUCH_MARGIN, card.beyond.z), maxf(TOUCH_MARGIN, card.beyond.w))
