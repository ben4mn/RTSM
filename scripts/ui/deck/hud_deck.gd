class_name HudDeck
extends RefCounted
## Puts the deck into the HUD and the older widgets out of its way.
## With `pocket/deck_enabled` off nothing here runs and the old interface stands.

const SETTING := "pocket/deck_enabled"
## Reads "0" to run an old-interface test without editing the project.
const OFF_SWITCH := "POCKET_DECK"
## Moved under one hidden parent: the code that still shows and hides them
## cannot bring them back, and nothing unseen can take a touch.
const REPLACED: Array[String] = ["selection_panel", "_command_dock", "_mobile_action_panel", "_advanced_command_panel",
	"_selection_info_button", "_unit_fall_back_button", "_select_half_button", "_worker_undo_button", "_sacred_march", "_placement_status_panel"]


static func is_enabled() -> bool:
	return bool(ProjectSettings.get_setting(SETTING, true)) and OS.get_environment(OFF_SWITCH) != "0"


static func install(hud: CanvasLayer) -> ControlDeck:
	var root: Control = hud.get_node("Root")
	var attic := Control.new()
	attic.name = "ReplacedByDeck"
	attic.set_anchors_preset(Control.PRESET_FULL_RECT)
	attic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	attic.hide()
	root.add_child(attic)
	(hud.get("top_bar") as Control).hide()
	for field: String in REPLACED:
		var widget: Control = hud.get(field)
		if is_instance_valid(widget):
			widget.reparent(attic, false)
	var deck := ControlDeck.new()
	root.add_child(deck)
	return deck


## Runs at the end of every HUD layout.
static func arrange(hud: CanvasLayer, deck: ControlDeck) -> void:
	var geo: Dictionary = deck.geometry
	(hud.get_node("Root/BottomRight") as Control).hide()
	var overview: Control = hud.get("_strategy_overview")
	if is_instance_valid(overview):
		overview.hide()
	_put(hud.get_node("Root/GameControlButtons"), geo["pause"])
	# The square map stands in the diamond's box until the new one draws there.
	var box: Rect2 = geo["minimap"]
	var minimap: Control = hud.get("minimap_bg")
	minimap.visible = not deck.panel(ControlDeck.MINIMAP_AREA).visible
	_put(minimap, Rect2(box.end.x - box.size.y, box.position.y, box.size.y, box.size.y))
	(hud.get("minimap_rect") as TextureRect).expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var sacred: Control = hud.get("_sacred_site_panel")
	if is_instance_valid(sacred):
		_put(sacred, geo["sacred"])
		(hud.get("_sacred_site_button") as Button).icon = null
		var label: Label = hud.get("_sacred_site_label")
		label.offset_left = 2.0
		label.offset_right = -2.0
		label.clip_text = true
		label.add_theme_font_size_override("font_size", 11)


## Where notices, guidance and raid cards go, as the safe rectangle the old
## code expects: it keeps 8 units free on each side of it.
static func notice_area(deck: ControlDeck) -> Rect2:
	var notices: Rect2 = deck.geometry["notices"]
	return Rect2(notices.position.x - 8.0, notices.position.y, notices.size.x + 16.0, (deck.geometry["safe"] as Rect2).end.y - notices.position.y)


static func _put(control: Control, rect: Rect2) -> void:
	control.set_anchors_preset(Control.PRESET_TOP_LEFT)
	control.position = rect.position
	control.size = rect.size
