class_name ControlDeck
extends Control
## The touch controls of a match. It places every panel, keeps one bar open at
## a time, shows the sentence and Undo, and passes each order to the handler
## registered for its area (the part of the id before the colon).
## It never covers the map: only its panels take touches.

signal bar_changed(name: StringName)
## A card or the small map was touched, whatever becomes of it.
signal routed(id: StringName, args: Dictionary)

const OPEN_GUARD_MSEC := 200
## In a fight Undo shows its words this long, then only its arrow.
const UNDO_WORDS_SECONDS := 3.0
const SAY_SECONDS := 3.0
const LINE_TEXT := 16
const LINE_TEXT_MIN := 11
const MINIMAP_AREA := &"minimap"
## An answer gives way sooner to the next step of a lesson.
const SAY_IN_LESSON := 1.6
const LESSON_AREA := &"start"
const LET_GO_AREA := &"back"

## A bar that something else opened stays through a tap on its own button this
## long: he wanted it open too.
const OPENED_MSEC := 1500
## A place that has just vanished still takes the touch that was meant for it.
const LEAVE_MSEC := 700
const LINE_PADDING := 8.0
## A tap where a card has just gone, by somebody who may have given an order with it.
const LEFT_WORDS := "A button was there just now. Tap again."
## What was said a moment ago is not read yet.
const FRESH_MSEC := 400
## So long, and so near, the second tap counts that the line has asked for.
const AGAIN_MSEC := 4000
const AGAIN_REACH := 48.0

var undo := UndoStack.new()
## The open bar, or &"".
var bar_name: StringName = &""
## DeckGeometry.solve() for the current screen.
var geometry: Dictionary = {}
var snapshot: Dictionary = {}

var _panels: Dictionary[StringName, DeckPanel] = {}
var _bars: Dictionary[StringName, DeckBar] = {}
var _openers: Dictionary[StringName, StringName] = {}
var _handlers: Dictionary[StringName, Callable] = {}
var _line: Label
var _said: String = ""
var _said_left: float = 0.0
## It only confirms what one sees: see `note`.
var _is_note: bool = false
var _said_at: int = -FRESH_MSEC
## Where the line asked for a second tap last, and when.
var _again_at: Vector2 = Vector2.INF
var _again_msec: int = -AGAIN_MSEC
var _highlighted: StringName = &""
var _quiet: bool = false
var _undo_card: DeckCard
var _undo_shown: Dictionary = {}
var _undo_words_left: float = 0.0
var _hold: BarHold
## When something other than its button opened the bar.
var _opened_at: int = -OPENED_MSEC
var _left := LeftPlaces.new()
## When the whole deck was shown: what comes with it is there at once.
var _shown_at: int = 0


func _init() -> void:
	name = "ControlDeck"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_hold = BarHold.new(self)
	# Below every panel: a card that is there comes first.
	add_child(_left)
	_left.caught.connect(_on_caught)
	# Every panel is created here, once. The bars open from the card named last.
	add_panel(&"strip", TownStrip.new())
	add_panel(MINIMAP_AREA, FieldMinimap.new())
	add_panel(&"squad", SquadPad.new())
	add_panel(&"pad", MainPad.new())
	add_panel(LET_GO_AREA, LetGoCard.new())
	add_panel(&"clock", ClockButton.new())
	add_panel(&"sacred", SacredChip.new())
	add_panel(&"notices", NoticeLane.new())
	add_panel(&"offer", OfferCard.new())
	add_panel(LESSON_AREA, LessonPlate.new())
	add_bar(&"train", TrainBar.new(), &"pad:train")
	add_bar(&"build", BuildBar.new(), &"pad:build")
	add_bar(&"upgrades", UpgradesBar.new(), &"town:age")
	add_bar(&"building", BuildingBar.new())
	var undo_panel := DeckPanel.new()
	add_panel(&"undo", undo_panel)
	_undo_card = undo_panel.add_card(&"undo:last", {"caption": "Undo", "layout": DeckCard.Layout.WIDE,
		"icon": CommandIcons.get_icon("undo")})
	_undo_card.left_place.connect(_left.keep)
	undo_panel.hide()
	undo.changed.connect(_show_undo)
	register_handler(&"undo", func(_id: StringName, _args: Dictionary) -> void:
		if _undo_card.is_small:
			_tell_undo()
			return
		var undone: String = undo.pop()
		if undone.is_empty():
			say("Too late to undo")
		else:
			note("Undone: " + undone))
	_line = Label.new()
	_line.name = "Line"
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.add_theme_font_override("font", DeckCard.FACE)
	_line.add_theme_font_size_override("font_size", LINE_TEXT)
	_line.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(KingdomTheme.INK_PANEL, 0.72)
	plate.set_corner_radius_all(7)
	_line.add_theme_stylebox_override("normal", plate)
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_line)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		_shown_at = Time.get_ticks_msec()


func was_just_shown() -> bool:
	return Time.get_ticks_msec() - _shown_at < DeckPanel.TOGETHER_MSEC


func _input(event: InputEvent) -> void:
	DeckCard.note_touch(event)


func _process(delta: float) -> void:
	_hold.tick()
	if get_tree().paused:
		return
	var seconds: float = delta / maxf(0.01, Engine.time_scale)
	undo.tick(seconds)
	_undo_words_left -= seconds
	if _undo_words_left <= 0.0 and not _undo_card.is_small and not _undo_card.is_held() and undo.size() > 0 and snapshot.get("fighting", false):
		_place_undo(true)
	if _said_left > 0.0:
		_said_left -= seconds
		if _said_left <= 0.0:
			_show_line()


# --- Registration ---

## A panel that is always there; it hides itself when it has nothing to say.
func add_panel(area: StringName, panel: DeckPanel) -> void:
	_panels[area] = panel
	_adopt(area, panel)


## A bar along the bottom. `opener` is the card that opens it and is lit
## while it is open.
func add_bar(bar: StringName, panel: DeckBar, opener: StringName = &"") -> void:
	_bars[bar] = panel
	if opener != &"":
		_openers[bar] = opener
		card(opener).leads = true
	_adopt(bar, panel)
	panel.hide()


## `handler` is called with (id: StringName, args: Dictionary) for every id
## that starts with "<area>:".
func register_handler(area: StringName, handler: Callable) -> void:
	_handlers[area] = handler


func panel(area: StringName) -> DeckPanel:
	return _bars[area] if _bars.has(area) else _panels.get(area)


## The card with this id, or null.
func card(id: StringName) -> DeckCard:
	for each: DeckPanel in _all():
		if each.cards.has(id):
			return each.cards[id]
	return null


# --- Bars ---

func open_bar(bar: StringName) -> void:
	if bar != bar_name:
		_open(bar, OPEN_GUARD_MSEC)
		_opened_at = Time.get_ticks_msec()


## Its own button opened it: a card counts at once when the button is held,
## because the other thumb was waiting for it.
func open_by_button(bar: StringName, held: bool) -> void:
	_open(bar, 0 if held else OPEN_GUARD_MSEC)
	_opened_at = -OPENED_MSEC


## False when something else opened the bar a moment ago: a tap on its button
## then meant to open it. The next one closes.
func closes_by_button() -> bool:
	var own: bool = Time.get_ticks_msec() - _opened_at >= OPENED_MSEC
	_opened_at = -OPENED_MSEC
	return own


func _open(bar: StringName, deaf_msec: int) -> void:
	assert(_bars.has(bar), "No bar named %s" % bar)
	if bar_name != &"":
		_put_away(bar_name)
	bar_name = bar
	_bars[bar].refresh(snapshot)
	_bars[bar].ignore_presses(deaf_msec)
	_bars[bar].show()
	_after_bar_change()


## With `keeps_line` what the last card answered stays to be read.
func close_bar(keeps_line: bool = false) -> void:
	if bar_name != &"":
		var said: String = _said
		var left: float = _said_left
		var at: int = _said_at
		var noted: bool = _is_note
		# Closed by the player's own hand, which goes on to the map.
		_left.is_soon = keeps_line
		_put_away(bar_name)
		_left.is_soon = false
		bar_name = &""
		_after_bar_change()
		if keeps_line and left > 0.0:
			say(said, left)
			_is_note = noted
			_show_line()
			# It is no answer to what the finger does next.
			_said_at = at


func toggle_bar(bar: StringName) -> void:
	if bar != bar_name:
		open_by_button(bar, false)
	elif closes_by_button():
		close_by_hand()


## With its button. After the third time right after a purchase the line tells
## how to do without.
func close_by_hand() -> void:
	var closed: StringName = bar_name
	# What a purchase just said, "That delays Age II.", outlives the row.
	close_bar(true)
	_hold.note_closed(closed)


## Back and Escape: closes the open bar. False when there was none.
func back() -> bool:
	var open: bool = bar_name != &""
	if open:
		close_by_hand()
	return open


func opener_of(bar: StringName) -> StringName:
	return _openers.get(bar, &"")


# --- What is shown ---

## Takes the match's numbers; see DeckOrders.snapshot() for the keys.
func refresh(numbers: Dictionary) -> void:
	snapshot = numbers
	var field: Dictionary = snapshot.get("field", {})
	_hush_gold(snapshot.get("fighting", false) or not (field.get("raid", {}) as Dictionary).is_empty() or field.get("bell", "") != ""
		or (snapshot.get("start", {}) as Dictionary).get("quiet", false))
	for each: DeckPanel in _panels.values():
		each.refresh(snapshot)
	if bar_name != &"":
		_bars[bar_name].refresh(snapshot)
	_mark_kept()
	_light_opener()
	SpokenCard.tell_reader(_all())
	_show_line()


func _mark_kept() -> void:
	var kept: Array = snapshot.get("kept", [])
	var shown: Array[DeckPanel] = [_panels[&"strip"]]
	if bar_name != &"":
		shown.append(_bars[bar_name])
	for each: DeckPanel in shown:
		for id: StringName in each.cards:
			each.cards[id].waits = kept.count(each.order_of(id))


## Under which name a tap on this card is remembered.
func order_of(id: StringName) -> StringName:
	for each: DeckPanel in _all():
		if each.cards.has(id):
			return each.order_of(id)
	return id


## What this card orders is being done: a finger that is down on it, in whatever
## bar, does not order it again.
func release(order: StringName) -> void:
	if bar_name != &"":
		for id: StringName in _bars[bar_name].cards:
			if _bars[bar_name].order_of(id) == order:
				_bars[bar_name].cards[id].consume_press()


func apply_layout(safe: Rect2, whole: Rect2 = Rect2()) -> void:
	if geometry.get("safe", safe) != safe:
		cancel_presses()
	geometry = DeckGeometry.solve(safe, whole)
	for each: DeckPanel in _all():
		each.layout(geometry)
	_place_undo(_undo_card.is_small)
	_left.clear()
	_show_line()


## One short sentence above the bar. It gives way after `seconds`.
func say(text: String, seconds: float = SAY_SECONDS) -> void:
	_said = text
	_is_note = false
	_said_at = Time.get_ticks_msec()
	_said_left = minf(seconds, SAY_IN_LESSON) if _panels[LESSON_AREA].visible else seconds
	_show_line()


## An order went out as it was given, and the map or a button shows it: not drawn.
## `line_shown` has it all the same, for tests and for rules that ask what came last.
func note(text: String, seconds: float = SAY_SECONDS) -> void:
	say(text, seconds)
	_is_note = true
	_show_line()


## "Scout picked. Tap where to go." has done its work once he has an order.
func forget_pick() -> void:
	if " picked" in _said:
		say("", 0.0)


func is_saying() -> bool:
	return _said_left > 0.0


func line_shown() -> String:
	return _said if _said_left > 0.0 and not _said.is_empty() else _line.text


## Only what can be read on the screen.
func line_drawn() -> String:
	return _line.text


## Points at a card, or at none with &"". A card in a closed bar cannot be
## seen, so the card that opens the bar is pointed at instead.
func highlight(id: StringName) -> bool:
	_highlighted = id
	var opener: StringName = opener_for(id)
	var target: StringName = opener if opener != &"" else id
	var found: bool = false
	for each: DeckPanel in _all():
		found = each.highlight(target) or found
	return found


## The button that opens the bar in which this card is, &"" while it can be seen.
func opener_for(id: StringName) -> StringName:
	for bar: StringName in _bars:
		if bar != bar_name and _bars[bar].cards.has(id):
			return _openers.get(bar, &"")
	return &""


## The id last pointed at, also when its bar is closed.
func highlighted() -> StringName:
	return _highlighted


# --- Fingers ---

## Ids of the cards under a finger now, for "keep the button down and tap the map".
func held_ids() -> Array[StringName]:
	var held: Array[StringName] = []
	for each: DeckPanel in _all():
		for id: StringName in each.cards:
			if each.cards[id].is_held():
				held.append(id)
	return held


## What the finger on the map means there, see LeftPlaces.
func let_enemies_through(is_meant: Callable) -> void:
	_left.means_enemy = is_meant


## A tap was taken along by a card that has just gone. With people in the hand it may
## have been an order: the line says so, and the next one there counts.
func _on_caught(point: Vector2) -> void:
	if (snapshot.get("selection", {}) as Dictionary).get("kind", "") == "units" and Time.get_ticks_msec() - _said_at > FRESH_MSEC:
		_tell_left(point)


func _tell_left(point: Vector2) -> void:
	_left.forget(point)
	_again_at = point
	_again_msec = Time.get_ticks_msec()
	say(LEFT_WORDS)


## For an order that a tap gives with nobody picked: a card stood at this point two
## seconds ago, and the thumb may have meant that. The line says so, once.
func was_card_at(point: Vector2) -> bool:
	if not _left.was_here(point):
		return false
	_tell_left(point)
	return true


## A card or the small map is so near to this point that a thumb may have slipped off it.
## Not where the line has just asked for a second tap.
func is_beside_card(point: Vector2, reach: float) -> bool:
	if Time.get_ticks_msec() - _again_msec < AGAIN_MSEC and point.distance_to(_again_at) <= AGAIN_REACH:
		return false
	return get_occlusion_rects().any(func(rect: Rect2) -> bool: return rect.grow(reach).has_point(point))


## The map takes no touch for a moment where a finger has just done something else.
func deafen_spot(point: Vector2, reach: float) -> void:
	_left.keep(Rect2(point, Vector2.ZERO).grow(reach))


func cancel_presses() -> void:
	for each: DeckPanel in _all():
		each.cancel_presses()


## True where the deck takes the touch, so the map must not. Between the cards of an open
## row lies the place of one that is not there yet: the thumb means its neighbours.
func owns_point(point: Vector2) -> bool:
	return covers(point) or _left.holds(point) \
		or bar_name != &"" and _bars[bar_name].spans(point)


## A tap here was on its way to the X, which the last order has taken away.
func was_x_here(point: Vector2) -> bool:
	return (_panels[LET_GO_AREA] as LetGoCard).was_here(point)


## True where something of the deck is now. What is dropped where a card was a
## moment ago is meant for the map.
func covers(point: Vector2) -> bool:
	return _all().any(func(each: DeckPanel) -> bool: return each.takes(point))


## Everything the deck covers now, in viewport units.
func get_occlusion_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for each: DeckPanel in _all():
		rects.append_array(each.get_bounds())
	return rects


## For dev tools and tests: every visible card, its place and its state.
func describe() -> Array:
	var rows: Array = []
	for each: DeckPanel in _all():
		for id: StringName in each.cards:
			var one: DeckCard = each.cards[id]
			if not one.is_visible_in_tree():
				continue
			var rect: Rect2 = one.get_global_rect()
			rows.append({"id": String(id), "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
				"state": {"look": DeckCard.Look.keys()[one.look].to_lower(), "caption": one.shown_caption(), "note": one.note,
					"badge": one.shown_badge(), "coming": one.coming, "star": one.star, "progress": one.progress, "held": one.is_held(),
					"inert": one.inert, "pointed": one.pointed, "cost": one.cost, "missing": one.missing.keys(),
					"kept": one.kept, "waits": one.waits, "cut": one.cut, "wanted": one.wanted, "need": one.need, "plus": one.plus, "dot": one.dot, "fresh": one.fresh, "short": one.short, "ring": one.ring, "crew": one.crew}})
	return rows


# --- Inside ---

func _all() -> Array[DeckPanel]:
	var all: Array[DeckPanel] = _panels.values()
	all.append_array(_bars.values())
	return all


func _adopt(area: StringName, each: DeckPanel) -> void:
	each.name = String(area).to_pascal_case()
	each.deck = self
	add_child(each)
	each.build()
	for one: DeckCard in each.cards.values():
		one.left_place.connect(_left.keep)
	each.order.connect(_route)
	if not geometry.is_empty():
		each.layout(geometry)


func _route(id: StringName, args: Dictionary) -> void:
	# A drag that ends on the deck was called off. The minimap is a place on
	# the map, so a drop there counts. The gaps of the pad a drag started from
	# are no place to drop: coming back there means never mind.
	var from: DeckCard = card(id)
	if from != null and args["kind"] in [&"drag_move", &"drop"] and (_off_the_map(args["position"]) or from.drag_from.has_point(args["position"])):
		if args["kind"] == &"drag_move":
			args["over_deck"] = true
		else:
			# With this a handler can tell a drop on another card from a lost finger.
			args["kind"] = &"drag_cancel"
			args["over_deck"] = true
	routed.emit(id, args)
	for bar: StringName in _openers:
		if _openers[bar] == id:
			if args["kind"] == &"tap":
				toggle_bar(bar)
			else:
				_hold.follow(bar, args)
			return
	if bar_name != &"" and _bars[bar_name].cards.has(id):
		_hold.note_use(from, args["kind"])
	var area := StringName(String(id).get_slice(":", 0))
	if _handlers.has(area):
		_handlers[area].call(id, args)


func _off_the_map(point: Vector2) -> bool:
	if geometry.is_empty() or (_panels[MINIMAP_AREA] as FieldMinimap).is_inside(point):
		return false
	return (geometry["pause"] as Rect2).has_point(point) or covers(point)


func _put_away(bar: StringName) -> void:
	# Hidden first: the places of cards that had faded are the map's already.
	_bars[bar].hide()
	_bars[bar].alone = &""


## In a fight and a raid only the bell is gold; in a lesson, what it points at.
func _hush_gold(quiet: bool) -> void:
	if quiet != _quiet:
		_quiet = quiet
		for each: DeckPanel in _all():
			for one: DeckCard in each.cards.values():
				one.hushed = quiet


func _after_bar_change() -> void:
	_said_left = 0.0
	_panels[&"pad"].refresh(snapshot)
	_light_opener()
	highlight(_highlighted)
	_show_line()
	bar_changed.emit(bar_name)


func _light_opener() -> void:
	for bar: StringName in _openers:
		var opener: DeckCard = card(_openers[bar])
		if opener == null:
			continue
		opener.closes = bar == bar_name
		if opener.closes:
			opener.look = DeckCard.Look.LIT
		elif opener.look == DeckCard.Look.LIT:
			opener.look = DeckCard.Look.NORMAL


func _show_line() -> void:
	if geometry.is_empty():
		return
	var lesson: LessonPlate = _panels[LESSON_AREA]
	var text: String = _said if _said_left > 0.0 and not _is_note else ""
	if text.is_empty():
		text = lesson.line_text()
	if text.is_empty() and bar_name != &"":
		text = _bars[bar_name].line_text()
	if text.is_empty():
		for each: DeckPanel in _panels.values():
			if each.visible and text.is_empty():
				text = each.line_text()
	_line.text = text
	var place: Rect2 = geometry["line"] if bar_name == &"" else _bars[bar_name].line_rect
	_line.visible = not lesson.visible and not text.is_empty()
	if lesson.visible:
		lesson.tell(text, place if bar_name == &"" else _bars[bar_name].lesson_rect, geometry["bar"])
	# A long sentence gets smaller before it is cut. The plate is as wide as it is.
	var room: float = place.size.x - LINE_PADDING * 2.0
	var text_size: int = clampi(floori(LINE_TEXT * room / maxf(1.0, _width_of(text, LINE_TEXT))), LINE_TEXT_MIN, LINE_TEXT)
	_line.add_theme_font_size_override("font_size", text_size)
	var wide: float = minf(ceilf(_width_of(text, text_size)) + 1.0, room) + LINE_PADDING * 2.0
	_line.position = Vector2(place.end.x - wide, place.position.y)
	_line.size = Vector2(wide, place.size.y)


static func _width_of(text: String, text_size: int) -> float:
	return DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x


func _place_undo(small: bool) -> void:
	if geometry.is_empty():
		return
	var spot: Rect2 = geometry["undo_small" if small else "undo"]
	_undo_card.is_small = small
	(_panels[&"undo"] as DeckPanel).place(spot)
	_undo_card.place(spot)


## The bare arrow does not say what it takes back: the first tap on it shows that.
func _tell_undo() -> void:
	_undo_words_left = UNDO_WORDS_SECONDS
	_place_undo(false)
	_undo_card.ignore_presses(DeckCard.TURN_MSEC)
	say("Tap again to undo: %s." % _undo_card.note)


func _show_undo() -> void:
	var newest: Dictionary = undo.newest()
	# The pill now stands for another action: a finger that is on it, or already
	# on its way, meant the one before. An action that only grew is the same one.
	if not is_same(newest, _undo_shown) and (newest.get("key", &"") == &"" or newest["key"] != _undo_shown.get("key", &"")):
		_undo_card.cancel_press()
		_undo_card.ignore_presses(DeckCard.TURN_MSEC if _undo_card.is_visible_in_tree() else 0)
	if not is_same(newest, _undo_shown):
		_undo_words_left = UNDO_WORDS_SECONDS
		_place_undo(false)
	_undo_shown = newest
	_panels[&"undo"].visible = undo.size() > 0
	_undo_card.waits = int(undo.newest_label().ends_with(KeptTap.WAITS))
	_undo_card.note = undo.newest_label().trim_suffix(KeptTap.WAITS)
	_undo_card.apply(CardPictures.undo(_undo_card.note))
	_undo_card.accessibility_name = "Undo " + undo.newest_label()
