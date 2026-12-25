class_name HireOrders
extends RefCounted
## The Hire card of the Train bar, `train:hire`: a tap brings one soldier for
## gold alone. What it costs and when he comes is Hire's.

## Gold beyond the price that lies about, and an army that could use a man.
const IDLE_GOLD := 200
const SMALL_ARMY := 10
const ANSWER_MSEC := 2000

var _main: Node2D
var _deck: ControlDeck
var _orders: DeckOrders
## The newest man for whom Undo was offered.
var _known: int = 0
## Hires that have not shown up yet (online: until the server answers).
var _asked: int = 0
var _asked_until: int = 0
## The price of the tap that waits for its gold.
var _kept_price: int = 0


func _init(main: Node2D, deck: ControlDeck, orders: DeckOrders) -> void:
	_main = main
	_deck = deck
	_orders = orders


func handle(kind: StringName) -> void:
	if GameManager.get_player_age(0) < Hire.AGE:
		_deck.say(DeckWords.comes("Hire", Hire.AGE))
	elif kind == &"hold":
		_deck.say(_explain(), UpgradeOrders.READ_SECONDS)
	elif kind == &"tap":
		_buy()


func tick() -> void:
	if _orders.is_kept(TrainBar.FREE) and _main.hire.price(0) < _kept_price:
		_kept_price = _main.hire.price(0)
		_orders.lower_kept(TrainBar.FREE, {"gold": _kept_price})
	_offer_undo()


## {} before the second age, else the state of Hire with "missing" gold,
## "refusal" (the reason when it is not the gold) and "note" (the same for the
## card, "" in a pause). "next" is what one more tap costs, after those that
## wait or are on their way to the server, with its "next_missing".
func describe() -> Dictionary:
	if GameManager.get_player_age(0) < Hire.AGE:
		return {}
	var state: Dictionary = _main.hire.state()
	var refusal: String = _main.hire.other_reason(0)
	state.merge({"missing": ResourceManager.get_missing_resources(0, {"gold": state["price"]}), "refusal": refusal,
		"note": "" if refusal in ["", Hire.NOT_NOW] else ("No Barracks" if refusal == Hire.NO_PLACE else "No room")})
	var next: int = state["price"] + Hire.PRICE_STEP * (_asked + int(_orders.is_kept(TrainBar.FREE)))
	state.merge({"next": next, "next_missing": ResourceManager.get_missing_resources(0, {"gold": next})})
	return state


## What the Train bar says about it when it has nothing better to say.
static func line(state: Dictionary, gold: int, fighters: int) -> String:
	if state.is_empty() or state["refusal"] != "" or state["price"] > Hire.BASE_PRICE or gold < IDLE_GOLD or fighters >= SMALL_ARMY:
		return ""
	return "You have %d gold. Hire turns it into a soldier." % gold


## "" at the lowest price.
static func cheaper(state: Dictionary) -> String:
	return "%d gold again in %d s" % [int(state["price"]) - Hire.PRICE_STEP, ceili(state["falls_in"])] if state["price"] > Hire.BASE_PRICE else ""


func _buy() -> void:
	var state: Dictionary = describe()
	if state.is_empty():
		return
	if state["refusal"] != "":
		_deck.say(state["refusal"])
	elif not state["missing"].is_empty():
		_kept_price = state["price"]
		_orders.keep_tap(TrainBar.FREE, "Hire", {"gold": _kept_price})
	else:
		if _asked == 0:
			_known = _newest()
		var reason: String = _main.hire.order()
		if reason != "":
			_deck.say(reason)
			return
		_asked += 1
		_asked_until = Time.get_ticks_msec() + ANSWER_MSEC
		_offer_undo()
		var next: String = cheaper(_main.hire.state())
		if next != "":  # Online the new price comes a moment later.
			_deck.say("Hire: " + next, UpgradeOrders.READ_SECONDS)


func _offer_undo() -> void:
	if _asked == 0:
		return
	for man: Dictionary in _main.hire.state()["coming"]:
		if man["id"] > _known:
			_known = man["id"]
			_asked = maxi(0, _asked - 1)
			_deck.undo.push("Hire", Hire.ARRIVAL_SECONDS, _take_back.bind(_known), &"", _is_coming.bind(_known))
	if Time.get_ticks_msec() >= _asked_until:
		_asked = 0


func _take_back(id: int) -> bool:
	return _main.hire.take_back(id).is_empty()


func _is_coming(id: int) -> bool:
	return _main.hire.state()["coming"].any(func(man: Dictionary) -> bool: return man["id"] == id)


func _newest() -> int:
	var coming: Array = _main.hire.state()["coming"]
	return coming.back()["id"] if not coming.is_empty() else 0


func _explain() -> String:
	var who: String = DeckWords.one(UnitData.get_kingdom_name(Hire.kind_of(0), 0))
	var next: String = cheaper(_main.hire.state())
	return "%s for gold, here in %d s. %s." % [who.left(1).to_upper() + who.substr(1), roundi(Hire.ARRIVAL_SECONDS),
		next if next != "" else "Each one costs %d more for a while" % Hire.PRICE_STEP]
