class_name EconomyHints
extends Node
## Tells for food, wood and gold when it will soon be gone with nothing left that
## villagers go on to by themselves, and what to do then. Reads only what the
## player knows, and runs online as well.

const POLL_SECONDS: float = 0.7
## A guest's screen gets to know the ground in the first seconds.
const FIRST_LOOK_SECONDS: float = 8.0
## Time enough to put up a Camp or a Farm.
const WARN_SECONDS: float = 30.0
## What a villager brings of what he could cut without the way home.
const AT_WORK := 0.7

var main: Node = null
## Resource -> what to tell the player, or "" while all is well.
var lines: Dictionary[String, String] = {"food": "", "wood": "", "gold": ""}
var _poll: float = FIRST_LOOK_SECONDS
var _turn: int = 0
## Resource -> somebody has worked on it in this match.
var _worked: Dictionary[String, bool] = {}


static func install(match_main: Node) -> void:
	var node := EconomyHints.new()
	node.name = "EconomyHints"
	node.main = match_main
	node.process_mode = Node.PROCESS_MODE_PAUSABLE
	match_main.add_child(node)


static func of(match_main: Node) -> EconomyHints:
	return match_main.get_node_or_null("EconomyHints") as EconomyHints if is_instance_valid(match_main) else null


func _process(delta: float) -> void:
	if not is_instance_valid(main) or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	if NetworkSession.server_mode or main.get("hud") == null:
		return
	_poll -= delta
	if _poll > 0.0:
		return
	# One kind at a time: each is a walk over everything that grows.
	_poll = POLL_SECONDS
	_turn = (_turn + 1) % WorkFinder.JOBS.size()
	lines[WorkFinder.JOBS[_turn]] = assess(WorkFinder.JOBS[_turn])


func refresh() -> void:
	for kind: String in WorkFinder.JOBS:
		lines[kind] = assess(kind)


func assess(kind: String) -> String:
	var finder: WorkFinder = TouchEconomy.of(main).finder
	var crew: int = 0
	var farmers: int = 0
	var walkers: int = 0
	var hiding: bool = false
	var patches: Array[Vector2] = []
	var sources: Array[Dictionary] = finder.known(0, kind).filter(func(place: Dictionary) -> bool: return place["what"] != "farm")
	for entry: Variant in main._player_units[0]:
		if not is_instance_valid(entry) or not entry is Villager or entry.current_state == UnitBase.State.DEAD:
			continue
		hiding = hiding or bool(entry.get_meta("network_recovering", entry.is_auto_recovering()))
		if entry.get_economy_task() != kind:
			continue
		var target: Variant = entry.gather_target
		if is_instance_valid(target) and target is BuildingBase or kind == "food" and _is_on_a_farm(entry):
			farmers += 1
			continue
		var tile: Vector2 = _work_tile(entry)
		if NetworkSession.is_client() and not sources.any(func(place: Dictionary) -> bool: return tile.distance_to(place["tile"]) <= WorkFinder.PATCH_TILES):
			walkers += 1
			continue
		crew += 1
		patches.append(tile)
	if crew + farmers > 0:
		_worked[kind] = true
	if hiding or not _worked.has(kind) or crew == 0 and farmers > 0:
		return ""
	if crew == 0 and walkers > 0:
		return lines[kind]
	if finder.has_next(0, kind, patches) or kind == "food" and TouchEconomy.of(main).would_found_farm(0):
		return ""
	var left: int = 0
	for place: Dictionary in sources:
		if patches.any(func(patch: Vector2) -> bool: return patch.distance_to(place["tile"]) <= WorkFinder.PATCH_TILES):
			left += place["left"]
	if crew > 0 and left / (crew * _pace(kind)) >= WARN_SECONDS:
		return ""
	return "%s is %s. %s" % [kind.capitalize(), "nearly gone" if left > 0 else "gone", _remedy(kind, finder, patches)]


static func _pace(kind: String) -> float:
	return UnitData.VILLAGER_GATHER_AMOUNT / UnitData.VILLAGER_GATHER_TICK_SECONDS * float(UnitData.RESOURCE_GATHER_SPEEDS.get(kind, 1.0)) * AT_WORK


## A guest's villagers do not say where they work: there it is where they are,
## and nothing is known of those who are on their way.
func _work_tile(worker: Villager) -> Vector2:
	var place: Vector2 = worker.global_position
	if is_instance_valid(worker.gather_target):
		place = worker.gather_target.global_position
	elif worker._has_gather_last_known_position:
		place = worker._gather_last_known_position
	return Vector2(main.game_map.world_to_tile(place))


func _is_on_a_farm(worker: Villager) -> bool:
	if not NetworkSession.is_client():
		return false
	return main._player_buildings[0].any(func(one: Variant) -> bool:
		return is_instance_valid(one) and one.provides_food and one.global_position.distance_to(worker.global_position) < 3.0 * MapData.TILE_WIDTH)


func _remedy(kind: String, finder: WorkFinder, patches: Array[Vector2]) -> String:
	if kind == "food":
		var cost: Dictionary = BuildingData.get_building_cost(BuildingData.BuildingType.FARM, 0)
		return "Tap Build, then Farm." if ResourceManager.can_afford(0, cost) else "Cut wood for a Farm."
	var others: Array = finder.places(0, kind).filter(func(place: Dictionary) -> bool:
		return not patches.any(func(patch: Vector2) -> bool: return patch.distance_to(place["tile"]) <= WorkFinder.PATCH_TILES))
	var deck_orders: DeckOrders = main.get("deck_orders") as DeckOrders
	var sites: BuildSites = (deck_orders.handlers[&"build"] as BuildOrders).sites if deck_orders != null else null
	# Never a Camp that its card would not offer.
	if not others.is_empty() and (sites == null or sites.has_camp_for(kind)):
		return "Tap Build, then Camp."
	var unsafe: bool = sites != null and others.any(func(place: Dictionary) -> bool: return place["own"] and int(place["left"]) > 0 and sites.were_enemies_near(place["tile"]))
	return "The next %s is not safe." % kind if unsafe else "Send a Scout to find more."
