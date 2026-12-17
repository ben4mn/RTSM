extends RefCounted
## Optional match lessons and receipt-based human telemetry. No resources, units,
## damage, orders or visibility are changed by this observer.

const CAPTURE_LESSON_SECONDS := 10.0

var active: bool = false
var lesson: String = "army"
var paid_army: int = 0
var first_army_seconds: float = -1.0
var paid_roles: Dictionary = {}
var army_losses: int = 0
var worker_losses: int = 0
var army_replacements: int = 0
var worker_replacements: int = 0
var retreats_completed: int = 0
var objective_contests: int = 0
var objective_captures: int = 0
var deposits: Dictionary = {"food": 0, "wood": 0, "gold": 0}
var visible_enemy_roles: Dictionary = {}
var _recent_damage: Dictionary = {}
var _retreat_orders: Dictionary = {}
var _paid_unit_ids: Dictionary = {}
var _contesting: bool = false
var _counter_demonstrated: bool = false
var _injured_army: bool = false
var _fall_back_demonstrated: bool = false
var _capture_lesson_started := -1.0
var _guard_lesson_until := -1.0


func start() -> void:
	active = true


func stop() -> void:
	active = false
	_capture_lesson_started = -1.0
	_guard_lesson_until = -1.0


func _is_fighter(unit_type: int) -> bool:
	return unit_type != UnitData.UnitType.VILLAGER and int(UnitData.UNITS.get(unit_type, {}).get("damage", 0)) > 0


func observe_training(unit: UnitBase, elapsed: float) -> void:
	if unit.unit_type == UnitData.UnitType.VILLAGER:
		if worker_replacements < worker_losses:
			worker_replacements += 1
		return
	if not _is_fighter(unit.unit_type):
		return  # A paid Scout is reconnaissance, not a fighting army.
	paid_army += 1
	_paid_unit_ids[unit.get_instance_id()] = unit.unit_type
	paid_roles[unit.unit_type] = int(paid_roles.get(unit.unit_type, 0)) + 1
	if first_army_seconds < 0.0:
		first_army_seconds = elapsed
	if army_replacements < army_losses:
		army_replacements += 1


func observe_loss(unit: UnitBase) -> void:
	if unit.unit_type == UnitData.UnitType.VILLAGER:
		worker_losses += 1
	elif _is_fighter(unit.unit_type):
		army_losses += 1
	_recent_damage.erase(unit.get_instance_id())
	_retreat_orders.erase(unit.get_instance_id())
	_paid_unit_ids.erase(unit.get_instance_id())


func observe_damage(unit: UnitBase, elapsed: float) -> void:
	_recent_damage[unit.get_instance_id()] = elapsed


func observe_deposit(resource: String, amount: int) -> void:
	deposits[resource] = int(deposits.get(resource, 0)) + amount


# Knowing the More action is independent of surviving the trip. Only the
# existing damage, threat and arrival receipts count towards the debrief.
func observe_fall_back() -> void:
	_fall_back_demonstrated = true


func observe_retreat_order(unit: UnitBase, destination: Vector2, elapsed: float, visible_enemies: Array) -> void:
	if unit.unit_type == UnitData.UnitType.VILLAGER or unit.unit_type == UnitData.UnitType.SCOUT:
		return
	var id: int = unit.get_instance_id()
	if elapsed - float(_recent_damage.get(id, -1000.0)) > 15.0:
		return
	var nearest_enemy: UnitBase = null
	var nearest_distance: float = INF
	for node in visible_enemies:
		if not is_instance_valid(node) or not node is UnitBase or node.current_state == UnitBase.State.DEAD:
			continue
		var distance: float = unit.global_position.distance_to(node.global_position)
		if distance < nearest_distance:
			nearest_enemy = node
			nearest_distance = distance
	if nearest_enemy == null or destination.distance_to(nearest_enemy.global_position) < nearest_distance + 48.0:
		return
	_retreat_orders[id] = {"unit": weakref(unit), "start": unit.global_position, "destination": destination, "time": elapsed}


func observe_state(units: Array, enemies: Array, buildings: Array, site: Node2D, elapsed: float, controls: Dictionary = {}) -> Dictionary:
	visible_enemy_roles.clear()
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy is UnitBase and enemy.current_state != UnitBase.State.DEAD:
			visible_enemy_roles[enemy.unit_type] = true
	_injured_army = false
	var living_paid_roles: Dictionary = {}
	for unit in units:
		if not is_instance_valid(unit) or not unit is UnitBase or unit.current_state == UnitBase.State.DEAD:
			continue
		var id: int = unit.get_instance_id()
		if _paid_unit_ids.has(id):
			living_paid_roles[unit.unit_type] = true
		if _is_fighter(unit.unit_type):
			_injured_army = _injured_army or (unit.hp < unit.max_hp * 0.7 and elapsed - float(_recent_damage.get(id, -1000.0)) <= 15.0)
	for role: int in living_paid_roles:
		for enemy_role: int in visible_enemy_roles:
			if float(UnitData.COUNTER_BONUSES.get(role, {}).get(enemy_role, 1.0)) > 1.0:
				_counter_demonstrated = true
	# Two living, paid core roles also demonstrate the mix before a first fight.
	var core_roles: int = 0
	for role: int in living_paid_roles:
		if role in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]:
			core_roles += 1
	_counter_demonstrated = _counter_demonstrated or core_roles >= 2
	for id: int in _retreat_orders.keys():
		var receipt: Dictionary = _retreat_orders[id]
		var unit: UnitBase = receipt["unit"].get_ref() as UnitBase
		if unit == null or unit.current_state == UnitBase.State.DEAD or elapsed - float(receipt["time"]) > 30.0:
			_retreat_orders.erase(id)
			continue
		if unit.global_position.distance_to(receipt["destination"]) <= 40.0 and unit.global_position.distance_to(receipt["start"]) >= 48.0 and unit.current_state != UnitBase.State.ATTACKING:
			retreats_completed += 1
			_retreat_orders.erase(id)
	var status: Dictionary = site.get_status() if is_instance_valid(site) else {}
	var human_in_ring := false
	var attacking_town := false
	var approaching := false
	var has_fighters := false
	if is_instance_valid(site):
		var radius: float = site.get_capture_radius_world()
		for unit in units:
			if not is_instance_valid(unit) or not unit is UnitBase or unit.current_state == UnitBase.State.DEAD:
				continue
			if unit.global_position.distance_to(site.global_position) <= radius:
				human_in_ring = true
			if not active or unit.current_state == UnitBase.State.GARRISONED or not _is_fighter(unit.unit_type):
				continue
			has_fighters = true
			if unit.current_state == UnitBase.State.MOVING and unit.move_target.distance_to(site.global_position) <= radius:
				approaching = true
			if not attacking_town and unit.current_state == UnitBase.State.ATTACKING:
				attacking_town = _attacking_visible_town(unit)
	var contesting: bool = human_in_ring and str(status.get("phase", "")) == "contested"
	if contesting and not _contesting:
		objective_contests += 1
	_contesting = contesting
	var phase := str(status.get("phase", "neutral"))
	var earning_gold := phase == "waiting" and int(status.get("owner", -1)) == 0
	if not earning_gold:
		_capture_lesson_started = -1.0
	var guidance := _choose_lesson(buildings, status, attacking_town)
	if not active or lesson != "objective":
		return guidance
	# Leave the Town Center's health bar clear during a push. Urgent lessons
	# and rival claims still take priority. No Skip or completion is recorded.
	if attacking_town and int(status.get("owner", -1)) != 1 and phase in ["neutral", "holding", "waiting", "unguarded"]:
		guidance.text = ""
	elif earning_gold:
		# Game time stops during pause. Repeated refreshes and other lessons
		# must not restart the same capture notice or dismiss Lessons.
		if _capture_lesson_started < 0.0:
			_capture_lesson_started = elapsed
		elif elapsed - _capture_lesson_started >= CAPTURE_LESSON_SECONDS:
			guidance.text = ""
	elif _guard_lesson_finished(status, elapsed):
		guidance.text = ""
	elif phase == "neutral":
		if controls.get("blocked", false):
			guidance.text = ""
		elif not has_fighters:
			guidance.text = "Sacred · Tap Army to recruit a fighter."
			guidance.focus = "military_button"
		elif approaching and not controls.get("offered", false):
			guidance.text = _objective_text(status, "Heading to the ring.")
		else:
			guidance.text = _objective_text(status, _sacred_route(status, controls))
			if not controls.get("selected", false):
				guidance.focus = "military_button"
	return guidance


# Teach the guard rule once. Count progress already earned if Lessons starts
# mid-hold. Drains and reclaims must never extend this deadline.
func _guard_lesson_finished(status: Dictionary, elapsed: float) -> bool:
	if status.get("owner") != 0 or status.get("match_mode") != SkirmishData.MatchMode.STANDARD:
		return false
	var phase: String = status.get("phase", "")
	# A contest can briefly pass through a full capture bar before scoring resumes.
	if phase != "holding" and not (phase == "capturing" and float(status.get("capture_progress", 0.0)) >= 1.0):
		return false
	if _guard_lesson_until < 0.0:
		var held := float(status.total) - float(status.remaining)
		if held <= 0.0:
			return false
		_guard_lesson_until = elapsed + maxf(0.0, CAPTURE_LESSON_SECONDS - held)
	return elapsed >= _guard_lesson_until


func _attacking_visible_town(unit: UnitBase) -> bool:
	var town := unit.attack_building_target
	if not is_instance_valid(town) or not town.is_visible_in_tree() or not unit._is_valid_building_target(town):
		return false
	if town.player_owner != 1 or town.building_type != BuildingData.BuildingType.TOWN_CENTER:
		return false
	# ATTACKING also covers the approach. Match the weapon reach used by UnitBase.
	return unit._get_building_attack_distance(town) <= unit.attack_range + 24.0 \
		and town.get_viewport_rect().intersects(town.get_canvas_transform() * town.get_visual_bounds(false))


func observe_capture(player_id: int) -> void:
	if player_id == 0:
		objective_captures += 1


# A queue changes the instruction, but only a completed recruit earns credit.
func _replacement_queued(buildings: Array, worker: bool) -> bool:
	for building in buildings:
		if not is_instance_valid(building) or building.state != BuildingBase.State.ACTIVE:
			continue
		var production := building.get_production_queue() as ProductionQueue
		if not production:
			continue
		for role: int in production.queue:
			if (worker and role == UnitData.UnitType.VILLAGER) or (not worker and _is_fighter(role)):
				return true
	return false


func _choose_lesson(buildings: Array, site_status: Dictionary, attacking_town: bool = false) -> Dictionary:
	var focus: String = ""
	var building_type: int = -1
	var unit_type: int = -1
	var text: String = ""
	# Teach each replacement once. The debrief still counts every loss and birth.
	if worker_losses > 0 and worker_replacements == 0:
		lesson = "recovery"
		if _replacement_queued(buildings, true):
			text = "Recover · Villager queued. Let training finish."
		else:
			text = "Recover · Tap Home, then train one Villager."
			unit_type = UnitData.UnitType.VILLAGER
	elif _injured_army and not _fall_back_demonstrated and retreats_completed == 0 and not attacking_town:
		lesson = "retreat"
		text = "Retreat · Select hurt fighters. Double-tap safe ground."
		for building in buildings:
			if is_instance_valid(building) and building.building_type == BuildingData.BuildingType.TOWN_CENTER \
					and building.state == BuildingBase.State.ACTIVE and building.hp > 0:
				text = "Retreat · Select fighters. In More, tap Fall back to town. Or double-tap safe ground."
				break
	elif paid_army == 0:
		lesson = "army"
		building_type = BuildingData.BuildingType.BARRACKS
		unit_type = UnitData.UnitType.INFANTRY
		text = "Army · Gather Food + Wood. Build a Barracks, then recruit a Warrior."
		for building in buildings:
			if is_instance_valid(building) and building.building_type == building_type and building.state != BuildingBase.State.DESTROYED:
				text = "Army · Finish your Barracks, then recruit a paid Warrior."
				if building.state == BuildingBase.State.ACTIVE:
					text = "Army · Select Barracks, then Warrior. Queued troops must finish training."
				break
	elif army_losses > 0 and army_replacements == 0:
		lesson = "recovery"
		if _replacement_queued(buildings, false):
			text = "Recover · Fighter queued. Watch the Sacred clock."
		else:
			text = "Recover · Hold Army to open the panel. Tap Recruit, then one fighter."
	elif not _counter_demonstrated:
		lesson = "counters"
		unit_type = _recommended_counter()
		building_type = _producer_for(unit_type)
		if unit_type >= 0:
			text = "Counters · Enemy %s: recruit %s at %s." % [UnitData.get_unit_name(_countered_role(unit_type), 1), UnitData.get_unit_name(unit_type, 0), BuildingData.get_building_name(building_type)]
		else:
			building_type = BuildingData.BuildingType.ARCHERY_RANGE
			unit_type = UnitData.UnitType.ARCHER
			var ranged_name: String = UnitData.get_unit_name(unit_type, 0) + "s"
			text = "Counters · Add %s at an Archery Range. They beat Warriors; Warriors beat cavalry." % ranged_name
	else:
		lesson = "objective"
		text = _objective_text(site_status)
	return {"text": text, "focus": focus, "building_type": building_type, "unit_type": unit_type, "lesson": lesson}


func _sacred_route(status: Dictionary, controls: Dictionary) -> String:
	if controls.get("offered", false):
		return "Tap March to enter the ring."
	var locator := "View Sacred" if float(status.get("wake_remaining", 0.0)) > 0.0 else "Sacred Site"
	var first := "" if controls.get("selected", false) else "Army, "
	var destination := "March" if controls.get("slot", true) else "the ring"
	return "Tap %s%s, then %s." % [first, locator, destination]


# A claimant is already listed as owner. Only a captured site can score.
# Leave the live countdown to the Sacred clock so the lesson stays still.
func _objective_text(status: Dictionary, route: String = "") -> String:
	var phase := str(status.get("phase", "neutral"))
	var owner := int(status.get("owner", -1))
	var ours := owner == 0
	var mode := int(status.get("match_mode", SkirmishData.MatchMode.STANDARD))
	var race := mode == SkirmishData.MatchMode.QUICK_CONTROL
	var total := float(status.get("total", SkirmishData.get_sacred_target(mode)))
	var target := _clock(total)
	if phase == "neutral" and owner == -1:
		if route.is_empty():
			route = _sacred_route(status, {})
		var timing := "Bank %s to win." % target if race else "Hold for %s." % target
		if not race and float(status.get("wake_remaining", 0.0)) > 0.0:
			timing = "Hold from %s." % _clock(SkirmishData.get_sacred_wake_seconds(mode))
		return "Sacred · %s %s" % [route, timing]
	if phase == "neutralizing" and ours:
		return "Sacred · Losing the site. Send fighters back into the ring."
	if not race and (phase == "waiting" or float(status.get("wake_remaining", 0.0)) > 0.0):
		var wake := _clock(SkirmishData.get_sacred_wake_seconds(mode))
		if phase == "waiting" and ours:
			return "Sacred captured! You earn gold now.\nAt %s, guard it with a fighter for %s to win." % [wake, target]
		if phase == "contested":
			return "Sacred · Drive enemies out. Hold time starts at %s." % wake
		if phase == "capturing" and ours:
			return "Sacred · Stay in the ring. Hold time starts at %s." % wake
		return "Sacred · Enter the ring to contest. Hold time starts at %s." % wake

	var draining := bool(status.get("draining", false))
	if phase == "contested":
		if race:
			return "Sacred · Contest pauses scoring. Drive enemies out."
		if draining:
			return "Sacred · Your progress is draining. Drive enemies out." if ours else "Sacred · Their progress is draining. Stay in the ring."
		return "Sacred · Contested. Drive enemies out of the ring."
	if phase == "unguarded" and ours:
		return "Sacred · Progress is draining. Send a fighter into the ring." if draining else "Sacred · Send a fighter into the ring to start the clock."
	if phase == "holding" and ours:
		if bool(status.get("clock_ticking", false)) or float(status.get("remaining", total)) < total:
			return "Sacred · You bank time even if you leave." if race else "Keep a fighter in the ring or lose time."
		if race:
			return "Sacred · Bank %s across captures. You can leave the ring." % target
		return "Sacred · Hold for %s. Keep a fighter in the ring." % target
	if phase == "capturing" and ours:
		return "Sacred · Keep troops in the ring to finish capturing."
	if owner == 1:
		return "Sacred · Send fighters into the ring to contest."
	return "Sacred · Send fighters into the ring."


func _clock(seconds: float) -> String:
	var whole := ceili(seconds)
	return "%d:%02d" % [int(whole / 60.0), whole % 60]


func _recommended_counter() -> int:
	for role: int in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]:
		if visible_enemy_roles.has(_countered_role(role)):
			return role
	return -1


func _countered_role(role: int) -> int:
	match role:
		UnitData.UnitType.INFANTRY: return UnitData.UnitType.CAVALRY
		UnitData.UnitType.ARCHER: return UnitData.UnitType.INFANTRY
		UnitData.UnitType.CAVALRY: return UnitData.UnitType.ARCHER
	return -1


func _producer_for(role: int) -> int:
	match role:
		UnitData.UnitType.ARCHER: return BuildingData.BuildingType.ARCHERY_RANGE
		UnitData.UnitType.CAVALRY: return BuildingData.BuildingType.STABLE
	return BuildingData.BuildingType.BARRACKS


func get_summary() -> Dictionary:
	return {"active": active, "lesson": lesson, "paid_army": paid_army, "first_army_seconds": first_army_seconds, "paid_roles": paid_roles.duplicate(), "army_losses": army_losses, "worker_losses": worker_losses, "army_replacements": army_replacements, "worker_replacements": worker_replacements, "retreats_completed": retreats_completed, "objective_contests": objective_contests, "objective_captures": objective_captures, "counter_demonstrated": _counter_demonstrated, "deposits": deposits.duplicate()}
