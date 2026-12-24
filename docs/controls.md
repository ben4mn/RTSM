# Pocket Kingdoms: the controls (version 6, 24 Dec 2026)

What the player sees and does. Numbers in "units" are layout units (48 units is at least 44 CSS px on every phone).

## The idea
**Top runs the town. Left thumb says who. Right thumb says where. The bottom bar buys.** Nothing opens over the middle of the map except the two rows of Build and Upgrades, and those leave by themselves.

- **Tap** = do it once. **Hold** = more of it; Train, Build and Age up show their bar while held. **Drag** = send it or put it there. **Pull** (a short, quick stroke with somebody picked): up = this comes next, down = away from the fight.
- **With soldiers picked, a tap on the map is an order.** It never buys, closes or drops anything. In peace a tap on your own building, villager or soldier picks that instead; with an enemy soldier on the screen, or one of them fighting, it is ground.
- **X goes back one step**: "Close" closes the bar, "9 picked" lets go of them.
- **Letting go takes no effort.** Villagers and the Scout are let go after every order (a Scout who gets stops stays). Everybody else goes by himself 10 s after the last order, pick or look round, but not in a fight, with an enemy soldier near them or under a finger. At once: tap the same ground twice, tap one of them, or draw a box round nobody; all three only in peace.

## Layout
Screens that count: the opened Duo (844x651) and iPhone 15 to 18 in landscape (about 727x371 to 847x390 inside the notch). Smaller and folded ones only have to keep working. Margin 8, gap 6. **Every place is fixed.** A button may be absent until it is useful; it never moves, and its place never means something else.

| Part | Place | Contents |
|---|---|---|
| **Town strip** | top left, 48 tall | Food, Wood, Gold (stock large, below it the word and the villagers on it), Homes ("24/50"), Age up, called "Upgrades" from Age II on |
| **Top right** | 48 tall | pause with clock; left of it the Sacred chip, from one minute before the site opens ("0:56 Opens", "3:12 Theirs") |
| **Minimap** | under pause | a diamond turned like the field, box 128x80 |
| **Notices** | under the strip, left, 48 tall | at most two, side by side. The raid notice stands first |
| **Bell** | left edge, under the raid notice | "Hide villagers" / "Back to work" |
| **Offer** | left edge, in the notice row | "Accept. The Wolf surrenders", only when the rival gives up |
| **Undo** | left of the minimap, 114x48 | names what it takes back: "Undo House", "Undo 1 to Wood"; for 8 s |
| **Pad** | bottom right, 2 columns x 3 rows of 54x52 | top: X over both columns. Middle: See town, Army. Bottom: Train, Build |
| **Squad pad** | bottom left, 2 columns x 3 rows of 54x50 | top: Save hurt. Middle: Archers, Riders. Bottom: Warriors, Siege |
| **Bar** | bottom, between the two pads | Train: one row of 7. Build and Upgrades: two rows |
| **Line** | just above the bar, or at the bottom | one short sentence. During lessons a plate with "Skip" or "OK" |

**Taps that come late or early.**
- A place where a button stood a moment ago stays deaf for 0.7 s: the tap neither buys nor orders a march.
- A card is deaf for 0.2 s after its bar opened, Undo and X for 0.4 s after they changed, the offer for 0.7 s.
- **A tap that only lacks money waits:** the card wears a small clock, the line says what is missing, and it is bought when the money is there, for up to 20 s. Up to three taps wait at once, the oldest first. The next age waits without a limit and holds up none of the others. A second tap buys it if the money is there, else takes it back. Undo takes them back.

**Touches.** Each visible button takes touches on itself and 6 units around it, and where it stands at the edge of the screen, all the way out to that edge; an open bar its cards, the gaps between them and the strip below. Everything else belongs to the map. A finger that rests on a button never blocks another finger.

**Look.**
- **Gold fill: do this now.** While your soldiers fight on the screen only the bell may be gold; the others wait with a thin gold edge.
- **Parchment fill:** the button whose bar is open.
- **Light edge:** these soldiers are picked. Not picked: dimmed.
- **Mint star:** the best answer to the soldiers you have seen. **Mint dot or edge:** new since the last age. **Small plus:** this card builds the building first.
- **Pale empty place with "Age II":** the card that comes there later.
- One layout for all cards: name on top, picture left, prices right, progress along the bottom edge, number queued in the corner. A price you lack is light red and underlined.
- Ages are called Age I, Age II, Age III everywhere.

## The town (top strip)
- **Food, Wood, Gold:** tap sends one more villager there: idle ones first, else from the job with most villagers. Hold: one more every 0.3 s. A small villager flies to the chip and Undo says what happened. The last one on a job stays. "+1" in the corner: so many stand idle.
- **Homes:** tap builds a House near home. Gold when three places or fewer are left and no House is on its way. "+20" while one is being built, "The most" at the limit.
- **Age up / Upgrades:** opens the Upgrades bar. The ring fills towards the price and shows the progress while the age runs. The small number says how many upgrades you can pay now.

## Buying (bottom bar)
**Two ways, both work.** Hold the button, tap cards with the other thumb (or slide onto a card and lift), let go: the bar is gone. Or tap the button: the bar opens and stays.
- **Train** stays open until you close it. **Build and Upgrades leave by themselves**, 4 s after the last purchase or 8 s after the last touch. Opening another bar closes the first.

**Train** (7 places): Villager, Warrior, Archer, Rider, Siege, Meet, Hire.
- Tap trains one at the building that is free first, from anywhere, whoever is picked. Hold keeps training.
- Its building is missing: the card is that building ("+ Range") and a tap builds it near home, then "Coming". "No room": build a House.
- **Meet:** where new soldiers go. "At town" or "At army"; tap switches. Drag the flag to the map or minimap: there. When the army falls it goes back to town.
- **Hire** (from Age II): one soldier for gold alone, here in 5 s. 100 gold; each one makes the next 25 dearer, and every 30 s it falls by 25 again. It sends what beats the enemies you saw.

**Build** (two rows): House, Farm, Camp, Town, +80 wood / Barracks, Smithy, Range, Stable, Tower, Workshop.
- Tap builds near home at once; the nearest free villager goes, the camera stays.
- **Camp** goes beside the crew with the longest walk and names it: "Camp, gold". Gold fill when it saves them a long way.
- **Town, Tower:** tap lights the card, then tap the map.
- Any card can be dragged onto the map: a ghost rides above the finger, let go to build, over the bar to cancel. Meanwhile the other cards fade away.
- **+80 wood** costs 100 gold.
- A picked villager is the builder. Several buildings in a burst go to one builder, one after the other.

**Upgrades** (two rows, every card always in its own place): Warriors, Archers, Riders, Attack, Armor, Bows / Wood, Gold, Farms, Carry, Towers, and the kingdom's own; on the right, two places wide, the next age with what it brings, its price and what is missing.
- Each card says what it does ("+3 attack") and its price. Its building is missing: a tap builds it. Upgrades never stop training.
- **Age II asks for a plan:** *Raiders*, two Riders at once and triple loot, or *Settlers*, the second Town at half price. A tap on the plan buys the age. The rival chooses too, and a notice says what.

**A building** (tap it with nothing picked): what it makes, its upgrades, its special order (Bell, Out, Levy, Send builder), "Cancel last".

## Fighting
- **Army:** picks the soldiers in view and everybody of their group; nobody in view: everyone who is free. **Hold: everyone who is free**, wherever they are. The number: how many are picked of all alive, "6/20". Resting men and those who hold the Sacred Site are left out; look at the site and tap Army to pick them.
  - **A small eye** on Army or a type button: the picked men are out of view. A tap leads to them, and the view goes along until you move it.
  - **Drag** Army or a type button onto the map or minimap: they march there. Onto an enemy: they attack it. Onto your Town Center or Tower: they go inside.
- **Type buttons:** there for the rest of the match once you have had two kinds of soldiers. A touch picks that kind.
- **Map:** tap ground = march there and fight what you meet. Tap an enemy = attack it. A tap on the minimap near a shrine, the site, a town or a fight goes exactly there.
- **Pull up:** that place or enemy comes next, after what they do now.
- **Pull down on your men, on an enemy beside them, on Army or a type button: they fall back.** They run about ten tiles toward home, around the enemies you know, turn and fight again. Within 14 tiles of a town they run right into it. Pull again to go farther. The line: "14 fall back. Pull again to go farther."
- **Pull down on any other place, or tap well behind your men in a fight:** they run there and do not fight on the way.
- **Save hurt 3:** those in view with a red health bar run home and heal, the rest stay and fight. It works without anybody picked. They wear a red cross and Army leaves them alone until they are healed, for 45 s at most, or until enemies come.
- **Marching:** with no enemy in sight Warriors and Archers go 1.4 times as fast, Riders and Siege 1.2 times. A group sent together keeps together. The moment an enemy who fights is in sight, all walk.
- **They think for themselves:** who stands idle helps friends who fight within about 16 tiles and defends people and buildings struck beside him. In an enemy town they take one building after another. Who was told to fall back or run, rests, or waits outside a town stays. Nobody runs through a crowd that blocks him: he goes around.
- **Names:** a soldier who has felled three (an Archer five) gets a name and a star and is healed at once.
- **Behind roofs and trees:** a building or a tree with men behind it turns see-through, and they get an outline.
- **Box:** hold the ground, then drag. Soldiers if there are any in it, else villagers.
- **Charge** has no button: French Riders gallop at whom you send them, then rest 22 s. The ring on Riders fills meanwhile.

## Raids
- **Notice** the moment enemies come into a town: "5 enemies at home", "at 2nd town", "at your workers", "at your army". Tap: the view goes there, into the free part of the screen, and the soldiers there are picked. Nobody there: the line says how to call them.
- **Bell**, right under it: "Hide villagers", then "Back to work", which turns gold when the raiders are gone. It works wherever you look.
- **Loot:** setting fire to a House, Farm or Camp pays 40 gold at once, a slain villager 20 gold and his load; Raiders get three times that. Riders catch villagers who run.

## Looking around
- **See town** shows only towns: one under attack that you do not see, else your Town Center, and with several towns the next one on each tap. It changes nothing that is picked.
- Every jump puts its goal into the free part of the screen, not under a pad or a bar.
- Drag the ground to look around, pinch to zoom, tap or drag the minimap.

## How it ends
- **Goal:** destroy every enemy Town Center, or hold the Sacred Site. It opens at 5:00; the side that keeps soldiers in its ring for 3:30 wins. Leave and the time runs back.
- **Shrines** pay gold every second, and 100 of what you have least each time they are full.
- A beaten rival makes one last charge: "The Wolf's last charge. Everything he has". When it is broken he shows a white flag. "Accept" ends the match and you see his Town Center fall. Play on, and his buildings fall fast but pay nothing any more.

## Villagers and Scouts by hand
Tap a villager: "Villager picked. Tap food, a tree or gold." Tap a tree, mine, animal, field, site or damaged building: he goes and is let go. Villagers with nothing left to do look for the next source of the same kind.
**The Scout waits for you.** With nobody picked tap the dark: he rides there and stands. Sheep he finds walk home by themselves. Hit, he rides a short way out of it. Picked, he goes where you tap; pull up adds a point.

## Nothing picked? Tap a job
The right people go, only those with nothing to do, and Undo takes it back.
- **The dark:** the Scout. **A stray sheep:** the Scout fetches it.
- **Trees, food, gold, deer:** the idle villagers, up to six at one place.
- **A building site without a builder:** the nearest villager. **A damaged building:** its bar opens with Repair first.
- **A shrine** that is full or not yours: the three nearest idle soldiers. **The Sacred Site**, once open: the idle soldiers of your largest group.
- **After a raid** one notice names the damaged buildings; a tap on it sends villagers to them.

## Words and settings
One word per soldier everywhere: Warrior, Archer, Rider, Siege. The kingdom's own names stand on the line of a held Train card and in the building's bar. Settings: hold shortcuts, "Marks under feet", the Guide.

## Taught
- **First match**, one sentence and one glowing target at a time, always with "Skip": tap Army, the shrine, See town, Villagers, a Warrior, Meet, a stock, the first fight, how to win. A tap that came early counts.
- **Later, each once, when it is needed** and never during a fight or a raid: House, Age up and its plans, idle food, the best answer, Camp, the shrine, the Sacred Site; in a fight: fall back, Save hurt, arrows, "next".
- **Guide:** 12 short entries, in the pause menu and in Settings.
