class_name DeckOrders
extends Node
## The deck's link to the match: registers a handler for every area and hands
## the deck fresh numbers 5 times a second and right after every order.

const STRATEGY := preload("res://scripts/managers/strategy_controller.gd")
const REFRESH_SECONDS := 0.2
## This long before a refresh the handlers begin to look around.
const PREPARE_SECONDS := 0.08

var handlers: Dictionary[StringName, DeckHandler] = {}

var _main: Node2D
var _deck: ControlDeck
var _elapsed: float = 0.0
## How many of the steps before the next refresh are done: every handler's tick,
## then every handler's `prepare`.
var _steps_done: int = 0
var _ticking: bool = false
var _ordering: bool = false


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
	# Last: it reads what the others put into the snapshot.
	add_handler(&"start", GuidedStart.new())
	_main.game_map.selection_mgr.selection_changed.connect(_on_selection_changed)
	_main.game_map.selection_mgr.order_given.connect(func(_order: TapRules.Order, _target: Node2D) -> void: _deck.forget_pick())
	_main.game_map.selection_mgr.queue_order_command.connect(func(_place: Vector2, _target: Node2D) -> void: _deck.forget_pick())
	_main.game_map.selection_mgr.deck_owns_point = _deck.owns_point
	GameManager.game_state_changed.connect(_on_game_state_changed)
	# From this node, not from a handler: the connection ends with the match.
	ResourceManager.resources_insufficient.connect(_on_resources_insufficient)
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
	_deck.refresh(build_snapshot())


## X, Back and Escape. One step, the one X names: Close the bar, Cancel the
## building in hand, Unpick. False when there was nothing to go back from.
func back() -> bool:
	var went: bool = _go_back()
	if went:
		refresh()
	return went


## The numbers every panel draws from:
##   resources {food, wood, gold}    workers {food, wood, gold, idle, build, moving, recovering}
##   population, population_cap      with what is in training; the cap from Homes
##   population_limit                the most this match allows
##   age 1-3    fighters             (without Scouts)
##   selection {kind: "" | "units" | "building" | "resource" | "other", count,
##              fighters, workers, types {UnitType: count}, node: the building or null}
##   fighting   you watch a fight of yours (FightReport): gold, news and the
##              banner of a new age wait
##   look       "town", "army" or "": what the eye button would show
##   placing    a building is being placed by hand
##   online     this match is played over the network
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
		"online": NetworkSession.is_network_match(), "holds": GameManager.hold_shortcuts_enabled,
	}
	for handler: DeckHandler in handlers.values():
		handler.add_to_snapshot(snapshot)
	return snapshot


## True where the player can see the ground: on the screen, whatever lies on it.
func is_in_view(place: Vector2) -> bool:
	return _main.get_viewport().get_visible_rect().has_point(_main.get_viewport().get_canvas_transform() * place)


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
		_elapsed = 0.0
		_steps_done = 0
		_show()
	if PerfProbe.on:
		PerfProbe.add(&"deck.refresh", started)


## One order from the deck: nothing happens in a pause, and the numbers follow at once.
func carry_out(id: StringName, args: Dictionary, handler: DeckHandler) -> void:
	# A drag that is called off is heard in every state: its marks must go.
	if GameManager.current_state != GameManager.GameState.PLAYING and args["kind"] not in [&"drag_cancel", &"pull_cancel"]:
		return
	var within: bool = _ordering
	_ordering = true
	handler.handle(id, args)
	_ordering = within
	if args["kind"] != &"drag_move":
		refresh()


func _on_resources_insufficient(player: int, missing: Dictionary) -> void:
	if player == 0:
		(handlers[&"town"] as TownOrders).show_missing(missing)


func _on_game_state_changed(state: int) -> void:
	if state != GameManager.GameState.PLAYING:
		_deck.cancel_presses()


func _go_back() -> bool:
	if _deck.back():
		return true
	if _main.game_map.selection_mgr.selected.is_empty():
		return false
	_main._deselect_from_hud()
	return true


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
