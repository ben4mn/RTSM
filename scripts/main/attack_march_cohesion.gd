extends RefCounted
## Everybody sent on one march. Nobody walks faster than the slowest Warrior or
## Archer among them, whatever way they take and wherever they start, until one
## of them fights or no Warrior and Archer is on the way any more. Siege slows
## nobody. An enemy one of them sees makes all of them walk (Marching). Units own
## this token; it owns only weak references.
##
## On a march a person ordered they also arrive together: who is far ahead of the
## others stops before the goal until most of them are there, and Siege goes
## behind the men beside it. Whoever is called to a place in the middle of them, or
## comes from another side than the rest, has nobody behind him and walks in. To a shrine
## or the Sacred Site where no enemy soldier is seen nobody waits, and to a shrine
## everybody goes at his own pace: the first one there takes it.

## Who has this much less to go than the last man of the first two thirds is
## ahead, in tiles on the ground.
const AHEAD_TILES := 6.0
## So far from the goal they wait, and those close behind them stop with them.
const WAIT_TILES := 14.0
const PACK_TILES := 6.0
## Somebody stands this near to the goal already: they gather there.
const AMONG_TILES := 6.0
## Nobody waits longer than this in one march.
const WAIT_SECONDS := 25.0
const LOOK_SECONDS := 0.5
## Nobody waits before his own town, nor while enemies who fight and somebody or
## something of his side are this near to the goal, nor while a friend strikes
## somebody or something there, nor before the Sacred Site
## when the enemy wins there within LAST_SECONDS.
const TOWN_TILES := 18.0
const FIGHT_TILES := 9.0
const LAST_SECONDS := 60.0
## The same goal ordered again while they wait, or up to WAIT_SECONDS later: they go.
const SAME_GOAL_TILES := 6.0
## Hit this short a time ago: nobody waits under fire, nor for somebody who is.
const HIT_SECONDS := 3.0
## Siege stays so far behind the men this near to it, and slows down for that.
const SIEGE_BEHIND_TILES := 2.0
const SIEGE_NEAR_TILES := 10.0
const SIEGE_SLOW := 0.5

const SECTION := "march"

## What the match server says about yours: {"who": Vector2i, "at": game seconds}.
static var _told: Dictionary = {}
## Where somebody waits or waited lately: {"owner", "goal", "since", "at": game
## seconds of the first and the last look at them}.
static var _waits: Array[Dictionary] = []

var _members: Dictionary = {}
var _released: bool = false
var _scan_frame: int = -1
var _cached_speed: float = 0.0
var _wary: bool = false
## A person sent them; how many, and where to.
var _by_hand: bool = false
var _count: int = 0
var _goal: Vector2 = Vector2.ZERO
## Those ahead stop for the others.
var _gathers: bool = false
## Unit instance id -> true.
var _waiting: Dictionary = {}
## How many stop there in all, with those who are just coming up.
var _ahead: int = 0
var _slow_siege: Dictionary = {}
var _next_look: float = -INF
## Game seconds when the first of them stopped, or -1.
var _waits_since: float = -1.0


static func install(main: Node) -> void:
	main.ext.register_snapshot(SECTION, func(slot: int) -> Variant:
		var who: Vector2i = who_waits(main._player_units[slot])
		return null if who.x == 0 else [who.x, who.y], _hear)


static func _hear(data: Variant) -> void:
	if data is Array and data.size() == 2:
		_told = {"who": Vector2i(int(data[0]), int(data[1])), "at": GameManager.game_time}


## `orders` as the planner gives them, already carried out. Null for one man
## alone, and without a Warrior or Archer whom the others keep pace with, unless
## they have to wait for each other. `by_hand`: one order of a person to a place.
static func attach_group(orders: Array[Dictionary], by_hand: bool = false) -> RefCounted:
	var units: Array[UnitBase] = []
	for order: Dictionary in orders:
		var unit: UnitBase = order["unit"]
		if unit.current_state == UnitBase.State.MOVING and unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.TRADER]:
			units.append(unit)
	if units.size() < 2:
		return null
	if by_hand and _is_free_shrine(units[0]):
		return null
	var march: RefCounted = load("res://scripts/main/attack_march_cohesion.gd").new()
	if by_hand:
		march._plan(units)
	if not march._gathers and not units.any(_sets_pace):
		return null
	for unit: UnitBase in units:
		unit.detach_attack_march()
		march._attach(unit)
	return march


## Of your own soldiers, also where the match server moves them.
static func who_waits_now(main: Node) -> Vector2i:
	if _is_hit_in_view(main):
		return Vector2i.ZERO
	if not NetworkSession.is_client():
		return who_waits(main._player_units[0])
	return _told["who"] if not _told.is_empty() and absf(GameManager.game_time - float(_told["at"])) < LOOK_SECONDS else Vector2i.ZERO


## While you watch your soldiers being hit nobody says that somebody waits: it would sound
## as if those did.
static func _is_hit_in_view(main: Node) -> bool:
	var viewport: Viewport = main.get_viewport()
	var view: Rect2 = viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
	return main._player_units[0].any(func(unit: Variant) -> bool:
		return main._is_live_owned_fighter(unit) and unit.get_seconds_since_hit() <= HIT_SECONDS and view.has_point(unit.global_position))


## Hit a moment ago, or within reach of a building that shoots at him.
static func is_under_fire(unit: UnitBase) -> bool:
	return unit.is_hit_within(HIT_SECONDS) or UnitBattleSense._shooter_over(unit, unit.global_position) != null


## How many of `units` wait for how many others, as soon as the first of them
## stands: (0, 0) when nobody does.
static func who_waits(units: Array) -> Vector2i:
	for unit: Variant in units:
		if is_instance_valid(unit) and unit is UnitBase and unit.get_attack_march() != null:
			var waiting: Vector2i = unit.get_attack_march()._waiting_now()
			if waiting.x > 0:
				return waiting
	return Vector2i.ZERO


## He stands before the goal until the others are near.
static func is_waiting(unit: UnitBase) -> bool:
	var march: RefCounted = unit.get_attack_march()
	return march != null and not march._released and march._waiting.has(unit.get_instance_id())


static func _sets_pace(unit: UnitBase) -> bool:
	return unit.unit_type in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER]


static func _is_soldier(unit: UnitBase) -> bool:
	return unit.damage > 0.0 and unit.attack_move


func _attach(unit: UnitBase) -> void:
	_members[unit.get_instance_id()] = weakref(unit)
	unit.set_attack_march(self)


func detach(unit: UnitBase) -> void:
	_members.erase(unit.get_instance_id())
	_waiting.erase(unit.get_instance_id())
	# A retasked slow member must not cap the survivors for the rest of this
	# frame. Other callers share the scan until the frame or membership changes.
	_scan_frame = -1
	if _members.size() < 2:
		release()


func release() -> void:
	_released = true
	_members.clear()
	_waiting.clear()
	_cached_speed = 0.0


## One of them sees an enemy: nobody marches for so long.
func enemy_seen(seconds: float) -> void:
	for entry: WeakRef in _members.values():
		var unit: UnitBase = entry.get_ref() as UnitBase
		if is_instance_valid(unit):
			unit._march_from = maxf(unit._march_from, unit._simulation_elapsed_seconds + seconds)
	_scan_frame = -1
	_waiting.clear()


func get_speed_cap(unit: UnitBase) -> float:
	if _released or not _members.has(unit.get_instance_id()):
		return 0.0
	var frame: int = Engine.get_process_frames()
	if _scan_frame != frame:
		_scan_frame = frame
		_scan_members()
	if _released or not _members.has(unit.get_instance_id()):
		return 0.0
	var cap: float = _cached_speed * (1.0 if _wary else float(Marching.PACE[UnitData.UnitType.INFANTRY]))
	return cap * SIEGE_SLOW if is_finite(cap) and _slow_siege.has(unit.get_instance_id()) else cap


func _scan_members() -> void:
	_cached_speed = INF
	_wary = false
	for id: int in _members.keys():
		var unit: UnitBase = (_members[id] as WeakRef).get_ref() as UnitBase
		if not is_instance_valid(unit) or unit.current_state != UnitBase.State.MOVING or unit.get_attack_march() != self:
			_members.erase(id)
			continue
		_wary = _wary or unit._simulation_elapsed_seconds < unit._march_from
		if _sets_pace(unit):
			_cached_speed = minf(_cached_speed, unit.speed)
	if _cached_speed == INF and not _gathers:
		release()


# --- Arriving together ---

## He stands here until the others are nearer. Asked whenever he would walk on.
func holds(unit: UnitBase) -> bool:
	if not _by_hand or _released:
		return false
	var now: float = GameManager.game_time
	if now >= _next_look or _next_look - now > LOOK_SECONDS:
		_next_look = now + LOOK_SECONDS
		_look(now)
	return _waiting.has(unit.get_instance_id())


func _plan(units: Array[UnitBase]) -> void:
	var soldiers: Array[UnitBase] = units.filter(_is_soldier)
	if soldiers.size() < 2:
		return
	_by_hand = true
	_count = soldiers.size()
	_goal = soldiers[0].move_target
	var owner: int = soldiers[0].player_owner
	var insists: bool = false
	for wait: Dictionary in _waits:
		var ago: float = absf(GameManager.game_time - float(wait["at"]))
		if wait["owner"] != owner or ago > WAIT_SECONDS:
			continue
		insists = insists or _tiles(wait["goal"], _goal) <= SAME_GOAL_TILES
		# A new place beside the old one is still the same wait.
		if ago <= LOOK_SECONDS * 2.0 and _tiles(wait["goal"], _goal) <= WAIT_TILES:
			_waits_since = float(wait["since"])
	var ways: Array[float] = []
	for unit: UnitBase in soldiers:
		ways.append(way_left(unit))
	var is_among_them: bool = soldiers.any(func(unit: UnitBase) -> bool: return _tiles(unit.global_position, _goal) <= AMONG_TILES)
	_gathers = not insists and not is_among_them and ways.max() - ways.min() > AHEAD_TILES and not _is_home(soldiers[0])


func _look(now: float) -> void:
	_scan_members()
	_waiting.clear()
	_slow_siege.clear()
	var ways: Dictionary[UnitBase, float] = {}
	for entry: WeakRef in _members.values():
		var unit: UnitBase = entry.get_ref() as UnitBase
		if _is_soldier(unit):
			ways[unit] = way_left(unit)
	_keep_siege_behind(ways)
	for unit: UnitBase in ways.keys():
		if is_under_fire(unit):
			ways.erase(unit)
	if not _gathers or _wary:
		return
	if _waits_since >= 0.0 and now - _waits_since > WAIT_SECONDS:
		_gathers = false
		return
	var far: Array[float] = ways.values()
	far.sort()
	far.reverse()
	# Who has arrived or fallen since is no longer on the way: a third of all who
	# were sent may be behind.
	@warning_ignore("integer_division")
	var last: int = _count / 3
	if last >= far.size():
		return
	var ahead: Array[UnitBase] = ways.keys().filter(func(unit: UnitBase) -> bool: return ways[unit] < far[last] - AHEAD_TILES and _followers(unit, ways) > last)
	var first: Array[UnitBase] = ahead.filter(func(unit: UnitBase) -> bool: return ways[unit] <= WAIT_TILES)
	if first.is_empty():
		return
	if _is_site_free(_site_at(_goal), first[0]):
		return
	if _is_fought_over(first[0]) or _is_site_in_need(first[0].player_owner):
		_gathers = false
		return
	for unit: UnitBase in ahead:
		if unit in first or ways[unit] <= WAIT_TILES + PACK_TILES and first.any(func(man: UnitBase) -> bool: return _tiles(man.global_position, unit.global_position) <= PACK_TILES):
			_waiting[unit.get_instance_id()] = true
	_ahead = ahead.size()
	if _waits_since < 0.0:
		_waits_since = now
	_note_wait(first[0].player_owner, now)


## Those who come after him from his side of the goal.
func _followers(unit: UnitBase, ways: Dictionary[UnitBase, float]) -> int:
	var side: Vector2 = _on_ground(unit.global_position - _goal)
	return ways.keys().filter(func(other: UnitBase) -> bool:
		return ways[other] > ways[unit] + AHEAD_TILES and side.dot(_on_ground(other.global_position - _goal)) > 0.0).size()


func _note_wait(owner: int, now: float) -> void:
	_waits = _waits.filter(func(wait: Dictionary) -> bool:
		return absf(now - float(wait["at"])) <= WAIT_SECONDS and not (wait["owner"] == owner and wait["goal"] == _goal))
	_waits.append({"owner": owner, "goal": _goal, "since": _waits_since, "at": now})


## Beside each piece of Siege half the men have less to go than it.
func _keep_siege_behind(ways: Dictionary[UnitBase, float]) -> void:
	for siege: UnitBase in ways:
		if siege.unit_type != UnitData.UnitType.SIEGE:
			continue
		var men: Array[float] = []
		for unit: UnitBase in ways:
			if unit.unit_type != UnitData.UnitType.SIEGE and _tiles(unit.global_position, siege.global_position) <= SIEGE_NEAR_TILES:
				men.append(ways[unit])
		men.sort()
		@warning_ignore("integer_division")
		if not men.is_empty() and ways[siege] < men[men.size() / 2] + SIEGE_BEHIND_TILES:
			_slow_siege[siege.get_instance_id()] = true


func _waiting_now() -> Vector2i:
	if _waiting.is_empty() or _released:
		return Vector2i.ZERO
	var soldiers: int = _members.values().filter(func(entry: WeakRef) -> bool:
		var unit: UnitBase = entry.get_ref() as UnitBase
		return is_instance_valid(unit) and _is_soldier(unit) and not is_under_fire(unit)).size()
	var ahead: int = clampi(_ahead, _waiting.size(), maxi(_waiting.size(), soldiers - 1))
	return Vector2i(ahead, maxi(1, soldiers - ahead))


## Tiles on the ground he still has to go.
static func way_left(unit: UnitBase) -> float:
	var way: float = 0.0
	var at: Vector2 = unit.global_position
	for index: int in range(unit.path_index, unit.path.size()):
		way += _tiles(at, unit.path[index])
		at = unit.path[index]
	return way + _tiles(at, unit.move_target)


static func _on_ground(step: Vector2) -> Vector2:
	return step / Vector2(MapData.TILE_WIDTH, MapData.TILE_HEIGHT)


static func _tiles(from: Vector2, to: Vector2) -> float:
	return UnitBattleSense.tiles_on_ground(to - from)


func _is_home(unit: UnitBase) -> bool:
	return unit.get_tree().get_nodes_in_group("buildings").any(func(node: Node) -> bool:
		var town := node as BuildingBase
		return town != null and town.player_owner == unit.player_owner and town.building_type == BuildingData.BuildingType.TOWN_CENTER \
			and town.state == BuildingBase.State.ACTIVE and _tiles(town.global_position, _goal) <= TOWN_TILES)


## A friend strikes there, or enemies he can see are at the goal and so is somebody
## or something of his side: help is wanted there now.
func _is_fought_over(unit: UnitBase) -> bool:
	var units: Array[Node] = unit.get_tree().get_nodes_in_group("units")
	if units.any(func(node: Node) -> bool:
		var friend := node as UnitBase
		return friend != null and friend.player_owner == unit.player_owner and friend.current_state == UnitBase.State.ATTACKING and friend.damage > 0.0 and friend.unit_type != UnitData.UnitType.VILLAGER and _tiles(friend.global_position, _goal) <= FIGHT_TILES):
		return true
	return units.any(func(node: Node) -> bool:
		var enemy := node as UnitBase
		return enemy != null and Marching.is_threat(enemy, unit.player_owner) and _tiles(enemy.global_position, _goal) <= FIGHT_TILES and unit._can_track_entity(enemy)) \
		and (units + unit.get_tree().get_nodes_in_group("buildings")).any(func(node: Node) -> bool:
			var mine: bool = node is BuildingBase and node.state != BuildingBase.State.DESTROYED or node is UnitBase and node.current_state != UnitBase.State.DEAD and node.unit_type != UnitData.UnitType.SCOUT
			return mine and node.player_owner == unit.player_owner and _tiles(node.global_position, _goal) <= FIGHT_TILES)


## The shrine or the Sacred Site they were sent to, or null.
static func _site_at(goal: Vector2) -> Node2D:
	for site: Node in Engine.get_main_loop().get_nodes_in_group("shrines") + Engine.get_main_loop().get_nodes_in_group("sacred_sites"):
		if site.global_position.distance_to(goal) <= site.get_capture_radius_world():
			return site as Node2D
	return null


## `unit` sees no enemy soldier near it. The Sacred Site while the enemy has it is not free
## before one sees it: there he keeps his men.
static func _is_site_free(site: Node2D, unit: UnitBase) -> bool:
	if site == null:
		return false
	var map: Node2D = unit._get_navigation_map()
	if site.is_in_group("sacred_sites") and site.owning_player == 1 - unit.player_owner \
			and not map.is_tile_visible_to_player(map.world_to_tile(site.global_position), unit.player_owner):
		return false
	return not unit.get_tree().get_nodes_in_group("units").any(func(node: Node) -> bool:
		var enemy := node as UnitBase
		return enemy != null and enemy.unit_type != UnitData.UnitType.SCOUT and Marching.is_threat(enemy, unit.player_owner) \
			and _tiles(enemy.global_position, site.global_position) <= FIGHT_TILES and unit._can_track_entity(enemy))


static func _is_free_shrine(unit: UnitBase) -> bool:
	var site: Node2D = _site_at(unit.move_target)
	return site != null and site.is_in_group("shrines") and _is_site_free(site, unit)


## They were sent to a shrine or the Sacred Site that the enemy is taking from
## them, or where he wins in a moment.
func _is_site_in_need(owner: int) -> bool:
	var site: Node2D = _site_at(_goal)
	if site == null:
		return false
	var status: Dictionary = site.get_status()
	return status["owner"] == owner and status["phase"] in ["contested", "neutralizing"] \
		or status["owner"] == 1 - owner and status["clock_ticking"] and status["remaining"] <= LAST_SECONDS
