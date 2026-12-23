class_name UpgradeOrders
extends DeckHandler
## The next age and research, bought from anywhere: `upgrades:*`.

const PLAYER := 0


func ready() -> void:
	# The rows are only counted while the bar is open.
	deck.bar_changed.connect(func(bar: StringName) -> void:
		if bar == &"upgrades" and orders.handlers.has(&"upgrades"):
			orders.refresh())


func handle(id: StringName, args: Dictionary) -> void:
	if args["kind"] != &"tap":
		return
	if id == &"upgrades:age":
		_age_up()
	else:
		_research(String(id).get_slice(":", 1))


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["upgrades"] = {"age": _describe_age(), "rows": _describe_all() if deck.bar_name == &"upgrades" else []}


# --- The next age ---

## {"last": true} in the last age, else {"target", "name", "brings", "cost",
## "missing", "paid_share", "ready", "need", "progress" (-1 while not running), "left"}.
func _describe_age() -> Dictionary:
	var target: int = GameManager.get_player_age(PLAYER) + 1
	var cost: Dictionary = GameManager.get_age_up_cost(PLAYER, target)
	if target > GameManager.MAX_AGE or cost.is_empty():
		return {"last": true}
	var price: int = 0
	var saved: int = 0
	for kind: String in cost:
		price += int(cost[kind])
		saved += mini(int(cost[kind]), ResourceManager.get_resource(PLAYER, kind))
	var reason: String = GameManager.get_age_up_failure_reason(PLAYER)
	var running: Dictionary = GameManager.get_age_up_state(PLAYER) if reason == "in_progress" else {}
	return {"target": target, "name": UpgradeText.age_name(target), "brings": UpgradeText.age_brings(target), "cost": cost,
		"missing": ResourceManager.get_missing_resources(PLAYER, cost), "paid_share": float(saved) / maxf(1.0, price), "ready": reason.is_empty(),
		"need": _age_need(target, reason), "progress": float(running.get("progress", -1.0)),
		"left": ceili(float(running.get("duration", 0.0)) * (1.0 - float(running.get("progress", 0.0))))}


func _age_need(target: int, reason: String) -> String:
	if reason == "no_town_center":
		return "Needs a Town Center"
	if reason == "building_busy":
		return "Town Center is busy"
	if GameManager.is_age_requirement_met(PLAYER, target):
		return ""
	var types: Array = TechData.AGE_UP_REQUIREMENTS[target]["types"]
	var coming: int = _under_construction(types)
	return "%s on its way" % UpgradeText.BUILDINGS[coming] if coming >= 0 else "Needs %s" % UpgradeText.any_of(types)


func _age_up() -> void:
	var age: Dictionary = _describe_age()
	if age.has("last"):
		return
	var title: String = age["name"]
	if age["progress"] >= 0.0:
		deck.say("%s in %d s" % [title, age["left"]])
		return
	if not GameManager.is_age_requirement_met(PLAYER, age["target"]):
		var types: Array = TechData.AGE_UP_REQUIREMENTS[age["target"]]["types"]
		var coming: int = _under_construction(types)
		if coming >= 0:
			deck.say("Your %s is not finished yet" % UpgradeText.BUILDINGS[coming])
		else:
			_show_in_build(types, "Build one of these for %s" % title)
		return
	if not (age["missing"] as Dictionary).is_empty():
		_say_missing(title, age["missing"])
		return
	if not age["ready"]:
		deck.say("%s: %s" % [title, age["need"] if age["need"] != "" else "wait a moment"])
		return
	var research: String = TechData.age_research_id(age["target"])
	if NetworkSession.is_client():
		if not NetworkSession.send_command("age"):
			deck.say("No connection. Try again.")
			return
	elif not GameManager.try_start_age_up(PLAYER):
		return
	deck.say("%s in %d s. It brings %s." % [title, ceili(TechData.get_research_time(research)), age["brings"]])
	deck.undo.push(title, UndoStack.SECONDS, _cancel.bind(research))


# --- Upgrades ---

## What can be bought now, then what waits for a building or an age:
## [{"id", "who", "effect", "cost", "missing", "need", "progress", "left"}]
func _describe_all() -> Array[Dictionary]:
	var age: int = GameManager.get_player_age(PLAYER)
	var have: Dictionary[int, bool] = {}
	var running: Dictionary[String, float] = {}
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE:
			have[entry.building_type] = true
			if not entry.research_id.is_empty():
				running[entry.research_id] = entry.get_research_ratio()
	var open: Array[Dictionary] = []
	var waiting: Array[Dictionary] = []
	for definition: Dictionary in TechData.RESEARCH_DEFS:
		var id: String = definition["id"]
		var before: String = definition.get("requires", "")
		if GameManager.has_research(PLAYER, id) or not TechData.is_available_to(definition, GameManager.get_player_civilization(PLAYER)) \
				or (before != "" and not GameManager.has_research(PLAYER, before)):
			continue
		var need: String = ""
		if age < int(definition["age_required"]):
			need = UpgradeText.age_name(int(definition["age_required"]))
		elif not have.has(int(definition["building_type"])):
			need = UpgradeText.BUILDINGS[int(definition["building_type"])]
		var words: Array[String] = UpgradeText.short_effect(definition, PLAYER)
		(open if need.is_empty() else waiting).append({"id": id, "who": words[0], "effect": words[1], "cost": definition["cost"], "need": need,
			"missing": ResourceManager.get_missing_resources(PLAYER, definition["cost"]), "progress": running.get(id, -1.0),
			"left": ceili(float(definition["time"]) * (1.0 - running.get(id, 0.0)))})
	return open + waiting


func _research(id: String) -> void:
	var definition: Dictionary = GameManager.get_research_definition(PLAYER, id)
	if definition.is_empty():
		return
	var title: String = " ".join(UpgradeText.short_effect(definition, PLAYER))
	var type: int = definition["building_type"]
	if GameManager.get_player_age(PLAYER) < int(definition["age_required"]):
		deck.say("%s: reach %s first" % [title, UpgradeText.age_name(int(definition["age_required"]))])
		return
	var maker: BuildingBase = null
	var soonest: float = INF
	for entry: Variant in main._player_buildings[0]:
		if not is_instance_valid(entry) or entry.building_type != type or entry.state != BuildingBase.State.ACTIVE:
			continue
		var left: float = 0.0 if entry.research_id.is_empty() else entry.research_duration - entry.research_progress
		if entry.research_id == id:
			deck.say("%s in %d s" % [title, ceili(left)])
			return
		if left < soonest:
			soonest = left
			maker = entry
	if maker == null:
		if _under_construction([type]) >= 0:
			deck.say("Your %s is not finished yet" % UpgradeText.BUILDINGS[type])
		else:
			_show_in_build([type], "%s needs a %s" % [title, UpgradeText.BUILDINGS[type]])
		return
	var missing: Dictionary = ResourceManager.get_missing_resources(PLAYER, definition["cost"])
	if not missing.is_empty():
		_say_missing(title, missing)
		return
	if soonest > 0.0:
		deck.say("The %s is busy for %d s" % [UpgradeText.BUILDINGS[type], ceili(soonest)])
		return
	if NetworkSession.is_client():
		main._on_research_requested(maker, id)
	elif not GameManager.try_start_research(PLAYER, maker, id):
		return
	deck.say("In %d s: %s" % [ceili(float(definition["time"])), UpgradeText.full_effect(definition, PLAYER)], 4.0)
	deck.undo.push(title, UndoStack.SECONDS, _cancel.bind(id))


## Full refund. Online the same request that starts a research stops it, so it
## is only sent while the building really works on it.
func _cancel(id: String) -> void:
	var maker: Node2D = GameManager.find_researching_building(PLAYER, id)
	if maker == null:
		return
	if NetworkSession.is_client():
		main._on_research_requested(maker, id)
	else:
		GameManager.cancel_research(PLAYER, maker)


func _say_missing(title: String, missing: Dictionary) -> void:
	(orders.handlers[&"town"] as TownOrders).show_missing(missing)
	deck.say("%s needs %s" % [title, UpgradeText.shortfall(missing)])


## Opens Build with these buildings marked.
func _show_in_build(types: Array, text: String) -> void:
	deck.open_bar(&"build")
	var bar: DeckPanel = deck.panel(&"build")
	if bar.has_method("outline"):
		bar.call("outline", types)
	deck.say(text, 5.0)


## The type of one that is being built, or -1.
func _under_construction(types: Array) -> int:
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.building_type in types and entry.state == BuildingBase.State.CONSTRUCTING:
			return entry.building_type
	return -1
