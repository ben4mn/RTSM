class_name UpgradeOrders
extends DeckHandler
## The next age and research, bought from anywhere: `upgrades:*`.

const PLAYER := 0
## What an upgrade does stays in the line this long.
const READ_SECONDS := 4.0
## Always in this order, so that a thumb finds them blind: the soldiers and what
## they fight with, then the villagers' work, then the rest.
const ORDER: Array[String] = ["man_at_arms", "champion", "crossbowman", "knight", "forging", "iron_casting", "scale_mail", "chain_mail",
	"fletching", "yeomen", "wheelbarrow", "horse_collar", "double_bit_axe", "gold_panning", "stone_keep", "chivalry", "yam"]
## How long an online order may stay unanswered before another tap sends it again.
const ANSWER_MSEC := 3000

## Research asked of the server -> {title, until}. Undo comes once it runs.
var _asked: Dictionary[String, Dictionary] = {}
## Research id -> its place in the fixed order of the bar.
var _rank: Dictionary[String, int] = {}


func ready() -> void:
	for id: String in ORDER:
		_rank[id] = _rank.size()
	# The rows are only counted while the bar is open.
	deck.bar_changed.connect(func(bar: StringName) -> void:
		if bar == &"upgrades" and orders.handlers.has(&"upgrades"):
			orders.refresh())


func handle(id: StringName, args: Dictionary) -> void:
	if args["kind"] == &"hold":
		var research: String = String(id).get_slice(":", 1)
		var plan: String = _plan_of(id)
		if plan != "":
			research = TechData.PLAN_PREFIX + plan
		elif research == "age":
			research = TechData.age_research_id(GameManager.get_player_age(PLAYER) + 1)
		deck.say(TechData.get_effect_line(research, 0), READ_SECONDS)
	if args["kind"] != &"tap":
		return
	if String(id).get_slice(":", 1) == "age":
		_age_up(_plan_of(id))
	elif String(id).begins_with(UpgradesBar.SITE):
		_build(int(String(id).trim_prefix(UpgradesBar.SITE)))
	else:
		_research(String(id).get_slice(":", 1))


## "raiders" of the card `upgrades:age:raiders`, else "".
static func _plan_of(id: StringName) -> String:
	return String(id).trim_prefix(UpgradesBar.PLAN) if String(id).begins_with(UpgradesBar.PLAN) else ""


func tick() -> void:
	for id: String in _asked.keys():
		if GameManager.find_researching_building(PLAYER, id) != null:
			_offer_undo(_asked[id]["title"], id)
			_asked.erase(id)
		elif Time.get_ticks_msec() >= int(_asked[id]["until"]):
			_asked.erase(id)


## True while the server has not answered: a second tap would order it again.
func is_asked(id: String) -> bool:
	return _asked.has(id)


## Undo for research that was just bought; online once the server runs it.
func note_bought(title: String, id: String) -> void:
	if NetworkSession.is_client():
		_asked[id] = {"title": title, "until": Time.get_ticks_msec() + ANSWER_MSEC}
	else:
		_offer_undo(title, id)


func _offer_undo(title: String, id: String) -> void:
	deck.undo.push(title, UndoStack.SECONDS, _cancel.bind(id), &"", func() -> bool: return GameManager.find_researching_building(PLAYER, id) != null)


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["upgrades"] = {"age": _describe_age()}
	_describe_all(snapshot["upgrades"], deck.bar_name == &"upgrades")


# --- The next age ---

## {"last": true} in the last age, else {"target", "name", "brings", "cost",
## "missing", "paid_share", "ready", "need", "progress" (-1 while not running), "left",
## "plans" (Plans.choices, [] without a choice), "plan" (of the one that runs)}.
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
	return {"target": target, "name": DeckWords.AGES[target], "brings": UpgradeText.age_brings(target, PLAYER), "cost": cost,
		"missing": ResourceManager.get_missing_resources(PLAYER, cost), "paid_share": float(saved) / maxf(1.0, price), "ready": reason.is_empty(),
		"plans": Plans.choices(target), "plan": TechData.age_research_plan(running["building"].research_id) if not running.is_empty() else "",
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
	return "%s on its way" % DeckWords.building(coming) if coming >= 0 else "Needs %s" % UpgradeText.any_of(types)


## With the card `upgrades:age:raiders` the plan comes along; without one the
## game takes Settlers.
func _age_up(plan: String = "") -> void:
	var age: Dictionary = _describe_age()
	if age.has("last"):
		return
	if (age["plans"] as Array).is_empty():
		plan = ""
	elif plan.is_empty():
		plan = TechData.DEFAULT_PLAN
	var title: String = age["name"]
	if age["progress"] >= 0.0:
		deck.say("%s in %d s" % [title, age["left"]])
		return
	if not GameManager.is_age_requirement_met(PLAYER, age["target"]):
		var types: Array = TechData.AGE_UP_REQUIREMENTS[age["target"]]["types"]
		var coming: int = _under_construction(types)
		if coming >= 0:
			deck.say("Your %s is not finished yet" % DeckWords.building(coming))
		else:
			show_in_build(types, "Build one of these for %s" % title, true)
		return
	if not (age["missing"] as Dictionary).is_empty():
		if age["need"] == "":
			if plan.is_empty():
				orders.keep_tap(UpgradesBar.AGE, title, age["cost"])
			else:
				orders.keep_tap(StringName(UpgradesBar.PLAN + plan), Plans.describe(plan)["name"], age["cost"])
		else:
			orders.say_missing(title, age["missing"], age["cost"])
		return
	if not age["ready"]:
		deck.say("%s: %s" % [title, age["need"] if age["need"] != "" else "wait a moment"])
		return
	var research: String = TechData.age_research_id(age["target"])
	if is_asked(research):
		deck.say("%s is on its way" % title)
		return
	if NetworkSession.is_client():
		if not NetworkSession.send_command("age", {} if plan.is_empty() else {"plan": plan}):
			deck.say(DeckWords.NOT_SENT)
			return
	elif not GameManager.try_start_age_up(PLAYER, plan):
		return
	deck.say("%s in %d s. %s" % [title, ceili(TechData.get_research_time(research)),
		"It brings %s." % age["brings"] if plan.is_empty() else Plans.describe(plan)["line"]])
	note_bought(title, research)


# --- Upgrades ---

## Upgrades of the ages reached. "rows": what a building of yours makes,
## [{"id", "who", "effect", "cost", "missing", "progress", "left"}].
## "sites": the buildings that are missing for more,
## [{"type", "count", "cost", "missing", "progress" (-1: not on its way)}].
## "done": what is researched. "payable": how many could be bought right now;
## a closed bar needs no more than that.
func _describe_all(upgrades: Dictionary, open: bool) -> void:
	var age: int = GameManager.get_player_age(PLAYER)
	var have: Dictionary[int, bool] = {}
	var running: Dictionary[String, float] = {}
	var idle: Dictionary[int, bool] = {}
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE:
			have[entry.building_type] = true
			if entry.research_id.is_empty():
				idle[entry.building_type] = true
			else:
				running[entry.research_id] = entry.get_research_ratio()
	var rows: Array[Dictionary] = []
	var payable: int = 0
	var waiting: Dictionary[int, int] = {}
	for definition: Dictionary in TechData.RESEARCH_DEFS:
		var id: String = definition["id"]
		var before: String = definition.get("requires", "")
		if age < int(definition["age_required"]) or GameManager.has_research(PLAYER, id) or not TechData.is_available_to(definition, GameManager.get_player_civilization(PLAYER)) \
				or (before != "" and not GameManager.has_research(PLAYER, before)):
			continue
		var type: int = definition["building_type"]
		if not have.has(type):
			waiting[type] = waiting.get(type, 0) + 1
			continue
		if idle.has(type) and not running.has(id) and ResourceManager.can_afford(PLAYER, definition["cost"]):
			payable += 1
		if not open:
			continue
		var words: Array[String] = UpgradeText.short_effect(definition, PLAYER)
		rows.append({"id": id, "who": words[0], "effect": words[1], "cost": definition["cost"],
			"missing": ResourceManager.get_missing_resources(PLAYER, definition["cost"]), "progress": running.get(id, -1.0),
			"left": ceili(float(definition["time"]) * (1.0 - running.get(id, 0.0)))})
	upgrades["payable"] = payable
	if not open:
		return
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _rank.get(a["id"], ORDER.size()) < _rank.get(b["id"], ORDER.size()))
	upgrades["rows"] = rows
	upgrades["done"] = GameManager.researched_upgrades.get(PLAYER, [])
	upgrades["star"] = _for_most_soldiers(rows)
	var sites: Array[Dictionary] = []
	for type: int in UpgradesBar.SITES:
		if waiting.has(type):
			var cost: Dictionary = BuildingData.get_building_cost(type, PLAYER)
			sites.append({"type": type, "count": waiting[type], "cost": cost, "missing": ResourceManager.get_missing_resources(PLAYER, cost), "progress": _site_progress(type)})
	upgrades["sites"] = sites


## The upgrade of the kind of soldier you have most of, or "".
func _for_most_soldiers(rows: Array[Dictionary]) -> String:
	var counts: Dictionary[int, int] = {}
	for entry: Variant in main._player_units[PLAYER]:
		if main._is_live_owned_fighter(entry):
			counts[entry.unit_type] = counts.get(entry.unit_type, 0) + 1
	var most: int = counts.values().max() if not counts.is_empty() else 0
	for row: Dictionary in rows:
		var tier: Dictionary = TechData.get_research_definition(row["id"]).get("tier", {})
		if not tier.is_empty() and row["progress"] < 0.0 and most > 0 and counts.get(int(tier["unit_type"]), 0) == most:
			return row["id"]
	return ""


## How far a building that was ordered has come, -1 without one.
func _site_progress(type: int) -> float:
	var progress: float = 0.0 if type in (orders.handlers[&"build"] as BuildOrders).asked_types() else -1.0
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.building_type == type and entry.state == BuildingBase.State.CONSTRUCTING:
			progress = maxf(progress, clampf(entry.build_progress, 0.0, 1.0))
	return progress


func _build(type: int) -> void:
	var stands: bool = main._player_buildings[PLAYER].any(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and entry.building_type == type and entry.state == BuildingBase.State.ACTIVE)
	if stands or _site_progress(type) >= 0.0:
		deck.say("%s is %s" % [DeckWords.building(type), "ready" if stands else "on its way"])
	else:
		(orders.handlers[&"build"] as BuildOrders).build_needed(type)


func _research(id: String) -> void:
	var definition: Dictionary = GameManager.get_research_definition(PLAYER, id)
	if definition.is_empty():
		return
	var title: String = UpgradeText.title(id, PLAYER)
	if GameManager.has_research(PLAYER, id) or is_asked(id):
		deck.say("%s is %s" % [title, "on its way" if is_asked(id) else "done"])
		return
	var type: int = definition["building_type"]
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
		# It fell a moment ago.
		deck.say("%s needs a %s" % [title, DeckWords.building(type)])
		return
	var missing: Dictionary = ResourceManager.get_missing_resources(PLAYER, definition["cost"])
	if not missing.is_empty() and soonest <= 0.0:
		orders.keep_tap(StringName("upgrades:" + id), title, definition["cost"])
		return
	if not missing.is_empty():
		orders.say_missing(title, missing, definition["cost"])
		return
	if soonest > 0.0:
		deck.say("The %s is busy for %d s" % [DeckWords.building(type), ceili(soonest)])
		return
	if not main._on_research_requested(maker, id):
		if NetworkSession.is_client():
			deck.say(DeckWords.NOT_SENT)
		return
	deck.say(TechData.get_effect_line(id, 0), READ_SECONDS)
	note_bought(title, id)


## Full refund, only while the building really works on it.
func _cancel(id: String) -> bool:
	var maker: Node2D = GameManager.find_researching_building(PLAYER, id)
	if maker == null:
		return false
	main._on_building_action_requested(maker, BuildingBase.CANCEL_RESEARCH_ACTION)
	return true


## Opens Build with these buildings marked. Another open bar stays when
## `may_swap` is false: then the line says where to find them.
func show_in_build(types: Array, text: String, may_swap: bool = false) -> void:
	if deck.bar_name not in [&"", &"build"] and not may_swap:
		var names: Array = types.map(func(type: int) -> String: return DeckWords.building(type))
		deck.say("%s. Tap Build, then %s." % [text.get_slice(". ", 0), " or ".join(names)], 5.0)
		return
	deck.open_bar(&"build")
	var bar: DeckPanel = deck.panel(&"build")
	if bar.has_method("outline"):
		var marked: Array[int] = []
		marked.assign(types)
		bar.call("outline", marked)
	deck.say(text, 5.0)


## The type of one that is being built, or -1.
func _under_construction(types: Array) -> int:
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.building_type in types and entry.state == BuildingBase.State.CONSTRUCTING:
			return entry.building_type
	return -1
