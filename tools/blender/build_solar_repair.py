"""Separate editable EVA service units, authored in the live Blender through MCP.
Blender Z is up; the service faces look toward -Y (Godot +Z).
"""
from pathlib import Path
import bpy, math
from mathutils import Vector

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'assetss/blender/solar_repair'
TEX=OUT/'repair_atlas.png'
OUT.mkdir(parents=True,exist_ok=True)
MATS={}
image=bpy.data.images.load(str(TEX),check_existing=True); image.pack()
for index,name in enumerate(('Cream enamel','Brushed alloy','Cable rubber','Silicon cells')):
    mat=bpy.data.materials.new('EVA repair | '+name);mat.use_nodes=True
    p=mat.node_tree.nodes.get('Principled BSDF');p.inputs['Roughness'].default_value=.79
    p.inputs['Metallic'].default_value=.15 if index==1 else 0
    t=mat.node_tree.nodes.new('ShaderNodeTexImage');t.image=image;t.interpolation='Closest'
    mat.node_tree.links.new(t.outputs['Color'],p.inputs['Base Color']);MATS[name]=mat
for name,color in [('Ochre',(.42,.28,.075,1)),('Soot',(.022,.017,.013,1)),('Lettering',(.69,.70,.62,1)),('Red',(.30,.05,.035,1)),('Green',(.12,.29,.17,1))]:
    mat=bpy.data.materials.new('EVA repair | '+name);mat.diffuse_color=color;mat.use_nodes=True
    p=mat.node_tree.nodes.get('Principled BSDF');p.inputs['Base Color'].default_value=color;p.inputs['Roughness'].default_value=.84;MATS[name]=mat
font=bpy.data.fonts.load('C:/Windows/Fonts/arial.ttf')

def parent(o,p):
    bpy.context.view_layer.update()
    w=o.matrix_world.copy();o.parent=p;o.matrix_world=w
    bpy.context.view_layer.update()
    return o

def empty(name,pos=(0,0,0),p=None):
    o=bpy.data.objects.new(name,None);scene.collection.objects.link(o);o.location=pos
    if p:parent(o,p)
    return o

def finish(o,name,mat,p,bevel=0):
    o.name=name;o.data.materials.append(MATS[mat])
    if bevel:
        m=o.modifiers.new('Machined edge','BEVEL');m.width=bevel;m.segments=2
        bpy.context.view_layer.objects.active=o;bpy.ops.object.modifier_apply(modifier=m.name)
    if mat in ('Cream enamel','Brushed alloy','Cable rubber','Silicon cells'):
        index=('Cream enamel','Brushed alloy','Cable rubber','Silicon cells').index(mat)
        bpy.context.view_layer.objects.active=o
        bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.uv.smart_project(island_margin=.015);bpy.ops.object.mode_set(mode='OBJECT')
        for uv in o.data.uv_layers.active.data:
            uv.uv.x=uv.uv.x*.46+.02+(index%2)*.5
            uv.uv.y=uv.uv.y*.46+.02+(.5 if index<2 else 0)
    parent(o,p);return o

def box(name,pos,size,mat='Cream enamel',p=None,bevel=.006):
    bpy.ops.mesh.primitive_cube_add(size=1,location=pos);o=bpy.context.object;o.dimensions=size
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    return finish(o,name,mat,p or root,bevel)

def bar(name,a,b,r=.014,mat='Brushed alloy',p=None,vertices=10):
    a,b=Vector(a),Vector(b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices,radius=r,depth=(b-a).length,location=(a+b)/2)
    o=bpy.context.object;o.rotation_euler=(b-a).to_track_quat('Z','Y').to_euler()
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    return finish(o,name,mat,p or root,.002)

def tube(name,pts,r=.013,mat='Cable rubber',p=None):
    curve=bpy.data.curves.new(name,'CURVE');curve.dimensions='3D';curve.resolution_u=8;curve.bevel_depth=r;curve.bevel_resolution=1
    s=curve.splines.new('BEZIER');s.bezier_points.add(len(pts)-1)
    for b,co in zip(s.bezier_points,pts):b.co=co;b.handle_left_type='AUTO';b.handle_right_type='AUTO'
    o=bpy.data.objects.new(name,curve);scene.collection.objects.link(o);bpy.context.view_layer.objects.active=o;o.select_set(True)
    bpy.ops.object.convert(target='MESH');o=bpy.context.object
    return finish(o,name,mat,p or root)

def text(value,pos,size=.025,p=None):
    c=bpy.data.curves.new(value,'FONT');c.body=value;c.font=font;c.size=size;c.align_x='CENTER';c.extrude=.0006;c.bevel_depth=.0002;c.bevel_resolution=0
    o=bpy.data.objects.new('Stencil '+value,c);scene.collection.objects.link(o);o.location=pos;o.rotation_euler=(math.pi/2,0,0)
    bpy.context.view_layer.objects.active=o;bpy.ops.object.select_all(action='DESELECT');o.select_set(True);bpy.ops.object.convert(target='MESH')
    return finish(bpy.context.object,'Stencil '+value,'Lettering',p or root)

def tag(name,value,pos,width=.22,height=.13,size=.06,p=None):
    x,y,z=pos;holder=empty(name,pos,p or root)
    box('Raised identification plate',(x,y,z),(width,.014,height),'Cable rubber',holder,.003)
    text(value,(x,y-.009,z-size*.28),size,holder)
    for dx in (-width*.42,width*.42):
        bar('Plate fixing',(x+dx,y-.007,z),(x+dx,y-.014,z),.0045,'Brushed alloy',holder,6)
    return holder

def socket(name,x,z,p=None,label='A2'):
    bar(name+' insulated collar',(x,-.15,z),(x,-.215,z),.039,'Cable rubber',p)
    bar(name+' threaded socket',(x,-.17,z),(x,-.23,z),.033,'Ochre' if label=='A2' else 'Brushed alloy',p,12)
    bar(name+' deep keyed insert',(x,-.225,z),(x,-.231,z),.018,'Soot',p,8)
    for dx,dz in [(-.011,-.008),(.011,-.008),(0,.012)]:bar('Contact pin',(x+dx,-.231,z+dz),(x+dx,-.237,z+dz),.003,'Brushed alloy',p,6)
    tag('SocketTag'+name,label,(x,-.19,z-.085),.16,.075,.054,p)

def bolts(xvalues,zvalues,y=-.13,p=None):
    for x in xvalues:
        for z in zvalues:
            bar('Captive hex screw',(x,y,z),(x,y-.009,z),.013,'Brushed alloy',p,6)
            box('Driver recess',(x,y-.010,z),(.012,.002,.003),'Soot',p,0)

def start(name):
    global scene,root
    scene=bpy.data.scenes.new('ARIADNA | solar repair | '+name);bpy.context.window.scene=scene
    scene.unit_settings.system='METRIC';root=empty(name)
    return root

def export(name):
    # Merge each rigid group separately, retaining clean named hinge/handle pivots.
    for holder in [o for o in list(scene.objects) if o.type=='EMPTY']:
        parts=[o for o in list(holder.children) if o.type=='MESH']
        if not parts:continue
        bpy.ops.object.select_all(action='DESELECT')
        for o in parts:o.select_set(True)
        bpy.context.view_layer.objects.active=parts[0];bpy.ops.object.join();parts[0].name=holder.name+'Art'
    bpy.data.libraries.write(str(ROOT/'blender'/('solar_repair_'+name+'.blend')),{scene},fake_user=True)
    bpy.ops.object.select_all(action='DESELECT')
    for o in scene.objects:o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),use_selection=True,use_active_scene=True,export_yup=True,export_cameras=False,export_lights=False,export_animations=False)
    print('SOLAR_REPAIR_EXPORTED',name,sum(len(o.data.polygons) for o in scene.objects if o.type=='MESH'),flush=True)

start('service_box')
box('Recessed rear pan',(0,.065,.50),(1.00,.15,.90),'Brushed alloy')
for x in (-.525,.525):box('Folded enclosure side',(x,-.10,.5),(.05,.47,.90))
for z in (.025,.975):box('Gasket channel',(0,-.10,z),(1.10,.47,.05))
box('Inner backplate',(0,-.02,.51),(.96,.02,.85),'Brushed alloy')
for x in (-.48,.48):bar('Recessed cover seal',(x,-.335,.04),(x,-.335,.96),.008,'Cable rubber')
for z in (.04,.96):bar('Recessed cover seal',(-.48,-.335,z),(.48,-.335,z),.008,'Cable rubber')
cover=empty('ServiceCover',(0,-.15,.96),root)
box('Ribbed access cover',(0,-.17,.50),(1.02,.045,.93),p=cover)
for z in (.19,.24,.29,.72):box('Pressed reinforcement',(0,-.198,z),(.78,.014,.016),'Brushed alloy',cover)
box('Cover data plate',(0,-.202,.56),(.62,.007,.18),'Cable rubber',cover)
text('СБ-2 / СИЛОВОЙ БЛОК',(0,-.209,.60),.036,cover)
text('ОТКЛЮЧИТЬ ПЕРЕД ВСКРЫТИЕМ',(0,-.209,.55),.024,cover)
bolts([-.43,.43],[.09,.90],-.204,cover)
for x in (-.36,.36):bar('Cover hinge barrel',(x-.08,-.15,.96),(x+.08,-.15,.96),.026,p=cover)
for i,x in enumerate((-.43,.43)):
    latch=empty('CoverLatch%d'%i,(x,-.22,.12),cover)
    bar('Quarter-turn spindle',(x,-.20,.12),(x,-.25,.12),.022,p=latch)
    box('Captive latch handle',(x,-.259,.12),(.11,.025,.035),'Ochre',latch)
    text(str(i+1),(x,-.202,.20),.032,cover)
cover.location.y-=.19
bpy.context.view_layer.update()
lever=empty('IsolationLever',(-.65,-.12,.58),root)
box('Isolator housing',(-.65,-.03,.55),(.21,.16,.35),'Brushed alloy')
bar('Isolator spindle',(-.65,-.10,.58),(-.65,-.22,.58),.025,p=lever)
bar('Power handle',(-.65,-.23,.58),(-.65,-.23,.73),.021,'Red',lever)
text('I / 0',(-.65,-.122,.82),.033)
box('Diagnostic instrument',(0,-.087,.79),(.78,.09,.22),'Cable rubber')
display=empty('DiagnosticGlass',(0,-.14,.79),root)
glass=box('Instrument glass',(0,-.14,.79),(.69,.009,.14),'Soot',display,.002)
uv=glass.data.uv_layers.active or glass.data.uv_layers.new(name='DisplayUV')
for poly in glass.data.polygons:
    for loop in poly.loop_indices:
        point=glass.matrix_world@glass.data.vertices[glass.data.loops[loop].vertex_index].co
        uv.data[loop].uv=((point.x+.345)/.69,(point.z-.72)/.14)
socket('MainSocket',-.19,.49,label='A2')
dead=empty('BurntPlug',(-.32,-.25,.35),root)
bar('Charred connector',(-.32,-.14,.35),(-.32,-.26,.35),.04,'Soot',dead)
tube('Damaged cable',[(-.32,-.25,.35),(-.31,-.25,.24),(-.18,-.24,.20)],.018,'Soot',dead)
for dx in (-.012,0,.012):tube('Broken copper strand',[(-.18+dx,-.24,.20),(-.12+dx,-.27,.19),(-.08+dx,-.25,.23)],.0025,'Ochre',dead)
plug=empty('SparePlug',(.26,-.21,.40),root)
bar('Spare connector shell',(.26,-.15,.4),(.26,-.28,.4),.037,'Cable rubber',plug)
for y in (-.17,-.20,-.23):bar('Connector grip ring',(.26,y,.4),(.26,y-.012,.4),.043,'Ochre',plug)
text('A2',(.26,-.29,.42),.035,plug)
tag('SourceTag','НАЧАЛО A2',(-.19,-.32,.62),.43,.095,.048)
for x in (-.37,-.01):bar('Source tag standoff',(x,-.13,.62),(x,-.315,.62),.006,'Brushed alloy')
tag('SpareTag','ЗАПАС A2',(.26,-.16,.60),.34,.095,.045)
coil=empty('SpareCoil',(0,0,0),root)
pts=[(.24+.14*math.cos(t),-.09-.006*t,.23+.11*math.sin(t)) for t in [i*.16 for i in range(120)]]
tube('Stowed reserve cable',pts,.012,p=coil)
for x in (-.55,.55):
    box('Mounting lug',(x,.04,.1),(.16,.09,.12),'Brushed alloy')
bolts([-.59,.59],[.1],-.01)
export('service_box')

start('remote_box')
box('Connector box',(0,.01,.30),(.70,.19,.60),'Cream enamel')
box('Recessed face',(0,-.095,.30),(.60,.012,.48),'Brushed alloy')
bolts([-.28,.28],[.07,.53],-.108)
for x,name in [(-.20,'B1'),(0,'A2'),(.20,'B2')]:socket('Port'+name,x,.34,label=name)
box('Engraved junction plate',(0,-.11,.49),(.48,.006,.075),'Cable rubber')
text('СБ-2 / ВВОД',(0,-.119,.475),.032)
tag('DestinationTag','КОНЕЦ A2',(0,-.115,.13),.47,.10,.055)
end=empty('RemotePlug',(0,-.235,.34),root)
bar('Disconnected line coupler',(0,-.23,.34),(0,-.34,.34),.034,'Cable rubber',end)
bar('Locking collar',(0,-.28,.34),(0,-.30,.34),.043,'Ochre',end)
export('remote_box')

start('solar_drive')
box('Hinge base',(0,.04,.17),(.28,.16,.34),'Brushed alloy')
bolts([-.09,.09],[.07,.27],-.05)
bar('Vertical hinge pin',(0,-.04,.05),(0,-.04,1.40),.046)
for z in (.12,.35,1.05,1.32):bar('Hinge bearing',(0,-.04,z-.04),(0,-.04,z+.04),.065,'Cable rubber')
blade=empty('SolarBlade',(0,-.04,.18),root)
# The blade turns on collars around the shaft, with spokes entering its leading rail.
for z in (.35,1.05,1.32):
    bar('Rotating hinge collar',(0,-.04,z-.031),(0,-.04,z+.031),.074,'Brushed alloy',blade)
    bar('Hinge collar spoke',(0,-.04,z),(.14,-.04,z),.029,'Brushed alloy',blade)
for x in (.12,2.40):box('Array side rail',(x,-.04,.81),(.06,.13,1.27),'Brushed alloy',blade)
for z in (.20,1.42):box('Array perimeter',(1.26,-.04,z),(2.34,.13,.06),'Brushed alloy',blade)
box('Array substrate',(1.26,-.005,.81),(2.25,.045,1.17),'Cable rubber',blade)
for i in range(8):
    for j in range(4):
        box('Individual silicon cassette',(.285+i*.279,-.042,.355+j*.29),(.268,.022,.278),'Silicon cells',blade,.002)
for x in (.22,.78,1.34,1.90,2.30):
    for z in (.20,1.42):bar('Array frame fastener',(x,-.11,z),(x,-.116,z),.012,p=blade,vertices=6)
# A swivel on the hinge and a gland on the panel support both ends of this link.
bar('Cable takeoff swivel',(0,-.04,.414),(0,-.04,.486),.076,'Cable rubber',blade)
box('Panel gland backing',(.23,-.041,.63),(.115,.045,.12),'Brushed alloy',blade)
bar('Panel cable gland',(.23,-.025,.63),(.23,-.134,.63),.032,'Brushed alloy',blade)
bar('Panel gland compression ring',(.23,-.092,.63),(.23,-.114,.63),.038,'Cable rubber',blade)
tube('Hinge flexible cable',[(0,-.103,.45),(0,-.15,.45),(.15,-.19,.48),(.23,-.12,.63)],.016,p=blade)
crank=empty('DriveCrank',(0,-.24,.11),root)
box('Reduction gearbox',(0,-.12,.11),(.31,.22,.24),'Cream enamel')
bar('Crank axle',(0,-.20,.11),(0,-.29,.11),.026,p=crank)
bar('Crank lever',(0,-.29,.11),(.13,-.29,.11),.018,p=crank)
bar('Turning grip',(.13,-.29,.11),(.13,-.40,.11),.023,'Cable rubber',crank)
jam=empty('JammedBracket',(.17,-.17,.28),root)
box('Restraint mounting foot',(.12,-.035,.16),(.12,.09,.12),'Brushed alloy')
bar('Captive restraint pin',(.12,-.035,.16),(.12,-.207,.16),.022)
o=box('Bent restraint',(.17,-.17,.28),(.09,.06,.30),'Ochre',jam);o.rotation_euler.y=.4
bar('Restraint anchor washer',(.12,-.194,.16),(.12,-.213,.16),.034,'Brushed alloy',jam)
lock=empty('PanelLock',(-.11,-.15,.40),root)
box('Lock mounting bridge',(-.065,-.075,.40),(.18,.11,.08),'Brushed alloy')
bar('Lock spindle bearing',(-.11,-.08,.40),(-.11,-.175,.40),.034,'Brushed alloy')
bar('Over-centre catch',(-.11,-.13,.40),(-.11,-.237,.40),.025,p=lock)
box('Lock handle',(-.11,-.23,.40),(.10,.035,.04),'Ochre',lock)
bar('Section plate support',(0,-.04,1.32),(0,-.085,1.515),.018)
box('Section identification plate',(.065,-.101,1.53),(.20,.025,.10),'Cable rubber')
text('СБ-2',(.065,-.115,1.55),.045)
box('Drive identification plate',(0,-.228,-.043),(.23,.021,.075),'Cable rubber')
box('Drive plate mounting tab',(0,-.195,-.015),(.16,.06,.065),'Brushed alloy')
text('ПРИВОД',(0,-.24,-.06),.028)
export('solar_drive')

start('cable_route')
tail=empty('SourceTail',p=root)
tube('Source strain relief',[(-.19,-.22,.49),(-.10,-.29,.53),(0,-.25,.61)],.016,p=tail)
for i in range(4):
    segment=empty('CableSegment%d'%i,p=root)
    tube('Reserve harness segment',[(-i*.9,-.25,.61),(-i*.9-.24,-.26,.63),(-i*.9-.65,-.26,.60),(-i*.9-.9,-.25,.61)],.020,'Ochre',segment)
    for dx in (.12,.48,.78):
        bar('Dark cable identification band',(-i*.9-dx-.018,-.26,.61),(-i*.9-dx+.018,-.26,.61),.021,'Cable rubber',segment)
for i in range(3):
    x=-(i+1)*.9
    box('Cable saddle',(x,-.19,.61),(.13,.11,.14),'Brushed alloy')
    bar('Clip hinge pin',(x-.045,-.19,.68),(x+.045,-.19,.68),.015)
    clip=empty('CableClip%d'%i,(x,-.19,.68),root)
    bar('Clip hinge arm',(x,-.19,.68),(x,-.25,.66),.014,'Ochre',clip)
    box('Captive cable strap',(x,-.25,.61),(.065,.035,.12),'Ochre',clip)
    bar('Clip plate stalk',(x,-.19,.66),(x,-.17,.77),.011)
    tag('ClipTag%d'%i,str(i+1),(x,-.17,.79),.22,.14,.102)
export('cable_route')

start('service_rail')
for index,z in enumerate((.06,1.03)):
    holder=empty('Handhold%d'%index,(0,0,z),root)
    bar('Handhold rail',(-.46,-.15,z),(.46,-.15,z),.024,p=holder)
    for x in (-.43,.43):
        bar('Standoff',(x,-.02,z),(x,-.15,z),.019,p=holder)
        box('Bolted foot',(x,.0,z),(.10,.055,.10),'Brushed alloy',holder)
        bolts([x],[z],-.03,p=holder)
export('service_rail')

start('hatch_beacon')
box('Beacon mounting shoe',(0,0,.10),(.24,.08,.20),'Brushed alloy')
box('Amber lens',(0,-.055,.11),(.15,.045,.09),'Ochre')
for x in (-.105,.105):bar('Lens guard',(x,-.09,.055),(x,-.09,.17),.012)
text('ШЛЮЗ',(0,-.043,.23),.036)
export('hatch_beacon')

start('return_button')
box('Airlock return backplate',(0,.010,.23),(.32,.055,.46),'Brushed alloy')
box('Folded return console',(0,-.027,.23),(.28,.055,.42),'Cream enamel')
box('Return label plate',(0,-.058,.365),(.25,.012,.12),'Cable rubber')
text('ВОЗВРАТ',(0,-.066,.385),.031)
text('В КОРАБЛЬ',(0,-.066,.342),.029)
bar('Recessed button collar',(0,-.052,.20),(0,-.079,.20),.078,'Brushed alloy')
bar('Button rubber seal',(0,-.070,.20),(0,-.085,.20),.067,'Cable rubber')
plunger=empty('ReturnPlunger',(0,-.083,.20),root)
bar('Green return button',(0,-.078,.20),(0,-.108,.20),.058,'Green',plunger,16)
text('E',(0,-.110,.185),.038,plunger)
for x in (-.11,.11):
    bolts([x],[.055,.405],-.057)
export('return_button')
print('ALL_SOLAR_REPAIR_KITS_READY')
