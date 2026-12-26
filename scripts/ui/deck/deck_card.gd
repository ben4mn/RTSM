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
## A card shows pictures and numbers. Its `caption` is what a screen reader and the
## lessons call it; only news and what has no picture is written out.
## CARD: picture left, prices stacked right. PAD: an icon, a number beside it.
## WIDE: icon beside two lines, or beside `brief` and `sign`. UPGRADE: picture,
## prices, and `gain` below them. TALL: picture (in a ring while it runs) with
## `brief` beside and `gain` below it. Its price stands outside of it.
enum Layout { CARD, PAD, WIDE, UPGRADE, TALL }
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
const PRICE_GAP := 1.0
## Between two prices in one row.
const PRICE_SPACE := 4.0
const SETTLE_MSEC := 250
## One that comes by itself leaves its place to the map this long: the finger on
## its way meant what was there before. From then on it works at once.
const ARRIVE_MSEC := 300
## In the place of another card, or with another meaning: so long it is deaf.
const TURN_MSEC := 300
const PRICE_LINE := 13.5
## The prices take this much of the width at most.
const PRICE_SHARE := 0.66
const LACK := Color("ff9d8a")
const ALARM_FILL := Color("5b302a")
const MINT := Color("8fe3b4")
const GIFT_ICON: Texture2D = preload("res://assets/ui/icons/gift.svg")
const GIFT_SIDE := 19.0
const LINE_ICONS := "res://assets/ui/icons/"
const NO_FINGER := -1
## The finger that holds the bar's button lies on this card.
const LENT := -2
## A sideways slide this long starts the drag of a card that `slides`. A finger
## that has moved this far is dragging, so it no longer starts a repeat.
const SLIDE := 12.0
const POP_FROM := 0.5
const DEAF_ALPHA := 0.5
## The field shows through a button at rest.
const PLATE_ALPHA := 0.88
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
## A second line. On a CARD it stands in the place of the prices, unless a `sign` does.
var note: String = "": set = _set_note
var icon: Texture2D: set = _set_icon
## A picture instead of words: on a CARD in the place of `note`, on a WIDE card in
## that of `caption` and `note`, with `brief`, a number, between the two pictures.
var sign: Texture2D: set = _set_sign
var brief: String = "": set = _set_brief
## What an UPGRADE or a TALL card gives, "+3", and the small picture beside it.
var gain: String = "": set = _set_gain
var gain_icon: Texture2D: set = _set_gain_icon
## A PAD that shows its caption all the same: the button of a lesson.
var named: bool = false
## On a WIDE card: the colour of a line icon, for whose it is.
var icon_tint: Color = Color.WHITE: set = _set_icon_tint
## {"food": 50, "gold": 20}; amounts named in `missing` turn light red.
var cost: Dictionary = {}: set = _set_cost
var missing: Dictionary = {}: set = _set_missing
## A number: beside the icon on a PAD, in the top right corner elsewhere.
var badge: String = "": set = _set_badge
var badge_warn: bool = false: set = _set_badge_warn
## On a PAD: so many more are on their way, a small number in the corner.
var coming: int = 0: set = _set_coming
## On an UPGRADE, in the place of the prices: "12 s", or a word, drawn as a clock.
## On a TALL card: seconds, below the ring.
var need: String = "": set = _set_need
## On a WIDE card: a purchase failed because of this stock.
var short: bool = false: set = _set_short
## A small gold dot: something here stands idle.
var dot: bool = false: set = _set_dot
## It came with the last age: a soft mint glow, on a PAD a small mint dot.
var fresh: bool = false: set = _set_fresh
## A small plus: this adds a building.
var plus: bool = false: set = _set_plus
## Beside a building: whom it trains, or the upgrade it is needed for.
var leads_to: Texture2D: set = _set_leads_to
## On a WIDE card: a person and this number after the note; below 0 nothing.
var crew: int = -1: set = _set_crew
var star: bool = false: set = _set_star
## A small gift in the corner: only the first of these buildings brings one.
var gift: bool = false: set = _set_gift
## 0 to 1 along the lower edge; below 0 draws nothing.
var progress: float = -1.0: set = _set_progress
## 0 to 1 around the icon; below 0 draws nothing.
var ring: float = -1.0: set = _set_ring
var ring_color: Color = MINT: set = _set_ring_color
## A one-colour picture on a WIDE card: it takes the ink on a light plate.
var plain_icon: bool = false
## On a WIDE card: its note is only spoken.
var is_wordless: bool = false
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


func _set_sign(value: Texture2D) -> void:
	if value != sign:
		sign = value
		queue_redraw()


func _set_brief(value: String) -> void:
	if value != brief:
		brief = value
		queue_redraw()


func _set_gain(value: String) -> void:
	if value != gain:
		gain = value
		queue_redraw()


func _set_gain_icon(value: Texture2D) -> void:
	if value != gain_icon:
		gain_icon = value
		queue_redraw()


func _set_icon_tint(value: Color) -> void:
	if value != icon_tint:
		icon_tint = value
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


func _set_gift(value: bool) -> void:
	if value != gift:
		gift = value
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
	var fill := Color(KingdomTheme.INK_PANEL, PLATE_ALPHA)
	var ink: Color = KingdomTheme.PARCHMENT
	var edge: Color = KingdomTheme.BORDER
	var edge_width: int = 0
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
		edge_width = 1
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
		Layout.UPGRADE:
			_draw_upgrade(ink, art, light)
		Layout.TALL:
			_draw_tall(ink, art, light)
	if progress >= 0.0:
		draw_rect(Rect2(6, size.y - 4, size.x - 12, 3), Color(ink, 0.25))
		draw_rect(Rect2(6, size.y - 4, (size.x - 12) * clampf(progress, 0, 1), 3), ink if light else MINT)
	if star:
		_draw_star(Vector2(4.0, 4.0), KingdomTheme.INK if light else MINT)
	if gift:
		draw_texture_rect(GIFT_ICON, Rect2(-4.0, -6.0, GIFT_SIDE, GIFT_SIDE), false)
	if kept:
		_draw_clock(Vector2(9, size.y - 10) if layout != Layout.UPGRADE else Vector2(9, 9), ink, light)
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
	if plus and (number.is_empty() or layout == Layout.WIDE) and not kept:
		_draw_plus(Vector2(size.x - 8, 8), KingdomTheme.INK if light else MINT)
	var news: bool = fresh and layout == Layout.PAD
	if (dot or news) and not hushed and not closes:
		draw_circle(Vector2(size.x - 9, 9), 5.0, KingdomTheme.INK, true, -1.0, true)
		draw_circle(Vector2(size.x - 9, 9), 4.0, MINT if news else KingdomTheme.GOLD, true, -1.0, true)


## No name: the picture says what it is, the prices below it what it costs. Two long
## ones stand beside it.
func _draw_card(ink: Color, art: Color, light: bool) -> void:
	var room := Rect2(4, 4, size.x - 8, size.y - (12.0 if progress >= 0.0 else 8.0))
	if layout == Layout.CARD and sign == null and not note.is_empty():
		_draw_picture(icon, room.grow_individual(0, 0, 0, -15), art)
		_draw_text(note, Rect2(room.position.x, room.end.y - 15, room.size.x, 15), ink)
		return
	if sign != null:
		const SIGN_ROOM := 20.0
		_draw_picture(icon, room.grow_individual(0, 0, -SIGN_ROOM - PRICE_GAP, 0), art)
		_draw_picture(sign, Rect2(room.end.x - SIGN_ROOM, room.position.y, SIGN_ROOM, room.size.y), _tint(sign, ink, light))
		return
	var prices: Array = _prices()
	if prices.is_empty() and leads_to == null:
		if hold == Hold.CONFIRM:
			var radius: float = minf(room.size.x, room.size.y) * 0.5 - 1.0
			_draw_ring(room.get_center(), radius, _fill if is_held() else 0.0, ink, light)
			room = Rect2(room.get_center() - Vector2.ONE * radius * 0.7, Vector2.ONE * radius * 1.4)
		_draw_picture(icon, room, art)
		return
	var widths: Array = prices.map(_price_width)
	var row: float = widths.reduce(func(sum: float, each: float) -> float: return sum + each, PRICE_SPACE * maxf(0.0, prices.size() - 1))
	var picture: Rect2 = room
	if prices.is_empty():
		pass
	elif row <= size.x - 4.0:
		picture = room.grow_individual(0, 1, 0, -PRICE_LINE)
		var x: float = (size.x - row) * 0.5
		for index: int in prices.size():
			_draw_price(prices[index], str(int(cost[prices[index]])), Rect2(x, picture.end.y, widths[index], PRICE_LINE), ink, light)
			x += widths[index] + PRICE_SPACE
	else:
		var column: float = minf(widths.max(), room.size.x * PRICE_SHARE)
		picture = room.grow_individual(0, 0, -column - PRICE_GAP, 0)
		_draw_prices(Rect2(room.end.x - column, room.position.y, column, room.size.y), ink, light)
	if leads_to == null:
		_draw_picture(icon, picture, art)
		return
	# Side by side: the roofs alone look alike.
	var half: float = picture.size.x * 0.56
	_draw_picture(icon, Rect2(picture.position, Vector2(half, picture.size.y)), art)
	_draw_picture(leads_to, Rect2(picture.position.x + half, picture.position.y + 3.0, picture.size.x - half, picture.size.y - 3.0), Color(_tint(leads_to, ink, light), art.a))


func _draw_pad(ink: Color, art: Color, light: bool) -> void:
	# Line icons are drawn light; on a light plate they take the ink.
	var tint: Color = Color(ink, art.a) if light else art
	var field := Rect2(6, 6, size.x - 12, size.y - 12)
	if named:
		_draw_text(shown_caption(), Rect2(4, size.y - 20, size.x - 8, 16), ink)
		field = Rect2(4, 4, size.x - 8, size.y - 23)
	if closes:
		_draw_picture(CommandIcons.get_icon("close"), field.grow(-3.0), tint)
		return
	var picture: Rect2 = field
	if not badge.is_empty():
		picture = Rect2(3, field.position.y, size.x * 0.58, field.size.y)
		_draw_text(badge, Rect2(picture.end.x - 1.0, 0, size.x - picture.end.x - 2.0, size.y), LACK if badge_warn and not light else ink, 20)
	var filled: float = _fill if is_held() else 0.0
	if ring >= 0.0 or hold == Hold.CONFIRM or filled > 0.0:
		var radius: float = minf(picture.size.x, picture.size.y) * 0.5 - 3.0
		_draw_ring(picture.get_center(), radius, filled if ring < 0.0 else ring, ink, light)
		picture = Rect2(picture.get_center() - Vector2.ONE * radius * 0.7, Vector2.ONE * radius * 1.4)
	_draw_picture(icon, picture, tint)


func _draw_wide(ink: Color, art: Color, light: bool) -> void:
	var side: float = minf(26.0, size.y - 12.0)
	var picture := Rect2((size.x - side) * 0.5 if is_small else 6.0, (size.y - side) * 0.5, side, side)
	if icon != null:
		var tint: Color = Color(ink, art.a) if light and plain_icon else (icon_tint if not light and icon_tint != Color.WHITE else art)
		_draw_picture(icon, picture, tint)
		if ring >= 0.0:
			_draw_ring(picture.get_center(), side * 0.5 + 2.0, ring, ink, light)
	if is_small:
		return
	var left: float = picture.end.x + 5.0 if icon != null else 5.0
	if sign != null:
		# Pictures say it all; the words are for a screen reader.
		const SIGN := 30.0
		var place := Rect2(size.x - SIGN - 6.0, (size.y - SIGN) * 0.5, SIGN, SIGN)
		_draw_picture(sign, place, _tint(sign, ink, light))
		_draw_text(brief, Rect2(left, 0, place.position.x - left - 2.0, size.y), ink, 20)
		return
	var column := Rect2(left, 0, size.x - left - 4, size.y)
	if (note.is_empty() or is_wordless) and crew < 0:
		_draw_text(caption, column, LACK if short and not light else ink, 19)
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
	const HEAD := 9.0
	var number: float = _text_width(str(crew), TEXT_SIZE)
	var x: float = left + maxf(0.0, (second.size.x - HEAD - 3.0 - number) * 0.5)
	draw_circle(Vector2(x + HEAD * 0.5, 31.5), 2.6, soft, true, -1.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(x, 41), Vector2(x + 1.5, 36), Vector2(x + HEAD - 1.5, 36), Vector2(x + HEAD, 41)]), soft)
	_draw_text(str(crew), Rect2(x + HEAD + 2.0, 27, number + 1.0, 16), ink)


## A plan of the next age: who or what comes with it and how many, below it what
## else it brings. One without such a picture says it in words.
func _draw_tall(ink: Color, art: Color, light: bool) -> void:
	const LINE := 15.0
	var room := Rect2(4, 4, size.x - 8.0, size.y - 8.0)
	if ring >= 0.0:
		var radius: float = minf(room.size.x, room.size.y - LINE) * 0.5 - 1.0
		var middle := Vector2(room.get_center().x, room.position.y + radius + 1.0)
		_draw_ring(middle, radius, ring, ink, light)
		_draw_picture(icon, Rect2(middle - Vector2.ONE * radius * 0.75, Vector2.ONE * radius * 1.5), art)
		_draw_text(need, Rect2(room.position.x, room.end.y - LINE, room.size.x, LINE), ink)
		return
	if gain.is_empty():
		var lines: Array[String] = break_text(note, room.size.x, TEXT_MIN)
		_draw_lines(lines, Rect2(room.position.x, room.end.y - LINE * lines.size(), room.size.x, LINE * lines.size()), ink if light or look == Look.GREY else MINT, TEXT_MIN)
		_draw_picture(icon, room.grow_individual(0, 0, 0, -LINE * lines.size()), art)
		return
	var top := room.grow_individual(0, 0, 0, -LINE - 3.0)
	if not brief.is_empty():
		_draw_text(brief, Rect2(top.end.x - 14.0, top.position.y, 14.0, top.size.y), ink, 20)
		top.size.x -= 14.0
	_draw_picture(icon, top, art)
	_draw_gain(Rect2(room.position.x, room.end.y - LINE, room.size.x, LINE), ink, light)


## An upgrade: whose it is, its prices, and below them what it gives.
func _draw_upgrade(ink: Color, art: Color, light: bool) -> void:
	if leads_to != null and need.is_empty():
		_draw_card(ink, art, light)
		return
	const FOOT := 18.0
	var top := Rect2(3, 4, size.x - 6.0, size.y - FOOT - 6.0)
	var side := Rect2(top.position.x + 27.0, top.position.y, top.size.x - 27.0, top.size.y)
	_draw_picture(icon, Rect2(top.position, Vector2(26.0, top.size.y)), art)
	if leads_to != null:
		_draw_picture(leads_to, Rect2(size.x * 0.5 - 9.0, size.y - FOOT - 2.0, 18.0, 18.0), art)
	else:
		_draw_gain(Rect2(3, size.y - FOOT - (3.0 if progress >= 0.0 else 1.0), size.x - 6.0, FOOT - 2.0), ink, light)
	if need.is_valid_int() or need.ends_with(" s"):
		_draw_text(need.trim_suffix(" s"), side, ink, 16)
	elif not need.is_empty():
		_draw_clock(side.get_center(), ink, light)
	else:
		_draw_prices(side, ink, light)


## "+3" beside a sword.
func _draw_gain(area: Rect2, ink: Color, light: bool) -> void:
	const SIDE := 13.0
	var glyph: float = SIDE + 3.0 if gain_icon != null else 0.0
	var width: float = minf(_text_width(gain, 15), area.size.x - glyph)
	var x: float = area.position.x + (area.size.x - width - glyph) * 0.5
	if gain_icon != null:
		_draw_picture(gain_icon, Rect2(x, area.get_center().y - SIDE * 0.5, SIDE, SIDE), _tint(gain_icon, ink, light))
	_draw_text(gain, Rect2(x + glyph, area.position.y, width + 1.0, area.size.y), ink if light or look == Look.GREY else MINT, 15)


## Below each other, in the middle of `area`.
func _draw_prices(area: Rect2, ink: Color, light: bool) -> void:
	var prices: Array = _prices()
	var line: float = minf(PRICE_LINE, area.size.y / maxf(1.0, prices.size()))
	var y: float = area.position.y + (area.size.y - line * prices.size()) * 0.5
	for kind: String in prices:
		_draw_price(kind, str(int(cost[kind])), Rect2(area.position.x, y, area.size.x, line), ink, light)
		y += line


## A line icon is light: on a light plate it takes the ink. Paintings stay as they are.
func _tint(picture: Texture2D, ink: Color, light: bool) -> Color:
	var alpha: float = 0.42 if look == Look.GREY or inert else 1.0
	return Color(ink, alpha) if light and picture.resource_path.begins_with(LINE_ICONS) and picture not in [CommandIcons.get_icon("food"), CommandIcons.get_icon("wood"), CommandIcons.get_icon("gold")] else Color(1, 1, 1, alpha)


func _prices() -> Array:
	return ["food", "wood", "gold"].filter(func(kind: String) -> bool: return int(cost.get(kind, 0)) > 0)


func _price_width(kind: String) -> float:
	return 11.0 + _text_width(str(int(cost[kind])), TEXT_MIN)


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
