class_name BarHold
extends RefCounted
## A bar is there while its button is held: one thumb holds Train, the other
## taps, the thumb lifts and the whole map is back. The holding finger may also
## slide onto a card and lift there. A quick tap opens the bar for good.

## Lifted sooner than this without a purchase it was a tap.
const QUICK_MSEC := 300
## The hint: so many bars closed this soon after a purchase.
const AFTER_MSEC := 3000
const CLOSES_BEFORE_HINT := 3
const HINTED: Dictionary[StringName, String] = {&"train": "Train", &"build": "Build"}
const HINT_SECONDS := 5.0
## So long after the last purchase: a quick next tap must not reach the map.
const DONE_MSEC := 1500
const NO_PURCHASE: Array[StringName] = [&"train:meet"]
## These leave by themselves when a tap has opened them: so many seconds after
## the last touch, sooner when that touch bought something.
const LEAVES: Array[StringName] = [&"build", &"upgrades"]
const LEAVE_SECONDS := 8.0
const LEAVE_BOUGHT_SECONDS := 4.0

var _deck: ControlDeck
## The bar whose button is down, or &"".
var _bar: StringName = &""
var _since: int = 0
var _was_open: bool = false
var _used: bool = false
## The button has lifted: the bar goes as soon as nobody uses it any more.
var _leaving: StringName = &""
## The card under the holding finger.
var _under: DeckCard
## Where the card under the finger went away. The one that came in its place is
## not his until he moves.
var _lost_at := Vector2.INF
## An open bar that goes by itself once nobody buys there any more.
var _done_with: StringName = &""
var _bought_at: int = -AFTER_MSEC
var _closed: int = 0
var _rested: float = 0.0
var _rests_for: float = LEAVE_SECONDS


func _init(deck: ControlDeck) -> void:
	_deck = deck


## What the button's finger does: down, slide, lift, drag_cancel.
func follow(bar: StringName, args: Dictionary) -> void:
	match args["kind"]:
		&"down":
			_begin(bar)
		&"slide":
			if bar == _bar:
				_slide(args["position"])
		&"lift":
			if bar == _bar:
				_slide(args["position"])
				_finish(args["position"])
		&"drag_cancel":
			if bar == _bar:
				_let_go(false)
				_bar = &""
				if not _was_open or _used:
					_leaving = bar


## A card of the open bar was used, by any finger.
func note_use(card: DeckCard, kind: StringName) -> void:
	var buys: bool = card.look not in [DeckCard.Look.GREY, DeckCard.Look.EMPTY] and card.missing.is_empty()
	_rested = 0.0
	_rests_for = LEAVE_BOUGHT_SECONDS if buys and kind in [&"tap", &"repeat", &"drop"] else LEAVE_SECONDS
	if kind not in [&"tap", &"repeat", &"confirm", &"drop"]:
		return
	if _bar != &"":
		_used = true
	if card.id not in NO_PURCHASE:
		_bought_at = Time.get_ticks_msec()


## The player closed the bar himself, with X or its button.
func note_closed(bar: StringName) -> void:
	if not HINTED.has(bar) or _closed < 0 or Time.get_ticks_msec() - _bought_at > AFTER_MSEC or not GameManager.hold_shortcuts_enabled:
		return
	_closed += 1
	if _closed == CLOSES_BEFORE_HINT and GameManager.hold_hints_left > 0:
		GameManager.hold_hints_left -= 1
		GameManager.save_preferences()
		_deck.say("Hold %s: it closes when you let go." % HINTED[bar], HINT_SECONDS)


func note_opened() -> void:
	_rested = 0.0
	_rests_for = LEAVE_SECONDS


func is_holding() -> bool:
	return _bar != &""


## Time passes on an open bar, but not in a pause.
func rest(seconds: float) -> void:
	if _deck.bar_name not in LEAVES or _bar != &"" or (_deck.panel(_deck.bar_name) as DeckBar).is_in_use():
		_rested = 0.0
		return
	_rested += seconds
	if _rested >= _rests_for:
		_deck.close_bar(true)


func close_after_use(bar: StringName) -> void:
	if _deck.bar_name == bar and _bar == &"":
		_done_with = bar


func tick() -> void:
	if _done_with != &"" and (_deck.bar_name != _done_with or _bar != &""):
		_done_with = &""
	elif _done_with != &"" and Time.get_ticks_msec() - _bought_at >= DONE_MSEC and not (_deck.panel(_done_with) as DeckBar).is_in_use():
		_deck.close_bar(true)
		_done_with = &""
	if _leaving == &"":
		return
	if _deck.bar_name != _leaving:
		_leaving = &""
	elif not (_deck.panel(_leaving) as DeckBar).is_in_use():
		_deck.close_bar(true)
		_leaving = &""


func _begin(bar: StringName) -> void:
	_let_go(false)
	_lost_at = Vector2.INF
	_leaving = &""
	_since = Time.get_ticks_msec()
	_used = false
	_was_open = _deck.bar_name == bar and _deck.closes_by_button()
	_bar = bar
	if _deck.bar_name != bar:
		_deck.open_by_button(bar, true)


func _slide(point: Vector2) -> void:
	var card: DeckCard = null
	if _deck.bar_name == _bar:
		card = (_deck.panel(_bar) as DeckBar).card_at(point)
	if card == _under and card != null and card.is_lent():
		card.slide_lent(point)
		return
	if _under != null and not _under.is_lent():
		_lost_at = point
	_let_go(false)
	if _lost_at.is_finite() and point.distance_to(_lost_at) <= DeckCard.SLIDE:
		return
	_lost_at = Vector2.INF
	if card != null and card.lend(point):
		_under = card


func _finish(point: Vector2) -> void:
	var bar: StringName = _bar
	_let_go(true)
	_bar = &""
	if _deck.bar_name != bar:
		return
	if _used or Time.get_ticks_msec() - _since >= QUICK_MSEC:
		if _used:
			_closed = -1  # He knows it.
		_leaving = bar
		tick()
	elif _was_open == _deck.card(_deck.opener_of(bar)).get_global_rect().grow(DeckCard.REACH).has_point(point):
		# A tap on the button of an open bar, or a swipe from it that was no tap.
		_deck.close_by_hand()


func _let_go(lifts: bool) -> void:
	var card: DeckCard = _under
	_under = null
	if card != null:
		card.end_loan(lifts)
