class_name DeckOrders
extends Node
## The deck's link to the match: registers a handler for every area and hands
## the deck fresh numbers 5 times a second and right after every order.

const STRATEGY := preload("res://scripts/managers/strategy_controller.gd")
const REFRESH_SECONDS := 0.2
## This long before a refresh the handlers begin to look around.
const PREPARE_SECONDS := 0.08
const KEPT_MOST := 3
## "That delays Age III." at most this often, and only for a delay that counts.
const DELAY_MSEC := 15000
const DELAY_SECONDS := 3.0
const AGE_DELAY_SECONDS := 6.0
## Online the stocks follow with the server's answer: until then nothing else
## that waits is bought with the same money.
const ANSWER_SECONDS := 1.0

var handlers: Dictionary[StringName, DeckHandler] = {}

var _main: Node2D
var _deck: ControlDeck
var _elapsed: float = 0.0
## How many of the steps before the next refresh are done: every handler's tick,
## then every handler's `prepare`.
var _steps_done: int = 0
var _ticking: bool = false
var _ordering: bool = false
## The taps that wait for their price, the oldest first: one for a card, but
## each tap on a unit is one more.
var _kept: Array[KeptTap] = []
## The oldest of them that waits for nothing but its price, and the stocks at the last look.
var _oldest: KeptTap
var _stocks: Dictionary = {}
var _delay_told: int = -DELAY_MSEC
## The waiting age whose delay was told.
var _age_told: KeptTap
var _answer_in: float = 0.0


func setup(main: Node2D, deck: ControlDeck) -> void:
	name = "DeckOrders"
	_main = main
	_deck = deck
	add_handler(&"pad", PadOrders.new())
	add_handler(&"army", ArmyOrders.new())
	add_handler(&"train", TrainOrders.new())
	add_handler(&"build", BuildOrders.new())
	add_handler(&"town", TownOrders.new())
	add_handler(&"upgrades", UpgradeOrders.new())
	add_handler(&"building", BuildingOrders.new())
	add_handler(&"field", FieldOrders.new())
	add_handler(&"jobs", MapJobs.new())
	# Last: it reads what the others put into the snapshot.
	add_handler(&"start", GuidedStart.new())
	_main.game_map.selection_mgr.selection_changed.connect(_on_selection_changed)
	_main.game_map.selection_mgr.order_given.connect(func(_order: TapRules.Order, _target: Node2D) -> void: _deck.forget_pick())
	_main.game_map.selection_mgr.deck_owns_point = _deck.owns_point
	GameManager.game_state_changed.connect(_on_game_state_changed)
	# From this node, not from a handler: the connection ends with the match.
	ResourceManager.resources_insufficient.connect(_on_resources_insufficient)
	GameManager.plan_reached.connect(_on_plan_reached)
	refresh()


## One area, one handler. A second one for the same area takes its place.
func add_handler(area: StringName, handler: DeckHandler) -> void:
	handlers[area] = handler
	handler.setup(_main, _deck, self)
	_deck.register_handler(area, carry_out.bind(handler))


## True while an order from the deck runs. A finger on the map keeps its tap
## through a pick made on the deck: it is an order for the newly picked.
func is_ordering() -> bool:
	return _ordering


func refresh() -> void:
	if not _ticking:
		_elapsed = 0.0
		_steps_done = 0
	for handler: DeckHandler in handlers.values():
		handler.prepare()
	_show()


func _show() -> void:
	var snapshot: Dictionary = build_snapshot()
	_deck.refresh(snapshot)
	_tell_delay(snapshot)


## Back and Escape: an open bar goes first, then the picked. False when there
## was nothing to go back from.
func back() -> bool:
	# The bar of a picked building goes with it.
	if _deck.bar_name != &"building" and _deck.back():
		refresh()
		return true
	return let_go()


## X: nobody is picked any more. False when nobody was.
func let_go() -> bool:
	if _main.game_map.selection_mgr.selected.is_empty():
		return false
	MatchDiary.note("let go: X")
	_main._deselect_from_hud()
	refresh()
	return true


## The numbers every panel draws from:
##   resources {food, wood, gold}    workers {food, wood, gold, idle, build, moving, recovering}
##   population, population_cap      with what is in training; the cap from Homes
##   population_limit                the most this match allows
##   age 1-3    fighters             (without Scouts)
##   selection {kind: "" | "units" | "building" | "resource" | "other", count,
##              fighters, workers, types {UnitType: count}, node: the building or null}
##   fighting   you watch a fight of yours (FightReport): gold and small news
##              wait
##   placing    a building is being placed by hand
##   online     this match is played over the network
##   kept       the cards whose tap waits for its price, once for each tap
##   holds      long presses are switched on in Settings
## Handlers add keys of their own, named after their area.
func build_snapshot() -> Dictionary:
	var workers: Dictionary = {"food": 0, "wood": 0, "gold": 0, "idle": 0, "build": 0, "moving": 0, "recovering": 0}
	var fighters: int = 0
	for entry: Variant in _main._player_units[0]:
		if not is_instance_valid(entry):
			continue
		if entry is Villager:
			if entry.current_state != UnitBase.State.DEAD:
				workers[STRATEGY._worker_source(entry)] += 1
		elif _main._is_live_owned_fighter(entry):
			fighters += 1
	var snapshot: Dictionary = {
		"resources": ResourceManager.get_all_resources(0), "workers": workers, "fighters": fighters, "fighting": _main._fight_report != null and _main._fight_report.watching,
		"population": GameManager.get_committed_population(0), "population_cap": int(GameManager.players.get(0, {}).get("population_cap", 0)),
		"population_limit": GameManager.get_player_population_limit(0), "age": GameManager.get_player_age(0),
		"selection": _describe_selection(),
		"online": NetworkSession.is_network_match(), "holds": GameManager.hold_shortcuts_enabled, "kept": _waiting().map(func(each: KeptTap) -> StringName: return each.id),
	}
	for handler: DeckHandler in handlers.values():
		handler.add_to_snapshot(snapshot)
	return snapshot


## True where the player can see the ground: on the screen, whatever lies on it.
func is_in_view(place: Vector2) -> bool:
	return _main.get_viewport().get_visible_rect().has_point(_main.get_viewport().get_canvas_transform() * place)


## A tap on `card` that came too early, before its price or before the building
## is free: it is remembered, and the line says what is missing, with what those
## before it take. For `seconds`, `with` and `turn_in` see KeptTap.
func keep_tap(card: StringName, title: String, cost: Dictionary, seconds: float = KeptTap.SECONDS, with: Dictionary = {}, turn_in: Callable = Callable()) -> void:
	var missing: Dictionary = ResourceManager.get_missing_resources(0, cost)
	(handlers[&"town"] as TownOrders).show_missing(missing)
	if not has_room(card):
		return
	if not _adds_up(card):
		_forget(card)
	var before: Dictionary = {}
	for each: KeptTap in _waiting():
		each.promise(before)
	_kept.append(KeptTap.new(_deck, card, title, cost, INF if _is_age(card) else seconds, with, turn_in))
	if missing.is_empty():
		return
	var lacks: Dictionary = _kept[-1].lacks(before)
	(handlers[&"town"] as TownOrders).show_missing(lacks)
	_deck.say("%s%s: %s" % [title, _after(lacks, missing), DeckWords.more(lacks)])


## " after Archer": who gets the money first, when that is why more is missing
## than the price says.
func _after(lacks: Dictionary, own: Dictionary) -> String:
	var kinds: Array = lacks.keys().filter(func(kind: String) -> bool: return int(lacks[kind]) > int(own.get(kind, 0)))
	var first: Array[KeptTap] = _kept.slice(0, -1).filter(func(each: KeptTap) -> bool: return each.takes_any(kinds))
	if kinds.is_empty() or first.is_empty():
		return ""
	return " after %s" % ("%d others" % first.size() if first.size() > 1 else "another" if first[0].title == _kept[-1].title else first[0].title)


## Whether one more tap on `card` can wait. Says so when it cannot.
func has_room(card: StringName) -> bool:
	if _waiting().size() < KEPT_MOST or is_kept(card) and not _adds_up(card):
		return true
	_deck.say("%d wait already. Undo takes one back." % KEPT_MOST)
	return false


## Every tap on a unit is one unit, as when the money is there.
static func _adds_up(card: StringName) -> bool:
	return card == TrainOrders.SCOUT or TrainOrders.TYPES.has(card)


## The buildings that wait at a place chosen by hand: [type, tile].
func waiting_places() -> Array:
	return _waiting().filter(func(each: KeptTap) -> bool: return each.args.has("tile")).map(func(each: KeptTap) -> Array: return [BuildBar.type_of(each.id), each.args["tile"]])


## Somebody spent what a tap that waits still lacks: the next age, once for each
## time it waits and long enough to read among quick taps, else the oldest.
func _tell_delay(snapshot: Dictionary) -> void:
	var before: Dictionary = _stocks
	var oldest: KeptTap = _oldest
	_stocks = snapshot["resources"].duplicate()
	var place: int = _waiting().find_custom(func(each: KeptTap) -> bool: return _is_age(each.id) and each != _age_told)
	if place < 0:
		place = _kept.find_custom(func(each: KeptTap) -> bool: return each.has_turn() and not _is_age(each.id))
	_oldest = _kept[place] if place >= 0 else null
	if oldest == null or oldest != _oldest or not _is_age(oldest.id) and Time.get_ticks_msec() - _delay_told < DELAY_MSEC:
		return
	var lacks: Dictionary = oldest.lacks()
	if not lacks.keys().any(func(kind: String) -> bool: return _stocks[kind] < before[kind]):
		return
	var now: float = 0.0
	var then: float = 0.0
	for kind: String in lacks:
		var hands: int = int(snapshot["workers"][kind])
		if hands == 0 and _stocks[kind] >= before[kind]:
			continue  # Nobody gathers it yet, so nobody knows how long that takes.
		var pace: float = maxf(0.01, hands * EconomyHints._pace(kind))
		now = maxf(now, lacks[kind] / pace)
		then = maxf(then, (lacks[kind] + _stocks[kind] - before[kind]) / pace)
	if now - then < DELAY_SECONDS:
		return
	if _is_age(oldest.id):
		_age_told = oldest
		_deck.say("That delays %s." % DeckWords.AGES[GameManager.get_player_age(0) + 1], AGE_DELAY_SECONDS)
	else:
		_delay_told = Time.get_ticks_msec()
		_deck.say("That delays %s." % oldest.title)


func is_kept(card: StringName) -> bool:
	return _waiting().any(func(each: KeptTap) -> bool: return each.id == card)


## What the orders that wait still lack, the oldest order first. Not what a Camp
## itself waits for.
func lacking() -> Array[String]:
	var kinds: Array[String] = []
	for each: KeptTap in _waiting():
		if each.id != &"build:camp":
			for kind: String in each.lacks():
				if kind not in kinds:
					kinds.append(kind)
	return kinds


## Undo may have ended some.
func _waiting() -> Array[KeptTap]:
	_kept = _kept.filter(func(each: KeptTap) -> bool: return each.id != &"")
	return _kept


func _forget(card: StringName) -> void:
	for each: KeptTap in _waiting():
		if each.id == card:
			each.forget()


## A tap on a card that waits takes it back; true when that is all it did. One
## whose price is there is bought by this tap, whatever waits before it. On a
## unit it is one more.
func _takes_back(card: StringName) -> bool:
	var order: StringName = _deck.order_of(card)
	if _adds_up(order):
		return false
	for each: KeptTap in _waiting():
		if each.id == order:
			if each.is_due():
				each.forget()
				return false
			if not each.is_same_tap():
				each.forget()
				_deck.say("%s no longer waits" % each.title)
			return true
		if _is_age(each.id) and _is_age(order):
			each.forget()  # The other plan now.
	return false


static func _is_age(card: StringName) -> bool:
	return String(card).begins_with(UpgradesBar.PLAN)


## The one answer to a price that is too high: how much is missing, and those
## stocks turn red.
func say_missing(title: String, missing: Dictionary) -> void:
	(handlers[&"town"] as TownOrders).show_missing(missing)
	_deck.say("%s needs %s" % [title, DeckWords.more(missing)])


func _process(delta: float) -> void:
	_elapsed += delta / maxf(0.01, Engine.time_scale)
	var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
	# Spread over the last frames before the refresh, so that no frame carries it
	# all and what is shown is hardly older than now.
	var all: Array[DeckHandler] = handlers.values()
	var due: int = clampi(ceili(all.size() * 2 * (1.0 - (REFRESH_SECONDS - _elapsed) / PREPARE_SECONDS)), 0, all.size() * 2)
	while _steps_done < due:
		var handler: DeckHandler = all[_steps_done % all.size()]
		if _steps_done < all.size():
			_ticking = true
			handler.tick()
			_ticking = false
		else:
			handler.prepare()
		_steps_done += 1
	if _elapsed >= REFRESH_SECONDS:
		_tap_kept(_elapsed)
		_elapsed = 0.0
		_steps_done = 0
		_show()
	if PerfProbe.on:
		PerfProbe.add(&"deck.refresh", started)


## The price of a remembered tap may be there now.
func _tap_kept(seconds: float) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	_answer_in -= seconds
	var promised: Dictionary = {}
	for each: KeptTap in _waiting().duplicate():
		if _answer_in > 0.0:
			return
		var place: int = each.undo_place()
		var due: StringName = each.advance(seconds, promised)
		if due == &"":
			continue
		var before: Dictionary = _deck.undo.newest()
		# A finger that is down on it tapped for the same thing, or for one more unit.
		if not _adds_up(due):
			_deck.release(due)
		carry_out(due, {"kind": &"tap", "position": Vector2.INF, "count": 1, "kept": true}.merged(each.args), handlers[StringName(String(due).get_slice(":", 0))])
		if not is_same(_deck.undo.newest(), before):
			_deck.undo.sink_newest(place)
		if NetworkSession.is_client():
			_answer_in = ANSWER_SECONDS


## One order from the deck: nothing happens in a pause, and the numbers follow at once.
func carry_out(id: StringName, args: Dictionary, handler: DeckHandler) -> void:
	# A drag that is called off is heard in every state: its marks must go.
	if GameManager.current_state != GameManager.GameState.PLAYING and args["kind"] not in [&"drag_cancel", &"pull_cancel"]:
		return
	var within: bool = _ordering
	_ordering = true
	if args["kind"] != &"tap" or args.get("kept", false) or not _takes_back(id):
		handler.handle(id, args)
	_ordering = within
	if args["kind"] != &"drag_move":
		refresh()


func _on_resources_insufficient(player: int, missing: Dictionary) -> void:
	if player == 0:
		(handlers[&"town"] as TownOrders).show_missing(missing)


func _on_plan_reached(player: int, plan: String) -> void:
	(handlers[&"field"] as FieldOrders).tell_plan(player, plan)


func _on_game_state_changed(state: int) -> void:
	if state != GameManager.GameState.PLAYING:
		_deck.cancel_presses()


func _on_selection_changed(selected: Array[Node2D]) -> void:
	for handler: DeckHandler in handlers.values():
		handler.on_selection(selected)
	if not _ordering:
		refresh()


func _describe_selection() -> Dictionary:
	var picked: Dictionary = {"kind": "", "count": 0, "fighters": 0, "workers": 0, "types": {}, "node": null}
	for node: Variant in _main.game_map.selection_mgr.selected:
		if not is_instance_valid(node):
			continue
		picked["count"] += 1
		if node is UnitBase:
			picked["kind"] = "units"
			picked["types"][node.unit_type] = int(picked["types"].get(node.unit_type, 0)) + 1
			if node is Villager:
				picked["workers"] += 1
			elif _main._is_live_owned_fighter(node):
				picked["fighters"] += 1
		elif node is BuildingBase:
			picked["kind"] = "building"
			picked["node"] = node
		else:
			picked["kind"] = "resource" if node is ResourceNode else "other"
	return picked
