class_name Slipstream
extends RefCounted
## Slipstream (tow) and dirty air behind other cars.
##
## A car running in the wake of a car ahead pushes through air that is already
## moving, so it has less drag and goes faster down the straights: close up the
## tow is strong, and it fades over about 80 m and to the sides of the wake,
## which widens with distance. Right behind, the same turbulent air costs some
## downforce (mostly on the front wing), so following closely through fast
## corners is harder and the car pushes wide.
##
## compute() works only from where the cars are, how fast and which way they
## point, so it needs no saved state: the host, every client and a restored
## snapshot all get the same numbers. It writes CarState.draft and
## CarState.dirty_air, which CarPhysics reads.

## Share of the drag taken away right behind another car.
const DRAFT_MAX := 0.35
## How far back the tow reaches (m, nose of the follower to tail of the leader).
const DRAFT_RANGE := 80.0
## Falloff with distance: strength = (1 - d / range) ^ this.
const DRAFT_FALLOFF := 1.5
## Front / rear downforce lost right behind another car.
const DIRTY_FRONT := 0.15
const DIRTY_REAR := 0.05
## How far back the dirty air reaches (m).
const DIRTY_RANGE := 25.0
## The wake is the leader's width just behind it and this many metres wider
## each side per 10 m back.
const WAKE_SPREAD := 0.6
## A tow is a high-speed thing: below WAKE_MIN (m/s, 72 km/h) a car leaves
## no wake worth having, from there it builds smoothly to the full wake at
## WAKE_FULL (180 km/h), so it mostly works down the straights. (The drag it
## saves grows with speed squared on top of that.)
const WAKE_MIN := 20.0
const WAKE_FULL := 50.0
## Cars pointing further apart than this (cosine) don't share air.
const ALIGN_MIN := 0.7

## Test hook: false turns the tow and dirty air off everywhere.
static var enabled := true


## Sets draft and dirty_air on every car. skip[i] true (optional): car i
## neither gives nor gets a tow (in the pit lane, out of play).
static func compute(cars: Array, defs: Array, skip: Array = []) -> void:
	var n := cars.size()
	var reach := DRAFT_RANGE + 6.0
	for i in n:
		var c: CarState = cars[i]
		c.draft = 0.0
		c.dirty_air = 0.0
		if not enabled or (i < skip.size() and skip[i]) or c.air_h > 0.05:
			continue
		var fwd := c.forward()
		var my_def: CarDefinition = defs[i]
		var half_len_i := my_def.length * 0.5
		var best_draft := 0.0
		var best_dirty := 0.0
		for j in n:
			if j == i or (j < skip.size() and skip[j]):
				continue
			var o: CarState = cars[j]
			var od: CarDefinition = defs[j]
			var d := o.pos - c.pos
			if d.length_squared() > reach * reach:
				continue
			# Measured along the car ahead's own heading: its wake goes
			# straight back from it, wherever the road goes.
			var o_fwd := o.forward()
			var along := d.dot(o_fwd)
			if along <= 0.0:
				continue
			var align := fwd.dot(o_fwd)
			if align < ALIGN_MIN:
				continue
			var o_speed := o.vel.length()
			if o_speed < WAKE_MIN:
				continue
			# Gap from our nose to their tail.
			var gap := along - half_len_i - od.length * 0.5
			if gap >= DRAFT_RANGE:
				continue
			gap = maxf(gap, 0.0)
			var half_w := od.width * 0.5 + WAKE_SPREAD * gap / 10.0
			var lat := absf(d.dot(Vector2(-o_fwd.y, o_fwd.x)))
			if lat >= half_w + my_def.width * 0.5:
				continue
			# Full wake across the leader's width, fading out to the edge of
			# our car's overlap with it.
			var side := 1.0 - clampf((lat - half_w * 0.5) / (half_w * 0.5 + my_def.width * 0.5), 0.0, 1.0)
			var wake := side * speed_factor(o_speed) \
					* clampf((align - ALIGN_MIN) / (1.0 - ALIGN_MIN) * 2.0, 0.0, 1.0)
			best_draft = maxf(best_draft, wake * pow(1.0 - gap / DRAFT_RANGE, DRAFT_FALLOFF))
			if gap < DIRTY_RANGE:
				best_dirty = maxf(best_dirty, wake * (1.0 - gap / DIRTY_RANGE))
		c.draft = DRAFT_MAX * best_draft
		c.dirty_air = best_dirty


## How much of a full wake a car leaves at this speed (m/s): 0 below
## WAKE_MIN, building smoothly to 1 at WAKE_FULL.
static func speed_factor(v: float) -> float:
	return smoothstep(WAKE_MIN, WAKE_FULL, v)
