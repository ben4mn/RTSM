# Pocket Kingdoms: the controls (version 18, 25 Dec 2026)

What the player sees and does. Numbers in "units" are layout units (48 units is at least 44 CSS px on every phone).

## The idea
**Top runs the town. Left thumb says who. Right thumb says where. The bottom bar buys.** Nothing opens over the middle of the map except the one row of Train, Build or Upgrades, and that stays until you close it.

- **Tap** = do it once. **Hold** = more of it; Train, Build and Age up show their bar while held. **Drag** = send it or put it there. **Pull** (a short, quick stroke with somebody picked): up = this comes next, down = away from the fight.
- **One tap on the map, asked in this order:**
  1. People picked, and one of them fights or an enemy soldier is on the screen: **an order**. One exception: you have touched a single man, he is alone in your hand, and the finger is now right on another soldier of yours, nearer than any enemy: that one is picked instead.
  2. People picked, in peace: one of your own people who stands right under the finger **answers**, with villagers picked a building does too. With somebody else in the hand the finger must be on the man himself. Everything else is an order; a soldier who only walks past takes no tap away.
  3. Nobody picked, and you let go of somebody a moment ago (0.7 s): **nothing** there, and no job anywhere.
  4. Nobody picked, and a row has just placed a building by itself (6 s): open ground means **there instead**.
  5. Nobody picked: **a job**, else a building or a person, else nothing.
  - In peace food, gold, an animal and a Farm are a job whoever is picked: idle people go, and your soldiers stay in the hand. A tree and your own buildings are ground for soldiers.
- **An order never buys or closes anything.**
- **Whoever you send leaves your hand,** unless you watch a fight of theirs. The hand is for the next thing you want to do (see "Letting go").
- **X only lets go.** It says of how many: "9 picked". It closes no row.

## Layout
Screens that count: the opened Duo (844x651) and iPhone 15 to 18 in landscape (about 727x371 to 847x390 inside the notch). Smaller and folded ones only have to keep working. Margin 8, gap 6. **Every place is fixed.** A button may be absent until it is useful; it never moves, and its place never means something else.

| Part | Place | Contents |
|---|---|---|
| **Town strip** | top left, 48 tall | Food, Wood, Gold (stock large, below it the word and the villagers on it), Homes ("24/50"), Age up, called "Upgrades" from Age II on |
| **Top right** | 48 tall | pause with clock; left of it the Sacred chip, from one minute before the site opens ("0:56 Opens", "3:12 Theirs") |
| **Minimap** | under pause | a diamond turned like the field, box 144x90, on an opened Duo 176x110. While they fight behind it, or enemies come, its ground turns see-through and the dots stay |
| **Notices** | under the strip, left, 48 tall | at most two, side by side. The raid notice stands first |
| **Bell** | left edge, under the raid notice | "Hide villagers" / "Back to work" |
| **Offer** | left edge, in the notice row | "Accept. The Wolf surrenders", only when the rival gives up |
| **Undo** | top strip, left of the Sacred chip, 114 wide, down to 80 in two lines; in a fight a round arrow | names what it takes back: "Undo House", "Undo Gold camp", "Undo 1 to Wood"; for 8 s. A small clock beside the name: it still waits |
| **Pad** | bottom right, 2 columns x 2 rows of 54x52 | top: See town, Army. Bottom: Train, Build |
| **Squad pad** | bottom left, 2 columns x 3 rows of 54x50 | top: Save hurt, X. Middle: Archers, Riders. Bottom: Warriors, Siege. X is there only while somebody or a building is picked, Save hurt through every fight you watch and while somebody in view is badly hurt |
| **Bar** | bottom, between the two pads | one row of cards: Train 7, Build 8, Upgrades 8. The two plans of the next age stand above the right end of Upgrades |
| **Line** | just above the bar, or at the bottom | one short sentence. During lessons a plate with "Skip" or "OK" |

**Taps that come late or early.**
- A place where a button stood a moment ago stays deaf for 0.7 s: the tap neither buys nor orders a march.
- **What comes up by itself** (X, Save hurt, a notice, a new card) lets the finger through to the map for the first 0.3 s: you meant what was there before. A button whose meaning has just changed is deaf as long; the offer to surrender for 0.7 s.
- **Right after a button has moved the picture** (0.35 s) a quick tap still means what lay there before: the thumb was on its way.
- X lets a tap through as long as an enemy walks under it. Once it has let them go, its place means nothing for 2.5 s, or a second tap on it would pick somebody. An enemy there still counts.
- **A tap that only lacks money waits:** the card wears a small clock, the line says what is missing, and it is bought when the money is there, for up to 20 s, the oldest first. The next age waits without a limit and holds up none of the others. Up to three wait at once.
  - **Every tap on a unit is one more.** The badge counts them, Undo takes them back one by one. On a building, an upgrade or an age a second tap buys it if the money is there, else takes it back.
  - A building placed by hand stands on the map as a shadow until it is paid.
  - Whoever spends what the oldest one lacks is told: "That delays Age III."

**Touches.** Each visible button takes touches on itself and 6 units around it, and where it stands at the edge of the screen, all the way out to that edge; an open bar its cards, the gaps between them and the strip below. A finger on the narrow edge round a button presses that button. Everything else belongs to the map. A finger that rests on a button never blocks another finger.

**Look.**
- **Gold fill: do this now.** While your soldiers fight on the screen only the bell may be gold; the others wait with a thin gold edge.
- **Parchment fill with an X, "Close":** the button whose row is open.
- **Light edge:** these soldiers are picked. Not picked: dimmed.
- **Mint star:** the best answer to the soldiers you have seen. **Mint dot or edge:** new since the last age. **Small plus:** this card builds the building first.
- **Cards of a later age** are not drawn. Their places stay free; a tap there does nothing.
- One layout for all cards: name on top, picture left, prices right, progress along the bottom edge, number queued in the corner. A price you lack is light red and underlined.
- Ages are called Age I, Age II, Age III everywhere.

## The town (top strip)
- **Food, Wood, Gold:** tap sends everybody who stands idle there; with nobody idle, one from the job with most villagers. Hold: one more every 0.3 s. A small villager flies to the chip and Undo says what happened. The last one on a job stays. "+3" in the corner of the stock you need most: so many stand idle.
- **Homes:** tap builds a House near home. Gold when three places or fewer are left and no House is on its way. "+20" while one is being built.
- **Age up / Upgrades:** opens the Upgrades bar. The ring fills towards the price and shows the progress while the age runs. The small number says how many upgrades you can pay now.

## Buying (bottom bar)
**Two ways, both work.** Hold the button, tap cards with the other thumb (or slide onto a card and lift), let go: the bar is gone. Or tap the button: the bar opens and stays.
- **No row leaves by itself.** Its button says "Close" and closes it; another row takes its place. Orders on the map, X and a building placed by hand leave it open.

**Train** (7 places): Villager, Warrior, Archer, Rider, Siege, Meet, Hire.
- Tap trains one at the building that is free first, from anywhere, whoever is picked. Hold keeps training.
- Its building is missing: the card is that building ("+ Range") and a tap builds it near home, then "Coming". "No room": build a House.
- **Quicker: pull a type button up** (Archers, Riders, Warriors, Siege). One more of that kind, the same as a tap on its card, from anywhere, whoever is picked. Your hand, the view and an open row stay as they are; with soldiers in your hand the next tap on the map is theirs, also when a building was placed. A plate says what you get before you lift: "+1 Archer", "+ Range", or why nobody comes: "No room", "Full", "Range coming". A small number in the corner of the button: so many are in training or wait for money.
- **Meet:** where new soldiers go. "At town" or "At army"; tap switches. The army is the group that fights, else the large group nearest to the enemy's town; two men at a shrine are none. Who is on his way keeps to the group he was sent to while it stands nearer to the enemy. Drag the flag to the map or minimap: there. When the army falls it goes back to town.
- **Hire** (from Age II): one soldier for gold alone, here in 5 s. It is bought now or not at all: "Hire costs 125 gold: 35 more gold". It never waits and holds nothing back. 100 gold; each one makes the next 25 dearer, and every 30 s it falls by 25 again. The card shows what the next one costs. It sends what beats the enemies you saw.

**Build** (one row): House, Farm, Camp, Town, Barracks, Range, Stable, Tower. The Smithy comes with Attack or Armor, the Workshop with Siege: a tap there builds it.
- Tap builds near home at once; the nearest free villager goes, the camera stays. **What finds its place by itself keeps away from a fight:** 14 tiles from enemies you see and from a raid that was told, else at the next safe town: "Range placed at 2nd town." There is none: "No safe place near home. Drag it onto the map." A place you choose yourself is always allowed.
- **Placing a building empties your hand,** so that the next tap can move it. Only soldiers whose fight you watch stay, and then the line offers no move.
- **Not there? Tap where it should stand.** For 6 s, with nobody picked, the next tap on the map moves it, also a tap on one of your people: "House moves there." The whole price comes back, the same villagers build it, one Undo takes it away. The dark still means the Scout. Any button except the pad and the small map ends it, and so does picking somebody or sending somebody to a job.
- **The Camp card names what it is for** and shows its picture: "Wood camp", "Gold camp", "Food camp". A tap puts it where it is needed most: at the source you asked for, for what a waiting order lacks, for a crew whose trees run out, for one that walks far, else for the stock you have least of. Always at a source you can see near home that holds clearly more than the Camp costs; only a source you asked for, or the last trees running out, sends somebody farther. One or two who walk far get no Camp, three do. What it offers stays the same while the row is open. Gold fill when it saves them a long way.
  - **After the tap the card keeps the name of that Camp** as long as you can move it. One more tap pays nothing and shows the next one: "Next: a Gold camp. Tap again to build it."
  - The line: "Gold camp placed. Tap the map to move it.", after a few times only "Gold camp placed." Off the screen, or under a button, it says where: "Wood camp placed beside 3 villagers.", "Gold camp placed under the small map."
  - While the row is open a tap on trees, gold, berries, deer or a boar moves the fresh Camp beside them: "Camp moves to the berries." Is it as near as it can be, the line says so. With the row closed such a tap is a job, unless the source is too far from home: then the Camp moves there. Open ground moves it in both cases. A stray sheep is always the Scout's.
  - Trees nobody sees yet: "Wood camp: the crew goes there first". The same tap turns the crew.
  - **Then the nearest source in sight without a Camp of its own.** For 30 s after a source is used up the Camp is for that kind. What the card showed when your thumb came down is what you get.
  - Nothing fits, and the card is only "Camp": a tap lights it, and the line says why: "Every source has a Camp. Tap a place.", "Nothing near needs a Camp. Tap a place.", "No source in sight near home. Tap a place." or "Enemies are too near. Tap a place."
- **A lit card you leave** says so: "Camp not placed."
- **Town:** a tap finds the place by itself: free gold with food or wood beside it, 14 to 28 tiles from home. It moves like any other. Without such a place the card lights, then tap the map.
- **Tower:** a tap lights the card: "Tap where the Watch Tower should stand."
- **A Farm that starts by itself** names its price ("No food in reach: a Farm, 60 wood.") and has its own Undo; after that none starts for a minute.
- Any card can be dragged onto the map: a ghost rides above the finger, let go to build, over the bar to cancel. Meanwhile the other cards fade away.
- A picked villager is the builder. Several buildings in a burst go to one builder, one after the other.

**Upgrades** (one row, every card always in its own place): Warriors, Archers, Riders, Attack, Armor, Farms, Tools, and the kingdom's own. Above the right end the two plans of the next age, each with what it brings and its price. In Age I they are the whole bar.
- Each card says what it does ("+3 attack"), its price and how long it takes. Its building is missing: a tap builds it. Upgrades never stop training. At a busy building the next one waits its turn.
- **Each age asks for a plan**, and a tap on the plan buys the age. Age II: *Raiders*, two Riders at once and triple loot, or *Settlers*, the second Town at half price. Age III: *Besiegers*, one Siege at once, Siege and Workshop at half price, or *Guardians*, three Warriors at once and the Sacred Site wins after 2:00 instead of 3:30. The rival chooses too, and a notice says what.

**A building** (tap it in peace, or with nobody picked): what it makes, its upgrades, its special order (Bell, Out, Levy, Send builder), **Repair** first when it is damaged, "Cancel last".

## Fighting
- **Army and the type buttons take whom you see:** those in view and who stands beside them; for Army those a button hides are in view too. **Army means the main army:** fewer in view than half of the largest group elsewhere are not meant, unless they fight. One or two who fight before your eyes come along with it, and the view stays: "7 picked. 6 are elsewhere." Nobody in view: the largest group that fights, else the largest; one that stands a little outside the picture comes before a larger one far away, for a type button unless that is more than twice as large, for Army only when they are equal. **A type button takes that kind only, by the same rule:** one Archer among a few others in view, away from home, is not meant, those of the main army are; Archers who stand there alone are a party of their own. While three or more of a party fight in view, only that party is meant, and one or two who stand by themselves are left out. **Hold: everyone who is free**, wherever they are. The number: how many are picked of all alive, "6/20". Light edge: a tap would pick exactly those in your hand. Soldiers who arrive later stay out of the hand. **Who is on his way elsewhere is left alone:** a smaller part that you have sent more than ten tiles from where the others stand: "16 picked. 4 ride on."
  - **Two thumbs:** one lies on Army or a type button, the other taps the map, an enemy or the small map: those go, and nobody stays in your hand. Every further tap sends them again, as long as the thumb lies there. It works with pulls too, and whichever finger lands first.
  - **Guards stay on guard:** up to three in the ring of the Sacred Site and up to three at a shrine, or on their way to it and not in a fight, are left out while at least twice as many others are there: "9 picked. 3 stay at the Site." Resting men are left out, too. **Hold once more: everybody**, guards too. Guards you picked yourself stay in your hand, and pulled down everybody leaves.
  - **In a fight the view stays,** but when some of those you pick fight under a button or the small map, the picture moves just far enough at once. Tap the button once more: it stays, and a second tap on the same type button takes the others of that kind as well, wherever they are: "5 more Riders picked." Tapped twice in a hurry, or after an order, it only makes sure of those here. A double tap goes to a group that fights elsewhere. When those in your hand fight out of view, the tap first leads to them.
  - **In peace one more tap, not in the same hurry, leads to the next group**, and round. When the line has said "Tap Army again to see the others.", the next tap does that, also after an order in between.
  - **A small eye** on Army or a type button: the tap moves the view to them. Without one it stays, also when they are elsewhere: you look at enemies, a fight, other soldiers of yours, or have just gone there yourself, and that is where you will send them.
  - **Drag** Army or a type button onto the map or minimap: they march there. Onto an enemy: they attack it. Onto your Town Center or Tower: they go inside.
- **Type buttons:** there for the rest of the match once you have had two kinds of soldiers.
- **Map:** tap ground = march there and fight what you meet. Tap an enemy = attack it, now, everybody who is picked, also who is winning a fight of his own. **A building seen before** can be tapped like any other, also under the grey: they march there and attack it. On a building's picture you mean the building, unless an armed enemy stands within a finger's width or has just fallen there: then the next one is meant, or the ground. Whom the building hides you must hit himself; his outline is he. A shrine and the Sacred Site count before the men who stand on them. Where they fight at close quarters the armed enemy within 8 units of the finger is meant, not the villager beside him. Siege goes on hitting its building when the others go for a man, or march to a place within ten tiles, and the line says so: "6 march there. 2 Siege stay." Is another building of his at that place, Siege goes for that one with the others. The enemy you gave them wears a pointer and a health bar as long as somebody goes for him, also after you let go of them.
- **Pull up**, or rest the finger until the ring is full ("Next"): that place or enemy comes next, after what they do now. Its flag stays for a moment, also with nobody in your hand. At a shrine or the Sacred Site they take it first, a Scout too, unless the next one is a man: he would be gone.
- **Pull down on your men, on an enemy beside them, on Army or a type button: they fall back.** They run about ten tiles toward home, around the enemies you know, turn and fight again. Within 14 tiles of a town they run right into it. Pull again to go farther. The line: "14 fall back. Pull again to go farther." In a fight a hasty pull down that begins near your men may be long and lean to the side; with an enemy only in sight such a stroke is a look round. One that begins away from them and is longer than 110 units only moves the picture; the line then says how: "Pull Army down: they fall back." **Nobody picked?** A pull down on one of yours who fights, or was hit a moment ago, does it for him and those around him, and nobody is picked by it.
- **Pull down on any other place:** they run there and do not fight on the way. **A tap behind a fight** does the same for those who fight, the others march ("2 run, 9 march."). Warriors and Riders alone run from two and a half tiles on; with Archers or Siege among them it takes four, nearer they step back and go on shooting. **Away from home fewer than eight Riders by themselves run to any side,** through the enemies and past his buildings too, if no armed enemy stands at that place. In every town of yours they are defenders like all the others. Men outnumbered two to one flee home through them. When you call others to help, those who fight go on fighting. Only armed enemies make a fight. Within 8 tiles of an enemy building or of other armed enemies a tap does not run: it is an attack, and so is one through the enemies or on towards their town. On the way home only his Town Centers and Watch Towers count, not his Houses and Camps. **Who runs forgets the shrine or the Site he was sent to.** But in the middle of his buildings a tap that leads clearly away from them runs too, and so does one towards home out from under his arrows. **Eight or more who fight at his Town Center are there to take it:** for them only a tap towards home runs, one farther into his land is a march. A pull down always runs. In peace a pull down after a rest draws a box.
- **Save hurt 3:** those in view, and those in your hand wherever they are, with a red health bar run home and heal, the rest stay and fight, and so does Siege. It works without anybody picked. They wear a red cross and Army leaves them alone until they are healed, for 45 s at most. Enemies at home call them out only from half their health on. They run around enemies and arrows you know, not through them. The button stands there from the first blow. Pressed before anybody is red it takes those who have lost four tenths of their health; there are none: "Nobody here is badly hurt."
- **Healed men go back to the army by themselves** while Meet says "At army": three together, or after 12 s, and not while enemies are near them. "3 healed, back to the army." Pick one before he leaves and he stays with you.
- **Marching:** with no enemy in sight Warriors and Archers go 1.4 times as fast, Riders 1.2 times, and Siege keeps pace with the men on foot. The moment an enemy who fights is in sight, all walk. **Who is sent together arrives together,** also at an enemy building: whoever is far ahead waits about 14 tiles before the goal until two thirds are there, 25 s at most. "4 wait for the other 11." The same tap again sends them on, and nobody is stopped twice for one place. Nobody waits when an enemy is in sight, when friends already stand or fight there, when the others come from another side, when a shrine of yours is being taken, when he is about to win at the Sacred Site, or in your own town. Nor does anybody wait on the way to a shrine or the Sacred Site where no enemy soldier is seen, and to such a shrine everyone goes at his own pace: the first one there takes it. A Site the enemy holds and nobody sees is not free. Siege stays a little behind the men.
- **Everyone takes his own place** around the man or along the wall he strikes. The fallen fade after 2 s.
- **Whose is it?** Buildings wear the colour of their owner's men, roofs too, and each has a small flag, also under the grey. The same kingdom twice: yours are blue, his red. His building site has a red bar. **Enemies stand on red ground.** A dashed ring shows how far his arrows reach, while soldiers are picked and whenever one of yours comes near it. Seen from far away only the badly wounded, the enemy you gave them and a single picked man have a health bar.
- **They think for themselves:** who stands idle helps friends who fight near him and defends people and buildings struck beside him. **In their town they watch all of it:** when raiders have struck for 3 s, three men go for each of them and come back to their places. They stay when they are fewer, and against more than eight: that is your decision. Who stands in the ring of a shrine or the Sacred Site stays there. Nobody hunts what he cannot catch: after 4 s he turns back, to the building he was at if there was one. When the man they were sent at slips out of sight they go to where he was last seen, and then back to that building, or on to what you told them to do next. Sent after a man, fewer than eight stop where the arrows of his town begin; who fights there already counts. In an enemy town they take one building after another. An army of eight or more on its way to a building does not leave a soldier right beside it alone: up to three take him on, the others walk on; when he strikes back, those near him help. Who was told to fall back or run, rests, or waits outside a town stays; back in his own town he is himself again after 10 quiet seconds. Nobody runs through a crowd that blocks him: he goes around, and also around towers and Town Centers you have seen.
- **Names:** a soldier who has felled three (an Archer five) gets a name and a star and is healed at once.
- **Behind roofs and trees:** a building or a tree with men behind it turns see-through, and they get an outline.
- **Box:** hold the ground, then drag. Soldiers if there are any in it, else villagers, whoever was picked before.
- **Charge** has no button: French Riders gallop at whom you send them, then rest 22 s.

## Raids
- **Voices:** a horn, then one sentence: "Our town is under attack!" A raid that goes on is told once.
- **Notice** the moment enemies come: it names the place. "5 enemies at home", "at 2nd town", "at your workers", "at the north shrine", "at the Sacred Site", "at your Barracks", "at your 7 soldiers". A Scout alone is a quiet one: "Enemies at your Scout". Tap: the view shows the fight, and what is struck, in the free part of the screen, at home the raider nearest to what he strikes, and the soldiers there are picked, except those who march elsewhere; they stay picked while enemies are near. **Whom you had just picked stays in your hand,** when they are more than those there and not in a fight themselves: "Your 3 are far away. Tap an enemy to call them." Nobody there: the line says how to call them. Too few there: "2 here. Tap Army to call 5." Too late: "North shrine: they lost 3, you none.", or "They are gone."
- **Back:** after that tap the card reads "Back, to 15 soldiers" for 10 s. A tap returns the view and the people you had in your hand, without those you have sent elsewhere since. It stays when you pick somebody else there: do one thing, then go back. A new raid takes the card at once. **See town, tapped while you watch a fight, leaves the same card,** also with nobody picked.
- A notice that another one has just replaced still answers for half a second: a tap means the one you saw.
- **Bell**, with every notice that names a town: "Hide villagers", then "Back to work", which turns gold when the raiders are gone. It works wherever you look. Villagers also run into Watch Towers.
- **The rival raids, too.** On Medium, and on Hard while his own town is safe, two to four Riders or Warriors may come round the edge of the map to your villagers while your army is away, first at about 2:00 to 3:00. A Watch Tower or five soldiers at home turn them round. The bell hides the villagers; then they burn a House, Farm or Camp. On Easy a few men visit you from 2:30 on, with a horn; have you eight soldiers earlier, two or three come from about 1:25.
- **Loot:** setting fire to a House, Farm or Camp pays 40 gold at once, a slain villager 20 gold and his load; Raiders get three times that. Riders catch villagers who run. The gold rises where it was earned: "+150 loot". A raid that killed three or more is summed up: "Raid: +260 gold. 10 villagers. You lost 4".

## Looking around
- **See town** shows only towns: one under attack that you do not see, else your Town Center, and with several towns the next one on each tap. Soldiers in your hand leave it: what you do at home is for others. A Scout or villagers stay.
- Every jump puts its goal into the free part of the screen, not under a pad or a bar. Soldiers get more room on the side where enemies are, else where they go. A fight on the screen that lies under buttons glides out from under them once no finger has touched the screen for 2.5 s, also with nobody picked, but not while you buy or place something.
- Drag the ground to look around, pinch to zoom. The zoom you leave is where your next match begins.
- **The minimap sends whom you have just picked.** With soldiers or the Scout you have picked, or a thumb on Army or a type button, a tap there means the same as a tap at that place, also in a fight. **After their first order the first tap there looks,** while they stay in your hand, and the line says "Tap there again: 22 go." A second tap on the same place sends them. Only a tap on a town of yours calls them home at once. A small flag in your colour shows for a moment where they go. Its edge is bright while a tap would send. With nobody picked, or villagers, it looks, and so it does while a building waits for its place.
  - **A short, quick stroke** there is a pull: up = this comes next, down = run there. Down runs only while one of them fights or an enemy soldier is near, else it looks. For 5 s after you sent them a stroke up still means them. A plate says "Next" or "Run". A slow, long or slanting drag moves the view; the first two times a tap sends somebody the line says so.
  - A tap near a shrine, the site, a town, a Camp of his or a fight means exactly that place. For people you send, a town only from close by, and a place they hold already only when you hit it. For soldiers a shrine counts from farther away than all others, and until a minute before it opens the Sacred Site only when you hit it. What you drag from Army lands there.
  - A finger that lands up to 10 units beside the diamond still means it, unless an enemy stands there.

## How it ends
- **Goal:** destroy every enemy Town Center, or hold the Sacred Site. It opens at 5:00; the side that keeps soldiers in its ring for 3:30 wins. Leave and the time runs back, and a notice says so: "Nobody is in the ring. Its clock runs back".
- **Shrines** pay gold every second, and 100 of what you have least each time they are full, if a soldier stands in the ring. What it will be is settled the moment one is full: "North shrine full. Send a soldier: 100 food".
- A beaten rival makes one last charge: "The Wolf's last charge. Everything he has". When it is broken he shows a white flag. "Accept" ends the match and you see his Town Center fall. Play on, and his buildings fall fast but pay nothing any more.

- **The ending:** the place where it was decided, a short clip, then the card beside its last picture. A tap goes straight to the card. The clip is left out when it is not there yet or with Reduced motion. The card names the fight that decided the match, or the biggest one. After a win the large gold button is the harder rival, otherwise Rematch.

## Before the match
- **The opening:** one short clip while the game loads, then a gold picture with a tip. A tap skips it.
- **An upright phone** asks to be turned, and after five seconds says how to unlock the rotation.
- **One page:** kingdom, map style, difficulty, Start match. Beside the difficulty stands your best time there, or "Not beaten yet." once you have won on the level below.

## Letting go
- **Whoever you send leaves your hand at once,** with every order. The line says what they do: "9 march there." For 5 s a pull up still gives them the next stop.
- **Soldiers stay only for a fight you watch:** one of them on the screen was hit a moment ago or strikes somebody, or an enemy soldier is within ten tiles of them, or you send them at a man that near. An enemy elsewhere on the screen keeps nobody. Whom a held button took and whom you send out of the picture leaves in any case; who falls back stays.
- **Whom you never picked leaves too:** a tap on an enemy with nobody picked sends those who are there, and nobody is in your hand afterwards.
- **By themselves** they go 4 s after their last order or their fight, and 7 quiet seconds after you only picked them. Never under a finger. Looking round keeps those you only picked: you look for their place. No word, the rings fade.
- **See town** lets soldiers go.
- **By hand:** X; tap one of them; draw a box round nobody.
- Whoever was picked before the Scout is in your hand again only in a fight.
- With a mouse the selection stays, as on every computer.
- Who is let go keeps his orders, what comes next, and the mark on his enemy.
- The next tap that finds nobody says "Nobody picked. Tap Army.", three times a match at most.

## Nobody picked? Tap a job
The right people go, those with nothing to do first. When nobody is idle, one leaves the job with the most hands. Nobody is picked by it, and Undo takes it back. When nobody can go, the line says why.
- **The dark:** the Scout rides there and waits. A small ring marks the place until he is there. Without one: "No Scout. A Town Center trains one." **A stray sheep:** he fetches it. It walks home by itself.
- **Trees, food, gold, deer:** the idle villagers, up to six at one place. **On the picture of a source you mean the source,** also when somebody works, walks or stands in front of it. **Every further tap on the same source sends one more:** "6 villagers work there already.", "Everybody works on gold already." Only a quick double tap on somebody in front of the source is the man. An animal under the finger counts before your man who only stands beside it. **An empty Farm:** one. More than 14 tiles from every Town Center and Camp: "Too far from home. Build a Camp there first.", and for 30 s the Camp card means that very place.
- **A boar:** up to three idle soldiers, also those on their way back from another boar, else four villagers. Soldiers in your hand hunt it, too. They fight enemies they meet on the way, and afterwards go back to where they stood, or on to the stop you pulled up for them.
- **A building site without a builder:** the nearest villager: "1 villager builds the House." The next tap opens its bar with Cancel. **A damaged building:** its bar opens with Repair first, not while enemies are near.
- **A shrine** that is full or not yours: the three nearest idle soldiers. **The Sacred Site**, once open: the idle soldiers of your largest group.
- **After a raid** one notice names the damaged buildings; a tap on it sends villagers to them.
- **An enemy, or a building of his:** the soldiers who are within 12 tiles of it or on their way there attack it: "4 attack the House." So the hand may be empty while they go from House to House. The army is never called across the map by it. Nobody there: "Enemy Archer. Tap Army, then him."

## Villagers and Scouts by hand
Tap a villager: "Villager picked. Tap food, a tree or gold." Then the tree, mine, animal, field, site or damaged building. Villagers with nothing left to do look for the next source of the same kind near a Town or Camp; there is none: food or gold, whichever is lower, and trees last. A notice says it once ("Gold is used up here", "3 cut wood"); its tap opens Build at Camp.
**The Scout waits for you.** He never rides off by himself; hit, he rides a short way out of it. Tap him, then a place on the map or the minimap; pull up adds a stop.

## Words and settings
One word per soldier everywhere: Warrior, Archer, Rider, Siege. The same in every kingdom; only a rank (Knight, Champion) stands on the line of a held Train card and in the building's bar. Settings: "Hold buttons", "Marks under feet", "Voices", the Guide.
**Voices:** who is picked or sent answers in a word or two, one voice at a time, and is silent when you tap fast. A narrator tells the news.

## Taught
- **First match**, one sentence and one glowing target at a time, always with "Skip": tap Army, the shrine, See town, Villagers, a Warrior, Meet, a stock, the first fight, how to win. A tap that came early counts.
- **In the first minute**, once, until he has done it: "Tap the dark: your Scout rides there."
- **Later, each once, when it is needed** and never during a fight or a raid: House, "Nobody picked? Tap a job", Age up and its plans, idle food, the best answer, Camp, the shrine, the Sacred Site; in a fight: fall back, Save hurt, arrows, "next". When Train has been opened twice for soldiers: "Without Train: a quick pull up on Archers."
- **Guide:** 12 short entries, in the pause menu and in Settings.
