class_name DeckGeometry
extends RefCounted
## Every fixed place of the deck, in layout units, for one safe rectangle.
## Pure arithmetic: the same safe rectangle always gives the same places, and
## nothing here depends on what is picked, open or affordable.

const MARGIN := 8.0
const GAP := 6.0
const TOP_HEIGHT := 48.0
const PAUSE_WIDTH := 92.0
const SACRED_WIDTH := 84.0
const SACRED_MIN_WIDTH := 64.0
const STOCK_WIDTH := 80.0
const HOMES_WIDTH := 84.0
const AGE_WIDTH := 64.0
const PAD_CELL := Vector2(54, 52)
const SQUAD_CELL := Vector2(54, 50)
const FALL_BACK_SIZE := Vector2(64, 54)
const FALL_BACK_GAP := 16.0
const MINIMAP_SIZE := Vector2(128, 80)
const MINIMAP_MIN_HEIGHT := 64.0
const UNDO_SIZE := Vector2(114, 48)
const NOTICE_HEIGHT := 48.0
const BAR_LEFT := 130.0
const BAR_RIGHT := 132.0
const BAR_COLUMNS := 7
const SLOT_MIN := 48.0
const SLOT_MAX := 66.0
const CARD_HEIGHT := 58.0
## When a narrow phone breaks two rows into three.
const CARD_HEIGHT_LOW := 50.0
const LINE_HEIGHT := 22.0
const LINE_GAP := 4.0


## Keys with a Rect2: strip, food, wood, gold, homes, age, sacred, pause,
## minimap, undo, notices, pad, pad_idle, pad_back, pad_home, pad_army,
## pad_train, pad_build, squad, squad_hurt, squad_half, squad_archer,
## squad_cavalry, squad_infantry, squad_siege, fall_back, charge, bar (where one
## row may go), line (while no bar is open), safe.
## pad_area and squad_area reach the edges of the safe area: what swallows touches.
## Also slot (float, the width of a card) and columns (int, cards in one row).
static func solve(safe: Rect2) -> Dictionary:
	var left: float = safe.position.x + MARGIN
	var right: float = safe.end.x - MARGIN
	var top: float = safe.position.y + MARGIN
	var bottom: float = safe.end.y - MARGIN
	var geo: Dictionary = {"safe": safe}

	# The strip gives up width first on a narrow phone, never below 48 a cell.
	geo["pause"] = Rect2(right - PAUSE_WIDTH, top, PAUSE_WIDTH, TOP_HEIGHT)
	var full: float = STOCK_WIDTH * 3.0 + HOMES_WIDTH + AGE_WIDTH
	var strip_width: float = clampf(right - PAUSE_WIDTH - GAP * 2.0 - SACRED_MIN_WIDTH - left, 48.0 * 5.0, full)
	var shrink: float = strip_width / full
	geo["strip"] = Rect2(left, top, strip_width, TOP_HEIGHT)
	var x: float = left
	for cell: Array in [["food", STOCK_WIDTH], ["wood", STOCK_WIDTH], ["gold", STOCK_WIDTH], ["homes", HOMES_WIDTH], ["age", AGE_WIDTH]]:
		var width: float = float(cell[1]) * shrink
		geo[cell[0]] = Rect2(x, top, width, TOP_HEIGHT)
		x += width
	var sacred_width: float = clampf(right - PAUSE_WIDTH - GAP * 2.0 - (left + strip_width), 48.0, SACRED_WIDTH)
	geo["sacred"] = Rect2(right - PAUSE_WIDTH - GAP - sacred_width, top, sacred_width, TOP_HEIGHT)

	var pad: Rect2 = _grid(geo, Vector2(right - PAD_CELL.x * 2.0 - GAP, bottom - PAD_CELL.y * 3.0 - GAP * 2.0), PAD_CELL,
		["pad_idle", "pad_back", "pad_home", "pad_army", "pad_train", "pad_build"])
	geo["pad"] = pad
	geo["pad_area"] = pad.merge(Rect2(safe.end - Vector2.ONE, Vector2.ONE))
	var squad: Rect2 = _grid(geo, Vector2(left, bottom - SQUAD_CELL.y * 3.0 - GAP * 2.0), SQUAD_CELL,
		["squad_hurt", "squad_half", "squad_archer", "squad_cavalry", "squad_infantry", "squad_siege"])
	geo["squad"] = squad
	geo["squad_area"] = squad.merge(Rect2(safe.position.x, safe.end.y - 1.0, 1.0, 1.0))
	geo["fall_back"] = Rect2(Vector2(left, squad.position.y - FALL_BACK_GAP - FALL_BACK_SIZE.y), FALL_BACK_SIZE)
	geo["charge"] = Rect2(Vector2(left + FALL_BACK_SIZE.x + FALL_BACK_GAP, squad.position.y - FALL_BACK_GAP - FALL_BACK_SIZE.y), FALL_BACK_SIZE)

	# Undo stands on the pad. A short phone has no room there for both it and a
	# readable minimap: Undo then takes the place left of the minimap instead.
	var second: float = top + TOP_HEIGHT + GAP
	var room: float = pad.position.y - GAP - second
	var undo_on_pad: bool = room >= MINIMAP_MIN_HEIGHT + GAP + UNDO_SIZE.y
	var map_height: float = minf(MINIMAP_SIZE.y, room - GAP - UNDO_SIZE.y if undo_on_pad else room)
	var map_width: float = roundf(map_height * MINIMAP_SIZE.x / MINIMAP_SIZE.y)
	var minimap := Rect2(right - map_width, second, map_width, map_height)
	geo["minimap"] = minimap
	geo["undo"] = Rect2(Vector2(pad.position.x, pad.position.y - GAP - UNDO_SIZE.y) if undo_on_pad
		else Vector2(minimap.position.x - GAP - UNDO_SIZE.x, second), UNDO_SIZE)

	var notice_left: float = left
	if second + NOTICE_HEIGHT + GAP > (geo["fall_back"] as Rect2).position.y:
		notice_left = (geo["charge"] as Rect2).end.x + GAP
	var notice_right: float = (minimap if undo_on_pad else geo["undo"] as Rect2).position.x - GAP
	geo["notices"] = Rect2(notice_left, second, notice_right - notice_left, NOTICE_HEIGHT)

	var bar_left: float = safe.position.x + BAR_LEFT
	var bar_right: float = safe.end.x - BAR_RIGHT
	var bar_width: float = bar_right - bar_left
	# One unit of rounding still counts as room: the bar keeps 9 of its 10 units to the pad.
	var columns: int = clampi(floori((bar_width + 1.0 + GAP) / (SLOT_MIN + GAP)), 1, BAR_COLUMNS)
	geo["columns"] = columns
	geo["slot"] = clampf(floorf((bar_width - GAP * float(columns - 1)) / float(columns)), SLOT_MIN, SLOT_MAX)
	geo["bar"] = Rect2(bar_left, bottom - CARD_HEIGHT, bar_width, CARD_HEIGHT)
	geo["line"] = Rect2(bar_left, bottom - LINE_HEIGHT, bar_width, LINE_HEIGHT)
	return geo


## Places the rows of an open bar, last row at the bottom, against the pad.
## `counts` is the number of slots in each row, top row first; when one is
## longer than the phone allows, all cards run on from row to row. Returns {"area": Rect2 (swallows
## touches, down to the edge and across to the pad), "cards": Rect2, "slots":
## Array[Rect2] in reading order, "line": Rect2}.
static func bar(geo: Dictionary, counts: Array[int]) -> Dictionary:
	var columns: int = geo["columns"]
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
	var pad: Rect2 = geo["pad"]
	var region: Rect2 = geo["bar"]
	if rows.is_empty():
		return {"area": Rect2(), "cards": Rect2(), "slots": slots, "line": geo["line"]}
	var size := Vector2(geo["slot"], CARD_HEIGHT if rows.size() < 3 else CARD_HEIGHT_LOW)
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
	var area := Rect2(left - GAP, top - GAP, pad.position.x - left + GAP, (geo["safe"] as Rect2).end.y - top + GAP)
	return {"area": area, "cards": cards, "slots": slots,
		"line": Rect2(left, top - LINE_GAP - LINE_HEIGHT, width, LINE_HEIGHT)}


static func _grid(geo: Dictionary, origin: Vector2, cell: Vector2, names: Array[String]) -> Rect2:
	for index: int in names.size():
		var place := Vector2(float(index % 2), float(index / 2))
		geo[names[index]] = Rect2(origin + place * (cell + Vector2(GAP, GAP)), cell)
	return Rect2(origin, cell * Vector2(2, 3) + Vector2(GAP, GAP * 2.0))
