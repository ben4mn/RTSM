extends RefCounted
## What the rival does when its villagers are hit (Medium and Hard): defend the
## spot, put the next resources into soldiers, then strike something the player
## left open. It also keeps parked riders from stopping its economy for good.

## A hit spot counts as part of the base for this long.
const HIT_MEMORY_SECONDS: float = 8.0
## Hits closer together than this belong to the same raid.
const RAID_GAP_SECONDS: float = 40.0
const HIT_ENEMY_RADIUS: float = 340.0
## Soldiers come first until the army is back, but never longer than this.
const REARM_SECONDS: float = 60.0
const REARM_MIN_FIGHTERS: int = 4
## The counter-strike leaves once home is clear, or at STRIKE_ANYWAY_SECONDS
## while the raiders are still there.
const STRIKE_FIRST_SECONDS: float = 8.0
const STRIKE_ANYWAY_SECONDS: float = 40.0
const STRIKE_LAST_SECONDS: float = 120.0
const STRIKE_MIN: int = 4
const STRIKE_MAX: int = 8
## Targets nearer than this to a known Town Center or tower are not open.
const OPEN_DISTANCE: float = 330.0
## A raid rides closer in, up to the arrows.
const RAID_DISTANCE: float = 200.0
const SEEN_WORKER_SECONDS: float = 120.0
const OPEN_VALUE: Dictionary = {BuildingData.BuildingType.TRADE_POST: 700.0, BuildingData.BuildingType.RESOURCE_CAMP: 600.0}
const OPEN_VALUE_WORKER: float = 500.0
## To a raid people come first.
const RAID_VALUE_WORKER: float = 700.0
## With soldiers this near nobody is an easy prey.
const COMPANY_RADIUS: float = 260.0
## Only for raids: what pays when it burns.
const LOOT_VALUE: Dictionary = {BuildingData.BuildingType.HOUSE: 550.0, BuildingData.BuildingType.FARM: 550.0}

## Villagers stay under the bell this long, then those with safe work leave.
const BELL_PATIENCE_SECONDS: float = 20.0
const BELL_FORGET_SECONDS: float = 45.0
const BELL_RELEASES_PER_DECISION: int = 4
## One or two riders without company are chased off by villagers.
const LONE_RAIDERS: int = 2
const MILITIA_PER_RAIDER: int = 5
const MILITIA_RADIUS: float = 360.0
const MILITIA_MIN_HP_SHARE: float = 0.6
const MILITIA_QUIT_HP_SHARE: float = 0.35
## Soldiers at home hold at the Town Center while the raiders are this much stronger.
const HOLD_RATIO: float = 1.2
const BEHIND_RADIUS: float = 260.0

var ai: AIController
var raid_started: float = -INF
var last_hit: float = -INF
var army_before: int = 0
var rearming: bool = false
var answered: bool = true
var striking: bool = false
var hit_spots: Array[Dictionary] = []  # {"position", "time"}
var seen_open: Dictionary = {}  # instance id -> {"position", "time", "value", "building"}
var militia: Array = []
var bell_since: float = -INF
var bell_last: float = -INF


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	return ai._muster.enabled()


func watch(unit: Node) -> void:
	if unit is Villager and not unit.damage_received.is_connected(_on_villager_hit):
		unit.damage_received.connect(_on_villager_hit)


func _on_villager_hit(villager: UnitBase, _hp_loss: float) -> void:
	if not enabled() or (villager as Villager).wildlife_hit or _raiders_near(villager.global_position).is_empty():
		return
	var now: float = ai._game_time
	hit_spots.append({"position": villager.global_position, "time": now})
	if hit_spots.size() > 6:
		hit_spots.pop_front()
	var fresh: bool = now - last_hit > RAID_GAP_SECONDS
	last_hit = now
	if fresh:
		raid_started = now
		answered = false
		army_before = ai._get_fighting_units().size()
		# Do not wait for the next decision to turn the soldiers around.
		ai._thinking.hurry()


func _raiders_near(position: Vector2) -> Array:
	return ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy.damage > 0.0 and (enemy.unit_type != UnitData.UnitType.VILLAGER or enemy.current_state == UnitBase.State.ATTACKING) and enemy.global_position.distance_to(position) <= HIT_ENEMY_RADIUS)


## Places where villagers were just hit, defended like a building.
func anchors() -> Array[Vector2]:
	var result: Array[Vector2] = []
	for spot: Dictionary in hit_spots:
		if ai._game_time - float(spot.time) <= HIT_MEMORY_SECONDS:
			result.append(spot.position)
	return result


## Once per decision, before the economy spends anything. True while soldiers
## have the first call on every resource.
func tick() -> bool:
	rearming = false
	if not enabled():
		return false
	if striking and not ai._attack_in_progress:
		striking = false
	_remember_open_targets()
	_tick_militia()
	_tick_bell()
	if ai._game_time - raid_started > REARM_SECONDS or ai._get_building_count(BuildingData.BuildingType.BARRACKS) == 0:
		return false
	rearming = ai._get_fighting_units().size() + ai._count_queued_military_units() - ai._count_queued_unit(UnitData.UnitType.SCOUT) < maxi(REARM_MIN_FIGHTERS, army_before)
	return rearming


# --- Counter-strike -----------------------------------------------------------

## Sends the strike when it is due. `threats` are the raiders still at home.
func try_strike(threats: Array) -> bool:
	var since: float = ai._game_time - raid_started
	if answered or not enabled() or since < STRIKE_FIRST_SECONDS or ai._momentum.is_recovering():
		return false
	if since > STRIKE_LAST_SECONDS or (ai._attack_in_progress and not ai._muster.is_gathering()):
		answered = true  # Too late, or a bigger attack is already the answer.
		return false
	if ai._attack_in_progress or (not threats.is_empty() and since < STRIKE_ANYWAY_SECONDS):
		return false
	if ai._game_time < float(ai._plan.value("strikes_from", 0.0)):
		return false  # A builder keeps its soldiers together until the big army goes.
	var party: Array = ai._get_fighting_units().filter(func(unit: UnitBase) -> bool:
		return unit.unit_type != UnitData.UnitType.SIEGE and unit.hp >= unit.max_hp * 0.5 and unit not in ai._objective_units and unit not in ai._raid_units and unit not in ai._shrine.units)
	if party.size() < STRIKE_MIN:
		return false
	# Raiders who can be beaten at home are beaten first.
	if not threats.is_empty() and ai._evaluate_units_strength(party) > ai._evaluate_units_strength(threats) * 1.2 and since < STRIKE_ANYWAY_SECONDS * 1.5:
		return false
	var goal: Dictionary = find_open_target()
	if goal.is_empty():
		return false
	party.sort_custom(func(a: UnitBase, b: UnitBase) -> bool:
		return a.speed > b.speed if not is_equal_approx(a.speed, b.speed) else a.hp > b.hp)
	party = party.slice(0, STRIKE_MAX)
	# The strike is not the first real attack: that one keeps its own size.
	var launched_before: bool = ai._has_launched_field_attack
	if not ai._muster.begin(party, goal.position, goal.node):
		return false
	ai._has_launched_field_attack = launched_before
	answered = true
	striking = true
	ai._last_strategy_decision = "counter_strike"
	return true


func _remember_open_targets() -> void:
	for id: Variant in seen_open.keys():
		var entry: Dictionary = seen_open[id]
		var expired: bool = not bool(entry.building) and ai._game_time - float(entry.time) > SEEN_WORKER_SECONDS
		if expired or (ai._game_time > float(entry.time) and ai._is_tile_currently_visible(ai._world_to_tile(entry.position))):
			seen_open.erase(id)  # Forgotten, or looked at again: rewritten below if it still stands.
	for enemy: UnitBase in ai._get_visible_enemies():
		if enemy.unit_type == UnitData.UnitType.VILLAGER:
			seen_open[enemy.get_instance_id()] = {"position": enemy.global_position, "time": ai._game_time, "value": OPEN_VALUE_WORKER, "building": false}
	for building: BuildingBase in ai._get_visible_enemy_buildings():
		var value: float = OPEN_VALUE.get(building.building_type, LOOT_VALUE.get(building.building_type, 0.0))
		if value > 0.0 and not BuildingFire.is_burning(building):
			seen_open[building.get_instance_id()] = {"position": building.global_position, "time": ai._game_time, "value": value, "building": true, "loot": building.building_type in LOOT_VALUE}


## The best place the player left open, from what this rival has seen. With
## nothing seen, the mirror image of its own camps: both sides start with the
## same woods and mines. When all of it is guarded: the least bad place, or {}
## for a raid, which then stays with the army.
func find_open_target(raid: bool = false) -> Dictionary:
	var guarded: Array[Vector2] = [ai._tile_to_world(ai._get_symmetric_enemy_spawn_tile())]
	guarded.append_array(ai._enemy_town_centers.values())
	for building: BuildingBase in ai._get_visible_enemy_buildings():
		if building.tower_attack_damage > 0:
			guarded.append(building.global_position)
	var distance: float = RAID_DISTANCE if raid else OPEN_DISTANCE
	var best: Dictionary = {}
	var best_score: float = -INF
	for id: int in seen_open:
		var entry: Dictionary = seen_open[id]
		if entry.get("loot", false) and not raid:
			continue
		var value: float = RAID_VALUE_WORKER if raid and not entry.building else float(entry.value)
		var score: float = value - (entry.position as Vector2).distance_to(ai._base_position) * 0.1 - (ai._game_time - float(entry.time)) * (0.5 if entry.building else 3.0)
		if _is_guarded(entry.position, guarded, distance) or raid and _has_company(entry.position):
			score -= 2000.0
		if score > best_score:
			var node: Node2D = instance_from_id(id) as Node2D
			best_score = score
			best = {"position": entry.position, "node": node if ai._is_enemy_currently_visible(node) else null}
	if best_score > -1000.0:
		return best
	for camp: BuildingBase in ai._get_buildings_of_type(BuildingData.BuildingType.RESOURCE_CAMP):
		var tile: Vector2i = ai._world_to_tile(camp.global_position)
		var mirrored: Vector2 = ai._tile_to_world(Vector2i(tile.y, tile.x))
		if not _is_guarded(mirrored, guarded, distance) and mirrored.distance_to(guarded[0]) < camp.global_position.distance_to(guarded[0]):
			return {"position": mirrored, "node": null}
	if raid:
		return {}
	return best if not best.is_empty() else {"position": guarded[0], "node": null}


func _is_guarded(position: Vector2, guarded: Array[Vector2], distance: float) -> bool:
	return guarded.any(func(anchor: Vector2) -> bool: return anchor.distance_to(position) < distance)


## Soldiers in sight stand beside this place.
func _has_company(position: Vector2) -> bool:
	return ai._get_visible_enemies().any(func(enemy: UnitBase) -> bool:
		return enemy.unit_type in RallyMode.SOLDIERS and enemy.global_position.distance_to(position) <= COMPANY_RADIUS)


# --- Villagers under a raid -----------------------------------------------------

## Several villagers turn on one or two lone riders. True when they do, so the
## bell can stay silent.
func raise_militia(threats: Array, defenders: Array) -> bool:
	if not enabled() or threats.is_empty() or threats.size() > LONE_RAIDERS:
		return false
	for threat: UnitBase in threats:
		if threat.unit_type == UnitData.UnitType.SIEGE:
			return false
	var center: Vector2 = ai._average_node_position(threats)
	var near_soldiers: Array = defenders.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(center) <= MILITIA_RADIUS)
	if ai._evaluate_units_strength(near_soldiers) >= ai._evaluate_units_strength(threats):
		return false
	var wanted: int = MILITIA_PER_RAIDER * threats.size()
	var hands: Array = _get_militia()
	var candidates: Array = ai._get_villagers().filter(func(villager: UnitBase) -> bool:
		return villager not in hands and villager.hp >= villager.max_hp * MILITIA_MIN_HP_SHARE and villager.global_position.distance_to(center) <= MILITIA_RADIUS)
	candidates.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(center) < b.global_position.distance_squared_to(center))
	candidates = candidates.slice(0, maxi(0, wanted - hands.size()))
	if hands.size() + candidates.size() < MILITIA_PER_RAIDER:
		return not hands.is_empty()  # Too few to win: better to run.
	for villager: UnitBase in candidates:
		militia.append(villager)
	for villager: UnitBase in hands + candidates:
		var raider: UnitBase = threats[militia.find(villager) % threats.size()]
		if villager.current_state != UnitBase.State.ATTACKING or villager.attack_target != raider:
			villager.command_attack(raider)
	return true


func _get_militia() -> Array:
	militia = militia.filter(func(villager: Variant) -> bool: return ai._is_live_tree_node(villager) and (villager as UnitBase).current_state != UnitBase.State.DEAD)
	return militia


func _tick_militia() -> void:
	if _get_militia().is_empty():
		return
	var raiders: Array = ai._find_defense_threats()
	var over: bool = raiders.is_empty() or raiders.size() > LONE_RAIDERS
	for villager: UnitBase in militia.duplicate():
		if over or villager.hp < villager.max_hp * MILITIA_QUIT_HP_SHARE or villager.current_state != UnitBase.State.ATTACKING:
			militia.erase(villager)
			if villager.current_state == UnitBase.State.ATTACKING:
				villager.command_stop()  # Idle hands get work, or run, in this same decision.


## Riders parked beside a shelter keep its bell ringing. After a while the
## villagers who can reach safe work go back to it.
func _tick_bell() -> void:
	if ai._stand.enabled():
		return  # Stand.send_to_work
	var now: float = ai._game_time
	for entry: Variant in ai._get_buildings_of_type(BuildingData.BuildingType.TOWN_CENTER) + ai._get_buildings_of_type(BuildingData.BuildingType.WATCH_TOWER):
		var town_center: BuildingBase = entry as BuildingBase
		if not is_instance_valid(town_center) or not town_center.bell_active:
			continue
		if now - bell_last > BELL_FORGET_SECONDS:
			bell_since = now
		bell_last = now
		if now - bell_since >= BELL_PATIENCE_SECONDS:
			_release_to_safe_work(town_center)


## False once villagers have waited out the bell: ringing it again would only
## call them off the safe work they found.
func may_ring() -> bool:
	return not enabled() or ai._game_time - bell_last > BELL_FORGET_SECONDS or ai._game_time - bell_since < BELL_PATIENCE_SECONDS


func _release_to_safe_work(town_center: BuildingBase) -> void:
	var released: int = 0
	for unit: UnitBase in Garrison.garrisoned_units(town_center):
		if released >= BELL_RELEASES_PER_DECISION:
			return
		var villager: Villager = unit as Villager
		if villager == null:
			continue
		Garrison.eject(town_center, villager, false)
		if not _send_to_safe_work(villager):
			Garrison.enter(town_center, villager)
			return  # The next one would find the same.
		released += 1


func _send_to_safe_work(villager: Villager) -> bool:
	var threats: Array[Node2D] = villager._get_visible_recovery_threats()
	for kind: String in ai._get_economy_resource_priority(ResourceManager.get_all_resources(ai.player_id)):
		var resource: Node2D = ai._find_resource_for_villager(kind, villager)
		if resource == null or villager._position_is_threatened(resource.global_position, threats):
			continue
		var route: PackedVector2Array = ai.game_map.get_navigation_world_path(villager.global_position, resource.global_position, 40.0)
		# The first steps lead past the raiders whichever way he goes.
		if route.is_empty() or villager._route_is_threatened(route.slice(mini(4, route.size() - 1)), threats):
			continue
		if ai._assign_villager_to_resource(villager, resource):
			return true
	return false


## Outnumbered soldiers stand together at the Town Center until there are
## enough of them, instead of walking into the raiders one at a time.
## Soldiers close behind the first ones count too: `threats` are only those who
## already stand near a building.
func should_hold(threats: Array, defenders: Array) -> bool:
	if not enabled() or defenders.is_empty() or ai._town_center_count <= 0:
		return false
	var coming: Array = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy in threats or (enemy.damage > 0.0 and enemy.unit_type != UnitData.UnitType.VILLAGER and threats.any(func(threat: UnitBase) -> bool: return enemy.global_position.distance_to(threat.global_position) <= BEHIND_RADIUS)))
	return ai._evaluate_units_strength(coming) > HOLD_RATIO * ai._evaluate_units_strength(defenders)


func capture() -> Dictionary:
	return {"raid_started": raid_started, "last_hit": last_hit, "army_before": army_before, "answered": answered, "striking": striking, "hit_spots": hit_spots.duplicate(true),
		"seen_open": seen_open.duplicate(true), "militia": _get_militia().duplicate(), "bell_since": bell_since, "bell_last": bell_last}


func restore(saved: Dictionary) -> void:
	raid_started = float(saved.get("raid_started", -INF))
	last_hit = float(saved.get("last_hit", -INF))
	army_before = int(saved.get("army_before", 0))
	answered = bool(saved.get("answered", true))
	striking = bool(saved.get("striking", false))
	hit_spots.assign(saved.get("hit_spots", []))
	seen_open = saved.get("seen_open", {})
	militia = (saved.get("militia", []) as Array).filter(func(villager: Variant) -> bool: return is_instance_valid(villager))
	bell_since = float(saved.get("bell_since", -INF))
	bell_last = float(saved.get("bell_last", -INF))
