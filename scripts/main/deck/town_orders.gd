class_name TownOrders
extends DeckHandler
## Villagers between jobs, and Homes: `town:*`. `town:age` opens the Upgrades
## bar by itself.

## Homes turns gold at this many free places.
const FEW_PLACES := 3
const SHORT_MSEC := 1000
const WARN_AGAIN_MSEC := 90000
const WARN_SECONDS := 6.0
## So long after "Tap again for a Farm." the next tap on Food builds it.
const FARM_MSEC := 5000
## With this much in store it is no news that a source runs out.
const LOW_STOCK := 200
const LAST_SECONDS := 60.0
## After "Tap Build, then Camp." the Camp is for what was missing as long as that is
## so, and this much longer: the line may come and go.
const CAMP_ASKED_MSEC := 30000
## The hint about idle villagers stops after so many moves.
const HINT_MOVES := 3
const IDLE_SECONDS := 6.0
## Each villager is one order to the server, which hangs up on more than 40 at once.
const SENT_AT_ONCE_ONLINE := 12

var moves := WorkerMoves.new()
var _moved := MovedOn.new()
var _sent: int = 0
## Resource -> when its number stops being red.
var _short_until: Dictionary[String, int] = {}
var _warned_at: Dictionary[String, int] = {}
## The stock for which the line last asked for a Camp, and when that was last true.
var _camp_for: String = ""
var _camp_asked_at: int = 0
var _farm_until: int = 0
var _dry: Dictionary = {}
## What nobody can be sent to because it runs out, with what to do about it. Told
## by itself only when it is in `_dry` too.
var _ending: Dictionary[String, String] = {}
## Match time since which somebody stands idle.
var _idle_since: float = INF
## The hold on a stock began with villagers who stood idle: it ends with them.
var _sends_idle: bool = false
## The stock that is needed most while villagers stand idle. It stays the same
## one until they have work or it runs dry, so that the badge does not jump.
var _needed: String = ""


func ready() -> void:
	moves.setup(main, deck)
	_moved.setup(main, orders)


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
	_find_dry()
	_moved.tick()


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
	elif _needed == "" or _dry.has(_needed) or _ending.has(_needed):
		_needed = _scarcest()
	# Most find work by themselves before anybody has to tell of them.
	# Nobody is called into the fields while enemies are there.
	if idle > 0 and GameManager.game_time - _idle_since >= IDLE_SECONDS and _sent < HINT_MOVES and snapshot["selection"]["count"] == 0 and deck.bar_name == &"" \
			and not (orders.handlers[&"field"] as FieldOrders).is_raided():
		hint = "%d idle. Tap Build, then Camp." % idle if _ending.size() == WorkerMoves.JOBS.size() \
			else "1 villager idle. Tap %s to send one." % _needed.capitalize() if idle == 1 else "%d villagers idle. Tap %s to send all." % [idle, _needed.capitalize()]
	snapshot["town"] = {"short": short, "dry": _dry, "needed": _needed, "homes": _homes(snapshot), "hint": hint,
		"idle_centers": economy.count_wasted_town_centers() if economy != null else 0}


## Where idle hands help most: the lowest stock that is not running out here.
## Little gold goes a long way, so it counts double.
func _scarcest() -> String:
	var best: String = "food"
	var least: float = INF
	for kind: String in ["food", "wood", "gold"]:
		var amount: float = ResourceManager.get_resource(0, kind) * (2.0 if kind == "gold" else 1.0)
		if amount < least and not _dry.has(kind) and not _ending.has(kind):
			least = amount
			best = kind
	return best


# --- Villagers ---

func _handle_stock(kind: String, args: Dictionary) -> void:
	match args["kind"]:
		&"tap":
			if kind == "food" and Time.get_ticks_msec() < _farm_until:
				_farm_until = 0
				(orders.handlers[&"build"] as BuildOrders).build_near_home(BuildingData.BuildingType.FARM, true)
			elif _ending.has(kind) and kind != "food":
				_warn(kind, _ending[kind])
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
		VoiceLines.sent(job)
		# Undo names it. Online there is none for villagers.
		deck.say(moves.summary(job, result["source"]) if NetworkSession.is_client() else "")
		_strip().fly(main.get_viewport().get_canvas_transform() * (result["at"] as Vector2), job)
		return
	if quiet:
		return
	if result["why"] == "nothing" and job == "food":
		if (orders.handlers[&"jobs"] as MapJobs).fetch_sheep():
			return
		if orders.is_kept(&"build:farm"):
			# It waits already: say what for.
			(orders.handlers[&"build"] as BuildOrders).build_near_home(BuildingData.BuildingType.FARM, true)
			return
		_farm_until = Time.get_ticks_msec() + FARM_MSEC
		deck.say("No food left nearby. Tap again for a Farm.", WARN_SECONDS)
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
			_ending[kind] = hints.lines[kind]
			if int(deck.snapshot["resources"][kind]) < LOW_STOCK and (_dry.has(kind) or not _is_decisive()):
				dry[kind] = hints.lines[kind]
	if _ending.has(_camp_for):
		_camp_asked_at = Time.get_ticks_msec()
	for kind: String in dry:
		if not _dry.has(kind) and Time.get_ticks_msec() - _warned_at.get(kind, -WARN_AGAIN_MSEC) >= WARN_AGAIN_MSEC:
			_warned_at[kind] = Time.get_ticks_msec()
			_warn(kind, dry[kind])
	_dry = dry


## You watch a fight, or somebody wins at the Sacred Site within a minute: a
## source that runs out can wait.
func _is_decisive() -> bool:
	if deck.snapshot.get("fighting", false):
		return true
	var site: Variant = main.game_map.sacred_site
	return is_instance_valid(site) and site.clock_ticking and site.get_status()["remaining"] < LAST_SECONDS


func _warn(kind: String, text: String) -> void:
	deck.say(text, WARN_SECONDS)
	if text.ends_with("then Camp."):
		_camp_for = kind
		_camp_asked_at = Time.get_ticks_msec()


## The kind of Camp the line has asked for, until one is built or it is no longer
## missing, or "".
func camp_asked_for() -> String:
	return _camp_for if Time.get_ticks_msec() - _camp_asked_at < CAMP_ASKED_MSEC else ""


func forget_camp() -> void:
	_camp_for = ""

