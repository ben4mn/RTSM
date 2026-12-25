extends RefCounted
## One decision of the rival, spread over the frames that follow the clock: a
## fixed list of steps, one per frame, always in the same order. Never by the
## wall clock, so that the same seed stays the same match. What takes long
## within a step (a walk for each of many men) waits as errands, a few per frame.
## `whole()` does all of it at once, for tests and tools.

const ERRANDS_PER_FRAME: int = 1
const WORKERS_PER_FRAME: int = 1
const SPOTS_PER_FRAME: int = 40
const ROWS_PER_FRAME: int = 20

## For tools, filled while PerfProbe is on: step -> [calls, usec, longest usec, calls over 4 ms].
static var costs: Dictionary = {}

var ai: AIController
## The step of the next frame, -1 while nothing is being decided.
var step: int = -1
## The clock ran out again before that was done.
var waiting: bool = false
## Decisions so far: what is looked up once per decision goes by it.
var decision: int = 0
## What earlier steps of this decision found out.
var soldiers_first: bool = false
var besieged: bool = false
var rebuilding: bool = false
## [unit, Callable] still to be sent.
var errands: Array = []
## What this step has looked up already. Null outside a step.
var looked: Variant = null
## A step that is not done yet runs again in the next frame.
var again: bool = false
## Places for buildings looked at during this decision, and workers who had their turn.
var spots: Dictionary = {}

var _served: Dictionary = {}
var _spent: float = 0.0
var _sliced: bool = false

var _steps: Array[Callable] = []


func _init(controller: AIController) -> void:
	ai = controller
	_steps = [_look, _remember, _judge, _train_villagers, _rebuild, _houses, _build, _hunt, _rebalance, _assign, _repair, _train_soldiers, _hire, _research, _scout, _heal, _weigh, _raid, _lead_army, _finish]


func is_busy() -> bool:
	return step >= 0 or not errands.is_empty()


## The clock ran out.
func begin() -> void:
	if is_busy():
		waiting = true
	elif ai._may_decide():
		step = 0
		_new_decision()


## Once per frame.
func advance() -> void:
	if not is_busy():
		return
	if not ai._may_decide():
		stop()
		return
	var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
	if errands.is_empty():
		_sliced = true
		_run(step)
		_sliced = false
		if not again:
			_next()
	else:
		_run_errands(ERRANDS_PER_FRAME)
	if PerfProbe.on:
		_note("frame", started)
		PerfProbe.add(&"ai.tick", started)
	if waiting and not is_busy():
		waiting = false
		begin()


func whole() -> void:
	var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
	stop()
	_new_decision()
	for index: int in _steps.size():
		_run(index)
		_run_errands(errands.size())
	if PerfProbe.on:
		_note("whole", started)
		PerfProbe.add(&"ai.tick", started)


func stop() -> void:
	step = -1
	waiting = false
	errands.clear()


func _new_decision() -> void:
	decision += 1
	spots.clear()
	_served.clear()


func _next() -> void:
	step = step + 1 if step + 1 < _steps.size() else -1
	_served.clear()


## Shares of one frame: `most` things of this kind fill it. False when it is
## full, and then the step runs again.
func has_time(most: int) -> bool:
	if not _sliced:
		return true
	if _spent >= 1.0:
		again = true
		return false
	_spent += 1.0 / most
	return true


## This worker had his turn in this step, or was asked for this kind of work.
func serve(worker: Node, kind: String = "") -> void:
	if looked != null:
		_served[[worker.get_instance_id(), kind]] = true


func is_served(worker: Node, kind: String = "") -> bool:
	return looked != null and _served.has([worker.get_instance_id(), kind])


## Somebody strikes his villagers: the army hears of it in the next frame.
func hurry() -> void:
	if not is_busy() and ai._may_decide():
		step = _steps.find(_lead_army)


## Later, when its turn comes. Without a decision going on: now.
func send(unit: UnitBase, errand: Callable) -> void:
	if looked == null:
		errand.call()
		return
	errands.append([unit, errand])


func _run_errands(most: int) -> void:
	var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
	looked = {}
	for index: int in mini(most, errands.size()):
		var errand: Array = errands.pop_front()
		if is_instance_valid(errand[0]) and (errand[0] as UnitBase).current_state != UnitBase.State.DEAD:
			(errand[1] as Callable).call()
	looked = null
	if PerfProbe.on:
		_note("errands", started)


func _run(index: int) -> void:
	var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
	if index > 0:
		ai._cleanup_references()  # Men fall between two frames.
	looked = {}
	again = false
	_spent = 0.0
	_steps[index].call()
	looked = null
	if PerfProbe.on:
		_note(_steps[index].get_method(), started)


static func _note(what: String, started: int) -> void:
	var spent: int = Time.get_ticks_usec() - started
	var row: Array = costs.get_or_add(what, [0, 0, 0, 0])
	row[0] += 1
	row[1] += spent
	row[2] = maxi(row[2], spent)
	row[3] += int(spent > 4000)


# --- The steps ---

func _look() -> void:
	ai._cleanup_references()
	ai._update_enemy_memory()


func _remember() -> void:
	ai._answer.tick()
	soldiers_first = ai._raid_answer.tick() or ai._momentum.needs_soldiers()


func _judge() -> void:
	ai._update_ai_state()
	ai._update_pressure_state()
	if ai._growth.active():
		# A named rival keeps its villagers and buildings going whatever happens;
		# only the order changes while it is in danger.
		soldiers_first = ai._growth.in_danger()
	ai._is_under_pressure = ai._is_under_pressure or soldiers_first or ai._gentle.is_gathering()
	ai._update_age_up_reserve()
	if ai._feudal_reached_at < 0.0 and GameManager.get_player_age(ai.player_id) >= 2:
		ai._feudal_reached_at = ai._game_time
	ai._prefer_town_centers = ai._compute_prefers_town_center_targets()
	# Nobody lays foundations at the feet of an army that rules the town.
	besieged = ai._is_besieged()


func _soldiers_only() -> bool:
	return soldiers_first and not ai._growth.active()


func _train_villagers() -> void:
	if _soldiers_only():
		ai._saving_for_age_up = false
		ai._check_military_production()
	else:
		ai._shrine.recruit_first_pair()
		if ai._stand.wants_soldiers_first():
			ai._check_military_production()
		elif ai._stand.is_age_in_reach():
			ai._check_age_up()
			return
		ai._check_villager_production()
		ai._check_age_up()


func _rebuild() -> void:
	rebuilding = not besieged and ai._check_rebuilding()


func _houses() -> void:
	if not rebuilding and not besieged:
		ai._check_house_need()


func _build() -> void:
	if not rebuilding and not besieged and not _soldiers_only():
		ai._check_building_construction()


func _hunt() -> void:
	ai._check_boar_hunt()  # Hard lures, Medium hunts with four, Easy skips.


## A foundation needs an idle or gathering builder: only after the buildings
## are ordered do villagers change their work.
func _rebalance() -> void:
	ai._rebalance_gathering_villagers()


func _assign() -> void:
	ai._stand.send_to_work()
	ai._stand.shift_worker()
	ai._assign_idle_villagers()


func _repair() -> void:
	ai._check_repairs()


func _train_soldiers() -> void:
	if not _soldiers_only() and not ai._stand.waits_for_upgrade():
		ai._check_military_production()


func _hire() -> void:
	if not ai._stand.waits_for_upgrade():
		ai.HIRE_HABITS.consider(ai)


func _research() -> void:
	ai._check_research()


func _scout() -> void:
	ai._check_scouting()


func _heal() -> void:
	ai._micro_damaged_units()


func _weigh() -> void:
	ai._momentum.tick()
	ai._judgement.tick()


func _raid() -> void:
	ai._raiders.tick()


func _lead_army() -> void:
	ai._check_attack_or_defend()


func _finish() -> void:
	ai._hold_off_town_centers()  # No early Town Center kills below Hard.
	ai._trace()


func capture() -> Dictionary:
	return {"step": step, "waiting": waiting, "soldiers_first": soldiers_first, "besieged": besieged, "rebuilding": rebuilding}


## Errands are not saved: whoever has not set off gets his order with the next decision.
func restore(saved: Dictionary) -> void:
	step = clampi(int(saved.get("step", -1)), -1, _steps.size() - 1)
	waiting = bool(saved.get("waiting", false))
	soldiers_first = bool(saved.get("soldiers_first", false))
	besieged = bool(saved.get("besieged", false))
	rebuilding = bool(saved.get("rebuilding", false))
