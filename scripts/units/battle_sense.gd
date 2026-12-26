class_name UnitBattleSense
extends RefCounted
## What a soldier works out for itself around the player's orders: whom to
## strike this swing, whom to turn to next, and which friend needs help.
## Static; the few facts it needs are plain fields on UnitBase.

## An idle soldier walks this far to join a friend who is fighting.
const HELP_RADIUS: float = 16.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
## Who stands this near is in the same fight.
const FIGHT_RADIUS: float = 8.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
## Whoever strikes a person's villagers, walls or men this near is attacked, in
## tiles on the ground.
const DEFEND_TILES: float = 6.0
## Who ran to a place goes this far from it and no farther.
const RAN_LEASH_TILES: float = 6.0
## The computer's soldiers: sent away within this many seconds of being hit.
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
## Whoever went home to heal helps his friends again from this health on.
const HEALED_SHARE: float = 0.9
## So many together go after somebody under the arrows of a building.
const MANY_UNDER_ARROWS: int = 8
## An army on its way to a building does not leave a soldier of theirs alone who is this
## near, in tiles: so many of them take him on, and the others walk on.
const PASS_TILES: float = 3.0
const TAKE_ON: int = 3
## Siege goes on hitting a building when the others march to a place this near to it, in tiles.
const SIEGE_STAYS_TILES: float = 10.0
## He looks this far ahead for arrows, in world units, and this often.
const ARROWS_AHEAD: float = 40.0
const ARROWS_LOOK_SECONDS: float = 0.2
## He halts this far before them: one long stride must not carry him in, and from
## a place under them he would go on by himself.
const ARROWS_ROOM: float = 12.0
const SECTION: String = "told_to_run"
## Soldiers sent together keep their places beside each other up to this far.
const GROUP_SPREAD: float = 60.0
## Nobody runs longer after somebody who gets no nearer.
const HOPELESS_SECONDS: float = 4.0
## On foot nobody follows a villager farther than this between two blows.
const VILLAGER_CHASE_TILES: float = 6.0
## A step this much nearer to what shoots is no way deeper under its arrows yet.
const DEEPER: float = 2.0 * MapData.WORLD_UNITS_PER_RANGE_TILE

## Friends who stand closer together than this (px) look like one man.
const STACKED: float = 18.0
## Who steps aside looks this many tiles around, for a place this far (px) from
## everybody.
const ROOM_TILES: int = 3
const ROOM: float = 28.0

## Seats of this match a second computer player drives (tools only): its
## soldiers follow the computer's rules, whichever seat they have.
static var computer_seats: Array[int] = []


static func install(main: Node) -> void:
	computer_seats.clear()
	main.ext.register_save(SECTION, _capture.bind(main), func(_saved: Dictionary, _codec: RefCounted) -> void: pass, _restore)


## A person gives this unit its orders, not the computer player.
static func is_led_by_hand(unit: UnitBase) -> bool:
	return unit.player_owner == 0 or NetworkSession.server_mode


## A soldier who does what a person tells him and guards the place where his
## last order ended.
static func keeps_post(unit: UnitBase) -> bool:
	return unit.damage > 0.0 and unit.unit_type != UnitData.UnitType.VILLAGER and is_led_by_hand(unit) and unit.player_owner not in computer_seats


## An order to run, right after the walk has begun. On the way he neither fights
## nor turns, and arriving ends it. On a match server, which knows nothing of
## `Resting`, a man with a red health bar then heals before he helps others.
static func run(unit: UnitBase) -> void:
	if not keeps_post(unit) or unit.current_state != UnitBase.State.MOVING:
		return
	unit._told_to_run = true
	WayOut.begin(unit)
	if NetworkSession.server_mode:
		unit.is_resting = unit.hp <= unit.max_hp * UnitBase.RED_HEALTH_SHARE


## An attack all the way, right after the march has begun: on it they fight whom they
## see and take down what they pass, also under arrows. It ends where the march ends.
static func storm(units: Array) -> void:
	for unit: UnitBase in units:
		unit._storms = unit.attack_move and keeps_post(unit)


static func is_storming(unit: UnitBase) -> bool:
	return unit._storms and unit.attack_move


## He stands: his order is over, and this is the place he guards from now on.
static func settle(unit: UnitBase) -> void:
	if unit._told_to_run:
		unit._told_to_run = false
		unit._ran_here = true
	if not unit._post.is_finite():
		unit._post = unit.global_position


## Who arrives where a friend already stands goes to the nearest free place
## beside him, so that everybody can be seen and counted. INF: he can stay.
static func room_beside(unit: UnitBase) -> Vector2:
	if unit.unit_type == UnitData.UnitType.VILLAGER or not unit._navigation_map_typed or unit._post.is_finite() or unit._garrison_target != null:
		return Vector2.INF
	var taken := PackedVector2Array()
	var stacked: bool = false
	for near: Node in unit.get_nearby_units((ROOM_TILES + 1) * MapData.TILE_WIDTH):
		var friend := near as UnitBase
		if friend == null or friend == unit or friend.player_owner != unit.player_owner or friend.current_state in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]:
			continue
		var walks: bool = friend.current_state == UnitBase.State.MOVING
		taken.append(friend.move_target if walks else friend.global_position)
		stacked = stacked or not walks and friend.global_position.distance_to(unit.global_position) < STACKED
	if not stacked:
		return Vector2.INF
	var map: Node2D = unit._get_navigation_map()
	var here: Vector2i = map.world_to_tile(unit.global_position)
	var best: Vector2 = Vector2.INF
	var best_way: int = (ROOM_TILES + 1) * (ROOM_TILES + 1) * 2
	for y: int in range(-ROOM_TILES, ROOM_TILES + 1):
		for x: int in range(-ROOM_TILES, ROOM_TILES + 1):
			var way: int = x * x + y * y
			if way == 0 or way >= best_way or not map.is_tile_walkable(here + Vector2i(x, y)):
				continue
			var place: Vector2 = map.tile_to_world(here + Vector2i(x, y))
			if Array(taken).any(func(other: Vector2) -> bool: return other.distance_to(place) < ROOM) or not unit._is_navigation_segment_clear(unit.global_position, place, map):
				continue
			best = place
			best_way = way
	return best


## False when `enemy` is too far from the place `unit` guards, or could only be
## reached under arrows his order does not lead him into.
static func may_follow(enemy: UnitBase, unit: UnitBase, helping: bool = false) -> bool:
	if is_storming(unit):
		return true
	if keeps_post(unit) and unit.global_position.distance_to(enemy.global_position) > unit.strike_reach(enemy) \
			and _leads_under_arrows(unit, enemy.global_position, unit.global_position.distance_to(enemy.global_position) - unit.attack_range):
		return false
	if not unit._post.is_finite():
		return true
	var way: Vector2 = enemy.global_position - unit._post
	if unit._ran_here:
		return tiles_on_ground(way) <= RAN_LEASH_TILES
	if keeps_post(unit) and TownWatch.covers(unit, enemy):
		return true
	if (helping or unit._helping_friend) and tiles_on_ground(way) <= DEFEND_TILES:
		return true
	return way.length() <= unit._get_auto_chase_leash() + (HELP_RADIUS if helping and not unit._helping_friend else 0.0)


## The length of a step in the world, in tiles: the field is seen from an angle.
static func tiles_on_ground(step: Vector2) -> float:
	return (step / Vector2(MapData.TILE_WIDTH, MapData.TILE_HEIGHT)).length() * sqrt(2.0)


## A wall he picks himself must not cost him more than it is worth.
static func may_raze(building: BuildingBase, unit: UnitBase) -> bool:
	var way: float = unit._get_building_attack_distance(building) - unit.attack_range
	return is_storming(unit) or way <= UnitBase.WALL_REACH or not _leads_under_arrows(unit, building.global_position, way)


static func shoots(building: BuildingBase) -> bool:
	return building.state == BuildingBase.State.ACTIVE and building.tower_attack_damage > 0 and not building.is_queued_for_deletion()


## He would walk `way` toward `goal` and stand under the arrows of a building
## that does not reach the place of his order. Only an order leads there. Who was
## sent at a building goes no deeper under them than his way to it does.
static func _leads_under_arrows(unit: UnitBase, goal: Vector2, way: float) -> bool:
	var spot: Vector2 = unit.global_position.move_toward(goal, maxf(0.0, way))
	var sent_to: Vector2 = Vector2.INF
	var holds: bool = holds_building_order(unit)
	for node: Node in unit.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building == null or building.player_owner == unit.player_owner or not shoots(building) or building.global_position.distance_to(spot) > building.tower_attack_range:
			continue
		if not sent_to.is_finite():
			sent_to = _place_of_order(unit)
		var ordered: float = building.global_position.distance_to(sent_to)
		if holds:
			ordered = minf(ordered, building.global_position.distance_to(unit.global_position))
		if ordered > building.tower_attack_range or holds and building.global_position.distance_to(spot) < ordered - DEEPER:
			return true
	return false


## Where the last order leads, or where he stands since it ended.
static func _place_of_order(unit: UnitBase) -> Vector2:
	if unit._ordered_place.is_finite():
		return unit._ordered_place
	var building: Variant = unit._suspended_building_target.get_ref() if unit._suspended_building_target != null else null
	if building == null and unit._forced_attack:
		building = unit.attack_building_target
	if is_instance_valid(building):
		return building.global_position
	if unit._post.is_finite():
		return unit._post
	return unit.move_target if unit.attack_move else unit.global_position


## Drops what he does without an order: a wall he chose himself, or the way back
## to his place. A next order does not wait for that.
static func drop_own_errand(unit: UnitBase) -> void:
	if not keeps_post(unit) or unit._suspended_building_target != null:
		return
	if unit.current_state == UnitBase.State.MOVING and unit._post.is_finite():
		unit.attack_move = false
		unit._reset_navigation()
		unit.set_state(UnitBase.State.IDLE)
	elif unit.current_state == UnitBase.State.ATTACKING and not unit._forced_attack and unit.attack_building_target != null:
		unit._leave_target()


## Out of sight of a building he is sent at, in tiles on the ground.
static func is_far_from(unit: UnitBase, building: BuildingBase) -> bool:
	return tiles_on_ground(Garrison.footprint_center(building) - unit.global_position) > Marching.SIGHT_TILES


## Soldiers whom one order sends at a building out of sight of all of them march
## there, so that they arrive together. Empty: each goes for himself.
static func _marchers(units: Array, target: Node2D) -> Array[UnitBase]:
	var soldiers: Array[UnitBase] = []
	if target is BuildingBase:
		soldiers.assign(units.filter(func(unit: UnitBase) -> bool: return keeps_post(unit) and unit.current_state != UnitBase.State.DEAD and unit._is_valid_building_target(target)))
	if soldiers.size() < 2 or not soldiers.all(is_far_from.bind(target)):
		soldiers.clear()
	return soldiers


## One tap on an enemy, for all who are picked. Should he die or get away
## before they are there, the soldiers still go: see `go_on`. Returns how many
## took the order.
static func send_at(units: Array, target: Node2D) -> int:
	var accepted: int = 0
	if target is UnitBase:
		var siege: Array = units.filter(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.SIEGE and keeps_post(unit))
		if not siege.is_empty():
			units = units.filter(func(unit: UnitBase) -> bool: return unit not in siege)
			accepted += _send_siege(siege, target, not units.is_empty())
	var marchers: Array[UnitBase] = _marchers(units, target)
	if not marchers.is_empty():
		NextOrders.march(marchers, target.global_position)
		for unit: UnitBase in marchers:
			unit._before_chase = null
		accepted += marchers.size()
		units = units.filter(func(unit: UnitBase) -> bool: return unit not in marchers)
	var sent: Array[UnitBase] = []
	var middle: Vector2 = Vector2.ZERO
	for unit: UnitBase in units:
		var before: BuildingBase = unit.attack_building_target if unit.current_state == UnitBase.State.ATTACKING else null
		if before == null and holds_building_order(unit):
			before = _ordered_building(unit)
		if target is UnitBase:
			unit.command_attack(target)
		elif target is BuildingBase:
			unit.command_attack_building(target)
		if unit.damage <= 0.0 or unit.current_state != UnitBase.State.ATTACKING:
			continue
		accepted += 1
		unit._before_chase = weakref(before) if target is UnitBase and is_instance_valid(before) else null
		if unit.unit_type != UnitData.UnitType.VILLAGER:
			sent.append(unit)
			middle += unit.global_position
	var shooters: Array[BuildingBase] = []
	if not sent.is_empty() and target is UnitBase:
		shooters = _shooters(sent[0])
	var under_arrows: bool = _is_under(shooters, target.global_position)
	for unit: UnitBase in sent:
		unit._may_enter_arrows = under_arrows or _is_under(shooters, unit.global_position)
		unit._ordered_id = target.get_instance_id()
		unit._ordered_place = target.global_position
		unit._sent_at_building = target is BuildingBase
		unit._ordered_offset = (unit.global_position - middle / sent.size()).limit_length(GROUP_SPREAD)
	return accepted


## Siege sent at a man: `others` go after him while it stays with the building it
## hits. Else it takes the one beside him, and without any it goes there.
static func _send_siege(siege: Array, target: UnitBase, others: bool) -> int:
	var building: BuildingBase = building_beside(target, siege[0])
	var accepted: int = 0
	var there: Array = []
	for unit: UnitBase in siege:
		if others and unit.current_state == UnitBase.State.ATTACKING and is_instance_valid(unit.attack_building_target):
			accepted += 1
		else:
			there.append(unit)
	if building != null:
		return accepted + send_at(there, building)
	for unit: UnitBase in there:
		unit.command_attack_move(target.global_position)
	return accepted + there.size()


## A march of others to a place near it does not call Siege away from a building it hits.
## One to the next building does, also when that is only remembered.
static func stays_at_building(units: Array, place: Vector2) -> Array:
	var siege: Array = units.filter(func(node: Variant) -> bool: return is_instance_valid(node) and node is UnitBase and node.unit_type == UnitData.UnitType.SIEGE)
	if siege.size() == units.size():
		return []
	var stay: Array = siege.filter(func(unit: UnitBase) -> bool:
		return unit.current_state == UnitBase.State.ATTACKING and is_instance_valid(unit.attack_building_target) and tiles_on_ground(place - unit.global_position) <= SIEGE_STAYS_TILES)
	if stay.is_empty() or _building_on(place, stay[0]) != null:
		return []
	return stay


## The nearest building of his side within reach of `enemy` that `unit` can hit.
static func building_beside(enemy: UnitBase, unit: UnitBase) -> BuildingBase:
	var best: BuildingBase = null
	var least: float = maxf(FIGHT_RADIUS, unit.attack_range)
	for node: Node in unit.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building != null and building.player_owner == enemy.player_owner and unit._is_valid_building_target(building):
			var away: float = unit._wall_distance_from(enemy.global_position, building)
			if away <= least:
				least = away
				best = building
	return best


## He runs after somebody he cannot catch: one who gets away at least as fast as
## he comes and has not come nearer for a while, or, on foot, a villager who has
## led him too far without being hit.
static func is_hopeless(unit: UnitBase, target: UnitBase) -> bool:
	if not keeps_post(unit) or target.current_state != UnitBase.State.MOVING and not RunDown.is_prey(target):
		return false
	if target is Villager and unit.unit_type in RunDown.FEET:
		# A blow that landed shows that he has him.
		if not unit._chased_from.is_finite() or unit.attack_cooldown > 0.0:
			unit._chased_from = unit.global_position
		if tiles_on_ground(unit.global_position - unit._chased_from) > VILLAGER_CHASE_TILES:
			return true
	return unit._approach_stalled >= HOPELESS_SECONDS and target.get_movement_speed() >= unit.get_movement_speed() \
		and (target.global_position - unit.global_position).dot(target.move_target - target.global_position) > 0.0


## The man he was sent after has fled under the arrows of a building: he stops at
## their edge. Not when one of the two stood there when the order was given, or
## when many go together or friends fight near one of the two.
static func stops_at_arrows(unit: UnitBase, target: UnitBase) -> bool:
	if not unit._forced_attack or unit._may_enter_arrows or target.get_instance_id() != unit._ordered_id or not unit._ordered_place.is_finite() \
			or unit._simulation_elapsed_seconds < unit._arrows_look_at or not keeps_post(unit):
		return false
	var way: float = unit.global_position.distance_to(target.global_position)
	var building: BuildingBase = _shooter_over(unit, unit.global_position.move_toward(target.global_position, minf(ARROWS_AHEAD, way)), ARROWS_ROOM)
	if building == null:
		unit._arrows_look_at = unit._simulation_elapsed_seconds + ARROWS_LOOK_SECONDS
		return false
	# This near he looks at every step: a Rider would be under them before the next look.
	if building.global_position.distance_to(unit.global_position.move_toward(target.global_position, way - unit.strike_reach(target))) > building.tower_attack_range + ARROWS_ROOM:
		return false
	var together: Dictionary[UnitBase, bool] = {}  # He too.
	for node: Node in unit.get_nearby_units(HELP_RADIUS) + target.get_nearby_units(HELP_RADIUS):
		var friend := node as UnitBase
		if friend != null and friend.player_owner == unit.player_owner and friend.current_state == UnitBase.State.ATTACKING and keeps_post(friend):
			together[friend] = true
	if together.size() >= MANY_UNDER_ARROWS:
		unit._may_enter_arrows = true
		return false
	unit.stopped_at_arrows.emit(unit, building)
	return true


static func _shooter_over(unit: UnitBase, place: Vector2, room: float = 0.0) -> BuildingBase:
	for building: BuildingBase in _shooters(unit):
		if building.global_position.distance_to(place) <= building.tower_attack_range + room:
			return building
	return null


## Whatever shoots at him.
static func _shooters(unit: UnitBase) -> Array[BuildingBase]:
	var found: Array[BuildingBase] = []
	for node: Node in unit.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building != null and building.player_owner != unit.player_owner and shoots(building):
			found.append(building)
	return found


static func _is_under(shooters: Array[BuildingBase], place: Vector2) -> bool:
	return shooters.any(func(building: BuildingBase) -> bool: return building.global_position.distance_to(place) <= building.tower_attack_range)


## Back to what he did before: the building he hit, his march, or his place here.
static func give_up_chase(unit: UnitBase) -> void:
	if unit._forced_attack:
		unit._forced_attack = false
		unit._auto_engagement_origin = unit.global_position
	recall_building(unit)
	unit._abandon_auto_chase()


## The man he was sent at is dead or gone: the building he hit before is his
## order again. Not when something was to come after that man: any queue is younger
## than the order to go for him.
static func recall_building(unit: UnitBase) -> void:
	var building: Variant = unit._before_chase.get_ref() if unit._before_chase != null else null
	unit._before_chase = null
	if is_instance_valid(building) and building.state != BuildingBase.State.DESTROYED and not NextOrders.waits(unit):
		unit._ordered_id = building.get_instance_id()
		unit._ordered_place = building.global_position
		unit._sent_at_building = true
		unit._ordered_offset = Vector2.ZERO
	elif not holds_building_order(unit):
		unit._ordered_place = Vector2.INF


## The man he was sent at, away from a building, only walked out of sight: he goes to
## where that man was last seen and fights whom he meets there. True when he does.
static func looks_for_him(unit: UnitBase) -> bool:
	if unit._before_chase == null or not unit._forced_attack or not unit._ordered_place.is_finite() or not is_instance_valid(unit.attack_target) or not keeps_post(unit):
		return false
	var prey: UnitBase = unit.attack_target
	if prey.get_instance_id() != unit._ordered_id or prey.current_state in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] or unit._is_valid_target(prey) \
			or unit.global_position.distance_to(unit._ordered_place) <= unit.strike_reach(prey):
		return false
	unit._preserve_order_intent = true
	unit.command_attack_move(unit._ordered_place + unit._ordered_offset)
	unit._preserve_order_intent = false
	return true


## Nobody was there: back to the building he hit before. True when he goes.
static func returns_to_building(unit: UnitBase) -> bool:
	if unit._before_chase == null:
		return false
	recall_building(unit)
	return back_to_building(unit)


## A march that ends on the ground of an enemy building is an attack on it. The
## player may have seen it long ago: nothing here tells him whether it stands.
static func aim(units: Array, goal: Vector2i) -> void:
	var soldiers: Array = units.filter(func(unit: UnitBase) -> bool: return unit.attack_move and keeps_post(unit))
	if soldiers.is_empty():
		return
	var building: BuildingBase = _building_on(soldiers[0]._get_navigation_map().tile_to_world(goal), soldiers[0])
	if building == null:
		return
	for unit: UnitBase in soldiers:
		unit._ordered_id = building.get_instance_id()
		unit._ordered_place = building.global_position
		unit._sent_at_building = true
		unit._ordered_offset = Vector2.ZERO


## The building of the other side that stands on the ground at `place`, seen or not.
static func _building_on(place: Vector2, unit: UnitBase) -> BuildingBase:
	var map: Node2D = unit._get_navigation_map()
	if map == null:
		return null
	for node: Node in unit.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building != null and building.player_owner != unit.player_owner and building.state != BuildingBase.State.DESTROYED \
				and Rect2i(map.world_to_tile(building.global_position), building.footprint).has_point(map.world_to_tile(place)):
			return building
	return null


## The building `unit` was sent at, once it is in sight and this near. Null: none.
static func aimed_at(unit: UnitBase, radius: float) -> BuildingBase:
	if not unit._ordered_place.is_finite():
		return null
	var building := instance_from_id(unit._ordered_id) as BuildingBase
	return building if unit._is_valid_building_target(building) and unit._get_building_attack_distance(building) <= radius else null


## The player sent him at a building, and it has not fallen before his eyes.
static func holds_building_order(unit: UnitBase) -> bool:
	if not unit._sent_at_building or not unit._ordered_place.is_finite() or not keeps_post(unit):
		return false
	if _ordered_building(unit) != null or unit.global_position.distance_to(unit._ordered_place) > unit.vision_radius:
		return true
	unit._ordered_place = Vector2.INF
	return false


static func _ordered_building(unit: UnitBase) -> BuildingBase:
	var building: Object = instance_from_id(unit._ordered_id)
	return building if is_instance_valid(building) and building is BuildingBase and building.state != BuildingBase.State.DESTROYED else null


## He has no target any more, but the building he was sent at still stands: he
## strikes who strikes him, else he goes back to it, also when it is out of sight.
static func back_to_building(unit: UnitBase) -> bool:
	if not holds_building_order(unit):
		return false
	var building: BuildingBase = _ordered_building(unit)
	var striker: UnitBase = _striker_of(unit)
	unit._suspended_building_target = null
	unit._post = Vector2.INF
	unit._preserve_order_intent = true
	if striker != null:
		unit.command_attack(striker, false, false)
	elif building != null and unit._is_valid_building_target(building):
		unit.command_attack_building(building)
		unit._retaliation_ready_at = unit._simulation_elapsed_seconds + 1.0
	else:
		unit.command_attack_move(unit._ordered_place + unit._ordered_offset)
	unit._preserve_order_intent = false
	return true


## There is no way to it: the order ends, and whoever listens can say so.
static func give_up_building(unit: UnitBase) -> void:
	if holds_building_order(unit):
		unit.navigation_failed.emit(unit, unit._ordered_place)
		unit._ordered_place = Vector2.INF


## He hits the building he was sent at while somebody strikes him or a soldier
## beside him: people come first. True when he turned to one of them. Siege goes on.
static func defends_group(unit: UnitBase) -> bool:
	if unit._auto_attack_timer > 0.0 or unit._attack_windup_remaining >= 0.0 or unit._simulation_elapsed_seconds < unit._retaliation_ready_at \
			or unit.unit_type == UnitData.UnitType.SIEGE or not holds_building_order(unit):
		return false
	unit._auto_attack_timer = 0.3
	var striker: UnitBase = _striker_of(unit)
	if striker == null:
		return false
	unit._preserve_order_intent = true
	unit.command_attack(striker, false, false)
	unit._preserve_order_intent = false
	return true


## The nearest enemy who is striking `unit`, else the nearest one with room round
## him who is striking a soldier beside him.
static func _striker_of(unit: UnitBase) -> UnitBase:
	var best: UnitBase = null
	var best_score: Array = []
	for node: Node in unit.get_nearby_units(FIGHT_RADIUS):
		var enemy := node as UnitBase
		if enemy == null or enemy.player_owner == unit.player_owner or enemy.current_state != UnitBase.State.ATTACKING or not is_instance_valid(enemy.attack_target) \
				or enemy.attack_target.player_owner != unit.player_owner or enemy.attack_target is Villager or not _is_fighting(enemy) \
				or not unit._is_valid_target(enemy) or unit._is_auto_target_temporarily_ignored(enemy):
			continue
		var score: Array = [int(enemy.attack_target != unit), unit.global_position.distance_squared_to(enemy.global_position)]
		if (best == null or score < best_score) and (enemy.attack_target == unit or has_room(unit, enemy)) and may_follow(enemy, unit):
			best = enemy
			best_score = score
	return best


## On the way to a building he was sent at: only who strikes his side stops him, and
## some of an army whoever is right beside them.
static func may_turn_on(enemy: UnitBase, unit: UnitBase) -> bool:
	return (enemy.current_state == UnitBase.State.ATTACKING and _strikes(enemy, unit.player_owner) or _is_passed(enemy, unit)) and may_follow(enemy, unit)


static func _is_passed(enemy: UnitBase, unit: UnitBase) -> bool:
	if enemy.damage <= 0.0 or enemy.unit_type == UnitData.UnitType.VILLAGER or unit.unit_type == UnitData.UnitType.SIEGE \
			or tiles_on_ground(enemy.global_position - unit.global_position) > PASS_TILES:
		return false
	var men: int = 1
	var on_him: int = 0
	for node: Node in unit.get_nearby_units(FIGHT_RADIUS):
		var other := node as UnitBase
		if other != null and other != unit and other.player_owner == unit.player_owner and keeps_post(other):
			men += 1
			on_him += int(is_instance_valid(other.attack_target) and other.attack_target == enemy)
	return men >= MANY_UNDER_ARROWS and on_him < TAKE_ON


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
	return UnitAutoTargeting.best_unit(unit, unit.strike_reach() + UnitBase.HORSE_ROOM, true, func(enemy: UnitBase) -> bool: return unit.global_position.distance_to(enemy.global_position) <= unit.strike_reach(enemy))


## False when blows on their way already finish `target`, or for a melee
## soldier when enough friends are already hitting it.
static func has_room(unit: UnitBase, target: UnitBase) -> bool:
	if target._pledged_damage >= target.hp:
		return false
	if unit.is_ranged:
		return true
	var friends: int = 0
	for node: Node in target.get_nearby_units(FIGHT_RADIUS):
		var other := node as UnitBase
		if other != null and other.player_owner == unit.player_owner and other.current_state == UnitBase.State.ATTACKING and other.attack_target == target and other.global_position.distance_to(target.global_position) <= other.strike_reach(target):
			friends += 1
	return friends < UnitAutoTargeting.MELEE_RING


## For an idle soldier with nobody of its own to fight: the nearest enemy a
## friend here is trading blows with. A person's soldiers also turn on whoever
## strikes their villagers or walls; the computer answers raids in its own way.
## Who ran here helps those who ran with him, and does not go back into the
## fight of the others. Who goes to help takes those beside him along, so a group
## does not arrive one by one. Null: nobody.
static func enemy_of_friend(unit: UnitBase) -> UnitBase:
	if unit._told_to_run or unit.is_resting or unit.stance == UnitBase.Stance.STAND_GROUND or unit._garrison_target != null or unit.unit_type == UnitData.UnitType.SIEGE:
		return null
	var defends: bool = is_led_by_hand(unit)
	var guards: bool = keeps_post(unit)
	# A tile is widest along the screen.
	var radius: float = maxf(HELP_RADIUS, DEFEND_TILES * MapData.TILE_WIDTH / sqrt(2.0)) if guards else HELP_RADIUS
	if unit._index_listed and not unit._live_unit_index.other_owner_near(unit.global_position, radius + FIGHT_RADIUS, unit.player_owner):
		return null
	var best: UnitBase = null
	var best_distance: float = INF
	for node: Node in unit.get_nearby_units(radius):
		var other := node as UnitBase
		if other == null or other == unit or other.current_state != UnitBase.State.ATTACKING:
			continue
		var step: Vector2 = other.global_position - unit.global_position
		var enemy: UnitBase = null
		if other.player_owner != unit.player_owner:
			if defends and (step.length() <= HELP_RADIUS or (guards and tiles_on_ground(step) <= DEFEND_TILES)) and _strikes(other, unit.player_owner) and not (unit._ran_here and _is_met(other)):
				enemy = other
		elif step.length() <= HELP_RADIUS and (not unit._ran_here or other._ran_here) and (_is_fighting(other) or (other._helping_friend and step.length() <= FIGHT_RADIUS and is_instance_valid(other.attack_target))):
			enemy = other.attack_target
		if enemy == null:
			continue
		var distance: float = unit.global_position.distance_to(enemy.global_position)
		if distance < best_distance and unit._is_valid_target(enemy) and not unit._is_auto_target_temporarily_ignored(enemy) and may_follow(enemy, unit, true) and not _would_leave_site(unit, enemy):
			best_distance = distance
			best = enemy
	return null if best != null and _is_resting_at_home(unit) else best


## He holds the Sacred Site, or takes it, and could not hit `enemy` from within its ring.
static func _would_leave_site(unit: UnitBase, enemy: UnitBase) -> bool:
	var map: Node2D = unit._get_navigation_map()
	var site: Node2D = map.sacred_site if unit._navigation_map_typed and "sacred_site" in map else null
	if not is_instance_valid(site) or site.owning_player == 1 - unit.player_owner:
		return false
	var ring: float = site.get_capture_radius_world()
	return unit.global_position.distance_to(site.global_position) <= ring \
		and enemy.global_position.distance_to(site.global_position) > ring + unit.strike_reach(enemy)


## A town that soldiers were sent into comes down without another order: the
## nearest wall beside the soldier, or, once one has fallen, the next across the
## yard, or the one a friend here is hitting. People come first; see
## `enemy_of_friend`. The computer picks its targets itself.
static func next_wall(unit: UnitBase) -> BuildingBase:
	if not is_led_by_hand(unit) or unit._told_to_run or unit._ran_here or unit.is_resting or NextOrders.waits(unit) or unit.stance == UnitBase.Stance.STAND_GROUND or unit._garrison_target != null:
		return null
	var one_fell: bool = unit._simulation_elapsed_seconds - unit._hit_wall_at <= NEXT_WALL_SECONDS
	if not one_fell and unit._simulation_elapsed_seconds < unit._wall_look_at:
		return null
	unit._wall_look_at = unit._simulation_elapsed_seconds + WALL_LOOK_SECONDS
	var wall: BuildingBase = UnitAutoTargeting.nearest_building(unit, NEXT_WALL_RADIUS if one_fell else RAZE_RADIUS, may_raze.bind(unit))
	if wall != null:
		return wall
	for node: Node in unit.get_nearby_units(FIGHT_RADIUS):
		var friend := node as UnitBase
		if friend == null or friend == unit or friend.player_owner != unit.player_owner or friend.current_state != UnitBase.State.ATTACKING:
			continue
		if unit._is_valid_building_target(friend.attack_building_target) and not unit._is_auto_target_temporarily_ignored(friend.attack_building_target) and unit.global_position.distance_to(friend.global_position) <= FIGHT_RADIUS and may_raze(friend.attack_building_target, unit):
			return friend.attack_building_target
	return null


## Really fighting, not merely chasing something across the map.
static func _is_fighting(unit: UnitBase) -> bool:
	return is_instance_valid(unit.attack_target) and unit.global_position.distance_to(unit.attack_target.global_position) <= unit.strike_reach(unit.attack_target)


## `enemy` is hitting somebody or something of `owner`.
static func _strikes(enemy: UnitBase, owner: int) -> bool:
	if is_instance_valid(enemy.attack_target):
		return enemy.attack_target.player_owner == owner and _is_fighting(enemy)
	var building: BuildingBase = enemy.attack_building_target
	return is_instance_valid(building) and building.player_owner == owner and enemy._get_building_attack_distance(building) <= enemy.attack_range + UnitBase.WALL_REACH + 4.0


## The one `enemy` strikes is a soldier who fights, and not one who ran.
static func _is_met(enemy: UnitBase) -> bool:
	var struck: UnitBase = enemy.attack_target if is_instance_valid(enemy.attack_target) else null
	return struck != null and not struck._ran_here and struck.current_state == UnitBase.State.ATTACKING and struck.unit_type != UnitData.UnitType.VILLAGER


## The computer's soldiers, when a Move order arrives. Leaving a fight means
## "run", and then he does not turn back to help until the next order. A move
## through the enemy, or toward others of them, is no retreat, and neither is
## the next leg of a route.
static func is_leaving_fight(unit: UnitBase, destination: Vector2) -> bool:
	if keeps_post(unit) or unit._executing_queued_order or unit.damage <= 0.0 or (unit.current_state != UnitBase.State.ATTACKING and unit.get_seconds_since_hit() >= RUN_AFTER_HIT_SECONDS):
		return false
	var away: Vector2 = Vector2.ZERO
	for node: Node in unit.get_nearby_units(FIGHT_RADIUS):
		var enemy := node as UnitBase
		if enemy != null and enemy.player_owner != unit.player_owner and enemy.global_position.distance_to(unit.global_position) <= FIGHT_RADIUS:
			away += unit.global_position - enemy.global_position
	if away.dot(destination - unit.global_position) < 0.0:
		return false
	var map: Node2D = unit._get_navigation_map()
	if map == null or not map.has_method("get_units_near"):
		return true
	return not map.get_units_near(destination, FIGHT_RADIUS).any(func(other: UnitBase) -> bool: return other.player_owner != unit.player_owner and other.global_position.distance_to(destination) < minf(FIGHT_RADIUS, other.global_position.distance_to(unit.global_position)))


## The rule for the computer's soldiers. A person's rest by order (`is_resting`).
static func _is_resting_at_home(unit: UnitBase) -> bool:
	if is_led_by_hand(unit):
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
	var posts: Array = []
	var sent: Array = []
	var storms: Array = []
	for roster: Array in main._player_units:
		for unit: Variant in roster:
			if not is_instance_valid(unit) or not unit is UnitBase:
				continue
			if unit._told_to_run:
				running.append(weakref(unit))
			if is_storming(unit):
				storms.append(weakref(unit))
			if unit._post.is_finite():
				posts.append([weakref(unit), unit._post, unit._ran_here])
			if unit._ordered_place.is_finite():
				var target: Object = instance_from_id(unit._ordered_id)
				sent.append([weakref(unit), weakref(target) if is_instance_valid(target) else null, unit._ordered_place, unit._ordered_offset, unit._sent_at_building, unit._before_chase, unit._may_enter_arrows])
	return {"units": codec.encode(running), "posts": codec.encode(posts), "sent": codec.encode(sent), "storms": codec.encode(storms)}


static func _restore(saved: Dictionary, codec: RefCounted) -> void:
	for entry: Variant in codec.decode(saved.get("units", [])):
		var unit: UnitBase = _unit_of(entry)
		if unit != null:
			unit._told_to_run = true
	for entry: Variant in codec.decode(saved.get("storms", [])):
		var unit: UnitBase = _unit_of(entry)
		if unit != null:
			unit._storms = true
	for row: Array in codec.decode(saved.get("posts", [])):
		var unit: UnitBase = _unit_of(row[0])
		if unit != null:
			unit._post = row[1]
			unit._ran_here = row[2]
	for row: Array in codec.decode(saved.get("sent", [])):
		var unit: UnitBase = _unit_of(row[0])
		if unit != null:
			var target: Object = (row[1] as WeakRef).get_ref() if row[1] is WeakRef else null
			unit._ordered_id = target.get_instance_id() if target != null else 0
			unit._ordered_place = row[2]
			unit._ordered_offset = row[3]
			unit._sent_at_building = row[4] if row.size() > 4 else target is BuildingBase
			unit._before_chase = row[5] if row.size() > 5 and row[5] is WeakRef else null
			unit._may_enter_arrows = row.size() > 6 and row[6] == true


static func _unit_of(entry: Variant) -> UnitBase:
	return (entry as WeakRef).get_ref() as UnitBase if entry is WeakRef else null
