extends Node
## Who is sent when a stock is tapped: every mix of idle, building and loaded
## villagers with zero to three on each job.

const JOBS: Array[String] = ["food", "wood", "gold"]

var _failures: Array[String] = []
var _checked: int = 0


func _ready() -> void:
	for idle: int in 3:
		for food: int in 4:
			for wood: int in 4:
				for gold: int in 4:
					for builders: int in 2:
						for loads: int in 8:
							_check_mix({"idle": idle, "food": food, "wood": wood, "gold": gold, "build": builders, "moving": builders, "recovering": builders}, loads)
	_expect(_checked > 6000, "only %d mixes were checked" % _checked)
	var crowd: Array[Dictionary] = [_one("gold", false, 5.0), _one("gold", false, 6.0)]
	for index: int in 5:
		crowd.append(_one("food", true, 50.0))
	_expect(crowd[WorkerMoves.donor(crowd, "wood")]["job"] == "food", "gold has the fewest and gives one up")
	_expect(crowd[WorkerMoves.donor(crowd, "wood", {"food": 40, "gold": 700})]["job"] == "gold", "food is short and gives one up")
	_expect(crowd[WorkerMoves.donor(crowd, "wood", {"food": 400, "gold": 100})]["job"] == "food", "gold is short and gives one up")
	var last: Array[Dictionary] = [_one("gold", false, 5.0), _one("food", true, 6.0), _one("food", true, 7.0)]
	_expect(last[WorkerMoves.donor(last, "wood", {"food": 40, "gold": 700})]["job"] == "food", "the last one on gold leaves it")
	var near: Array[Dictionary] = [_one("idle", false, 90.0), _one("idle", true, 5.0), _one("idle", false, 40.0)]
	_expect(WorkerMoves.donor(near, "wood") == 2, "the nearest idle one without a load goes")
	if _failures.is_empty():
		print("[PASS] deck_town_donor: %d mixes" % _checked)
	for failure: String in _failures.slice(0, 20):
		push_error("[FAIL] deck_town_donor: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


## `loads`: bit 0, 1, 2: the first villager on food, wood, gold is free, all others there are loaded;
## without the bit nobody on that job is loaded.
func _check_mix(counts: Dictionary, loads: int) -> void:
	var workers: Array[Dictionary] = []
	for job: String in counts:
		for index: int in counts[job]:
			var bit: int = JOBS.find(job)
			workers.append(_one(job, bit >= 0 and (loads >> bit) & 1 == 1 and index > 0, 10.0 * index))
	for target: String in JOBS:
		_checked += 1
		var said: String = "%s loads %d to %s" % [counts, loads, target]
		var chosen: int = WorkerMoves.donor(workers, target)
		var givers: Array[String] = JOBS.filter(func(job: String) -> bool: return job != target and counts[job] > 1)
		if counts["idle"] > 0:
			_expect(chosen >= 0 and workers[chosen]["job"] == "idle", said + ": an idle one goes first")
		elif givers.is_empty():
			_expect(chosen == -1, said + ": the last of a job, a builder or one on his way stays")
		else:
			_expect(chosen >= 0 and workers[chosen]["job"] in givers, said + ": somebody else could go")
			if chosen >= 0:
				var most: int = givers.map(func(job: String) -> int: return counts[job]).max()
				_expect(counts[workers[chosen]["job"]] == most, said + ": not from the largest job")
				var free: bool = workers.any(func(one: Dictionary) -> bool: return one["job"] in givers and counts[one["job"]] == most and not one["heavy"])
				_expect(not workers[chosen]["heavy"] or not free, said + ": a loaded one went although another was free")


func _one(job: String, heavy: bool, distance: float) -> Dictionary:
	return {"job": job, "heavy": heavy, "distance": distance}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
