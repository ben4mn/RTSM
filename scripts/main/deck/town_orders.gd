class_name TownOrders
extends DeckHandler
## Villagers between jobs, and Homes: `town:*`. `town:age` opens the Upgrades
## bar by itself.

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
const IDLE_SECONDS := 6.0
## Each villager is one order to the server, which hangs up on more than 40 at once.
const SENT_AT_ONCE_ONLINE := 12

var moves := WorkerMoves.new()
var _sent: int = 0
## Resource -> when its number stops being red.
var _short_until: Dictionary[String, int] = {}
var _warned_at: Dictionary[String, int] = {}
var _dry: Dictionary = {}
## Those in `_dry` that nobody can be sent to.
var _ending: Dictionary[String, bool] = {}
## Match time since which somebody stands idle.
var _idle_since: float = INF
var _pace: Array[Dictionary] = []
var _paced_at: float = -1.0
## The hold on a stock began with villagers who stood idle: it ends with them.
var _sends_idle: bool = false
## The stock that is needed most while villagers stand idle. It stays the same
## one until they have work or it runs dry, so that the badge does not jump.
var _needed: String = ""


func ready() -> void:
	moves.setup(main, deck)


func handle(id: StringName, args: Dictionary) -> void:
	match id:
		&"town:food", &"town:wood", &"town:gold":
			_handle_stock(String(id).get_slice(":", 1), args)
		&"town:homes":
			if args["kind"] == &"tap":
				(orders.handlers[&"build"] as BuildOrders).build_near_home(BuildingData.BuildingType.HOUSE, true)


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
	_idle_since = INF if idle == 0 else minf(_idle_since, GameManager.game_time)
	if idle == 0:
		_needed = ""
	elif _needed == "" or _dry.has(_needed):
		_needed = _scarcest()
	# Most find work by themselves before anybody has to tell of them.
	if idle > 0 and GameManager.game_time - _idle_since >= IDLE_SECONDS and _sent < HINT_MOVES and snapshot["selection"]["count"] == 0 and deck.bar_name == &"":
		hint = "%d idle. Tap Build, then Camp." % idle if _ending.size() == WorkerMoves.JOBS.size() \
			else "1 villager idle. Tap %s to send one." % _needed.capitalize() if idle == 1 else "%d villagers idle. Tap %s to send all." % [idle, _needed.capitalize()]
	snapshot["town"] = {"short": short, "falling": _falling(), "dry": _dry, "needed": _needed, "homes": _homes(snapshot), "hint": hint,
		"idle_centers": economy.count_wasted_town_centers() if economy != null else 0}


## Where idle hands help most: the lowest stock that is not running out here.
## Little gold goes a long way, so it counts double.
func _scarcest() -> String:
	var best: String = "food"
	var least: float = INF
	for kind: String in ["food", "wood", "gold"]:
		var amount: float = ResourceManager.get_resource(0, kind) * (2.0 if kind == "gold" else 1.0)
		if amount < least and not _dry.has(kind):
			least = amount
			best = kind
	return best


# --- Villagers ---

func _handle_stock(kind: String, args: Dictionary) -> void:
	match args["kind"]:
		&"tap":
			if _ending.has(kind):
				deck.say(_dry[kind], WARN_SECONDS)
			else:
				_send_waiting(kind)
		&"repeat":
			if args["count"] == 1:
				_sends_idle = deck.snapshot["workers"]["idle"] > 0
			_send(kind, args["count"] > 1, _sends_idle)


## A tap sends everybody who stands idle, or one from another job when nobody
## does. A hold sends one after the other.
func _send_waiting(job: String) -> void:
	var waiting: int = deck.snapshot["workers"]["idle"]
	if NetworkSession.is_client():
		waiting = mini(waiting, SENT_AT_ONCE_ONLINE)
	_send(job)
	for one: int in waiting - 1:
		_send(job, true, true)


## A hold that runs out of villagers is `quiet`: the line keeps saying who went.
func _send(job: String, quiet: bool = false, only_idle: bool = false) -> void:
	var result: Dictionary = moves.send(job, only_idle)
	if result.has("worker"):
		_sent += 1
		# Undo names it. Online there is none for villagers.
		deck.say(moves.summary(job, result["source"]) if NetworkSession.is_client() else "")
		_strip().fly(main.get_viewport().get_canvas_transform() * (result["at"] as Vector2), job)
		return
	if quiet:
		return
	if result["why"] == "nothing" and job == "food":
		deck.say("No food left nearby. Tap Build, then Farm.", WARN_SECONDS)
	else:
		deck.say(_why_not(result["why"], job))


func _why_not(why: String, job: String) -> String:
	match why:
		"danger":
			return "Enemies are too close. No safe %s now." % job
		"offline":
			return DeckWords.NOT_SENT
		"nothing":
			return "No %s in sight. Send a Scout to find some." % job
	var workers: Dictionary = deck.snapshot["workers"]
	var others: Array = WorkerMoves.JOBS.filter(func(each: String) -> bool: return each != job and workers[each] > 0)
	if not others.is_empty():
		return "The last one on %s stays. Tap him to send him." % others[0]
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
	var full: bool = snapshot["population_cap"] + coming >= snapshot["population_limit"]
	coming = mini(coming, maxi(0, snapshot["population_limit"] - snapshot["population_cap"]))
	return {"coming": coming, "progress": progress, "full": full,
		"urgent": not full and coming == 0 and snapshot["population_cap"] - snapshot["population"] <= FEW_PLACES}


func _places_in(building: BuildingBase) -> int:
	return int(BuildingData.get_building_stats(building.building_type).get("pop_provided", 0))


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
	var helpless: bool = not dry.is_empty()
	if not helpless and status.get("no_food", false):
		dry["food"] = "Nobody gathers food. Tap Food to send %s." % ("one" if deck.snapshot["workers"]["idle"] < 2 else "all who are idle")
	_ending.clear()
	var hints: EconomyHints = EconomyHints.of(main)
	for kind: String in hints.lines if hints != null else {}:
		if not hints.lines[kind].is_empty() and not helpless:
			dry[kind] = hints.lines[kind]
			_ending[kind] = true
	for kind: String in dry:
		if not _dry.has(kind) and Time.get_ticks_msec() - _warned_at.get(kind, -WARN_AGAIN_MSEC) >= WARN_AGAIN_MSEC:
			_warned_at[kind] = Time.get_ticks_msec()
			deck.say(dry[kind], WARN_SECONDS)
	_dry = dry

