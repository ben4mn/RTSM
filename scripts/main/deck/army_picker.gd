class_name ArmyPicker
extends RefCounted
## Who a button picks, and the sentence that says who was left out.
## It reads the soldiers, never what is picked now (Half excepted).

const TYPES: Array[int] = [UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.SIEGE]
## Up from the feet: a man whose body shows at the bottom edge counts as seen.
const BODY := Vector2(0, -20)
const HELP_TAP := " Tap a place or an enemy."
const HELP_PULL := " Pull up: go there next. Pull down: run."
## A free man this near to somebody who is taken belongs to the same group.
const GROUP_TILES := 8.0

var main: Node2D
var orders: DeckOrders
var resting: Resting
## The two halves of the last split. A second tap on Half gives the other one.
var _halves: Array[Array] = []
## Who came to stand at the Sacred Site. He keeps his post while he fights there
## by himself, until you give him an order.
var _posts: Dictionary[int, bool] = {}


func setup(for_main: Node2D, for_orders: DeckOrders, for_resting: Resting) -> void:
	main = for_main
	orders = for_orders
	resting = for_resting


## Everybody sorted once:
##   all      living fighters on the field
##   resting  sent home to heal
##   guards   ready, stand in the ring of the Sacred Site without a newer order
##   free     ready and no guard, wherever they are
##   here     ready and in view, guards too, and the free ones of their group
##            who stand outside the view
func census() -> Dictionary:
	var sorted: Dictionary = {"all": [], "resting": [], "guards": [], "free": [], "here": []}
	var site: Variant = main.game_map.sacred_site
	var reach: float = site.get_capture_radius_world() if is_instance_valid(site) else 0.0
	var outside: Array[UnitBase] = []
	var posts: Dictionary[int, bool] = {}
	for entry: Variant in main._player_units[0]:
		if not is_fighter(entry):
			continue
		sorted["all"].append(entry)
		var id: int = entry.get_instance_id()
		if reach > 0.0 and _is_at_post(entry, site.global_position, reach):
			posts[id] = true
		if resting.is_resting(entry):
			sorted["resting"].append(entry)
			continue
		var guard: bool = posts.has(id)
		sorted["guards" if guard else "free"].append(entry)
		if is_seen(entry):
			sorted["here"].append(entry)
		elif not guard:
			outside.append(entry)
	_posts = posts
	_add_group(sorted["here"], outside)
	return sorted


func _is_at_post(unit: UnitBase, site: Vector2, reach: float) -> bool:
	match unit.current_state:
		UnitBase.State.IDLE:
			return unit.global_position.distance_to(site) <= reach
		UnitBase.State.ATTACKING:
			return _posts.has(unit.get_instance_id()) and not unit._forced_attack
		UnitBase.State.MOVING:  # Back from a short chase.
			return _posts.has(unit.get_instance_id()) and unit.move_target.distance_to(site) <= reach
	return false


func is_seen(unit: UnitBase) -> bool:
	var feet: Vector2 = unit.get_visual_position()
	return orders.is_in_view(feet) or orders.is_in_view(feet + BODY)


## Moves everybody from `outside` who stands near one of `taken`, then who
## stands near those, until nobody is added.
func _add_group(taken: Array, outside: Array[UnitBase]) -> void:
	var next: int = 0
	while next < taken.size() and not outside.is_empty():
		var place: Vector2 = taken[next].global_position
		next += 1
		for index: int in range(outside.size() - 1, -1, -1):
			if FieldOrders.tiles_between(place, outside[index].global_position) <= GROUP_TILES:
				taken.append(outside[index])
				outside.remove_at(index)


func is_fighter(entry: Variant) -> bool:
	return main._is_live_owned_fighter(entry) and entry.current_state != UnitBase.State.GARRISONED


## {"units": Array, "line": String}. `everyone` is a held Army button: those a
## tap picks and every free one elsewhere.
## `help`: how the sentence ends, or "".
func army(everyone: bool, help: String) -> Dictionary:
	var who: Dictionary = census()
	if who["all"].is_empty():
		return {"units": [], "line": "No soldiers yet. Train some first."}
	var nobody_here: bool = not everyone and who["here"].is_empty()
	var units: Array = who["here"]
	if everyone or nobody_here:
		units = everybody(who)
	if units.is_empty():
		if who["guards"].is_empty():
			return {"units": [], "line": "All %d are healing. Tap one to pick him." % who["resting"].size()}
		return {"units": who["guards"], "line": "%d at the Site picked. No one else is free." % who["guards"].size()}
	var free_left: int = _without(who["free"], units)
	var guards_left: int = _without(who["guards"], units)
	var healing: int = who["resting"].size()
	var line: String = ""
	if free_left > 0:
		line = "%d here. Hold Army for %d." % [units.size(), everybody(who).size()]
	elif healing > 0 and guards_left == 0:
		return {"units": units, "line": "%d ready, %d healing.%s" % [units.size(), healing, help]}
	else:
		line = "%d picked.%s" % [units.size(), " No one here." if nobody_here else ""]
	if guards_left > 0:
		line += " %d %s at the Site." % [guards_left, "stays" if guards_left == 1 else "stay"]
	elif healing > 0:
		line += " %d healing." % healing
	elif free_left == 0 and not nobody_here:
		line += help
	return {"units": units, "line": line}


func everybody(who: Dictionary) -> Array:
	var here: Array = who["here"]
	var known: Dictionary = {}
	for unit: UnitBase in here:
		known[unit] = true
	return here + who["free"].filter(func(unit: UnitBase) -> bool: return not known.has(unit))


## One type: those of the group in view, else every free one.
func of_type(type: int, help: String) -> Dictionary:
	var who: Dictionary = census()
	var units: Array = _type_from(who, type)
	if not units.is_empty():
		return {"units": units, "line": "%s picked.%s" % [name_of(type, units.size()), help]}
	var guards: int = _count(who["guards"], type)
	if guards > 0:
		return {"units": [], "line": "%s at the Site. Look there to pick them." % name_of(type, guards)}
	var healing: int = _count(who["resting"], type)
	return {"units": [], "line": "%s healing." % name_of(type, healing) if healing > 0 else "No %s left." % DeckWords.PLAIN[type][1]}


## Half of each type; the other half while the soldiers are still the same.
func half(picked: Array[Node2D]) -> Dictionary:
	var other: Array[Node2D] = _other_half(picked)
	if other.is_empty():
		var kept: Array[Node2D] = main._balanced_half(picked)
		if kept.is_empty():
			return {"units": [], "line": "One soldier has no half."}
		_halves = [kept, picked.filter(func(unit: Node2D) -> bool: return unit not in kept)]
		return {"units": kept, "line": "%d picked. Tap Half for the other %d." % [kept.size(), picked.size() - kept.size()]}
	return {"units": other, "line": "The other half. %d picked." % other.size()}


## Of the group in view, those with a red health bar.
func hurt(who: Dictionary) -> Array:
	return who["here"].filter(func(unit: UnitBase) -> bool: return unit.hp <= unit.max_hp * UnitBase.RED_HEALTH_SHARE)


## What the pads draw from: {free (the men at the site too while you see them), hurt, half, whole: everybody Army would pick
## is picked, types {type: {have, picked, would}}}
func numbers(picked: Array[Node2D]) -> Dictionary:
	var who: Dictionary = census()
	var types: Dictionary = {}
	for type: int in TYPES:
		types[type] = {"have": _count(who["all"], type), "would": _type_from(who, type).size(), "picked": 0}
	var fighters: int = 0
	for entry: Variant in picked:
		if is_fighter(entry):
			fighters += 1
			if types.has(entry.unit_type):
				types[entry.unit_type]["picked"] += 1
	var other: int = _other_half(picked).size()
	var taken: Array = who["here"] if not who["here"].is_empty() else who["free"] if not who["free"].is_empty() else who["guards"]
	return {"free": who["free"].size() + _without(who["here"], who["free"]), "hurt": hurt(who).size(), "whole": fighters > 0 and _without(taken, picked) == 0,
		"half": other if other > 0 else floori(fighters * 0.5), "types": types}


static func name_of(type: int, count: int) -> String:
	return "%d %s" % [count, DeckWords.PLAIN[type][0 if count == 1 else 1]]


func _type_from(who: Dictionary, type: int) -> Array:
	var is_type: Callable = func(unit: UnitBase) -> bool: return unit.unit_type == type
	var here: Array = who["here"].filter(is_type)
	return here if not here.is_empty() else who["free"].filter(is_type)


func _count(units: Array, type: int) -> int:
	return units.reduce(func(sum: int, unit: UnitBase) -> int: return sum + int(unit.unit_type == type), 0)


func _without(units: Array, taken: Array) -> int:
	var known: Dictionary = {}
	for unit: UnitBase in taken:
		known[unit] = true
	return units.reduce(func(sum: int, unit: UnitBase) -> int: return sum + int(not known.has(unit)), 0)


func _other_half(picked: Array[Node2D]) -> Array[Node2D]:
	for index: int in _halves.size():
		var mine: Array[Node2D] = _alive(_halves[index])
		if not mine.is_empty() and mine.size() == picked.size() and mine.all(func(unit: Node2D) -> bool: return unit in picked):
			return _alive(_halves[1 - index])
	return []


func _alive(units: Array) -> Array[Node2D]:
	var living: Array[Node2D] = []
	for unit: Variant in units:
		if is_fighter(unit) and not resting.is_resting(unit):
			living.append(unit)
	return living
