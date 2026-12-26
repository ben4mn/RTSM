class_name ArmyPicker
extends RefCounted
## Who a button picks, and the sentence that says who was left out.
## It reads the soldiers, never what is picked now.

const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
const TYPES: Array[int] = [UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.SIEGE]
## Up from the feet: a man whose body shows at the bottom edge counts as seen.
const BODY := Vector2(0, -20)
const HELP_TAP := " Tap a place, an enemy or the small map."
const HELP_PULL := " Pull up on a place: they attack all the way."
## While you watch a fight.
const HELP_RUN := " Pull down on them: they fall back."
## A free man this near to somebody who is taken belongs to the same group.
const GROUP_TILES := 8.0
const ANY_TYPE := -1
## A man or two at the edge are no army: a tap on Army then takes the largest group.
const GROUP_LEAST := 3
## Of the taken: enough of them in view. Of the army: those in view are meant.
const NEAR_SHARE := 1.0 / 3.0
## And for Army they are not much fewer than the largest group you do not see: a few
## recruits at home are no army.
const MAIN_SHARE := 0.5
## Who stands no farther outside the picture than this share of its width is beside it.
const BESIDE_SHARE := 0.25
## Save hurt, pressed before anybody is red, takes those with no more health than this.
const WOUNDED_SHARE := 0.6
## So many at a shrine stand guard there. More are an army that rests. In the ring of
## the Sacred Site so many of those who are there.
const SHRINE_GUARDS := 3
const SITE_GUARDS := 3
## Guards who stand among others stay when with them there are at least so many times as
## many. Who guards a place by himself stays as soon as a few others are in view.
const STAY_LEAST := 3
## Whoever stands at the Sacred Site guards it from this long before it opens.
const SITE_LEAD_SECONDS := 60.0
## Who is on his way to a place farther than this from where the others stand is with
## them no more.
const PASSING_TILES := 10.0
## With a smaller share of the taken this near to each other the line says so.
const TOGETHER_SHARE := 2.0 / 3.0

var main: Node2D
var orders: DeckOrders
var resting: Resting
## (men) -> bool: the view shows somewhere to send them, so it stays.
var is_goal: Callable = func(_men: Array) -> bool: return false
## Who came to stand guard, by instance id: [the Sacred Site or shrine, how many
## orders he had then, whether he has been there]. He keeps his post while he fights
## there by himself, until you give him an order. Who has to fight on his way is none.
var _posts: Dictionary[int, Array] = {}


func setup(for_main: Node2D, for_orders: DeckOrders, for_resting: Resting) -> void:
	main = for_main
	orders = for_orders
	resting = for_resting


## Everybody sorted once:
##   all      living fighters on the field
##   resting  sent home to heal
##   guards   ready, stand in the ring of the Sacred Site or a shrine without a
##            newer order, or are the few on their way to a shrine, or to the Site
##            long before it opens
##   free     ready and no guard, wherever they are
##   here     ready and on the screen, guards too, and the free ones of their
##            group who stand outside
##   groups   guards and free by who stands together: [{men, seen, shown, beside,
##            fights, posted}], the largest first. `seen`: those no button lies on.
##            `shown`: all on the screen. `beside`: one of them is there or a little
##            outside. `posted`: guards one does not see
func census() -> Dictionary:
	var sorted: Dictionary = {"all": [], "resting": [], "guards": [], "free": [], "here": [], "groups": [], "tapped": {}}
	var outside: Array[UnitBase] = []
	var posts: Dictionary[int, Array] = _find_guards()
	var view: Rect2 = get_view()
	for entry: Variant in main._player_units[0]:
		if not is_fighter(entry):
			continue
		sorted["all"].append(entry)
		if resting.is_resting(entry):
			sorted["resting"].append(entry)
			continue
		var guard: bool = posts.has(entry.get_instance_id())
		sorted["guards" if guard else "free"].append(entry)
		if is_seen(entry, view):
			sorted["here"].append(entry)
		elif not guard:
			outside.append(entry)
	_posts = posts
	add_group(sorted["here"], outside)
	sorted["groups"] = _groups(sorted["free"], sorted["guards"])
	return sorted


func _groups(free: Array, guards: Array) -> Array[Dictionary]:
	var on_guard: Dictionary = {}
	for unit: UnitBase in guards:
		on_guard[unit] = true
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	var covers: Array[Rect2] = look.covers()
	var field: Rect2 = look.field()
	var screen: Transform2D = main.get_viewport().get_canvas_transform()
	var view: Rect2 = get_view()
	var around: Rect2 = view.grow(view.size.x * BESIDE_SHARE)
	var groups: Array[Dictionary] = []
	for men: Array in split(free + guards):
		var seen: Dictionary = {}
		var shown: Dictionary = {}
		var guard_seen: bool = false
		var beside: bool = men.any(func(unit: UnitBase) -> bool: return around.has_point(unit.get_visual_position()))
		for unit: UnitBase in men:
			if LookRules.is_clear(screen * (unit.get_visual_position() + BODY), field, covers):
				seen[unit] = true
				guard_seen = guard_seen or on_guard.has(unit)
			if is_seen(unit, view):
				shown[unit] = true
		# Who only passes by does not take the guards along. Where most stand guard the
		# few beside them belong to them.
		var held: Array = men.filter(func(unit: UnitBase) -> bool: return on_guard.has(unit))
		# In a battle at their post they are part of the army.
		var battle: bool = _is_battle(men)
		var posted: bool = not guard_seen and not held.is_empty() and not (battle and held.size() < men.size())
		if posted and (not seen.is_empty() or held.size() * STAY_LEAST <= men.size()):
			groups.append({"men": held, "seen": {}, "shown": {}, "beside": beside, "fights": _is_fighting(held), "battle": false, "posted": true})
			men = men.filter(func(unit: UnitBase) -> bool: return not on_guard.has(unit))
			for unit: UnitBase in held:
				shown.erase(unit)
			posted = false
		elif posted and held.size() * 2 <= men.size():
			# Too few for anybody to stay, the same as when one sees them.
			posted = false
		groups.append({"men": men, "seen": seen, "shown": {} if posted else shown, "beside": beside, "fights": _is_fighting(men), "battle": battle, "posted": posted})
	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["men"].size() > b["men"].size())
	return groups


static func _is_fighting(men: Array) -> bool:
	return men.any(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING)


## A third of them strike: more than one who drives somebody away.
static func _is_battle(men: Array) -> bool:
	return men.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING).size() * STAY_LEAST >= men.size()


## By who stands within GROUP_TILES of whom.
static func split(units: Array) -> Array[Array]:
	var left: Array = units.duplicate()
	var spots: PackedVector2Array = []
	for unit: UnitBase in left:
		spots.append(FieldOrders.on_ground(unit.global_position))
	var found: Array[Array] = []
	while not left.is_empty():
		var group: Array = [left.pop_back()]
		var places: PackedVector2Array = [spots[-1]]
		spots.resize(spots.size() - 1)
		var next: int = 0
		while next < group.size():
			var place: Vector2 = places[next]
			next += 1
			for index: int in range(left.size() - 1, -1, -1):
				if place.distance_squared_to(spots[index]) <= GROUP_TILES * GROUP_TILES:
					group.append(left[index])
					places.append(spots[index])
					left.remove_at(index)
					spots.remove_at(index)
		found.append(group)
	return found


func _find_guards() -> Dictionary[int, Array]:
	var fighters: Array = main._player_units[0].filter(is_fighter)
	var posts: Dictionary[int, Array] = {}
	var site: Variant = main.game_map.sacred_site
	var shrines: Array = main.game_map.shrines
	if is_instance_valid(site) and site.victory_wake_remaining() <= SITE_LEAD_SECONDS:
		for unit: UnitBase in _who_holds(fighters.filter(_is_at_post.bind(site)), site):
			posts[unit.get_instance_id()] = [site, unit.orders_given, true]
	else:
		# Until then a few take and keep it as they do a shrine.
		shrines = shrines + [site]
	for shrine: Variant in shrines:
		if not is_instance_valid(shrine):
			continue
		var few: bool = fighters.filter(_belongs_to.bind(shrine)).size() <= SHRINE_GUARDS
		var there: Array = fighters.filter(_is_at_post.bind(shrine))
		# An army that stands or fights beside it makes the few you send there no fewer.
		var sent: Array = fighters.filter(_is_sent_to.bind(shrine))
		var few_sent: bool = sent.size() + there.filter(func(unit: UnitBase) -> bool: return unit not in sent).size() <= SHRINE_GUARDS
		for unit: UnitBase in there:
			var before: Array = _posts.get(unit.get_instance_id(), [null, 0])
			if few or before[0] == shrine and before[1] == unit.orders_given:
				posts[unit.get_instance_id()] = [shrine, unit.orders_given, true]
		for unit: UnitBase in (sent if few_sent else []):
			if unit.current_state == UnitBase.State.MOVING and not posts.has(unit.get_instance_id()):
				posts[unit.get_instance_id()] = [shrine, unit.orders_given, _is_at_post(unit, shrine)]
	return posts


## Of all who stand there these few hold it: those who did before, then who is
## nearest to its middle.
func _who_holds(men: Array, site: Node2D) -> Array:
	if men.size() <= SITE_GUARDS:
		return men
	var ranks: Dictionary[UnitBase, Array] = {}
	for unit: UnitBase in men:
		ranks[unit] = [int(unit.unit_type == UnitData.UnitType.SIEGE), int(not _is_posted(unit, site)), unit.global_position.distance_squared_to(site.global_position)]
	var few: Array = men.duplicate()
	few.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return ranks[a] < ranks[b])
	return few.slice(0, SITE_GUARDS)


func _is_at_post(unit: UnitBase, site: Node2D) -> bool:
	var reach: float = site.get_capture_radius_world()
	var inside: bool = unit.global_position.distance_to(site.global_position) <= reach
	match unit.current_state:
		UnitBase.State.IDLE:
			return inside
		UnitBase.State.ATTACKING:
			# Sent there to fight, he holds the Site as well while he stands in its ring.
			return inside or _is_posted(unit, site) and not unit._forced_attack
		UnitBase.State.MOVING:  # Back from a short chase.
			return (inside or _is_posted(unit, site)) and unit.move_target.distance_to(site.global_position) <= reach
	return false


## On his way to take it, or in a fight on that way.
func _is_sent_to(unit: UnitBase, site: Node2D) -> bool:
	return unit.current_state in [UnitBase.State.MOVING, UnitBase.State.ATTACKING] and unit.attack_move and unit.move_target.distance_to(site.global_position) <= site.get_capture_radius_world()


func _is_posted(unit: UnitBase, site: Node2D) -> bool:
	var post: Array = _posts.get(unit.get_instance_id(), [null, 0, false])
	return post[0] == site and post[2]


## He stands near this shrine or is on his way there.
func _belongs_to(unit: UnitBase, shrine: Node2D) -> bool:
	return FieldOrders.tiles_between(unit.global_position, shrine.global_position) <= GROUP_TILES \
		or unit.current_state == UnitBase.State.MOVING and FieldOrders.tiles_between(unit.move_target, shrine.global_position) <= GROUP_TILES


## "the Site", "the shrine", or "their posts" when these guard more than one place.
func where(guards: Array) -> String:
	var places: Array = []
	for unit: UnitBase in guards:
		var place: Variant = _posts.get(unit.get_instance_id(), [null])[0]
		if place != null and place not in places:
			places.append(place)
	if places.size() != 1:
		return "their posts"
	return "the Site" if places[0] == main.game_map.sacred_site else "the shrine"


func is_on_screen(unit: UnitBase) -> bool:
	return is_seen(unit, get_view())


## The part of the world on the screen.
func get_view() -> Rect2:
	var viewport: Viewport = main.get_viewport()
	return viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()


## `view` is the part of the world on the screen.
func is_seen(unit: UnitBase, view: Rect2) -> bool:
	var feet: Vector2 = unit.get_visual_position()
	return view.has_point(feet) or view.has_point(feet + BODY)


## Moves everybody from `outside` who stands near one of `taken`, then who
## stands near those, until nobody is added.
static func add_group(taken: Array, outside: Array[UnitBase]) -> void:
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


## Where he is on his way to, or whom he goes for. Vector2.INF: he stays.
static func goal_of(unit: UnitBase) -> Vector2:
	if unit.current_state == UnitBase.State.MOVING:
		return unit.move_target
	if unit.current_state == UnitBase.State.ATTACKING:
		for target: Variant in [unit.attack_target, unit.attack_building_target]:
			if is_instance_valid(target):
				return (target as Node2D).global_position
	return Vector2.INF


## Those of `men` whom you have sent away from the others: a smaller part that marches
## to somewhere else. Who falls back, or marches to them, belongs to them, and so does
## who is still on the march the others were on when they met the enemy.
static func passing(men: Array) -> Array:
	var walking: Array = men.filter(func(unit: UnitBase) -> bool:
		var goal: Vector2 = goal_of(unit)
		return goal.is_finite() and (unit.attack_move if unit.current_state == UnitBase.State.MOVING else FieldOrders.tiles_between(goal, unit.global_position) > PASSING_TILES))
	if walking.is_empty() or walking.size() == men.size():
		return []
	var others: Array[UnitBase] = []
	others.assign(_without(men, walking))
	var places: Array = [LookRules.thickest(others)]
	for unit: UnitBase in others:
		if unit.attack_move:
			places.append(unit.move_target)
	var gone: Array = walking.filter(func(unit: UnitBase) -> bool:
		var goal: Vector2 = goal_of(unit)
		return places.all(func(place: Vector2) -> bool: return FieldOrders.tiles_between(goal, place) > PASSING_TILES))
	return gone if gone.size() * 2 < men.size() else []


## Whom a tap takes, of one type or of all: {men, near, on, stay, far}. Those you see,
## with who stands beside them. Not the few of them who are on their way elsewhere: `on`
## counts those. Nor who holds the Site or a shrine while nobody fights right there: `stay`
## are those, unless they are a good part of all you see. Nor, while several fight there, a
## man or two who stand by themselves. Army takes whom a button hides on the screen too.
## For Army a man or two who only stand there are none, nor are a few while the main army
## is somewhere else; the same goes for guards, also of one type, and away from home for
## one or two of a type who stand among a few others. When a man or two of yours fight in
## view, they are taken together with those of the main army: `far` counts these. Without
## any in view the largest group that fights, else the largest; for Army a man or two who
## fight by themselves are no fight. A party of one type a little outside the picture comes
## before one farther away that is not twice as large. Guards elsewhere come last.
## `near`: enough of them are in view, or their fight is. The answer is kept in `who`:
## the buttons ask for it several times.
func tapped(who: Dictionary, type: int = ANY_TYPE) -> Dictionary:
	if not who["tapped"].has(type):
		who["tapped"][type] = _tapped(who, type)
	return who["tapped"][type]


func _tapped(who: Dictionary, type: int) -> Dictionary:
	var all: int = 0
	var army_away: Array = []
	var fight_seen: bool = false
	var here: Array = []
	var seen_here: Array = []
	var shown_here: Array = []
	# Guards among others, and by themselves.
	var among: Array = []
	var alone: Array = []
	# Of every type: those in view, and the largest group elsewhere.
	var crowd_here: int = 0
	var crowd_away: int = 0
	var best: Dictionary = {"men": [], "near": false, "on": 0, "stay": [], "far": 0}
	var highest: Array[int] = []
	var closest: Dictionary = {}
	var closest_rank: Array[int] = []
	var battle: bool = who["groups"].any(func(group: Dictionary) -> bool: return group["fights"] and of(group["shown"].keys(), type).size() >= GROUP_LEAST)
	for group: Dictionary in who["groups"]:
		if not group["shown"].is_empty():
			crowd_here += group["men"].size()
		elif not group["posted"]:
			crowd_away = maxi(crowd_away, group["men"].size())
		var men: Array = of(group["men"], type)
		if men.is_empty():
			continue
		var seen: Array = of(group["seen"].keys(), type)
		var shown: Array = group["shown"].keys() if type == ANY_TYPE else seen
		if battle and not shown.is_empty() and not group["fights"] and group["men"].size() < GROUP_LEAST:
			continue
		if not shown.is_empty():
			here.append_array(men)
			seen_here.append_array(seen)
			shown_here.append_array(shown)
			fight_seen = fight_seen or group["fights"]
			if not group["battle"]:
				var held: Array = men.filter(func(unit: UnitBase) -> bool: return unit in who["guards"])
				(alone if held.size() == men.size() else among).append_array(held)
		elif not group["posted"] and men.size() > army_away.size():
			army_away = men
		if not group["posted"]:
			all += men.size()
		var fights: bool = group["fights"] and (type != ANY_TYPE or men.size() >= GROUP_LEAST)
		var rank: Array[int] = [int(not group["posted"]), int(fights), men.size()]
		if highest.is_empty() or rank > highest:
			highest = rank
			best = {"men": men, "near": _are_near(men, seen), "on": 0, "stay": [], "far": 0}
		if group["beside"] and (closest_rank.is_empty() or rank > closest_rank):
			closest_rank = rank
			closest = {"men": men, "near": _are_near(men, seen), "on": 0, "stay": [], "far": 0}
	if shown_here.is_empty():
		var is_closer: bool = not closest.is_empty() and closest_rank.slice(0, 2) == highest.slice(0, 2) \
			and closest_rank[2] >= highest[2] * (1.0 if type == ANY_TYPE else MAIN_SHARE)
		return closest if is_closer else best
	var is_post: bool = alone.size() == here.size()
	if here.size() - alone.size() < among.size() * STAY_LEAST:
		among = []
	var stay: Array = alone + among
	# One or two others in view take them along, unless the army is elsewhere.
	var rest: int = here.size() - stay.size()
	var others: int = rest if type == ANY_TYPE else crowd_here - stay.size()
	if rest == 0 or others < GROUP_LEAST and (type != ANY_TYPE or rest >= army_away.size() * MAIN_SHARE):
		stay = []
	elif not stay.is_empty():
		here = _without(here, stay)
		seen_here = _without(seen_here, stay)
		shown_here = _without(shown_here, stay)
	var is_army: bool = here.size() >= army_away.size() * MAIN_SHARE
	if type == ANY_TYPE:
		# Guards by themselves are the army only when no larger group is elsewhere.
		is_army = is_army and not (is_post and army_away.size() > here.size()) and (fight_seen or shown_here.size() >= GROUP_LEAST or shown_here.size() >= all * NEAR_SHARE) \
			or fight_seen and shown_here.size() >= GROUP_LEAST
	elif not is_post:
		# With nobody of another type in view it is a party of its own.
		var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
		is_army = is_army or fight_seen and shown_here.size() >= GROUP_LEAST or here.size() == crowd_here or crowd_here >= crowd_away * MAIN_SHARE or look.is_at_home(look.focus())
	if not is_army:
		if fight_seen or type == ANY_TYPE and not is_post and _is_threatened(shown_here):
			# Not a few who fight or burn something elsewhere.
			var called: Array = _without(army_away, here)
			return {"men": here + called, "near": true, "on": 0, "stay": stay, "far": called.size()}
		return best
	var gone: Array = passing(here)
	if not gone.is_empty():
		here = _without(here, gone)
		seen_here = _without(seen_here, gone)
	return {"men": here, "near": _are_near(here, seen_here), "on": gone.size(), "stay": stay, "far": 0}


## Enemy soldiers on the screen are in the same town as one of `men`: a tap on them means
## him before anybody who has to come from far away.
func _is_threatened(men: Array) -> bool:
	return (orders.handlers[&"field"] as FieldOrders).armed_enemies().any(func(enemy: UnitBase) -> bool:
		return enemy.unit_type != UnitData.UnitType.SCOUT and is_on_screen(enemy) \
			and men.any(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.global_position, enemy.global_position) <= TownWatch.TOWN_TILES))


## `seen` are enough of `men`, or some of them fight: then the view stays.
static func _are_near(men: Array, seen: Array) -> bool:
	return seen.size() >= men.size() * NEAR_SHARE or _is_fighting(seen)


## The same with `held` in your hand. Of a hand of several types a type button
## takes its own, so that the numbers add up, unless you see others of them.
func meant(who: Dictionary, type: int, held: Array) -> Dictionary:
	var tap: Dictionary = tapped(who, type)
	var mine: Array = of(held, type)
	if type != ANY_TYPE and not mine.is_empty() and mine.size() < held.size() and (not tap["near"] or are_all_in(tap["men"], mine)):
		return {"men": mine, "near": is_near(who, mine), "on": 0, "stay": [], "far": 0}
	return tap


## Enough of these men stand where no button lies on them, or somebody there fights.
func is_near(who: Dictionary, men: Array) -> bool:
	return _are_near(men, men.filter(func(unit: UnitBase) -> bool:
		return who["groups"].any(func(group: Dictionary) -> bool: return group["seen"].has(unit))))


static func are_all_in(units: Array, others: Array) -> bool:
	if units.size() > others.size():
		return false
	var known: Dictionary = {}
	for unit: UnitBase in others:
		known[unit] = true
	return units.all(func(unit: UnitBase) -> bool: return known.has(unit))


static func of(units: Array, type: int) -> Array:
	return units if type == ANY_TYPE else units.filter(func(unit: UnitBase) -> bool: return unit.unit_type == type)


## The groups a third tap goes round, the largest first.
func rounds(who: Dictionary, type: int) -> Array[Array]:
	var found: Array[Array] = []
	for group: Dictionary in who["groups"].filter(func(each: Dictionary) -> bool: return not each["posted"]):
		var men: Array = of(group["men"], type)
		if men.size() >= GROUP_LEAST:
			found.append(men)
	found.sort_custom(func(a: Array, b: Array) -> bool: return a.size() > b.size())
	return found


## "7 here, 10 on the way.", or "wait ahead", when many of them are not where most are, else "".
## `shown`: the view goes to them.
func apart(units: Array, shown: bool) -> String:
	if units.size() < GROUP_LEAST:
		return ""
	var men: Array[UnitBase] = []
	men.assign(units)
	var middle: Vector2 = LookRules.thickest(men)
	var others: Array = men.filter(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.global_position, middle) > GROUP_TILES)
	var there: int = men.size() - others.size()
	if there >= men.size() * TOGETHER_SHARE:
		return ""
	var walking: int = others.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING).size()
	var ahead: int = others.filter(MARCH.is_waiting).size()
	return "%d %s, %d %s." % [there, "here" if shown or get_view().has_point(middle) else "together", others.size(),
		("waits ahead" if others.size() == 1 else "wait ahead") if ahead * 2 >= others.size() else "on the way" if walking * 2 >= others.size() else "elsewhere"]


## What a held button takes: everybody who can walk. Of the guards those in your
## hand, and all of them when nobody else is left to take.
func everybody(who: Dictionary, type: int, held: Array) -> Array:
	var free: Array = of(who["free"], type)
	var guards: Array = of(who["guards"], type)
	return free + (guards if are_all_in(free, held) else guards.filter(func(unit: UnitBase) -> bool: return unit in held))


## {"units": Array, "line": String, "open": the sentence may go on with a help,
## "stays": the view does not go to them}. `held`: who is in your hand.
func army(everyone: bool, held: Array = []) -> Dictionary:
	var who: Dictionary = census()
	if who["all"].is_empty():
		return {"units": [], "line": "No soldiers yet. Train some first.", "open": false, "stays": true}
	var healing: int = who["resting"].size()
	var tap: Dictionary = tapped(who)
	# After a tap those it took are in your hand.
	var most: Array = everybody(who, ANY_TYPE, held if everyone else tap["men"])
	var units: Array = most if everyone else tap["men"]
	var stays: bool = everyone or tap["near"] or is_goal.call(units)
	if units.is_empty():
		return {"units": [], "line": "All %d are healing. Tap one to pick him." % healing, "open": false, "stays": true}
	var spread: String = apart(units, not stays)
	if spread != "":
		return {"units": units, "line": spread + _who_stays(_without(who["guards"], units)), "open": false, "stays": stays}
	if not everyone and tap["far"] > 0:
		return {"units": units, "line": "%d picked.%s" % [units.size(), _who_is_far(tap["far"])], "open": false, "stays": stays}
	if not everyone and (tap["on"] > 0 or not tap["stay"].is_empty()):
		return {"units": units, "line": "%d picked.%s" % [units.size(), _who_goes_on(tap["on"], "march") if tap["on"] > 0 else _who_stays(tap["stay"])], "open": false, "stays": stays}
	if _without(who["free"], units).size() > 0:
		return {"units": units, "line": "%d %s. Hold Army for %d." % [units.size(), "picked" if stays and not tap["near"] else "here", most.size()], "open": false, "stays": stays}
	var left: String = _who_stays(_without(who["guards"], units))
	if left != "":
		return {"units": units, "line": "%d picked.%s" % [units.size(), left], "open": false, "stays": stays}
	return {"units": units, "line": "%d picked." % units.size() if healing == 0 else "%d ready, %d healing." % [units.size(), healing], "open": true, "stays": stays}


## Who a single man with a name is, "" for anybody else.
static func hero_line(units: Array) -> String:
	if units.size() != 1 or not units[0] is UnitBase or units[0].hero_name.is_empty():
		return ""
	return "%s picked. %d kills." % [units[0].hero_name, units[0].kills]


## " 6 are elsewhere.", "" for nobody.
static func _who_is_far(men: int) -> String:
	return "" if men == 0 else " %d %s elsewhere." % [men, "is" if men == 1 else "are"]


## " 2 stay at the Site.", "" when nobody does.
func _who_stays(guards: Array) -> String:
	return "" if guards.is_empty() else " %d %s at %s." % [guards.size(), "stays" if guards.size() == 1 else "stay", where(guards)]


## " 4 march on.", "" for nobody.
static func _who_goes_on(men: int, verb: String) -> String:
	return "" if men == 0 else " %d %s%s on." % [men, verb, ("es" if verb.ends_with("ch") else "s") if men == 1 else ""]


## One type, as `army` does it.
func of_type(type: int, everyone: bool = false, held: Array = []) -> Dictionary:
	var who: Dictionary = census()
	var tap: Dictionary = meant(who, type, held)
	var units: Array = everybody(who, type, held) if everyone else tap["men"]
	var stays: bool = everyone or tap["near"] or is_goal.call(units)
	if not units.is_empty():
		var hero: String = hero_line(units)
		var spread: String = apart(units, not stays)
		var left: String = _who_stays(_without(of(who["guards"], type), units)) if everyone \
			else _who_is_far(tap["far"]) if tap["far"] > 0 \
			else _who_goes_on(tap["on"], "ride" if type == UnitData.UnitType.CAVALRY else "march") if tap["on"] > 0 else _who_stays(tap["stay"])
		return {"units": units, "line": hero if hero != "" else spread + _who_stays(_without(of(who["guards"], type), units)) if spread != "" else "%s picked.%s" % [name_of(type, units.size()), left],
			"open": hero + spread + left == "", "stays": stays}
	var healing: int = _count(who["resting"], type)
	var inside: int = _count(main._player_units[0].filter(func(entry: Variant) -> bool:
		return main._is_live_owned_fighter(entry) and entry.current_state == UnitBase.State.GARRISONED), type)
	return {"units": [], "open": false, "stays": true, "line": "%s healing." % name_of(type, healing) if healing > 0 else \
		"%s inside a building." % name_of(type, inside) if inside > 0 else "No %s left." % DeckWords.PLAIN[type][1]}


## Nobody of them is red yet: those who have lost a good part of their health.
func wounded(who: Dictionary, held: Array = []) -> Array:
	return _below(_joined(who["here"], held), WOUNDED_SHARE)


## Of the group in view and of those in your hand, wherever these are: who has a red
## health bar.
func hurt(who: Dictionary, held: Array = []) -> Array:
	return _below(_joined(who["here"], held), UnitBase.RED_HEALTH_SHARE)


static func _joined(men: Array, others: Array) -> Array:
	return men if others.is_empty() else men + _without(others, men)


## Siege stays: it is slow, and nobody saves himself with it.
static func _below(units: Array, share: float) -> Array:
	return units.filter(func(unit: UnitBase) -> bool: return unit.hp <= unit.max_hp * share and unit.unit_type != UnitData.UnitType.SIEGE)


## What the pads draw from: {all, would: how many a tap on Army takes, hurt,
## whole: those are picked, types {type: {have, picked, would, whole}}}
func numbers(who: Dictionary, picked: Array[Node2D]) -> Dictionary:
	var have: Dictionary[int, int] = _count_types(who["all"])
	var in_hand: Dictionary = {}
	for entry: Variant in picked:
		if is_fighter(entry):
			in_hand[entry] = true
	var hand: Array = in_hand.keys()
	var held: Dictionary[int, int] = _count_types(hand)
	var types: Dictionary = {}
	for type: int in TYPES:
		var men: Array = meant(who, type, hand)["men"]
		var known: int = men.filter(func(unit: UnitBase) -> bool: return in_hand.has(unit)).size()
		types[type] = {"have": have[type], "would": men.size(), "picked": held[type], "whole": known > 0 and known == men.size()}
	var taken: Array = tapped(who)["men"]
	return {"all": who["all"].size(), "would": taken.size(), "picked": in_hand.size(), "hurt": hurt(who, hand).size(), "types": types,
		"whole": not taken.is_empty() and taken.all(func(unit: UnitBase) -> bool: return in_hand.has(unit))}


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


func _count(units: Array, type: int) -> int:
	return units.reduce(func(sum: int, unit: UnitBase) -> int: return sum + int(unit.unit_type == type), 0)


static func _without(units: Array, taken: Array) -> Array:
	var known: Dictionary = {}
	for unit: UnitBase in taken:
		known[unit] = true
	return units.filter(func(unit: UnitBase) -> bool: return not known.has(unit))
