class_name NoticeLane
extends DeckPanel
## The row under the town strip: at most two notices. While the rival offers
## to give up, his button (OfferCard) stands first. A raid stands on the left
## and the bell under it at the edge (on a low phone right of it), always in the
## same places. Both are buttons.
## News takes its touch too, or a tap on it would be an order for the ground
## behind it. Where it has a place to show (a fight, a site) a tap leads there.
## After a tap on the raid its card leads back for a while.
## Nothing slides: news stands where it came up until it ends.

const MAX_WIDTH := 260.0
## The left place, when both are taken.
const FIRST_WIDTH := 178.0
## Two that are narrower than this say too little: then there is one.
const SHORT_WIDTH := 150.0
const TEXT_SIZE := 19
const NOTE_SIZE := 14
const BACK_WORD := "Back"
const ICON_ROOM := 37.0
const PADDING := 10.0
## A card that goes still catches the tap that was meant for it.
const LEAVE_MSEC := 300
## News that goes or gives its place to other news answers for so long as what
## the finger saw.
const ANSWERS_MSEC := 500

## So long after a raid no news comes up in its place: a thumb may still mean the raid.
const RAID_KEEPS_MSEC := 1500

const RAID := &"field:raid"
const BELL := &"field:bell"
const NEWS: Array[StringName] = [&"news:first", &"news:second"]
const BELL_WORDS: Dictionary[String, Array] = {
	"hide": ["Hide", "villagers", preload("res://assets/ui/icons/bell.svg")],
	"work": ["Back", "to work", preload("res://assets/ui/icons/repair.svg")],
}

## Bell card in a building's bar -> what happens to the villagers.
const BELL_SIGN: Dictionary[bool, Texture2D] = {false: preload("res://assets/ui/icons/garrison.svg"), true: preload("res://assets/ui/icons/repair.svg")}
## A card of pictures: wide enough for a thumb and a number.
const SIGN_ROOM := 78.0
const BRIEF_ROOM := 5.0

var _first: Rect2
var _second: Rect2
var _whole: Rect2
## Empty when there is no room under the row.
var _bell: Rect2
var _goes: Dictionary[StringName, int] = {}
## News card -> the entry of NoticeRules it shows.
var _told: Dictionary[StringName, Dictionary] = {}
## News card -> what stood there before: {"entry", "until", "held"}.
var _before: Dictionary[StringName, Dictionary] = {}
## A raid goes on, in view or not: its place is not for news.
var _raided: bool = false
var _raid_until: int = 0
## The button of the white flag has the first place.
var _offered: bool = false
## What the bell card did last: a key of BELL_WORDS.
var _rings: String = ""
## That button has just come or gone and moved the row: the news in it ends.
var _is_moved: bool = false


func build() -> void:
	add_card(RAID, {"layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon("attack"), "look": DeckCard.Look.ALARM})
	add_card(BELL, {"layout": DeckCard.Layout.WIDE, "plain_icon": true, "loud": true})
	for id: StringName in NEWS:
		add_card(id, {"layout": DeckCard.Layout.WIDE})
	for card: DeckCard in cards.values():
		card.hide()


func layout(geo: Dictionary) -> void:
	_whole = geo["notices"]
	_bell = geo["bell"]
	if _offered:
		_whole = _whole.grow_individual(-(geo["offer"] as Rect2).size.x - DeckGeometry.GAP, 0, 0, 0)
	place(_whole)
	_first = Rect2(_whole.position, Vector2(minf(FIRST_WIDTH, (_whole.size.x - DeckGeometry.GAP) * 0.5), _whole.size.y))
	var left: float = _first.end.x + DeckGeometry.GAP
	_second = Rect2(left, _whole.position.y, minf(MAX_WIDTH, _whole.end.x - left), _whole.size.y)
	for id: StringName in cards:
		if cards[id].visible:
			_fit(id)


func refresh(snapshot: Dictionary) -> void:
	var field: Dictionary = snapshot.get("field", {})
	_is_moved = _offered != (field.get("offer", "") != "")
	if _is_moved:
		_offered = not _offered
		layout(deck.geometry)
	var raid: Dictionary = field.get("raid", {})
	var back: Dictionary = field.get("back", {})
	if not back.is_empty():
		cards[RAID].look = DeckCard.Look.NORMAL
		cards[RAID].icon = CommandIcons.get_icon("back")
		_picture(RAID, CardPictures.of_words(back["note"]), _number_in(back["note"]))
		_words(RAID, BACK_WORD, back["note"] if _is_short(RAID) else "", back["note"])
		cards[RAID].tooltip_text = "Back to where you were"
	elif not raid.is_empty():
		if cards[RAID].visible and cards[RAID].caption == BACK_WORD:
			cards[RAID].ignore_presses(DeckCard.TURN_MSEC)
		cards[RAID].look = DeckCard.Look.ALARM
		cards[RAID].icon = CommandIcons.get_icon("attack")
		_picture(RAID, CardPictures.of_words(raid["where"]), _number_in(raid["count"]))
		_words(RAID, raid["count"], raid["where"], raid.get("also", ""))
		cards[RAID].tooltip_text = "Show it and pick the soldiers there"
	_show(RAID, not raid.is_empty() or not back.is_empty())
	var bell: String = field.get("bell", "")
	if bell != "":
		if cards[BELL].visible and _rings != bell:
			# In the same place the opposite: a thumb on its way meant the one before.
			cards[BELL].ignore_presses(ControlDeck.LEAVE_MSEC)
		_rings = bell
		var words: Array = BELL_WORDS[bell]
		cards[BELL].icon = words[2]
		_picture(BELL, CardPictures.man(UnitData.UnitType.VILLAGER), "")
		_words(BELL, words[0], words[1])
		cards[BELL].look = DeckCard.Look.GOLD if field.get("bell_now", true) else DeckCard.Look.NORMAL
	_show(BELL, bell != "")
	if cards[RAID].visible:
		_raid_until = Time.get_ticks_msec() + RAID_KEEPS_MSEC
	_raided = bell == "hide"
	var news: Array = field.get("news", [])
	var free: Array[int] = places()
	var here: Dictionary[StringName, Dictionary] = {}
	for index: int in news.size():
		var place: int = news[index].get("place", free[index] if index < free.size() else -1)
		if place in free:
			here[NEWS[place]] = news[index]
	for id: StringName in NEWS:
		if _before.has(id):
			_before[id]["held"] = _before[id]["held"] and cards[id].is_held()
		if not here.has(id):
			if NEWS.find(id) in free:
				_show(id, false)
			else:
				cards[id].hide()
		else:
			var entry: Dictionary = here[id]
			if cards[id].visible and _told.get(id, {}).get("key", "") != entry.get("key", ""):
				# The tap on its way is meant for the news before.
				if not _answers_for_before(id):
					_before[id] = {"entry": _told[id], "until": Time.get_ticks_msec() + ANSWERS_MSEC, "held": cards[id].is_held()}
			elif not _answers_for_before(id):
				_before.erase(id)
			_show(id, true)
			cards[id].caption = entry["text"]
			cards[id].icon = CommandIcons.get_icon(entry["icon"])
			cards[id].note = entry.get("note", "")
			cards[id].accessibility_name = "%s %s" % [entry["text"], cards[id].note]
			_told[id] = entry
	for id: StringName in NEWS:
		if cards[id].visible:
			_fit(id)


## What a tap on this news does.
func act(id: StringName) -> void:
	var entry: Dictionary = _before[id]["entry"] if _answers_for_before(id) else _told.get(id, {})
	_before.erase(id)
	var action: Callable = entry.get("action", Callable())
	if action.is_valid():
		action.call()


func _answers_for_before(id: StringName) -> bool:
	return _before.has(id) and (Time.get_ticks_msec() < _before[id]["until"] or _before[id]["held"])


## Where news may stand, as indices of NEWS. `raid` and `bell` are about to come.
func places(raid: bool = false, bell: bool = false) -> Array[int]:
	return free_places(raid or Time.get_ticks_msec() < _raid_until or _raided, bell or cards[BELL].visible)


func free_places(raid: bool, bell: bool) -> Array[int]:
	var free: Array[int] = []
	if _is_moved or _is_narrow() and (raid or bell):
		return free
	if not raid:
		free.append(0)
	if not bell and not _is_narrow():
		free.append(1)
	return free


## The words of this card stand on two short lines.
func _is_short(id: StringName) -> bool:
	return _is_narrow() and not (id == BELL and _bell.has_area())


func _is_narrow() -> bool:
	return _first.size.x < SHORT_WIDTH


## Then the words are only spoken. Null: they are written.
func _picture(id: StringName, sign: Texture2D, brief: String) -> void:
	cards[id].sign = sign
	cards[id].brief = brief


static func _number_in(text: String) -> String:
	for word: String in text.split(" "):
		if word.is_valid_int():
			return word
	return ""


## One line where there is room (`more` goes small below it), else two short
## ones without a picture.
func _words(id: StringName, head: String, tail: String, more: String = "") -> void:
	var card: DeckCard = cards[id]
	card.caption = head if _is_short(id) or tail == "" else "%s %s" % [head, tail]
	card.note = tail if _is_short(id) else more
	card.accessibility_name = "%s %s %s" % [head, tail, more]
	_fit(id)


func _fit(id: StringName) -> void:
	var card: DeckCard = cards[id]
	var area: Rect2 = _first if id in [RAID, NEWS[0]] else _bell if id == BELL and _bell.has_area() else _second
	if id == NEWS[0] and not cards[NEWS[1]].visible and not cards[BELL].visible:
		area.size.x = minf(MAX_WIDTH, _whole.size.x)
	if card.sign != null:
		area.size.x = minf(area.size.x, SIGN_ROOM + (DeckCard._text_width(card.brief, TEXT_SIZE) + BRIEF_ROOM if card.brief != "" else 0.0))
	elif _is_short(id):
		if id in [RAID, BELL]:
			card.icon = null
	else:
		var width: float = DeckCard.FACE.get_string_size(card.caption, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x
		if id == RAID and card.caption == BACK_WORD:
			width = maxf(width, DeckCard.FACE.get_string_size(card.note, HORIZONTAL_ALIGNMENT_LEFT, -1, NOTE_SIZE).x)
		area.size.x = minf(area.size.x, ceilf(width) + ICON_ROOM + PADDING)
	card.place(area)


func _show(id: StringName, wanted: bool) -> void:
	var card: DeckCard = cards[id]
	var now: int = Time.get_ticks_msec()
	if wanted:
		card.show()
		card.inert = false
		_goes.erase(id)
	elif card.visible:
		if not _goes.has(id):
			_goes[id] = now
			# A tap that comes too late for a raid is told so, news still leads there.
			card.inert = id not in NEWS and (id != RAID or card.caption == BACK_WORD)
		elif now - _goes[id] >= (ANSWERS_MSEC if id in NEWS else LEAVE_MSEC) and not (id in NEWS and card.is_held()):
			_goes.erase(id)
			# News has answered long enough: its place is the map's again sooner.
			card.inert = true
			card.hide()
