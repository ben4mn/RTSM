class_name SquadPad
extends DeckPanel
## The left thumb: who fights. Orders go to `army:*`. The four types stand there
## for the rest of the match once you own soldiers of two kinds; before that only
## while soldiers are picked. Save hurt above them while somebody in view is
## badly hurt, and as long as soldiers are picked once it was there.

const TYPES: Dictionary[StringName, Array] = {
	&"army:archer": ["squad_archer", UnitData.UnitType.ARCHER, "Archers"],
	&"army:cavalry": ["squad_cavalry", UnitData.UnitType.CAVALRY, "Riders"],
	&"army:infantry": ["squad_infantry", UnitData.UnitType.INFANTRY, "Warriors"],
	&"army:siege": ["squad_siege", UnitData.UnitType.SIEGE, "Siege"],
}
const FADE_SECONDS := 0.12
const APPEAR_GUARD_MSEC := 100
## Without anybody picked Save hurt stays this long after the last hurt one.
const HURT_LINGERS_MSEC := 2000
## Farther than any notch or home bar.
const BEYOND := 120.0
const EYE := Vector2(5, 4)

var _up: bool = false
## Two kinds of soldiers were there: the types stay.
var _kept: bool = false
var _hurt_until: int = 0
var _fade: Tween


## A thumb that slips off a button inside its pad, or down over the edge of the
## screen, must not send anybody to that spot.
static func out_to_the_edge(pad: Rect2, side: float) -> Rect2:
	var rect: Rect2 = pad.grow(TOUCH_MARGIN)
	return rect.expand(rect.end + Vector2(0, BEYOND)).expand(rect.get_center() + Vector2(side * (rect.size.x * 0.5 + BEYOND), 0))


func build() -> void:
	add_card(&"army:hurt", {"caption": "Save hurt", "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon("hurt"), "badge_warn": true,
		"accessibility_name": "Send hurt soldiers home to heal", "tooltip_text": "Hurt soldiers run home and heal"})
	for id: StringName in TYPES:
		add_card(id, {"caption": TYPES[id][2], "layout": DeckCard.Layout.PAD, "on_down": true, "draggable": true,
			"visible": false,
			"accessibility_name": "Pick " + TYPES[id][2], "tooltip_text": "Pick them. Drag them to a place. Pull down: they fall back"}).pull = PullRules.new()
		cards[id].draw_extra = draw_eye.bind(false)
	hide()


func layout(geo: Dictionary) -> void:
	place(geo["squad"])
	cards[&"army:hurt"].place(geo["squad_hurt"])
	for id: StringName in TYPES:
		cards[id].place(geo[TYPES[id][0]])
		cards[id].drag_from = out_to_the_edge(geo["squad"], -1.0)


func refresh(snapshot: Dictionary) -> void:
	var army: Dictionary = snapshot.get("army", {})
	var picked: bool = not army.is_empty() and int((snapshot.get("selection", {}) as Dictionary).get("fighters", 0)) > 0
	var kinds: int = 0
	for id: StringName in TYPES:
		kinds += int(not army.is_empty() and army["types"][TYPES[id][1]]["have"] > 0)
	_kept = _kept or kinds > 1
	var now: int = Time.get_ticks_msec()
	if army.get("hurt", 0) > 0:
		_hurt_until = now + HURT_LINGERS_MSEC
	var up: bool = not army.is_empty() and (picked or _kept or now < _hurt_until)
	if up != _up:
		_show_pad(up)
	if not _up:
		return
	for id: StringName in TYPES:
		_refresh_type(cards[id], army["types"][TYPES[id][1]], TYPES[id][1], picked or _kept, army.get("eye", &"") == id)
	var hurt: DeckCard = cards[&"army:hurt"]
	# Once there it stays as long as soldiers are picked: the hurt come and go every
	# second in a fight, and a late thumb must not send an order to the edge of the map.
	var wanted: bool = army["hurt"] > 0 or (hurt.visible and (picked or now < _hurt_until))
	if wanted and not hurt.visible:
		hurt.ignore_presses(APPEAR_GUARD_MSEC)
	hurt.visible = wanted
	# Not inert: a bar that has just turned red is saved before the next refresh.
	hurt.look = DeckCard.Look.GREY if army["hurt"] == 0 else DeckCard.Look.NORMAL
	# Riders rest after a charge: the ring fills until they can again.
	var rested: float = army.get("charge", -1.0)
	cards[&"army:cavalry"].ring = rested if rested < 1.0 else -1.0
	hurt.badge = str(army["hurt"]) if army["hurt"] > 0 else ""


## "20" when a tap takes all 20, "6/20" when it takes the 6 in view.
static func share(taken: int, all: int) -> String:
	return str(all) if taken == all else "%d/%d" % [taken, all]


## The men this button picked are out of view: a tap on it leads to them.
static func set_eye(card: DeckCard, on: bool) -> void:
	if card.draw_extra.get_bound_arguments() != [on]:
		card.draw_extra = draw_eye.bind(on)
		card.queue_redraw()


static func draw_eye(card: DeckCard, on: bool) -> void:
	if on:
		card.draw_circle(EYE, 9.0, KingdomTheme.INK, true, -1.0, true)
		card.draw_texture_rect(CommandIcons.get_icon("view"), Rect2(EYE - Vector2.ONE * 7.0, Vector2.ONE * 14.0), false, KingdomTheme.PARCHMENT)


## While it fades out its places already belong to the map.
func _has_point(point: Vector2) -> bool:
	return _up and super(point)


func get_bounds() -> Array[Rect2]:
	var none: Array[Rect2] = []
	return super() if _up else none


func _refresh_type(card: DeckCard, numbers: Dictionary, type: int, up: bool, sees: bool) -> void:
	if numbers["have"] > 0 and card.icon == null:
		card.icon = _picture(type)
	# Dead or gone: the tile stays, so nothing moves under the thumb.
	card.visible = up and (card.visible or numbers["have"] > 0 or (_kept and card.icon != null))
	card.badge = "" if numbers["have"] == 0 else share(numbers["picked"] if sees else numbers["would"], numbers["have"])
	card.look = DeckCard.Look.GREY if numbers["have"] == 0 else (DeckCard.Look.PICKED if numbers["picked"] > 0 else DeckCard.Look.UNPICKED)
	set_eye(card, sees)
	# With the eye it leads to them when the finger lifts: a drag from it sends
	# them and must not move the view first. Never in the middle of a press, or
	# its own lifting would count as the second tap.
	if not card.is_held():
		card.on_down = not sees


func _show_pad(up: bool) -> void:
	_up = up
	if _fade != null:
		_fade.kill()
	if up:
		if not visible:
			modulate.a = 0.0
			cards[&"army:hurt"].hide()
			for id: StringName in TYPES:
				cards[id].hide()
		show()
		ignore_presses(APPEAR_GUARD_MSEC)
	else:
		cancel_presses()
	if GameManager.reduced_motion:
		modulate.a = 1.0
		visible = up
		return
	_fade = create_tween()
	_fade.set_ignore_time_scale(true)
	_fade.tween_property(self, "modulate:a", 1.0 if up else 0.0, FADE_SECONDS)
	if not up:
		_fade.tween_callback(hide)


static func _picture(type: int) -> Texture2D:
	return load(UnitData.get_unit_icon_path(type, 0))
