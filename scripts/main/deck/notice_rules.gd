class_name NoticeRules
extends RefCounted
## What the match has to say, sorted: news for the notice row, a short answer
## for the line above the bar, or nothing. It also decides which news is on
## the screen now. It knows no nodes, only texts and the time.

enum To { LANE, LINE, DROP }

## Smaller is more important. The raid and the bell have places of their own
## and always come first.
const WARNING := 2
const SACRED := 3
const FIGHT := 4
const AGE := 5
const OTHER := 6

const QUIET_MSEC := 20000
## How long one piece of news is on the screen.
const SHOW_MSEC := 5000
## How long it may wait for room. A new age, research and the end of another
## fight also wait for the end of the one you watch, however long it is.
const WAIT_MSEC: Dictionary[int, int] = {WARNING: 8000, SACRED: 12000, FIGHT: 12000, AGE: 20000, OTHER: 10000}

## [how the old text begins ("*" in front: a part of it), where it goes, the
## new text ("" keeps it, "%" is the rest of the old one), rank, picture].
## The first row that fits counts. A text without a row goes to the line.
const TABLE: Array[Array] = [
	["War horn from the", To.LANE, "", WARNING, "attack"],
	["* a last charge", To.LANE, "", WARNING, "attack"],
	# What a fight came to, only from FightReport. A tap looks there.
	["Fight won: ", To.LANE, "", FIGHT, "army"],
	["* down, ", To.LANE, "", FIGHT, "army"],
	["Rival: ", To.LANE, "", OTHER, "info"],
	["Sacred claimed", To.LANE, "You hold the Sacred Site", SACRED, "sacred"],
	["Sacred Site secured", To.LANE, "You hold the Sacred Site", SACRED, "sacred"],
	["Enemy claimed Sacred", To.LANE, "They hold the Sacred Site", SACRED, "sacred"],
	["Enemy holds Sacred", To.LANE, "They hold the Sacred Site", SACRED, "sacred"],
	["Sacred Site neutralized", To.LANE, "Nobody holds the Sacred Site", SACRED, "sacred"],
	["Sacred victory", To.LANE, "You win in a minute", SACRED, "sacred"],
	["Enemy near Sacred victory", To.LANE, "They win in a minute", SACRED, "sacred"],
	["Sacred Site wakes", To.LANE, "", SACRED, "sacred"],
	["Sacred Site is awake", To.LANE, "", SACRED, "sacred"],
	["Research complete: ", To.LANE, "% is ready", AGE, "research"],
	["You reached the Feudal", To.LANE, "You reached Age II", AGE, "age_up"],
	["You reached the Castle", To.LANE, "You reached Age III", AGE, "age_up"],
	["Enemy reached the Feudal", To.LANE, "They reached Age II", AGE, "age_up"],
	["Enemy reached the Castle", To.LANE, "They reached Age III", AGE, "age_up"],
	["Lost: ", To.LANE, "% lost", AGE, "attack"],
	["First to this shrine", To.LANE, "Shrine taken, +100 wood", OTHER, "gold"],
	["Shrine taken", To.LANE, "Shrine taken", OTHER, "gold"],
	["Rival took a shrine", To.LANE, "They took a shrine", OTHER, "gold"],
	["Gold mine low", To.LANE, "Gold mine nearly empty", OTHER, "gold"],
	["Gold mine empty", To.LANE, "Gold mine empty", OTHER, "gold"],
	["Few trees left", To.LANE, "Few trees left", OTHER, "wood"],
	["Grove cleared", To.LANE, "No trees left here", OTHER, "wood"],
	["A boar killed", To.LANE, "A boar killed a villager", OTHER, "food"],
	["A rival scout stole", To.LANE, "They stole your sheep", OTHER, "food"],
	["Boar is dangerous", To.LANE, "Boar attack", OTHER, "food"],
	["Farm fallow", To.LANE, "A farm lies empty", OTHER, "farm"],
	# The buttons say these: Homes, Idle, Undo, the bell, the Train bar.
	["Housed", To.DROP],
	["* room left", To.DROP],
	["Town Center idle", To.DROP],
	["Back to work", To.DROP],
	["* back to work", To.LINE, "They go back to work"],
	["* placed · undo", To.DROP],
	["Garrison ", To.DROP],
	["* banked, ", To.DROP],
	["Raided?", To.DROP],
	["Repeat ", To.DROP],
	["+1 ", To.DROP],
	# The ceremony, the card itself or the unit on the map shows these.
	["Milestone", To.DROP],
	["* is the final age", To.DROP],
	["Placed: ", To.DROP],
	["Hiding includes", To.DROP],
	["Slide to choose", To.DROP],
	["Holding only", To.DROP],
	["Camp site found", To.DROP],
	["Waypoint added", To.DROP],
	["Tap: move", To.DROP],
	["Command mode", To.DROP],
	["Stance: ", To.DROP],
	["Town Bell active", To.LINE, "Tap Back to work first"],
	["Town bell", To.LINE, "Villagers run inside"],
	["All clear", To.LINE, "They go back to work"],
	["Opening complete", To.LINE, "You know the basics. More lessons are in Pause."],
	["Advancing to Feudal", To.LINE, "On the way to Age II"],
	["Advancing to Castle", To.LINE, "On the way to Age III"],
	# Lessons of the old buttons, and those too long for the line.
	["Every building has research", To.LINE, "Upgrades are behind Age up. Try Loom first."],
	["Villagers repair", To.LINE, "Tap a villager, then a damaged building to repair it"],
	["Hold the central Sacred", To.LINE, "To win, hold the Sacred Site or destroy their Town Center"],
	["Destroy the enemy Town Center to win", To.LINE, "Destroy their Town Center to win"],
	["Maximum population", To.LINE, "This match allows no more people"],
]

## Their second sentence stands small under the first.
const TWO_LINES: Array[String] = ["Fight won: ", "Rival: "]

## {key, text, note, icon, rank, action, came, shown (msec on the screen so far)}
var _news: Array[Dictionary] = []
var _on_screen: Array[Dictionary] = []
## Key -> when it was last on the screen.
var _seen: Dictionary[String, int] = {}
var _now: int = 0


static func sort(text: String) -> Dictionary:
	for row: Array in TABLE:
		var pattern: String = row[0]
		var part: bool = pattern.begins_with("*")
		if part and not text.contains(pattern.substr(1)) or not part and not text.begins_with(pattern):
			continue
		var words: String = row[2] if row.size() > 2 else ""
		words = plain(text) if words.is_empty() else words.replace("%", text.trim_prefix(pattern).trim_suffix("!").get_slice("…", 0))
		var note: String = ""
		if pattern in TWO_LINES:
			note = words.get_slice(". ", 1).trim_suffix(".") if ". " in words else ""
			words = words.get_slice(". ", 0).trim_suffix(".")
		return {"to": row[1], "text": words, "note": note, "rank": row[3] if row.size() > 3 else OTHER, "icon": row[4] if row.size() > 4 else ""}
	return {"to": To.LINE, "text": plain(text), "note": "", "rank": OTHER, "icon": ""}


## Old texts join their parts with dots and end in "tap to view". In the line
## nothing can be tapped.
static func plain(text: String) -> String:
	var parts: PackedStringArray = []
	for part: String in text.split(" · "):
		if not part.to_lower().begins_with("tap"):
			parts.append(part.left(1).to_upper() + part.substr(1))
	return ". ".join(parts)


func offer(text: String, icon: String, rank: int, note: String = "", action: Callable = Callable()) -> void:
	# Two fights can end alike, and both are news.
	var key: String = "%s %d" % [text, _now] if rank == FIGHT else text
	# The site has one state: what was said about it before is no longer true.
	if rank == SACRED:
		_news = _news.filter(func(entry: Dictionary) -> bool: return entry["rank"] != SACRED or entry["key"] == key)
	for entry: Dictionary in _news:
		if entry["key"] == key:
			return
	if not is_rested(key):
		return
	_news.append({"key": key, "text": text, "note": note, "action": action, "icon": icon, "rank": rank, "came": _now, "shown": 0})


## No longer true: it goes at once.
func forget(text: String) -> void:
	_news = _news.filter(func(entry: Dictionary) -> bool: return entry["key"] != text)


## True unless this was on the screen less than 20 s ago.
func is_rested(key: String) -> bool:
	return not _seen.has(key) or _now - _seen[key] >= QUIET_MSEC


## For the raid, which is not in the list: the player looks at it now.
func note_shown(key: String) -> void:
	_seen[key] = _now


## Goes on by `msec` and returns what is on the screen now, best first. While
## you watch a fight only warnings and Sacred news appear; the rest waits.
func advance(msec: int, fighting: bool, room: int) -> Array[Dictionary]:
	_now += msec
	for entry: Dictionary in _on_screen:
		entry["shown"] += msec
		_seen[entry["key"]] = _now
	if fighting:
		for entry: Dictionary in _news:
			if entry["rank"] in [FIGHT, AGE]:
				entry["came"] += msec
	_news = _news.filter(func(entry: Dictionary) -> bool:
		if entry["shown"] >= SHOW_MSEC:
			return false
		return entry in _on_screen or _now - int(entry["came"]) <= WAIT_MSEC[entry["rank"]])
	var ready: Array[Dictionary] = _news.filter(func(entry: Dictionary) -> bool: return not fighting or entry["rank"] <= SACRED)
	var order: Array[Dictionary] = _news.duplicate()
	ready.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["rank"] < b["rank"] if a["rank"] != b["rank"] else order.find(a) < order.find(b))
	_on_screen = ready.slice(0, maxi(0, room))
	return _on_screen
