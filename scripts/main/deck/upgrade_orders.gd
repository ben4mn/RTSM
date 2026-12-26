class_name UpgradeOrders
extends DeckHandler
## The next age and research, bought from anywhere: `upgrades:*`.

const PLAYER := 0
## What an upgrade does stays in the line this long.
const READ_SECONDS := 4.0
## The place of every upgrade in the bar, for the whole match: first what fights,
## then what works, last the kingdom's own. Where a line has two steps, the
## second takes the place of the first.
const LINES: Dictionary[StringName, Array] = {
	&"upgrades:warriors": ["man_at_arms", "champion"], &"upgrades:archers": ["crossbowman"], &"upgrades:riders": ["knight"],
	&"upgrades:attack": ["forging", "iron_casting"], &"upgrades:armor": ["scale_mail", "chain_mail"],
	&"upgrades:farms": ["horse_collar"], &"upgrades:tools": ["tools"], &"upgrades:own": ["chivalry", "yeomen", "yam"],
}
## What a line can do now. LATER: with a later age. BUILD: its building is
## missing. BUSY: every such building works on another
## one, and a tap waits for its turn. NO_TOWN: no Town Center.
enum Step { DONE, LATER, BUILD, COMING, NO_TOWN, RUNNING, BUSY, OPEN }
## How long an online order may stay unanswered before another tap sends it again.
const ANSWER_MSEC := 3000

## Research asked of the server -> {title, until}. Undo comes once it runs.
var _asked: Dictionary[String, Dictionary] = {}


func ready() -> void:
	deck.bar_changed.connect(_on_bar_changed)


## The lines are only counted while the bar is open. What an age waits for is
## said once: its plans are not there yet.
func _on_bar_changed(bar: StringName) -> void:
	if bar != &"upgrades" or not orders.handlers.has(&"upgrades"):
		return
	orders.refresh()
	var age: Dictionary = _describe_age()
	if not age.has("last") and age["need"] != "":
		_say_need(age)


## "Age III needs a Range, Stable or Smithy"
func _say_need(age: Dictionary) -> void:
	var need: String = age["need"]
	deck.say("%s %s" % [age["name"], "n" + need.substr(1)] if need.begins_with("Needs ") else "%s: %s" % [age["name"], need], READ_SECONDS)


func handle(id: StringName, args: Dictionary) -> void:
	if args["kind"] not in [&"tap", &"hold"]:
		return
	var holds: bool = args["kind"] == &"hold"
	if String(id).get_slice(":", 1) == "age":
		var plan: String = _plan_of(id)
		if holds:
			deck.say("%s %s." % [TechData.get_effect_line(TechData.PLAN_PREFIX + plan, 0), _time_of(TechData.age_research_id(GameManager.get_player_age(PLAYER) + 1))], READ_SECONDS)
		else:
			_age_up(plan)
	elif LINES.has(id) and not args.get("kept", false):
		# What the card showed when the finger came down.
		var shown: Array = deck.snapshot["upgrades"].get("lines", []).filter(func(line: Dictionary) -> bool: return line["id"] == id)
		if not shown.is_empty():
			_take(shown[0], holds)
	elif not holds:
		research(String(id).get_slice(":", 1))


func _take(line: Dictionary, holds: bool) -> void:
	var step: int = line["step"]
	if step == Step.LATER or step == Step.DONE and line.has("next"):
		deck.say(comes(line))
	elif holds:
		deck.say("%s. %s." % [TechData.get_effect_line(line["research"], 0).trim_suffix("."), _time_of(line["research"])], READ_SECONDS)
	elif step in [Step.BUILD, Step.COMING]:
		_build(line["type"])
	elif step == Step.NO_TOWN:
		deck.say("Build a Town Center first")
	else:
		research(line["research"])


static func _time_of(research_id: String) -> String:
	return "%d s" % ceili(TechData.get_research_time(research_id))


static func comes(line: Dictionary) -> String:
	return DeckWords.comes(line.get("next", "%s %s" % [line["who"], line["effect"]]), line["age"])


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
	return {"target": target, "name": DeckWords.AGES[target], "brings": UpgradeText.age_brings(target, PLAYER), "cost": cost, "seconds": ceili(TechData.AGE_UP_TIMES[target]),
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
## game takes the default.
func _age_up(plan: String = "") -> void:
	var age: Dictionary = _describe_age()
	if age.has("last"):
		deck.say("%s is the last age" % DeckWords.AGES[GameManager.MAX_AGE])
		return
	if plan.is_empty():
		plan = TechData.default_plan(age["target"])
	var title: String = age["name"]
	if age["progress"] >= 0.0:
		deck.say("%s in %d s" % [title, age["left"]])
		return
	if age["need"] != "":
		_say_need(age)
		return
	if not (age["missing"] as Dictionary).is_empty():
		orders.keep_tap(StringName(UpgradesBar.PLAN + plan), Plans.describe(plan)["name"], age["cost"])
		return
	if not age["ready"]:
		deck.say("%s: wait a moment" % title)
		return
	var research: String = TechData.age_research_id(age["target"])
	if is_asked(research):
		deck.say("%s is on its way" % title)
		return
	if NetworkSession.is_client():
		if not NetworkSession.send_command("age", {"plan": plan}):
			deck.say(DeckWords.NOT_SENT)
			return
	elif not GameManager.try_start_age_up(PLAYER, plan):
		return
	deck.note("%s in %d s. %s" % [title, ceili(TechData.get_research_time(research)), Plans.describe(plan)["line"]])
	note_bought(title, research)


# --- Upgrades ---

## "payable": how many upgrades could be bought right now; a closed bar needs no
## more than that. "lines": see _describe_line, none in the first age. "star":
## the line of the kind of soldier you have most of.
func _describe_all(upgrades: Dictionary, open: bool) -> void:
	var makers: Dictionary[int, Dictionary] = _survey()
	var lines: Array[Dictionary] = []
	if GameManager.get_player_age(PLAYER) > 1:
		for id: StringName in LINES:
			lines.append(_describe_line(id, makers))
	upgrades["payable"] = lines.filter(func(line: Dictionary) -> bool: return line["step"] == Step.OPEN and (line["missing"] as Dictionary).is_empty()).size()
	if open:
		upgrades["lines"] = lines
		upgrades["star"] = _for_most_soldiers(lines)


## Building type -> {"left": seconds until one of them is free, "running": {research id: BuildingBase}}
## for every type of which one stands.
func _survey() -> Dictionary[int, Dictionary]:
	var makers: Dictionary[int, Dictionary] = {}
	for entry: Variant in main._player_buildings[PLAYER]:
		if not is_instance_valid(entry) or entry.state != BuildingBase.State.ACTIVE:
			continue
		var maker: Dictionary = makers.get_or_add(entry.building_type, {"left": INF, "running": {}})
		maker["left"] = minf(maker["left"], entry.research_duration - entry.research_progress if entry.is_researching() else 0.0)
		if entry.is_researching():
			maker["running"][entry.research_id] = entry
	return makers


## {"id" (its card), "research", "step", "type" (its building), "who", "effect",
## "cost" and "missing" (of the building while that is missing), "progress" (-1:
## nothing runs), "left" (seconds), "age" (it needs), "next" (a done line that
## goes on in a later age: what comes)}
func _describe_line(id: StringName, makers: Dictionary[int, Dictionary]) -> Dictionary:
	var kingdom: int = GameManager.get_player_civilization(PLAYER)
	var steps: Array = LINES[id].map(TechData.get_research_definition).filter(func(each: Dictionary) -> bool: return TechData.is_available_to(each, kingdom))
	var open: Array = steps.filter(func(each: Dictionary) -> bool: return not GameManager.has_research(PLAYER, each["id"]))
	var definition: Dictionary = steps[-1] if open.is_empty() else open[0]
	var later: bool = not open.is_empty() and int(definition["age_required"]) > GameManager.get_player_age(PLAYER)
	var line: Dictionary = {"id": id, "age": int(definition["age_required"]), "step": Step.DONE, "progress": -1.0, "left": 0}
	if later and open.size() < steps.size():
		line["next"] = UpgradeText.title(definition["id"], PLAYER)
		definition = steps[-open.size() - 1]
	elif later:
		line["step"] = Step.LATER
	var words: Array[String] = UpgradeText.short_effect(definition, PLAYER)
	var type: int = definition["building_type"]
	line.merge({"research": definition["id"], "type": type, "who": words[0], "effect": words[1], "cost": definition["cost"], "missing": {}, "seconds": ceili(TechData.get_research_time(definition["id"]))})
	if later or open.is_empty():
		return line
	if not makers.has(type):
		line["progress"] = _site_progress(type)
		line["step"] = Step.COMING if line["progress"] >= 0.0 else (Step.NO_TOWN if type == BuildingData.BuildingType.TOWN_CENTER else Step.BUILD)
		line["cost"] = BuildingData.get_building_cost(type, PLAYER) if line["step"] == Step.BUILD else {}
	elif makers[type]["running"].has(definition["id"]):
		var maker: BuildingBase = makers[type]["running"][definition["id"]]
		line.merge({"step": Step.RUNNING, "progress": maker.get_research_ratio(), "left": ceili(maker.research_duration - maker.research_progress), "cost": {}}, true)
	elif makers[type]["left"] > 0.0:
		line.merge({"step": Step.BUSY, "left": ceili(makers[type]["left"])}, true)
	else:
		line["step"] = Step.OPEN
	line["missing"] = ResourceManager.get_missing_resources(PLAYER, line["cost"])
	return line


func _for_most_soldiers(lines: Array[Dictionary]) -> StringName:
	var counts: Dictionary[int, int] = {}
	for entry: Variant in main._player_units[PLAYER]:
		if main._is_live_owned_fighter(entry):
			counts[entry.unit_type] = counts.get(entry.unit_type, 0) + 1
	var most: int = counts.values().max() if not counts.is_empty() else 0
	for line: Dictionary in lines:
		var tier: Dictionary = TechData.get_research_definition(line["research"]).get("tier", {})
		if not tier.is_empty() and line["step"] in [Step.OPEN, Step.BUSY, Step.BUILD] and most > 0 and counts.get(int(tier["unit_type"]), 0) == most:
			return line["id"]
	return &""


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


func research(id: String) -> void:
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
	if not missing.is_empty() or _seconds_to_maker(type) > 0.0:
		orders.keep_tap(StringName("upgrades:" + id), title, definition["cost"], KeptTap.SECONDS, {}, _seconds_to_maker.bind(type))
		if missing.is_empty() and orders.is_kept(StringName("upgrades:" + id)):
			deck.say("%s is next, in %d s" % [title, maxi(1, ceili(soonest))])
		return
	if not main._on_research_requested(maker, id):
		if NetworkSession.is_client():
			deck.say(DeckWords.NOT_SENT)
		return
	deck.note(TechData.get_effect_line(id, 0), READ_SECONDS)
	note_bought(title, id)


## Until one of these buildings is free, INF without one. Online one that was just
## asked for has its building already.
func _seconds_to_maker(type: int) -> float:
	var left: float = _survey().get(type, {"left": INF})["left"]
	if _asked.keys().any(func(id: String) -> bool: return int(TechData.get_research_definition(id).get("building_type", BuildingData.BuildingType.TOWN_CENTER)) == type):
		return maxf(left, 1.0)
	return left


## Full refund, only while the building really works on it.
func _cancel(id: String) -> bool:
	var maker: Node2D = GameManager.find_researching_building(PLAYER, id)
	if maker == null:
		return false
	main._on_building_action_requested(maker, BuildingBase.CANCEL_RESEARCH_ACTION)
	return true


## The type of one that is being built, or -1.
func _under_construction(types: Array) -> int:
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.building_type in types and entry.state == BuildingBase.State.CONSTRUCTING:
			return entry.building_type
	return -1
