class_name MatchDiary
extends Node
## What the player touched, what the game said to him and how both sides stood,
## a few words each, for the playtest report. It watches and changes nothing.
## A page looks like this, the numbers are match seconds:
##   61.2 card army:all; 61.2 picked 3 infantry; 62.0 march; 70 | me 2 34/50 ...

const STATE_SECONDS := 10.0
## So long an entry may wait for its page.
const PAGE_MSEC := 4000

static var _current: MatchDiary

var main: Node
var _store: Node
var _deck: ControlDeck
var _page: PackedStringArray = []
var _page_since: int = 0
var _said: String = ""
var _picked: String = ""
var _next_state: float = 0.0
var _begun: bool = false


## Only where somebody plays and somebody could read it.
static func install(match_main: Node) -> void:
	var store: Node = match_main.get_node_or_null("/root/PlaytestDiagnostics")
	if store == null:
		return
	var diary := MatchDiary.new()
	diary.name = "MatchDiary"
	diary.main = match_main
	diary._store = store
	match_main.add_child(diary)


## What no finger and no card tells: who was sent by a bare tap, why people were let go.
static func note(words: String) -> void:
	if is_instance_valid(_current):
		_current.write(words)


func _ready() -> void:
	_current = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_deck = main.hud.deck
	_deck.routed.connect(_on_card)
	main.game_map.selection_mgr.selection_changed.connect(_on_selection_changed)
	_store.recorded.connect(_on_recorded)
	GameManager.game_over.connect(_on_game_over)
	GameManager.age_advanced.connect(func(player: int, age: int) -> void: write("%s age %d" % [_side(player), age]))
	GameManager.plan_reached.connect(func(player: int, plan: String) -> void: write("%s plan %s" % [_side(player), plan]))


func _exit_tree() -> void:
	_turn_page()


func _process(_delta: float) -> void:
	# What it says can be somebody's name only online.
	if _deck.is_saying() and _deck.line_shown() != _said and not NetworkSession.is_network_match():
		_said = _deck.line_shown()
		if not _said.is_empty():
			write("says \"%s\"" % _said.left(80))
	if GameManager.current_state == GameManager.GameState.PLAYING and GameManager.game_time >= _next_state:
		_next_state = GameManager.game_time + STATE_SECONDS
		_write_state()
	if not _page.is_empty() and Time.get_ticks_msec() - _page_since >= PAGE_MSEC:
		_turn_page()


func write(words: String) -> void:
	if _page.is_empty():
		_page_since = Time.get_ticks_msec()
	_page.append("%.1f %s" % [GameManager.game_time, words])


func _turn_page() -> void:
	for entry: String in _page:
		_store.write_diary(entry)
	_page.clear()


func _on_card(id: StringName, args: Dictionary) -> void:
	# A card that acts when the finger lands still tells when it lifts.
	if args["kind"] not in [&"drag_move", &"lift"]:
		write("card %s%s" % [id, "" if args["kind"] in [&"tap", &"down"] else " " + args["kind"]])


func _on_selection_changed(units: Array[Node2D]) -> void:
	var kinds: Dictionary[String, int] = {}
	for unit: Node2D in units:
		if is_instance_valid(unit):
			var kind: String = str(UnitData.UnitType.find_key(unit.unit_type)).to_lower() if unit is UnitBase else "building"
			kinds[kind] = kinds.get(kind, 0) + 1
	var words: PackedStringArray = []
	for kind: String in kinds:
		words.append("%d %s" % [kinds[kind], kind])
	var picked: String = "picked " + (", ".join(words) if not words.is_empty() else "nobody")
	if picked != _picked:
		_picked = picked
		write(picked)


## The selection manager and the camera already report every finger on the map.
func _on_recorded(kind: String, fields: Dictionary) -> void:
	match kind:
		"selection_tap_result":
			var target: Dictionary = fields["target"] if fields.get("target") is Dictionary else {}
			write("map %s%s" % [fields.get("action", ""), " on " + str(target.get("kind", "")) if not target.is_empty() else ""])
		"selection_area_result":
			write("box")
		"selection_contact_end":
			var how: String = str(fields.get("classification", ""))
			if how not in ["tap", "hold", "gui_or_modal"]:
				write("%s %d ms" % [how, int(fields.get("duration_ms", 0))])


func _on_game_over(winner: int) -> void:
	_write_state()
	write("%s won: %s" % [_side(winner), main._victory_reason])
	_turn_page()


## Who plays is known when the match runs, not yet in `_ready()`.
func _write_state() -> void:
	if not _begun:
		_begun = true
		var rival: String = main.named_rival()
		write("begin %s against %s%s" % [_kingdom(0), _kingdom(1), "" if rival.is_empty() else ", " + rival])
	write(_state())


## me <age> <people>/<homes> v<villagers> s<soldiers> lost <n> f<food> w<wood> g<gold>
func _state() -> String:
	var sides: PackedStringArray = []
	for player: int in 2:
		var villagers: int = 0
		var soldiers: int = 0
		for unit: Variant in main._player_units[player]:
			if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
				continue
			if unit is Villager:
				villagers += 1
			elif unit.unit_type != UnitData.UnitType.SCOUT:
				soldiers += 1
		var state: Dictionary = GameManager.players.get(player, {})
		var stock: Dictionary = ResourceManager.get_all_resources(player)
		sides.append("%s %d %d/%d v%d s%d lost %d f%d w%d g%d" % [_side(player), GameManager.get_player_age(player),
			int(state.get("population", 0)), int(state.get("population_cap", 0)), villagers, soldiers, int(main._stats[player].units_lost),
			int(stock.get("food", 0)), int(stock.get("wood", 0)), int(stock.get("gold", 0))])
	var camera: Camera2D = get_viewport().get_camera_2d()
	return "| %s | zoom %.2f %dfps" % [" | ".join(sides), camera.zoom.x if camera != null else 0.0, roundi(Engine.get_frames_per_second())]


func _side(player: int) -> String:
	return "me" if player == 0 else "foe"


func _kingdom(player: int) -> String:
	return CivilizationData.get_civilization_name(GameManager.get_player_civilization(player))
