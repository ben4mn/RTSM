class_name ArmyOrders
extends DeckHandler
## Who fights and how: `army:*`. Army, the type buttons, Save hurt,
## and their drags onto the map.

const TYPE_OF: Dictionary[StringName, int] = {
	&"army:archer": UnitData.UnitType.ARCHER, &"army:cavalry": UnitData.UnitType.CAVALRY,
	&"army:infantry": UnitData.UnitType.INFANTRY, &"army:siege": UnitData.UnitType.SIEGE,
}
## The sentences explain the tap for this many orders on the map, then, when they
## have been sent, the pull until that many.
const HELP_TAPS := 3
const HELP_ORDERS := 9
## So often the line says what running and "next" are.
const HELP_PULLS := 3
## And so often what a gallop is.
const HELP_CHARGES := 2
## An enemy this near makes a town a bad place to run to.
const TOWN_DANGER_TILES := 10.0
const EVERYONE := &"army:all"
## So often in a match the line says how to go to the others.
const HELP_SEES := 3
## Taps on Army closer together than this only ask where the men are: none of
## them leads away to the others.
const HURRY_MSEC := 600
## And after this long a tap is a new question, not the next step.
const ROUND_MSEC := 5000
## The view has jumped under the finger: a tap already on its way to the map was
## meant for the picture before.
const JUMP_MSEC := 500
## A tap on Army this long after "Tap Army to call 21" calls them.
const CALL_MSEC := 10000
## The player has moved the view this short a time ago: he wants them there.
const CAME_MSEC := 5000
## The view has not left the place they are called to, in tiles.
const STILL_THERE_TILES := 6.0
## On the small map a place this near to a shrine means it, in tiles.
const SITE_TILES := 2.0
## So long after the last thing you did with them they are let go. In eight
## matches of testers 35 of 672 taps on the map for soldiers came after such a
## rest, many of them in fights, where this clock stands still.
const QUIET_SECONDS := 7.0
## And so long once they have had an order from your hand or fought: what comes next
## is mostly a job for somebody else.
const USED_SECONDS := 4.0
## An enemy soldier this near to one of them, in tiles, and they stay in your hand.
## While they all run he has to be close behind.
const ENEMY_TILES := 10.0
const CHASE_TILES := 6.0
## A tap on an enemy with nobody picked sends those who are this near to him.
const SENT_NEAR_TILES := 12.0
## Nobody of those who are sent stands nearer to the enemy than this: the line says so,
## because the soldiers one sees there do not move.
const FAR_TILES := 25.0
## So often in a match a tap says that nobody is picked any more.
const NOBODY_TOLD := 3
## So long after Save hurt has sent somebody it means only those with a red bar.
const SAVED_MSEC := 2000
## A tap this short a time after they were let go without him was meant for them.
const ALONE_MSEC := 2000

static var _orders_given: int = 0
static var _runs_told: int = 0
static var _nexts_told: int = 0
static var _charges_told: int = 0
static var _backs_told: int = 0
static var _scouts_told: int = 0

var picker := ArmyPicker.new()
var resting: Resting
var marks: OrderMarks
var _dragged: Array[Node2D] = []
## Everybody sorted, as of the last refresh, and the frame somebody last asked.
var _who: Dictionary = {}
var _asked_in: int = -1
## Who was picked before, to tell a new pick from one of them leaving.
var _known: Array[Node2D] = []
## The picked Riders who could charge a moment ago.
var _rested: Array = []
## Once in a match the line says who stops a charge.
var _warriors_told: bool = false
var _sees_told: int = 0
var _flights_told: int = 0
## The button a tap last led to its men with, and when.
var _shown_by: StringName = &""
var _tapped_at: int = -HURRY_MSEC
## The type button that picked those in your hand, and when. No order since.
var _picked_by: StringName = &""
var _picked_at: int = 0
## The line has told him to tap this button again for the others.
var _others_told_by: StringName = &""
var _others_told_at: int = 0
## The button that was held last, and when.
var _held: StringName = &""
var _held_at: int = 0
## What the lift of a type button still does: &"see" its men, &"look" at those it has
## just picked, or make &"room" for them. A drag or a second thumb in between and it does
## nothing.
var _on_lift: StringName = &""
## Who was in your hand when that finger came down.
var _held_before: Array = []
## Everybody who was, who had just been sent out of it, whether they had left it
## without him, and whether they had their order: a pull up gives all that back.
var _hand_before: Array = []
var _sent_before: Array[Node2D] = []
var _alone_before: bool = false
var _saved_msec: int = -SAVED_MSEC
var _used_before: bool = false
var _had_before: bool = false
## Where nobody was to help, and until when Army calls them there.
var _called_to := Vector2.INF
var _call_ends: int = 0
## Unit instance id -> the place he falls back to, until his next order.
var _falling_back: Dictionary[int, Vector2] = {}
var _fight_view := FightView.new()
var _turn_back := TurnBack.new()
## Real seconds since you did something with the picked people.
var _quiet: float = 0.0
## Those in your hand have had an order from it, or were in a fight you saw.
var _is_used: bool = false
## They have had an order since you picked them: a tap on the small map looks again.
var _had_order: bool = false
## The same of those who come back to the hand when the Scout has gone.
var _had_before_scout: bool = false
## The order that goes out now is for whom a button takes that the other thumb holds.
var _is_chord: bool = false
var _view_moves: int = 0
## They were let go without you, or left with their order, and no tap has told you
## yet. And when they were let go.
var _went_alone: bool = false
var _alone_msec: int = -ALONE_MSEC
var _nobody_told: int = 0


func ready() -> void:
	resting = main.get_node("Resting")
	picker.setup(main, orders, resting)
	picker.is_goal = _is_goal
	if not resting.changed.is_connected(orders.refresh):
		resting.changed.connect(orders.refresh)
	marks = OrderMarks.new()
	main.game_map.add_child(marks)
	marks.setup(deck)
	var selection: SelectionManager = main.game_map.selection_mgr
	_fight_view.setup(main, deck, _look(), picker)
	main.game_map.add_child(_fight_view)
	selection.leads_away = _runners
	selection.before_tap = finish_press
	selection.fall_back = func(men: Array) -> void: _fall_back(men.filter(picker.is_fighter))
	selection.beset_at = _beset_at
	selection.kind_around = _kind_around
	selection.in_peace = is_peace
	selection.looked_away.connect(_tell_flight)
	selection.in_fight = func() -> bool:
		return PullBack.is_fight(_fighters(), (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1])
	selection.in_danger = func() -> bool: return _is_in_fight(_people(), ENEMY_TILES)
	selection.is_losing = func() -> bool:
		return PullBack.is_losing(_fighters(), (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1])
	selection.leaves_hand = _needs_no_hand
	selection.sent_off.connect(func() -> void: _went_alone = true)
	selection.scout_sent.connect(_say_scout)
	selection.found_nothing.connect(_say_nobody)
	main.rally_mode.is_falling_back = is_falling_back
	selection.told.connect(_tell)
	selection.order_given.connect(_on_order_given)
	_turn_back.setup(main, self)
	selection.pulling.connect(marks.pull)
	# While the other thumb is on a map the button only says who: it takes nobody more.
	for id: StringName in [EVERYONE] + TYPE_OF.keys():
		deck.card(id).repeat_gate = func() -> bool: return not _fight_view.is_map_touched() and not (deck.panel(ControlDeck.MINIMAP_AREA) as FieldMinimap).is_touched()


func handle(id: StringName, args: Dictionary) -> void:
	_quiet = 0.0
	_is_chord = false
	var kind: StringName = args["kind"]
	if kind in [&"drag_start", &"drag_move", &"drop", &"drag_cancel"]:
		_drag(id, args)
	elif kind in [&"pull_start", &"raise_start", &"pull_cancel", &"pull", &"raise"]:
		_pull_off(id, args)
	elif TYPE_OF.has(id):
		match kind:
			&"down":
				_held_before = _fighters()
				_hand_before = _picked().duplicate()
				_sent_before = main.game_map.selection_mgr.just_sent()
				_alone_before = _went_alone
				_used_before = _is_used
				_had_before = _had_order
				var second: bool = _is_second(id)
				_on_lift = &"see" if second else &"room" if _pick(_choose(id))["stays"] else &"look"
				if not second:
					_note_picked_by(id)
			&"lift", &"tap":
				_lift_type(id)
			&"hold":
				_pick(picker.of_type(TYPE_OF[id], true, _held_before.filter(picker.is_fighter)))
	elif id == EVERYONE and kind == &"hold":
		_pick(_choose(id, true))
	elif id == EVERYONE and kind == &"tap":
		if _is_called():
			_call()
		elif _is_second(id):
			_tap_again(id)
		else:
			var stays: bool = _pick(_choose(id))["stays"]
			_note_picked_by(id)
			if stays:
				_make_room()
			else:
				_see_picked()
	elif id == &"army:two_thumbs":
		if _is_called():
			_call()
		else:
			_pick(_choose(EVERYONE))
	elif id == &"army:hurt" and kind == &"tap":
		_save_hurt()


func prepare() -> void:
	_who = picker.census()


## Everybody sorted, at most one refresh old. For whoever looks often.
func who() -> Dictionary:
	var frame: int = Engine.get_process_frames()
	if _who.is_empty() or _asked_in != frame and not _who["all"].all(func(unit: Variant) -> bool: return is_instance_valid(unit)):
		prepare()
	_asked_in = frame
	return _who


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["army"] = picker.numbers(who(), _picked())
	var held: Array = _fighters()
	# While a tap leads to those in your hand, the button counts them.
	if _is_second(EVERYONE, held):
		snapshot["army"]["would"] = snapshot["army"]["picked"]
		snapshot["army"]["whole"] = true
	elif _is_called():
		snapshot["army"]["would"] = _who_is_called(who()).size()
	for id: StringName in TYPE_OF:
		if _is_second(id, held):
			var numbers: Dictionary = snapshot["army"]["types"][TYPE_OF[id]]
			numbers["would"] = numbers["picked"]
			numbers["whole"] = true
	var seen: Dictionary = {}
	snapshot["army"]["eyes"] = ([EVERYONE] + TYPE_OF.keys()).filter(_leads_away_from_here.bind(held, seen))


func tick() -> void:
	_let_go_when_done()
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
	if not selection.is_selection_cleanup():
		_quiet = 0.0
		_went_alone = false
	if selection.gives_back:
		_known = selected.duplicate()
		return
	# They wait for the Scout to go, and are then in your hand as they were.
	if selection.is_scout_in_hand() and _known != selected:
		_had_before_scout = _had_order
	var nobody_new: bool = selected.all(func(unit: Node2D) -> bool: return unit in _known)
	_known = selected.duplicate()
	_is_used = _is_used and nobody_new
	# A box around the same men, or a tap on one of them, is a new pick. A death is none.
	_had_order = _had_order and nobody_new and (orders.is_ordering() or selection.is_selection_cleanup())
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
		if hero != "":
			deck.say(hero)
		else:
			deck.note("%s picked.%s" % [who, _help()])
	elif workers > 0:
		deck.note("%s picked. Tap food, a tree or gold." % ("Villager" if workers == 1 else "%d Villagers" % workers))
	elif not selected.is_empty() and selected[0] is UnitBase and selected[0].player_owner == 0:
		var scout: bool = selected[0].unit_type == UnitData.UnitType.SCOUT
		deck.note("Scout picked. Tap a place or the small map." if scout else "%s picked. Tap a place." % selected[0].get_unit_type())


## `again`: so many are in your hand again, who were picked before him.
func _say_scout(again: int) -> void:
	if again > 0:
		deck.note("The Scout is on his way. %d picked again." % again)
	elif deck.line_shown() != FieldOrders.NO_FIGHT:
		deck.note("The Scout is on his way.%s" % (" Pull up on a place: he goes there next." if _scouts_told < HELP_PULLS else ""))
		_scouts_told += 1


# --- Letting go ---

## Nobody has to put his people down. Whom you send leaves your hand with the
## order, and who is only picked is let go without a word some time after the last
## pick or look round. A fight of theirs that you see and a lesson that asks for them
## keep them; tapping cards does not, nor does looking away from those who have their
## order.
func _let_go_when_done() -> void:
	var selection: SelectionManager = main.game_map.selection_mgr
	var moves: int = main.game_map.get_camera_interaction_revision()
	_look().note_moves()
	_quiet += DeckOrders.REFRESH_SECONDS
	var looks_round: bool = moves != _view_moves or _fight_view.is_map_touched()
	_view_moves = moves
	var is_held: bool = selection.picked_kind() in [TapRules.Picked.SOLDIERS, TapRules.Picked.WALKERS, TapRules.Picked.VILLAGERS]
	if looks_round and not (is_held and _is_used and _people_in_view().is_empty()) or (orders.handlers[&"start"] as GuidedStart).wants_soldiers():
		_quiet = 0.0
	if not is_held:
		return
	if is_fight_watched():
		_quiet = 0.0
		_is_used = true
	elif _quiet >= (USED_SECONDS if _is_used else QUIET_SECONDS) and not _fight_view.is_touched():
		let_go("rest")
		_alone_msec = Time.get_ticks_msec() if _went_alone else -ALONE_MSEC


## Those in your hand leave it without a word, and their rings fade.
func let_go(why: String) -> void:
	var people: Array[UnitBase] = _people()
	for unit: UnitBase in people:
		unit.fade_ring()
	MatchDiary.note("let go: %s" % why)
	main.game_map.selection_mgr.deselect_all()
	_went_alone = people.any(picker.is_fighter)


## He walks and does not fight on the way.
static func _runs(unit: UnitBase) -> bool:
	return unit.current_state == UnitBase.State.MOVING and not unit.attack_move


## They were let go so short a time ago that a tap on the map still means them.
func went_just_now() -> bool:
	return _went_alone and Time.get_ticks_msec() - _alone_msec < ALONE_MSEC


## The picked soldiers leave the hand with this order, unless you watch them in a fight:
## there the next tap is for them as well. Those a held button took always leave: it takes
## them again with the next tap. So does whoever is sent out of the picture, or whom you
## do not see. Who falls back stays: one more pull sends them farther.
func _needs_no_hand(order: TapRules.Order, place: Vector2, target: Node2D) -> bool:
	if _is_chord or order != TapRules.Order.BACK and not orders.is_in_view(place):
		return true
	var seen: Array[UnitBase] = _people_in_view()
	if seen.is_empty():
		return true
	return not (_is_in_fight(seen, ENEMY_TILES) or target is UnitBase and _is_near(seen, [target as UnitBase] as Array[UnitBase], ENEMY_TILES))


## You see one of the picked in a fight or near an enemy soldier.
func is_fight_watched() -> bool:
	var seen: Array[UnitBase] = _people_in_view()
	return not seen.is_empty() and _is_in_fight(seen, CHASE_TILES if seen.all(_runs) else ENEMY_TILES)


## One of them was hit a moment ago, goes for a man or something that shoots within
## `tiles` of him, or an enemy soldier is that near.
func _is_in_fight(people: Array[UnitBase], tiles: float) -> bool:
	return people.any(func(man: UnitBase) -> bool:
		if man.get_seconds_since_hit() <= PullBack.HIT_SECONDS:
			return true
		return man.current_state == UnitBase.State.ATTACKING and [man.attack_target, man.attack_building_target].any(func(target: Variant) -> bool:
			return is_instance_valid(target) and (target is UnitBase or UnitBattleSense.shoots(target)) and FieldOrders.tiles_between(man.global_position, target.global_position) <= tiles)) \
		or _is_near(people, _enemy_soldiers(), tiles)


## A tap on the small map sends the soldiers you have just picked there, also out of a
## fight. Once they have had an order it looks, but on a town of yours it still calls
## them home, and out of a fight they lose they run at once.
func can_send(goal: Vector2 = Vector2.INF) -> bool:
	if main.game_map.selection_mgr.picked_kind() != TapRules.Picked.SOLDIERS:
		return false
	if not _had_order:
		return true
	if not goal.is_finite():
		return false
	return _homes().keys().any(func(home: BuildingBase) -> bool: return FieldOrders.tiles_between(home.global_position, goal) <= SITE_TILES) \
		or PullBack.is_losing(_fighters(), (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1]) and not _runners(goal).is_empty()


## Whether those in your hand have had an order since you picked them.
func had_order() -> bool:
	return _had_order


## They count as just picked, or, back in your hand after a look elsewhere, as before it.
func note_pick(with_order: bool = false) -> void:
	_had_order = with_order
	_is_used = with_order


## A tap on the small map has looked where they may go, and the line has asked for a second
## one: they stay for it as long as people you have only just picked.
func note_look() -> void:
	_quiet = USED_SECONDS - QUIET_SECONDS


func send_to(place: Vector2) -> void:
	_dragged.assign(_fighters())
	_drop(_field_target(place))
	_dragged.clear()


## A stroke up or down on the small map.
func pull_to(stroke: PullRules.Stroke, place: Vector2) -> void:
	var target: Dictionary = _field_target(place)
	main.game_map.selection_mgr.pull_far(stroke, target["place"], target.get("site"), target.get("seen", {}), _is_chord)


## Where most of the picked soldiers stand, Vector2.INF without any.
func hand_at() -> Vector2:
	var men: Array[UnitBase] = []
	men.assign(_fighters())
	return Vector2.INF if men.is_empty() else LookRules.thickest(men)


## None of the picked fights, and no enemy soldier is near them or on the screen.
func is_peace() -> bool:
	var enemies: Array[UnitBase] = _enemy_soldiers()
	if enemies.any(func(enemy: UnitBase) -> bool: return orders.is_in_view(enemy.get_visual_position())):
		return false
	var people: Array[UnitBase] = _people()
	if people.any(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.ATTACKING or man.get_seconds_since_hit() <= PullBack.HIT_SECONDS):
		return false
	return not _is_near(people, enemies, ENEMY_TILES)


## One of `enemies` stands within `tiles` of one of `people`. Asked several
## times a second: who is far from all of them is compared with nobody.
static func _is_near(people: Array[UnitBase], enemies: Array[UnitBase], tiles: float) -> bool:
	if people.is_empty() or enemies.is_empty():
		return false
	var around := Rect2(FieldOrders.on_ground(people[0].global_position), Vector2.ZERO)
	for man: UnitBase in people:
		around = around.expand(FieldOrders.on_ground(man.global_position))
	around = around.grow(tiles)
	return enemies.any(func(enemy: UnitBase) -> bool: return around.has_point(FieldOrders.on_ground(enemy.global_position)) \
		and people.any(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.global_position, enemy.global_position) <= tiles))


func _people_in_view() -> Array[UnitBase]:
	var view: Rect2 = picker.get_view()
	return _people().filter(func(unit: UnitBase) -> bool: return picker.is_seen(unit, view))


## The picked people who are still there: one who just fell can be in the hand.
func _people() -> Array[UnitBase]:
	var people: Array[UnitBase] = []
	for node: Variant in _picked():
		if is_instance_valid(node) and node is UnitBase:
			people.append(node)
	return people


func _enemy_soldiers() -> Array[UnitBase]:
	return (orders.handlers[&"field"] as FieldOrders).armed_enemies().filter(func(enemy: UnitBase) -> bool: return enemy.unit_type != UnitData.UnitType.SCOUT)


## The first tap on known ground after they left the hand. He wants them there:
## with none of them in view, Army picks them and the view stays.
func _say_nobody(place: Vector2) -> void:
	var map: Node2D = main.game_map
	if _went_alone and map.fog_of_war.is_explored(map.world_to_tile(place)):
		say_nobody()


## `always`: the tap would else have done something.
func say_nobody(always: bool = false) -> void:
	_went_alone = false
	if picker.census()["here"].is_empty():
		expect_call()
	if always or _nobody_told < NOBODY_TOLD:
		_nobody_told += 1
		deck.say("Nobody picked. Tap Army.")


# --- Picking ---

func _picked() -> Array[Node2D]:
	return main.game_map.selection_mgr.selected


func _choose(id: StringName, everyone: bool = false) -> Dictionary:
	var held: Array = _fighters()
	if everyone:
		# Held once more it takes the guards too, also when somebody was trained since.
		if _held == id and Time.get_ticks_msec() - _held_at < ROUND_MSEC and not held.is_empty():
			held.append_array(picker.census()["free"])
		_held = id
		_held_at = Time.get_ticks_msec()
	return picker.of_type(TYPE_OF[id], everyone, held) if TYPE_OF.has(id) else picker.army(everyone, held)


func _pick(choice: Dictionary) -> Dictionary:
	var line: String = choice["line"]
	_shown_by = &""
	_picked_by = &""
	_is_used = false
	if not choice["units"].is_empty():
		_had_order = false
		_select(choice["units"])
		if choice["open"]:
			line += _help()
	# The button and the X show how many; who is elsewhere or stays is news.
	if choice["open"] and not line.contains("healing"):
		deck.note(line)
	else:
		deck.say(line)
	return choice


## All whom a tap on this button would take are in your hand already, so it leads
## to them.
func _is_second(id: StringName, held: Array = _fighters()) -> bool:
	var type: int = TYPE_OF.get(id, ArmyPicker.ANY_TYPE)
	if held.is_empty() or ArmyPicker.of(held, type).size() < held.size():
		return false
	return ArmyPicker.are_all_in(picker.tapped(who(), type)["men"], held) or _is_showing(id, held)


func _note_picked_by(id: StringName) -> void:
	_picked_by = id
	_picked_at = Time.get_ticks_msec()


## Its last tap has led the view to these men, and there it still is.
func _is_showing(id: StringName, men: Array) -> bool:
	return _shown_by == id and Time.get_ticks_msec() - _tapped_at < ROUND_MSEC and picker.is_near(who(), men)


func _lift_type(id: StringName) -> void:
	var due: StringName = _on_lift
	_on_lift = &""
	if due == &"see":
		_tap_again(id)
	elif due == &"look":
		_see_picked()
	elif due == &"room":
		_make_room()


## The largest group of the picked comes into view. One more tap, not in the
## same hurry, goes on to the next largest group, and round. When those you see stand
## about and others of them fight elsewhere, it goes there at once. From a fight it never
## leads away: a type button then takes the others of its kind as well, and the view
## stays, for that is where you want them.
func _tap_again(id: StringName) -> void:
	note_pick()
	var men: Array = _picked().filter(picker.is_fighter)
	var fight: Array = _fight_elsewhere(id, men)
	var next: Array = _next_group(id, men) if fight.is_empty() else fight
	var is_next_due: bool = _is_next_due(id, men) or not fight.is_empty()
	_tapped_at = Time.get_ticks_msec()
	if is_next_due and not next.is_empty() and ArmyPicker._is_fighting(men):
		_select(men + next)
		deck.note("%d more %s picked." % [next.size(), DeckWords.PLAIN[TYPE_OF[id]][0 if next.size() == 1 else 1]])
	elif is_next_due and not next.is_empty():
		_select(next)
		deck.say("%d here. Tap %s for the others." % [next.size(), deck.card(id).caption])
		_see_picked()
	else:
		if not picker.is_near(who(), men):
			_see_picked()
		elif is_peace():
			# Who stands still is no reason to move the view: the next tap is on its way.
			var walking: Array[UnitBase] = _together(men).filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING)
			if not walking.is_empty():
				_look().go_along(walking)
		else:
			_make_room()
		var apart: String = picker.apart(men, true)
		var healing: int = who()["resting"].size()
		if not next.is_empty() and _sees_told < HELP_SEES:
			_sees_told += 1
			_others_told_by = id
			_others_told_at = Time.get_ticks_msec()
			deck.say("Tap %s again %s the others." % [deck.card(id).caption, "for" if ArmyPicker._is_fighting(men) else "to see"])
		elif id == EVERYONE:
			if apart != "" or healing > 0:
				deck.say(apart if apart != "" else "%d ready, %d healing." % [men.size(), healing])
			else:
				deck.note("%d picked." % men.size())
	_shown_by = id


## The view has shown him these men, and he has seen them. In a fight he sees them as
## soon as he picks them.
func _is_next_due(id: StringName, men: Array) -> bool:
	if not picker.is_near(who(), men):
		return false
	var now: int = Time.get_ticks_msec()
	var fight: bool = ArmyPicker._is_fighting(men)
	if _picked_by == id and (fight or now - _picked_at < HURRY_MSEC):
		return now - _picked_at >= HURRY_MSEC and now - _picked_at < ROUND_MSEC
	# In peace he does what the line has told him, also after an order in between.
	return now - _tapped_at >= HURRY_MSEC and (_is_showing(id, men) or not fight and _others_told_by == id and now - _others_told_at < ROUND_MSEC)


## Those who fight somewhere else while the picked ones, whom you see, do not.
func _fight_elsewhere(id: StringName, men: Array) -> Array:
	if ArmyPicker._is_fighting(men) or not picker.is_near(who(), men):
		return []
	for group: Array in picker.rounds(who(), TYPE_OF.get(id, ArmyPicker.ANY_TYPE)):
		if ArmyPicker._is_fighting(group) and not group.any(func(unit: UnitBase) -> bool: return unit in men):
			return group
	return []


## The group after the one in your hand, [] when there is no other. In a fight the others
## of this kind, wherever they are; Army has none then.
func _next_group(id: StringName, men: Array) -> Array:
	if ArmyPicker._is_fighting(men):
		return ArmyPicker._without(ArmyPicker.of(who()["free"], TYPE_OF[id]), men) if TYPE_OF.has(id) else []
	var together: Array[UnitBase] = _together(men)
	var groups: Array[Array] = picker.rounds(who(), TYPE_OF.get(id, ArmyPicker.ANY_TYPE))
	var here: int = groups.find_custom(func(group: Array) -> bool: return group.any(func(unit: UnitBase) -> bool: return unit in together))
	return groups[(here + 1) % groups.size()] if groups.size() > (1 if here >= 0 else 0) else []


## Those of them who stand where most stand.
func _together(men: Array) -> Array[UnitBase]:
	var units: Array[UnitBase] = []
	units.assign(men)
	if units.is_empty():
		return units
	var middle: Vector2 = LookRules.thickest(units)
	return units.filter(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.global_position, middle) <= ArmyPicker.GROUP_TILES)


## A tap on this button now would take the view somewhere else: it carries a
## small eye.
func _leads_away_from_here(id: StringName, held: Array, seen: Dictionary) -> bool:
	if id == EVERYONE and _is_called():
		return false
	if _is_second(id, held):
		if ArmyPicker._is_fighting(held):
			return not picker.is_near(who(), held)
		var next: Array = _fight_elsewhere(id, held)
		if next.is_empty() and _is_next_due(id, held):
			next = _next_group(id, held)
		return not picker.is_near(who(), held if next.is_empty() else next)
	var tap: Dictionary = picker.meant(who(), TYPE_OF.get(id, ArmyPicker.ANY_TYPE), held)
	return not tap["men"].is_empty() and not tap["near"] and not _is_goal(tap["men"], seen)


## Where `men`, who are elsewhere, may be sent from here: the free part of the
## screen shows enemies, a shrine or the Sacred Site, a fight or others of yours, or
## the player has come here himself a moment ago or was told to call them. His own
## town is no such place, unless enemies are there. `seen` keeps for whoever asks
## for several buttons what is there.
func _is_goal(men: Array, seen: Dictionary = {}) -> bool:
	if _is_called():
		return true
	var look: LookRules = _look()
	if not seen.has("enemy"):
		seen["enemy"] = (orders.handlers[&"field"] as FieldOrders).is_enemy_seen()
	if seen["enemy"]:
		return true
	if not seen.has("place"):
		seen["place"] = not look.is_at_home(look.focus()) and (look.came_by_hand(CAME_MSEC) or _is_site_seen(look))
	return seen["place"] or main._player_units[0].any(func(unit: Variant) -> bool:
		return picker.is_fighter(unit) and unit not in men and look.is_seen(unit.global_position) \
			and (unit.current_state == UnitBase.State.ATTACKING or not look.is_at_home(unit.global_position)))


func _is_site_seen(look: LookRules) -> bool:
	var map: Node2D = main.game_map
	return (map.shrines + [map.sacred_site]).any(func(site: Variant) -> bool:
		return is_instance_valid(site) and look.is_seen(site.global_position) and map.fog_of_war.is_explored(map.world_to_tile(site.global_position)))


## To those of them who fight, if they are more than a man or two.
func _see_picked() -> void:
	var men: Array[UnitBase] = []
	men.assign(_picked().filter(picker.is_fighter))
	var fighting: Array[UnitBase] = men.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING)
	if fighting.size() >= ArmyPicker.GROUP_LEAST:
		men = fighting
	var before: Vector2 = main.game_map.camera.position
	var view: Transform2D = main.get_viewport().get_canvas_transform()
	_look().show_soldiers(men)
	if main.game_map.camera.position != before:
		main.game_map.selection_mgr.picture_jumped(view, JUMP_MSEC)


## They fight where buttons lie on them, and the view stays with them: it moves as far as
## it must, at once.
func _make_room() -> void:
	var view: Transform2D = main.get_viewport().get_canvas_transform()
	if ArmyPicker._is_fighting(_fighters()) and _fight_view.make_room():
		main.game_map.selection_mgr.picture_jumped(view, JUMP_MSEC)


## He pulled down in a fight, but too far from them, and the picture moved instead.
func _tell_flight() -> void:
	if _flights_told < HELP_SEES:
		_flights_told += 1
		deck.say("Pull Army down: they fall back.")


# --- Calling them to a raid ---

## Nobody is at the raid or the place you look at: the next tap on Army calls
## those who are free, and the view stays there.
func expect_call() -> void:
	_called_to = _look().focus()
	_call_ends = Time.get_ticks_msec() + CALL_MSEC


func _is_called() -> bool:
	return Time.get_ticks_msec() < _call_ends and FieldOrders.tiles_between(_called_to, _look().focus()) <= STILL_THERE_TILES


func _call() -> void:
	_call_ends = 0
	var men: Array = _who_is_called(picker.census())
	if men.is_empty():
		_pick(_choose(EVERYONE))
		return
	_select(men)
	note_pick()
	deck.note("%d picked.%s" % [men.size(), ArmyPicker.HELP_TAP])


## Whoever fights elsewhere goes on with it as long as somebody else can come.
static func _who_is_called(everybody: Dictionary) -> Array:
	var ready: Array = everybody["free"].filter(func(unit: UnitBase) -> bool: return unit.current_state != UnitBase.State.ATTACKING)
	return ready if not ready.is_empty() else everybody["free"] if not everybody["free"].is_empty() else everybody["guards"]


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
		main.game_map.selection_mgr.select_many(nodes)


## Two thumbs: Army or a type button is still down when a tap on the map or the small
## map lifts. The tap is an order for whom the button takes, so it picks now and its own
## lifting does nothing. The view stays: the other finger means what it sees. With every
## tap those leave the hand again, and the next one takes them anew.
func finish_press() -> void:
	var chord: bool = false
	for id: StringName in [EVERYONE] + TYPE_OF.keys():
		var button: DeckCard = deck.card(id)
		if not button.is_held() or button.is_dragging():
			continue
		chord = true
		_on_lift = &""
		if button.has_fired():
			if _fighters().is_empty():
				_pick(_choose(id, true))
			continue
		button.consume_press()
		if id == EVERYONE and (_is_called() or not _is_second(EVERYONE)):
			orders.carry_out(&"army:two_thumbs", {"kind": &"tap"}, self)
		elif id != EVERYONE and _fighters().is_empty():
			_pick(_choose(id))
	_is_chord = chord


## A thumb lies on Army or a type button: a tap on a map is an order for those.
func is_button_held() -> bool:
	return ([EVERYONE] + TYPE_OF.keys()).any(func(id: StringName) -> bool: return deck.card(id).is_held() and not deck.card(id).is_dragging())


func _help() -> String:
	if _orders_given < HELP_TAPS:
		return ArmyPicker.HELP_TAP
	return ArmyPicker.HELP_RUN if _orders_given < HELP_ORDERS and deck.snapshot.get("fighting", false) else ""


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
			_dragged.clear()


## Whom a button sends when it is dragged onto the map or pulled down.
func _sent_by(id: StringName) -> Array:
	# Those in your hand, also after a hold: not only the group in view.
	if _is_second(id):
		return _picked().filter(picker.is_fighter)
	return _choose(id)["units"]


## A short stroke down that began on the button: those fall back. One up: one
## more of them is trained.
func _pull_off(id: StringName, args: Dictionary) -> void:
	if args["kind"] == &"pull_start":
		marks.pull_card(deck.card(id).get_global_rect())
		return
	var train: TrainOrders = orders.handlers[&"train"]
	if args["kind"] == &"raise_start":
		marks.pull_card(deck.card(id).get_global_rect(), train.brings(TYPE_OF[id]))
		return
	marks.end_card_pull()
	if args["kind"] == &"pull_cancel":
		return
	if args["kind"] == &"raise":
		_give_hand_back()
		train.one_more(TYPE_OF[id])
		return
	var stay: Array = picker.tapped(who(), TYPE_OF.get(id, ArmyPicker.ANY_TYPE))["stay"]
	var units: Array = _sent_by(id)
	if units.is_empty():
		_pick(_choose(id))
		return
	# Back means everybody, also who holds the Site or a shrine there.
	units = ArmyPicker._without(units, stay) + stay
	main.game_map.selection_mgr.outrank_map_finger()
	_select(units)
	_fall_back(units)


## The finger picked its men when it landed. It meant something else, so whoever was
## in the hand is there again.
func _give_hand_back() -> void:
	_on_lift = &""
	_picked_by = &""
	deck.say("", 0.0)
	var before: Array[Node2D] = []
	before.assign(_hand_before.filter(func(node: Variant) -> bool: return is_instance_valid(node)))
	if before != _picked():
		var selection: SelectionManager = main.game_map.selection_mgr
		selection.gives_back = true
		selection.select_many(before)
		selection.gives_back = false
		# The next pull up on the map still means those.
		if not _sent_before.is_empty():
			selection.keep_sent(_sent_before)
	_went_alone = _alone_before
	_is_used = _used_before
	_had_order = _had_before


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
			selection.order_place = target["node"].global_position
			selection.order_out(TapRules.Order.ATTACK, target["node"])
		&"inside":
			_send_inside(units, target["node"])
		&"march":
			var seen: Dictionary = target.get("seen", {})
			var tile: Vector2i = seen.get("tile", main.game_map.world_to_tile(target["place"]))
			selection.runners = _runners(target["place"]) if seen.is_empty() else ([] as Array[Node2D])
			var away: bool = not selection.runners.is_empty()
			if away:
				main._run_out(units, selection.runners, main.game_map.clamp_tile_to_map(tile))
			else:
				main._on_touch_attack_move_command(tile)
			selection.seen_name = str(seen.get("name", ""))
			selection.order_place = target["place"]
			selection.order_out(TapRules.Order.RUN if away else TapRules.Order.MARCH, target.get("site"))


## A tap on an enemy or a building of theirs with nobody picked: whom Army would take,
## if they are there or on their way there. It never calls the army across the map, and
## nobody is in your hand afterwards. `target` as _target_at() says it.
func send_near(target: Dictionary) -> bool:
	var place: Vector2 = target["place"]
	var men: Array = picker.tapped(picker.census())["men"].filter(func(unit: UnitBase) -> bool:
		var goal: Vector2 = ArmyPicker.goal_of(unit)
		return FieldOrders.tiles_between(unit.global_position, place) <= SENT_NEAR_TILES \
			or goal.is_finite() and FieldOrders.tiles_between(goal, place) <= SENT_NEAR_TILES)
	if men.is_empty():
		return false
	_dragged.assign(men)
	_is_chord = true
	_drop(target)
	_is_chord = false
	_dragged.clear()
	return true


func _send_inside(units: Array[Node2D], shelter: BuildingBase) -> void:
	var room: int = maxi(0, Garrison.capacity_of(shelter) - Garrison.count(shelter))
	var able: int = units.filter(func(unit: Node2D) -> bool: return Garrison.can_garrison_unit(unit, shelter)).size()
	if mini(room, able) == 0:
		deck.say("%s is full" % shelter.building_name if able > 0 else "Siege does not fit inside")
		return
	var selection: SelectionManager = main.game_map.selection_mgr
	selection.garrison_command.emit(shelter)
	selection.order_place = shelter.global_position
	selection.order_out(TapRules.Order.SHELTER, shelter)
	deck.say("%d go inside" % able if able <= room else "Room for %d. The others wait outside." % room)


## {"kind": &"march" | &"attack" | &"inside", "place": Vector2, "node": Node2D,
## "site": the shrine or Sacred Site there}, or empty over the deck.
func _target_at(at: Vector2) -> Dictionary:
	var place: Vector2 = world_at(at)
	if not place.is_finite():
		return {}
	if not main.hud.get_minimap_world(at).is_finite():
		var selection: SelectionManager = main.game_map.selection_mgr
		var enemy: Node2D = selection.enemy_at(at)
		if enemy != null:
			return {"kind": &"attack", "place": place, "node": enemy}
		var site: Node2D = selection.site_at(at)
		if site != null:
			return {"kind": &"march", "place": site.global_position, "site": site}
		var shelter: BuildingBase = selection.own_building_at(at)
		if Garrison.accepts(shelter):
			return {"kind": &"inside", "place": place, "node": shelter}
		return {"kind": &"march", "place": place, "seen": selection.building_seen_at(place)}
	return _field_target(place)


## The same for a place on the small map, where nobody is to be hit.
func _field_target(place: Vector2) -> Dictionary:
	var map: Node2D = main.game_map
	for site: Variant in map.shrines + [map.sacred_site]:
		if is_instance_valid(site) and FieldOrders.tiles_between(site.global_position, place) <= SITE_TILES:
			return {"kind": &"march", "place": site.global_position, "site": site}
	return {"kind": &"march", "place": place, "seen": map.selection_mgr.building_seen_at(place)}


func _alive_dragged() -> Array[Node2D]:
	var living: Array[Node2D] = []
	for unit: Variant in _dragged:
		if picker.is_fighter(unit):
			living.append(unit)
	return living


# --- Falling back and going home ---

func _save_hurt() -> void:
	var who_is_there: Dictionary = picker.census()
	var held: Array = _fighters()
	var hurt: Array = picker.hurt(who_is_there, held)
	# The second tap of a quick thumb was meant for those who have just left.
	if hurt.is_empty() and Time.get_ticks_msec() - _saved_msec > SAVED_MSEC:
		hurt = picker.wounded(who_is_there, held)
	if hurt.is_empty():
		deck.say("Nobody here is badly hurt.")
		return
	var trip: Dictionary = _send_home(hurt)
	for home: BuildingBase in trip["towns"]:
		resting.rest(trip["towns"][home], home)
	var saved: Array = trip["sent"]
	if not saved.is_empty():
		_saved_msec = Time.get_ticks_msec()
		main.game_map.selection_mgr.outrank_map_finger()
		_forget_falling(saved)
		main.game_map.stop_following(saved)
		_select(_picked().filter(func(unit: Node2D) -> bool: return unit not in saved))
		var line: String = "%d hurt %s home%s" % [saved.size(), "runs" if saved.size() == 1 else "run", ". Enemies are there." if trip["danger"] else " to heal"]
		if trip["danger"]:
			deck.say(line)
		else:
			deck.note(line)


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
	main.game_map.selection_mgr.order_place = goals.values()[0]
	main.game_map.selection_mgr.order_out(TapRules.Order.BACK, null)
	_falling_back.merge(goals, true)
	var line: String = ("%d run%s into town." if to_town else "%d fall%s back.") % [sent, "s" if sent == 1 else ""]
	if danger:
		line += " Enemies are there."
	elif not to_town and _backs_told < HELP_PULLS:
		_backs_told += 1
		line += " Pull again to go farther."
	if danger:
		deck.say(line)
	else:
		deck.note(line)


## The finger went down within `reach` of a man of yours who fights, was hit a moment
## ago or falls back: he and all who stand around him.
func _beset_at(place: Vector2, reach: float) -> Array:
	var selection: SelectionManager = main.game_map.selection_mgr
	var men: Array = main._player_units[0].filter(picker.is_fighter)
	var him: UnitBase = null
	var nearest: float = reach
	for man: UnitBase in men:
		var away: float = selection._unit_figure_distance(man, place)
		if away <= nearest and (is_falling_back(man) or SelectionManager.is_in_fight([man])):
			nearest = away
			him = man
	if him == null:
		return []
	for group: Array in ArmyPicker.split(men.filter(func(man: UnitBase) -> bool: return not resting.is_resting(man))):
		if him in group:
			return group
	return [him]


## He still runs where a pull down sent him.
func is_falling_back(unit: UnitBase) -> bool:
	return _falling_back.has(unit.get_instance_id()) and unit.current_state == UnitBase.State.MOVING and not unit.attack_move


func falls_back_to(unit: UnitBase) -> Vector2:
	return _falling_back[unit.get_instance_id()]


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


## A plain walk: nobody stops to fight. Those who stand together go together, around
## the enemies one knows; `Resting` leads them on from there.
func _send_running(units: Array, home: BuildingBase) -> bool:
	var exit: Dictionary = main._resolve_production_egress(home)
	if not exit["valid"]:
		return false
	var circles: Array[Vector3] = resting.dangers()
	var sent: int = 0
	for group: Array in FallBack.groups(units):
		var men: Array[UnitBase] = []
		men.assign(group)
		var first: Vector2i = FallBack.leg(main.game_map, main.game_map.world_to_tile(RallyMode.middle_man(men).global_position), exit["tile"], circles)
		sent += main._dispatch_unit_movement(men, first, false, false, false)
		resting.lead_around(men, Vector2.INF if first == exit["tile"] else main.game_map.tile_to_world(first))
	return sent > 0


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

func _runners(place: Vector2) -> Array[Node2D]:
	var units: Array = _picked().filter(picker.is_fighter)
	if units.is_empty():
		return []
	var home: BuildingBase = home_for(PullBack.middle(units))
	var towns: Array[Vector2] = []
	for town: BuildingBase in _homes():
		towns.append(town.global_position)
	return PullBack.runners(units, (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1],
		home.global_position if home != null else Vector2.INF, _their_towns(), place, _their_buildings(), _their_towns() + _their_towns(BuildingData.BuildingType.WATCH_TOWER), towns)


## The Town Centers of theirs one has seen, or what else of theirs has this type.
func _their_towns(type: int = BuildingData.BuildingType.TOWN_CENTER) -> Array[Vector2]:
	var towns: Array[Vector2] = []
	for record: Dictionary in main.game_map._ensure_fog_memory().buildings.values():
		if int(record.owner) != 0 and int(record.type) == type:
			towns.append(Vector2(record.x, record.y))
	return towns


## Every building of theirs one has seen.
func _their_buildings() -> Array[Vector2]:
	var places: Array[Vector2] = []
	for record: Dictionary in main.game_map._ensure_fog_memory().buildings.values():
		if int(record.owner) != 0:
			places.append(Vector2(record.x, record.y))
	return places


func _on_order_given(order: TapRules.Order, target: Node2D) -> void:
	if order in [TapRules.Order.MARCH, TapRules.Order.STORM, TapRules.Order.ATTACK, TapRules.Order.RUN, TapRules.Order.NEXT, TapRules.Order.BACK]:
		_orders_given += 1
	if order != TapRules.Order.NEXT:
		_forget_falling(_picked())
	# The next tap on the button only makes sure of them.
	_shown_by = &""
	_picked_by = &""
	_is_used = true
	_had_order = _had_before_scout if main.game_map.selection_mgr.is_scout_in_hand() else true
	var men: int = _fighters().size()
	# Who leaves the hand is counted once more.
	var sends_off: bool = main.game_map.selection_mgr.sends_off
	var run: int = men if main.game_map.selection_mgr.runners.is_empty() else main.game_map.selection_mgr.runners.size()
	if order == TapRules.Order.RUN and run < men:
		deck.say("%s, %s." % [_count("run", run), _count("march", men - run)])
	elif order == TapRules.Order.RUN:
		_runs_told += 1
		deck.note("%s%s" % [_count("run", run), " and %s not fight." % ("does" if run == 1 else "do") if _runs_told <= HELP_PULLS else "."])
	var enemy: bool = is_instance_valid(target) and (target is UnitBase or target is BuildingBase) and target.player_owner != 0
	# An enemy building out of sight, which they go to.
	var seen: String = main.game_map.selection_mgr.seen_name
	var site: Node2D = _site_first() if order == TapRules.Order.NEXT else null
	if site != null:
		deck.say("Next, after the %s." % ("Site" if site == main.game_map.sacred_site else "shrine"))
	elif order == TapRules.Order.NEXT and men == 0:
		deck.note("He goes there next.")
	elif order == TapRules.Order.NEXT and (enemy or not seen.is_empty() or sends_off or _nexts_told < HELP_PULLS or not main.game_map.selection_mgr.is_picked_in_view()):
		_nexts_told += 1
		deck.note("Next: the %s." % (_name_of(target) if enemy else seen) if enemy or not seen.is_empty() else "They go there next." + ("" if sends_off else " A tap sends them now."))
	var in_view: bool = main.game_map.selection_mgr.is_picked_in_view() and not sends_off
	if order == TapRules.Order.MARCH and not seen.is_empty():
		deck.note("Marching to the %s" % seen if in_view else "%d to the %s." % [men, seen])
	elif order == TapRules.Order.MARCH:
		_say_march(target)
	elif order == TapRules.Order.STORM:
		_say_storm()
	marks.confirm(target if order not in [TapRules.Order.MARCH, TapRules.Order.STORM, TapRules.Order.RUN, TapRules.Order.BACK] else null)
	if order == TapRules.Order.RUN:
		marks.run(run, main.game_map.selection_mgr.order_place)
	if order == TapRules.Order.ATTACK and is_instance_valid(target):
		if target is UnitBase and _fighters().all(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.SIEGE):
			_say_siege(target)
			return
		var far: bool = _fighters().all(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.global_position, target.global_position) > FAR_TILES)
		if far and not in_view:
			deck.say("%s the %s, from far away." % [_count("attack", men), _name_of(target)])
		else:
			deck.note("Attacking the %s" % _name_of(target) if in_view else "%s the %s." % [_count("attack", men), _name_of(target)])
		_look_who_rested()
		if not _warriors_told and target is UnitBase and UnitAbilities.stops_charge(target) and not _rested.is_empty():
			_warriors_told = true
			deck.say("Warriors stop a charge.")


## What they take before they go on.
func _site_first() -> Node2D:
	for unit: Node2D in _picked().filter(picker.is_fighter):
		var site: Node2D = null if _runs(unit) else NextOrders.site_in_hand(unit)
		if site != null:
			return site
	return null


func _fighters() -> Array:
	return _picked().filter(picker.is_fighter)


## "9 run", "1 runs", "9 march".
static func _count(verb: String, men: int) -> String:
	return "%d %s%s" % [men, verb, ("es" if verb.ends_with("ch") else "s") if men == 1 else ""]


## Every order has its line, or one does not know whether it was heard: who marches
## where, that who marches at a fight goes on fighting, and which Siege stays with the
## building it hits.
func _say_march(site: Node2D) -> void:
	var men: Array = _fighters()
	if men.is_empty():
		return
	var stay: int = UnitBattleSense.stays_at_building(men, main.game_map.selection_mgr.order_place).size()
	var go: int = men.size() - stay
	var rest: String = "" if stay == 0 else " %d Siege stay%s." % [stay, "s" if stay == 1 else ""]
	var line: String
	if not PullBack.fights(men, (orders.handlers[&"field"] as FieldOrders).armed_enemies(), main._player_buildings[1]).is_empty():
		line = _count("march", go) + " and fight%s." % ("s" if go == 1 else "") + rest
	else:
		line = _count("march", go) + " there." if site == null else "%d to the %s." % [go, "Sacred Site" if site == main.game_map.sacred_site else "shrine"]
		if rest == "" and main.game_map.selection_mgr.sends_off and _orders_given > HELP_TAPS and _orders_given <= HELP_ORDERS:
			rest = ArmyPicker.HELP_PULL
		line += rest
	if stay > 0:
		deck.say(line)
	else:
		deck.note(line)


func _say_storm() -> void:
	var men: Array = _fighters()
	var stay: int = UnitBattleSense.stays_at_building(men, main.game_map.selection_mgr.order_place).size()
	var line: String = _count("attack", men.size() - stay) + " all the way."
	if stay > 0:
		deck.say("%s %d Siege stay%s." % [line, stay, "s" if stay == 1 else ""])
	else:
		deck.note(line)


## Siege hits no men: it takes the building beside him.
func _say_siege(target: UnitBase) -> void:
	var building: BuildingBase = UnitBattleSense.building_beside(target, _fighters()[0])
	marks.confirm(target if building == null else building)
	deck.say("Siege is for buildings. It goes there." if building == null else "Siege takes the %s." % building.building_name)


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
		deck.say("%s. %d food." % [String(node.kind).capitalize(), node.remaining])
	elif node is BuildingBase:
		deck.say("Enemy %s. %d of %d health." % [node.building_name, ceili(node.hp), ceili(node.max_hp)])
	elif node is ResourceNode:
		deck.say("%d %s left here." % [node.remaining, node.resource_type])
