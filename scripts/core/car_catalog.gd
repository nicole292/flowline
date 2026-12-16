class_name CarCatalog
extends RefCounted
## Static data for player cars and traffic vehicles. Entries with
## "kind": "bike" are motorcycles: narrow, quick to turn and to accelerate.
## Lengths/widths match tools/blender/build_cars.py. Speeds in m/s.

const PLAYER_CARS := [
	{"id": "vanta", "name": "Vanta GT", "class": "Sport coupe", "price": 0,
	 "paint": Color(0.05, 0.17, 0.50), "length": 4.48, "width": 1.92,
	 "blurb": "Balanced and forgiving. The car that starts it all.",
	 "stats": {"top_speed": 60.0, "accel": 8.0, "brake_decel": 13.0,
			   "lat_max": 8.0, "steer_response": 10.4, "lat_grip": 30.0, "power_speed": 24.0}},
	{"id": "solstice", "name": "Solstice", "class": "Supercar", "price": 15000,
	 "paint": Color(0.82, 0.82, 0.84), "length": 4.56, "width": 2.02,
	 "blurb": "Light and nervous. The sharpest steering for the money: darts between cars.",
	 "stats": {"top_speed": 74.0, "accel": 10.5, "brake_decel": 17.0,
			   "lat_max": 10.2, "steer_response": 15.0, "lat_grip": 40.0, "power_speed": 28.0}},
	{"id": "havoc", "name": "Havoc V8", "class": "Muscle car", "price": 35000,
	 "paint": Color(0.70, 0.04, 0.04), "length": 4.86, "width": 1.98,
	 "blurb": "Big V8, long bonnet, no manners. Brutal off the line and fast in a straight line, but it leans and slides in the turns.",
	 "stats": {"top_speed": 82.0, "accel": 13.5, "brake_decel": 15.0,
			   "lat_max": 8.4, "steer_response": 10.8, "lat_grip": 31.0, "power_speed": 40.0}},
	{"id": "vortex", "name": "Vortex", "class": "Hypercar", "price": 50000,
	 "paint": Color(0.95, 0.38, 0.05), "length": 4.72, "width": 2.08,
	 "blurb": "Big engine, long legs. Pulls hard all the way up, but it is heavy in the turns.",
	 "stats": {"top_speed": 86.0, "accel": 12.0, "brake_decel": 16.0,
			   "lat_max": 8.8, "steer_response": 11.5, "lat_grip": 33.0, "power_speed": 38.0}},
	{"id": "zenith", "name": "Zenith EV", "class": "Electric hyper-GT", "price": 120000, "ev": true,
	 "paint": Color(0.50, 0.10, 0.80), "length": 4.92, "width": 2.06,
	 "blurb": "Electric: every bit of torque at once. The quickest launch in the game, no gears, no noise.",
	 "stats": {"top_speed": 88.0, "accel": 17.0, "brake_decel": 18.0,
			   "lat_max": 9.4, "steer_response": 13.0, "lat_grip": 37.0, "power_speed": 40.0}},
	{"id": "tempesta", "name": "Tempesta V12", "class": "Italian supercar", "price": 220000,
	 "paint": Color(0.45, 0.80, 0.08), "length": 4.78, "width": 2.06,
	 "blurb": "A screaming V12 behind your head. Low, sharp and wild: huge speed with quick, eager steering.",
	 "stats": {"top_speed": 91.0, "accel": 15.5, "brake_decel": 21.0,
			   "lat_max": 10.4, "steer_response": 15.0, "lat_grip": 43.0, "power_speed": 40.0}},
	{"id": "kairos", "name": "Kairos LM", "class": "Track hypercar", "price": 300000,
	 "paint": Color(0.95, 0.72, 0.05), "length": 4.80, "width": 2.06,
	 "blurb": "A race car with plates. Brakes and grip nothing else comes close to: corners like it is on rails.",
	 "stats": {"top_speed": 92.0, "accel": 14.0, "brake_decel": 24.0,
			   "lat_max": 11.0, "steer_response": 16.0, "lat_grip": 46.0, "power_speed": 36.0}},
	{"id": "nyx", "name": "Nyx", "class": "Stealth hyper-EV", "price": 500000, "ev": true,
	 "paint": Color(0.035, 0.035, 0.04), "length": 4.70, "width": 2.08,
	 "blurb": "A silent black wedge. Electric shove that never lets up, quick and planted.",
	 "stats": {"top_speed": 97.0, "accel": 18.0, "brake_decel": 20.0,
			   "lat_max": 10.0, "steer_response": 14.5, "lat_grip": 41.0, "power_speed": 46.0}},
	{"id": "aether", "name": "Aether X", "class": "Longtail hypercar", "price": 800000,
	 "paint": Color(0.88, 0.89, 0.90), "length": 5.05, "width": 2.08,
	 "blurb": "The end of the ladder. Long tail, huge power and the highest top speed in the game, close to 390 km/h.",
	 "stats": {"top_speed": 108.0, "accel": 16.0, "brake_decel": 21.0,
			   "lat_max": 9.8, "steer_response": 13.8, "lat_grip": 42.0, "power_speed": 44.0}},
	# ---- motorcycles: after all the cars in the garage
	{"id": "nomad", "name": "Nomad 900", "class": "Roadster bike", "price": 18000, "kind": "bike",
	 "paint": Color(0.20, 0.22, 0.20), "length": 2.0, "width": 0.8,
	 "blurb": "Upright and light. Slips through gaps no car can.",
	 "stats": {"top_speed": 61.0, "accel": 9.4, "brake_decel": 13.5,
			   "lat_max": 9.7, "steer_response": 14.0, "lat_grip": 34.0}},
	{"id": "raptor", "name": "Raptor RR", "class": "Sport bike", "price": 110000, "kind": "bike",
	 "paint": Color(0.10, 0.45, 0.85), "length": 2.05, "width": 0.8,
	 "blurb": "Full fairing, tucked in, and a lot of revs. Lane splitting at speed.",
	 "stats": {"top_speed": 78.0, "accel": 12.0, "brake_decel": 15.5,
			   "lat_max": 10.1, "steer_response": 14.4, "lat_grip": 37.0}},
]

## Cars taken out of the garage, with what they cost: owners get the price
## and their upgrade spending back as cash (SaveData.from_dict).
const RETIRED := {"kestrel": 12000, "meridian": 26000, "brute": 45000, "ronin": 60000, "halcyon": 80000}

## Garage paint palette: [name, colour].
const PAINTS := [
	["Pacific Blue", Color(0.05, 0.17, 0.50)], ["Rosso", Color(0.70, 0.04, 0.04)],
	["Arctic White", Color(0.88, 0.89, 0.90)], ["Obsidian", Color(0.035, 0.035, 0.04)],
	["Liquid Silver", Color(0.62, 0.63, 0.66)], ["Nardo Grey", Color(0.38, 0.39, 0.40)],
	["British Racing", Color(0.04, 0.20, 0.12)], ["Signal Orange", Color(0.95, 0.38, 0.05)],
	["Solar Yellow", Color(0.95, 0.72, 0.05)], ["Lime Rush", Color(0.45, 0.80, 0.08)],
	["Ultraviolet", Color(0.28, 0.10, 0.55)], ["Midnight Purple", Color(0.12, 0.05, 0.20)],
	["Teal Pearl", Color(0.03, 0.42, 0.45)], ["Copper", Color(0.55, 0.25, 0.12)],
]

## Paint finishes: [name, metallic, roughness, reflection, pearl].
## GLOSS is every car's factory finish; the others are bought per car.
const FINISHES := [
	# [name, base-coat metallic, base-coat roughness, clear coat, pearl]: the base
	# coat is rough (pigment, flakes); the shine is the clear coat on top
	["Gloss", 0.05, 0.42, 1.0, 0.0],
	["Metallic", 0.55, 0.36, 1.0, 0.0],
	["Matte", 0.0, 0.72, 0.1, 0.0],
	["Pearl", 0.3, 0.34, 1.0, 1.0],
]

## Liveries (cars only): [name, black roof, racing stripes].
const LIVERIES := [
	["None", 0.0, 0.0],
	["Black roof", 1.0, 0.0],
	["Stripes", 0.0, 1.0],
	["Roof + stripes", 1.0, 1.0],
]

const RIMS := [
	["Silver", Color(0.66, 0.67, 0.70), 1.0, 0.28], ["Gloss Black", Color(0.03, 0.03, 0.035), 0.4, 0.12],
	["Gunmetal", Color(0.22, 0.23, 0.25), 1.0, 0.32], ["Bronze", Color(0.55, 0.37, 0.17), 1.0, 0.3],
	["White", Color(0.9, 0.9, 0.9), 0.2, 0.3],
]

const TRAFFIC := [
	# The garage cars, as lighter traffic builds (tr_*: about 21k triangles each).
	{"id": "tr_vanta", "length": 4.48, "width": 1.92, "weight": 1.4, "speed_mul": 1.0},
	{"id": "tr_solstice", "length": 4.56, "width": 2.02, "weight": 1.3, "speed_mul": 1.0},
	{"id": "tr_havoc", "length": 4.86, "width": 1.98, "weight": 1.2, "speed_mul": 1.02},
	{"id": "tr_vortex", "length": 4.72, "width": 2.08, "weight": 1.0, "speed_mul": 1.03},
	{"id": "tr_zenith", "length": 4.92, "width": 2.06, "weight": 0.8, "speed_mul": 1.04},
	{"id": "tr_tempesta", "length": 4.78, "width": 2.06, "weight": 0.8, "speed_mul": 1.05},
	{"id": "tr_kairos", "length": 4.80, "width": 2.06, "weight": 0.8, "speed_mul": 1.05},
	{"id": "tr_nyx", "length": 4.70, "width": 2.08, "weight": 0.6, "speed_mul": 1.05},
	{"id": "tr_aether", "length": 5.05, "width": 2.08, "weight": 0.5, "speed_mul": 1.06},
	{"id": "t_van", "length": 5.25, "width": 2.00, "weight": 1.2, "speed_mul": 0.93},
	{"id": "t_pickup", "length": 5.35, "width": 1.96, "weight": 1.1, "speed_mul": 0.97},
	{"id": "t_truck", "length": 7.60, "width": 2.30, "weight": 0.9, "speed_mul": 0.84},
	{"id": "t_bus", "length": 12.0, "width": 2.50, "weight": 0.35, "speed_mul": 0.82},
	{"id": "t_moto", "length": 2.0, "width": 0.80, "weight": 0.6, "speed_mul": 1.04},
	# Only ever parked at crash sites (weight 0: never picked for traffic).
	{"id": "t_police", "length": 4.65, "width": 1.80, "weight": 0.0, "speed_mul": 1.0},
]

## Traffic paint: real car colours, still mostly bright so traffic stands
## out from the road (playtest: all-grey cars vanished in the haze). Deeper
## shades (navy, burgundy, racing green) read well now that paint is glossy.
const TRAFFIC_PAINTS := [
	[Color(0.98, 0.72, 0.06), 1.0],  # racing yellow
	[Color(0.98, 0.38, 0.05), 1.0],  # orange
	[Color(0.78, 0.04, 0.04), 1.2],  # candy red
	[Color(0.38, 0.03, 0.06), 0.6],  # burgundy
	[Color(0.90, 0.14, 0.48), 0.4],  # magenta
	[Color(0.36, 0.12, 0.62), 0.6],  # purple
	[Color(0.05, 0.30, 0.90), 1.0],  # electric blue
	[Color(0.04, 0.08, 0.25), 0.7],  # navy
	[Color(0.30, 0.60, 0.92), 0.6],  # sky blue
	[Color(0.0, 0.55, 0.52), 0.7],   # teal
	[Color(0.04, 0.26, 0.14), 0.6],  # racing green
	[Color(0.45, 0.80, 0.10), 0.5],  # lime
	[Color(0.62, 0.64, 0.67), 0.7],  # silver
	[Color(0.93, 0.93, 0.91), 1.0],  # pearl white
	[Color(0.03, 0.03, 0.035), 0.6], # black
]


static func has_player_car(id: String) -> bool:
	for c in PLAYER_CARS:
		if c["id"] == id:
			return true
	return false


static func player_car(id: String) -> Dictionary:
	for c in PLAYER_CARS:
		if c["id"] == id:
			return c
	return PLAYER_CARS[0]


static func is_bike(id: String) -> bool:
	return player_car(id).get("kind", "car") == "bike"


static func index_of(id: String) -> int:
	for i in PLAYER_CARS.size():
		if PLAYER_CARS[i]["id"] == id:
			return i
	return 0


static func paint_for(id: String, index: int) -> Color:
	if index >= 0 and index < PAINTS.size():
		return PAINTS[index][1]
	return player_car(id)["paint"]


static func model_path(id: String) -> String:
	return "res://assets/vehicles/%s.glb" % id


## A traffic colour, re-picked if it is one of `avoid` (the last few
## used), so neighbouring cars never share a colour.
static func random_paint(rng: RandomNumberGenerator, avoid: Array = []) -> Color:
	var c := _weighted_paint(rng)
	for i in 8:
		if not avoid.has(c):
			break
		c = _weighted_paint(rng)
	return c


static func _weighted_paint(rng: RandomNumberGenerator) -> Color:
	var total := 0.0
	for p in TRAFFIC_PAINTS:
		total += float(p[1])
	var r := rng.randf() * total
	for p in TRAFFIC_PAINTS:
		r -= float(p[1])
		if r <= 0.0:
			return p[0]
	return TRAFFIC_PAINTS[0][0]
