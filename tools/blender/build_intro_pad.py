"""Ground launch apron and retracting servicing arm; metre scale, Z up."""
from pathlib import Path
import math,bpy,runpy
from mathutils import Vector
ROOT=Path(__file__).resolve().parents[2]
h=runpy.run_path(str(Path(__file__).with_name('bl_lib.py')))
scene=bpy.data.scenes.new('ARIADNA | mountain launch apron');bpy.context.window.scene=scene
groups={}
for name in ('PadSurface','PadService','GantryFixed','ServiceArmLeft'):
    c=bpy.data.collections.new(name);scene.collection.children.link(c);groups[name]=c
concrete=h['mat']('Weathered launch concrete',(.24,.255,.235),.95)
edge=h['mat']('Apron seams and drains',(.065,.075,.07),.96)
steel=h['mat']('Servicing steel',(.13,.17,.16),.83,.25)
paint=h['mat']('Weathered safety ochre',(.40,.29,.085),.85)
rubber=h['mat']('Insulated umbilical',(.025,.035,.032),.9)
white=h['mat']('Pad stencil',(.54,.55,.44),.95)
lamp=h['mat']('Pad guidance diffuser',(.17,.28,.22),.7,emit=(.22,.45,.30),emit_strength=1.0)

def put(obj,group):
    for c in list(obj.users_collection):c.objects.unlink(obj)
    groups[group].objects.link(obj);return obj
def box(name,size,loc,mat,group='PadService',bevel=.015):return put(h['box'](name,size,loc,mat,bevel=bevel),group)
def bar(name,a,b,radius=.08,mat=steel,group='GantryFixed'):
    a,b=Vector(a),Vector(b)
    o=h['cyl'](name,radius,(b-a).length,(a+b)*.5,mat,verts=10,bevel=.007)
    o.rotation_euler=(b-a).to_track_quat('Z','Y').to_euler();return put(o,group)

# Expansion joints are physical gaps, with drainage beyond the blast clearance.
for ix in range(7):
    for iy in range(9):
        x=(ix-3)*10;y=(iy-4)*10+6
        box('Precast apron slab',(9.95,9.95,.32),(x,y,-.15),concrete,'PadSurface',.012)
box('Central reinforced landing slab',(29.95,29.95,.65),(0,1,-.30),concrete,'PadSurface',.025)
for x in (-17.0,17.0):
    box('Drain trough',(1.0,55,.12),(x,4,.035),edge,'PadSurface')
    for y in range(-22,32,2):
        box('Drain grate slat',(.86,.09,.055),(x,y,.105),steel,'PadSurface',.006)
for x in (-8,8):
    for y in (-9,10):
        box('Landing load spreader',(3.8,4.2,.28),(x,y,.17),steel)
        box('Landing saddle contact',(3.1,3.5,.10),(x,y,.36),edge)
for y in range(-28,42,5):
    box('Broken apron guidance line',(.24,2.8,.008),(0,y,.018),paint,'PadSurface',0)
for x in (-27,27):
    for y in (-28,-12,6,24,42):
        box('Inset guidance light',(.32,.52,.06),(x,y,.05),edge)
        box('Laminated guidance lens',(.21,.35,.026),(x,y,.092),lamp)

# A narrow, braced service tower leaves the valley visible through the windscreen.
for x in (-10.2,-8.8):
    for y in (14,15.4):
        box('Gantry bolted foundation',(.8,.8,.25),(x,y,.11),steel)
        bar('Service tower upright',(x,y,.25),(x,y,15.5),.10)
for z in (1,4,7,10,13,15):
    for y in (14,15.4):bar('Gantry horizontal crossmember',(-10.2,y,z),(-8.8,y,z),.075)
    if z<15:
        for x in (-10.2,-8.8):
            bar('Tower diagonal brace',(x,14,z),(x,15.4,z+2.5),.045)
        bar('Face diagonal brace',(-10.2,14,z),(-8.8,14,z+2.5),.05)
for z in range(1,15):bar('Access ladder rung',(-10.25,15.5,z),(-9.85,15.5,z),.026)
for z in (5,10,15):
    box('Maintenance landing',(2.0,2.3,.09),(-9.5,14.7,z),steel)
    for y in (13.6,15.8):bar('Landing safety rail',(-10.4,y,z+1),(-8.6,y,z+1),.035,paint)
box('Servicing arm pivot housing',(.75,.80,.85),(-8.9,14.7,7.1),steel)
box('Retracting servicing arm',(6.8,.42,.44),(-5.45,14.7,7.1),steel,'ServiceArmLeft')
for x in (-8,-6,-4,-2.1):
    box('Arm inspection cover',(.55,.48,.055),(x,14.7,7.35),paint,'ServiceArmLeft')
    bar('Umbilical support',(x,14.7,7.35),(x,14.7,7.7),.035,steel,'ServiceArmLeft')
put(h['tube']('Flexible servicing conduit',[(-8.7,14.7,7.8),(-6.5,14.7,7.55),(-4,14.7,7.7),(-2.1,14.7,7.3)],.08,rubber,res=2),'ServiceArmLeft')
box('Disconnect coupling',(.45,.55,.72),(-2.0,14.7,7.1),paint,'ServiceArmLeft')
for x,y in ((-24,30),(25,24)):
    box('Utility cabinet base',(1.4,1.0,.20),(x,y,.1),steel)
    box('Weatherproof utility cabinet',(1.15,.75,1.5),(x,y,.95),steel)
    box('Cabinet front lid',(1.0,.06,1.25),(x,y-.40,.98),paint)
    bar('Cabinet latch',(x+.35,y-.45,.8),(x+.35,y-.45,1.1),.025)
for x in (-34,34):
    for y in (-33,43):
        bar('Apron beacon mast',(x,y,0),(x,y,4),.09)
        box('Apron beacon hood',(.6,.5,.15),(x,y,4.1),steel)
        box('Beacon diffuser',(.43,.32,.08),(x,y,3.98),lamp)
# Readable volumetric marking, authored separately from surface materials.
bpy.ops.object.text_add(location=(-5,37,.05))
text=bpy.context.object;text.name='Landing bay stencil';text.data.body='START 04';text.data.size=1.6;text.data.extrude=.001;text.data.materials.append(white);put(text,'PadSurface')
scene.world=bpy.data.worlds.new('Pad daylight');scene.world.use_nodes=True
scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value=.5
bpy.ops.object.light_add(type='SUN',rotation=(.6,-.3,-.6));bpy.context.object.data.energy=2
bpy.ops.object.camera_add(location=(72,78,57));cam=bpy.context.object;cam.rotation_euler=(Vector((0,4,4))-cam.location).to_track_quat('-Z','Y').to_euler();cam.data.lens=45;scene.camera=cam
scene.render.engine='CYCLES';scene.cycles.samples=12;scene.render.resolution_x=1200;scene.render.resolution_y=850;scene.render.resolution_percentage=100
scene.render.filepath=str(ROOT/'.codex_qa/earth_intro/launch_apron.png');bpy.ops.render.render(write_still=True)
bpy.data.libraries.write(str(ROOT/'blender/intro_launch_apron.blend'),{scene},fake_user=True)
print('INTRO_APRON_SAVED',len(scene.objects),'objects')
