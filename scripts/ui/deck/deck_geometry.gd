class_name DeckGeometry
extends RefCounted
## Every fixed place of the deck, in layout units, for one safe rectangle.
## Pure arithmetic: the same safe rectangle always gives the same places, and
## nothing here depends on what is picked, open or affordable.

const MARGIN := 8.0
const GAP := 6.0
const TOP_HEIGHT := 48.0
const PAUSE_WIDTH := 84.0
const SACRED_WIDTH := 84.0
const SACRED_MIN_WIDTH := 64.0
const STOCK_WIDTH := 68.0
const HOMES_WIDTH := 84.0
const AGE_WIDTH := 52.0
const PAD_CELL := Vector2(54, 52)
const SQUAD_CELL := Vector2(54, 50)
const MINIMAP_SIZE := Vector2(144, 90)
## On a screen as high as an opened Duo's.
const MINIMAP_LARGE := Vector2(176, 110)
const LARGE_HEIGHT := 480.0
const UNDO_SIZE := Vector2(88, 48)
## Between Upgrades and the Sacred Site; a screen without that much room has it
## beside the small map.
const UNDO_MIN_WIDTH := 80.0
## In a fight only its arrow is left, at the same right end.
const UNDO_SMALL := Vector2(48, 48)
const NOTICE_HEIGHT := 48.0
const BELL_WIDTH := 178.0
const OFFER_WIDTH := 170.0
## Of the row, at most: the notices need the rest.
const OFFER_SHARE := 0.4
const BAR_LEFT := 130.0
const BAR_RIGHT := 132.0
const BAR_COLUMNS := 7
## Build and Upgrades: eight cards in one row, as on every phone we count on,
## else two rows of four.
const LONG_ROW := 8
const SLOT_MIN := 48.0
const SLOT_MAX := 66.0
const CARD_HEIGHT := 50.0
## An upgrade has its effect below the prices.
const HIGH_CARD := 56.0
## In a long row, as wide as there is room: with it open a fifth of the screen
## is covered, not more. Touches below the row count for it, down to the edge.
const LONG_CARD := Vector2(56, 44)
## On a screen wider than this, a phone with the bars of its browser, a unit is
## smaller and the cards are larger for it.
const USUAL_WIDTH := 848.0
## Each plan of the next age, above the upgrades.
const PLAN_SIZE := Vector2(60, 60)
const HEADING_HEIGHT := 17.0
const LINE_HEIGHT := 22.0
const LINE_GAP := 4.0


## Keys with a Rect2: strip, food, wood, gold, homes, age, sacred, pause,
## minimap, undo, undo_small, notices, bell, pad, pad_look, pad_army, pad_train,
## pad_build, squad, squad_hurt, pad_back (X), squad_archer,
## squad_cavalry, squad_infantry, squad_siege, offer (in the row of the
## notices), bar (where one row may go), line (while no bar is open), safe.
## Also slot (float, the width of a card) and columns (int, cards in one row),
## and screen: all of it, the notch and the home bar too.
static func solve(safe: Rect2, screen: Rect2 = Rect2()) -> Dictionary:
	var left: float = safe.position.x + MARGIN
	var right: float = safe.end.x - MARGIN
	var top: float = safe.position.y + MARGIN
	var bottom: float = safe.end.y - MARGIN
	var geo: Dictionary = {"safe": safe, "screen": screen if screen.has_area() else safe}

	# The strip gives up width first on a narrow phone, never below 48 a cell.
	geo["pause"] = Rect2(right - PAUSE_WIDTH, top, PAUSE_WIDTH, TOP_HEIGHT)
	var full: float = STOCK_WIDTH * 3.0 + HOMES_WIDTH + AGE_WIDTH
	var gaps: float = GAP * 4.0
	var strip_width: float = clampf(right - PAUSE_WIDTH - GAP * 2.0 - SACRED_MIN_WIDTH - left, 48.0 * 5.0 + gaps, full + gaps)
	var shrink: float = (strip_width - gaps) / full
	geo["strip"] = Rect2(left, top, strip_width, TOP_HEIGHT)
	var x: float = left
	for cell: Array in [["food", STOCK_WIDTH], ["wood", STOCK_WIDTH], ["gold", STOCK_WIDTH], ["homes", HOMES_WIDTH], ["age", AGE_WIDTH]]:
		var width: float = float(cell[1]) * shrink
		geo[cell[0]] = Rect2(x, top, width, TOP_HEIGHT)
		x += width + GAP
	var sacred_width: float = clampf(right - PAUSE_WIDTH - GAP * 2.0 - (left + strip_width), 48.0, SACRED_WIDTH)
	geo["sacred"] = Rect2(right - PAUSE_WIDTH - GAP - sacred_width, top, sacred_width, TOP_HEIGHT)

	var pad: Rect2 = _grid(geo, Vector2(right - PAD_CELL.x * 2.0 - GAP, bottom - PAD_CELL.y * 2.0 - GAP), PAD_CELL,
		["pad_look", "pad_army", "pad_train", "pad_build"])
	geo["pad"] = pad
	var squad: Rect2 = _grid(geo, Vector2(left, bottom - SQUAD_CELL.y * 3.0 - GAP * 2.0), SQUAD_CELL,
		["squad_hurt", "pad_back", "squad_archer", "squad_cavalry", "squad_infantry", "squad_siege"])
	geo["squad"] = squad

	# Only an enlarged interface on the smallest phone shrinks the map: the plans
	# of the next age stand between it and the pad.
	var second: float = top + TOP_HEIGHT + GAP
	var map_size: Vector2 = minimap_size(safe)
	var map_height: float = minf(map_size.y, pad.position.y - PAD_CELL.y - GAP * 2.0 - second)
	var map_width: float = roundf(map_height * map_size.x / map_size.y)
	geo["minimap"] = Rect2(right - map_width, second, map_width, map_height)
	# Far from the thumbs and off the battlefield: Undo is never hit in passing.
	var undo_end: float = (geo["sacred"] as Rect2).position.x - GAP
	var room: float = undo_end - (left + strip_width + GAP)
	var in_strip: bool = room >= UNDO_MIN_WIDTH
	var notice_right: float = right - map_width - GAP
	var undo_size := Vector2(minf(UNDO_SIZE.x, room) if in_strip else UNDO_SIZE.x, UNDO_SIZE.y)
	geo["undo"] = Rect2(Vector2((undo_end if in_strip else notice_right) - undo_size.x, top if in_strip else second), undo_size)
	geo["undo_small"] = Rect2(Vector2((geo["undo"] as Rect2).end.x - UNDO_SMALL.x, (geo["undo"] as Rect2).position.y), UNDO_SMALL)
	if not in_strip:
		notice_right = (geo["undo"] as Rect2).position.x - GAP

	var notice_left: float = left
	if second + NOTICE_HEIGHT + GAP > squad.position.y:
		notice_left = squad.end.x + GAP
	geo["notices"] = Rect2(notice_left, second, notice_right - notice_left, NOTICE_HEIGHT)

	# At the left edge under them, beside no fight. A phone too low for that has
	# an empty one, and the bell stands in the row itself.
	var below: float = second + NOTICE_HEIGHT + GAP
	geo["bell"] = Rect2(left, below, BELL_WIDTH, NOTICE_HEIGHT) if below + NOTICE_HEIGHT + GAP <= squad.position.y else Rect2()

	# The first place of that row, away from the battle. The notices stand
	# beside it while it is there.
	geo["offer"] = Rect2(notice_left, second, minf(OFFER_WIDTH, (notice_right - notice_left) * OFFER_SHARE), NOTICE_HEIGHT)

	var bar_left: float = safe.position.x + BAR_LEFT
	var bar_right: float = safe.end.x - BAR_RIGHT
	var bar_width: float = bar_right - bar_left
	# One unit of rounding still counts as room: the bar keeps 9 of its 10 units to the pad.
	var columns: int = clampi(floori((bar_width + 1.0 + GAP) / (SLOT_MIN + GAP)), 1, BAR_COLUMNS)
	geo["columns"] = columns
	geo["slot"] = _slot_width(bar_width, columns)
	geo["bar"] = Rect2(bar_left, bottom - CARD_HEIGHT, bar_width, CARD_HEIGHT)
	geo["line"] = Rect2(bar_left, bottom - LINE_HEIGHT, bar_width, LINE_HEIGHT)
	return geo


## The size of the small map while nothing is in its way.
static func minimap_size(safe: Rect2) -> Vector2:
	return MINIMAP_LARGE if safe.size.y >= LARGE_HEIGHT else MINIMAP_SIZE


## Places the rows of an open bar, last row at the bottom, against the pad.
## `counts` is the number of slots in each row, top row first; one that is
## longer than the phone allows runs on in the next. A bar with a long row has
## lower cards, unless they are `high`. Returns {"area": Rect2 (swallows touches, down to the edge),
## "cards": Rect2, "slots": Array[Rect2] in reading order, "line": Rect2}.
static func bar(geo: Dictionary, counts: Array[int], high: bool = false) -> Dictionary:
	var region: Rect2 = geo["bar"]
	var long: bool = not counts.is_empty() and counts.max() >= LONG_ROW
	var columns: int = geo["columns"]
	if long:
		columns = LONG_ROW if region.size.x + 1.0 >= SLOT_MIN * LONG_ROW + GAP * (LONG_ROW - 1) else LONG_ROW / 2
	var rows: Array[int] = counts.duplicate()
	if not rows.is_empty() and rows.max() > columns:
		var left_over: int = 0
		for count: int in counts:
			left_over += count
		rows.clear()
		while left_over > 0:
			rows.append(mini(left_over, columns))
			left_over -= columns
	var slots: Array[Rect2] = []
	if rows.is_empty():
		return {"area": Rect2(), "cards": Rect2(), "slots": slots, "line": geo["line"]}
	var long_card: Vector2 = (LONG_CARD * clampf((geo["screen"] as Rect2).size.x / USUAL_WIDTH, 1.0, 1.1)).floor()
	if high and columns == LONG_ROW:
		long_card.y = HIGH_CARD
	var size := long_card.min(Vector2(_slot_width(region.size.x, columns), long_card.y)) if long else Vector2(_slot_width(region.size.x, columns), CARD_HEIGHT)
	var widest: int = rows.max()
	var width: float = size.x * float(widest) + GAP * float(widest - 1)
	# From the left edge when the row fills the region, so rounding never pushes
	# the first card out over the squad pad.
	var left: float = maxf(region.position.x, region.end.x - width)
	var top: float = region.end.y - size.y * float(rows.size()) - GAP * float(rows.size() - 1)
	for row: int in rows.size():
		for column: int in rows[row]:
			slots.append(Rect2(Vector2(left + float(column) * (size.x + GAP), top + float(row) * (size.y + GAP)), size))
	var cards := Rect2(left, top, width, region.end.y - top)
	# Two short rows on a small screen: the sentence may be longer than they are.
	var from: float = minf(left, region.position.x) if rows.size() > 1 else left
	return {"area": _area_of(cards, geo), "cards": cards, "slots": slots,
		"line": Rect2(from, top - LINE_GAP - LINE_HEIGHT, cards.end.x - from, LINE_HEIGHT)}


## The Upgrades bar: as `bar`, with `plans` (Array[Rect2]) for the next age and
## its `heading`, `above` for all of that, and `lesson` where a lesson stands then.
## They stand above the row at its right end, or alone, against the pad, while
## there are no upgrades yet. The sentence stays beside them.
static func upgrades(geo: Dictionary, lines: int, plans: int) -> Dictionary:
	var counts: Array[int] = []
	if lines > 0:
		counts.append(lines)
	var places: Dictionary = bar(geo, counts, true)
	var region: Rect2 = geo["bar"]
	var end := Vector2(region.end.x, region.end.y if lines == 0 else (places["cards"] as Rect2).position.y - GAP)
	if lines > 0:
		end.x = (places["cards"] as Rect2).end.x
	var above: Array[Rect2] = []
	for index: int in plans:
		above.append(Rect2(end - Vector2(PLAN_SIZE.x * (plans - index) + GAP * (plans - index - 1), PLAN_SIZE.y), PLAN_SIZE))
	places["plans"] = above
	places["heading"] = Rect2()
	if plans > 0:
		var all: Rect2 = above[0].merge(above[-1])
		var line: Rect2 = places["line"]
		places["heading"] = Rect2(all.position.x, all.position.y - HEADING_HEIGHT, all.size.x, HEADING_HEIGHT)
		places["above"] = all.merge(places["heading"])
		places["lesson"] = Rect2(line.position.x, all.position.y - HEADING_HEIGHT - LINE_GAP - LINE_HEIGHT, line.size.x, LINE_HEIGHT)
		places["cards"] = all if lines == 0 else (places["cards"] as Rect2).merge(all)
		places["area"] = _area_of(places["cards"], geo)
		places["line"] = Rect2(line.position, Vector2(all.position.x - GAP - line.position.x, line.size.y))
	return places


static func _area_of(cards: Rect2, geo: Dictionary) -> Rect2:
	return Rect2(cards.position - Vector2.ONE * GAP, Vector2(cards.size.x + GAP * 2.0, (geo["screen"] as Rect2).end.y - cards.position.y + GAP))


## How far a button takes touches beyond its left, top, right and bottom: at the
## edge of the screen all the way out. A thumb that lands there means the button.
static func beyond(place: Rect2, geo: Dictionary) -> Vector4:
	var safe: Rect2 = geo["safe"]
	var screen: Rect2 = geo["screen"]
	var near: float = MARGIN + 1.0
	return Vector4(
		place.position.x - screen.position.x if place.position.x - safe.position.x <= near else 0.0,
		place.position.y - screen.position.y if place.position.y - safe.position.y <= near else 0.0,
		screen.end.x - place.end.x if safe.end.x - place.end.x <= near else 0.0,
		screen.end.y - place.end.y if safe.end.y - place.end.y <= near else 0.0)


static func _slot_width(room: float, columns: int) -> float:
	return clampf(floorf((room - GAP * float(columns - 1)) / float(columns)), SLOT_MIN, SLOT_MAX)


## Two columns.
static func _grid(geo: Dictionary, origin: Vector2, cell: Vector2, names: Array[String]) -> Rect2:
	for index: int in names.size():
		var place := Vector2(float(index % 2), float(index / 2))
		geo[names[index]] = Rect2(origin + place * (cell + Vector2(GAP, GAP)), cell)
	var rows: int = names.size() / 2
	return Rect2(origin, cell * Vector2(2, rows) + Vector2(GAP, GAP * (rows - 1)))
