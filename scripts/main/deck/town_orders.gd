class_name TownOrders
extends DeckHandler
## Villagers between jobs, Homes and Idle: `town:*`. `town:age` opens the
## Upgrades bar by itself.

## Homes turns gold at this many free places.
const FEW_PLACES := 3
const SHORT_MSEC := 1000
## A stock runs to zero when at its pace it is empty within this time.
const EMPTY_SECONDS := 20.0
const PACE_SECONDS := 10
const LOW_STOCK := 120
## One large purchase is no trend: it has to sink this often in that time.
const SINKS := 3
const WARN_AGAIN_MSEC := 90000
const WARN_SECONDS := 6.0
## The hint about idle villagers stops after so many moves.
const HINT_MOVES := 3

var moves := WorkerMoves.new()
var _sent: int = 0
## Resource -> when its number stops being red.
var _short_until: Dictionary[String, int] = {}
var _warned_at: Dictionary[String, int] = {}
var _dry: Dictionary = {}
var _pace: Array[Dictionary] = []
var _paced_at: float = -1.0
var _last_idle: int = 0
## Scouts and Traders the player has seen standing there and left alone.
var _left_alone: Dictionary[int, bool] = {}


func ready() -> void:
	moves.setup(main, deck)
	ResourceManager.resources_insufficient.connect(func(player: int, missing: Dictionary) -> void:
		if player == 0:
			show_missing(missing))


func handle(id: StringName, args: Dictionary) -> void:
	match id:
		&"town:food", &"town:wood", &"town:gold":
			_handle_stock(String(id).get_slice(":", 1), args)
		&"town:homes":
			if args["kind"] == &"tap":
				_build_house()
		&"town:idle":
			if args["kind"] == &"tap":
				_show_next_idle()


## Turns the stocks in `missing` light red for a second. For every handler
## that finds a price too high before it asks to pay.
func show_missing(missing: Dictionary) -> void:
	for kind: String in missing:
		if int(missing[kind]) > 0:
			_short_until[kind] = Time.get_ticks_msec() + SHORT_MSEC


func tick() -> void:
	_note_pace()
	_find_dry()


func add_to_snapshot(snapshot: Dictionary) -> void:
	var now: int = Time.get_ticks_msec()
	var short: Dictionary = {}
	for kind: String in _short_until:
		if _short_until[kind] > now:
			short[kind] = true
	var economy: TouchEconomy = TouchEconomy.of(main)
	var hint: String = ""
	var idle: int = snapshot["workers"]["idle"]
	if idle > 0 and _sent < HINT_MOVES and snapshot["selection"]["count"] == 0:
		hint = "%s idle. Tap Food to send one." % ("1 villager" if idle == 1 else "%d villagers" % idle)
	snapshot["town"] = {"short": short, "falling": _falling(), "dry": _dry, "homes": _homes(snapshot), "hint": hint,
		"idle_centers": economy.count_wasted_town_centers() if economy != null else 0}
	if idle == 0:
		snapshot["idle"] = _standing().size()


# --- Villagers ---

func _handle_stock(kind: String, args: Dictionary) -> void:
	match args["kind"]:
		&"tap":
			_send(kind)
		&"repeat":
			_send(kind, "", args["count"] > 1)
		&"drop":
			deck.say("Drop it on another stock to move a villager")
		&"drag_cancel":
			var target: String = _strip().stock_at(args["position"]) if args.get("over_deck", false) else ""
			if target != "" and target != kind:
				_send(target, kind)


## A hold that runs out of villagers is `quiet`: the line keeps saying who went.
func _send(job: String, from: String = "", quiet: bool = false) -> void:
	var result: Dictionary = moves.send(job, from)
	if result.has("worker"):
		_sent += 1
		deck.say(moves.summary(job, result["source"]))
		_strip().fly(main.get_viewport().get_canvas_transform() * (result["at"] as Vector2), job)
		main.get_node("StrategyController").worker_allocation_accepted.emit(job)
		return
	if quiet:
		return
	if result["why"] == "nothing" and job == "food":
		(orders.handlers[&"upgrades"] as UpgradeOrders).show_in_build([BuildingData.BuildingType.FARM], "No food left nearby. Tap Farm to build one.")
	else:
		deck.say(_why_not(result["why"], job, from))


func _why_not(why: String, job: String, from: String) -> String:
	match why:
		"danger":
			return "Enemies are too close. No safe %s now." % job
		"offline":
			return "No connection. Try again."
		"nothing":
			return "No %s in sight. Send a Scout to find some." % job
	if from != "":
		return "Nobody works on %s" % from
	var workers: Dictionary = deck.snapshot["workers"]
	var others: Array = WorkerMoves.JOBS.filter(func(each: String) -> bool: return each != job and workers[each] > 0)
	if not others.is_empty():
		return "The last one on %s stays. Drag %s here to move him." % [others[0], others[0].capitalize()]
	if workers["recovering"] + workers["moving"] > 0:
		return "Nobody is free. They hide or are on their way."
	if workers["build"] > 0:
		return "Nobody is free. The others are building."
	return "They all work on %s already" % job if workers[job] > 0 else "No villagers left. Tap Train, then Villager."


func _strip() -> TownStrip:
	return deck.panel(&"strip")


# --- Homes ---

func _homes(snapshot: Dictionary) -> Dictionary:
	var coming: int = 0
	var progress: float = 0.0
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.CONSTRUCTING and _places_in(entry) > 0:
			coming += _places_in(entry)
			progress = maxf(progress, entry.build_progress)
	var full: bool = snapshot["population_cap"] >= snapshot["population_limit"]
	coming = mini(coming, maxi(0, snapshot["population_limit"] - snapshot["population_cap"]))
	return {"coming": coming, "progress": progress, "full": full,
		"urgent": not full and coming == 0 and snapshot["population_cap"] - snapshot["population"] <= FEW_PLACES}


func _places_in(building: BuildingBase) -> int:
	return int(BuildingData.get_building_stats(building.building_type).get("pop_provided", 0))


func _build_house() -> void:
	const HOUSE := BuildingData.BuildingType.HOUSE
	if int(GameManager.players[0]["population_cap"]) >= GameManager.get_player_population_limit(0):
		deck.say("You have all the homes there can be")
		return
	var missing: Dictionary = ResourceManager.get_missing_resources(0, BuildingData.get_building_cost(HOUSE, 0))
	if not missing.is_empty():
		show_missing(missing)
		deck.say("A House needs %s" % UpgradeText.shortfall(missing))
		return
	var economy: TouchEconomy = TouchEconomy.of(main)
	var site: Variant = economy.find_site(HOUSE, 0)
	if site == null:
		deck.say("No room for a House near home. Tap Build to place one.")
		return
	# A picked villager is the builder: without a name `place_at` takes him.
	var picked: bool = deck.snapshot["selection"]["workers"] > 0
	var builder: Villager = null if picked else moves.builder_for(main.game_map.tile_to_world(site), BuildingData.get_building_stats(HOUSE)["footprint"])
	if builder == null and not picked:
		deck.say("No villager is free to build a House")
		return
	if NetworkSession.is_client():
		deck.say("House ordered" if economy.place_at(HOUSE, site, builder) else "No connection. Try again.")
		return
	if main._placement_active:
		deck.say("Place the other building first")
		return
	var before: Array[Dictionary] = moves.note_orders(moves.villagers())
	var cost: Dictionary = BuildingData.get_building_cost(HOUSE, 0)
	if not economy.place_at(HOUSE, site, builder):
		return
	var house: BuildingBase = main._player_buildings[0].back()
	before = before.filter(func(entry: Dictionary) -> bool: return entry["worker"].get_ref().build_target == house)
	main._supersede_worker_orders(0, before.map(func(entry: Dictionary) -> Villager: return entry["worker"].get_ref()))
	moves.seal_orders(before)
	deck.say("House on its way")
	var key := StringName("house:%d" % house.get_instance_id())
	var kept: WeakRef = weakref(house)
	deck.undo.push("House", UndoStack.SECONDS, func() -> bool:
		if kept.get_ref() == null or kept.get_ref().state != BuildingBase.State.CONSTRUCTING:
			return false
		economy._undo_placement(kept, site, cost)
		moves.send_back(before)
		return true, key)
	house.construction_complete.connect(func(_done: Variant = null) -> void: deck.undo.remove(key), CONNECT_ONE_SHOT)


# --- Idle ---

## The next idle villager; without one, a Trader or Scout that stands still.
func _show_next_idle() -> void:
	var idle: Array[UnitBase] = []
	for entry: Variant in main._player_units[0]:
		if is_instance_valid(entry) and entry is Villager and WorkerMoves.STRATEGY._worker_source(entry) == "idle":
			idle.append(entry)
	if idle.is_empty():
		idle = _standing()
	if idle.is_empty():
		return
	var next: UnitBase = idle[0]
	for index: int in idle.size():
		if idle[index].get_instance_id() == _last_idle:
			next = idle[(index + 1) % idle.size()]
	_last_idle = next.get_instance_id()
	if not next is Villager:
		_left_alone[_last_idle] = true
	main.game_map.selection_mgr.select_single(next)
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	if not look.is_seen(next.global_position):
		look.show(next.global_position)
	deck.say("Villager picked. Tap food, a tree or gold." if next is Villager
		else "%s picked. Tap where to go." % UnitData.get_unit_name(next.unit_type, 0))


func _standing() -> Array[UnitBase]:
	var found: Array[UnitBase] = []
	for entry: Variant in main._player_units[0]:
		if not is_instance_valid(entry) or entry is Villager:
			continue
		var still: bool = false
		if entry is Trader:
			still = entry.current_state == UnitBase.State.IDLE and entry.needs_trade_attention()
		elif entry.unit_type == UnitData.UnitType.SCOUT:
			still = entry.current_state == UnitBase.State.IDLE
		if not still:
			_left_alone.erase(entry.get_instance_id())
		elif not _left_alone.has(entry.get_instance_id()):
			found.append(entry)
	return found


# --- Running dry ---

func _note_pace() -> void:
	if GameManager.game_time < _paced_at + 1.0 and GameManager.game_time >= _paced_at:
		return
	_paced_at = GameManager.game_time
	_pace.append(ResourceManager.get_all_resources(0).duplicate())
	if _pace.size() > PACE_SECONDS + 1:
		_pace.pop_front()


func _falling() -> Dictionary:
	var falling: Dictionary = {}
	if _pace.size() <= PACE_SECONDS:
		return falling
	for kind: String in WorkerMoves.JOBS:
		var stock: float = ResourceManager.get_resource(0, kind)
		var lost: float = (float(_pace[0][kind]) - stock) / float(PACE_SECONDS)
		var sinks: int = range(1, _pace.size()).filter(func(second: int) -> bool: return _pace[second][kind] < _pace[second - 1][kind]).size()
		if sinks >= SINKS and stock > 0.0 and stock < LOW_STOCK and lost > 0.0 and stock / lost < EMPTY_SECONDS:
			falling[kind] = true
	return falling


func _find_dry() -> void:
	var dry: Dictionary = {}
	var status: Dictionary = main.get_node("StrategyController").economy_status
	match str(status.get("attention", "")):
		"No workers":
			dry["food"] = "No villagers and no Town Center. Win with your army."
		"Lost economy":
			dry["food"] = "No villagers and too little food. Win with your army."
		"Refund!":
			dry["food"] = "No villagers left. Cancel a unit to get its food back."
		"Train worker":
			dry["food"] = "No villagers left. Tap Train, then Villager."
	if dry.is_empty() and status.get("no_food", false):
		dry["food"] = "Nobody gathers food. Tap Food to send one."
	elif dry.is_empty() and status.get("food_low", false):
		dry["food"] = "%s nearly gone. Tap Build, then Farm." % _food_worked()
	var hints: EconomyHints = EconomyHints.of(main)
	if hints != null:
		for kind: String in ["wood", "gold"]:
			var facts: Dictionary = hints.facts_by_resource.get(kind, {})
			if facts.get("running_out", false):
				var next: Variant = facts.get("next")
				dry[kind] = "%s is nearly gone here. %s" % [kind.capitalize(), "Send a Scout to find more." if not is_instance_valid(next)
					else ("Tap Build, then Camp." if hints.needs_camp_near(next.global_position) else "Tap %s to send them on." % kind.capitalize())]
	for kind: String in dry:
		if not _dry.has(kind) and Time.get_ticks_msec() - _warned_at.get(kind, -WARN_AGAIN_MSEC) >= WARN_AGAIN_MSEC:
			_warned_at[kind] = Time.get_ticks_msec()
			deck.say(dry[kind], WARN_SECONDS)
	_dry = dry


func _food_worked() -> String:
	var animals: int = 0
	var berries: int = 0
	for entry: Variant in main._player_units[0]:
		if is_instance_valid(entry) and entry is Villager and is_instance_valid(entry.gather_target):
			animals += int(entry.gather_target is WildlifeNode)
			berries += int(entry.gather_target is ResourceNode and entry.gather_target.resource_type == "food")
	return "Animals are" if animals > berries else "Berries are"
