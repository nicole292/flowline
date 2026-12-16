class_name SaveData
extends RefCounted
## Persistent player progress stored as JSON in user://.
## Writes go to a temp file first, then replace the save, so a crash or
## kill mid-write can never leave a corrupted save behind.

const VERSION := 3
const STARTER := "vanta"
const MODES := ["endless", "twoway", "time"]

var path := "user://save.json"
var best_score := 0
var best_distance := 0.0
var best_by_mode := {"endless": 0, "twoway": 0, "time": 0}
var cash := 0
## Turbo gas cans bought in the shop (one burns for a few seconds of big speed).
var turbo_cans := 0
const TURBO_PRICE := 1500
var xp := 0
var total_distance := 0.0
var total_near_misses := 0
var total_overtakes := 0
var runs := 0
var selected_car := STARTER
var plate := "FLOWLINE"   ## the player's number plate text, see clean_plate()
var owned_cars: Array[String] = [STARTER]
## Cash paid back on load for cars taken out of the garage (shown once by the menu).
var refunded := 0
var upgrades := {}   # car id -> {speed, accel, handling, brakes}
var paints := {}     # car id -> paint index
var rims := {}       # car id -> rim colour index
var owned_paints := {}  # car id -> [indices]
var owned_rims := {}    # car id -> [indices]
var finishes := {}       # car id -> CarCatalog.FINISHES index (0 = gloss)
var owned_finishes := {} # car id -> [indices]
var liveries := {}       # car id -> CarCatalog.LIVERIES index (0 = none)
var owned_liveries := {} # car id -> [indices]
var missions: Array = []
var mission_seq := 0
var last_daily := ""
var daily_streak := 0
var last_mode := "endless"
var last_env := "day"
var settings := {"music": 0.8, "sfx": 1.0, "engine": 1.0, "steer_sensitivity": 1.0,
		# new players: the on-screen steering wheel, the chase view (gyro stays inverted if they pick it)
		"controls": "wheel", "gas": "pedal", "camera": "near", "quality": "high", "units": "kmh",
		"theme": "",   # "" = follow the device until the player picks
		"skin": "medium", "gyro": "invert", "fps": "off", "popup": "m", "engine_sound": "sport", "safe_gfx": "off", "fps_cap": "30"}  # skin tone of the driver's hands in the cockpit view


func to_dict() -> Dictionary:
	return {
		"version": VERSION, "best_score": best_score, "best_distance": best_distance,
		"best_by_mode": best_by_mode, "cash": cash, "turbo_cans": turbo_cans, "xp": xp, "total_distance": total_distance,
		"total_near_misses": total_near_misses, "total_overtakes": total_overtakes, "runs": runs,
		"selected_car": selected_car, "plate": plate, "owned_cars": owned_cars, "upgrades": upgrades,
		"paints": paints, "rims": rims, "owned_paints": owned_paints, "owned_rims": owned_rims,
		"finishes": finishes, "owned_finishes": owned_finishes,
		"liveries": liveries, "owned_liveries": owned_liveries,
		"missions": missions, "mission_seq": mission_seq, "last_daily": last_daily,
		"daily_streak": daily_streak, "last_mode": last_mode, "last_env": last_env, "settings": settings,
		"power_v": 1,
	}


func from_dict(d: Dictionary) -> void:
	best_score = int(d.get("best_score", 0))
	best_distance = float(d.get("best_distance", 0.0))
	var bm: Variant = d.get("best_by_mode", {})
	if bm is Dictionary:
		for m in MODES:
			best_by_mode[m] = int((bm as Dictionary).get(m, 0))
	best_by_mode["endless"] = maxi(best_by_mode["endless"], best_score)
	cash = maxi(0, int(d.get("cash", 0)))
	turbo_cans = maxi(0, int(d.get("turbo_cans", 0)))
	xp = maxi(0, int(d.get("xp", 0)))
	total_distance = float(d.get("total_distance", 0.0))
	total_near_misses = int(d.get("total_near_misses", 0))
	total_overtakes = int(d.get("total_overtakes", 0))
	runs = int(d.get("runs", 0))
	selected_car = str(d.get("selected_car", STARTER))
	plate = clean_plate(str(d.get("plate", "FLOWLINE")))
	owned_cars.clear()
	var retired: Array[String] = []
	for c in d.get("owned_cars", [STARTER]):
		if CarCatalog.has_player_car(str(c)):
			owned_cars.append(str(c))
		elif CarCatalog.RETIRED.has(str(c)):
			retired.append(str(c))
	if not owned_cars.has(STARTER):
		owned_cars.append(STARTER)
	if not owned_cars.has(selected_car):
		selected_car = STARTER
	for key in ["upgrades", "paints", "rims", "owned_paints", "owned_rims", "finishes", "owned_finishes", "liveries", "owned_liveries"]:
		var v: Variant = d.get(key, {})
		if v is Dictionary:
			set(key, (v as Dictionary).duplicate(true))
	# JSON brings every number back as a float (3 -> 3.0) and Array.has(3)
	# does not match 3.0, so bought paints and rims looked unbought after a
	# restart and were charged again. Store them as ints.
	for key in ["owned_paints", "owned_rims", "owned_finishes", "owned_liveries"]:
		var d2: Dictionary = get(key)
		for car in d2.keys():
			var ints: Array = []
			for v in (d2[car] if d2[car] is Array else []):
				if not ints.has(int(v)):
					ints.append(int(v))
			d2[car] = ints
	# Cars no longer sold: pay back the car and every upgrade bought for it.
	refunded = 0
	for id in retired:
		var car := {"price": CarCatalog.RETIRED[id]}
		var r: int = CarCatalog.RETIRED[id]
		var lv: Variant = upgrades.get(id, {})
		if lv is Dictionary:
			for cat in (lv as Dictionary).keys():
				for l in range(1, mini(int(lv[cat]), Progression.MAX_LEVEL) + 1):
					r += Progression.upgrade_cost(car, l)
		refunded += r
		for key in ["upgrades", "paints", "rims", "owned_paints", "owned_rims", "finishes", "owned_finishes", "liveries", "owned_liveries"]:
			(get(key) as Dictionary).erase(id)
	cash += refunded
	for key in ["paints", "rims", "finishes", "liveries"]:
		var d3: Dictionary = get(key)
		for car in d3.keys():
			d3[car] = int(d3[car])
	for car in upgrades.keys():
		for cat in Progression.UPGRADES:
			upgrades[car][cat] = clampi(int(upgrades[car].get(cat, 0)), 0, Progression.MAX_LEVEL)
	var ms: Variant = d.get("missions", [])
	missions = (ms as Array).duplicate(true) if ms is Array else []
	mission_seq = int(d.get("mission_seq", 0))
	last_daily = str(d.get("last_daily", ""))
	daily_streak = int(d.get("daily_streak", 0))
	last_mode = str(d.get("last_mode", "endless"))
	if not MODES.has(last_mode):
		last_mode = "endless"
	last_env = str(d.get("last_env", "day"))
	var s: Variant = d.get("settings", {})
	if s is Dictionary:
		for k in settings:
			if (s as Dictionary).has(k):
				settings[k] = s[k] if settings[k] is String else float(s[k])
	# Build 54: phones ran hot, so every player moves to the cooler 30 fps
	# once (older saves stored "60" as the default); they can pick 60 again.
	if not d.has("power_v"):
		settings["fps_cap"] = "30"
	# Views that were cut (far, bumper, hood) fall back to the chase view.
	settings["camera"] = {"far": "near", "bumper": "near", "hood": "near"}.get(settings["camera"], settings["camera"])
	ensure_missions()


## Steering used for a vehicle: motorcycles have no steering wheel, so a
## saved WHEEL choice rides a bike with the arrows (cars keep the wheel).
func steer_for(car_id: String) -> String:
	var mode: String = settings.get("controls", "buttons")
	return "buttons" if mode == "wheel" and CarCatalog.is_bike(car_id) else mode


## Plate text as stored and shown: capitals, digits, spaces and dashes, up
## to 8 characters.
static func clean_plate(text: String) -> String:
	var out := ""
	for ch in text.to_upper():
		if out.length() >= 8:
			break
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == " " or ch == "-":
			out += ch
	return out


func ensure_missions() -> void:
	while missions.size() < 3:
		missions.append(Progression.make_mission(mission_seq))
		mission_seq += 1


func load_from_disk() -> bool:
	if not FileAccess.file_exists(path):
		ensure_missions()
		return false
	var text := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not (data is Dictionary):
		push_warning("Save file unreadable, starting fresh")
		ensure_missions()
		return false
	from_dict(data)
	if refunded > 0:   # write the refund now so it is paid once
		save_to_disk()
	return true


func save_to_disk() -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict()))
	f.close()
	var dir := DirAccess.open(path.get_base_dir())
	if dir == null:
		return false
	return dir.rename(tmp.get_file(), path.get_file()) == OK


# ------------------------------------------------------------------ helpers

func level() -> int:
	return int(Progression.level_info(xp)["level"])


func car_levels(id: String) -> Dictionary:
	if not upgrades.has(id):
		upgrades[id] = {"speed": 0, "accel": 0, "handling": 0, "brakes": 0}
	return upgrades[id]


func paint_index(id: String) -> int:
	return int(paints.get(id, -1))


func rim_index(id: String) -> int:
	return int(rims.get(id, 0))


func spend(amount: int) -> bool:
	if amount < 0 or cash < amount:
		return false
	cash -= amount
	return true


func buy_car(id: String) -> bool:
	if owned_cars.has(id) or not CarCatalog.has_player_car(id):
		return false
	if not spend(int(CarCatalog.player_car(id)["price"])):
		return false
	owned_cars.append(id)
	return true


func buy_upgrade(id: String, cat: String) -> bool:
	if not owned_cars.has(id) or not Progression.UPGRADES.has(cat):
		return false
	var lv := car_levels(id)
	var next := int(lv[cat]) + 1
	if next > Progression.MAX_LEVEL:
		return false
	if not spend(Progression.upgrade_cost(CarCatalog.player_car(id), next)):
		return false
	lv[cat] = next
	return true


## Paint and rim colours: buy once per car, then switch freely.
func choose_paint(id: String, index: int) -> bool:
	var owned: Array = owned_paints.get(id, [])
	if index >= 0 and not owned.has(index):
		if not spend(Progression.PAINT_COST):
			return false
		owned.append(index)
		owned_paints[id] = owned
	paints[id] = index
	return true


## Paint finish (gloss is free): buy once per car, then switch freely.
func finish_index(id: String) -> int:
	return clampi(int(finishes.get(id, 0)), 0, CarCatalog.FINISHES.size() - 1)


func owns_finish(id: String, index: int) -> bool:
	return index == 0 or (owned_finishes.get(id, []) as Array).has(index)


func choose_finish(id: String, index: int) -> bool:
	if index < 0 or index >= CarCatalog.FINISHES.size():
		return false
	if not owns_finish(id, index):
		if not spend(Progression.FINISH_COST):
			return false
		var owned: Array = owned_finishes.get(id, [])
		owned.append(index)
		owned_finishes[id] = owned
	finishes[id] = index
	return true


## Livery (none is free): buy once per car, then switch freely.
func livery_index(id: String) -> int:
	return clampi(int(liveries.get(id, 0)), 0, CarCatalog.LIVERIES.size() - 1)


func owns_livery(id: String, index: int) -> bool:
	return index == 0 or (owned_liveries.get(id, []) as Array).has(index)


func choose_livery(id: String, index: int) -> bool:
	if index < 0 or index >= CarCatalog.LIVERIES.size():
		return false
	if not owns_livery(id, index):
		if not spend(Progression.LIVERY_COST):
			return false
		var owned: Array = owned_liveries.get(id, [])
		owned.append(index)
		owned_liveries[id] = owned
	liveries[id] = index
	return true


func choose_rim(id: String, index: int) -> bool:
	var owned: Array = owned_rims.get(id, [0])
	if not owned.has(index):
		if not spend(Progression.RIM_COST):
			return false
		owned.append(index)
		owned_rims[id] = owned
	rims[id] = index
	return true


## Records a finished run. Returns a summary of everything it unlocked.
func record_run(mode: String, score: int, distance: float, near_misses: int, earned: int,
		gained_xp := 0, overtakes := 0) -> Dictionary:
	runs += 1
	var before := level()
	cash += earned
	xp += gained_xp
	total_distance += distance
	total_near_misses += near_misses
	total_overtakes += overtakes
	best_distance = maxf(best_distance, distance)
	var best := false
	if score > int(best_by_mode.get(mode, 0)):
		best_by_mode[mode] = score
		best = true
	best_score = maxi(best_score, score)
	var after := level()
	var bonus := 0
	for l in range(before + 1, after + 1):
		bonus += Progression.level_up_reward(l)
	cash += bonus
	return {"best": best, "level_before": before, "level_after": after, "level_bonus": bonus}


## Applies run stats to missions, pays completed ones and refills the list.
func apply_missions(run: Dictionary) -> Array:
	var done := Progression.apply_run(missions, run)
	for m in done:
		cash += int(m["reward"])
	if not done.is_empty():
		missions = missions.filter(func(m): return int(m["progress"]) < int(m["target"]))
		ensure_missions()
	return done


func claim_daily(today: String) -> int:
	var st := Progression.daily_state(last_daily, daily_streak, today)
	if not st["available"]:
		return 0
	last_daily = today
	daily_streak = int(st["streak"])
	cash += int(st["reward"])
	return int(st["reward"])
