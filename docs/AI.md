# AI drivers

Code: `modules/ai/`. Drivers: `modules/ai/data/drivers.json`.

## Traits

Every driver has eight traits from 0 to 1 (`DriverTraits`):

| Trait | What it does |
|---|---|
| pace | How much of the grip limit they use in corners and how late they brake. Slower drivers are also more patient with the throttle out of corners. |
| consistency | Lap-to-lap variation (only ever slower than their best) and how often they make mistakes. |
| aggression | A style, not a skill: shorter following gap, later braking, more kerb use, bolder passes and blocks, slightly more mistakes. |
| overtaking | How often they commit to a pass, and how long they keep at it. |
| defending | How often they cover the inside of the next corner when a car is right behind (one steady move, never under braking, never across a car that has already pulled alongside). |
| tyre_management | Backing off when tyres run hot, to bring them back into the window. |
| wet_skill | How much of the wet grip loss they cope with; low wet skill means extra margin and more mistakes in the wet. |
| composure | How well they avoid mistakes with a car right behind or alongside. |

Older files using `skill` and `racecraft` still load (skill = pace, racecraft = overtaking and defending).

## How the AI drives

- **Racing line:** the track's racing line (the fastest line for a GT3 car, see docs/ARCHITECTURE.md, Track data), squeezed a little towards the centre so it keeps its shape (wide entry, late apex, out to the edge) with room to spare at the edges.
- **Braking:** the plan allows less braking while the car is still turning (friction circle), so it slows before the second part of a chicane instead of running wide.
- **Speed:** a grip-based plan of corner speeds and braking points for its own car. The AI learns that plan during the race in 32 m sections: a section where it slid or ran wide is taken a little slower next time, a clean one a little faster, up to the driver's limit. New cars, tracks, physics changes and weather need no hand tuning.
- **Straights and the tow:** on a real straight (bend radius over 1 km, `STRAIGHT_CURV`) the target is out of reach (`STRAIGHT_SPEED`), so the car stays flat out to its own top speed, faster in another car's slipstream (`Slipstream`, physics). Before ai 1.11.0 the 95 m/s cap times the grip scale made it lift early on long straights (a Hypercar topped out at 297 km/h at Monza, now 308). Bends keep the 95 m/s cap. In a tow it aims a little lower in braking zones (`TOW_BRAKE_CAUTION`: less drag to slow it, less front downforce). It takes the dirty air in corners as it comes: the per-section learning adjusts (a corner-speed caution there made the Monza test race messier, not cleaner).
- **Live grip:** tyre temperature, wet track (`SimEnvironment.grip_factor`) and darkness change what it dares. With full damage it also drives to the grip the damage has left (suspension, punctures, lost bodywork, bent steering) instead of pushing a broken car off lap after lap.
- **Car control:** besides catching a slide, it catches the car starting to rotate on its own (more yaw than its path asks for), mostly under hard braking when the rear goes light: a touch of opposite steering and a little less brake. Without this, cars wandered off with the wheel straight (Parabolica at Monza). Not on loose rallycross surfaces, where sliding is the point.
- **Off the line:** when it is off the racing line (passing, defending, alongside) it brakes for the radius it is actually on (a corner taken d m to the inside has radius R - d), keeps 0.8 m more room to the edge than the line's room, and lifts sooner when it runs wide of its aim on an exit.
- **Starts:** off the line each car holds its grid lane (its spot across the track) until the braking zone of the first corner, so the field goes two wide into turn 1 instead of filing onto the racing line, and follows the car ahead nose to tail rather than leaving a braking gap. Aggressive starters (chance 0.15 + 0.8 x aggression squared) floor it and spin the tyres, losing a little; the others feather the throttle when the rears spin.
- **Racing room (fair racing):** a car counts as alongside from the first bit of overlap (its nose level with our rear wheels), and the AI keeps 1.1 m clear of it. It holds that gap at its steering aim point too, so it never follows the racing line across the track into a car on the inside (turn-in) or the outside (exit). Demolition Derby is exempt: contact is the point there. `tests/racecraft_corners.gd` puts a car that ignores traffic on the AI's inside at every corner and counts contacts; `test_ai_racing_room` checks there are none.
- **Racecraft:** follows at a gap, picks a side (usually the inside of the next corner) and commits to a pass (through corners it only moves off the line once it is within about 20 m of the car, on straights straight away; it gives up when the room on that side runs out in the next 40 m), leaves racing room alongside (the car further back lifts if there is no room), covers the inside when attacked, moves over for leaders lapping it, and reverses out when stuck (never backing out into a car that is coming). The opening lap is calmer.
- **Rejoining after an off:** a car that has gone off the road waits beside the track, rolling along just beyond the kerb, until the cars coming up behind have gone by (it wants a gap that grows with how fast they are closing; aggressive drivers accept a smaller one, and the longer it waits the less fussy it gets, so a long train can't hold it forever). Then it comes back on along the edge it went off on and holds that edge until it is up to speed (or 400 m), so it never crosses the racing line in front of another car, and drifts back to the line gently. `AIDriver.rejoin_side` is the side it is rejoining from (0 = racing). Probe: `tests/rejoin_probe.gd`.
- **Mistakes:** now and then it brakes too late or runs wide. More often under pressure, at night, in the wet and for aggressive drivers. `AIDriver.MISTAKE_RATE` is the normal rate (0.6 of the rate before ai 1.9.0), and the race setting "AI mistakes" (`RaceSettings.ai_mistakes`: Never 0, Rare 0.5, Normal 1, Often 1.7, Chaotic 3) multiplies it (`AIDriver.mistake_scale`).
- **Overdriving (ai 1.12.0):** apart from mistakes, a driver now and then takes a corner with too much pace: in the corner it keeps finding more speed (up to `PUSH_EXTRA`) until the car slides past the grip limit (tyre smoke), lifts and catches it a little later than usual (`PUSH_SLIP`). Chance per section with a corner ahead `PUSH_RATE` x (1 - consistency)^1.5, more under pressure (less with composure) and for aggressive drivers, x the "AI mistakes" setting (Never = none): about 0.5 a lap for a consistency 0.8 driver, 0.05 for the best. Pushed sections are not learned from. Tuning: `tests/push_probe.gd` (one car pushing every corner) and the push and smoke counts in `tests/incident_report.gd`.
- **Team radio:** rare messages (tyres, traffic, mistakes, weather, opening plan) through `RaceSim.post_event` when the race module has it.

`AIDriver.mood` says what a driver is doing right now: RACING, ATTACKING, DEFENDING, YIELDING, MISTAKE or RECOVERING.

## Difficulty

The host's **AI difficulty** (`RaceSettings.ai_difficulty`, 0 to 1) shifts every skill trait while keeping each driver's character: Rookie 0.25, Amateur 0.5, Pro 0.75 (drivers as written), Expert 0.9, Alien 1.0.

## Adding a driver

Add an entry to `drivers.json` with a unique `id`, a `name`, `number`, `nationality`, `age`, `team`, `style` (a label), `potential` (for future careers) and `traits`. No code needed.

## Tuning tools

- `tests/debug_ai.gd`: solo laps per car (`-- [laps] [pace] [car filter] [track]`).
- `tests/incident_report.gd`: what brings out the flags, over AI races with full damage (`-- [tracks,comma] [seeds] [cars] [laps] [class]`): yellows by reason, VSC, safety cars, contacts, offs, spins, retirements, average best lap. `INCIDENT_VERBOSE=1` lists each event, `INCIDENT_TRACE="Driver Name:from_s:to_s"` traces one driver. Over 18 races (9 tracks x seeds 0 and 1, 20 GT3s, 5 laps): v0.10.0 had 329 yellows, 18 VSC, 6 safety cars, 18 retirements, 594 offs; ai 1.9.0 had 22 yellows, 1 VSC, 1 safety car, 0 retirements, 29 offs, with best laps as fast or faster. Since running wide goes past the room (`MISTAKE_WIDE_M`), Brands, Monza, Spa and Zandvoort (seed 0) give 16 yellows on "AI mistakes: Normal" and 29 on "Chaotic", with no VSC or safety car in either.
- `tests/ai_race_report.gd`: an AI-only race with passes, contacts, offs and mistakes per driver (`-- [cars] [laps] [seed] [difficulty] [wetness] [trace driver] [trace from s] [class] [track]`).
