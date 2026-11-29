from pathlib import Path
import bpy,runpy
ROOT=Path(__file__).resolve().parents[2]
h=runpy.run_path(str(Path(__file__).with_name('export_reactor_wiring.py')))
scene=bpy.context.scene;scene.render.engine='CYCLES';scene.cycles.samples=1;scene.cycles.device='CPU'
parts=[]
for obj in list(scene.objects):
    if 'intro_control' in obj:obj.name='LaunchSwitch%d'%obj['intro_control']
    if obj.type in {'FONT','CURVE'}:
        h['select'](obj);bpy.ops.object.convert(target='MESH')
for collection in list(scene.collection.children):
    moving=[o for o in collection.objects if 'intro_control' in o]
    for obj in moving:
        h['bake'](obj,128);parts.append(obj)
    static=[o for o in collection.objects if o.type=='MESH' and o not in moving]
    if not static:continue
    name={'01':'NavPlinth','02':'BreakerBank','03':'WindowFrame','04':'DeskProps'}[collection.name[:2]]
    obj=h['merge'](name,static);h['bake'](obj,1024 if name!='DeskProps' else 512);parts.append(obj)
h['select'](*parts)
out=ROOT/'assetss/intro/cockpit/cockpit_animated.glb';out.parent.mkdir(parents=True,exist_ok=True)
bpy.ops.export_scene.gltf(filepath=str(out),use_selection=True,use_active_scene=True,export_yup=True,export_animations=False,export_cameras=False,export_lights=False)
print('INTRO_COCKPIT_EXPORTED',out.stat().st_size)
