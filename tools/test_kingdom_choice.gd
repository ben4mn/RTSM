extends Node
## Screen contacts on the illustrations, details, cancel and confirm. The
## comparison is a draft until a single explicit confirmation.

const PICKER := preload("res://scripts/ui/civilization_picker.gd")
var _failures: Array[String] = []
var _choices: Array[int] = []
var _profile: String
var _safe: Rect2
var _contact := 10
var _completed := 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)  # A click still sounding at exit would count as a leak.
	Input.emulate_mouse_from_touch = true
	for pixels: Vector2i in [Vector2i(667, 375), Vector2i(844, 390), Vector2i(1024, 768)]:
		for scale: float in [1.0, 1.15]:
			_profile = "%dx%d-scale%.2f" % [pixels.x, pixels.y, scale]
			get_window().size = pixels
			get_window().content_scale_size = pixels
			get_window().content_scale_factor = scale
			await _settle()
			var size := get_viewport().get_visible_rect().size
			var inset := Vector2(44, 18) * size / Vector2(pixels) if scale > 1.0 else Vector2.ZERO
			_safe = Rect2(Vector2(inset.x, 0.0), size - Vector2(inset.x * 2.0, inset.y))
			await _journey()
	_expect(_completed == 6, "all profiles completed")
	for failure: String in _failures:
		push_error("[FAIL] kingdom_choice: " + failure)
	if _failures.is_empty():
		print("[PASS] kingdom_choice: six phone/tablet profiles, actual portraits, abilities, focus cycle, draft cancellation and confirmation")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _open() -> Control:
	var picker := PICKER.open(self, CivilizationData.Civilization.CROWNLANDS)
	picker.connect("chosen", func(id: int) -> void: _choices.append(id))
	await _settle()
	picker.call("apply_mobile_layout", get_viewport().get_visible_rect().size, _safe)
	await _settle()
	return picker


func _journey() -> void:
	_choices.clear()
	var picker := await _open()
	var cards: Array = picker.get("_cards")
	var abilities: Button = picker.get("_abilities")
	var cancel: Button = picker.find_child("CancelKingdomButton", true, false)
	var confirm: Button = picker.get("_confirm")
	var summary: Label = picker.get("_detail")
	var scroll: ScrollContainer = picker.get("_scroll")
	var controls: Array = cards + [cancel, abilities, confirm]
	var anchors: Array[Rect2] = []
	for i: int in controls.size():
		var target: Button = controls[i]
		anchors.append(target.get_global_rect())
		_expect(target.get_node(target.focus_next) == controls[(i + 1) % controls.size()], "forward focus from " + str(target.name))
		_expect(target.get_node(target.focus_previous) == controls[posmod(i - 1, controls.size())], "reverse focus from " + str(target.name))
		_bounds(target)
	var panel: Control = picker.get("_panel")
	_bounds(panel)
	_expect(_safe.grow(-7.5).encloses(panel.get_global_rect()), "retains both side gutters after inset change %s" % panel.get_global_rect())
	var roles := [UnitData.UnitType.CAVALRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]
	for id: int in [1, 2, 0]:
		var card: Button = cards[id]
		var hero: Texture2D = card.get("hero")
		_expect(hero != null and hero.resource_path == KingdomArt.unit_path(id, roles[id]), "actual signature soldier")
		var town: Texture2D = card.get("town")
		_expect(town != null and town.resource_path == KingdomArt.building_path(id, BuildingData.BuildingType.TOWN_CENTER), "actual town")
		var definition := CivilizationData.get_definition(id)
		await _tap(card.get_global_rect().position + card.size * Vector2(0.69, 0.55))
		_expect(card.size.y >= 100, "visible illustrated choice at " + str(card.size))
		_expect(card.button_pressed and int(picker.get("selected")) == id, "tap the soldier to preview " + str(definition.name))
		_expect(summary.is_visible_in_tree() and summary.text.contains(definition.strengths) and summary.text.contains(definition.weakness), "both tradeoffs visible without scrolling")
		_expect(summary.get_line_count() == 2 and not scroll.visible, "two complete rows")
		_expect((picker.get("_tagline") as Label).text == definition.signature, "signature visible")
		_bounds(summary)
		_bounds(picker.get("_tagline"))
		for i: int in controls.size():
			_expect(controls[i].get_global_rect().is_equal_approx(anchors[i]), "unchanged comparison target " + str(controls[i].name))
		_expect(_choices.is_empty(), "no purchase or draft confirmation")
		if id == 0 or _profile.begins_with("667x375-scale1.00"):
			await _capture(str(definition.name))
	await _tap(abilities.get_global_rect().get_center())
	_expect(scroll.is_visible_in_tree() and not summary.is_visible_in_tree(), "abilities open")
	for id: int in [1, 0, 2]:
		var card: Button = cards[id]
		_bounds(card)
		await _tap(card.get_global_rect().get_center())
		var definition := CivilizationData.get_definition(id)
		var tech := TechData.get_research_definition(CivilizationData.get_unique_tech(id))
		var ability := UnitAbilities.describe_for_civilization(id)
		_expect((picker.get("_ability") as Label).text.contains(ability.get_slice(":", 0)), "ability heading")
		_expect((picker.get("_ability_text") as Label).text.to_lower() == ability.substr(ability.find(": ") + 2).to_lower(), "exact ability rules")
		_expect((picker.get("_research") as Label).text.contains(tech.name) and (picker.get("_research_text") as Label).text == TechData.get_effect_line(str(tech.id)), "technology and effects")
		var tech_copy: Label = picker.get("_research_text")
		_expect(tech_copy.text == TechData.get_effect_line(str(tech.id)) and not tech_copy.text.is_empty(), "every research sentence")
		_expect(tech_copy.get_global_rect().end.x <= scroll.get_global_rect().end.x + 0.5 and not tech_copy.clip_text, "research wraps within the panel")
		_expect((picker.get("_lore_text") as Label).text == definition.description, "kingdom story")
		_expect(scroll.scroll_vertical == 0, "start each kingdom at first line")
		_expect((picker.get("_portrait") as TextureRect).texture == card.get("hero"), "same unit in ability view")
		if id == 1:
			await _capture("abilities")
		elif _profile.begins_with("667x375-scale1.15"):
			await _capture("abilities-" + str(definition.name))
		scroll.scroll_vertical = 1000
		await _settle()
	_bounds(abilities)
	_bounds(confirm)
	await _tap(abilities.get_global_rect().get_center())
	_expect(not scroll.visible and summary.is_visible_in_tree() and int(picker.get("selected")) == 2, "return to same preview")
	await _tap(cancel.get_global_rect().get_center())
	_expect(_choices.is_empty() and not is_instance_valid(picker), "cancel discards draft")
	picker = await _open()
	cards = picker.get("_cards")
	_expect((cards[0] as Button).button_pressed, "reopen on original kingdom")
	await _tap((cards[1] as Button).get_global_rect().get_center())
	await _tap((picker.get("_confirm") as Button).get_global_rect().get_center())
	_expect(_choices == [1] and not is_instance_valid(picker), "confirm chosen kingdom exactly once")
	picker = await _open()
	cards = picker.get("_cards")
	await _tap((cards[2] as Button).get_global_rect().get_center())
	_expect(_choices == [1] and is_instance_valid(picker), "the first tap on a picture only shows it")
	await _tap((cards[2] as Button).get_global_rect().get_center())
	_expect(_choices == [1, 2] and not is_instance_valid(picker), "a tap on the chosen picture takes it")
	_completed += 1


func _bounds(control: Control) -> void:
	_expect(control.is_visible_in_tree() and _safe.grow(0.5).encloses(control.get_global_rect()), "%s inside safe area %s / %s" % [control.name, control.get_global_rect(), _safe])
	if control is Button:
		_expect(control.size.y >= 48.0 and control.size.x >= 48.0, "finger target " + str(control.name))


func _tap(position: Vector2) -> void:
	_contact += 1
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = _contact
		event.position = get_viewport().get_final_transform() * position
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await _settle()


func _settle() -> void:
	for frame: int in 5:
		await get_tree().process_frame


func _capture(state: String) -> void:
	var folder := OS.get_environment("AOEM_CAPTURE_UX_DIR")
	if folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(folder)
	await RenderingServer.frame_post_draw
	var path := folder.path_join(_profile + "-" + state + ".png")
	_expect(get_viewport().get_texture().get_image().save_png(path) == OK, "saved " + state)


func _expect(ok: bool, description: String) -> void:
	if not ok:
		_failures.append(_profile + " " + description)
