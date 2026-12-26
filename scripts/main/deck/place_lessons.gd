class_name PlaceLessons
extends RefCounted
## What the lessons say about where one builds and what one builds first, and what
## they point at. Shared by a step of the GuidedStart and by the FirstLessons.
## Both answers are {} while there is nothing to teach, else
##   text, target (a card or &""), place (on the map, or Vector2.INF),
##   row: true once it speaks of what lies in the open row of Build.

const B := BuildingData.BuildingType
const HOUSE_CARD := &"build:house"
const BUILD := "A House helps the %s beside it. Tap Build, then House."
const HOUSE := "Tap House. Then you choose its place."
const SQUARE := "Tap the gold square: beside a House the %s %s."
const FIRST := "Your first Range, Stable or Smithy brings a gift. Tap Build."
const GIFTS := "Only the first brings a gift: cheaper Archers or cheaper Riders."
## The search for a free place costs a little: so long its answer counts.
const SEARCH_MSEC := 2000

var _orders: DeckOrders
var _deck: ControlDeck
var _main: Node2D
var _searched_at: int = -SEARCH_MSEC
var _found: Dictionary = {}


func _init(handler: DeckHandler) -> void:
	_orders = handler.orders
	_deck = handler.deck
	_main = handler.main


## Where: a House beside a building that trains.
func pair() -> Dictionary:
	var build: BuildOrders = _orders.handlers[&"build"]
	var offer: Dictionary = build.fresh.offer if build.fresh._type == B.HOUSE else {}
	if not offer.is_empty() and build.fresh.is_open():
		var helped: int = offer["helped"]
		return {"text": SQUARE % [DeckWords.building(helped), NeighbourData.gain(helped)],
			"target": &"", "place": build.sites.center_of(B.HOUSE, offer["tile"]), "row": true}
	if is_pair_known() or _main._house_under_construction(0) or build._are_homes_full() or HOUSE_CARD in _deck.snapshot.get("kept", []) \
			or not ResourceManager.can_afford(0, BuildingData.get_building_cost(B.HOUSE, 0)) or _place().is_empty():
		return {}
	var row: bool = _deck.bar_name == &"build"
	var partner: String = DeckWords.building(_place()["helped"])
	return {"text": HOUSE if row else BUILD % partner,
		"target": HOUSE_CARD, "place": Vector2.INF, "row": row}


## A House stands, or is being built, beside a building that trains.
func is_pair_known() -> bool:
	return GameManager.get_player_buildings(0).any(func(entry: Node2D) -> bool:
		return NeighbourData.HELPER.get(entry.building_type, -1) == B.HOUSE and not Neighbours.beside(entry, B.HOUSE).is_empty())


## Order: only the first of three brings its gift. The cards wear it meanwhile.
func first() -> Dictionary:
	if GameManager.get_player_age(0) < 2 or not Firsts.is_open(0):
		return {}
	if _deck.bar_name == &"build":
		return {"text": GIFTS, "target": &"", "place": Vector2.INF, "row": true}
	return {"text": FIRST, "target": &"pad:build", "place": Vector2.INF, "row": false}


func _place() -> Dictionary:
	var now: int = Time.get_ticks_msec()
	if now - _searched_at >= SEARCH_MSEC:
		_searched_at = now
		_found = (_orders.handlers[&"build"] as BuildOrders).sites.beside_partner(B.HOUSE)
	return _found
