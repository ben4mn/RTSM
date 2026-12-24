class_name WorkerSplit
extends Node
## New villagers keep the split the player made. Births follow a standard
## split, so three villagers moved to Wood used to be made good on Food by the
## next seven births. Every villager the player moves himself now shifts that
## standard by one for the rest of the match: a tap on Wood means one more there.
## Runs on the authority only, and never for a computer player.

const STRATEGY := preload("res://scripts/managers/strategy_controller.gd")
const ORDER_UNDO := preload("res://scripts/main/worker_order_undo.gd")
const SECTION := "worker_split"
const JOBS: Array[String] = ["food", "wood", "gold"]
const LOOK_SECONDS := 1.0
const MOST := 200

var main: Node
## Per player: how many more (or fewer) than the standard he wants on each job.
var _wanted: Array[Dictionary] = [{"food": 0, "wood": 0, "gold": 0}, {"food": 0, "wood": 0, "gold": 0}]
## Villager id -> his last job, and the number of the order that put him there.
var _jobs: Dictionary = {}
var _orders: Dictionary = {}
var _wait: float = 0.0


static func install(for_main: Node) -> void:
	var split := WorkerSplit.new()
	split.name = "WorkerSplit"
	split.main = for_main
	for_main.add_child(split)
	for_main.worker_split = split
	for_main.ext.register_save(SECTION, split._capture, split._restore)


func wanted(owner: int) -> Dictionary:
	look()
	return _wanted[owner].duplicate()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = LOOK_SECONDS
		look()


## Every order of the player gives a villager another number, and Undo gives him
## the old one back. A new number and another job together are a wish. Whoever
## builds first and then goes back to his old job changes nothing.
func look() -> void:
	var jobs: Dictionary = {}
	var orders: Dictionary = {}
	for owner: int in _wanted.size():
		for unit: Variant in main._player_units[owner]:
			if not is_instance_valid(unit) or not unit is Villager or unit.current_state == UnitBase.State.DEAD:
				continue
			var id: int = unit.get_instance_id()
			var order: int = int(unit.get_meta(ORDER_UNDO.REVISION_META, 0))
			var job: String = STRATEGY._worker_source(unit)
			if job in JOBS:
				if _jobs.has(id) and _jobs[id] != job and _orders[id] != order:
					_wanted[owner][_jobs[id]] -= 1
					_wanted[owner][job] += 1
				jobs[id] = job
				orders[id] = order
			elif _jobs.has(id):
				jobs[id] = _jobs[id]
				orders[id] = _orders[id]
	_jobs = jobs
	_orders = orders


func _capture(_codec: RefCounted) -> Dictionary:
	look()
	return {"wanted": _wanted.duplicate(true)}


func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	var rows: Variant = saved.get("wanted")
	if not rows is Array or rows.size() != _wanted.size():
		return
	for owner: int in _wanted.size():
		for job: String in JOBS:
			var count: Variant = rows[owner].get(job, 0) if rows[owner] is Dictionary else 0
			_wanted[owner][job] = clampi(int(count), -MOST, MOST) if count is int or count is float else 0
