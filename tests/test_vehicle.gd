extends RefCounted

var t


func _car() -> VehicleModel:
	var m := VehicleModel.new()
	m.configure(CarCatalog.PLAYER_CARS[1]["stats"])
	m.speed = 20.0
	return m


func test_accelerates_but_never_exceeds_top_speed() -> void:
	var m := _car()
	var prev := m.speed
	for i in 60 * 60:
		m.step(1.0 / 60.0, 1.0, 0.0, 0.0)
		t.check(m.speed >= prev - 0.0001, "speed must not drop under full throttle")
		prev = m.speed
	t.check(m.speed <= m.top_speed + 0.001, "top speed respected")
	t.check(m.speed > m.top_speed * 0.9, "reaches near top speed within a minute")


func test_braking_stops_the_car() -> void:
	var m := _car()
	m.speed = 50.0
	m.step(0.1, 0.0, 1.0, 0.0)
	t.near(m.speed, 50.0 - m.brake_decel * 0.1, 0.01, "brake deceleration")
	for i in 600:
		m.step(1.0 / 60.0, 0.0, 1.0, 0.0)
	t.near(m.speed, 0.0, 0.001, "brakes bring the car to a full stop")


func test_steering_direction_and_grip_limit() -> void:
	var m := _car()
	m.speed = 40.0
	var dt := 1.0 / 60.0
	for i in 30:
		var before := m.lat_vel
		m.step(dt, 1.0, 0.0, 1.0)
		t.check(absf(m.lat_vel - before) <= m.lat_grip * 1.6 * dt + 1e-5, "lateral change limited by grip")
	t.check(m.x > 0.0 and m.lat_vel > 0.0, "positive steer moves towards +x")


func test_releasing_steer_settles_quickly() -> void:
	var m := _car()
	m.speed = 55.0
	for i in 30:
		m.step(1.0 / 60.0, 1.0, 0.0, -1.0)
	for i in 72:
		m.step(1.0 / 60.0, 1.0, 0.0, 0.0)
	t.check(absf(m.lat_vel) < 0.3, "lateral velocity settles within 1.2 s (got %f)" % m.lat_vel)


func test_lane_change_takes_reasonable_time() -> void:
	# One lane (3.6 m) at highway speed: quick (well under a second) but not a teleport.
	var m := _car()
	m.speed = 35.0
	var time := 0.0
	while m.x < 3.6 and time < 5.0:
		m.step(1.0 / 60.0, 1.0, 0.0, 1.0)
		time += 1.0 / 60.0
	t.check(time > 0.3 and time < 0.75, "lane change time %f" % time)


func test_barrier_constrain() -> void:
	var m := _car()
	m.speed = 40.0
	m.x = 8.0
	m.lat_vel = 5.0
	var impact := m.constrain(7.5)
	t.near(m.x, 7.5, 0.0001, "clamped to limit")
	t.near(impact, 5.0, 0.0001, "impact reported")
	t.check(m.lat_vel < 0.0, "bounces back")
	t.check(m.speed < 40.0, "scrape costs speed")
	t.near(m.constrain(7.5), 0.0, 0.0, "no impact when inside")


func test_cars_differ_in_handling() -> void:
	var times := []
	for c in CarCatalog.PLAYER_CARS:
		var m := VehicleModel.new()
		m.configure(c["stats"])
		m.speed = 15.0
		var time := 0.0
		while m.speed < 27.0 and time < 30.0:
			m.step(1.0 / 60.0, 1.0, 0.0, 0.0)
			time += 1.0 / 60.0
		times.append(time)
	t.check(times[0] > times[4], "supercar out-accelerates the starter car")


func test_turning_the_other_way_is_immediate() -> void:
	# Full right, then full left: the car must be heading left within 0.25 s.
	var m := _car()
	m.speed = 45.0
	for i in 60:
		m.step(1.0 / 60.0, 1.0, 0.0, 1.0)
	var time := 0.0
	while m.lat_vel > 0.0 and time < 2.0:
		m.step(1.0 / 60.0, 1.0, 0.0, -1.0)
		time += 1.0 / 60.0
	t.check(time < 0.25, "reversed direction in %f s" % time)


func test_cockpit_wheel_turns_smoothly() -> void:
	# The cockpit wheel eases to a sudden full steer: no jump in the first
	# frame, most of the way in ~0.3 s, and no overshoot.
	var c := Cockpit.new()
	t.root.add_child(c)
	c.build(false, StandardMaterial3D.new())
	var trace: Array[float] = []
	for i in 30:   # 0.5 s at 60 fps, via the same spring the game uses
		c._wheel_vel += (Cockpit.WHEEL_SMOOTH * Cockpit.WHEEL_SMOOTH * (-Cockpit.WHEEL_TURN - c._wheel_angle)
				- 2.0 * Cockpit.WHEEL_SMOOTH * c._wheel_vel) / 60.0
		c._wheel_angle += c._wheel_vel / 60.0
		trace.append(c._wheel_angle / -Cockpit.WHEEL_TURN)
	t.check(trace[0] < 0.1, "first frame moves only a little (%.2f)" % trace[0])
	t.check(trace[18] > 0.85, "most of the way after 0.3 s (%.2f)" % trace[18])
	t.check(trace.max() <= 1.0001, "no overshoot (%.3f)" % trace.max())
	c.free()


func test_nitro_beats_top_speed_then_eases_back() -> void:
	var m := VehicleModel.new()
	m.speed = m.top_speed
	m.boost = 1.0
	for i in 180:   # 3 s of nitro
		m.step(1.0 / 60.0, 1.0, 0.0, 0.0)
	t.check(m.speed > m.top_speed * 1.12, "nitro pushes past top speed (%.1f vs %.1f)" % [m.speed, m.top_speed])
	t.check(m.speed <= m.top_speed * (1.0 + VehicleModel.NITRO_TOP) + 0.01, "but not past the nitro cap")
	m.boost = 0.0
	var before := m.speed
	m.step(1.0 / 60.0, 1.0, 0.0, 0.0)
	t.check(before - m.speed < 0.2, "no sudden drop when it runs out")
	for i in 600:
		m.step(1.0 / 60.0, 1.0, 0.0, 0.0)
	t.check(absf(m.speed - m.top_speed) < 0.01, "back to normal top speed")


## Battery saver runs the game at 30 fps: the car must drive the same as at 60.
func _drive_for(fps: float, seconds: float, throttle: float, brake: float, steer: float, start: float) -> VehicleModel:
	var m := _car()
	m.speed = start
	for i in int(round(seconds * fps)):
		m.step(1.0 / fps, throttle, brake, steer)
	return m


func test_same_driving_at_30_and_60_fps() -> void:
	var a := _drive_for(30.0, 6.0, 1.0, 0.0, 0.0, 10.0)
	var b := _drive_for(60.0, 6.0, 1.0, 0.0, 0.0, 10.0)
	t.near(a.speed, b.speed, b.speed * 0.02, "acceleration over 6 s within 2%")
	a = _drive_for(30.0, 1.0, 1.0, 0.0, 1.0, 30.0)
	b = _drive_for(60.0, 1.0, 1.0, 0.0, 1.0, 30.0)
	t.near(a.x, b.x, absf(b.x) * 0.05 + 0.05, "a 1 s full-lock swerve moves the car the same distance")
	a = _drive_for(30.0, 6.0, 0.0, 1.0, 0.0, 40.0)
	b = _drive_for(60.0, 6.0, 0.0, 1.0, 0.0, 40.0)
	t.near(a.speed, 0.0, 0.001, "30 fps: brakes stop the car")
	t.near(b.speed, 0.0, 0.001, "60 fps: brakes stop the car")


func test_stopped_car_does_not_slide_sideways() -> void:
	var m := _car()
	m.speed = 0.0
	for i in 120:
		m.step(1.0 / 60.0, 0.0, 1.0, 1.0)   # brake held, full lock
	t.near(m.x, 0.0, 0.001, "steering while stopped doesn't move the car")
	t.near(m.heading(), 0.0, 0.001, "nor turn it on the spot")
