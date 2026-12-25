class_name NoticeRules
extends RefCounted
## What the match has to say, sorted: news for the notice row, a short answer
## for the line above the bar, or nothing. It also decides which news is on
## the screen now. It knows no nodes, only texts and the time.
## ASIDE is the line too, but it waits a moment until that is free: nobody asked
## for it, and it never wipes the answer to a touch.

enum To { LANE, LINE, ASIDE, DROP }

## Smaller is more important. The raid and the bell have places of their own
## and always come first.
const WARNING := 2
const SACRED := 3
## Your own soldier with a name, your new age, and a Town Center. They do not wait for
## the end of a fight.
const FALL := 4
const FIGHT := 5
const AGE := 6
const OTHER := 7
const PLAN := 8

const THEY_HOLD := "They hold the Sacred Site"
const QUIET_MSEC := 20000
## How long one piece of news is on the screen. The horn sounds about ten
## seconds before the army can be seen.
const SHOW_MSEC := 5000
const WARNING_MSEC := 8000
## How long it may wait for room. The fight you watch does not count for a new
## age, research, the end of another fight and the plan of the rival.
const WAIT_MSEC: Dictionary[int, int] = {WARNING: 8000, SACRED: 12000, FALL: 20000, FIGHT: 12000, AGE: 20000, OTHER: 10000, PLAN: 20000}

## Older than this, a fight, a loss or research is no news any more.
const OLDEST_MSEC := 15000

## The picture is the stock the text ends with.
const LAST_WORD := "last word"
## [how the old text begins ("*" in front: a part of it), where it goes, the
## new text ("" keeps it, "%" is the rest of the old one), rank, picture].
## The first row that fits counts. A text without a row goes to the line.
const TABLE: Array[Array] = [
	["War horn from the", To.LANE, "", WARNING, "attack"],
	["* last charge", To.LANE, "", WARNING, "attack"],
	["* To the Sacred Site", To.LANE, "", WARNING, "sacred"],
	# What a fight came to, only from FightReport. A tap looks there.
	["You lost ", To.LANE, "", FIGHT, "army"],
	["Raid: ", To.LANE, "", FIGHT, "army"],
	["Your Scout fell", To.LANE, "", AGE, "view"],
	["Enemies at your Scout", To.LANE, "", OTHER, "view"],
	# While another one stands. A tap on theirs looks at the next one you know.
	["Their Town Center fell", To.LANE, "", FALL, "attack"],
	["Your Town Center fell", To.LANE, "", FALL, "attack"],
	# Soldiers with a name, only from Heroes. A tap looks there.
	["* fell. ", To.LANE, "", FALL, "view"],
	["You beat ", To.LANE, "", AGE, "view"],
	["* kills", To.LANE, "", AGE, "view"],
	["Rival: ", To.LANE, "", OTHER, "info"],
	# Before it opens it pays gold, and no clock runs.
	["Sacred claimed for gold", To.LANE, "You took the Sacred Site. It is not open yet", SACRED, "sacred"],
	["Enemy claimed Sacred for gold", To.LANE, "They took the Sacred Site. It is not open yet", SACRED, "sacred"],
	["Sacred claimed", To.LANE, "You hold the Sacred Site", SACRED, "sacred"],
	["Sacred Site secured", To.LANE, "You hold the Sacred Site", SACRED, "sacred"],
	["Enemy claimed Sacred", To.LANE, THEY_HOLD, SACRED, "sacred"],
	["Enemy holds Sacred", To.LANE, THEY_HOLD, SACRED, "sacred"],
	["Sacred Site neutralized", To.LANE, "Nobody holds the Sacred Site", SACRED, "sacred"],
	["Sacred Site empty", To.LANE, "Nobody is in the ring. Its clock runs back", SACRED, "sacred"],
	["Sacred victory", To.LANE, "You win in a minute", SACRED, "sacred"],
	["Enemy near Sacred victory", To.LANE, "They win in a minute", SACRED, "sacred"],
	["Sacred Site opens", To.LANE, "", SACRED, "sacred"],
	["Research complete: ", To.LANE, "% is ready", AGE, "research"],
	["Lost: ", To.LANE, "% lost", AGE, "attack"],
	["* shrine full. ", To.LANE, "", OTHER, LAST_WORD],
	["Shrine: +", To.LANE, "", OTHER, LAST_WORD],
	["Shrine taken", To.LANE, "Shrine taken", OTHER, "gold"],
	["Rival took a shrine", To.LANE, "They took a shrine", OTHER, "gold"],
	["A boar killed", To.LANE, "A boar killed a villager", OTHER, "food"],
	["A rival scout stole", To.LANE, "They stole your sheep", OTHER, "food"],
	["Sheep stolen", To.LANE, "You stole a sheep", OTHER, "food"],
	["Sheep found", To.LANE, "", OTHER, "food"],
	["Boar is dangerous", To.LANE, "Boar attack", OTHER, "food"],
	["* sheep walks home", To.ASIDE],
	["* sheep walk home", To.ASIDE],
	["Boar felled", To.ASIDE],
	# The bell card says it.
	["* back to work", To.LINE, "They go back to work"],
	# The ceremony, the card itself or the unit on the map shows these.
	["Waypoint added", To.DROP],
	["Command mode", To.DROP],
	["Town Bell active", To.LINE, "Tap Back to work first"],
	["Town bell", To.LINE, "Villagers run inside"],
	["All clear", To.LINE, "They go back to work"],
	# Lessons of the old buttons, and those too long for the line.
	["Maximum population", To.LINE, "This match allows no more people"],
]

## Their second sentence stands small under the first.
const TWO_LINES: Array[String] = ["Their Town Center fell", "Your Town Center fell", "* To the Sacred Site", "You lost ", "Raid: ", "* shrine full. ", "Your Scout fell", "Rival: ", "Sacred claimed for gold", "Enemy claimed Sacred for gold", "Sacred Site opens", "* fell. ", "You beat ", "Sheep found", "* last charge"]
## A tap on these looks at the place; on the Scout it trains the next one.
const PLACES: Array[String] = ["Their Town Center fell", "You lost ", "Your Scout fell", "* fell. ", "Raid: ", "You beat ", "* kills", "Enemies at your Scout", "* shrine full. ", "Shrine: +", "Rival took a shrine", "* To the Sacred Site", "* last charge"]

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
			note = words.split(". ", true, 1)[1].trim_suffix(".") if ". " in words else ""
			words = words.get_slice(". ", 0).trim_suffix(".")
		var icon: String = row[4] if row.size() > 4 else ""
		if icon == LAST_WORD:
			icon = text.get_slice(" ", text.get_slice_count(" ") - 1)
		if row[1] == To.ASIDE:
			words = _ended(words)
		return {"to": row[1], "place": pattern in PLACES, "text": words, "note": note, "rank": row[3] if row.size() > 3 else OTHER, "icon": icon}
	return {"to": To.LINE, "place": false, "text": _ended(plain(text)), "note": "", "rank": OTHER, "icon": ""}


## Two sentences in a row both end like sentences.
static func _ended(line: String) -> String:
	return line + "." if ". " in line and not line.right(1) in [".", "!", "?"] else line


## Old texts join their parts with dots and end in "tap to view". In the line
## nothing can be tapped.
static func plain(text: String) -> String:
	var parts: PackedStringArray = []
	for part: String in text.split(" · "):
		if not part.to_lower().begins_with("tap"):
			parts.append(part.left(1).to_upper() + part.substr(1))
	return ". ".join(parts)


func offer(text: String, icon: String, rank: int, note: String = "", action: Callable = Callable()) -> void:
	# Two fights can end alike, and both are news. So can two towns.
	var key: String = "%s %d" % [text, _now] if rank == FIGHT else "%s %s" % [text, note] if rank == FALL else text
	# The site has one state: what was said about it before is no longer true.
	if rank == SACRED:
		_news = _news.filter(func(entry: Dictionary) -> bool: return entry["rank"] != SACRED or entry["key"] == key)
	for entry: Dictionary in _news:
		if entry["key"] == key:
			return
	if not is_rested(key):
		return
	_news.append({"key": key, "text": text, "note": note, "action": action, "icon": icon, "rank": rank, "came": _now, "born": _now, "shown": 0})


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
## you watch a fight only warnings, Sacred news and your fallen appear; the
## rest waits. `free`: the places that news may have, the first one first. Each entry
## keeps its "place" until it ends, and it ends when something greater takes that.
func advance(msec: int, fighting: bool, free: Array[int]) -> Array[Dictionary]:
	_now += msec
	for entry: Dictionary in _on_screen:
		entry["shown"] += msec
		_seen[entry["key"]] = _now
	if fighting:
		for entry: Dictionary in _news:
			if entry["rank"] in [FALL, FIGHT, AGE, PLAN]:
				entry["came"] += msec
	_news = _news.filter(func(entry: Dictionary) -> bool:
		if entry["shown"] >= (WARNING_MSEC if entry["rank"] == WARNING else SHOW_MSEC):
			return false
		if entry not in _on_screen and entry["rank"] in [FIGHT, AGE] and _now - int(entry["born"]) > OLDEST_MSEC:
			return false
		return entry["place"] in free if entry in _on_screen else _now - int(entry["came"]) <= WAIT_MSEC[entry["rank"]])
	var ready: Array[Dictionary] = _news.filter(func(entry: Dictionary) -> bool: return not fighting or entry["rank"] <= FALL)
	var order: Array[Dictionary] = _news.duplicate()
	ready.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["rank"] < b["rank"] if a["rank"] != b["rank"] else order.find(a) < order.find(b))
	var left: Array[int] = free.duplicate()
	var stays: Array[Dictionary] = _on_screen.filter(func(entry: Dictionary) -> bool: return entry in ready)
	for entry: Dictionary in stays:
		left.erase(entry["place"])
	for entry: Dictionary in ready:
		if entry not in stays and not left.is_empty():
			entry["place"] = left.pop_front()
			stays.append(entry)
	_on_screen = ready.filter(func(entry: Dictionary) -> bool: return entry in stays)
	return _on_screen
