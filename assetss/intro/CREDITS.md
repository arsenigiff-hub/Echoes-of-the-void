# Earth departure assets

The launch apron, flight sleeves, articulated cockpit variant and scene staging
were authored for ECHOES OF THE VOID. The cockpit variant preserves the existing
`blender/cockpit_equipment.blend` design; the playable cockpit continues to use its
original kit.

The bare hands use adapted MakeHuman base topology, skin, joint locations and
deformation weights, released by the MakeHuman project under CC0 1.0:

- https://github.com/makehumancommunity/makehuman/blob/master/LICENSE.md
- https://github.com/makehumancommunity/makehuman/tree/master/makehuman/data/3dobjs
- https://github.com/makehumancommunity/makehuman/tree/master/makehuman/data/rigs
- https://download.tuxfamily.org/makehuman/assets/1.2/base/skins/textures/young_lightskinned_male_diffuse.png

The source asset license is retained in
`blender/reference/intro_hands/LICENSE.ASSETS.md`.

Valley elevation reference: Mapzen / Tilezen Terrain Tiles, accessed 2026-11-29
via https://registry.opendata.aws/terrain-tiles/ . This is a geographical shape
reference, not a claim about the fictional launch site's location.
Europe terrain data produced using Copernicus data and information funded by
the European Union — EU-DEM layers. Global ETOPO1 terrain data: U.S. National
Oceanic and Atmospheric Administration.
Provider attribution: https://github.com/tilezen/joerd/blob/master/docs/attribution.md

Ground materials and sky: Poly Haven, CC0 1.0:

- Aerial Grass Rock — Rob Tuytel: https://polyhaven.com/a/aerial_grass_rock
- Rock Face 03 — Dario Barresi, Rico Cilliers: https://polyhaven.com/a/rock_face_03
- Kloofendal 48d Partly Cloudy (Pure Sky) — Greg Zaal, Jarod Guest:
  https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky

Other shuttle models, the Earth map and sound effects are reused from the
existing project. Mira's recording was supplied by the project author on
2026-11-30, generated with ElevenLabs (Mithi — Moral Kids Stories Character).
The unmodified source is in `audio_sources/mira_message_original.mp3`;
the onboard-speaker version and notification tone are prepared by
`tools/audio/prepare_mira_message.py`. This recording is not part of the
CC0 model assets listed above.
