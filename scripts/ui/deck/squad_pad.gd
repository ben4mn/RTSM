class_name SquadPad
extends DeckPanel
## The left thumb: who fights. Orders go to `army:*`. Shown only while soldiers
## are picked. Save hurt and Half on top, the four types below, Run home and Charge apart.

const TYPES: Dictionary[StringName, Array] = {
	&"army:archer": ["squad_archer", UnitData.UnitType.ARCHER, "Archers"],
	&"army:cavalry": ["squad_cavalry", UnitData.UnitType.CAVALRY, "Horsemen"],
	&"army:infantry": ["squad_infantry", UnitData.UnitType.INFANTRY, "Warriors"],
	&"army:siege": ["squad_siege", UnitData.UnitType.SIEGE, "Siege"],
}
const FADE_SECONDS := 0.12
const APPEAR_GUARD_MSEC := 100
const RUN_MSEC := 300
const HOME_MSEC := 250
## Save hurt goes away under the thumb that tapped it. Its place still takes
## touches this long, so that a double tap sends nobody to the edge of the map.
const HURT_LINGER_MSEC := 600

var _up: bool = false
var _fade: Tween
var _hurt_until: int = 0


func build() -> void:
	add_card(&"army:hurt", {"caption": "Save hurt", "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon("hurt"), "badge_warn": true,
		"accessibility_name": "Send hurt soldiers home to heal", "tooltip_text": "Hurt soldiers run home and heal"})
	add_card(&"army:half", {"caption": "Half", "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon("half"), "on_down": true,
		"accessibility_name": "Keep half of the soldiers", "tooltip_text": "Keep half. Again for the other half"})
	for id: StringName in TYPES:
		add_card(id, {"caption": TYPES[id][2], "layout": DeckCard.Layout.PAD, "on_down": true, "draggable": true,
			"hold": DeckCard.Hold.ONCE, "hold_msec": RUN_MSEC, "held_caption": "Run", "visible": false,
			"accessibility_name": "Pick " + TYPES[id][2], "tooltip_text": "Pick them. Drag them to a place. Hold to run"})
	add_card(&"army:home", {"caption": "Run home", "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon("run_home"), "note": "hold",
		"hold": DeckCard.Hold.CONFIRM, "hold_msec": HOME_MSEC,
		"accessibility_name": "Hold to run home", "tooltip_text": "Hold: everyone picked runs to the nearest safe town"})
	# Never gold: when to charge is the player's own idea.
	add_card(&"army:charge", {"caption": "Charge", "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon("charge"), "visible": false,
		"accessibility_name": "Charge the nearest enemies", "tooltip_text": "Rested Chevaliers strike hard once, then rest"})
	hide()


func layout(geo: Dictionary) -> void:
	place((geo["squad"] as Rect2).merge(geo["run_home"]).merge(geo["charge"]))
	cards[&"army:hurt"].place(geo["squad_hurt"])
	cards[&"army:half"].place(geo["squad_half"])
	cards[&"army:home"].place(geo["run_home"])
	cards[&"army:charge"].place(geo["charge"])
	for id: StringName in TYPES:
		cards[id].place(geo[TYPES[id][0]])
		cards[id].drag_from = (geo["squad"] as Rect2).grow(TOUCH_MARGIN)


func refresh(snapshot: Dictionary) -> void:
	var picked: bool = int((snapshot.get("selection", {}) as Dictionary).get("fighters", 0)) > 0 and snapshot.has("army")
	if picked != _up:
		_show_pad(picked)
	if not _up:
		return
	var army: Dictionary = snapshot["army"]
	for id: StringName in TYPES:
		_refresh_type(cards[id], army["types"][TYPES[id][1]], TYPES[id][1])
	var half: DeckCard = cards[&"army:half"]
	half.badge = str(army["half"])
	half.inert = army["half"] == 0
	var hurt: DeckCard = cards[&"army:hurt"]
	var now: int = Time.get_ticks_msec()
	if army["hurt"] > 0:
		_hurt_until = now + HURT_LINGER_MSEC
	hurt.visible = now < _hurt_until
	# Not inert: a bar that has just turned red is saved before the next refresh.
	hurt.look = DeckCard.Look.GREY if army["hurt"] == 0 else DeckCard.Look.NORMAL
	var charge: DeckCard = cards[&"army:charge"]
	var rested: float = army.get("charge", -1.0)
	charge.visible = rested >= 0.0
	charge.ring = rested if rested < 1.0 else -1.0
	charge.look = DeckCard.Look.GREY if rested < 1.0 else DeckCard.Look.NORMAL
	hurt.badge = str(army["hurt"]) if army["hurt"] > 0 else ""


func is_up() -> bool:
	return _up


## While it fades out its places already belong to the map.
func _has_point(point: Vector2) -> bool:
	return _up and super(point)


func get_bounds() -> Array[Rect2]:
	var none: Array[Rect2] = []
	return super() if _up else none


func _refresh_type(card: DeckCard, numbers: Dictionary, type: int) -> void:
	if numbers["have"] > 0 and not card.visible:
		card.icon = _picture(type)
		card.show()
	var in_hand: bool = numbers["picked"] > 0
	card.badge = str(numbers["picked"] if in_hand else numbers["would"])
	card.look = DeckCard.Look.PICKED if in_hand else DeckCard.Look.UNPICKED
	# Dead or gone: the tile stays, so nothing moves under the thumb.
	card.inert = numbers["have"] == 0


func _show_pad(up: bool) -> void:
	_up = up
	if _fade != null:
		_fade.kill()
	if up:
		if not visible:
			modulate.a = 0.0
			_hurt_until = 0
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
