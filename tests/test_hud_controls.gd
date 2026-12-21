extends RefCounted
## Touch controls: the arrow pads and horn button, the (parked) steering
## wheel and its horn hub, and the pedals, driven
## with synthetic touch events.

var t


func _hud(auto_gas := false, steer := "wheel") -> Hud:
	var h := Hud.new()
	t.root.add_child(h)
	h.set_controls(steer, auto_gas)
	h.show_playing()
	return h


func _touch(h: Hud, index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	h._input(e)


func _drag(h: Hud, index: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	h._input(e)


## Drags touch 0 around the wheel rim from `from_deg` to `to_deg` (0 = right, -90 = top).
func _turn(h: Hud, from_deg: float, to_deg: float) -> void:
	var c := h._wheel_center()
	var r := h._wheel_radius() * 0.85
	var steps := 24
	for i in steps + 1:
		var a := deg_to_rad(lerpf(from_deg, to_deg, float(i) / steps))
		_drag(h, 0, c + Vector2.from_angle(a) * r)
	h._process(1.0 / 60.0)


func test_wheel_turns_both_ways_and_recentres() -> void:
	var h := _hud()
	var c := h._wheel_center()
	var r := h._wheel_radius() * 0.85
	_touch(h, 0, c + Vector2(0, -r), true)
	_turn(h, -90.0, -30.0)  # clockwise
	t.check(h.steer_axis > 0.3, "turning clockwise steers right (%f)" % h.steer_axis)
	_turn(h, -30.0, -150.0)  # back past centre, anticlockwise
	t.check(h.steer_axis < -0.3, "turning anticlockwise steers left (%f)" % h.steer_axis)
	_touch(h, 0, c + Vector2.from_angle(deg_to_rad(-150.0)) * r, false)
	for i in 40:
		h._process(1.0 / 60.0)
	t.near(h.steer_axis, 0.0, 0.001, "wheel self-centres when released")
	h.free()


func test_wheel_stops_at_full_lock_and_grabs_anywhere() -> void:
	var h := _hud()
	var c := h._wheel_center()
	var r := h._wheel_radius() * 0.85
	# Grab the bottom of the rim: no jump just from touching it.
	_touch(h, 0, c + Vector2(0, r), true)
	h._process(1.0 / 60.0)
	t.near(h.steer_axis, 0.0, 0.0001, "grabbing the wheel does not turn it")
	_turn(h, 90.0, 400.0)  # nearly a full turn clockwise
	t.near(h.steer_axis, 1.0, 0.0001, "clamped at full lock")
	_turn(h, 400.0, 380.0)
	t.check(h.steer_axis < 1.0, "turning back responds immediately at the lock")
	h.free()


func test_hub_is_the_horn() -> void:
	var h := _hud()
	_touch(h, 3, h._wheel_center(), true)
	t.check(h.horn_held, "pressing the hub sounds the horn")
	h._process(1.0 / 60.0)
	t.near(h.steer_axis, 0.0, 0.0001, "the horn does not steer")
	_touch(h, 3, h._wheel_center(), false)
	t.check(not h.horn_held, "released")
	h.free()


func test_pedals_and_sliding_between_them() -> void:
	var h := _hud()
	var r := h._pedal_rects()
	var gas: Rect2 = r["gas"]
	var brake: Rect2 = r["brake"]
	_touch(h, 1, gas.get_center(), true)
	t.check(h.gas_held and not h.brake_held, "gas pedal")
	_drag(h, 1, brake.get_center())
	t.check(h.brake_held and not h.gas_held, "thumb slides from gas onto brake")
	_touch(h, 1, brake.get_center(), false)
	t.check(not h.brake_held and not h.gas_held, "both released")
	# Steering and gas at the same time (two thumbs).
	var c := h._wheel_center()
	_touch(h, 0, c + Vector2(0, -h._wheel_radius() * 0.85), true)
	_touch(h, 1, gas.get_center(), true)
	_turn(h, -90.0, -45.0)
	t.check(h.gas_held and h.steer_axis > 0.2, "two thumbs: gas and steer together")
	h.clear_touches()
	h.free()


func test_auto_gas_has_only_a_brake() -> void:
	var h := _hud(true)
	var brake: Rect2 = h._pedal_rects()["brake"]
	_touch(h, 1, brake.get_center(), true)
	t.check(h.brake_held and not h.gas_held, "brake pedal in automatic mode")
	h.free()


func test_gyro_layout_brake_left_gas_right() -> void:
	var h := Hud.new()
	t.root.add_child(h)
	h.set_controls("tilt", false)
	h.show_playing()
	var vp := h.get_viewport_rect().size
	_touch(h, 0, Vector2(vp.x * 0.2, vp.y * 0.8), true)
	t.check(h.brake_held and not h.gas_held, "left half of the screen brakes")
	_touch(h, 1, Vector2(vp.x * 0.8, vp.y * 0.8), true)
	t.check(h.gas_held, "right half is the gas")
	t.check(h._pedal_rects()["brake"].position.x < vp.x * 0.5, "brake pedal drawn on the left")
	h.clear_touches()
	h.free()


func test_arrows_steer_and_slide() -> void:
	var h := _hud(false, "buttons")
	var a := h._arrow_rects()
	_touch(h, 0, a["left"].get_center(), true)
	t.near(h.steer_axis, -1.0, 0.0001, "left arrow steers left")
	_drag(h, 0, a["right"].get_center())
	t.near(h.steer_axis, 1.0, 0.0001, "thumb slides onto the right arrow")
	h._process(1.0 / 60.0)
	t.near(h.steer_axis, 1.0, 0.0001, "the wheel's self-centring does not touch the arrows")
	_touch(h, 0, a["right"].get_center(), false)
	t.near(h.steer_axis, 0.0, 0.0001, "released")
	# Arrow and gas together (two thumbs).
	_touch(h, 0, a["left"].get_center(), true)
	_touch(h, 1, h._pedal_rects()["gas"].get_center(), true)
	t.check(h.gas_held and h.steer_axis < 0.0, "two thumbs: gas and steer together")
	h.clear_touches()
	h.free()


func test_arrows_horn_button() -> void:
	var h := _hud(false, "buttons")
	_touch(h, 2, h._horn_center(), true)
	t.check(h.horn_held, "the horn button honks")
	t.near(h.steer_axis, 0.0, 0.0001, "the horn does not steer")
	_touch(h, 2, h._horn_center(), false)
	t.check(not h.horn_held, "released")
	h.free()


func test_boost_button_fires_and_stays_clear() -> void:
	for auto in [false, true]:
		for mode in ["buttons", "wheel", "tilt"]:
			var h := Hud.new()
			t.root.add_child(h)
			h.set_controls(mode, auto)
			h.show_playing()
			h.turbo_cans = 0
			var fired := [false]
			h.turbo_pressed.connect(func(): fired[0] = true)
			var tr: Rect2 = h._turbo_rect()
			var tag := "%s%s" % [mode, " auto" if auto else ""]
			for pr: Rect2 in h._pedal_rects().values():
				t.check(not tr.intersects(pr), "%s: BOOST clear of the pedals" % tag)
			t.check(not tr.intersects(h._gauge_rect()), "%s: BOOST clear of the speedometer" % tag)
			if mode == "buttons":
				for ar: Rect2 in h._arrow_rects().values():
					t.check(not tr.intersects(ar), "%s: BOOST clear of the arrows" % tag)
			if mode == "wheel":
				var wc: Vector2 = h._wheel_center()
				t.check(tr.get_center().distance_to(wc) > h._wheel_radius() + tr.size.x * 0.5, "%s: BOOST clear of the wheel" % tag)
			_touch(h, 0, h._turbo_center(), true)
			t.check(fired[0], "%s: tapping BOOST fires it" % tag)
			t.check(not h.gas_held and not h.brake_held, "%s: and presses no pedal" % tag)
			h.clear_touches()
			h.free()


## Clean view: the HUD fades away, but the pedals still drive the car and the
## (invisible) eye button can still be tapped to bring everything back.
func test_clean_view_hides_hud_but_keeps_controls() -> void:
	var h := _hud(false, "wheel")
	h.set_clean_view(true)
	t.check(h.clean_view, "clean view turns on")
	t.check(h.clean_alpha(h._eye_btn) > 0.15 and h.clean_alpha(h._eye_btn) < 0.5, "eye stays faintly visible")
	t.check(h.clean_alpha(h._score) == 0.0, "the score is hidden")
	var vp := h.get_viewport_rect().size
	t.check(h._eye_btn.position.x > h._pause_btn.position.x and h._eye_btn.position.x + 64 > vp.x - 120, "eye sits in the top corner")
	t.check(h._eye_btn.visible and h._eye_btn.mouse_filter != Control.MOUSE_FILTER_IGNORE, "eye button still tappable")
	var gas: Rect2 = h._pedal_rects()["gas"]
	_touch(h, 1, gas.get_center(), true)
	t.check(h.gas_held, "gas pedal works in clean view")
	_touch(h, 1, gas.get_center(), false)
	h._eye_btn.pressed.emit()
	t.check(not h.clean_view, "eye button turns the HUD back on")
	h.set_clean_view(true)
	h.show_playing()
	t.check(not h.clean_view, "a new run starts with the HUD shown")
	h.clear_touches()
	h.free()


func test_iphone_notch_keeps_top_row_apart() -> void:
	# iPhone in landscape: the notch side and the far side are both inset.
	Hud.fake_insets = Vector4(62.0 / 874.0, 0.0, 62.0 / 874.0, 21.0 / 402.0)
	var h := _hud(false, "wheel")
	h._layout()
	var flow_end := h._flow_bar.position.x + h._flow_bar.size.x
	var dist_text_left := h._dist.position.x + h._dist.size.x - Hud.DIST_ROOM
	t.check(flow_end <= dist_text_left - 8.0, "FLOW bar ends before the km reading (%d vs %d)" % [flow_end, dist_text_left])
	t.check(h._flow_bar.position.x >= h._safe.position.x + Hud.SCORE_ROOM, "FLOW bar clear of the score")
	t.check(h._flow_bar.size.x >= 200.0, "FLOW bar still a usable length (%d)" % h._flow_bar.size.x)
	t.check(h._score.position.x >= h.get_viewport_rect().size.x * 0.07, "score clear of the notch")
	h.popup("NEAR MISS", "+50", Color.WHITE)
	var box: Control = h._popup_root.get_child(h._popup_root.get_child_count() - 1)
	t.check(box.position.y >= h._damage_bar.position.y + h._damage_bar.size.y, "popup text sits under the CAR bar")
	t.check(box.position.x >= h._safe.position.x, "popup text clear of the notch")
	Hud.fake_insets = Vector4.ZERO
	h.clear_touches()
	h.free()


func test_right_to_left_phone_language_keeps_layout() -> void:
	# Hebrew / Arabic phones: the game must not flip to right-to-left.
	t.check(int(ProjectSettings.get_setting("internationalization/rendering/root_node_layout_direction", 0)) == 1,
			"root layout forced left-to-right")
	t.check(not bool(ProjectSettings.get_setting("internationalization/rendering/force_right_to_left_layout_direction", false)),
			"no forced right-to-left")
