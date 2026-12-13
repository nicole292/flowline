# Player car models

The nine player cars (vanta, kestrel, meridian, brute, ronin, halcyon, solstice,
vortex, zenith) start from free models published by Mint (https://mint.gg/free-3d-models/)
under CC0 1.0 Universal (public domain, no attribution required). They are converted
by tools/blender/import_mint.py: rescaled, re-materialled for the game's paint shader
(the *_mask.png files), with the game's own wheels, plates and exhausts.

| Car | Source model |
|---|---|
| vanta | red-sports-car |
| kestrel | red-hot-hatchback |
| meridian | drift-sedan |
| brute | muscle-car-convertible |
| ronin | 1990s-tuner-coupe |
| halcyon | grand-tourer-coupe |
| solstice | purple-sports-car |
| vortex | green-sports-car |
| zenith | blue-sports-car |

The motorcycles come from the same source and licence (converted by the same
script with their own wheels, plus the game's rider, side stand and plate):

| Bike | Source model |
|---|---|
| raptor | red-sport-bike-motorcycle |
| nomad | blue-street-motorbike |
| t_moto (traffic) | red-commuter-motorcycle |

The traffic, the patrol car and the crash-site wrecks too (the wrecks are the
traffic models crumpled by the script; the patrol car and the bus keep their own
livery):

| Vehicle | Source model |
|---|---|
| t_sedan (and t_sedan_wreck) | silver-sedan-car |
| t_hatch (and t_hatch_wreck) | blue-hatchback-car |
| t_suv (and t_suv_wreck) | white-suv |
| t_van | white-delivery-van |
| t_pickup | single-cab-pickup-truck |
| t_truck | white-box-truck |
| t_bus | city-transit-bus |
| t_police | black-and-white-police-car |

The player cars' wheels (tyre with its tread and sidewall textures, tyre_albedo.png /
tyre_normal.png, and the rims) come from the same source and licence: car-wheel-and-tire
(ten-spoke rim and tyre) and alloy-wheel-rim (multi-spoke rim, on meridian, ronin and halcyon).

The cockpits are built by tools/blender/build_cars.py.
