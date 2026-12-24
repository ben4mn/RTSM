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

static var _orders_given: int = 0
static var _runs_told: int = 0
static var _nexts_told: int = 0
static var _rides_told: int = 0
static var _charges_told: int = 0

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
## Who was picked before, to tell a new pick from one of them leaving.
var _known: Array[Node2D] = []
## The picked Riders who could charge a moment ago.
var _rested: Array = []
## Once in a match the line says who stops a charge.
var _warriors_told: bool = false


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
	selection.run_home = func() -> void: _run_home(_picked().filter(picker.is_fighter))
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
			_pick(picker.of_type(TYPE_OF[id], _help()), id)
	elif id == EVERYONE and kind in [&"tap", &"hold"]:
		_pick(picker.army(kind == &"hold", _help()), id)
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
	if not _picking and not main.game_map.selection_mgr.is_selection_cleanup():
		_held_as = &""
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
		deck.say("Scout picked. Tap a place. Press another and pull up to add it." if scout else "%s picked. Tap a place." % selected[0].get_unit_type())


# --- Picking ---

func _picked() -> Array[Node2D]:
	return main.game_map.selection_mgr.selected


func _pick(choice: Dictionary, id: StringName) -> void:
	if not choice["units"].is_empty():
		_select(choice["units"])
		_held_as = id
	deck.say(choice["line"])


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
## order for the army, so Army picks now and its own lifting does nothing.
func _finish_army_press() -> void:
	var army: DeckCard = deck.card(EVERYONE)
	if army.is_held() and not army.has_fired() and not army.is_dragging():
		army.consume_press()
		army.press(&"tap")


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
	if TYPE_OF.has(id):
		return picker.of_type(TYPE_OF[id], "")["units"]
	var units: Array = picker.army(deck.card(id).has_fired(), "")["units"]
	# Held a moment ago: everyone who was picked goes, not only the group in view.
	if units.all(func(unit: Node2D) -> bool: return unit in _picked()):
		return _picked().filter(picker.is_fighter)
	return units


## A short stroke down that began on the button: those run home.
func _pull_off(id: StringName, args: Dictionary) -> void:
	if args["kind"] == &"pull_start":
		marks.pull_card(deck.card(id).get_global_rect())
		return
	marks.end_card_pull()
	if args["kind"] == &"pull_cancel":
		return
	var units: Array = _sent_by(id)
	if units.is_empty():
		_pick(picker.army(false, "") if id == EVERYONE else picker.of_type(TYPE_OF[id], ""), id)
		return
	_select(units)
	_held_as = id
	_run_home(units)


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
			var tile: Vector2i = main.game_map.world_to_tile(target["place"])
			var away: bool = _leads_away(target["place"])
			if away:
				main._dispatch_unit_movement(units, main.game_map.clamp_tile_to_map(tile), false, false, false)
			else:
				main._on_touch_attack_move_command(tile)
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
	return {"kind": &"march", "place": place}


func _alive_dragged() -> Array[Node2D]:
	var living: Array[Node2D] = []
	for unit: Variant in _dragged:
		if picker.is_fighter(unit):
			living.append(unit)
	return living


# --- Going home ---

func _save_hurt() -> void:
	var trip: Dictionary = _send_home(picker.hurt(picker.census()))
	for home: BuildingBase in trip["towns"]:
		resting.rest(trip["towns"][home], home)
	var saved: Array = trip["sent"]
	if not saved.is_empty():
		_select(_picked().filter(func(unit: Node2D) -> bool: return unit not in saved))
		deck.say("%d hurt %s home%s" % [saved.size(), "runs" if saved.size() == 1 else "run", ". Enemies are there." if trip["danger"] else " to heal"])


## An order like a pull down on the ground, only that they know where to.
func _run_home(units: Array) -> void:
	var trip: Dictionary = _send_home(units)
	var sent: int = trip["sent"].size()
	if sent == 0:
		return
	main.game_map.selection_mgr.order_given.emit(TapRules.Order.RUN, null)
	deck.say("%d %s home.%s" % [sent, "runs" if sent == 1 else "run", " Enemies are there." if trip["danger"] else " They do not fight."])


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
	if order in [TapRules.Order.MARCH, TapRules.Order.ATTACK, TapRules.Order.RUN, TapRules.Order.NEXT]:
		_orders_given += 1
	if order == TapRules.Order.RUN and _runs_told < HELP_PULLS:
		_runs_told += 1
		deck.say("They run and do not fight.")
	var enemy: bool = is_instance_valid(target) and (target is UnitBase or target is BuildingBase) and target.player_owner != 0
	if order == TapRules.Order.NEXT and (enemy or _nexts_told < HELP_PULLS):
		_nexts_told += 1
		deck.say("Next: the %s." % _name_of(target) if enemy else "They go there next. A tap sends them now.")
	if order == TapRules.Order.MARCH and target == null:
		_say_march()
	marks.confirm(target if order not in [TapRules.Order.MARCH, TapRules.Order.RUN] else null)
	if order == TapRules.Order.ATTACK and is_instance_valid(target):
		deck.say("Attacking the %s" % _name_of(target))
		_look_who_rested()
		if not _warriors_told and target is UnitBase and UnitAbilities.stops_charge(target) and not _rested.is_empty():
			_warriors_told = true
			deck.say("Warriors stop a charge.")


## Two things one cannot see: that Riders sent past a melee get stuck in it, and
## who marches when nobody of them is on the screen.
func _say_march() -> void:
	var men: Array = _picked().filter(picker.is_fighter)
	if men.is_empty():
		return
	if not main.game_map.selection_mgr.is_picked_in_view():
		deck.say("%d %s there." % [men.size(), "marches" if men.size() == 1 else "march"])
	elif _rides_told < HELP_PULLS and men.all(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.CAVALRY):
		var fight: Dictionary = PullBack.fight_of(men, (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1])
		if not fight.is_empty() and men.any(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.move_target, fight["center"]) > RIDE_PAST_TILES):
			_rides_told += 1
			deck.say("Pull down to ride there.")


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
