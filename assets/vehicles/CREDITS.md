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

Traffic cars and the cockpits are built by tools/blender/build_cars.py.
