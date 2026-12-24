class_name UnitBattleSense
extends RefCounted
## What a soldier works out for itself around the player's orders: whom to
## strike this swing, whom to turn to next, and which friend needs help.
## Static; the few facts it needs are plain fields on UnitBase.

## An idle soldier walks this far to join a friend who is fighting.
const HELP_RADIUS: float = 8.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
## Sent away within this many seconds of being hit: told to run.
const RUN_AFTER_HIT_SECONDS: float = 3.0
## A person's soldier who stands this close to an enemy wall, with nobody to
## fight, takes it down. Whoever waits farther off goes on waiting.
const RAZE_RADIUS: float = 6.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
## From a fallen building on to the next one: across a yard.
const NEXT_WALL_RADIUS: float = 12.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
const NEXT_WALL_SECONDS: float = 4.0
## Nobody looks for a farther wall more often than this.
const WALL_LOOK_SECONDS: float = 1.0
## Badly hurt soldiers beside their own Town Center rest instead of joining in.
const RESTING_HEALTH: float = 0.5
## A group order leaves a soldier this close (px beyond its reach) to an enemy
## it beats with that enemy.
const OWN_MATCH_REACH: float = 40.0
## Whoever ran home helps his friends again from this health on.
const HEALED_SHARE: float = 0.9
const SECTION: String = "told_to_run"
## Soldiers sent together keep their places beside each other up to this far.
const GROUP_SPREAD: float = 60.0


static func install(main: Node) -> void:
	main.ext.register_save(SECTION, _capture.bind(main), func(_saved: Dictionary, _codec: RefCounted) -> void: pass, _restore)


## A person gives this unit its orders, not the computer player.
static func is_led_by_hand(unit: UnitBase) -> bool:
	return unit.player_owner == 0 or NetworkSession.server_mode


## One tap on an enemy, for all who are picked. Should he die or get away
## before they are there, the soldiers still go: see `go_on`. Returns how many
## took the order.
static func send_at(units: Array, target: Node2D) -> int:
	var accepted: int = 0
	var sent: Array[UnitBase] = []
	var middle: Vector2 = Vector2.ZERO
	for unit: UnitBase in units:
		if target is UnitBase:
			order_attack(unit, target, units)
		elif target is BuildingBase:
			unit.command_attack_building(target)
		if unit.damage <= 0.0 or unit.current_state != UnitBase.State.ATTACKING:
			continue
		accepted += 1
		if unit.unit_type != UnitData.UnitType.VILLAGER:
			sent.append(unit)
			middle += unit.global_position
	for unit: UnitBase in sent:
		unit._ordered_id = target.get_instance_id()
		unit._ordered_place = target.global_position
		unit._ordered_offset = (unit.global_position - middle / sent.size()).limit_length(GROUP_SPREAD)
	return accepted


## Nobody left to fight here and no other order: march on to where the enemy
## the player tapped was last seen, and fight what is there.
static func go_on(unit: UnitBase) -> bool:
	var place: Vector2 = unit._ordered_place
	unit._ordered_place = Vector2.INF
	if not place.is_finite() or unit.global_position.distance_to(place) <= maxf(unit.attack_range, GROUP_SPREAD) + unit._ordered_offset.length():
		return false
	unit.command_attack_move(place + unit._ordered_offset)
	return true


## The enemy this swing should go to. Normally `wanted`; when blows already on
## their way will finish `wanted`, another enemy in reach. Null: hold the swing.
static func strike_target(unit: UnitBase, wanted: UnitBase) -> UnitBase:
	if wanted._pledged_damage < wanted.hp:
		return wanted
	return enemy_in_reach(unit)


## Best enemy the unit can hit from where it stands, leaving out the doomed.
static func enemy_in_reach(unit: UnitBase) -> UnitBase:
	return UnitAutoTargeting.best_unit(unit, unit.attack_range + 8.0, true)


## False when blows on their way already finish `target`, or for a melee
## soldier when enough friends are already hitting it.
static func has_room(unit: UnitBase, target: UnitBase) -> bool:
	if target._pledged_damage >= target.hp:
		return false
	if unit.is_ranged:
		return true
	var friends: int = 0
	for node: Node in target.get_nearby_units(HELP_RADIUS):
		var other := node as UnitBase
		if other != null and other.player_owner == unit.player_owner and other.current_state == UnitBase.State.ATTACKING and other.attack_target == target and other.global_position.distance_to(target.global_position) <= other.attack_range + 8.0:
			friends += 1
	return friends < UnitAutoTargeting.MELEE_RING


## For an idle soldier with nobody of its own to fight: the nearest enemy a
## friend here is trading blows with. A person's soldiers also turn on whoever
## strikes their villagers or walls here; the computer answers raids in its own
## way. Null: nobody.
static func enemy_of_friend(unit: UnitBase) -> UnitBase:
	if unit._told_to_run or unit.is_resting or unit.stance == UnitBase.Stance.STAND_GROUND or unit._garrison_target != null or unit.unit_type == UnitData.UnitType.SIEGE:
		return null
	if unit._index_listed and not unit._live_unit_index.other_owner_near(unit.global_position, HELP_RADIUS, unit.player_owner):
		return null
	var defends: bool = is_led_by_hand(unit)
	var best: UnitBase = null
	var best_distance: float = INF
	for node: Node in unit.get_nearby_units(HELP_RADIUS):
		var other := node as UnitBase
		if other == null or other == unit or other.current_state != UnitBase.State.ATTACKING or unit.global_position.distance_to(other.global_position) > HELP_RADIUS:
			continue
		var enemy: UnitBase = null
		if other.player_owner != unit.player_owner:
			if defends and _strikes(other, unit.player_owner):
				enemy = other
		elif _is_fighting(other):
			enemy = other.attack_target
		if enemy == null:
			continue
		var distance: float = unit.global_position.distance_to(enemy.global_position)
		if distance < best_distance and unit._is_valid_target(enemy) and not unit._is_auto_target_temporarily_ignored(enemy):
			best_distance = distance
			best = enemy
	return null if best != null and _is_resting_at_home(unit) else best


## A town that soldiers were sent into comes down without another order: the
## nearest wall beside the soldier, or, once one has fallen, the next across the
## yard, or the one a friend here is hitting. People come first; see
## `enemy_of_friend`. The computer picks its targets itself.
static func next_wall(unit: UnitBase) -> BuildingBase:
	if not is_led_by_hand(unit) or unit._told_to_run or unit.is_resting or unit.stance == UnitBase.Stance.STAND_GROUND or unit._garrison_target != null:
		return null
	var one_fell: bool = unit._simulation_elapsed_seconds - unit._hit_wall_at <= NEXT_WALL_SECONDS
	if not one_fell and unit._simulation_elapsed_seconds < unit._wall_look_at:
		return null
	unit._wall_look_at = unit._simulation_elapsed_seconds + WALL_LOOK_SECONDS
	var wall: BuildingBase = UnitAutoTargeting.nearest_building(unit, NEXT_WALL_RADIUS if one_fell else RAZE_RADIUS)
	if wall != null:
		return wall
	for node: Node in unit.get_nearby_units(HELP_RADIUS):
		var friend := node as UnitBase
		if friend == null or friend == unit or friend.player_owner != unit.player_owner or friend.current_state != UnitBase.State.ATTACKING:
			continue
		if unit._is_valid_building_target(friend.attack_building_target) and not unit._is_auto_target_temporarily_ignored(friend.attack_building_target) and unit.global_position.distance_to(friend.global_position) <= HELP_RADIUS:
			return friend.attack_building_target
	return null


## Really fighting, not merely chasing something across the map.
static func _is_fighting(unit: UnitBase) -> bool:
	return is_instance_valid(unit.attack_target) and unit.global_position.distance_to(unit.attack_target.global_position) <= unit.attack_range + 8.0


## `enemy` is hitting somebody or something of `owner`.
static func _strikes(enemy: UnitBase, owner: int) -> bool:
	if is_instance_valid(enemy.attack_target):
		return enemy.attack_target.player_owner == owner and _is_fighting(enemy)
	var building: BuildingBase = enemy.attack_building_target
	return is_instance_valid(building) and building.player_owner == owner and enemy._get_building_attack_distance(building) <= enemy.attack_range + 8.0


## An attack order for `unit` as one of the `group` it was given to. A soldier
## at grips with a kind it beats finishes that enemy first when the
## tapped one is not of such a kind. A soldier ordered alone always goes.
static func order_attack(unit: UnitBase, target: UnitBase, group: Array) -> void:
	var own: UnitBase = unit.attack_target if group.size() > 1 and unit._is_valid_target(unit.attack_target) else null
	if own == null or own == target or not unit._is_valid_target(target) or Combat.get_counter_bonus(unit.unit_type, own.unit_type) <= 1.0 or Combat.get_counter_bonus(unit.unit_type, target.unit_type) > 1.0 \
			or unit.global_position.distance_to(own.global_position) > unit.attack_range + OWN_MATCH_REACH:
		unit.command_attack(target)
		return
	unit.command_attack(own)
	unit.enqueue_order({"kind": "attack", "target_id": target.get_instance_id(), "position": target.global_position})


## Asked when a Move order arrives. Leaving a fight means "run", and a soldier
## told to run does not turn back to help until it gets another order. A move
## through the enemy, or toward others of them, is no retreat, and neither is
## the next leg of a route.
static func is_leaving_fight(unit: UnitBase, destination: Vector2) -> bool:
	if unit._executing_queued_order or unit.damage <= 0.0 or (unit.current_state != UnitBase.State.ATTACKING and unit.get_seconds_since_hit() >= RUN_AFTER_HIT_SECONDS):
		return false
	var away: Vector2 = Vector2.ZERO
	for node: Node in unit.get_nearby_units(HELP_RADIUS):
		var enemy := node as UnitBase
		if enemy != null and enemy.player_owner != unit.player_owner and enemy.global_position.distance_to(unit.global_position) <= HELP_RADIUS:
			away += unit.global_position - enemy.global_position
	if away.dot(destination - unit.global_position) < 0.0:
		return false
	var map: Node2D = unit._get_navigation_map()
	if map == null or not map.has_method("get_units_near"):
		return true
	return not map.get_units_near(destination, HELP_RADIUS).any(func(other: UnitBase) -> bool: return other.player_owner != unit.player_owner and other.global_position.distance_to(destination) < minf(HELP_RADIUS, other.global_position.distance_to(unit.global_position)))


## The rule for those no `Resting` looks after: the computer's soldiers, and
## everybody on an online server.
static func _is_resting_at_home(unit: UnitBase) -> bool:
	if unit.player_owner == 0 and not NetworkSession.server_mode:
		return false
	if unit.hp >= unit.max_hp * RESTING_HEALTH:
		return false
	for node: Node in unit.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building != null and building.player_owner == unit.player_owner and building.building_type == BuildingData.BuildingType.TOWN_CENTER and building.state == BuildingBase.State.ACTIVE and Garrison.tile_distance(building, unit.global_position) <= Garrison.HOME_HEAL_RADIUS_TILES:
			return true
	return false


static func _capture(codec: RefCounted, main: Node) -> Dictionary:
	var running: Array = []
	for roster: Array in main._player_units:
		for unit: Variant in roster:
			if is_instance_valid(unit) and unit is UnitBase and unit._told_to_run:
				running.append(weakref(unit))
	return {"units": codec.encode(running)}


static func _restore(saved: Dictionary, codec: RefCounted) -> void:
	for entry: Variant in codec.decode(saved.get("units", [])):
		var unit: UnitBase = (entry as WeakRef).get_ref() as UnitBase if entry is WeakRef else null
		if unit != null:
			unit._told_to_run = true
