class_name FirstVisit
extends RefCounted
## The first fight of the guided match on Easy: two men of the rival walk to the
## shrine the player goes to, stop short of it, and come in one after the other
## once his three have stood there for a while. Three who stand still win it.
## GuidedStart leads it. The members are `ai._raid_units`, which the rest of the
## rival leaves alone and the save keeps.

const MEN := 2
## They reach the ring this long after the player's men.
const LATER_SECONDS := 12.0
## The second one is this far behind the first.
const APART_SECONDS := 3.0
## Whoever has not sent his men by then finds the two at the shrine.
const LATEST_SECONDS := 60.0
## A match that is older than this has had its first fight.
const TOO_LATE_SECONDS := 90.0
## They wait this far from the shrine, out of sight. In world units.
const WAIT_WAY := 420.0
const AT_SHRINE := 180.0
## An own soldier this near to them, and they fight him wherever that is.
const MEET_WAY := 260.0

## They have set off.
var came: bool = false
## Who fell last was one of them, and the player's men stand.
var won: bool = false
var shrine: Node2D
var main: Node
## Match time at which the player's men reached the shrine.
var _stood: float = INF
var _over: bool = false
## Who set off, the fallen too.
var _sent: Array = []


func _init(match_scene: Node) -> void:
	main = match_scene


func is_over() -> bool:
	return _over


## They are on their way or there.
func is_on() -> bool:
	return came and not _over


## They fight the player's men, or are about to.
func is_near() -> bool:
	return is_on() and _men().any(func(man: UnitBase) -> bool:
		return man.current_state == UnitBase.State.ATTACKING or _own().any(func(foe: UnitBase) -> bool: return foe.global_position.distance_to(man.global_position) <= MEET_WAY))


## The player's men have reached the shrine.
func has_stood() -> bool:
	return is_finite(_stood)


func tick() -> void:
	if _over:
		return
	var now: float = GameManager.game_time
	if main.ai_controller.difficulty != AIController.Difficulty.EASY or not came and now > TOO_LATE_SECONDS:
		_over = true
		return
	if shrine == null:
		shrine = Opening.nearest_shrine(main.game_map)
	if shrine == null:
		_over = true
	elif came:
		_lead(now)
	else:
		var goal: Node2D = _goal_of_player()
		if goal != null or now >= LATEST_SECONDS:
			shrine = goal if goal != null else shrine
			_set_off()


## The player wants no more lessons: they go back and are ordinary soldiers.
func call_off() -> void:
	if is_on():
		for man: UnitBase in _men():
			if man.current_state != UnitBase.State.ATTACKING:
				man.command_move(main.ai_controller._staging_point)
		main.ai_controller._raid_units.clear()
	_over = true


func capture() -> Dictionary:
	return {"came": came, "won": won, "over": _over, "stood": _stood if is_finite(_stood) else -1.0, "shrine": main.game_map.shrines.find(shrine)}


func restore(saved: Dictionary) -> void:
	came = bool(saved.get("came", false))
	won = bool(saved.get("won", false))
	_over = bool(saved.get("over", false))
	_stood = float(saved.get("stood", -1.0))
	if _stood < 0.0:
		_stood = INF
	var index: int = int(saved.get("shrine", -1))
	shrine = main.game_map.shrines[index] if index >= 0 and index < main.game_map.shrines.size() else null


func _set_off() -> void:
	var ai: AIController = main.ai_controller
	var men: Array = ai._get_fighting_units()
	var goal: Vector2 = shrine.global_position
	men.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(goal) < b.global_position.distance_squared_to(goal))
	came = true
	ai._raid_units = men.slice(0, MEN)
	_sent = ai._raid_units.duplicate()
	for man: UnitBase in ai._raid_units:
		man.command_move(goal)


func _lead(now: float) -> void:
	var men: Array = _men()
	var own: Array = _own()
	if _sent.is_empty():
		_sent = men.duplicate()  # They came with a save.
	if men.is_empty():
		_over = true
		# The rival may also have called them away.
		won = not own.is_empty() and _sent.all(func(man: Variant) -> bool: return not is_instance_valid(man) or man.current_state == UnitBase.State.DEAD)
		return
	var goal: Vector2 = shrine.global_position
	if not has_stood() and own.any(func(man: UnitBase) -> bool: return man.global_position.distance_to(goal) <= AT_SHRINE):
		_stood = now
	var expected: bool = has_stood() or _goal_of_player() == shrine
	for index: int in men.size():
		var man: UnitBase = men[index]
		if man.current_state == UnitBase.State.ATTACKING:
			continue
		var way: float = man.global_position.distance_to(goal)
		var near: Array = own.filter(func(foe: UnitBase) -> bool: return foe.global_position.distance_to(man.global_position) <= MEET_WAY)
		if not near.is_empty():
			if not man.attack_move:
				man.command_attack_move(near[0].global_position)
		elif way <= AT_SHRINE * 0.5:
			continue
		elif not expected or now >= _stood + LATER_SECONDS + APART_SECONDS * index - (WAIT_WAY - AT_SHRINE) / Marching.speed_of(man):
			if not man.attack_move or man.current_state == UnitBase.State.IDLE:
				man.command_attack_move(goal)
		elif way <= WAIT_WAY:
			if man.current_state != UnitBase.State.IDLE:
				man.command_stop()
		elif man.current_state == UnitBase.State.IDLE:
			man.command_move(goal)


func _men() -> Array:
	return main.ai_controller._raid_units.filter(func(man: Variant) -> bool: return is_instance_valid(man) and man.current_state != UnitBase.State.DEAD)


func _own() -> Array:
	return main._player_units[0].filter(main._is_live_owned_fighter)


## The shrine his men stand at or walk to, or null.
func _goal_of_player() -> Node2D:
	for each: Node2D in main.game_map.shrines:
		if is_goal(each):
			return each
	return null


func is_goal(each: Node2D) -> bool:
	return _own().any(func(man: UnitBase) -> bool:
		return man.global_position.distance_to(each.global_position) <= AT_SHRINE or man.current_state != UnitBase.State.IDLE and FieldOrders.tiles_between(man.move_target, each.global_position) <= GuidedStart.SHRINE_TILES)
