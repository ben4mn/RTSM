class_name ArmyPicker
extends RefCounted
## Who a button picks, and the sentence that says who was left out.
## It reads the soldiers, never what is picked now.

const TYPES: Array[int] = [UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.SIEGE]
## Up from the feet: a man whose body shows at the bottom edge counts as seen.
const BODY := Vector2(0, -20)
const HELP_TAP := " Tap a place or an enemy."
const HELP_PULL := " On the map: press a place and pull up. They go there next."
## While you watch a fight.
const HELP_RUN := " Press the ground behind them and pull down. They run there."
## A free man this near to somebody who is taken belongs to the same group.
const GROUP_TILES := 8.0

var main: Node2D
var orders: DeckOrders
var resting: Resting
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
	var viewport: Viewport = main.get_viewport()
	var view: Rect2 = viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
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
		if is_seen(entry, view):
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


## `view` is the part of the world on the screen.
func is_seen(unit: UnitBase, view: Rect2) -> bool:
	var feet: Vector2 = unit.get_visual_position()
	return view.has_point(feet) or view.has_point(feet + BODY)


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


## Who a single man with a name is, "" for anybody else.
static func hero_line(units: Array) -> String:
	if units.size() != 1 or not units[0] is UnitBase or units[0].hero_name.is_empty():
		return ""
	return "%s picked. %d kills." % [units[0].hero_name, units[0].kills]


## One type: those of the group in view, else every free one.
func of_type(type: int, help: String) -> Dictionary:
	var who: Dictionary = census()
	var units: Array = _type_from(who, type)
	if not units.is_empty():
		var hero: String = hero_line(units)
		return {"units": units, "line": hero if hero != "" else "%s picked.%s" % [name_of(type, units.size()), help]}
	var guards: int = _count(who["guards"], type)
	if guards > 0:
		return {"units": [], "line": "%s at the Site. Look there to pick them." % name_of(type, guards)}
	var healing: int = _count(who["resting"], type)
	return {"units": [], "line": "%s healing." % name_of(type, healing) if healing > 0 else "No %s left." % DeckWords.PLAIN[type][1]}


## Of the group in view, those with a red health bar.
func hurt(who: Dictionary) -> Array:
	return who["here"].filter(func(unit: UnitBase) -> bool: return unit.hp <= unit.max_hp * UnitBase.RED_HEALTH_SHARE)


## What the pads draw from: {all, free (the men at the site too while you see them),
## whole: exactly those are picked, hurt, types {type: {have, picked, would}}}
func numbers(who: Dictionary, picked: Array[Node2D]) -> Dictionary:
	var have: Dictionary[int, int] = _count_types(who["all"])
	var here: Dictionary[int, int] = _count_types(who["here"])
	var free: Dictionary[int, int] = _count_types(who["free"])
	var in_hand: Dictionary = {}
	for entry: Variant in picked:
		if is_fighter(entry):
			in_hand[entry] = true
	var held: Dictionary[int, int] = _count_types(in_hand.keys())
	var types: Dictionary = {}
	for type: int in TYPES:
		types[type] = {"have": have[type], "would": here[type] if here[type] > 0 else free[type], "picked": held[type]}
	var counted: Array = everybody(who)
	return {"all": who["all"].size(), "free": counted.size(), "hurt": hurt(who).size(), "types": types,
		"whole": not counted.is_empty() and in_hand.size() == counted.size() and counted.all(func(unit: UnitBase) -> bool: return in_hand.has(unit))}


func _count_types(units: Array) -> Dictionary[int, int]:
	var count: Dictionary[int, int] = {}
	for type: int in TYPES:
		count[type] = 0
	for unit: UnitBase in units:
		if count.has(unit.unit_type):
			count[unit.unit_type] += 1
	return count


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
