extends RefCounted

enum State {
	NONE, STAGGER_WEAK, STAGGER, STAGGER_HEAVY, STUN, KNOCKBACK,
	KNOCKDOWN, LAUNCH, RISE_FROM_KNOCKDOWN, RISE_FROM_LAUNCH, GUARD_BREAK, UNHORSED,
}
enum Armor { NONE, STAGGER, ALL }

const STUN_DEFAULT := 1.5
const KNOCKBACK_LOCK := 1.0
const MOUNTED_HEAVY_TIME := 1.66
const LAUNCH_AIR_TIME := 0.56
const LAUNCH_HEIGHT := 0.94
const GUARD_REGEN_DELAY := 1.5
const GUARD_REGEN_RATE := 25.0
const TIMES := {
	State.STAGGER_WEAK: 0.67, State.STAGGER: 1.0, State.STAGGER_HEAVY: 1.33,
	State.STUN: STUN_DEFAULT, State.KNOCKBACK: 2.2, State.KNOCKDOWN: 2.1, State.LAUNCH: 1.3,
	State.RISE_FROM_KNOCKDOWN: 0.85, State.RISE_FROM_LAUNCH: 1.65,
	State.GUARD_BREAK: 5.0, State.UNHORSED: 1.0,
}
const STAGGER_PUSH := {State.STAGGER_WEAK: 0.0, State.STAGGER: 0.8, State.STAGGER_HEAVY: 1.5}
const GUARD_COST := {
	State.STAGGER_WEAK: 10.0, State.STAGGER: 20.0, State.STAGGER_HEAVY: 35.0,
	State.STUN: 30.0, State.KNOCKBACK: 45.0, State.KNOCKDOWN: 60.0, State.LAUNCH: 60.0,
}


static func is_stagger(state: State) -> bool:
	return state >= State.STAGGER_WEAK and state <= State.STAGGER_HEAVY


static func stops_mount(state: State) -> bool:
	return state == State.STUN or state == State.KNOCKDOWN or state == State.LAUNCH


static func is_rising(state: State) -> bool:
	return state == State.RISE_FROM_KNOCKDOWN or state == State.RISE_FROM_LAUNCH


static func can_roll_out(state: State) -> bool:
	return is_stagger(state) or state == State.KNOCKBACK or state == State.GUARD_BREAK


static func incoming(current: State, hit: State) -> State:
	match current:
		State.UNHORSED, State.LAUNCH:
			return State.NONE
		State.KNOCKDOWN:
			return hit if hit == State.LAUNCH or hit == State.UNHORSED else State.NONE
		State.KNOCKBACK:
			return State.NONE if is_stagger(hit) or hit == State.STUN or hit == State.KNOCKBACK else hit
		State.GUARD_BREAK, State.STUN:
			return State.NONE if is_stagger(hit) else hit
		State.RISE_FROM_KNOCKDOWN, State.RISE_FROM_LAUNCH:
			return State.STAGGER if hit == State.STUN else hit
		_:
			return hit


static func duration(state: State, mounted: bool, stun_time: float) -> float:
	if state == State.STAGGER_HEAVY and mounted:
		return MOUNTED_HEAVY_TIME
	return stun_time if state == State.STUN else TIMES[state]


static func push_distance(state: State, distance: float) -> float:
	match state:
		State.KNOCKBACK:
			return maxf(1.8, distance)
		State.KNOCKDOWN, State.LAUNCH:
			return maxf(0.0, distance)
		_:
			return STAGGER_PUSH.get(state, 0.0)


static func guard_push(state: State) -> float:
	return STAGGER_PUSH.get(state, 1.5 if GUARD_COST.has(state) else 0.0)


static func launch_height(age: float) -> float:
	var u := clampf(age / LAUNCH_AIR_TIME, 0.0, 1.0)
	return 4.0 * LAUNCH_HEIGHT * u * (1.0 - u)
