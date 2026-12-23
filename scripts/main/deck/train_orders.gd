class_name TrainOrders
extends DeckHandler
## Buys units: `train:*`. One at the building that is free first, from
## anywhere, whatever is picked. Also Meet, the star and what can be undone.

const TYPES: Dictionary[StringName, int] = {&"train:villager": UnitData.UnitType.VILLAGER, &"train:infantry": UnitData.UnitType.INFANTRY,
	&"train:archer": UnitData.UnitType.ARCHER, &"train:cavalry": UnitData.UnitType.CAVALRY, &"train:siege": UnitData.UnitType.SIEGE}
const MEET := &"train:meet"
const ORDINALS: Dictionary[int, String] = {2: "second", 3: "third"}
const LOOK_MSEC := 1000
## How long an online order may stay unanswered before the next one goes out.
const ANSWER_MSEC := 2000
const GLOW_MSEC := 3000
const RUNS_HOME := "Your army runs home. New soldiers meet in town."
const STATE := TrainOffers.State

var sightings := EnemySightings.new()
var _next_look: int = 0
var _glow_until: int = 0
## Online: orders the server has not answered yet, oldest first.
var _waiting: Array[Dictionary] = []
## Online: building id -> length of its queue at the last look.
var _lengths: Dictionary[int, int] = {}
## Online: building type -> until when its order counts as on its way.
var _asked: Dictionary[int, int] = {}


func ready() -> void:
	for id: StringName in TYPES:
		deck.card(id).repeat_gate = is_answered
	deck.bar_changed.connect(_on_bar_changed)
	main.rally_mode.army_lost.connect(func(alive: bool) -> void: deck.say(RUNS_HOME if alive else "Your army fell. New soldiers meet in town."))


func handle(id: StringName, args: Dictionary) -> void:
	if id == MEET:
		_handle_meet(args)
	elif TYPES.has(id) and args["kind"] in [&"tap", &"repeat"]:
		var offer: Dictionary = TrainOffers.survey(main, _asked.keys())[TYPES[id]]
		# A finger that held Warrior must not build a Barracks when the old one falls.
		var turned: bool = offer["state"] == STATE.BUILD and args["count"] > 1
		if (turned or not buy(offer)) and args["kind"] == &"repeat":
			deck.card(id).consume_press()


func add_to_snapshot(snapshot: Dictionary) -> void:
	var data: Dictionary = {"meet": _meet_word()}
	snapshot["train"] = data
	if deck.bar_name != &"train":
		return
	var offers: Dictionary[int, Dictionary] = TrainOffers.survey(main, _asked.keys())
	data["offers"] = offers
	data["answer"] = _answer(offers)
	data["line"] = _line(offers, data["answer"])


func tick() -> void:
	var now: int = Time.get_ticks_msec()
	main.rally_mode.tick()
	if now >= _next_look:
		_next_look = now + LOOK_MSEC
		sightings.look(main)
	if _glow_until > 0 and now >= _glow_until:
		_glow_until = 0
		deck.highlight(&"")
	for kind: int in _asked.keys():
		if now >= _asked[kind]:
			_asked.erase(kind)
	if NetworkSession.is_client():
		_hear_answers(now)


## Online the next one of a held card waits for the server's queue.
func is_answered() -> bool:
	return _waiting.is_empty()


## Trains one, or starts the building that is missing, or says why not.
## True when another one may follow at once.
func buy(offer: Dictionary) -> bool:
	var type: int = offer["type"]
	match offer["state"]:
		STATE.READY:
			return _train(offer["producer"], type)
		STATE.BUILD:
			if offer["missing"].is_empty():
				_build(offer["kind"])
			else:
				deck.say(main._format_missing_resources(offer["missing"]))
		_:
			deck.say(_refusal(offer))
			if offer["state"] == STATE.ROOM and GameManager.players[0]["population_cap"] < GameManager.get_player_population_limit(0):
				deck.highlight(&"town:homes")
				_glow_until = Time.get_ticks_msec() + GLOW_MSEC
	return false


## Offers to take back the unit that stands last in this queue now.
func offer_undo(building: BuildingBase, label: String) -> void:
	var queue := building.get_production_queue() as ProductionQueue
	if queue == null or queue.queue.is_empty() or queue.paid_costs.size() != queue.queue.size():
		return
	var unit: Array = [weakref(building), queue.paid_costs.back(), queue.queue.back()]
	deck.undo.push(label, UndoStack.SECONDS, _take_back.bindv(unit), &"", func() -> bool: return _place_in_queue.callv(unit) >= 0)


func _train(building: BuildingBase, type: int) -> bool:
	main._on_train_unit_requested(building, type)
	match str(main._last_train_request_result):
		"queued":
			offer_undo(building, unit_name(type))
			return true
		"fast_track_completed":
			return true
		"requested":
			_waiting.append({"building": weakref(building), "type": type, "until": Time.get_ticks_msec() + ANSWER_MSEC})
			_lengths[building.get_instance_id()] = _lengths.get(building.get_instance_id(), _length(building))
			return true
	deck.say(str(main._last_train_feedback))
	return false


func _take_back(building_ref: WeakRef, receipt: Dictionary, type: int) -> void:
	var index: int = _place_in_queue(building_ref, receipt, type)
	if index >= 0:
		main._on_cancel_queue_requested(building_ref.get_ref(), index)


## The receipt finds this very unit, also after others were taken back; -1 when
## it is gone. A client gets new receipts with every snapshot: there it is the
## last one of its type.
func _place_in_queue(building_ref: WeakRef, receipt: Dictionary, type: int) -> int:
	var building: BuildingBase = building_ref.get_ref() as BuildingBase
	var queue: ProductionQueue = building.get_production_queue() as ProductionQueue if building != null else null
	if queue != null:
		for index: int in range(queue.queue.size() - 1, -1, -1):
			if queue.queue[index] == type and (NetworkSession.is_client() or is_same(queue.paid_costs[index], receipt)):
				return index
	return -1


func _build(kind: int) -> void:
	var title: String = TrainBar.BUILDING_NAMES[kind]
	var home: BuildingBase = main._fall_back_home()
	var economy: TouchEconomy = TouchEconomy.of(main)
	var town: Node = main.get_node("StrategyController")
	var free: Array[Villager] = town._own_workers().filter(town._can_plan_with_worker)
	if home == null or economy == null:
		deck.say("Build a Town Center first")
		return
	if free.is_empty():
		deck.say("Train a Villager first")
		return
	var site: Variant = economy.find_site(kind, 0, [home])
	if site == null:
		deck.say("No room at home. Place it with Build.")
		return
	var place: Vector2 = main.game_map.tile_to_world(site)
	free.sort_custom(func(a: Villager, b: Villager) -> bool:
		var a_idle: bool = a.current_state == UnitBase.State.IDLE
		if a_idle != (b.current_state == UnitBase.State.IDLE):
			return a_idle
		return a.global_position.distance_squared_to(place) < b.global_position.distance_squared_to(place))
	# Solo, Main picks: a villager in the selection, else the nearest who can get there.
	if not economy.place_at(kind, site, free[0] if NetworkSession.is_client() else null, true):
		deck.say("No room at home. Place it with Build.")
		return
	if NetworkSession.is_client():
		_asked[kind] = Time.get_ticks_msec() + ANSWER_MSEC
	deck.say("%s: a Villager is on his way" % title)


func _refusal(offer: Dictionary) -> String:
	match offer["state"]:
		STATE.AGE:
			return "Reach the %s age first" % ORDINALS.get(offer["age"], "next")
		STATE.NO_TOWN:
			return "Build a Town Center first"
		STATE.COMING:
			var title: String = TrainBar.BUILDING_NAMES[offer["kind"]]
			if offer["site"] != null and FoundationRescue.needs_builder(offer["site"]):
				return "%s has no builder. Tap it to send one." % title
			return "%s is on its way" % title
		STATE.FULL:
			return "The queue is full"
		STATE.ROOM:
			if GameManager.players[0]["population_cap"] >= GameManager.get_player_population_limit(0):
				return "You have as many people as one kingdom can hold"
			return "Your House is on its way" if main._house_under_construction(0) else "Build a House first"
	return main._format_missing_resources(offer["missing"])


# --- What the bar says ---

func _answer(offers: Dictionary[int, Dictionary]) -> Dictionary:
	var possible: Array[int] = []
	for type: int in offers:
		if offers[type]["state"] != STATE.AGE:
			possible.append(type)
	var answer: Dictionary = EnemySightings.best_answer(sightings.counts(), possible)
	if answer.is_empty():
		# Nobody in sight for a while, but the losses still say who did it.
		var receipts: RefCounted = main._battle_receipts
		var lesson: Dictionary = receipts.get_counter_lesson(receipts.get_field_summary(0), GameManager.get_player_civilization(0), GameManager.get_player_civilization(1))
		if not lesson.is_empty() and lesson["unit_type"] in possible:
			answer = {"type": lesson["unit_type"], "against": lesson["attacker_type"], "count": 0}
	return answer


func _line(offers: Dictionary[int, Dictionary], answer: Dictionary) -> String:
	if not offers.values().any(TrainOffers.can_buy):
		var next: Dictionary = TrainOffers.nearest(offers)
		if next.is_empty():
			return ""
		if offers[UnitData.UnitType.VILLAGER]["state"] == STATE.ROOM:
			return "No room. Your House is on its way." if main._house_under_construction(0) else "No room. Tap Homes for a House."
		var title: String = TrainBar.BUILDING_NAMES[next["kind"]] if next["state"] == STATE.BUILD else unit_name(next["type"])
		return "Next: %s in %s" % [title, TrainOffers.amounts(next["missing"])]
	if not answer.is_empty():
		var enemies: String = EnemySightings.plural(answer["against"], 1)
		var ours: String = EnemySightings.plural(answer["type"], 0)
		if answer["count"] == 0:
			return "Their %s hurt you. %s beat them." % [enemies, ours]
		return "They have %d %s. %s beat them." % [answer["count"], enemies if answer["count"] > 1 else unit_name(answer["against"], 1), ours]
	if offers[UnitData.UnitType.INFANTRY]["state"] == STATE.BUILD and offers[UnitData.UnitType.INFANTRY]["missing"].is_empty():
		return "Tap Barracks to build one near home"
	return ""


## The kingdom's own word for the type, without the rank it has reached.
static func unit_name(type: int, player: int = 0) -> String:
	return str(UnitData.get_unit_stats(type, player, 1)["name"])


func _on_bar_changed(bar: StringName) -> void:
	if bar == &"train":
		orders.refresh()
	_show_spot()


# --- Meet ---

func _meet_word() -> String:
	return "" if main.rally_mode.producers().is_empty() else RallyMode.SAVED_NAMES[main.rally_mode.mode]


func _handle_meet(args: Dictionary) -> void:
	var meet: RallyMode = main.rally_mode
	match args["kind"]:
		&"tap":
			if meet.mode != RallyMode.Mode.TOWN:
				meet.set_mode(RallyMode.Mode.TOWN)
				deck.say("New soldiers meet in town")
			elif meet.is_army_running_home():
				deck.say(RUNS_HOME)
			else:
				meet.set_mode(RallyMode.Mode.ARMY)
				deck.say("New soldiers run to your largest group")
			_show_spot()
		&"drag_start", &"drag_move":
			var under: Vector2 = Vector2.INF if args.get("over_deck", false) else world_at(args["position"])
			if under.is_finite():
				meet.show_flag(under)
			else:
				meet.hide_flag()
			deck.say("Let go where new soldiers meet" if under.is_finite() else "Let go here to leave it as it was")
		&"drop":
			var place: Vector2 = world_at(args["position"])
			if place.is_finite():
				meet.set_spot(place)
				deck.say("New soldiers meet at the flag")
			_show_spot()
		&"drag_cancel":
			deck.say("Meeting place unchanged")
			_show_spot()


func _show_spot() -> void:
	if deck.bar_name == &"train" and main.rally_mode.mode == RallyMode.Mode.HERE:
		main.rally_mode.show_flag(main.rally_mode.spot)
	else:
		main.rally_mode.hide_flag()


# --- Online ---

func _hear_answers(now: int) -> void:
	for id: int in _lengths.keys():
		var building: BuildingBase = instance_from_id(id) as BuildingBase if is_instance_id_valid(id) else null
		if building == null:
			_lengths.erase(id)
			continue
		var length: int = _length(building)
		for grown: int in maxi(0, length - _lengths[id]):
			for index: int in _waiting.size():
				if _waiting[index]["building"].get_ref() == building:
					offer_undo(building, unit_name(_waiting[index]["type"]))
					_waiting.remove_at(index)
					break
		_lengths[id] = length
	_waiting = _waiting.filter(func(order: Dictionary) -> bool: return now < order["until"])


func _length(building: BuildingBase) -> int:
	return (building.get_production_queue() as ProductionQueue).get_queue_size()
