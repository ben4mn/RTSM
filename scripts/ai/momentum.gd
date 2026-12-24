extends RefCounted
## After a big fight (Medium and Hard, full-size armies). The side that lost it
## stops sending men out one by one: it gathers under its Town Center until it
## has an army again. The side that won it does not stand around either: with
## everything it has it goes for the Town Center. Both judge the enemy only by
## what they saw.

## What was seen counts for this long.
const MEMORY_SECONDS: float = 45.0
## Below this share of the army it saw a side has lost, above the second it comes again.
const LOST_SHARE: float = 0.6
const READY_SHARE: float = 1.0
## An army goes out only when it has at least this share of what it saw last.
const WORTH_SHARE: float = 0.95
const GAMBLE_SHARE: float = 0.75
const REST_SECONDS: float = 75.0
## After a rest it has to try something, ready or not.
const AWAKE_SECONDS: float = 45.0
## With fewer villagers than this they come first.
const FEWEST_HANDS: int = 10
## So much stronger, with at least so many men, is the time to end the match.
const FINISH_RATIO: float = 2.0
const FINISH_SOLDIERS: int = 14
const AHEAD_SOLDIERS: int = 8
## Fresh soldiers follow the army to the Town Center in groups of this size.
const FOLLOW_GROUP: int = 6

var ai: AIController
var seen_strength: float = 0.0
var seen_at: float = -INF
var rest_until: float = -INF
## The army it has to stand up to when it comes back.
var wanted_strength: float = 0.0
var finishing: bool = false


func _init(controller: AIController) -> void:
	ai = controller


## Once per decision.
func tick() -> void:
	var now: float = ai._game_time
	var visible: float = ai._evaluate_units_strength(ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool: return enemy.unit_type != UnitData.UnitType.VILLAGER))
	if visible > 0.0 and (visible >= seen_strength or now - seen_at > MEMORY_SECONDS):
		seen_strength = visible
		seen_at = now
	var own: float = ai._evaluate_units_strength(ai._get_fighting_units())
	if is_recovering():
		if own >= wanted_strength * READY_SHARE:
			rest_until = now
	elif _knows() and now >= rest_until + AWAKE_SECONDS and own < seen_strength * LOST_SHARE:
		rest_until = now + REST_SECONDS
		wanted_strength = seen_strength
	# Nobody in sight any more changes nothing.
	if not _enabled() or not ai._may_assault_town_centers() or ai._get_fighting_units().size() < FINISH_SOLDIERS:
		finishing = false
	elif _knows():
		finishing = own >= seen_strength * FINISH_RATIO
	elif town_center().get("node") != null:
		# It looks at their Town Center, and no soldier has come for a long time.
		finishing = true


## The army left a fight it was losing against so much.
func rest(against: float, seconds: float = REST_SECONDS) -> void:
	rest_until = maxf(rest_until, ai._game_time + seconds)
	wanted_strength = maxf(against, seen_strength if _knows() else 0.0)


## While it recovers every resource goes to soldiers first.
func needs_soldiers() -> bool:
	return is_recovering() and ai._get_villagers().size() >= FEWEST_HANDS and ai._evaluate_units_strength(ai._get_fighting_units()) < wanted_strength


## Hard does not wait for its clocks with so many more than it saw.
func is_far_ahead(units: Array) -> bool:
	return ai.difficulty == AIController.Difficulty.HARD and units.size() >= AHEAD_SOLDIERS and _knows() and ai._evaluate_units_strength(units) >= seen_strength * FINISH_RATIO


func would_lose(units: Array) -> bool:
	# On Hard the first attack comes early, and may be a gamble.
	var gamble: bool = ai.difficulty == AIController.Difficulty.HARD and not ai._has_launched_field_attack
	return _knows() and ai._evaluate_units_strength(units) < seen_strength * (GAMBLE_SHARE if gamble else WORTH_SHARE)


func is_recovering() -> bool:
	return _enabled() and ai._game_time < rest_until


func is_finishing() -> bool:
	return finishing


## The Town Center the army goes for, empty when it knows none.
func town_center() -> Dictionary:
	for building: BuildingBase in ai._get_visible_enemy_buildings():
		if building.building_type == BuildingData.BuildingType.TOWN_CENTER:
			return {"position": building.global_position, "node": building, "source": "visible"}
	var known: Vector2 = ai._nearest_known_enemy_town_center()
	return {"position": known, "node": null, "source": "town_center_memory"} if known != Vector2(-1, -1) else {}


## While the army is at it, whoever is ready at home follows.
func send_followers(military: Array) -> void:
	var fresh: Array = military.filter(func(unit: UnitBase) -> bool: return unit not in ai._attack_wave_units and unit not in ai._muster.front and unit not in ai._shrine.units)
	if fresh.size() < FOLLOW_GROUP:
		return
	ai._issue_attack_orders(fresh, ai._attack_wave_target_position)
	ai._attack_wave_units.append_array(fresh)


## Everybody who is out alone comes home. An army on the march decides for itself.
func gather_home() -> void:
	ai._shrine.units.clear()
	ai._raid_units.clear()
	for unit: UnitBase in ai._get_fighting_units():
		if unit not in ai._objective_units:
			ai._move_to_assembly_slot(unit, ai._muster.home_point(), 130.0)
	ai._last_strategy_decision = "recover"


func _enabled() -> bool:
	return ai._muster.enabled() and not ai._uses_compact_population_policy()


func _knows() -> bool:
	return _enabled() and ai._game_time - seen_at <= MEMORY_SECONDS


func capture() -> Dictionary:
	return {"seen_strength": seen_strength, "seen_at": seen_at, "rest_until": rest_until, "wanted_strength": wanted_strength, "finishing": finishing}


func restore(saved: Dictionary) -> void:
	seen_strength = float(saved.get("seen_strength", 0.0))
	seen_at = float(saved.get("seen_at", -INF))
	rest_until = float(saved.get("rest_until", -INF))
	wanted_strength = float(saved.get("wanted_strength", 0.0))
	finishing = bool(saved.get("finishing", false))
