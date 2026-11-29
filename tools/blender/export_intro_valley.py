"""Export the approved editable valley: mesh, tree prototype and instance positions."""
from pathlib import Path
import bpy, json

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'assetss/intro/valley'
OUT.mkdir(parents=True,exist_ok=True)
scene=bpy.context.scene
terrain=next(o for o in scene.objects if o.name.startswith('Terrain_valley'))
tree=next(o for o in scene.objects if o.name.startswith('Pine_source'))
instances=[o for o in scene.objects if o.type=='MESH' and o.data==tree.data and o!=tree]
positions=[[round(o.location.x,3),round(o.location.z,3),round(-o.location.y,3),round(o.rotation_euler.z,4),round(o.scale.x,3)] for o in instances]
(OUT/'forest.json').write_text(json.dumps(positions,separators=(',',':')))
for obj,filename in ((terrain,'valley.glb'),(tree,'pine.glb')):
    bpy.ops.object.select_all(action='DESELECT')
    obj.hide_viewport=False;obj.hide_render=False;obj.hide_set(False)
    obj.select_set(True);bpy.context.view_layer.objects.active=obj
    bpy.ops.export_scene.gltf(filepath=str(OUT/filename),use_selection=True,use_active_scene=True,export_yup=True,
        export_animations=False,export_cameras=False,export_lights=False)
print('INTRO_VALLEY_EXPORTED',len(terrain.data.vertices),'vertices',len(positions),'trees')
