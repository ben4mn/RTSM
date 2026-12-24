# Pocket Kingdoms: the controls (version 8, 24 Dec 2026)

What the player sees and does. Numbers in "units" are layout units (48 units is at least 44 CSS px on every phone).

## The idea
**Top runs the town. Left thumb says who. Right thumb says where. The bottom bar buys.** Nothing opens over the middle of the map except the one row of Build or Upgrades, and that goes with your next order on the map.

- **Tap** = do it once. **Hold** = more of it; Train, Build and Age up show their bar while held. **Drag** = send it or put it there. **Pull** (a short, quick stroke with somebody picked): up = this comes next, down = away from the fight.
- **One tap on the map, asked in this order:**
  1. People picked, and one of them fights or an enemy soldier is on the screen: **an order**.
  2. People picked, in peace: your own people and buildings **answer**, everything else is an order.
  3. Nobody picked, and you let go of somebody a moment ago (0.7 s): **nothing** there, and no job anywhere.
  4. Nobody picked: **a job**, else a building or a person, else nothing.
  - In peace food, gold, an animal and a Farm are a job whoever is picked: idle people go, and your soldiers stay in the hand. A tree is ground for soldiers.
- **An order never buys, closes or drops anything.**
- **X says what it does:** in peace one tap closes the row and lets go of everybody ("Close"). In a fight it closes the row first; with none open "9 picked" lets go.
- **Letting go takes no effort** (below).

## Layout
Screens that count: the opened Duo (844x651) and iPhone 15 to 18 in landscape (about 727x371 to 847x390 inside the notch). Smaller and folded ones only have to keep working. Margin 8, gap 6. **Every place is fixed.** A button may be absent until it is useful; it never moves, and its place never means something else.

| Part | Place | Contents |
|---|---|---|
| **Town strip** | top left, 48 tall | Food, Wood, Gold (stock large, below it the word and the villagers on it), Homes ("24/50"), Age up, called "Upgrades" from Age II on |
| **Top right** | 48 tall | pause with clock; left of it the Sacred chip, from one minute before the site opens ("0:56 Opens", "3:12 Theirs") |
| **Minimap** | under pause | a diamond turned like the field, box 144x90, on an opened Duo 176x110 |
| **Notices** | under the strip, left, 48 tall | at most two, side by side. The raid notice stands first |
| **Bell** | left edge, under the raid notice | "Hide villagers" / "Back to work" |
| **Offer** | left edge, in the notice row | "Accept. The Wolf surrenders", only when the rival gives up |
| **Undo** | left of the minimap, 114x48 | names what it takes back: "Undo House", "Undo 1 to Wood"; for 8 s. A small clock beside the name: it still waits |
| **Pad** | bottom right, 2 columns x 3 rows of 54x52 | top: X, one wide key over both columns. Middle: See town, Army. Bottom: Train, Build |
| **Squad pad** | bottom left, 2 columns x 3 rows of 54x50 | top: Save hurt. Middle: Archers, Riders. Bottom: Warriors, Siege |
| **Bar** | bottom, between the two pads | one row of cards: Train 7, Build 8, Upgrades 8. The two plans of the next age stand above the right end of Upgrades |
| **Line** | just above the bar, or at the bottom | one short sentence. During lessons a plate with "Skip" or "OK" |

**Taps that come late or early.**
- A place where a button stood a moment ago stays deaf for 0.7 s: the tap neither buys nor orders a march.
- A card is deaf for 0.2 s after its bar opened, Undo and X for 0.4 s after they changed, the offer for 0.7 s. A card that has just appeared in an open row is half bright for 0.7 s and as long deaf.
- **A tap that only lacks money waits:** the card wears a small clock, the line says what is missing, and it is bought when the money is there, for up to 20 s, the oldest first. The next age waits without a limit and holds up none of the others. Up to three wait at once.
  - **Every tap on a unit is one more.** The badge counts them, Undo takes them back one by one. On a building, an upgrade or an age a second tap buys it if the money is there, else takes it back.
  - A building placed by hand stands on the map as a shadow until it is paid.
  - Whoever spends what the oldest one lacks is told: "That delays Age III."

**Touches.** Each visible button takes touches on itself and 6 units around it, and where it stands at the edge of the screen, all the way out to that edge; an open bar its cards, the gaps between them and the strip below. A finger on the narrow edge round a button presses that button. Everything else belongs to the map. A finger that rests on a button never blocks another finger.

**Look.**
- **Gold fill: do this now.** While your soldiers fight on the screen only the bell may be gold; the others wait with a thin gold edge.
- **Parchment fill:** the button whose bar is open.
- **Light edge:** these soldiers are picked. Not picked: dimmed.
- **Mint star:** the best answer to the soldiers you have seen. **Mint dot or edge:** new since the last age. **Small plus:** this card builds the building first.
- **Pale empty place with "Age II":** the card that comes there later.
- One layout for all cards: name on top, picture left, prices right, progress along the bottom edge, number queued in the corner. A price you lack is light red and underlined.
- Ages are called Age I, Age II, Age III everywhere.

## The town (top strip)
- **Food, Wood, Gold:** tap sends everybody who stands idle there; with nobody idle, one from the job with most villagers. Hold: one more every 0.3 s. A small villager flies to the chip and Undo says what happened. The last one on a job stays. "+3" in the corner of the stock you need most: so many stand idle.
- **Homes:** tap builds a House near home. Gold when three places or fewer are left and no House is on its way. "+20" while one is being built.
- **Age up / Upgrades:** opens the Upgrades bar. The ring fills towards the price and shows the progress while the age runs. The small number says how many upgrades you can pay now.

## Buying (bottom bar)
**Two ways, both work.** Hold the button, tap cards with the other thumb (or slide onto a card and lift), let go: the bar is gone. Or tap the button: the bar opens and stays.
- **No row leaves by itself.** It goes by its button, X or another row. Build and Upgrades also go with your next order on the map; a tap that places a building is none.

**Train** (7 places): Villager, Warrior, Archer, Rider, Siege, Meet, Hire.
- Tap trains one at the building that is free first, from anywhere, whoever is picked. Hold keeps training.
- Its building is missing: the card is that building ("+ Range") and a tap builds it near home, then "Coming". "No room": build a House.
- **Meet:** where new soldiers go. "At town" or "At army"; tap switches. Drag the flag to the map or minimap: there. When the army falls it goes back to town.
- **Hire** (from Age II): one soldier for gold alone, here in 5 s. 100 gold; each one makes the next 25 dearer, and every 30 s it falls by 25 again. It sends what beats the enemies you saw.

**Build** (one row): House, Farm, Camp, Town, Barracks, Range, Stable, Tower. The Smithy comes with Attack or Armor, the Workshop with Siege: a tap there builds it.
- Tap builds near home at once; the nearest free villager goes, the camera stays.
- **Camp** goes beside the crew with the longest walk and names it: "Camp, gold". Gold fill when it saves them a long way.
- **Town, Tower:** tap lights the card, then tap the map.
- Any card can be dragged onto the map: a ghost rides above the finger, let go to build, over the bar to cancel. Meanwhile the other cards fade away.
- A picked villager is the builder. Several buildings in a burst go to one builder, one after the other.

**Upgrades** (one row, every card always in its own place): Warriors, Archers, Riders, Attack, Armor, Farms, Tools, and the kingdom's own. Above the right end the two plans of the next age, each with what it brings and its price. In Age I they are the whole bar.
- Each card says what it does ("+3 attack") and its price. Its building is missing: a tap builds it. Upgrades never stop training. At a busy building the next one waits its turn.
- **Each age asks for a plan**, and a tap on the plan buys the age. Age II: *Raiders*, two Riders at once and triple loot, or *Settlers*, the second Town at half price. Age III: *Besiegers*, one Siege at once, Siege and Workshop at half price, or *Guardians*, three Warriors at once and the Sacred Site wins after 2:00 instead of 3:30. The rival chooses too, and a notice says what.

**A building** (tap it in peace, or with nobody picked): what it makes, its upgrades, its special order (Bell, Out, Levy, Send builder), **Repair** first when it is damaged, "Cancel last".

## Fighting
- **Army:** picks the group that fights in view, else the largest that fights elsewhere, else those in view when they are a third of the army, else the largest group. **Hold: everyone who is free**, wherever they are. The number: how many are picked of all alive, "6/20". Light edge: a tap would pick exactly those in your hand. Soldiers who arrive later stay out of the hand. Resting men and those who hold the Sacred Site are left out; look at the site and tap Army to pick them.
  - **A small eye** on Army or a type button: the tap moves the view to them. Without one it stays, also when they are elsewhere: you look at enemies, a fight, other soldiers of yours, or have just gone there yourself, and that is where you will send them.
  - **Drag** Army or a type button onto the map or minimap: they march there. Onto an enemy: they attack it. Onto your Town Center or Tower: they go inside.
- **Type buttons:** there for the rest of the match once you have had two kinds of soldiers. A touch picks that kind.
- **Map:** tap ground = march there and fight what you meet. Tap an enemy = attack it. **A building seen before** can be tapped like any other, also under the grey: they march there and attack it. On a building's picture you mean the building, unless an armed enemy stands right under your finger. Siege hits buildings only. The enemy you gave them wears a pointer and a health bar until he falls or they get another order, also after you let go of them.
- **Pull up**, or rest the finger until the ring is full ("Next"): that place or enemy comes next, after what they do now.
- **Pull down on your men, on an enemy beside them, on Army or a type button: they fall back.** They run about ten tiles toward home, around the enemies you know, turn and fight again. Within 14 tiles of a town they run right into it. Pull again to go farther. The line: "14 fall back. Pull again to go farther."
- **Pull down on any other place:** they run there and do not fight on the way. **A tap behind a fight** does the same for those who fight, the others march ("2 run, 9 march."). Through the enemies, or on towards their town, a tap is an attack. In peace a pull down after a rest draws a box.
- **Save hurt 3:** those in view with a red health bar run home and heal, the rest stay and fight. It works without anybody picked. They wear a red cross and Army leaves them alone until they are healed, for 45 s at most, or until enemies come.
- **Marching:** with no enemy in sight Warriors and Archers go 1.4 times as fast, Riders and Siege 1.2 times. A group sent together keeps together. The moment an enemy who fights is in sight, all walk.
- **They think for themselves:** who stands idle helps friends who fight near him and defends people and buildings struck beside him. **In their town they watch all of it:** when raiders have struck for 3 s, three men go for each of them and come back to their places. They stay when they are fewer, and against more than eight: that is your decision. Nobody hunts what he cannot catch: after 4 s he turns back, to the building he was at if there was one. In an enemy town they take one building after another. Who was told to fall back or run, rests, or waits outside a town stays. Nobody runs through a crowd that blocks him: he goes around, and also around towers and Town Centers you have seen.
- **Names:** a soldier who has felled three (an Archer five) gets a name and a star and is healed at once.
- **Behind roofs and trees:** a building or a tree with men behind it turns see-through, and they get an outline.
- **Box:** hold the ground, then drag. Soldiers if there are any in it, else villagers, whoever was picked before.
- **Charge** has no button: French Riders gallop at whom you send them, then rest 22 s.

## Raids
- **Voices:** a horn, then one sentence: "Our town is under attack!" A raid that goes on is told once.
- **Notice** the moment enemies come into a town: "5 enemies at home", "at 2nd town", "at your workers", "at your army". Tap: the view shows the raider nearest to what he strikes, in the free part of the screen, and the soldiers there are picked; they stay picked while enemies are near. Nobody there: the line says how to call them. Too late: "They are gone."
- **Bell**, right under it: "Hide villagers", then "Back to work", which turns gold when the raiders are gone. It works wherever you look.
- **Loot:** setting fire to a House, Farm or Camp pays 40 gold at once, a slain villager 20 gold and his load; Raiders get three times that. Riders catch villagers who run.

## Looking around
- **See town** shows only towns: one under attack that you do not see, else your Town Center, and with several towns the next one on each tap. It changes nothing that is picked.
- Every jump puts its goal into the free part of the screen, not under a pad or a bar.
- Drag the ground to look around, pinch to zoom. The zoom you leave is where your next match begins.
- **The minimap only looks:** a tap or drag moves the view and picks nobody. A tap near a shrine, the site, a town or a fight shows exactly that. Only with a Scout in your hand does a tap there send him, and what you drag from Army lands there.

## How it ends
- **Goal:** destroy every enemy Town Center, or hold the Sacred Site. It opens at 5:00; the side that keeps soldiers in its ring for 3:30 wins. Leave and the time runs back.
- **Shrines** pay gold every second, and 100 of what you have least each time they are full.
- A beaten rival makes one last charge: "The Wolf's last charge. Everything he has". When it is broken he shows a white flag. "Accept" ends the match and you see his Town Center fall. Play on, and his buildings fall fast but pay nothing any more.

- **The ending:** the place where it was decided, a short clip, then the card beside its last picture. A tap goes straight to the card. The clip is left out when it is not there yet or with Reduced motion.

## Before the match
- **The opening:** one short clip while the game loads, then a gold picture with a tip. A tap skips it.
- **An upright phone** asks to be turned, and after five seconds says how to unlock the rotation.
- **One page:** kingdom, map style, difficulty, Start match. Beside the difficulty stands your best time there, or "Not beaten yet." once you have won on the level below.

## Letting go
- **Villagers and the Scout go after every order**, walking included. A Scout who gets stops by pull up stays for the next one. Whoever was picked before the Scout is in your hand again.
- **Soldiers go by themselves** 10 s after the last order, pick, pull, look round or zoom. Never in a fight, with enemy soldiers near them or on the screen, or under a finger. After a fight the 10 s start again. No word, the rings fade.
- **At once, in peace:** tap the same ground twice, quickly ("9 march there."); tap one of them; draw a box round nobody. In a fight a second tap is one more order.
- **X** lets go at any time.
- Who is let go keeps his orders, what comes next, and the mark on his enemy.
- The next tap that finds nobody says "Nobody picked. Tap Army.", three times a match at most.

## Nobody picked? Tap a job
The right people go, only those with nothing to do. Nobody is picked by it, and Undo takes it back.
- **The dark:** the Scout rides there and waits. A small ring marks the place until he is there. Without one: "No Scout. A Town Center trains one." **A stray sheep:** he fetches it. It walks home by itself.
- **Trees, food, gold, deer:** the idle villagers, up to six at one place. **An empty Farm:** one.
- **A building site without a builder:** the nearest villager. **A damaged building:** its bar opens with Repair first, not while enemies are near.
- **A shrine** that is full or not yours: the three nearest idle soldiers. **The Sacred Site**, once open: the idle soldiers of your largest group.
- **After a raid** one notice names the damaged buildings; a tap on it sends villagers to them.
- **An enemy:** nobody goes: "Enemy Archer. Tap Army, then him."

## Villagers and Scouts by hand
Tap a villager: "Villager picked. Tap food, a tree or gold." Then the tree, mine, animal, field, site or damaged building. Villagers with nothing left to do look for the next source of the same kind near a Town or Camp; there is none: food or gold, whichever is lower, and trees last. A notice says it once ("Gold is used up here", "3 cut wood"); its tap opens Build at Camp.
**The Scout waits for you.** He never rides off by himself; hit, he rides a short way out of it. Tap him, then a place on the map or the minimap; pull up adds a stop.

## Words and settings
One word per soldier everywhere: Warrior, Archer, Rider, Siege. The same in every kingdom; only a rank (Knight, Champion) stands on the line of a held Train card and in the building's bar. Settings: "Hold buttons", "Marks under feet", "Voices", the Guide.
**Voices:** who is picked or sent answers in a word or two, one voice at a time, and is silent when you tap fast. A narrator tells the news.

## Taught
- **First match**, one sentence and one glowing target at a time, always with "Skip": tap Army, the shrine, See town, Villagers, a Warrior, Meet, a stock, the first fight, how to win. A tap that came early counts.
- **In the first minute**, once, until he has done it: "Tap the dark: your Scout rides there."
- **Later, each once, when it is needed** and never during a fight or a raid: House, "Nothing picked? Tap a job", Age up and its plans, idle food, the best answer, Camp, the shrine, the Sacred Site; in a fight: fall back, Save hurt, arrows, "next".
- **Guide:** 12 short entries, in the pause menu and in Settings.
