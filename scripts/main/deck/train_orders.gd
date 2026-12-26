class_name TrainOrders
extends DeckHandler
## Buys units: `train:*`. One at the building that is free first, from
## anywhere, whatever is picked. Also Meet, the star and what can be undone.

const TYPES: Dictionary[StringName, int] = {&"train:villager": UnitData.UnitType.VILLAGER, &"train:infantry": UnitData.UnitType.INFANTRY,
	&"train:archer": UnitData.UnitType.ARCHER, &"train:cavalry": UnitData.UnitType.CAVALRY, &"train:siege": UnitData.UnitType.SIEGE}
const MEET := &"train:meet"
## Has no card in the bar: a tap in the Town Center's own bar is remembered as this.
const SCOUT := &"train:scout"
const LOOK_MSEC := 1000
## How long an online order may stay unanswered before the next one goes out.
const ANSWER_MSEC := 2000
const GLOW_MSEC := 3000
## So long after Meet went back to the town by itself a tap on it does not undo that.
const TURNED_MSEC := 6000
const RUNS_HOME := "Your army runs to town. New soldiers meet there."
## Whoever opens Train so often in a match is told of the pull on a type button.
const OPENED_BEFORE_HINT := 2
const HINT_SECONDS := 5.0
## What Siege is for is said so often in a match when it is picked.
const SIEGE_TOLD := 3
const STATE := TrainOffers.State

var sightings := EnemySightings.new()
var _advice: SoldierAdvice
## When Meet went back to the town by itself.
var _turned_at: int = -TURNED_MSEC
var _news := NewCards.new(_ages())
var _hire: HireOrders
## How often Train was opened in this match; -1 once the hint was given.
var _opened: int = 0
var _siege_told: int = 0
var _siege_in_hand: bool = false
var _next_look: int = 0
var _glow_until: int = 0
## Online: orders the server has not answered yet, oldest first.
var _waiting: Array[Dictionary] = []
## Online: building id -> length of its queue at the last look.
var _lengths: Dictionary[int, int] = {}


func ready() -> void:
	_hire = HireOrders.new(main, deck, orders)
	_advice = SoldierAdvice.new(main, deck)
	for id: StringName in TYPES:
		deck.card(id).repeat_gate = is_answered
	deck.bar_changed.connect(_on_bar_changed)
	main.rally_mode.army_lost.connect(func(alive: bool) -> void:
		_turned_at = Time.get_ticks_msec()
		deck.say(RUNS_HOME if alive else "Your army fell. New soldiers meet in town."))


func handle(id: StringName, args: Dictionary) -> void:
	if id == MEET:
		_handle_meet(args)
	elif id == SCOUT:
		_buy_scout()
	elif id == TrainBar.FREE:
		_hire.handle(args["kind"])
	elif TYPES.has(id) and args["kind"] in [&"tap", &"repeat"]:
		var offer: Dictionary = TrainOffers.survey(main, _build_orders().asked_types())[TYPES[id]]
		# A finger that held Warrior must not build a Barracks when the old one falls.
		var turned: bool = offer["state"] == STATE.BUILD and args["count"] > 1
		var going: bool = not turned and buy(offer, args["kind"] == &"tap")
		if args["kind"] == &"repeat":
			held(id, offer, going)
		elif going and deck.bar_name == &"train" and not args.get("kept", false):
			_tell_pull(TYPES[id])
			_tell_open()


## A type button was pulled up: the same as a tap on the card of its unit,
## whether that is on the screen or not.
func one_more(type: int) -> void:
	if GameManager.pull_hints_left > 0:
		GameManager.pull_hints_left = 0
		GameManager.save_preferences()
	var offers: Dictionary[int, Dictionary] = TrainOffers.survey(main, _build_orders().asked_types())
	var offer: Dictionary = offers[type]
	# A second tap on that card would take the building back. A pull up never does.
	if offer["state"] == STATE.BUILD and not offer["missing"].is_empty() and orders.is_kept(BuildBar.id_of(offer["kind"])):
		orders.say_missing(DeckWords.building(offer["kind"]), offer["missing"])
		return
	(deck.panel(&"train") as TrainBar).learn_needs(offers)
	# Who is in the hand has his next order coming: a building this one brings neither
	# empties it nor takes the next tap.
	_build_orders().keeps_hand = main.game_map.selection_mgr.selected.any(func(one: Variant) -> bool: return is_instance_valid(one) and one is UnitBase)
	orders.carry_out(id_of(type), {"kind": &"tap", "position": Vector2.INF, "count": 1}, self)
	_build_orders().keeps_hand = false


## What that would bring: "+1 Archer", or "+ Range" when it is missing. Else why
## nobody comes, in the words of the card.
func brings(type: int) -> String:
	var offer: Dictionary = TrainOffers.survey(main, _build_orders().asked_types())[type]
	match offer["state"]:
		STATE.BUILD:
			return "+ " + DeckWords.building(offer["kind"])
		STATE.COMING:
			return DeckWords.building(offer["kind"]) + " coming"
		STATE.ROOM:
			return "No room"
		STATE.FULL:
			return "Full"
	return "+1 " + DeckWords.unit(type)


## He opens Train again and again for soldiers whose button stands there.
func _tell_pull(type: int) -> void:
	var button: DeckCard = deck.card(ArmyOrders.TYPE_OF.find_key(type)) if ArmyOrders.TYPE_OF.values().has(type) else null
	if _opened < OPENED_BEFORE_HINT or GameManager.pull_hints_left <= 0 or button == null or not button.is_visible_in_tree() \
			or int(deck.snapshot["army"]["types"][type]["have"]) == 0 or deck.is_saying() or deck.panel(ControlDeck.LESSON_AREA).visible:
		return
	_opened = -1
	GameManager.pull_hints_left -= 1
	GameManager.save_preferences()
	deck.say("Without Train: a quick pull up on %s." % button.caption, HINT_SECONDS)


## After the first purchase ever: the row need not be opened again for the next.
func _tell_open() -> void:
	if GameManager.open_hints_left <= 0 or deck.card(&"pad:train").is_held() or deck.is_saying() or deck.panel(ControlDeck.LESSON_AREA).visible or deck.snapshot.get("fighting", false):
		return
	GameManager.open_hints_left -= 1
	GameManager.save_preferences()
	deck.say("Stays open: tap again for more.")


## Siege in hand, and nobody else: what to send it at.
func on_selection(selected: Array[Node2D]) -> void:
	var siege: bool = not selected.is_empty() and selected.all(func(unit: Node2D) -> bool: return unit is UnitBase and unit.player_owner == 0 and unit.unit_type == UnitData.UnitType.SIEGE)
	if siege and not _siege_in_hand and _siege_told < SIEGE_TOLD and not main.game_map.selection_mgr.is_selection_cleanup():
		_siege_told += 1
		deck.say("Siege picked. Tap a building. Weak against men.")
	_siege_in_hand = siege


static func id_of(type: int) -> StringName:
	return SCOUT if type == UnitData.UnitType.SCOUT else TYPES.find_key(type)


func _buy_scout() -> void:
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE and UnitData.UnitType.SCOUT in entry.trainable_units:
			buy(TrainOffers.at(entry, UnitData.UnitType.SCOUT), true)
			return


func add_to_snapshot(snapshot: Dictionary) -> void:
	var data: Dictionary = {"meet": _meet_word(), "news": _news.is_waiting()}
	snapshot["train"] = data
	# As on the cards of the bar: those in the queues and those that wait for money.
	data["coming"] = TrainOffers.in_queues(main)
	for id: StringName in snapshot["kept"]:
		if TYPES.has(id):
			data["coming"][TYPES[id]] = data["coming"].get(TYPES[id], 0) + 1
	if deck.bar_name != &"train":
		return
	var offers: Dictionary[int, Dictionary] = TrainOffers.survey(main, _build_orders().asked_types())
	data["offers"] = offers
	data["fresh"] = _shown().filter(_news.is_new)
	data["hire"] = _hire.describe()
	data["answer"] = _answer(offers)
	data["line"] = _line(offers)
	if data["line"] == "" and not snapshot["fighting"]:
		data["line"] = HireOrders.line(data["hire"], ResourceManager.get_resource(0, "gold"), snapshot["fighters"])


func tick() -> void:
	var now: int = Time.get_ticks_msec()
	main.rally_mode.tick()
	_hire.tick()
	_news.tick(_shown() if deck.bar_name == &"train" else [], DeckOrders.REFRESH_SECONDS)
	if now >= _next_look:
		_next_look = now + LOOK_MSEC
		sightings.look(main)
		_advice.tick(_answer(TrainOffers.survey(main)))
	if _glow_until > 0 and now >= _glow_until:
		_glow_until = 0
		deck.highlight(&"")
	if NetworkSession.is_client():
		_hear_answers(now)


## Online the next one of a held card waits for the server's queue.
func is_answered() -> bool:
	return _waiting.is_empty()


## A held card trains on and says what this unit is for, with the name your
## kingdom has for it.
func held(id: StringName, offer: Dictionary, going: bool) -> void:
	if going:
		var own: String = UnitData.get_kingdom_name(offer["type"], 0)
		deck.say(("" if own == DeckWords.unit(offer["type"]) else own + ". ") + UnitData.get_matchup_line(offer["type"]))
	else:
		deck.card(id).consume_press()


## Trains one, or starts the building that is missing, or says why not.
## True when another one may follow at once. With `keeps` a purchase that lacks
## nothing but money is remembered.
func buy(offer: Dictionary, keeps: bool = false) -> bool:
	var type: int = offer["type"]
	match offer["state"]:
		STATE.READY:
			return _train(offer["producer"], type)
		STATE.BUILD:
			_build_orders().build_near_home(offer["kind"], keeps)
		STATE.PRICE:
			if keeps:
				orders.keep_tap(id_of(type), DeckWords.unit(type), offer["cost"])
			else:
				orders.say_missing(DeckWords.unit(type), offer["missing"])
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
			offer_undo(building, DeckWords.unit(type))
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


## The cards of soldiers and villagers.
func _shown() -> Array:
	return TYPES.keys() + [TrainBar.FREE]


## Card -> the age its building needs. Villagers were always there.
static func _ages() -> Dictionary:
	var ages: Dictionary = {TrainBar.FREE: Hire.AGE}
	for id: StringName in TYPES:
		if TYPES[id] != UnitData.UnitType.VILLAGER:
			ages[id] = TrainOffers.age_needed(TYPES[id])
	return ages


func _build_orders() -> BuildOrders:
	return orders.handlers[&"build"]


func _refusal(offer: Dictionary) -> String:
	match offer["state"]:
		STATE.AGE:
			return DeckWords.comes(DeckWords.units(offer["type"]), TrainOffers.age_needed(offer["type"]))
		STATE.NO_TOWN:
			return "Build a Town Center first"
		STATE.COMING:
			var title: String = DeckWords.building(offer["kind"])
			if offer["site"] != null and FoundationRescue.needs_builder(offer["site"]):
				return "%s has no builder. Tap it to send one." % title
			return "%s is on its way" % title
		STATE.FULL:
			return "The queue is full"
		STATE.ROOM:
			if GameManager.players[0]["population_cap"] >= GameManager.get_player_population_limit(0):
				return "You have as many people as one kingdom can hold"
			return "Your House is on its way" if main._house_under_construction(0) else "Build a House first"
	return ""


# --- What the bar says ---

func _answer(offers: Dictionary[int, Dictionary]) -> Dictionary:
	var possible: Array[int] = _possible(offers)
	var answer: Dictionary = EnemySightings.best_answer(sightings.counts(), possible)
	if answer.is_empty():
		# Nobody in sight for a while, but the losses still say who did it.
		var receipts: RefCounted = main._battle_receipts
		var lesson: Dictionary = receipts.get_counter_lesson(receipts.get_field_summary(0), GameManager.get_player_civilization(0), GameManager.get_player_civilization(1))
		if not lesson.is_empty() and lesson["unit_type"] in possible:
			answer = {"type": lesson["unit_type"], "against": lesson["attacker_type"], "count": 0}
	return answer


func _line(offers: Dictionary[int, Dictionary]) -> String:
	if not offers.values().any(TrainOffers.can_buy):
		var next: Dictionary = TrainOffers.nearest(offers)
		if next.is_empty():
			return ""
		if offers[UnitData.UnitType.VILLAGER]["state"] == STATE.ROOM:
			return "No room. Your House is on its way." if main._house_under_construction(0) else "No room. Tap Homes for a House."
		var title: String = DeckWords.building(next["kind"]) if next["state"] == STATE.BUILD else DeckWords.unit(next["type"])
		return "Next: %s in %s" % [title, DeckWords.amounts(next["missing"])]
	if offers[UnitData.UnitType.INFANTRY]["state"] == STATE.BUILD and offers[UnitData.UnitType.INFANTRY]["missing"].is_empty():
		return "Tap Barracks to build one near home"
	# Until he has one: a second price for soldiers would be the wrong idea.
	if offers[UnitData.UnitType.SIEGE]["state"] in [STATE.READY, STATE.PRICE] and int(deck.snapshot["army"]["types"][UnitData.UnitType.SIEGE]["have"]) == 0:
		return "Siege breaks buildings. Weak against men."
	return ""


## What beats most of the enemy soldiers seen in the last minute, or {}.
func answer_in_sight() -> Dictionary:
	return EnemySightings.best_answer(sightings.counts(), _possible(TrainOffers.survey(main)))


func _possible(offers: Dictionary[int, Dictionary]) -> Array[int]:
	var possible: Array[int] = []
	for type: int in offers:
		if offers[type]["state"] != STATE.AGE:
			possible.append(type)
	return possible


func _on_bar_changed(bar: StringName) -> void:
	if bar == &"train":
		if _opened >= 0:
			_opened += 1
		orders.refresh()
	_show_spot()


# --- Meet ---

func _meet_word() -> String:
	return "" if main.rally_mode.producers().is_empty() else RallyMode.SAVED_NAMES[main.rally_mode.mode]


func _handle_meet(args: Dictionary) -> void:
	var meet: RallyMode = main.rally_mode
	if _meet_word() == "":
		if args["kind"] != &"drag_move":
			deck.say("Meet comes with your first Barracks")
		return
	match args["kind"]:
		&"tap":
			var turned: bool = Time.get_ticks_msec() - _turned_at < TURNED_MSEC
			_turned_at = -TURNED_MSEC
			if meet.mode != RallyMode.Mode.TOWN or turned:
				meet.set_mode(RallyMode.Mode.TOWN)
				deck.note("New soldiers meet in town")
			else:
				meet.set_mode(RallyMode.Mode.ARMY)
				if meet.army_group().is_empty():
					deck.say("No army yet. New soldiers wait in town.")
				else:
					deck.note("New soldiers run to your largest group")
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
				deck.note("New soldiers meet at the flag")
			_show_spot()
		&"drag_cancel":
			deck.note("Meeting place unchanged")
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
					offer_undo(building, DeckWords.unit(_waiting[index]["type"]))
					_waiting.remove_at(index)
					break
		_lengths[id] = length
	_waiting = _waiting.filter(func(order: Dictionary) -> bool: return now < order["until"])


func _length(building: BuildingBase) -> int:
	return (building.get_production_queue() as ProductionQueue).get_queue_size()
