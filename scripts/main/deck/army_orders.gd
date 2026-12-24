class_name ArmyOrders
extends DeckHandler
## Who fights and how: `army:*`. Army, the type buttons, Save hurt,
## and their drags onto the map.

const TYPE_OF: Dictionary[StringName, int] = {
	&"army:archer": UnitData.UnitType.ARCHER, &"army:cavalry": UnitData.UnitType.CAVALRY,
	&"army:infantry": UnitData.UnitType.INFANTRY, &"army:siege": UnitData.UnitType.SIEGE,
}
## The sentences explain the tap for this many orders on the map, then the pull
## until that many.
const HELP_TAPS := 3
const HELP_ORDERS := 9
## So often the line says what running and "next" are.
const HELP_PULLS := 3
## And so often what a gallop is.
const HELP_CHARGES := 2
## An enemy this near makes a town a bad place to run to.
const TOWN_DANGER_TILES := 10.0
## Riders sent past a melee by a tap fight whom they meet on the way.
const RIDE_PAST_TILES := 3.0
const EVERYONE := &"army:all"
## So often in a match the line says how to see the picked who are elsewhere.
const HELP_SEES := 3

static var _orders_given: int = 0
static var _runs_told: int = 0
static var _nexts_told: int = 0
static var _rides_told: int = 0
static var _charges_told: int = 0
static var _backs_told: int = 0

var picker := ArmyPicker.new()
var resting: Resting
var marks: OrderMarks
var _dragged: Array[Node2D] = []
## Everybody sorted, as of the last refresh.
var _who: Dictionary = {}
## The button those in your hand were picked with: new soldiers who come to them
## join. &"" when you picked them on the map.
var _held_as: StringName = &""
var _picking: bool = false
var _held_before_scout: StringName = &""
## Who was picked before, to tell a new pick from one of them leaving.
var _known: Array[Node2D] = []
## The picked Riders who could charge a moment ago.
var _rested: Array = []
## Once in a match the line says who stops a charge.
var _warriors_told: bool = false
var _sees_told: int = 0
## Unit instance id -> the place he falls back to, until his next order.
var _falling_back: Dictionary[int, Vector2] = {}


func ready() -> void:
	resting = main.get_node("Resting")
	picker.setup(main, orders, resting)
	if not resting.changed.is_connected(orders.refresh):
		resting.changed.connect(orders.refresh)
	marks = OrderMarks.new()
	main.game_map.add_child(marks)
	marks.setup(deck)
	var selection: SelectionManager = main.game_map.selection_mgr
	selection.leads_away = _leads_away
	selection.before_tap = _finish_army_press
	selection.fall_back = func() -> void: _fall_back(_picked().filter(picker.is_fighter))
	selection.kind_around = _kind_around
	main.rally_mode.is_falling_back = is_falling_back
	selection.told.connect(_tell)
	selection.order_given.connect(_on_order_given)
	selection.pulling.connect(marks.pull)


func handle(id: StringName, args: Dictionary) -> void:
	var kind: StringName = args["kind"]
	if kind in [&"drag_start", &"drag_move", &"drop", &"drag_cancel"]:
		_drag(id, args)
	elif kind in [&"pull_start", &"pull_cancel", &"pull"]:
		_pull_off(id, args)
	elif TYPE_OF.has(id):
		if kind == &"down":
			_pick(picker.of_type(TYPE_OF[id]), id)
		elif kind == &"tap" and id == _eye():
			_see_picked()
	elif id == EVERYONE and kind == &"tap" and id == _eye():
		_see_picked()
	elif id == EVERYONE and kind in [&"tap", &"hold"]:
		_pick(picker.army(kind == &"hold"), id)
	elif id == &"army:hurt" and kind == &"tap":
		_save_hurt()


func prepare() -> void:
	_who = picker.census()


## Everybody sorted, at most one refresh old. For whoever looks often.
func who() -> Dictionary:
	if _who.is_empty() or not _who["all"].all(func(unit: Variant) -> bool: return is_instance_valid(unit)):
		prepare()
	return _who


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["army"] = picker.numbers(who(), _picked())
	snapshot["army"]["eye"] = _eye()
	# -1 without Chevaliers among the picked, else how far the best one has rested.
	snapshot["army"]["charge"] = UnitAbilities.recharge_fraction(_picked()) if UnitAbilities.has_charge(_picked()) else -1.0


func tick() -> void:
	_take_in_new()
	# Only a gallop ends the rest of a living Rider.
	if _charges_told < HELP_CHARGES and _rested.any(func(rider: Variant) -> bool: return UnitAbilities.has_charge([rider]) and not UnitAbilities.can_charge([rider])):
		_charges_told += 1
		deck.say("Riders charge. Then they rest %d seconds." % roundi(UnitAbilities.get_charge_recharge(0)))
	_look_who_rested()


func _look_who_rested() -> void:
	_rested = _picked().filter(func(unit: Node2D) -> bool: return UnitAbilities.can_charge([unit]))


## A soldier picked by hand is no longer resting, and the line says what the
## picked people can do.
func on_selection(selected: Array[Node2D]) -> void:
	var selection: SelectionManager = main.game_map.selection_mgr
	if selection.is_scout_in_hand():
		_held_before_scout = _held_as if _held_as != &"" else _held_before_scout
	if not _picking and not selection.is_selection_cleanup():
		_held_as = _held_before_scout if selection.gives_back else &""
	if not selection.is_scout_in_hand():
		_held_before_scout = &""
	if selection.gives_back:
		_known = selected.duplicate()
		deck.say("The Scout is on his way." if selected.is_empty() else "The Scout is on his way. %d picked again." % selected.size())
		return
	var nobody_new: bool = selected.all(func(unit: Node2D) -> bool: return unit in _known)
	_known = selected.duplicate()
	if nobody_new or orders.is_ordering() or main.game_map.selection_mgr.is_selection_cleanup():
		return
	var fighters: int = 0
	var workers: int = 0
	var type: int = -1
	for unit: Node2D in selected:
		if picker.is_fighter(unit):
			resting.wake(unit)
			fighters += 1
			type = unit.unit_type if type in [-1, unit.unit_type] else -2
		elif unit is Villager:
			workers += 1
	if fighters > 0:
		var who: String = ArmyPicker.name_of(type, fighters) if type >= 0 else str(fighters)
		var hero: String = ArmyPicker.hero_line(selected)
		deck.say(hero if hero != "" else "%s picked.%s" % [who, _help()])
	elif workers > 0:
		deck.say("%s picked. Tap food, a tree or gold." % ("Villager" if workers == 1 else "%d Villagers" % workers))
	elif not selected.is_empty() and selected[0] is UnitBase and selected[0].player_owner == 0:
		var scout: bool = selected[0].unit_type == UnitData.UnitType.SCOUT
		deck.say("Scout picked. Tap a place or the small map. Pull up to add stops." if scout else "%s picked. Tap a place." % selected[0].get_unit_type())


# --- Picking ---

func _picked() -> Array[Node2D]:
	return main.game_map.selection_mgr.selected


func _pick(choice: Dictionary, id: StringName) -> void:
	var line: String = choice["line"]
	if not choice["units"].is_empty():
		_select(choice["units"])
		_held_as = id
		if _eye() != &"" and _sees_told < HELP_SEES:
			_sees_told += 1
			line += " Tap %s again to see them." % deck.card(id).caption
		elif choice["open"]:
			line += _help()
	deck.say(line)


## The button that picked the soldiers in your hand, while you see none of them:
## it carries a small eye, and a tap on it leads to them. Picked on the map they
## belong to Army.
func _eye() -> StringName:
	var men: Array = _picked().filter(picker.is_fighter)
	if men.is_empty() or men.any(func(unit: UnitBase) -> bool: return picker.is_on_screen(unit)):
		return &""
	return EVERYONE if _held_as == &"" else _held_as


func _see_picked() -> void:
	var men: Array[UnitBase] = []
	men.assign(_picked().filter(picker.is_fighter))
	_look().show_soldiers(men)
	deck.forget_pick()


func _look() -> LookRules:
	return (orders.handlers[&"pad"] as PadOrders).look


## His kind around him, for a second tap on him.
func _kind_around(man: UnitBase) -> Array[Node2D]:
	var kind: Array[Node2D] = []
	for unit: Variant in main._player_units[0]:
		if unit == man or main._is_live_owned_fighter(unit) and unit.unit_type == man.unit_type and unit.current_state != UnitBase.State.GARRISONED \
				and FieldOrders.tiles_between(unit.global_position, man.global_position) <= ArmyPicker.GROUP_TILES:
			kind.append(unit)
	return kind


func _select(units: Array) -> void:
	var nodes: Array[Node2D] = []
	nodes.assign(units)
	if nodes != _picked():
		_picking = true
		main.game_map.selection_mgr.select_many(nodes)
		_picking = false


## New soldiers who reach those in your hand belong to them, without a word. Only
## the main group draws them in: a straggler near the Barracks would bring along
## everybody trained there while the army is far away.
func _take_in_new() -> void:
	if _held_as == &"":
		return
	var known: Dictionary = {}
	var men: Array[UnitBase] = []
	for unit: Node2D in _picked():
		if picker.is_fighter(unit):
			known[unit] = true
			men.append(unit)
	if men.is_empty():
		return
	men = RallyMode.largest_group(men)
	var new: Array = who()["free"].filter(func(unit: UnitBase) -> bool:
		return not known.has(unit) and picker.is_fighter(unit) and not unit.is_resting and not (unit._told_to_run and unit.current_state == UnitBase.State.MOVING) \
			and (_held_as == EVERYONE or unit.unit_type == TYPE_OF[_held_as]) \
			and men.any(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.global_position, unit.global_position) <= ArmyPicker.GROUP_TILES))
	if not new.is_empty():
		main.game_map.selection_mgr.join(new)


## Two quick thumbs: Army is still down when the map tap lifts. The tap is an
## order for the army, so Army picks now and its own lifting does nothing. With
## the eye on it the men are in your hand already.
func _finish_army_press() -> void:
	for id: StringName in [EVERYONE] + TYPE_OF.keys():
		var button: DeckCard = deck.card(id)
		if button.is_held() and not button.has_fired() and not button.is_dragging():
			button.consume_press()
			if id == EVERYONE and _eye() != EVERYONE:
				button.press(&"tap")


func _help() -> String:
	if _orders_given < HELP_TAPS:
		return ArmyPicker.HELP_TAP
	if _orders_given >= HELP_ORDERS:
		return ""
	return ArmyPicker.HELP_RUN if deck.snapshot.get("fighting", false) else ArmyPicker.HELP_PULL


# --- Dragging a button onto the map ---

func _drag(id: StringName, args: Dictionary) -> void:
	var at: Vector2 = args["position"]
	# Over the deck letting go does nothing, and the line says so by its color.
	var target: Dictionary = {} if args.has("over_deck") else _target_at(at)
	match args["kind"]:
		&"drag_start":
			_dragged.assign(_sent_by(id))
			if _dragged.is_empty():
				deck.card(id).cancel_press()
			else:
				_aim(at, target)
		&"drag_move":
			_aim(at, target)
		&"drag_cancel":
			marks.stop_aiming()
			_dragged.clear()
		&"drop":
			marks.stop_aiming()
			_drop(target)
			_held_as = id if not _dragged.is_empty() and not target.is_empty() else _held_as
			_dragged.clear()


## Whom a button sends when it is dragged onto the map or pulled down.
func _sent_by(id: StringName) -> Array:
	# The eye on it says: these are the ones you hold.
	if id == _eye():
		return _picked().filter(picker.is_fighter)
	if TYPE_OF.has(id):
		return picker.of_type(TYPE_OF[id])["units"]
	var units: Array = picker.army(deck.card(id).has_fired())["units"]
	# Held a moment ago: everyone who was picked goes, not only the group in view.
	if units.all(func(unit: Node2D) -> bool: return unit in _picked()):
		return _picked().filter(picker.is_fighter)
	return units


## A short stroke down that began on the button: those fall back.
func _pull_off(id: StringName, args: Dictionary) -> void:
	if args["kind"] == &"pull_start":
		marks.pull_card(deck.card(id).get_global_rect())
		return
	marks.end_card_pull()
	if args["kind"] == &"pull_cancel":
		return
	var units: Array = _sent_by(id)
	if units.is_empty():
		_pick(picker.army(false) if id == EVERYONE else picker.of_type(TYPE_OF[id]), id)
		return
	main.game_map.selection_mgr.outrank_map_finger()
	_select(units)
	_held_as = id
	_fall_back(units)


func _aim(at: Vector2, target: Dictionary) -> void:
	marks.aim(_alive_dragged(), at, target.get("kind", &""), target.get("node"), main.hud.get_minimap_world(at).is_finite())


func _drop(target: Dictionary) -> void:
	var units: Array[Node2D] = _alive_dragged()
	if units.is_empty() or target.is_empty():
		return
	_select(units)
	var selection: SelectionManager = main.game_map.selection_mgr
	match target["kind"]:
		&"attack":
			selection.attack_command.emit(target["node"])
			selection.order_given.emit(TapRules.Order.ATTACK, target["node"])
		&"inside":
			_send_inside(units, target["node"])
		&"march":
			var seen: Dictionary = target.get("seen", {})
			var tile: Vector2i = seen.get("tile", main.game_map.world_to_tile(target["place"]))
			var away: bool = seen.is_empty() and _leads_away(target["place"])
			if away:
				main._dispatch_unit_movement(units, main.game_map.clamp_tile_to_map(tile), false, false, false)
			else:
				main._on_touch_attack_move_command(tile)
			selection.seen_name = str(seen.get("name", ""))
			selection.order_place = target["place"]
			selection.order_given.emit(TapRules.Order.RUN if away else TapRules.Order.MARCH, null)


func _send_inside(units: Array[Node2D], shelter: BuildingBase) -> void:
	var room: int = maxi(0, Garrison.capacity_of(shelter) - Garrison.count(shelter))
	var able: int = units.filter(func(unit: Node2D) -> bool: return Garrison.can_garrison_unit(unit, shelter)).size()
	if mini(room, able) == 0:
		deck.say("%s is full" % shelter.building_name if able > 0 else "Siege does not fit inside")
		return
	main.game_map.selection_mgr.garrison_command.emit(shelter)
	main.game_map.selection_mgr.order_given.emit(TapRules.Order.SHELTER, shelter)
	deck.say("%d go inside" % able if able <= room else "Room for %d. The others wait outside." % room)


## {"kind": &"march" | &"attack" | &"inside", "place": Vector2, "node": Node2D},
## or empty over the deck.
func _target_at(at: Vector2) -> Dictionary:
	var place: Vector2 = world_at(at)
	if not place.is_finite():
		return {}
	if not main.hud.get_minimap_world(at).is_finite():
		var selection: SelectionManager = main.game_map.selection_mgr
		var enemy: Node2D = selection.enemy_at(at)
		if enemy != null:
			return {"kind": &"attack", "place": place, "node": enemy}
		var shelter: BuildingBase = selection.own_building_at(at)
		if Garrison.accepts(shelter):
			return {"kind": &"inside", "place": place, "node": shelter}
		return {"kind": &"march", "place": place, "seen": selection.building_seen_at(place)}
	return {"kind": &"march", "place": place}


func _alive_dragged() -> Array[Node2D]:
	var living: Array[Node2D] = []
	for unit: Variant in _dragged:
		if picker.is_fighter(unit):
			living.append(unit)
	return living


# --- Falling back and going home ---

func _save_hurt() -> void:
	var trip: Dictionary = _send_home(picker.hurt(picker.census()))
	for home: BuildingBase in trip["towns"]:
		resting.rest(trip["towns"][home], home)
	var saved: Array = trip["sent"]
	if not saved.is_empty():
		main.game_map.selection_mgr.outrank_map_finger()
		_forget_falling(saved)
		main.game_map.stop_following(saved)
		_select(_picked().filter(func(unit: Node2D) -> bool: return unit not in saved))
		deck.say("%d hurt %s home%s" % [saved.size(), "runs" if saved.size() == 1 else "run", ". Enemies are there." if trip["danger"] else " to heal"])


## A short run along the way home, around the enemies; they stop there and fight
## whoever follows. Pulled again while they run they go on from there. Near a
## town they run right into it.
func _fall_back(units: Array) -> void:
	if units.is_empty():
		return
	var homes: Dictionary[BuildingBase, bool] = _homes()
	if homes.is_empty():
		deck.say("No town to fall back to")
		return
	var circles: Array[Vector3] = FallBack.dangers(main.game_map, (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1])
	var sent: int = 0
	var to_town: bool = true
	var danger: bool = false
	var goals: Dictionary[int, Vector2] = {}
	for group: Array in FallBack.groups(units):
		var men: Array[UnitBase] = []
		men.assign(group)
		var middle: UnitBase = RallyMode.middle_man(men)
		var from: Vector2 = _falling_back[middle.get_instance_id()] if is_falling_back(middle) else middle.global_position
		var home: BuildingBase = _best_home(homes, from)
		var exit: Dictionary = main._resolve_production_egress(home)
		if not exit["valid"]:
			continue
		var goal: Vector2i = exit["tile"]
		if FieldOrders.tiles_between(from, home.global_position) > FallBack.TOWN_TILES:
			goal = FallBack.stop(main.game_map, main.game_map.world_to_tile(from), goal, circles)
			to_town = false
		else:
			danger = danger or homes[home]
		if main._dispatch_unit_movement(men, goal, false, false, false) == 0:
			continue
		sent += men.size()
		for man: UnitBase in men:
			goals[man.get_instance_id()] = main.game_map.tile_to_world(goal)
	if sent == 0:
		deck.say("The way back is blocked")
		return
	main.game_map.selection_mgr.order_given.emit(TapRules.Order.BACK, null)
	_falling_back.merge(goals, true)
	var line: String = ("%d run%s into town." if to_town else "%d fall%s back.") % [sent, "s" if sent == 1 else ""]
	if danger:
		line += " Enemies are there."
	elif not to_town and _backs_told < HELP_PULLS:
		_backs_told += 1
		line += " Pull again to go farther."
	deck.say(line)


## He still runs where a pull down sent him.
func is_falling_back(unit: UnitBase) -> bool:
	return _falling_back.has(unit.get_instance_id()) and unit.current_state == UnitBase.State.MOVING and not unit.attack_move


func _forget_falling(units: Array) -> void:
	for unit: Node2D in units:
		_falling_back.erase(unit.get_instance_id())


## Each to the town that is best for him: {"sent": Array, "towns": {town: Array},
## "danger": enemies are at one of them}. If nobody can go the line says why.
func _send_home(units: Array) -> Dictionary:
	var trip: Dictionary = {"sent": [], "towns": {}, "danger": false}
	var towns: Dictionary[BuildingBase, Array] = {}
	var homes: Dictionary[BuildingBase, bool] = _homes()
	for unit: UnitBase in units:
		var home: BuildingBase = _best_home(homes, unit.global_position)
		if home == null:
			deck.say("No town to run to")
			return trip
		towns.get_or_add(home, []).append(unit)
	for home: BuildingBase in towns:
		if _send_running(towns[home], home):
			trip["towns"][home] = towns[home]
			trip["sent"].append_array(towns[home])
			trip["danger"] = trip["danger"] or homes[home]
	if trip["sent"].is_empty() and not towns.is_empty():
		deck.say("The way home is blocked")
	return trip


## A plain walk: nobody stops to fight.
func _send_running(units: Array, home: BuildingBase) -> bool:
	var exit: Dictionary = main._resolve_production_egress(home)
	return exit["valid"] and main._dispatch_unit_movement(units, exit["tile"], false, false, false) > 0


## The nearest Town Center that is not under attack, else the nearest.
func home_for(place: Vector2) -> BuildingBase:
	return _best_home(_homes(), place)


## Every Town Center that stands, and whether enemies are there.
func _homes() -> Dictionary[BuildingBase, bool]:
	var homes: Dictionary[BuildingBase, bool] = {}
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.building_type == BuildingData.BuildingType.TOWN_CENTER \
				and entry.state == BuildingBase.State.ACTIVE and entry.hp > 0:
			homes[entry] = entry.bell_active or Garrison._armed_enemy_near(entry, TOWN_DANGER_TILES)
	return homes


func _best_home(homes: Dictionary[BuildingBase, bool], place: Vector2) -> BuildingBase:
	var best: BuildingBase = null
	var best_score: Array = []
	for home: BuildingBase in homes:
		var score: Array = [homes[home], home.global_position.distance_squared_to(place)]
		if best == null or score < best_score:
			best = home
			best_score = score
	return best


# --- What a tap on the map means, says and shows ---

func _leads_away(place: Vector2) -> bool:
	var units: Array = _picked().filter(picker.is_fighter)
	if units.is_empty():
		return false
	var home: BuildingBase = home_for(PullBack.middle(units))
	return PullBack.leads_away(units, (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1],
		home.global_position if home != null else Vector2.INF, place)


func _on_order_given(order: TapRules.Order, target: Node2D) -> void:
	if order in [TapRules.Order.MARCH, TapRules.Order.ATTACK, TapRules.Order.RUN, TapRules.Order.NEXT, TapRules.Order.BACK]:
		_orders_given += 1
	if order != TapRules.Order.NEXT:
		_forget_falling(_picked())
	if order == TapRules.Order.RUN:
		_runs_told += 1
		deck.say("%s%s" % [_count("run"), " and %s not fight." % ("does" if _fighters().size() == 1 else "do") if _runs_told <= HELP_PULLS else "."])
	var enemy: bool = is_instance_valid(target) and (target is UnitBase or target is BuildingBase) and target.player_owner != 0
	# An enemy building out of sight, which they go to.
	var seen: String = main.game_map.selection_mgr.seen_name
	var site: Node2D = _site_first() if order == TapRules.Order.NEXT else null
	if site != null:
		deck.say("Next, after the %s." % ("Site" if site == main.game_map.sacred_site else "shrine"))
	elif order == TapRules.Order.NEXT and (enemy or not seen.is_empty() or _nexts_told < HELP_PULLS):
		_nexts_told += 1
		deck.say("Next: the %s." % (_name_of(target) if enemy else seen) if enemy or not seen.is_empty() else "They go there next. A tap sends them now.")
	if order == TapRules.Order.MARCH and not seen.is_empty():
		deck.say("Marching to the %s" % seen)
	elif order == TapRules.Order.MARCH and target == null:
		_say_march()
	marks.confirm(target if order not in [TapRules.Order.MARCH, TapRules.Order.RUN, TapRules.Order.BACK] else null)
	if order == TapRules.Order.RUN:
		marks.run(_fighters().size(), main.game_map.selection_mgr.order_place)
	if order == TapRules.Order.ATTACK and is_instance_valid(target):
		deck.say("Attacking the %s" % _name_of(target))
		_look_who_rested()
		if not _warriors_told and target is UnitBase and UnitAbilities.stops_charge(target) and not _rested.is_empty():
			_warriors_told = true
			deck.say("Warriors stop a charge.")


## What they take before they go on.
func _site_first() -> Node2D:
	for unit: Node2D in _picked().filter(picker.is_fighter):
		var site: Node2D = NextOrders.site_in_hand(unit)
		if site != null:
			return site
	return null


func _fighters() -> Array:
	return _picked().filter(picker.is_fighter)


## "9 run", "1 runs", "9 march".
func _count(verb: String) -> String:
	var men: int = _fighters().size()
	return "%d %s%s" % [men, verb, ("es" if verb.ends_with("ch") else "s") if men == 1 else ""]


## What one cannot see: who marches when nobody of them is on the screen, that
## who marches out of a fight goes on fighting, and that Riders sent past a melee
## get stuck in it.
func _say_march() -> void:
	var men: Array = _fighters()
	if men.is_empty():
		return
	var fight: Dictionary = PullBack.fight_of(men, (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1])
	if fight.is_empty():
		if not main.game_map.selection_mgr.is_picked_in_view():
			deck.say(_count("march") + " there.")
	elif _rides_told < HELP_PULLS and men.all(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.CAVALRY) \
			and FieldOrders.tiles_between(main.game_map.selection_mgr.order_place, fight["center"]) > RIDE_PAST_TILES:
		_rides_told += 1
		deck.say(_count("march") + " and fight. Pull down: they run.")
	else:
		deck.say(_count("march") + " and fight%s." % ("s" if men.size() == 1 else ""))


func _name_of(enemy: Node2D) -> String:
	return enemy.get_unit_type() if enemy is UnitBase else enemy.building_name


## One line about something one cannot pick.
func _tell(node: Node2D) -> void:
	if node is UnitBase:
		deck.say("Enemy %s. %d of %d health." % [node.get_unit_type(), ceili(node.hp), ceili(node.max_hp)])
	elif node.is_in_group("sacred_sites"):
		deck.say({0: "Sacred Site. It is yours. Keep soldiers on it.", 1: "Sacred Site. The enemy holds it."}.get(node.get_player_id(),
			"Sacred Site. Send soldiers to take it."))
	elif node is WildlifeNode:
		deck.say("%s. %d food left." % [String(node.kind).capitalize(), node.remaining])
	elif node is BuildingBase:
		deck.say("Enemy %s. %d of %d health." % [node.building_name, ceili(node.hp), ceili(node.max_hp)])
	elif node is ResourceNode:
		deck.say("%d %s left here." % [node.remaining, node.resource_type])
