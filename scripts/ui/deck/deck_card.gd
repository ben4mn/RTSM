class_name DeckCard
extends Control
## One button of the deck. It follows its own finger, so any number of cards
## and the map can be touched at once. It only reports; it never decides.

## args: {"kind": StringName, "position": Vector2 (viewport), "count": int}
## kind is one of
##   down         the finger landed (`on_down` cards; these report no tap, but a
##                lift where another card taps)
##   tap          lifted on the card, or a short press on a CONFIRM card
##   hold         held long enough (Hold.ONCE)
##   repeat       again and again while held (Hold.REPEAT), count is 1, 2, 3...
##   confirm      the ring filled (Hold.CONFIRM)
##   drag_start, drag_move, drop, drag_cancel      (draggable)
##   pull_start, pull_cancel, pull     a short stroke down that began here (`pull`)
##   raise_start, pull_cancel, raise   the same up, inside `drag_from` (`rises`)
##   down, slide, lift, drag_cancel   every move of the finger (`leads`)
signal acted(id: StringName, args: Dictionary)
## It goes away or moves: the place (viewport units) it had until now.
signal left_place(rect: Rect2, was_inert: bool)

enum Hold { NONE, ONCE, REPEAT, CONFIRM }
## CARD: name on top, picture left, prices stacked right. PAD: icon over a
## name, a number beside the icon. WIDE: icon beside two lines. TEXT: caption,
## note, then the prices or what is needed, without a picture. TALL: name,
## picture (in a ring while it runs) and note below each other. Its price stands
## outside of it.
enum Layout { CARD, PAD, WIDE, TEXT, TALL }
## LIT: its bar is open, or it waits for its place. GOLD: do this now.
## GREY: named, but not possible yet. PICKED and UNPICKED: soldiers.
## ALARM: somebody attacks you.
enum Look { NORMAL, LIT, GOLD, GREY, PICKED, UNPICKED, ALARM }

const HAPTICS := preload("res://scripts/ui/haptics.gd")
const FACE: FontFile = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const HOLD_MSEC: Dictionary[Hold, int] = {Hold.NONE: 0, Hold.ONCE: 350, Hold.REPEAT: 400, Hold.CONFIRM: 250}
const REPEAT_MSEC := 280
const SECOND_TAP_MSEC := 1000
## A finger this far outside the card has still not left it.
const REACH := 6.0
const TEXT_SIZE := 14
const TEXT_MIN := 13
## What the star takes from the line of the name.
const STAR_ROOM := 15.0
const PRICE_GAP := 1.0
const SETTLE_MSEC := 250
## One that comes by itself leaves its place to the map this long: the finger on
## its way meant what was there before. From then on it works at once.
const ARRIVE_MSEC := 300
## In the place of another card, or with another meaning: so long it is deaf.
const TURN_MSEC := 300
const PRICE_LINE := 13.5
const TIME_GAP := 4.0
## The prices take this much of the width at most.
const PRICE_SHARE := 0.62
const LACK := Color("ff9d8a")
const ALARM_FILL := Color("5b302a")
const MINT := Color("8fe3b4")
const NO_FINGER := -1
## The finger that holds the bar's button lies on this card.
const LENT := -2
## A sideways slide this long starts the drag of a card that `slides`. A finger
## that has moved this far is dragging, so it no longer starts a repeat.
const SLIDE := 12.0
const POP_FROM := 0.5
const DEAF_ALPHA := 0.5
const POP_SECONDS := 0.35

## A real finger has touched this screen.
static var touched: bool = false

var id: StringName
var hold: Hold = Hold.NONE
## How long a finger must stay for `hold`, the first `repeat` or `confirm`.
## 0 takes the usual time of its kind.
var hold_msec: int = 0
## Acts the moment the finger lands, not when it lifts.
var on_down: bool = false
var draggable: bool = false
## A drag begins only once the finger has left this rectangle (viewport
## units); lifting inside it does nothing. Empty: the card itself.
var drag_from: Rect2
## How far it takes touches beyond its left, top, right and bottom: at the edge
## of the screen up to that edge. `place()` sets it.
var beyond := Vector4.ZERO
## A short sideways slide starts a drag before the finger has left the card,
## for a bar that scrolls.
var slides: bool = false
## Reports its finger wherever it goes: what it opens is there while it is held.
## With holds switched off it is a card like all others.
var leads: bool = false
## (point of the screen) -> bool: a finger there means the map all the same.
var lets_through: Callable = Callable()
## Reads the short stroke down from this button. Null where that means nothing.
var pull: PullRules
## With `pull`: a short stroke up means something, too.
var rises: bool = false
## Asked before each repeat, and before a hold (Hold.ONCE): false waits (online, until
## the queue has grown; Army, while the other thumb is on the map).
var repeat_gate: Callable = Callable()

var layout: Layout = Layout.CARD: set = _set_layout
var look: Look = Look.NORMAL: set = _set_look
var caption: String = "": set = _set_caption
## A second line. On a CARD it stands in the place of the prices.
var note: String = "": set = _set_note
var icon: Texture2D: set = _set_icon
## {"food": 50, "gold": 20}; amounts named in `missing` turn light red.
var cost: Dictionary = {}: set = _set_cost
var missing: Dictionary = {}: set = _set_missing
## A number: beside the icon on a PAD, in the top right corner elsewhere.
var badge: String = "": set = _set_badge
var badge_warn: bool = false: set = _set_badge_warn
## On a PAD: so many more are on their way, a small number in the corner.
var coming: int = 0: set = _set_coming
## On a TEXT card, in the place of the prices: "12 s". On a CARD, a line under
## picture and prices: "3 upgrades".
var need: String = "": set = _set_need
## On a TEXT card: how long it takes, small beside the prices where there is
## room (`shows_seconds`); 0 nothing.
var seconds: int = 0: set = _set_seconds
## On a WIDE card: a purchase failed because of this stock.
var short: bool = false: set = _set_short
## A small gold dot: something here stands idle.
var dot: bool = false: set = _set_dot
## It came with the last age: a soft mint glow, on a PAD a small mint dot.
var fresh: bool = false: set = _set_fresh
## A small plus: this adds a building.
var plus: bool = false: set = _set_plus
## On a CARD: an arrow to this picture, for a building that is needed first.
var leads_to: Texture2D: set = _set_leads_to
## On a WIDE card: a person and this number after the note; below 0 nothing.
var crew: int = -1: set = _set_crew
var star: bool = false: set = _set_star
## 0 to 1 along the lower edge; below 0 draws nothing.
var progress: float = -1.0: set = _set_progress
## 0 to 1 around the icon; below 0 draws nothing.
var ring: float = -1.0: set = _set_ring
var ring_color: Color = MINT: set = _set_ring_color
## A one-colour picture on a WIDE card: it takes the ink on a light plate.
var plain_icon: bool = false
## The guided start points here.
var pointed: bool = false: set = _set_pointed
## Its bar is open: until then it is the button that closes it, and says so.
var closes: bool = false: set = _set_closes
## Drawn, swallows touches, does nothing.
var inert: bool = false: set = _set_inert
## Gold waits as a thin edge while a fight is on the screen; set by the deck.
var hushed: bool = false: set = _set_hushed
## Stays gold all the same (the bell).
var loud: bool = false
## A thin gold edge: a good idea now, but no more than that.
var wanted: bool = false: set = _set_wanted
## So many taps came too early and are carried out once their price is there.
var waits: int = 0: set = _set_waits
var kept: bool:
	get: return waits > 0
## Words that did not fit when it was last drawn, for tests.
var cut: Array[String] = []
## On a WIDE card: only its picture, in a circle.
var is_small: bool = false: set = _set_small
## Called with this card once its picture and words are drawn, for a mark only
## one panel needs. Its owner calls `queue_redraw()` when the mark changes.
var draw_extra: Callable = Callable()

var _finger: int = NO_FINGER
var _pressed_at: int = 0
var _position: Vector2
var _landed: Vector2
## The finger is beside the card but inside `drag_from`.
var _left: bool = false
var _spent: bool = false
var _dragging: bool = false
## &"pull" or &"raise" while lifting the finger means that.
var _pulling: StringName = &""
var _leading: bool = false
var _repeats: int = 0
var _next_repeat: int = 0
var _ignore_until: int = 0
var _waking: Tween
var _seen_since: int = 0
var _here_from: int = 0
var _tapped_at: int = -SECOND_TAP_MSEC
var _fill: float = 0.0
var _glow: PointerGlow


func _init(card_id: StringName = &"") -> void:
	id = card_id
	name = node_name(card_id)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func _ready() -> void:
	set_process(false)


static func node_name(card_id: StringName) -> String:
	return String(card_id).replace(":", "_")


## Sets any of the fields above by name; unknown names are an error.
func apply(state: Dictionary) -> void:
	for key: String in state:
		assert(key in self, "DeckCard has no field %s" % key)
		set(key, state[key])


## For the keyboard, tests and dev tools.
func press(kind: StringName = &"tap", at: Vector2 = Vector2.INF) -> void:
	if is_visible_in_tree() and not inert:
		_report(kind, at if at.is_finite() else get_global_rect().get_center(), 1)


func is_held() -> bool:
	return _finger != NO_FINGER


## The hold of this press was already reported.
func has_fired() -> bool:
	return is_held() and _repeats > 0


func is_dragging() -> bool:
	return _dragging


func hold_time() -> int:
	return hold_msec if hold_msec > 0 else HOLD_MSEC[hold]


## The finger stays, but lifting it is no longer a tap and no hold will fire.
## For a second finger that gave the order while this card was held. Without a
## finger there is nothing to take: the next tap must count.
func consume_press() -> void:
	if _finger == NO_FINGER:
		return
	_stop_pulling()
	_spent = true
	_fill = 0.0
	queue_redraw()


func cancel_press() -> void:
	if _finger == NO_FINGER:
		return
	if _dragging or _leading:
		_report(&"drag_cancel", _position)
	_stop_pulling()
	_end()


## The finger that slid here from the button of the bar takes this card as if
## it had landed on it. False while another finger has it, or it takes none.
func lend(at: Vector2) -> bool:
	if _finger != NO_FINGER or inert or not is_visible_in_tree() or Time.get_ticks_msec() < _ignore_until:
		return false
	_take(LENT, at)
	return true


func is_lent() -> bool:
	return _finger == LENT


## The sliding finger is still on this card. Only one that rests holds it.
func slide_lent(at: Vector2) -> void:
	_position = at
	if _repeats == 0 and at.distance_to(_landed) > SLIDE:
		_landed = at
		_pressed_at = Time.get_ticks_msec()
		_next_repeat = _pressed_at + hold_time()


## The sliding finger lifts here, or leaves.
func end_loan(lifts: bool) -> void:
	if _finger != LENT:
		return
	if lifts:
		_lift()
	else:
		cancel_press()


## Deaf for a moment: a bar that opens under a finger must not take the tail
## of the same tap. One that is deaf so long that he could wonder looks like it.
func ignore_presses(msec: int) -> void:
	_ignore_until = Time.get_ticks_msec() + msec
	if _waking != null:
		_waking.kill()
		_waking = null
	self_modulate.a = 1.0
	if msec >= ControlDeck.LEAVE_MSEC and is_inside_tree():
		self_modulate.a = DEAF_ALPHA
		_waking = create_tween().set_ignore_time_scale().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_waking.tween_property(self, "self_modulate:a", 1.0, 0.0).set_delay(msec / 1000.0)


## It means something else now: a finger on its way down did not mean that. In a
## bar that has only just opened it is no change.
func turned() -> void:
	if is_settled():
		cancel_press()
		ignore_presses(TURN_MSEC)


## The number in its corner: a unit that waits counts as those in the queue do.
func shown_badge() -> String:
	return str(int(badge) + waits) if kept and hold == Hold.REPEAT and leads_to == null else badge


## The player has seen it here for a while.
func is_settled() -> bool:
	return is_inside_tree() and is_visible_in_tree() and Time.get_ticks_msec() - _seen_since > SETTLE_MSEC


func seen_for() -> int:
	return Time.get_ticks_msec() - _seen_since


## False while it has only just come: its place is still the map's.
func is_here() -> bool:
	return Time.get_ticks_msec() >= _here_from


## A finger at this point of the screen means the map under the card.
func passes(point: Vector2) -> bool:
	return lets_through.is_valid() and bool(lets_through.call(point))


func shown_caption() -> String:
	return "Close" if closes else caption


## Jumps up a little, for a button that is there for the first time.
func pop() -> void:
	if GameManager.reduced_motion:
		return
	pivot_offset = size * 0.5
	scale = Vector2.ONE * POP_FROM
	create_tween().set_ignore_time_scale().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(self, "scale", Vector2.ONE, POP_SECONDS)


## `rect` is in viewport units. A card that moves in its panel drops its press; one that
## only gets wider or narrower, because its words change, keeps the finger that is still
## on it. When the whole screen changes the deck drops them all.
func place(rect: Rect2) -> void:
	var panel := get_parent() as DeckPanel
	if panel != null and panel.deck != null and not panel.deck.geometry.is_empty():
		beyond = DeckGeometry.beyond(rect, panel.deck.geometry)
	var local := Rect2(rect.position - (get_parent() as Control).global_position, rect.size)
	if not local.is_equal_approx(Rect2(position, size)):
		if not local.position.is_equal_approx(position) or not rect.has_point(_landed):
			cancel_press()
		if is_visible_in_tree():
			_leave_place()
		position = local.position
		size = local.size
		queue_redraw()


## Where it takes touches, in viewport units.
func touch_rect() -> Rect2:
	return get_global_transform() * _touch_area()


func _touch_area() -> Rect2:
	return Rect2(Vector2.ZERO, size).grow_individual(beyond.x, beyond.y, beyond.z, beyond.w)


func _has_point(point: Vector2) -> bool:
	return is_here() and _touch_area().has_point(point) and not passes(get_global_transform() * point)


## Where fingers play the pointer seems to rest where one was: no bubble there. An
## opened iPhone Duo may call itself a Mac, so one real touch counts as well.
func _get_tooltip(_at: Vector2) -> String:
	return "" if touched or ["mobile", "web_ios", "web_android"].any(OS.has_feature) else tooltip_text


static func note_touch(event: InputEvent) -> void:
	touched = touched or event is InputEventScreenTouch and event.device != InputEvent.DEVICE_ID_EMULATION


func _gui_input(event: InputEvent) -> void:
	# The first finger also arrives as an emulated mouse; only touches count.
	accept_event()
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_begin(touch.index, touch.position)
		elif touch.index == _finger:
			if touch.canceled:
				cancel_press()
			else:
				_move(touch.position)
				_lift()
	elif event is InputEventScreenDrag and (event as InputEventScreenDrag).index == _finger:
		_move((event as InputEventScreenDrag).position)


func _begin(finger: int, point: Vector2) -> void:
	# A finger of its own comes before one that slid here.
	end_loan(false)
	# Two fingers drumming on one card: the next one lands before the first
	# lifts. The first has tapped, and the card follows the new one.
	if _finger != NO_FINGER and hold in [Hold.NONE, Hold.REPEAT] and _repeats == 0 and not _dragging:
		_lift()
	if Time.get_ticks_msec() < _ignore_until:
		return
	if _finger != NO_FINGER or inert or not is_visible_in_tree():
		return
	_take(finger, get_global_transform() * point)
	_leading = leads and GameManager.hold_shortcuts_enabled
	if on_down or _leading:
		_report(&"down", _position)


func _take(finger: int, at: Vector2) -> void:
	_finger = finger
	_pressed_at = Time.get_ticks_msec()
	_next_repeat = _pressed_at + hold_time()
	_position = at
	_landed = at
	if pull != null:
		pull.press(_landed, _pressed_at)
	set_process(hold != Hold.NONE and GameManager.hold_shortcuts_enabled)
	queue_redraw()


func _move(point: Vector2) -> void:
	var before: Vector2 = _position
	_position = get_global_transform() * point
	if pull != null and not _dragging and not _leading:
		pull.move(_position, Time.get_ticks_msec())
		if _is_pulled():
			return
	if _leading:
		if _position != before:
			_report(&"slide", _position)
	elif _dragging:
		if _position != before:
			_report(&"drag_move", _position)
	elif not _spent and (not _touch_area().grow(REACH).has_point(point) or (slides and absf(_position.x - _landed.x) > SLIDE)):
		if draggable and not (drag_from.has_area() and drag_from.has_point(_position)):
			_dragging = true
			_fill = 0.0
			set_process(false)
			queue_redraw()
			_report(&"drag_start", _position)
		elif not draggable:
			consume_press()
		else:
			_left = true


## Says when it begins and when it is over: too long, too slow, not straight.
func _is_pulled() -> bool:
	var stroke: StringName = _stroke()
	if stroke != _pulling:
		_stop_pulling()
		if stroke != &"":
			_pulling = stroke
			_left = true
			set_process(true)
			_report(StringName(stroke + "_start"), _landed)
	return stroke != &""


## A stroke up that has left the pad is a drag onto the map, one after a hold is
## neither, and one from below the button belongs to the phone.
func _stroke() -> StringName:
	if _spent:
		return &""
	var now: int = Time.get_ticks_msec()
	if pull.is_pull_off_button(now, get_viewport_rect().size.y):
		return &"pull"
	if rises and _repeats == 0 and drag_from.has_point(_position) and get_global_rect().grow(REACH).has_point(_landed) and pull.is_rise_off_button(now):
		return &"raise"
	return &""


func _stop_pulling() -> void:
	if _pulling != &"":
		_pulling = &""
		_report(&"pull_cancel", _landed)


func _lift() -> void:
	var kind: StringName = &""
	if _pulling != &"":
		kind = _pulling
		_pulling = &""
	elif _leading:
		kind = &"lift"
	elif _dragging:
		kind = &"drop"
	# What a card says when it is held does not take the purchase from a finger that slid here.
	elif not _spent and (not _left or pull != null and pull.is_slip_on_button()) and (_repeats == 0 or _finger == LENT and hold == Hold.ONCE):
		kind = &"lift" if on_down else &"tap"
		if hold == Hold.CONFIRM and not GameManager.hold_shortcuts_enabled:
			if Time.get_ticks_msec() - _tapped_at <= SECOND_TAP_MSEC:
				kind = &"confirm"
				_tapped_at = -SECOND_TAP_MSEC
			else:
				_tapped_at = Time.get_ticks_msec()
	var at: Vector2 = _position
	_end()
	if kind != &"":
		_report(kind, at)


func _end() -> void:
	_finger = NO_FINGER
	_left = false
	_spent = false
	_dragging = false
	_leading = false
	_repeats = 0
	_fill = 0.0
	set_process(false)
	queue_redraw()


func _process(_delta: float) -> void:
	if _pulling != &"":
		if not _is_pulled():
			_move(get_global_transform().affine_inverse() * _position)
		return
	if pull != null and (not GameManager.hold_shortcuts_enabled or _position.y - _landed.y > SLIDE):
		return  # A slow stroke down is no hold.
	if _spent or (_left and _repeats == 0):
		return
	var now: int = Time.get_ticks_msec()
	if _fill < 1.0 and hold == Hold.CONFIRM:
		_fill = clampf(float(now - _pressed_at) / float(hold_time()), 0.0, 1.0)
		queue_redraw()
	if now < _next_repeat or (draggable and _repeats == 0 and hold == Hold.REPEAT and _position.distance_to(_landed) > SLIDE):
		return  # A slow drag is not a hold.
	match hold:
		Hold.CONFIRM:
			consume_press()
			_report(&"confirm", _position)
		Hold.ONCE:
			if _repeats == 0 and repeat_gate.is_valid() and not bool(repeat_gate.call()):
				_next_repeat = now + hold_time()
			elif _repeats == 0:
				_repeats = 1
				_report(&"hold", _position)
		Hold.REPEAT:
			if not repeat_gate.is_valid() or bool(repeat_gate.call()):
				_repeats += 1
				_next_repeat = now + REPEAT_MSEC
				_report(&"repeat", _position, _repeats)


func _report(kind: StringName, at: Vector2, count: int = 1) -> void:
	if kind in [&"down", &"tap", &"hold", &"repeat", &"confirm", &"drop", &"pull", &"raise"]:
		AudioManager.play_ui("button_click")
		HAPTICS.tap()
	acted.emit(id, {"kind": kind, "position": at, "count": count})


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_VISIBILITY_CHANGED:
			if is_visible_in_tree():
				_seen_since = Time.get_ticks_msec()
				var panel := get_parent() as DeckPanel
				_here_from = _seen_since + ARRIVE_MSEC if panel != null and panel.comes_unasked() else 0
			else:
				cancel_press()
				_leave_place()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			cancel_press()


## One that has faded, while another waits for a place on the map, had left before.
func _leave_place() -> void:
	if mouse_filter != MOUSE_FILTER_IGNORE:
		left_place.emit(touch_rect(), inert)


# --- Fields: each redraws only when it really changed ---

func _set_layout(value: Layout) -> void:
	if value != layout:
		layout = value
		queue_redraw()


func _set_look(value: Look) -> void:
	if value != look:
		look = value
		queue_redraw()


func _set_caption(value: String) -> void:
	if value != caption:
		# A name of its own, set by the panel, stays.
		if accessibility_name == caption:
			accessibility_name = value
		caption = value
		queue_redraw()


func _set_note(value: String) -> void:
	if value != note:
		note = value
		queue_redraw()


func _set_icon(value: Texture2D) -> void:
	if value != icon:
		icon = value
		queue_redraw()


func _set_cost(value: Dictionary) -> void:
	if value != cost:
		cost = value.duplicate()
		queue_redraw()


func _set_missing(value: Dictionary) -> void:
	if value != missing:
		missing = value.duplicate()
		queue_redraw()


func _set_badge(value: String) -> void:
	if value != badge:
		badge = value
		queue_redraw()


func _set_badge_warn(value: bool) -> void:
	if value != badge_warn:
		badge_warn = value
		queue_redraw()


func _set_coming(value: int) -> void:
	if value != coming:
		coming = value
		queue_redraw()


func _set_seconds(value: int) -> void:
	if value != seconds:
		seconds = value
		queue_redraw()


func _set_need(value: String) -> void:
	if value != need:
		need = value
		queue_redraw()


func _set_short(value: bool) -> void:
	if value != short:
		short = value
		queue_redraw()


func _set_dot(value: bool) -> void:
	if value != dot:
		dot = value
		queue_redraw()


func _set_fresh(value: bool) -> void:
	if value != fresh:
		fresh = value
		queue_redraw()


func _set_plus(value: bool) -> void:
	if value != plus:
		plus = value
		queue_redraw()


func _set_leads_to(value: Texture2D) -> void:
	if value != leads_to:
		leads_to = value
		queue_redraw()


func _set_crew(value: int) -> void:
	if value != crew:
		crew = value
		queue_redraw()


func _set_hushed(value: bool) -> void:
	if value != hushed:
		hushed = value
		if look == Look.GOLD:
			queue_redraw()


func _set_star(value: bool) -> void:
	if value != star:
		star = value
		queue_redraw()


func _set_progress(value: float) -> void:
	if not is_equal_approx(value, progress):
		progress = value
		queue_redraw()


func _set_ring(value: float) -> void:
	if not is_equal_approx(value, ring):
		ring = value
		queue_redraw()


func _set_ring_color(value: Color) -> void:
	if value != ring_color:
		ring_color = value
		queue_redraw()


func _set_pointed(value: bool) -> void:
	if value != pointed:
		pointed = value
		queue_redraw()
		if value:
			_glow = PointerGlow.new()
			add_child(_glow)
		else:
			_glow.queue_free()


func _set_closes(value: bool) -> void:
	if value != closes:
		closes = value
		queue_redraw()


func _set_wanted(value: bool) -> void:
	if value != wanted:
		wanted = value
		queue_redraw()


func _set_small(value: bool) -> void:
	if value != is_small:
		is_small = value
		queue_redraw()


func _set_waits(value: int) -> void:
	if value != waits:
		waits = value
		queue_redraw()


func _set_inert(value: bool) -> void:
	if value != inert:
		inert = value
		if inert:
			cancel_press()
		queue_redraw()


# --- Drawing ---

func _draw() -> void:
	cut.clear()
	var fill := Color(KingdomTheme.INK_PANEL, 0.96)
	var ink: Color = KingdomTheme.PARCHMENT
	var edge: Color = KingdomTheme.BORDER
	var edge_width: int = 1
	var art := Color.WHITE
	var light: bool = false
	match look:
		Look.LIT:
			light = true
			fill = KingdomTheme.PARCHMENT
			ink = KingdomTheme.PAPER_INK
			edge = KingdomTheme.PARCHMENT
		Look.GOLD:
			light = loud or not hushed
			edge = KingdomTheme.GOLD
			if light:
				fill = KingdomTheme.GOLD
				ink = KingdomTheme.INK
			else:
				edge_width = 2
		Look.GREY:
			ink = KingdomTheme.MUTED
		Look.PICKED:
			edge = KingdomTheme.PARCHMENT
			edge_width = 2
		Look.UNPICKED:
			ink = KingdomTheme.MUTED
			edge_width = 0
			art.a = 0.6
		Look.ALARM:
			fill = ALARM_FILL
			edge = LACK
			edge_width = 2
	if look == Look.GREY or inert:
		art.a = 0.42
	if is_held():
		fill = fill.darkened(0.12) if light else fill.lightened(0.14)
	var glows: bool = fresh and layout != Layout.PAD
	if glows:
		edge = Color(MINT, 0.6)
	if wanted:
		edge = KingdomTheme.GOLD
		edge_width = 2
	if pointed:
		edge = KingdomTheme.GOLD
		edge_width = 3
	if is_lent():
		edge = KingdomTheme.PARCHMENT
		edge_width = 3
	var plate := StyleBoxFlat.new()
	if glows:
		plate.shadow_color = Color(MINT, 0.4)
		plate.shadow_size = 6
	plate.bg_color = fill
	plate.border_color = edge
	plate.set_border_width_all(edge_width)
	plate.set_corner_radius_all(roundi(size.y * 0.5) if is_small else 9)
	draw_style_box(plate, Rect2(Vector2.ZERO, size))
	match layout:
		Layout.CARD:
			_draw_card(ink, art, light)
		Layout.PAD:
			_draw_pad(ink, art, light)
		Layout.WIDE:
			_draw_wide(ink, art, light)
		Layout.TEXT:
			_draw_words(ink, light)
		Layout.TALL:
			_draw_tall(ink, art, light)
	if progress >= 0.0:
		draw_rect(Rect2(6, size.y - 4, size.x - 12, 3), Color(ink, 0.25))
		draw_rect(Rect2(6, size.y - 4, (size.x - 12) * clampf(progress, 0, 1), 3), ink if light else MINT)
	if star:
		# The plus of a missing building stands on the left. It has no queue yet,
		# so the corner of the number is free.
		# Among words only it sits on the corner, so that the name keeps its line.
		_draw_star(Vector2(1.0, 0.0) if layout == Layout.TEXT else Vector2(size.x - 8.0 if plus and layout == Layout.CARD else 8.0, 9.0), KingdomTheme.INK if light else MINT)
	if kept:
		# Over the corner where there are only words; with words at the foot beside the picture.
		_draw_clock(Vector2(size.x - 8, 9) if layout == Layout.TEXT else (Vector2(9, size.y - 10) if layout != Layout.TALL and need.is_empty() else Vector2(10, 24)), ink, light)
	if draw_extra.is_valid() and not closes:
		draw_extra.call(self)
	var number: String = shown_badge() if layout != Layout.PAD else (str(coming) if coming > 0 else "")
	if not number.is_empty():
		var width: float = maxf(16.0, _text_width(number, TEXT_MIN) + 8.0)
		var pill := StyleBoxFlat.new()
		# "+3": so many wait for you, in the gold of "do this now".
		var calls: bool = number.begins_with("+") and not hushed
		pill.bg_color = KingdomTheme.INK if light else (KingdomTheme.GOLD if calls else KingdomTheme.PARCHMENT)
		pill.border_color = KingdomTheme.INK
		pill.set_border_width_all(1)
		pill.set_corner_radius_all(8)
		var place := Rect2(size.x - width + 4, -5, width, 16)
		draw_style_box(pill, place)
		_draw_text(number, place, KingdomTheme.PARCHMENT if light else KingdomTheme.PAPER_INK, TEXT_MIN)
	if plus and layout != Layout.CARD and not kept:
		_draw_plus(Vector2(size.x - 8, 8), KingdomTheme.INK if light else MINT)
	var news: bool = fresh and layout == Layout.PAD
	if (dot or news) and not hushed and not closes:
		draw_circle(Vector2(size.x - 9, 9), 5.0, KingdomTheme.INK, true, -1.0, true)
		draw_circle(Vector2(size.x - 9, 9), 4.0, MINT if news else KingdomTheme.GOLD, true, -1.0, true)


func _draw_card(ink: Color, art: Color, light: bool) -> void:
	const TOP := 17.0
	var name_left: float = 12.0 if plus else (STAR_ROOM if star else 3.0)
	if plus:
		_draw_plus(Vector2(7, 9), ink)
	_draw_text(caption, Rect2(name_left, 1, size.x - name_left - (STAR_ROOM if star and plus else (12.0 if not badge.is_empty() else 3.0)), 16), ink)
	var room := Rect2(3, TOP, size.x - 6, size.y - TOP - (5.0 if progress >= 0.0 else 3.0))
	if not note.is_empty():
		_draw_picture(icon, room.grow_individual(0, 0, 0, -15), art)
		_draw_text(note, Rect2(room.position.x, room.end.y - 15, room.size.x, 15), ink)
		return
	if not need.is_empty():
		_draw_text(need, Rect2(room.position.x, room.end.y - 14, room.size.x, 14), ink, TEXT_MIN)
		room = room.grow_individual(0, 0, 0, -14)
	var prices: Array[Array] = []
	var column: float = 0.0
	for kind: String in ["food", "wood", "gold"]:
		if int(cost.get(kind, 0)) > 0:
			prices.append([kind, str(int(cost[kind]))])
			column = maxf(column, 11.0 + _text_width(prices.back()[1], TEXT_MIN))
	if prices.is_empty() and leads_to == null:
		if hold == Hold.CONFIRM:
			var radius: float = minf(room.size.x, room.size.y) * 0.5 - 2.0
			_draw_ring(room.get_center(), radius, _fill if is_held() else 0.0, ink, light)
			room = Rect2(room.get_center() - Vector2.ONE * radius * 0.7, Vector2.ONE * radius * 1.4)
		_draw_picture(icon, room, art)
		return
	column = minf(column, room.size.x * PRICE_SHARE)
	var picture: Rect2 = room.grow_individual(0, 0, -column - PRICE_GAP if column > 0.0 else 0.0, 0)
	_draw_picture(icon, picture, art)
	var line: float = minf(PRICE_LINE, room.size.y / maxf(1.0, prices.size()))
	var y: float = room.position.y + (room.size.y - line * prices.size()) * 0.5
	for price: Array in prices:
		_draw_price(price[0], price[1], Rect2(room.end.x - column, y, column, line), ink, light)
		y += line
	if leads_to != null:
		# On the lower corner of the building, so the prices keep the full height.
		const SMALL := 17.0
		var foot := Rect2(picture.position.x + 6.0, picture.end.y - SMALL, SMALL, SMALL)
		draw_circle(foot.get_center(), SMALL * 0.5 + 1.0, KingdomTheme.PARCHMENT if light else KingdomTheme.INK_PANEL, true, -1.0, true)
		_draw_picture(leads_to, foot, art)
		var tip := Vector2(foot.position.x - 0.5, foot.get_center().y)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-5, -4), tip + Vector2(-5, 4)]), ink)


func _draw_pad(ink: Color, art: Color, light: bool) -> void:
	_draw_text(shown_caption(), Rect2(4, size.y - 20, size.x - 8, 16), ink)
	# Line icons are drawn light; on a light plate they take the ink.
	var tint: Color = Color(ink, art.a) if light else art
	var field := Rect2(4, 4, size.x - 8, size.y - 23)
	if closes:
		_draw_picture(CommandIcons.get_icon("close"), field, tint)
		return
	var beside: String = badge if not badge.is_empty() else note
	var picture: Rect2 = field
	if not beside.is_empty():
		var number: bool = not badge.is_empty()
		picture.size.x = field.size.x * 0.56
		var room := Rect2(picture.end.x, field.position.y, field.end.x - picture.end.x, field.size.y)
		var parts: PackedStringArray = beside.split("/") if number else PackedStringArray()
		if parts.size() == 2:
			# "6/20": the 6 large, what it is out of below it.
			room = room.grow_individual(0, 0, 0, -11)
			_draw_text("/" + parts[1], Rect2(room.position.x, room.end.y - 3, room.size.x, 14), ink, TEXT_MIN)
			beside = parts[0]
		_draw_text(beside, room, LACK if badge_warn and not light else ink, 19 if number else TEXT_MIN)
	var filled: float = _fill if is_held() else 0.0
	var circled: bool = ring >= 0.0 or hold == Hold.CONFIRM or filled > 0.0
	if circled:
		var radius: float = minf(picture.size.x, picture.size.y) * 0.5
		_draw_ring(picture.get_center(), radius, filled if ring < 0.0 else ring, ink, light)
		picture = Rect2(picture.get_center() - Vector2.ONE * radius * 0.7, Vector2.ONE * radius * 1.4)
	_draw_picture(icon, picture, tint)


func _draw_wide(ink: Color, art: Color, light: bool) -> void:
	var side: float = minf(24.0, size.y - 12.0)
	var picture := Rect2((size.x - side) * 0.5 if is_small else 5.0, (size.y - side) * 0.5, side, side)
	if icon != null:
		_draw_picture(icon, picture, Color(ink, art.a) if light and plain_icon else art)
		if ring >= 0.0:
			_draw_ring(picture.get_center(), side * 0.5 + 2.0, ring, ink, light)
	if is_small:
		return
	var left: float = picture.end.x + 4.0 if icon != null else 5.0
	var column := Rect2(left, 0, size.x - left - 4, size.y)
	if note.is_empty() and crew < 0:
		_draw_text(caption, column, ink, 19)
		return
	var soft: Color = ink if light or look == Look.GREY else KingdomTheme.MUTED
	# On a narrow phone long words take two lines, under a smaller caption.
	var lines: Array[String] = break_text(note, column.size.x, TEXT_MIN) if crew < 0 else ([] as Array[String])
	if lines.size() > 1:
		_draw_text(caption, Rect2(left, 2, column.size.x, 15), ink)
		_draw_lines(lines, Rect2(left, 17, column.size.x, 28), soft, TEXT_MIN)
		return
	# A wide number makes room for the plus in the corner.
	var amount := Rect2(left, 5, column.size.x - (8.0 if plus else 0.0), 21)
	_draw_text(caption, amount, LACK if short and not light else ink, 19)
	var second := Rect2(left, 27, column.size.x, 16)
	if crew < 0:
		_draw_text(note, second, soft)
		return
	# On a narrow phone the word goes first: the number of villagers matters more.
	const HEAD := 9.0
	var number: float = _text_width(str(crew), TEXT_SIZE)
	var word: float = _text_width(note, TEXT_MIN)
	var spare: float = second.size.x - HEAD - 3.0 - number
	word = 0.0 if spare < word * 0.8 else minf(word, spare)
	var x: float = left + maxf(0.0, (second.size.x - word - HEAD - 3.0 - number) * 0.5)
	if word > 0.0:
		_draw_text(note, Rect2(x, 27, word, 16), soft, TEXT_MIN)
	x += word + 2.0
	draw_circle(Vector2(x + HEAD * 0.5, 31.5), 2.6, soft, true, -1.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(x, 41), Vector2(x + 1.5, 36), Vector2(x + HEAD - 1.5, 36), Vector2(x + HEAD, 41)]), soft)
	_draw_text(str(crew), Rect2(x + HEAD + 1.0, 27, number + 1.0, 16), ink)


func _draw_tall(ink: Color, art: Color, light: bool) -> void:
	const LINE := 15.0
	_draw_text(caption, Rect2(3, 2, size.x - 6.0, 16), ink)
	var room := Rect2(3, 19, size.x - 6.0, size.y - 22.0)
	var words: Array[String] = break_text(need, room.size.x, TEXT_MIN) if not need.is_empty() else ([] as Array[String])
	for lines: Array[String] in [words, break_text(note, room.size.x, TEXT_MIN) if not note.is_empty() else ([] as Array[String])]:
		if not lines.is_empty():
			var height: float = LINE * lines.size()
			_draw_lines(lines, Rect2(room.position.x, room.end.y - height, room.size.x, height), ink if light or look == Look.GREY or lines == words else MINT, TEXT_MIN)
			room.size.y -= height
	if ring >= 0.0:
		var radius: float = minf(room.size.x, room.size.y) * 0.5 - 2.0
		_draw_ring(room.get_center(), radius, ring, ink, light)
		room = Rect2(room.get_center() - Vector2.ONE * radius * 0.75, Vector2.ONE * radius * 1.5)
	_draw_picture(icon, room, art)


## Name, what it does, and the prices or what is needed. Two prices stand below
## each other where the card is high enough: side by side they are too small to read.
func _draw_words(ink: Color, light: bool) -> void:
	const LINE := 14.0
	_draw_text(caption, Rect2(3, 1, size.x - (14.0 if plus or kept else 3.0) - 3.0, LINE), ink)
	_draw_text(note, Rect2(3, 1.0 + LINE, size.x - 6.0, LINE), ink if light or look == Look.GREY else MINT)
	var foot := Rect2(3, 1.0 + LINE * 2.0, size.x - 6.0, size.y - 2.0 - LINE * 2.0)
	if not need.is_empty():
		_draw_text(need, foot.grow_individual(0, 0, 0, -3.0 if progress >= 0.0 else 0.0), ink, TEXT_MIN)
		return
	var prices: Array = _prices()
	var widths: Array = prices.map(_price_width)
	var time: float = _text_width(_time(), TEXT_MIN) + TIME_GAP if shows_seconds() else 0.0
	if _is_stacked():
		var column: float = widths.max()
		if time > 0.0:
			_draw_text(_time(), Rect2((size.x + column + time) * 0.5 - time + TIME_GAP, foot.position.y, time - TIME_GAP, foot.size.y), Color(ink, 0.75), TEXT_MIN)
		for index: int in prices.size():
			_draw_price(prices[index], str(int(cost[prices[index]])), Rect2((size.x - column - time) * 0.5, foot.position.y + index * foot.size.y / prices.size(), column, foot.size.y / prices.size()), ink, light)
		return
	var width: float = widths.reduce(func(sum: float, each: float) -> float: return sum + each, 4.0 * (prices.size() - 1))
	var squeeze: float = minf(1.0, (size.x - 3.0) / maxf(1.0, width))
	if squeeze < 1.0:
		cut.append("prices")
	if time > 0.0:
		_draw_text(_time(), Rect2((size.x + width + time) * 0.5 - time + TIME_GAP, foot.position.y, time - TIME_GAP, foot.size.y), Color(ink, 0.75), TEXT_MIN)
	draw_set_transform(Vector2((size.x - width * squeeze - time) * 0.5, 0), 0.0, Vector2(squeeze, 1.0))
	var x: float = 0.0
	for index: int in prices.size():
		_draw_price(prices[index], str(int(cost[prices[index]])), Rect2(x, foot.position.y, widths[index], foot.size.y), ink, light)
		x += widths[index] + 4.0
	draw_set_transform(Vector2.ZERO)


func _prices() -> Array:
	return ["food", "wood", "gold"].filter(func(kind: String) -> bool: return int(cost.get(kind, 0)) > 0)


func _price_width(kind: String) -> float:
	return 11.0 + _text_width(str(int(cost[kind])), TEXT_MIN)


## Two prices below each other, on a TEXT card that is high enough.
func _is_stacked() -> bool:
	var count: int = _prices().size()
	return count > 1 and size.y - 30.0 >= PRICE_LINE * count - 1.0


func _time() -> String:
	return "%d s" % seconds


## Its time has room beside the prices.
func shows_seconds() -> bool:
	if seconds <= 0 or not need.is_empty() or _prices().is_empty():
		return false
	var widths: Array = _prices().map(_price_width)
	var wide: float = widths.max() if _is_stacked() else widths.reduce(func(sum: float, each: float) -> float: return sum + each, 4.0 * (widths.size() - 1))
	return wide + TIME_GAP + _text_width(_time(), TEXT_MIN) <= size.x - 4.0


## One line, or two when it is wider than `room`, as even as they come out.
static func break_text(text: String, room: float, text_size: int) -> Array[String]:
	var words: PackedStringArray = text.split(" ")
	var best: Array[String] = [text]
	var widest: float = _text_width(text, text_size)
	if widest > room:
		for cut: int in range(1, words.size()):
			var lines: Array[String] = [" ".join(words.slice(0, cut)), " ".join(words.slice(cut))]
			var width: float = maxf(_text_width(lines[0], text_size), _text_width(lines[1], text_size))
			if width < widest:
				widest = width
				best = lines
	return best


func _draw_lines(lines: Array[String], area: Rect2, color: Color, text_size: int) -> void:
	var step: float = minf(text_size + 2.0, area.size.y / lines.size())
	for index: int in lines.size():
		_draw_text(lines[index], Rect2(area.position.x, area.get_center().y + step * (index - lines.size() * 0.5), area.size.x, step), color, text_size)


func _draw_ring(center: Vector2, radius: float, share: float, ink: Color, light: bool) -> void:
	draw_arc(center, radius, 0, TAU, 32, Color(ink, 0.35), 2.0, true)
	if share > 0.0:
		draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * clampf(share, 0, 1), 32, ink if light else ring_color, 3.0, true)


func _draw_picture(picture: Texture2D, area: Rect2, tint: Color) -> void:
	if picture == null:
		return
	var source: Vector2 = picture.get_size()
	var drawn: Vector2 = source * minf(area.size.x / source.x, area.size.y / source.y)
	draw_texture_rect(picture, Rect2(area.get_center() - drawn * 0.5, drawn), false, tint)


static func _text_width(text: String, text_size: int) -> float:
	return FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x


## Centred; a long name is squeezed a little before it is cut.
func _draw_text(text: String, area: Rect2, color: Color, text_size: int = TEXT_SIZE) -> void:
	if text.is_empty():
		return
	var width: float = _text_width(text, text_size)
	while width > area.size.x and text_size > TEXT_MIN:
		text_size -= 1
		width = _text_width(text, text_size)
	var squeeze: float = clampf(area.size.x / maxf(1.0, width), 0.8, 1.0)
	if width * squeeze > area.size.x + 0.5:
		cut.append(text)
	draw_set_transform(Vector2(area.position.x, _baseline(area, text_size)), 0.0, Vector2(squeeze, 1.0))
	draw_string(FACE, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_CENTER, area.size.x / squeeze, text_size, color)
	draw_set_transform(Vector2.ZERO)


func _baseline(area: Rect2, text_size: int) -> float:
	return area.get_center().y + (FACE.get_ascent(text_size) - FACE.get_descent(text_size)) * 0.5


func _draw_price(kind: String, amount: String, area: Rect2, ink: Color, light: bool) -> void:
	const SIDE := 10.0
	if SIDE + 1.0 + _text_width(amount, TEXT_MIN) > area.size.x + 0.5:
		cut.append(amount)
	var lacking: bool = missing.has(kind)
	var color: Color = ink if not lacking else (KingdomTheme.RUST.darkened(0.35) if light else LACK)
	draw_texture_rect(CommandIcons.get_icon(kind), Rect2(area.position.x, area.get_center().y - SIDE * 0.5, SIDE, SIDE), false,
		Color(0.55, 0.5, 0.5) if light else Color(1, 1, 1, 0.5 if look == Look.GREY else 1.0))  # Darker, to stand out on gold.
	var at := Vector2(area.position.x + SIDE + 1.0, _baseline(area, TEXT_MIN))
	draw_string(FACE, at, amount, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_MIN, color)
	if lacking:
		draw_line(at + Vector2(0, 2), at + Vector2(_text_width(amount, TEXT_MIN), 2), color, 1.5)


func _draw_plus(center: Vector2, color: Color) -> void:
	draw_line(center - Vector2(4, 0), center + Vector2(4, 0), color, 2.0)
	draw_line(center - Vector2(0, 4), center + Vector2(0, 4), color, 2.0)


## It waits for its price.
func _draw_clock(center: Vector2, ink: Color, light: bool) -> void:
	draw_circle(center, 6.5, KingdomTheme.PARCHMENT if light else KingdomTheme.INK_PANEL, true, -1.0, true)
	draw_arc(center, 5.5, 0, TAU, 20, ink, 1.5, true)
	draw_polyline(PackedVector2Array([center - Vector2(0, 3.5), center, center + Vector2(2.5, 0)]), ink, 1.5, true)


func _draw_star(center: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for index: int in 10:
		points.append(center + Vector2.from_angle(-PI * 0.5 + TAU * float(index) / 10.0) * (7.5 if index % 2 == 0 else 3.4))
	draw_colored_polygon(points, color)
