extends RefCounted
## Shared explanations for Settings and the in-match Field Guide.

static func entries() -> Array:
	# Match rules stay latched while paused. In menu Settings, use the next
	# skirmish's selections even if a previous match left player data behind.
	var mode := GameManager.get_match_mode()
	var limit := GameManager.get_match_population_limit()
	if GameManager.current_state in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED]:
		limit = GameManager.get_player_population_limit(0)
	var feudal := SkirmishData.get_age_up_cost(2, limit, mode)
	var castle := SkirmishData.get_age_up_cost(3, limit, mode)
	var house: int = BuildingData.BUILDINGS[BuildingData.BuildingType.HOUSE].pop_provided
	var siege: int = UnitData.UNITS[UnitData.UnitType.SIEGE].pop_cost
	return [
		["sacred", "Victory", _victory(mode)],
		["move", "Move & waypoints", "Tap ground to move. Fighters engage enemies along the way. Double-tap ground to retreat. Hold ground to add a destination. A new tap or Stop clears the route."],
		["age_up", "Age up", "Feudal Age costs %d food. Castle Age costs %d food and %d gold. Finish an Archery Range, Stable or Blacksmith first. Villager training continues as you advance." % [feudal.food, castle.food, castle.gold]],
		["wood", "Buy wood", "From the Feudal Age, tap the economy bag to open Workers. Tap Buy %d wood to spend %d gold. No Trade Post needed." % [ResourceManager.TIMBER_WOOD, ResourceManager.TIMBER_GOLD_COST]],
		["population", "Population & housing", "Each House adds %d housing up to the limit of %d per player. Siege Engines take %d spaces each. Other units take one. Paid queues reserve space." % [house, limit, siege]],
	] + ORDERS


static func _victory(mode: int) -> String:
	var goal := "Destroy every enemy Town Center or hold the Sacred Site. "
	var target := _clock(SkirmishData.get_sacred_target(mode))
	if mode == SkirmishData.MatchMode.QUICK_CONTROL:
		return goal + "In Control race, bank %s from the first capture. The clock runs even if you leave. Contesting pauses it. You keep your time if the site changes hands." % target
	var wake := _clock(SkirmishData.get_sacred_wake_seconds(mode))
	return goal + "From %s, keep a fighter in the ring and enemies out for %s. An unguarded or contested ring drains progress. Losing the site resets it." % [wake, target]


static func _clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds / 60.0), int(seconds) % 60]


const ORDERS: Array = [
	["attack", "March", "Tap Army once to select fighters. Tap View Sacred on the top bar, then March. If the Sacred clock is already visible, you can tap it first, then immediately tap Army and March. Fighters engage enemies on the way."],
	["army", "Recruit +", "Select fighters and tap Recruit +. In solo matches, hold a unit portrait to queue more. Release to stop. Rally new troops from all finished military buildings to Home, Army spot or Sacred. Army spot stays fixed as your army moves."],
	["rally", "Rally a building", "Select a production building and tap ground, or hold the building and drag. Hold ground to add a rally stop. Tap a Town Center, then a visible resource to send new villagers gathering."],
	["build", "Send builder", "Select an abandoned foundation. On a phone, you can also tap View on the builder notice to select it. Tap Send builder to resume construction with an idle villager or, if needed, a gatherer at no extra cost."],
	["army", "Emergency levy", "From Feudal, tap Levy in Recruit + or at an idle Barracks to train one infantry unit for 200 food. You need less than 20 wood and fewer than 6 fighters, including queued troops. Regular training keeps its usual cost."],
	["food", "Sheep & boar", "Sheep follow the Scout that finds them; bring it near a Town Center and they graze there. A boar fights back: lure it to the Town Center, then strike together."],
	["research", "Research", "Each building has its own. Tap a tile on the building (under Tech on a small screen) or open Research on the rail. A ring over the building shows progress. Tap a running one twice to cancel; full refund."],
	["bell", "Town bell", "Raided? Tap the bell on your Town Center, or Ring town bell under the alert. Villagers shelter inside and add arrows. Tap again for all clear."],
	["garrison", "Garrison", "With soldiers selected, tap your Town Center or Watch Tower, then the Garrison offer. They heal inside. Out releases them."],
	["repair", "Repair", "With villagers selected, tap your damaged building. Costs a little wood."],
	["more", "Compact dock", "Double-tap the dock background to tuck orders into a pill. Tap the pill to bring them back. Double-tap the workers panel or the build menu to tuck it into its button. Tap the selected portrait for its name, health, role and current task. Icon tiles keep costs and progress visible."],
	["move", "Scouts", "Select only Scouts and drag their dock portrait onto the field. Release to move there, even over another unit. Slide back to cancel. Scouts explore and can capture the Sacred Site. They cannot attack."],
	["attack", "Attack-move", "Select only fighters. Drag their dock portrait onto the field and release to fight along the way. Slide back to cancel. You can also tap More, then Attack and a destination, or hold the destination and pull down. Tap an enemy to attack it directly."],
	["select_area", "Select area", "Hold empty ground until the ring appears, then drag a box around your units and release. A normal drag pans the map."],
	["clear", "Clear selection", "Tap with two fingers or use Clear in the dock to deselect. Tap a selected building again to put it away. This leaves existing unit orders running."],
	["build", "Build", "Select villagers, then choose a building card to preview it on clear ground. Every selected villager helps build. With none selected, the nearest free villager goes. Drag the preview by its center or edges, or tap other ground to move it. Green means it fits. Red tells you what’s wrong. Tap Build near the lower left or tap the visible building once to confirm. Tapping just outside it won’t spend resources. Tap × to cancel. After a House or Farm, tap +1 to place another beside it. For a few seconds, Undo at the top left gives a full refund. With a mouse, the preview follows the cursor. Click to build, Shift+click to keep building, or right-click to cancel. Hold Build for quick choices in this order — House, Farm, Barracks and the last other building you placed. Each tile shows the building and its cost."],
	["queue", "Recruitment & queue", "Tap a unit portrait to recruit one, or hold to queue. Food, wood and gold costs stay on the card. A gold seam shows active training progress; Queue shows paid units waiting their turn."],
	["undo", "Undo worker orders", "After sending workers to Move, Gather or Build, a temporary Undo arrow appears for 10 real seconds, even for one worker. Tap it to restore their previous work or movement. Cargo and progress stay as they are. Unavailable old jobs stop safely. A later worker order replaces Undo. Solo pause does not extend the timer."],
	["undo", "Cancel queued unit", "Open Queue, then tap Cancel one for the unit type to refund one pending recruit. Undo cancels the newest queued recruit; Clear refunds every queued recruit. Reserved population becomes available immediately."],
	["queue", "Hold to recruit", "Hold a unit portrait to keep adding paid recruits while you can afford them. Release to stop. Drag away to cancel the hold; resources and housing limit purchases. Queue options expand for refunds."],
	["gold", "Shrines", "Two shrines stand on the flank lanes, equally far from both towns. Bring any unit into a shrine's ring to take it; it pays 1 gold a second until the rival takes it back. The first side to take a shrine also gets 100 wood. Shrines never win the match. The minimap marks each with a small diamond: teal when it is yours, rust when the rival holds it."],
	["gold", "Trade", "Build a distant Trade Post and train Traders there. They carry gold between the post and a Town Center; longer routes pay more. Protect the road. Select a paused Trader and tap your post to resume."],
	["more", "More orders", "Tap More for Move, Attack, Stop, Stance and Patrol or Idle workers. With only fighters selected, Fall back sends them to your Town Center without attacking. For two or more fighters, tap More, then Select half. With five, you’ll see 2 selected and 3 left out. Your next order goes to those two. The other three keep their orders. Hold More, slide to preview and release to choose."],
	["stop", "Stop", "Stop selected units at their current position. Their stance still decides how they respond to nearby enemies."],
	["stance", "Stance", "Aggro lets armed units pursue nearby enemies. Guard keeps them in place while fighting enemies within reach. The button always shows the current stance."],
	["patrol", "Patrol", "Choose Patrol, then tap a destination. Selected armed units travel between their starting position and that point."],
	["idle", "Idle workers", "Find a worker without a job. The badge counts idle workers. Tap again to cycle through them. In the workers panel, tap + under food when every farm and bush is taken to place a new Farm straight away. When the wood or gold in sight runs out, workers walk to the nearest you have already explored."],
	["army", "Army", "Tap Army to select every fighter in the field. Tap again within a second or hold Army to open recruiting and groups. With no fighters, one tap opens the panel. Scouts keep their own orders. With mixed units selected, tap a type chip above the dock to keep only that type; double-tap it for every one on the map. While you place a building, Home and Army stay dimmed so a stray tap cannot move the preview."],
	["base", "Home", "Return to your Town Center to recruit workers and Scouts. On desktop, press H."],
	["view", "Camera", "Drag the battlefield to pan and pinch to zoom; tap the minimap to jump there. Double-tap the selection portrait to center the camera on your selection (Space on desktop). Hold, then drag, to box-select units."],
	["pause", "Match menu", "Open Settings, the Guide or match options. Solo matches pause. Online matches keep running for both players."],
	["info", "Information", "Tap the selected portrait for details, costs and blockers. Hold Age Up for requirements. Hold recruitment to add units; costs remain visible."],
	["food", "F · Food", "The apple and F mean food, used for workers, soldiers and age advancement. Workers carry gathered resources to a Town Center or Resource Camp."],
	["wood", "W · Wood", "The log and W mean wood, used for buildings and equipment. House cards show the housing they can still add."],
	["gold", "G · Gold", "The ingot and G mean gold, used for specialist units and advancement."],
]
