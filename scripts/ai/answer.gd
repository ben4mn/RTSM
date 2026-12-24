extends RefCounted
## What the rival trains against the army it has seen (Medium and Hard). Every
## 20 seconds it counts the soldiers it saw lately and, when most of them are of
## one kind, moves its training to the kind that beats it. The player is told.

const EVERY_SECONDS: float = 20.0
const MEMORY_SECONDS: float = 75.0
## This many soldiers seen, and this share of them of one kind, call for an answer.
const LEAST_SEEN: int = 5
const MAIN_SHARE: float = 0.5
## An answer stands at least this long, and until its kind is this rare.
const STANDS_SECONDS: float = 60.0
const GONE_SHARE: float = 0.3
## Of the new soldiers so many are the answer. Easy has none.
const SHARE: Dictionary = {AIController.Difficulty.MEDIUM: 0.5, AIController.Difficulty.HARD: 0.75}
const BEATS: Dictionary = {
	UnitData.UnitType.ARCHER: UnitData.UnitType.CAVALRY,
	UnitData.UnitType.CAVALRY: UnitData.UnitType.INFANTRY,
	UnitData.UnitType.INFANTRY: UnitData.UnitType.ARCHER,
}

## The kind it trains now, and the kind of the player it is for. -1: none.
var kind: int = -1
var against: int = -1
var ai: AIController
## Soldiers seen: instance id -> [kind, when].
var _seen: Dictionary = {}
var _next: float = 0.0
var _stands_until: float = 0.0
## Soldiers ordered since the answer began, and how many of them are the answer.
var _ordered: int = 0
var _answers: int = 0


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	return SHARE.has(ai.difficulty) and not ai._uses_compact_population_policy()


## Once per decision.
func tick() -> void:
	if not enabled():
		return
	var now: float = ai._game_time
	for enemy: UnitBase in ai._get_visible_enemies():
		if BEATS.has(enemy.unit_type):
			_seen[enemy.get_instance_id()] = [enemy.unit_type, now]
	if now < _next:
		return
	_next = now + EVERY_SECONDS
	var counts: Dictionary = {}
	var total: int = 0
	for id: int in _seen.keys():
		var entry: Array = _seen[id]
		if now - float(entry[1]) > MEMORY_SECONDS or not is_instance_id_valid(id):
			_seen.erase(id)
			continue
		counts[entry[0]] = int(counts.get(entry[0], 0)) + 1
		total += 1
	if total < LEAST_SEEN:
		return  # What it saw last still counts.
	var most: int = -1
	for seen_kind: int in counts:
		if most < 0 or int(counts[seen_kind]) > int(counts[most]):
			most = seen_kind
	if counts[most] < total * MAIN_SHARE:
		most = against if int(counts.get(against, 0)) > total * GONE_SHARE else -1
	if most == against or now < _stands_until:
		return
	_stands_until = now + STANDS_SECONDS
	against = most
	kind = int(BEATS.get(most, -1))
	_ordered = 0
	_answers = 0
	if kind >= 0:
		ai.ai_answers.emit(kind, against)


## The kinds to train, best first: the answer leads while it has less than its share.
func arrange(plan: Array) -> Array:
	if kind < 0 or not enabled() or GameManager.get_player_age(ai.player_id) < 2:
		return plan
	var rest: Array = plan.filter(func(unit_type: int) -> bool: return unit_type != kind)
	if _answers <= _ordered * float(SHARE[ai.difficulty]):
		return [kind] + rest
	return rest if not rest.is_empty() else plan


func note_order(unit_type: int) -> void:
	if kind >= 0 and BEATS.has(unit_type):
		_ordered += 1
		_answers += int(unit_type == kind)


func capture() -> Dictionary:
	return {"kind": kind, "against": against, "ordered": _ordered, "answers": _answers}


func restore(saved: Dictionary) -> void:
	kind = int(saved.get("kind", -1))
	against = int(saved.get("against", -1))
	_ordered = int(saved.get("ordered", 0))
	_answers = int(saved.get("answers", 0))
