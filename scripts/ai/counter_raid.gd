extends RefCounted
## While the player's army is away from his town a few Riders of a named rival
## (Medium and Hard) go round a free corner of the map to his villagers. They
## hunt who works without arrows over him, set a House, a Farm or a Camp on fire,
## ride on to the next place, leave as soon as more come than they can beat, and
## go home round a corner as well. They do so while his army stands in the
## rival's town, and while he holds the Sacred Site. Where they look: what the
## rival has seen, and where his own people work on his side of the map, for both
## sides have the same woods and mines. The members are `ai._raid_units`.

enum Leg { NONE, OUT, THERE, BACK }

## The first one sets off at this second, and the next so long after the last.
const FROM: Dictionary = {AIController.Difficulty.MEDIUM: 95.0, AIController.Difficulty.HARD: 65.0}
const EVERY: Dictionary = {AIController.Difficulty.MEDIUM: 100.0, AIController.Difficulty.HARD: 75.0}
## So long the first one waits for more Riders, then two are enough, or Warriors go.
const WAIT_SECONDS: Dictionary = {AIController.Difficulty.MEDIUM: 20.0, AIController.Difficulty.HARD: 15.0}
const MOST: int = 4
const LEAST: int = 2
const SHARE: float = 1.0 / 3.0
## Before he sets off he trains Riders, and those he has stay with him.
const AHEAD_SECONDS: float = 25.0
## They met too many before they did any harm: they try the other side.
const AGAIN_SECONDS: float = 15.0
const FIT: float = 0.8

## Who stands this near to the player's town is at home. Of the others he has to
## have seen most, and lately.
const HOME_WAY: float = 1000.0
const LATELY: float = 30.0
const MOST_AWAY: float = 0.5
## With this share of their own strength against them they turn round. Before they
## did any harm they try so many other places first.
const TOO_STRONG: float = 1.0
const SEES: float = 340.0
const MOST_DODGES: int = 2
## So many soldiers seen just now this near are a guard: they leave the town alone.
const GUARD: int = 5
const GUARD_WAY: float = 700.0
const GUARD_SECONDS: float = 10.0
## They stay so long, and they are never longer on the way out or back.
const STAY_SECONDS: float = 40.0
const LONGEST_WAY: float = 120.0
const LONGEST_BACK: float = 70.0
const REACHED: float = 170.0
const MOST_STARTS: int = 4

## Tiles from the corner of the map, the first where one can stand. On River Crossings
## the first ones lie in the water: the crossing there is deeper.
const CORNERS: Array[int] = [8, 10, 12, 15, 18, 21, 24, 27, 30]
const CORNER_WATCHED: float = 700.0
## What a place is worth. World units of way cost WAY_COST each.
const VALUE_VILLAGER: float = 700.0
const VALUE_BUILDING: float = 450.0
const VALUE_GUESS: float = 300.0
const VALUE_HAND: float = 40.0
const MOST_HANDS: int = 5
const WAY_COST: float = 0.15
const SAME_PLACE: float = 240.0
const OLD_COST: float = 3.0
const MINE_WAY: float = 420.0
## Beside arrows they pass this far away.
const PASS_ARROWS: float = 240.0

var leg: Leg = Leg.NONE
var goal: Vector2 = Vector2.INF
var corner: Vector2 = Vector2.INF
var side: int = 0
var due: float = -INF
var set_off_at: float = -INF
var there_since: float = INF
var back_since: float = INF
var struck: bool = false
var visited: Array = []
## So often they set off again for the same place.
var starts: int = 0
var dodges: int = 0
## Riders who wait for the next one.
var kept: Array = []
var ai: AIController


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	return FROM.has(ai.difficulty) and ai._raiders.enabled() and ai._plan.is_active()


func is_on() -> bool:
	return leg != Leg.NONE and not ai._raid_units.is_empty()


## Once per decision, while nobody is out. True: he sends no other raid now.
func tick() -> bool:
	leg = Leg.NONE
	kept.clear()
	if not enabled() or not _is_soon() or size() < LEAST or not is_town_open() or not can_spare_them():
		return false
	var riders: Array = _free(UnitData.UnitType.CAVALRY)
	kept = riders.filter(_is_home).slice(0, size())
	if ai._game_time < _due():
		return true
	var waited: bool = ai._game_time >= _due() + (0.0 if is_finite(set_off_at) else float(WAIT_SECONDS[ai.difficulty]))
	if kept.size() >= (LEAST if waited else size()):
		return _set_off(kept.duplicate())
	if waited and riders.size() < LEAST:
		# On foot nobody comes past the player's army.
		var men: Array = _free(UnitData.UnitType.INFANTRY).filter(func(unit: UnitBase) -> bool: return _is_home(unit) and ai._war.known_near(unit.global_position, SEES, LATELY) <= 0.0).slice(0, size())
		return men.size() >= LEAST and _set_off(men)
	return true


## About a third of his men.
func size() -> int:
	return clampi(roundi(ai._get_fighting_units().size() * SHARE), 0, MOST)


## The next Riders are for this.
func wants_riders() -> bool:
	return enabled() and leg == Leg.NONE and _is_soon() and size() >= LEAST and is_town_open() and can_spare_them() and _free(UnitData.UnitType.CAVALRY).size() + ai._count_queued_unit(UnitData.UnitType.CAVALRY) < size()


func keeps(unit: UnitBase) -> bool:
	return unit in kept


## As far as he knows most of the player's soldiers are away from their town, and
## fewer are at home than the party can beat.
func is_town_open() -> bool:
	var town: Vector2 = player_town()
	var at_home: float = 0.0
	var away: float = 0.0
	for entry: Array in ai._war.known.values():
		if (entry[1] as Vector2).distance_to(town) <= HOME_WAY:
			at_home += float(entry[0])
		elif ai._game_time - float(entry[2]) <= LATELY:
			away += float(entry[0])
	if at_home > ai._war.WARRIOR_STRENGTH * size() * TOO_STRONG:
		return false
	return ai._war._is_site_held() or away > 0.0 and away >= ai._war.known_strength() * MOST_AWAY


## On Hard nobody leaves a fight for his own town: those who stay have to be a match
## for whoever he saw on his side of the map lately.
func can_spare_them() -> bool:
	return ai.difficulty != AIController.Difficulty.HARD \
		or ai._stand.own_strength() - ai._war.WARRIOR_STRENGTH * size() >= ai._war.known_near(ai._base_position, ai._stand.COMING_WAY, LATELY)


func player_town() -> Vector2:
	return ai._tile_to_world(ai._get_symmetric_enemy_spawn_tile())


func _due() -> float:
	return maxf(due, float(FROM[ai.difficulty]))


func _is_soon() -> bool:
	return ai._game_time >= _due() - AHEAD_SECONDS


func _free(kind: int) -> Array:
	return ai._war._at_home().filter(func(unit: UnitBase) -> bool:
		return unit.unit_type == kind and unit.hp >= unit.max_hp * FIT and not ai._healing_ids.has(unit.get_instance_id()) and (kind == UnitData.UnitType.CAVALRY or unit.current_state != UnitBase.State.ATTACKING))


## From anywhere else the way to a corner leads through the middle of the map.
func _is_home(unit: UnitBase) -> bool:
	return unit.global_position.distance_to(ai._base_position) <= ai._war.NEAR_HOME


# --- On the way ------------------------------------------------------------------

func _set_off(men: Array) -> bool:
	visited.clear()
	var strength: float = ai._evaluate_units_strength(men)
	var best: Dictionary = {}
	for which: int in [side, 1 - side]:
		var by: Vector2 = corner_place(which)
		var place: Dictionary = _best_place(by, strength)
		if place.is_empty():
			continue
		var score: float = float(place.score) - (1000.0 if ai._war.known_near(by, CORNER_WATCHED, LATELY) > strength * TOO_STRONG else 0.0)
		if best.is_empty() or score > float(best.score) + 150.0:
			best = {"score": score, "position": place.position, "corner": by, "side": which}
	if best.is_empty():
		return false
	ai._raid_units = men
	kept.clear()
	leg = Leg.OUT
	goal = best.position
	corner = best.corner
	side = 1 - int(best.side)
	set_off_at = ai._game_time
	due = set_off_at + float(EVERY[ai.difficulty])
	there_since = INF
	back_since = INF
	struck = false
	starts = 0
	dodges = 0
	_send(corner)
	ai.ai_attack_launched.emit(ai._raid_units, goal)
	ai._last_strategy_decision = "counter_raid"
	return true


## Once per decision, while they are out.
func lead() -> void:
	var here: Vector2 = ai._average_node_position(ai._raid_units)
	struck = struck or ai._raiders.has_struck()
	if leg == Leg.BACK:
		_go_back(here)
		return
	# On his own side the player's army is what they ride away from.
	var beaten: bool = _is_past_middle(here) and ai._raiders._is_beaten(TOO_STRONG, SEES)
	if _is_guarded(here):
		_turn_back(here)
		return
	if beaten and not struck and dodges < MOST_DODGES:
		dodges += 1
		leg = Leg.THERE
		_ride_on(here)
		return
	if beaten or ai._game_time - (there_since if there_since < INF else set_off_at) > (STAY_SECONDS if there_since < INF else LONGEST_WAY):
		_turn_back(here)
		return
	if leg == Leg.OUT:
		if here.distance_to(corner) > REACHED and not _sees_prey(here):
			_send(corner)
			return
		leg = Leg.THERE
		_ride_to(here, goal)
	if ai._raiders.hunt():
		if struck or here.distance_to(goal) <= REACHED:
			there_since = minf(there_since, ai._game_time)
		return
	if here.distance_to(goal) > REACHED and starts < MOST_STARTS:
		starts += 1  # They were busy on the way, or went round arrows.
		_ride_to(here, goal)
		return
	there_since = minf(there_since, ai._game_time)
	_ride_on(here)


## To the next place, or home.
func _ride_on(here: Vector2) -> void:
	visited.append(goal)
	visited.append(here)
	var next: Dictionary = _best_place(here, ai._evaluate_units_strength(ai._raid_units))
	if next.is_empty():
		_turn_back(here)
		return
	goal = next.position
	starts = 0
	_ride_to(here, goal)


## Somebody of the player's works in the open where they ride by.
func _sees_prey(here: Vector2) -> bool:
	return _is_past_middle(here) and not ai._raiders._prey().is_empty()


func _is_guarded(here: Vector2) -> bool:
	return _is_past_middle(here) and ai._war.known.values().filter(func(entry: Array) -> bool:
		return ai._game_time - float(entry[2]) <= GUARD_SECONDS and (entry[1] as Vector2).distance_to(here) <= GUARD_WAY).size() >= GUARD


func _is_past_middle(here: Vector2) -> bool:
	return here.distance_to(player_town()) < here.distance_to(ai._base_position)


func _turn_back(here: Vector2) -> void:
	leg = Leg.BACK
	back_since = ai._game_time
	if not struck:
		due = minf(due, ai._game_time + AGAIN_SECONDS)
	# The nearer corner, unless soldiers stand there.
	var by: Array = [corner_place(0), corner_place(1)]
	by.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.distance_to(here) + ai._war.known_near(a, CORNER_WATCHED, LATELY) < b.distance_to(here) + ai._war.known_near(b, CORNER_WATCHED, LATELY))
	corner = by[0]
	for unit: UnitBase in ai._raid_units:
		unit.command_move(corner)
	ai._last_strategy_decision = "raid_retreat"


## Once they are round the corner they are ordinary soldiers on their way home.
func _go_back(here: Vector2) -> void:
	if here.distance_to(corner) > REACHED and ai._game_time - back_since <= LONGEST_BACK:
		_send(corner)
		return
	_send(ai._muster.home_point())
	ai._raid_units.clear()
	leg = Leg.NONE


func _send(place: Vector2) -> void:
	for unit: UnitBase in ai._raid_units:
		if unit.current_state != UnitBase.State.MOVING or unit.attack_move or unit.move_target.distance_to(place) > REACHED:
			unit.command_move(place)


## Not under the arrows that stand between.
func _ride_to(here: Vector2, place: Vector2) -> void:
	for from: Vector2 in ai._raiders._arrows():
		var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(from, here, place)
		if nearest.distance_to(from) < ai._raiders.ARROW_RADIUS and nearest.distance_to(place) > 1.0 and nearest.distance_to(here) > 1.0:
			var aside: Vector2 = (nearest - from).normalized() if nearest.distance_to(from) > 1.0 else (place - here).orthogonal().normalized()
			var by: Vector2 = from + aside * PASS_ARROWS
			if ai.game_map.is_world_point_walkable(by):
				_send(by)
				return
	_send(place)


# --- Where to ----------------------------------------------------------------------

## A free corner of the map: neither town is near it.
func corner_place(which: int) -> Vector2:
	for depth: int in CORNERS:
		var tile: Vector2i = Vector2i(depth, depth) if which == 0 else Vector2i(MapData.MAP_WIDTH - 1 - depth, MapData.MAP_HEIGHT - 1 - depth)
		if ai.game_map.is_tile_walkable(tile):
			return ai._tile_to_world(tile)
	return ai._tile_to_world(Vector2i(MapData.MAP_WIDTH, MapData.MAP_HEIGHT) / 2)


func _best_place(from: Vector2, strength: float) -> Dictionary:
	var arrows: Array[Vector2] = ai._raiders._arrows()
	var best: Dictionary = {}
	for place: Dictionary in _places():
		var at: Vector2 = place.position
		if ai._raiders._is_under(at, arrows) or visited.any(func(old: Vector2) -> bool: return old.distance_to(at) < SAME_PLACE) or ai._war.known_near(at, SEES, LATELY) > strength * TOO_STRONG:
			continue
		var score: float = float(place.value) - from.distance_to(at) * WAY_COST
		if best.is_empty() or score > float(best.score):
			best = {"position": at, "score": score}
	return best


## Seen, or guessed from where his own people work.
func _places() -> Array:
	var places: Array = []
	for entry: Dictionary in ai._raid_answer.seen_open.values():
		if _is_past_middle(entry.position):
			places.append({"position": entry.position, "value": VALUE_BUILDING if entry.building else VALUE_VILLAGER - (ai._game_time - float(entry.time)) * OLD_COST})
	var hands: Array[Vector2] = _mirrored_mines()
	for villager: UnitBase in ai._get_villagers():
		if villager is Villager and villager.get_economy_task() in ["food", "wood", "gold"]:
			var tile: Vector2i = ai._world_to_tile(villager.global_position)
			hands.append(ai._tile_to_world(Vector2i(tile.y, tile.x)))
	for place: Vector2 in hands:
		if _is_past_middle(place):
			places.append({"position": place, "value": VALUE_GUESS + VALUE_HAND * mini(MOST_HANDS, hands.filter(func(other: Vector2) -> bool: return other.distance_to(place) <= SAME_PLACE).size())})
	return places


## The nearest wood and gold on each side of his own town, as they lie beside the other.
func _mirrored_mines() -> Array[Vector2]:
	var places: Array[Vector2] = []
	for kind: String in ["wood", "gold"]:
		for way: Vector2 in [Vector2.UP, Vector2.DOWN]:
			var node: Node2D = ai.game_map.get_nearest_resource_node(kind, ai._base_position + way * MINE_WAY, ai.player_id)
			if node != null:
				var tile: Vector2i = ai._world_to_tile(node.global_position)
				places.append(ai._tile_to_world(Vector2i(tile.y, tile.x)))
	return places


func capture() -> Dictionary:
	return {"leg": leg, "goal": goal, "corner": corner, "side": side, "due": due, "set_off_at": set_off_at, "there_since": there_since, "back_since": back_since, "struck": struck, "visited": visited.duplicate()}


## After the raiders, who bring the party.
func restore(saved: Dictionary) -> void:
	leg = clampi(int(saved.get("leg", Leg.NONE)), 0, Leg.size() - 1) as Leg
	goal = saved.get("goal", Vector2.INF)
	corner = saved.get("corner", Vector2.INF)
	side = int(saved.get("side", 0))
	due = float(saved.get("due", -INF))
	set_off_at = float(saved.get("set_off_at", -INF))
	there_since = float(saved.get("there_since", INF))
	back_since = float(saved.get("back_since", INF))
	struck = bool(saved.get("struck", false))
	visited = saved.get("visited", [])
