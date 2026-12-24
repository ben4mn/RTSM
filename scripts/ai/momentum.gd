extends RefCounted
## After a big fight (Medium and Hard, full-size armies). The side that lost it
## stops sending men out one by one: it gathers under its Town Center until it
## has an army again. The side that won it does not stand around either: with
## everything it has it goes for the Town Center. Both judge the enemy only by
## what they saw.

## What was seen counts for this long.
const MEMORY_SECONDS: float = 45.0
## Below this share of the army it saw a side has lost, above the second it comes again.
const LOST_SHARE: float = 0.5
const READY_SHARE: float = 0.8
const REST_SECONDS: float = 60.0
## After a rest it has to try something, ready or not.
const AWAKE_SECONDS: float = 45.0
## So much stronger, with at least so many men, is the time to end the match.
const FINISH_RATIO: float = 2.0
const FINISH_SOLDIERS: int = 14

var ai: AIController
var seen_strength: float = 0.0
var seen_at: float = -INF
var rest_until: float = -INF
## The army it has to stand up to when it comes back.
var wanted_strength: float = 0.0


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


func is_recovering() -> bool:
	return _enabled() and ai._game_time < rest_until


func is_finishing() -> bool:
	return _knows() and ai._may_assault_town_centers() and ai._get_fighting_units().size() >= FINISH_SOLDIERS and ai._evaluate_units_strength(ai._get_fighting_units()) >= seen_strength * FINISH_RATIO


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
	return {"seen_strength": seen_strength, "seen_at": seen_at, "rest_until": rest_until, "wanted_strength": wanted_strength}


func restore(saved: Dictionary) -> void:
	seen_strength = float(saved.get("seen_strength", 0.0))
	seen_at = float(saved.get("seen_at", -INF))
	rest_until = float(saved.get("rest_until", -INF))
	wanted_strength = float(saved.get("wanted_strength", 0.0))
