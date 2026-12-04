# EVA solar repair kit

Custom geometry authored through Blender MCP with tools/blender/build_solar_repair.py.
Editable units: blender/solar_repair_*.blend. Texture: built-in imagegen, 2026-11-30.
Original generated atlas and full prompt: blender/reference/solar_repair/.
Game atlas: repair_atlas.png, 1024 px, 5-bit channels; GLB textures are embedded.

Service box: 1.10 x 1.0 m face, deep folded housing with a hinged access cover.
Solar cassette: about 2.40 x 1.27 m, independent hinge, crank, catch and restraint.
Dimensions use metres. Blender Z is up, front -Y; Godot front +Z.
Runtime placement, controls and progress: scripts/shuttle_solar_repair.gd.
See docs/SOLAR_REPAIR.md for the full route and validation.
