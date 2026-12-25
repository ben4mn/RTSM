class_name FightView
extends Node
## Keeps the picked men and those they fight clear of the buttons. A button that picks
## them moves the picture at once. Else, when no finger has touched anything for a while,
## the view glides there slowly, and only as far as it must.
## A bar that opens over them lifts the picture, and closing it lets it down.
## It never leads the view to men who are not on the screen.

const LOOK_SECONDS := 0.2
## No finger on the map or a button for this long: nothing slides away while he aims.
const REST_SECONDS := 2.5
## The player, or a button, has moved the view: it stays there this long.
const OWN_LOOK_SECONDS := 3.0
## Screen units in a second, and how fast it gets up to that.
const SPEED := 50.0
const GATHER_SPEED := 160.0
## It slows down over this many seconds before it stops.
const SLOW_SECONDS := 0.4
## Less than this out of place is left as it is.
const LEAST := 40.0
## Air around them.
const MARGIN := 10.0
## A man, seen from his feet.
const FIGURE := Rect2(-14, -42, 28, 50)
const LIFT_SECONDS := 0.18
## Where men on a march are this much later counts.
const AHEAD_SECONDS := 2.0

var main: Node2D
var deck: ControlDeck
var look: LookRules
var picker: ArmyPicker

var _map: Node2D
## Finger -> true when it began on the map.
var _fingers: Dictionary[int, bool] = {}
var _rested: float = 0.0
var _own_look: float = OWN_LOOK_SECONDS
var _camera: Vector2
var _until_look: float = 0.0
## How far the picture still has to move, in screen units.
var _way := Vector2.ZERO
var _gliding: bool = false
var _speed: float = 0.0
## What an open bar has lifted the picture by, in the world.
var _lifted := Vector2.ZERO
var _lift_from: Vector2
var _lift_to := Vector2.INF
var _lift_left: float = 0.0


func setup(for_main: Node2D, for_deck: ControlDeck, for_look: LookRules, for_picker: ArmyPicker) -> void:
	name = "FightView"
	main = for_main
	deck = for_deck
	look = for_look
	picker = for_picker
	_map = main.game_map
	_camera = _map.camera.position
	# Later in the frame, when the bar knows whether the next age stands in it.
	deck.bar_changed.connect(_on_bar_changed, CONNECT_DEFERRED)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED]:
		_fingers.clear()


func _input(event: InputEvent) -> void:
	if not event is InputEventScreenTouch:
		return
	var touch := event as InputEventScreenTouch
	if touch.pressed:
		_fingers[touch.index] = not deck.owns_point(touch.position)
	else:
		_rested = 0.0
		_fingers.erase(touch.index)


## A finger is down, on the map or on a button.
func is_touched() -> bool:
	return not _fingers.is_empty()


func is_map_touched() -> bool:
	return _fingers.values().has(true)


func _process(delta: float) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	var seconds: float = delta / maxf(0.01, Engine.time_scale)
	_rested += seconds
	_own_look += seconds
	if _map.camera.position != _camera:
		_forget_lift()
		_own_look = 0.0
		_camera = _map.camera.position
	if _lift_to.is_finite():
		_lift(seconds)
		return
	if not _may_glide():
		_gliding = false
		_speed = 0.0
		return
	_until_look -= seconds
	if _until_look <= 0.0:
		_until_look = LOOK_SECONDS
		_way = way_out()
		_gliding = _way.length() > (1.0 if _gliding else LEAST)
	if _gliding:
		_glide(seconds)
	else:
		_speed = 0.0


func _may_glide() -> bool:
	return _fingers.is_empty() and _rested >= REST_SECONDS and _own_look >= OWN_LOOK_SECONDS \
		and not GameManager.reduced_motion and not _map.selection_mgr.deck_tap.is_valid() and not _is_at_work()


## With nobody picked and a row open, or a building that can still be moved, he looks at
## his town and not at them.
func _is_at_work() -> bool:
	return _map.selection_mgr.selected.is_empty() and (deck.bar_name != &"" or (main.deck_orders.handlers[&"build"] as BuildOrders).fresh.is_open())


## A button has picked men who fight under the buttons, most of them: the picture makes
## room while the thumb is on its way to the map. True when it moves. While he sees half of
## them it stays, since he has aimed in it, and glides later.
func make_room() -> bool:
	if is_map_touched() or _map.selection_mgr.deck_tap.is_valid() or _sees_half():
		return false
	var way: Vector2 = way_out()
	if way.length() <= LEAST:
		return false
	_forget_lift()
	_start_lift(-way / _map.camera.zoom.x)
	return true


## No button lies on half of the picked, or more.
func _sees_half() -> bool:
	var screen: Transform2D = _map.get_viewport().get_canvas_transform()
	var field: Rect2 = look.field()
	var covers: Array[Rect2] = look.covers()
	var men: Array = _map.selection_mgr.selected.filter(func(man: Variant) -> bool: return picker.is_fighter(man) and picker.is_on_screen(man))
	return men.filter(func(man: UnitBase) -> bool: return LookRules.is_clear(screen * (man.get_visual_position() + ArmyPicker.BODY), field, covers)).size() * 2 >= men.size()


func _glide(seconds: float) -> void:
	_speed = move_toward(_speed, minf(SPEED, _way.length() / SLOW_SECONDS), GATHER_SPEED * seconds)
	var step: Vector2 = _way.limit_length(_speed * seconds)
	_way -= step
	_move_to(_camera - step / _map.camera.zoom.x)


func _move_to(place: Vector2) -> void:
	_map.camera.position = _map.get_clamped_camera_focus(place)
	_camera = _map.camera.position


## How far the picture must move on the screen until they stand free.
func way_out() -> Vector2:
	var subject: Rect2 = _subject()
	return LookRules.shortest_way_out(subject, look.field(), look.covers()) if subject.has_area() else Vector2.ZERO


## The picked men on the screen and whom they fight; while nobody fights, those
## who march to a place on it. With nobody in the hand those who strike a man: you still
## watch them. On the screen, no larger than the free part.
func _subject() -> Rect2:
	var view: Transform2D = _map.get_viewport().get_canvas_transform()
	var screen: Rect2 = _map.get_viewport().get_visible_rect()
	var fight := PackedVector2Array()
	var march := PackedVector2Array()
	var men: Array = _map.selection_mgr.selected.filter(picker.is_fighter)
	if men.is_empty():
		men = main._player_units[0].filter(func(entry: Variant) -> bool:
			return picker.is_fighter(entry) and entry.current_state == UnitBase.State.ATTACKING and is_instance_valid(entry.attack_target) and entry.attack_target is UnitBase)
	for entry: Variant in men:
		var man := entry as UnitBase
		var at: Vector2 = view * man.get_visual_position()
		if not screen.has_point(at):
			continue
		if man.current_state == UnitBase.State.ATTACKING:
			fight.append(at)
			for target: Variant in [man.attack_target, man.attack_building_target]:
				if is_instance_valid(target):
					fight.append(view * (target as Node2D).global_position)
		elif man.current_state == UnitBase.State.MOVING and fight.is_empty() and screen.has_point(view * man.move_target):
			# Who only walks past under a button needs no other view.
			march.append(at.lerp(view * man.move_target, minf(1.0, man.speed * AHEAD_SECONDS / maxf(1.0, man.global_position.distance_to(man.move_target)))))
			march.append(view * man.move_target)
	var places: PackedVector2Array = march if fight.is_empty() else fight
	if places.is_empty():
		return Rect2()
	var zoom: float = _map.camera.zoom.x
	var figure := Rect2(FIGURE.position * zoom, FIGURE.size * zoom).grow(MARGIN)
	var room: Vector2 = ((look.free_part().size - figure.size) * 0.5).max(Vector2.ONE)
	var middle := Vector2.ZERO
	for place: Vector2 in places:
		middle += place / places.size()
	# Most of them, when they stand too far apart for all.
	var around := Rect2(middle - room, room * 2.0)
	var most := Rect2(middle, Vector2.ZERO)
	for place: Vector2 in places:
		if around.has_point(place):
			most = most.expand(place)
	return Rect2(most.position + figure.position, most.size + figure.size)


# --- A bar over them ---

func _on_bar_changed(bar: StringName) -> void:
	if not is_inside_tree():
		return  # The match ended in the same frame.
	# A move that has not ended yet counts as done.
	if _lift_to.is_finite():
		_move_to(_lift_to)
		_lift_to = Vector2.INF
	if _map.camera.position != _camera:
		_forget_lift()
	if is_map_touched() or _map.selection_mgr.deck_tap.is_valid():
		return
	var zoom: float = _map.camera.zoom.x
	if bar != &"":
		# They stand clear but for the bar: only that counts, and only upwards.
		var subject: Rect2 = _subject()
		var ground: float = look.field().end.y
		var plans: Rect2 = (deck.panel(bar) as DeckBar).above
		if plans.has_area() and plans.position.x < subject.end.x and plans.end.x > subject.position.x:
			ground = minf(ground, plans.position.y)
		var up: float = minf(0.0, ground - subject.end.y)
		if up < -1.0 and subject.has_area():
			_start_lift(Vector2(0.0, -up / zoom))
			_lifted += _lift_to - _camera
	elif _lifted != Vector2.ZERO:
		var back: Vector2 = -_lifted
		_lifted = Vector2.ZERO
		_start_lift(back)


func _start_lift(by: Vector2) -> void:
	_camera = _map.camera.position
	_lift_from = _camera
	_lift_to = _map.get_clamped_camera_focus(_camera + by)
	_lift_left = 0.0 if GameManager.reduced_motion else LIFT_SECONDS


func _lift(seconds: float) -> void:
	_lift_left -= seconds
	var part: float = clampf(1.0 - _lift_left / LIFT_SECONDS, 0.0, 1.0)
	_move_to(_lift_from.lerp(_lift_to, smoothstep(0.0, 1.0, part)))
	if part >= 1.0:
		_lift_to = Vector2.INF


func _forget_lift() -> void:
	_lifted = Vector2.ZERO
	_lift_to = Vector2.INF
