"""Preserve the existing flight deck, isolating its three operated toggle caps."""
from pathlib import Path
import bpy
ROOT=Path(__file__).resolve().parents[2]
scene=bpy.data.scenes.new('ARIADNA | articulated existing flight deck')
bpy.context.window.scene=scene
with bpy.data.libraries.load(str(ROOT/'blender/cockpit_equipment.blend'),link=False) as (source,target):
    target.collections=[n for n in source.collections if n[:2] in ('01','02','03','04')]
for collection in target.collections:scene.collection.children.link(collection)
caps=sorted([o for o in scene.objects if o.name.startswith('Mechanical toggle cap')],key=lambda o:o.location.x)
for i,obj in enumerate(caps[:3]):
    obj['intro_control']=i
    obj.name='LaunchSwitch%d'%i
# Write just this scene and its dependencies, without unrelated live Blender scenes.
bpy.data.libraries.write(str(ROOT/'blender/intro_cockpit.blend'),{scene},fake_user=True)
print('INTRO_COCKPIT_PREPARED')
