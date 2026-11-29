from pathlib import Path
import bpy,runpy
ROOT=Path(__file__).resolve().parents[2]
h=runpy.run_path(str(Path(__file__).with_name('export_reactor_wiring.py')))
scene=bpy.context.scene;scene.render.engine='CYCLES';scene.cycles.samples=1;scene.cycles.device='CPU'
parts=[]
for collection in scene.collection.children:
    for obj in list(collection.objects):
        if obj.type in {'FONT','CURVE'}:
            h['select'](obj);bpy.ops.object.convert(target='MESH')
    objects=[o for o in collection.objects if o.type=='MESH']
    if not objects:continue
    name=collection.name.split('.')[0]
    obj=h['merge'](name,objects)
    h['bake'](obj,1024 if name=='PadSurface' else 512);parts.append(obj)
h['select'](*parts)
out=ROOT/'assetss/intro/pad/launch_apron.glb';out.parent.mkdir(parents=True,exist_ok=True)
bpy.ops.export_scene.gltf(filepath=str(out),use_selection=True,use_active_scene=True,export_yup=True,export_animations=False,export_cameras=False,export_lights=False)
print('INTRO_APRON_EXPORTED',out.stat().st_size)
