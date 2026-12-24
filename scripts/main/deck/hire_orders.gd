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
	if kind == &"hold":
		_deck.say(_explain(), UpgradeOrders.READ_SECONDS)
	elif kind == &"tap":
		_buy()


func tick() -> void:
	if _orders.is_kept(TrainBar.FREE) and _main.hire.price(0) < _kept_price:
		_kept_price = _main.hire.price(0)
		_orders.lower_kept({"gold": _kept_price})
	_offer_undo()


## {} before the second age, else the state of Hire with "missing" gold,
## "refusal" (the reason when it is not the gold), "note" (the same for the
## card) and "falls" (how much of the wait for a lower price is left, or -1).
func describe() -> Dictionary:
	if GameManager.get_player_age(0) < Hire.AGE:
		return {}
	var hire: Hire = _main.hire
	var state: Dictionary = hire.state()
	var missing: Dictionary = ResourceManager.get_missing_resources(0, {"gold": state["price"]})
	var refusal: String = hire.other_reason(0)
	state.merge({"missing": missing, "refusal": refusal, "note": "",
		"falls": state["falls_in"] / Hire.FALL_SECONDS if state["price"] > Hire.BASE_PRICE else -1.0})
	if refusal != "":
		state["note"] = "No Barracks" if hire.has_room(0) else "No room"
	return state


## What the Train bar says about it when it has nothing better to say.
static func line(state: Dictionary, gold: int, fighters: int) -> String:
	if state.is_empty() or state["refusal"] != "":
		return ""
	if state["falls"] >= 0.0:
		return "Hire: %d gold again in %d s" % [int(state["price"]) - Hire.PRICE_STEP, ceili(state["falls_in"])]
	if gold >= IDLE_GOLD and fighters < SMALL_ARMY:
		return "You have %d gold. Hire turns it into a soldier." % gold
	return ""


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
	var soldier: String = UnitData.get_kingdom_name(Hire.kind_of(0), 0)
	return "%s %s for gold, here in %d s. Each one costs %d more for a while." % ["An" if soldier[0] in "AEIOU" else "A", soldier, roundi(Hire.ARRIVAL_SECONDS), Hire.PRICE_STEP]
