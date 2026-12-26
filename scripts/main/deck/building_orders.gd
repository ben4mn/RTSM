class_name BuildingOrders
extends DeckHandler
## The picked building's own bar: `building:*`. A tap here uses this very
## building. The bar opens and closes with the pick.

const MAKES: Array[StringName] = [&"building:make_0", &"building:make_1"]
const UPGRADES: Array[StringName] = [&"building:up_0", &"building:up_1", &"building:up_2", &"building:up_3"]
const SPECIAL := &"building:special"
const CANCEL := &"building:cancel"
const DEMOLISH := &"building:demolish"
const REPAIR := &"building:repair"
## A double tap on "Cancel last" must not run on into the upgrade.
const TURN_GUARD_MSEC := 600
## Who is this near to a site works on it.
const THERE_TILES := 4.0

var _picked: BuildingBase
var _news := NewCards.new(_ages())
## Length of the queue when the last cancel went to the server; -1 when answered.
var _cancel_revision: int = -1
var _cancel_until: int = 0


func ready() -> void:
	for id: StringName in MAKES:
		deck.card(id).repeat_gate = func() -> bool: return _train().is_answered()
	deck.card(CANCEL).repeat_gate = _cancel_answered
	deck.bar_changed.connect(_on_bar_changed)


func handle(id: StringName, args: Dictionary) -> void:
	if not is_instance_valid(_picked):
		return
	var kind: StringName = args["kind"]
	if id in MAKES and kind in [&"tap", &"repeat"]:
		var makes: Array[int] = _makes(_picked)
		var place: int = MAKES.find(id)
		if place >= makes.size():
			return
		var offer: Dictionary = TrainOffers.at(_picked, makes[place])
		var going: bool = _train().buy(offer, kind == &"tap")
		if kind == &"repeat":
			_train().held(id, offer, going)
	elif id in UPGRADES and kind == &"tap":
		_act(_shown("upgrades", UPGRADES.find(id)))
	elif id in UPGRADES and kind == &"hold":
		deck.say(TechData.get_effect_line(_shown("upgrades", UPGRADES.find(id)).get("research", ""), 0), UpgradeOrders.READ_SECONDS)
	elif id == SPECIAL and kind == &"tap":
		_act(_shown("specials", 0))
	elif id == CANCEL:
		_cancel(kind, args["count"])
	elif id == REPAIR and kind == &"tap":
		_jobs().repair(_picked)
	elif id == DEMOLISH and kind == &"confirm":
		_demolish()
	elif id == DEMOLISH and kind == &"tap":
		deck.say(("Hold to tear it down. Half the price comes back." if GameManager.hold_shortcuts_enabled
			else "Tap again to tear it down. Half the price comes back."))


func on_selection(selected: Array[Node2D]) -> void:
	var building: BuildingBase = null
	if selected.size() == 1 and is_instance_valid(selected[0]) and selected[0] is BuildingBase:
		if selected[0].player_owner == 0:
			building = selected[0]
		else:
			deck.say("Enemy %s" % selected[0].building_name)
	if building == null:
		var fallen: bool = is_instance_valid(_picked) and _picked.state == BuildingBase.State.DESTROYED
		var title: String = _picked.building_name if fallen else ""
		_picked = null
		if deck.bar_name == &"building":
			deck.close_bar()
			if fallen:
				deck.say("Your %s fell" % title)
	elif building != _picked:
		_picked = building
		_cancel_revision = -1
		if deck.bar_name == &"building":
			deck.panel(&"building").ignore_presses(ControlDeck.OPEN_GUARD_MSEC)
		else:
			deck.open_bar(&"building")


## A site that Undo took off the map leaves the selection without a word.
func tick() -> void:
	_news.tick(_researches(), DeckOrders.REFRESH_SECONDS)
	if deck.bar_name == &"building" and (not is_instance_valid(_picked) or _picked.is_queued_for_deletion()):
		main.game_map.selection_mgr.deselect_all()
		deck.close_bar()


func add_to_snapshot(snapshot: Dictionary) -> void:
	if not is_instance_valid(_picked) or deck.bar_name != &"building":
		return
	var data: Dictionary = {"name": _picked.building_name, "hp": _picked.hp, "max_hp": _picked.max_hp, "makes": [], "upgrades": [], "specials": [],
		"cancel": {}, "demolish": false, "repair": _jobs().repair_offer(_picked), "line": ""}
	snapshot["building"] = data
	if _picked.state == BuildingBase.State.CONSTRUCTING:
		data["line"] = "%d%% built%s" % [int(_picked.build_progress * 100.0), ". A villager is on the way." if _is_builder_coming() else ""]
		data["cancel"] = {"what": "site"}
	for type: int in _makes(_picked):
		data["makes"].append(TrainOffers.at(_picked, type))
	for action: Dictionary in _picked.get_context_actions(0):
		_sort_action(action, data)
	var queue := _picked.get_production_queue() as ProductionQueue
	if queue != null and not queue.queue.is_empty():
		data["cancel"] = {"what": "unit", "type": queue.queue.back(), "count": queue.queue.size()}
	elif _picked.is_researching() and not TechData.is_age_research(_picked.research_id):
		data["cancel"] = {"what": "upgrade"}
	data["demolish"] = _picked.state == BuildingBase.State.ACTIVE and _picked.building_type != BuildingData.BuildingType.TOWN_CENTER
	if Garrison.is_town_ringing([_picked]):
		data["line"] = "Villagers hide. Tap Bell to send them back to work."
	elif _picked.is_researching() and not TechData.is_age_research(_picked.research_id):
		data["line"] = "%s under way" % UpgradeText.title(_picked.research_id)
	elif UnitData.UnitType.VILLAGER in _picked.trainable_units and _picked.state == BuildingBase.State.ACTIVE:
		data["line"] = "Tap food, a tree or gold for new Villagers"
	elif _picked.state == BuildingBase.State.ACTIVE and NeighbourData.HELPER.has(_picked.building_type):
		var helper: String = DeckWords.building(NeighbourData.HELPER[_picked.building_type])
		data["line"] = "%s beside it: %s" % [helper if Neighbours.helper_of(_picked) != null else "With a " + helper, NeighbourData.gain(_picked.building_type)]


## They are to build it and none is there yet. A guest cannot tell.
func _is_builder_coming() -> bool:
	var crew: Array = main._player_units[0].filter(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and unit is Villager and unit.has_active_build_order() and unit.build_target == _picked)
	return not NetworkSession.is_client() and not crew.is_empty() \
		and crew.all(func(worker: Villager) -> bool: return FieldOrders.tiles_between(worker.global_position, Garrison.footprint_center(_picked)) > THERE_TILES)


## Upgrades by their price and what they wait for; everything else is a special order.
func _sort_action(action: Dictionary, data: Dictionary) -> void:
	var id: String = action["id"]
	var shown: Dictionary = {"id": id, "cost": action.get("cost", {}), "progress": action.get("progress", -1.0), "icon": action.get("icon", ""),
		"missing": {}, "block": "", "about": action.get("desc", ""), "title": action.get("label", "")}
	if id.begins_with(BuildingBase.RESEARCH_ACTION_PREFIX):
		var research: String = id.trim_prefix(BuildingBase.RESEARCH_ACTION_PREFIX)
		if TechData.is_age_research(research) or action.get("done", false):
			return
		shown["research"] = research
		shown["title"] = UpgradeText.title(research)
		shown["fresh"] = _news.is_new(research)
		match str(action.get("reason", "")):
			"age_required":
				shown["block"] = "age"
				shown["age"] = int(TechData.get_research_definition(research)["age_required"])
			"building_busy":
				shown["block"] = "busy"
				shown["missing"] = ResourceManager.get_missing_resources(0, shown["cost"])
			"unaffordable", "":
				shown["missing"] = ResourceManager.get_missing_resources(0, shown["cost"])
			_:
				shown["block"] = "other"
		data["upgrades"].append(shown)
		return
	if id == WildlifeDirector.ACTION_WALK_HOME:
		return  # A setting, not an order.
	if id == Garrison.ACTION_BELL:
		shown["active"] = _picked.bell_active
	elif id == Garrison.ACTION_RELEASE:
		shown["inside"] = Garrison.count(_picked)
		# The bell keeps its place while it rings: To work comes before Out.
		if not _picked.bell_active:
			data["specials"].push_front(shown)
			return
	shown["missing"] = ResourceManager.get_missing_resources(0, shown["cost"])
	var reason: String = str(action.get("disabled_reason", ""))
	if not reason.is_empty() and shown["missing"].is_empty():
		shown["block"] = reason
	data["specials"].append(shown)


## What the card showed when the finger came down, so an order never turns
## into another one under it.
func _shown(list: String, place: int) -> Dictionary:
	var rows: Array = (deck.snapshot.get("building", {}) as Dictionary).get(list, [])
	return rows[place] if place < rows.size() else {}


func _act(action: Dictionary) -> void:
	if action.is_empty():
		return
	if FoundationRescue.is_action(action["id"]):
		(orders.handlers[&"build"] as BuildOrders).send_builder(_picked)
		return
	var research: String = action.get("research", "")
	if action["block"] == "age":
		deck.say(DeckWords.comes(action["title"], action["age"]))
	elif not research.is_empty() and _picked.research_id == research:
		deck.say("%s is under way" % action["title"])
	elif not research.is_empty() and (action["block"] == "busy" or not (action["missing"] as Dictionary).is_empty()):
		# It waits for its price or its turn, as the same tap in Upgrades does.
		(orders.handlers[&"upgrades"] as UpgradeOrders).research(research)
	elif not (action["missing"] as Dictionary).is_empty():
		orders.say_missing(action["title"], action["missing"])
	elif not str(action["block"]).is_empty():
		deck.say("Not possible now")
	else:
		_carry_out(action, research)


func _carry_out(action: Dictionary, research: String) -> void:
	var building: BuildingBase = _picked
	if action["id"] == Garrison.ACTION_BELL:
		# The same place rings and calls back: a double tap must not do both.
		Garrison.request_bell(main, building, action["active"])
		deck.card(SPECIAL).ignore_presses(Garrison.BELL_REPEAT_MSEC)
		return
	if not research.is_empty():
		var upgrades: UpgradeOrders = orders.handlers[&"upgrades"]
		if upgrades.is_asked(research):
			return
		if main._on_research_requested(building, research):
			deck.say(TechData.get_effect_line(research, 0), UpgradeOrders.READ_SECONDS)
			upgrades.note_bought(action["title"], research)
		elif NetworkSession.is_client():
			deck.say(DeckWords.NOT_SENT)
		return
	main._on_building_action_requested(building, action["id"])


## What was paid for units and upgrades inside comes back in full first.
func _demolish() -> void:
	var queue := _picked.get_production_queue() as ProductionQueue
	if queue != null and not queue.queue.is_empty():
		main._on_cancel_queue_requested(_picked, ProductionQueue.CANCEL_ALL_INDEX)
	if _picked.is_researching():
		main._on_building_action_requested(_picked, BuildingBase.CANCEL_RESEARCH_ACTION)
	main._delete_selected_building()


# --- Cancel ---

func _cancel(kind: StringName, count: int) -> void:
	var what: String = (deck.snapshot.get("building", {}) as Dictionary).get("cancel", {}).get("what", "")
	var queue := _picked.get_production_queue() as ProductionQueue
	if what == "site":
		if kind == &"confirm":
			main._delete_selected_building()
		elif kind == &"tap":
			deck.say("Hold to give it up. Half the price comes back." if GameManager.hold_shortcuts_enabled else "Tap again to give it up. Half the price comes back.")
	elif kind not in [&"tap", &"repeat"]:
		return
	elif what == "unit" and queue != null and not queue.queue.is_empty():
		var type: int = queue.queue.back()
		_cancel_revision = queue.order_revision
		_cancel_until = Time.get_ticks_msec() + TrainOrders.ANSWER_MSEC
		main._on_cancel_queue_requested(_picked, queue.queue.size() - 1)
		deck.say("%s cancelled, all paid back" % DeckWords.unit(type))
		if queue.queue.is_empty():
			deck.card(CANCEL).consume_press()
			deck.card(CANCEL).ignore_presses(TURN_GUARD_MSEC)
	elif what == "upgrade" and count == 1:
		deck.card(CANCEL).consume_press()
		var title: String = UpgradeText.title(_picked.research_id)
		main._on_building_action_requested(_picked, BuildingBase.CANCEL_RESEARCH_ACTION)
		deck.say("%s cancelled, all paid back" % title)


func _cancel_answered() -> bool:
	if not NetworkSession.is_client() or _cancel_revision < 0 or not is_instance_valid(_picked) or Time.get_ticks_msec() >= _cancel_until:
		return true
	var queue := _picked.get_production_queue() as ProductionQueue
	return queue == null or queue.order_revision != _cancel_revision


# --- Inside ---

func _on_bar_changed(bar: StringName) -> void:
	# X, or another bar in its place, lets go of the building.
	if bar == &"building":
		orders.refresh()
	elif is_instance_valid(_picked):
		var selection: SelectionManager = main.game_map.selection_mgr
		if selection.selected.size() == 1 and selection.selected[0] == _picked:
			selection.deselect_all()
		_picked = null


func _makes(building: BuildingBase) -> Array[int]:
	var types: Array[int] = []
	if building.state == BuildingBase.State.ACTIVE and building.get_production_queue() != null:
		types.assign(building.trainable_units)
	return types


## The upgrades on the screen now.
func _researches() -> Array:
	return [] if deck.bar_name != &"building" else ((deck.snapshot.get("building", {}) as Dictionary).get("upgrades", []) as Array).map(func(shown: Dictionary) -> String: return shown["research"])


## Upgrade -> the age it needs.
static func _ages() -> Dictionary:
	var ages: Dictionary = {}
	for definition: Dictionary in TechData.RESEARCH_DEFS:
		ages[definition["id"]] = int(definition["age_required"])
	return ages


func _jobs() -> MapJobs:
	return orders.handlers[&"jobs"]


func _train() -> TrainOrders:
	return orders.handlers[&"train"]
