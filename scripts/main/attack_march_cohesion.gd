extends RefCounted
## Everybody sent on one march. Nobody walks faster than the slowest Warrior or
## Archer among them, whatever way they take and wherever they start, until one
## of them fights or no Warrior and Archer is on the way any more. Siege slows
## nobody. Units own this token; it owns only weak references.

var _members: Dictionary = {}
var _released: bool = false
var _scan_frame: int = -1
var _cached_speed: float = 0.0


## `orders` as the planner gives them, already carried out. Null when nobody
## would outrun the others.
static func attach_group(orders: Array[Dictionary]) -> RefCounted:
	var units: Array[UnitBase] = []
	for order: Dictionary in orders:
		var unit: UnitBase = order["unit"]
		if unit.current_state == UnitBase.State.MOVING and unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.TRADER]:
			units.append(unit)
	var walkers: Array = units.filter(_sets_pace)
	var pace: float = walkers.reduce(func(slowest: float, unit: UnitBase) -> float: return minf(slowest, unit.speed), INF)
	if not units.any(func(unit: UnitBase) -> bool: return unit.speed > pace + 0.1):
		return null
	var march: RefCounted = load("res://scripts/main/attack_march_cohesion.gd").new()
	for unit: UnitBase in units:
		unit.detach_attack_march()
		march._attach(unit)
	return march


static func _sets_pace(unit: UnitBase) -> bool:
	return unit.unit_type in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER]


func _attach(unit: UnitBase) -> void:
	_members[unit.get_instance_id()] = weakref(unit)
	unit.set_attack_march(self)


func detach(unit: UnitBase) -> void:
	_members.erase(unit.get_instance_id())
	# A retasked slow member must not cap the survivors for the rest of this
	# frame. Other callers share the scan until the frame or membership changes.
	_scan_frame = -1
	if _members.size() < 2:
		release()


func release() -> void:
	_released = true
	_members.clear()
	_cached_speed = 0.0


func get_speed_cap(unit: UnitBase) -> float:
	if _released or not _members.has(unit.get_instance_id()):
		return 0.0
	var frame: int = Engine.get_process_frames()
	if _scan_frame != frame:
		_scan_frame = frame
		_scan_members()
	return _cached_speed if not _released and _members.has(unit.get_instance_id()) else 0.0


func _scan_members() -> void:
	_cached_speed = INF
	for id: int in _members.keys():
		var unit: UnitBase = (_members[id] as WeakRef).get_ref() as UnitBase
		if not is_instance_valid(unit) or unit.current_state != UnitBase.State.MOVING or unit.get_attack_march() != self:
			_members.erase(id)
		elif _sets_pace(unit):
			_cached_speed = minf(_cached_speed, unit.speed)
	if _cached_speed == INF:
		release()
