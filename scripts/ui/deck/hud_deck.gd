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
	"_selection_info_button", "_unit_fall_back_button", "_select_half_button", "_worker_undo_button", "_sacred_march", "_placement_status_panel",
	"_sacred_site_panel", "_notification_container", "minimap_bg"]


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
static func arrange(hud: CanvasLayer) -> void:
	(hud.get_node("Root/BottomRight") as Control).hide()
	var overview: Control = hud.get("_strategy_overview")
	if is_instance_valid(overview):
		overview.hide()
	(hud.get_node("Root/GameControlButtons") as Control).hide()


## Where the lesson cards go: under the notice row. As the safe rectangle the
## old layout code expects: it adds its own margin of 8.
static func notice_area(deck: ControlDeck) -> Rect2:
	var notices: Rect2 = deck.geometry["notices"]
	var top: float = notices.end.y + 6.0
	return Rect2(notices.position.x - 8.0, top, notices.size.x + 16.0, (deck.geometry["safe"] as Rect2).end.y - top)
