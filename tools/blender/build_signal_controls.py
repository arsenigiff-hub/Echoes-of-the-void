"""Physical radio controls and a twelve-key navigation pad, using the existing atlas."""
from pathlib import Path
import bpy
helper=Path(__file__).with_name('build_solar_repair.py')
exec(helper.read_text(encoding='utf-8').split("start('service_box')",1)[0],globals())
OUT=ROOT/'assetss/blender/signal_controls';OUT.mkdir(parents=True,exist_ok=True)

def write(name):
    for holder in [o for o in list(scene.objects) if o.type=='EMPTY']:
        parts=[o for o in list(holder.children) if o.type=='MESH']
        if not parts:continue
        bpy.ops.object.select_all(action='DESELECT')
        for obj in parts:obj.select_set(True)
        bpy.context.view_layer.objects.active=parts[0]
        if len(parts)>1:bpy.ops.object.join()
        parts[0].name=holder.name+'Art'
    bpy.data.libraries.write(str(ROOT/'blender'/('signal_'+name+'.blend')),{scene},fake_user=True)
    bpy.ops.object.select_all(action='DESELECT')
    for obj in scene.objects:obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),use_selection=True,use_active_scene=True,export_yup=True,export_cameras=False,export_lights=False,export_animations=False)
    print('SIGNAL_CONTROL_EXPORTED',name,flush=True)

start('keypad')
scene.name='ARIADNA | navigation keypad'
box('Keypad base',(0,0,.011),(.29,.215,.022),'Brushed alloy',bevel=.006)
layout=[['1','2','3'],['4','5','6'],['7','8','9'],['Back','0','Enter']]
for row,values in enumerate(layout):
    for col,value in enumerate(values):
        x=(col-1)*.087;y=.075-row*.05
        key=empty('Key'+value,(x,y,.027),root)
        box('Key well',(x,y,.024),(.078,.045,.009),'Cable rubber',bevel=.002)
        box('Key cap',(x,y,.032),(.070,.038,.014),'Ochre' if value=='Enter' else 'Cream enamel',key,.003)
        data=bpy.data.curves.new('Key legend','FONT');data.body={'Back':'<','Enter':'ВВОД'}.get(value,value)
        data.font=font;data.size=.011 if value=='Enter' else .020;data.align_x='CENTER';data.align_y='CENTER'
        obj=bpy.data.objects.new('Key legend',data);scene.collection.objects.link(obj);obj.location=(x,y,.040)
        bpy.context.view_layer.objects.active=obj;bpy.ops.object.select_all(action='DESELECT');obj.select_set(True);bpy.ops.object.convert(target='MESH')
        finish(bpy.context.object,'Key legend','Soot',key)
write('keypad')
