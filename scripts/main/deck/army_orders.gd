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

static var _orders_given: int = 0
static var _runs_told: int = 0
static var _nexts_told: int = 0
static var _charges_told: int = 0

var picker := ArmyPicker.new()
var resting: Resting
var marks: OrderMarks
var _dragged: Array[Node2D] = []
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
	selection.told.connect(_tell)
	selection.order_given.connect(_on_order_given)
	selection.pulling.connect(marks.pull)


func handle(id: StringName, args: Dictionary) -> void:
	var kind: StringName = args["kind"]
	if kind in [&"drag_start", &"drag_move", &"drop", &"drag_cancel"]:
		_drag(id, args)
	elif TYPE_OF.has(id):
		if kind == &"down":
			_pick(picker.of_type(TYPE_OF[id], _help()))
	elif id == &"army:all" and kind in [&"tap", &"hold"]:
		_pick(picker.army(kind == &"hold", _help()))
	elif id == &"army:hurt" and kind == &"tap":
		_save_hurt()


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["army"] = picker.numbers(_picked())
	# -1 without Chevaliers among the picked, else how far the best one has rested.
	snapshot["army"]["charge"] = UnitAbilities.recharge_fraction(_picked()) if UnitAbilities.has_charge(_picked()) else -1.0


func tick() -> void:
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
		deck.say("%s picked.%s" % [who, _help()])
	elif workers > 0:
		deck.say("%s picked. Tap food, a tree or gold." % ("Villager" if workers == 1 else "%d Villagers" % workers))
	elif not selected.is_empty() and selected[0] is UnitBase and selected[0].player_owner == 0:
		var scout: bool = selected[0].unit_type == UnitData.UnitType.SCOUT
		deck.say("Scout picked. Tap a place. Press another and pull up to add it." if scout else "%s picked. Tap a place." % selected[0].get_unit_type())


# --- Picking ---

func _picked() -> Array[Node2D]:
	return main.game_map.selection_mgr.selected


func _pick(choice: Dictionary) -> void:
	if not choice["units"].is_empty():
		_select(choice["units"])
	deck.say(choice["line"])


func _select(units: Array) -> void:
	var nodes: Array[Node2D] = []
	nodes.assign(units)
	if nodes != _picked():
		main.game_map.selection_mgr.select_many(nodes)


## Two quick thumbs: Army is still down when the map tap lifts. The tap is an
## order for the army, so Army picks now and its own lifting does nothing.
func _finish_army_press() -> void:
	var army: DeckCard = deck.card(&"army:all")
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
			_dragged.clear()
			if id == &"army:all":
				_dragged.assign(picker.army(deck.card(id).has_fired(), "")["units"])
				# Held a moment ago: everyone who was picked goes, not only the group in view.
				if _dragged.all(func(unit: Node2D) -> bool: return unit in _picked()):
					_dragged.assign(_picked().filter(picker.is_fighter))
			elif TYPE_OF.has(id):
				_dragged.assign(picker.of_type(TYPE_OF[id], "")["units"])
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
			_dragged.clear()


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
	var towns: Dictionary[BuildingBase, Array] = {}
	for unit: UnitBase in picker.hurt(picker.census()):
		var home: BuildingBase = home_for(unit.global_position)
		if home == null:
			deck.say("No town to run to")
			return
		towns.get_or_add(home, []).append(unit)
	var saved: Array = []
	for home: BuildingBase in towns:
		if _send_running(towns[home], home):
			resting.rest(towns[home], home)
			saved.append_array(towns[home])
	if not saved.is_empty():
		_select(_picked().filter(func(unit: Node2D) -> bool: return unit not in saved))
		deck.say("%d hurt %s home to heal" % [saved.size(), "runs" if saved.size() == 1 else "run"])
	elif not towns.is_empty():
		deck.say("The way home is blocked")


## A plain walk: nobody stops to fight.
func _send_running(units: Array, home: BuildingBase) -> bool:
	var exit: Dictionary = main._resolve_production_egress(home)
	return exit["valid"] and main._dispatch_unit_movement(units, exit["tile"], false, false, false) > 0


## The nearest Town Center that is not under attack, else the nearest.
func home_for(place: Vector2) -> BuildingBase:
	var best: BuildingBase = null
	var best_score: Array = []
	for entry: Variant in main._player_buildings[0]:
		if not is_instance_valid(entry) or entry.building_type != BuildingData.BuildingType.TOWN_CENTER \
				or entry.state != BuildingBase.State.ACTIVE or entry.hp <= 0:
			continue
		var score: Array = [entry.bell_active or Garrison._armed_enemy_near(entry, TOWN_DANGER_TILES), entry.global_position.distance_squared_to(place)]
		if best == null or score < best_score:
			best = entry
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
	marks.confirm(target if order not in [TapRules.Order.MARCH, TapRules.Order.RUN] else null)
	if order == TapRules.Order.ATTACK and is_instance_valid(target):
		deck.say("Attacking the %s" % _name_of(target))
		_look_who_rested()
		if not _warriors_told and target is UnitBase and UnitAbilities.stops_charge(target) and not _rested.is_empty():
			_warriors_told = true
			deck.say("Warriors stop a charge.")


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
