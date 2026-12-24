class_name ControlDeck
extends Control
## The touch controls of a match. It places every panel, keeps one bar open at
## a time, shows the sentence and Undo, and passes each order to the handler
## registered for its area (the part of the id before the colon).
## It never covers the map: only its panels take touches.

signal bar_changed(name: StringName)

const OPEN_GUARD_MSEC := 200
## How long X is deaf once it has turned into "Unpick".
const BACK_GUARD_MSEC := 400
const UNDO_GUARD_MSEC := 400
const SAY_SECONDS := 3.0
const LINE_TEXT := 16
const LINE_TEXT_MIN := 11
const MINIMAP_AREA := &"minimap"
## An answer gives way sooner to the next step of a lesson.
const SAY_IN_LESSON := 1.6
const LESSON_AREA := &"start"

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
var _highlighted: StringName = &""
var _quiet: bool = false
var _undo_card: DeckCard
var _undo_shown: Dictionary = {}


func _init() -> void:
	name = "ControlDeck"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	# Every panel is created here, once. The bars open from the card named last.
	add_panel(&"strip", TownStrip.new())
	add_panel(MINIMAP_AREA, FieldMinimap.new())
	add_panel(&"squad", SquadPad.new())
	add_panel(&"pad", MainPad.new())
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
	undo_panel.hide()
	undo.changed.connect(_show_undo)
	register_handler(&"undo", func(_id: StringName, _args: Dictionary) -> void:
		var undone: String = undo.pop()
		say("Too late to undo" if undone.is_empty() else "Undone: " + undone))
	_line = Label.new()
	_line.name = "Line"
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.add_theme_font_override("font", DeckCard.FACE)
	_line.add_theme_font_size_override("font_size", LINE_TEXT)
	_line.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
	_line.add_theme_color_override("font_outline_color", KingdomTheme.INK)
	_line.add_theme_constant_override("outline_size", 6)
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_line)


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	var seconds: float = delta / maxf(0.01, Engine.time_scale)
	undo.tick(seconds)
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
	assert(_bars.has(bar), "No bar named %s" % bar)
	if bar == bar_name:
		return
	if bar_name != &"":
		_put_away(bar_name)
	bar_name = bar
	_bars[bar].refresh(snapshot)
	_bars[bar].ignore_presses(OPEN_GUARD_MSEC)
	_bars[bar].show()
	_after_bar_change()


func close_bar() -> void:
	if bar_name != &"":
		_put_away(bar_name)
		bar_name = &""
		_after_bar_change()


func toggle_bar(bar: StringName) -> void:
	if bar == bar_name:
		close_bar()
	else:
		open_bar(bar)


## Closes the open bar. False when there was none.
func back() -> bool:
	var open: bool = bar_name != &""
	close_bar()
	return open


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
	_light_opener()
	_show_line()


func apply_layout(safe: Rect2) -> void:
	if geometry.get("safe", safe) != safe:
		cancel_presses()
	geometry = DeckGeometry.solve(safe)
	for each: DeckPanel in _all():
		each.layout(geometry)
	(_panels[&"undo"] as DeckPanel).place(geometry["undo"])
	_undo_card.place(geometry["undo"])
	_show_line()


## One short sentence above the bar. It gives way after `seconds`.
func say(text: String, seconds: float = SAY_SECONDS) -> void:
	_said = text
	_said_left = minf(seconds, SAY_IN_LESSON) if _panels[LESSON_AREA].visible else seconds
	_show_line()


func line_shown() -> String:
	return _line.text


## Points at a card, or at none with &"". A card in a closed bar cannot be
## seen, so the card that opens the bar is pointed at instead.
func highlight(id: StringName) -> bool:
	_highlighted = id
	var target: StringName = id
	for bar: StringName in _bars:
		if bar != bar_name and _bars[bar].cards.has(id):
			target = _openers.get(bar, &"")
	var found: bool = false
	for each: DeckPanel in _all():
		found = each.highlight(target) or found
	return found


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


## Ids of the cards held past their time: a tap of the other thumb on the map
## has the held meaning now ("Run").
func armed_ids() -> Array[StringName]:
	return held_ids().filter(func(id: StringName) -> bool: return card(id).is_armed())


func cancel_presses() -> void:
	for each: DeckPanel in _all():
		each.cancel_presses()


## True where the deck takes the touch, so the map must not.
func owns_point(point: Vector2) -> bool:
	return get_occlusion_rects().any(func(rect: Rect2) -> bool: return rect.has_point(point))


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
				"state": {"look": DeckCard.Look.keys()[one.look].to_lower(), "caption": one.caption, "note": one.note,
					"badge": one.badge, "star": one.star, "progress": one.progress, "held": one.is_held(),
					"armed": one.is_armed(), "inert": one.inert, "pointed": one.pointed, "cost": one.cost, "missing": one.missing.keys(),
					"need": one.need, "plus": one.plus, "dot": one.dot, "short": one.short, "falling": one.falling, "ring": one.ring, "crew": one.crew}})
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
	for bar: StringName in _openers:
		if _openers[bar] == id:
			if args["kind"] == &"tap":
				toggle_bar(bar)
			return
	var area := StringName(String(id).get_slice(":", 0))
	if _handlers.has(area):
		_handlers[area].call(id, args)


func _off_the_map(point: Vector2) -> bool:
	if geometry.is_empty() or (_panels[MINIMAP_AREA] as FieldMinimap).is_inside(point):
		return false
	return (geometry["pause"] as Rect2).has_point(point) or owns_point(point)


func _put_away(bar: StringName) -> void:
	_bars[bar].alone = &""
	_bars[bar].hide()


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
		if bar == bar_name:
			opener.look = DeckCard.Look.LIT
		elif opener.look == DeckCard.Look.LIT:
			opener.look = DeckCard.Look.NORMAL


func _show_line() -> void:
	if geometry.is_empty():
		return
	var lesson: LessonPlate = _panels[LESSON_AREA]
	var text: String = _said if _said_left > 0.0 else ""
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
	_line.visible = not lesson.visible
	if lesson.visible:
		lesson.tell(text, place, geometry["bar"])
	_line.position = place.position
	_line.size = place.size
	# A long sentence gets smaller before it is cut.
	var wide: float = DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_TEXT).x
	_line.add_theme_font_size_override("font_size", clampi(floori(LINE_TEXT * place.size.x / maxf(1.0, wide)), LINE_TEXT_MIN, LINE_TEXT))


func _show_undo() -> void:
	var count: int = undo.size()
	var newest: Dictionary = undo.newest()
	# The pill now stands for another action: a finger that is on it, or already
	# on its way, meant the one before. An action that only grew is the same one.
	if not is_same(newest, _undo_shown) and (newest.get("key", &"") == &"" or newest["key"] != _undo_shown.get("key", &"")):
		_undo_card.cancel_press()
		_undo_card.ignore_presses(UNDO_GUARD_MSEC)
	_undo_shown = newest
	_panels[&"undo"].visible = count > 0
	_undo_card.note = undo.newest_label()
	_undo_card.badge = str(count) if count > 1 else ""
	_undo_card.accessibility_name = "Undo " + undo.newest_label()
