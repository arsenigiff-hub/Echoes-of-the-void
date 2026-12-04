"""Two review-only antenna mechanisms on the game's untouched Tripo hull.

Run with Blender 5.3 --background --python this_file.py, or exec through the
project's isolated Blender MCP transport. All outputs stay beside this file.
Logical modelling axes: X across the plate, depth outwards, Z upwards.
The exported neutral asset faces Godot +Z, with origin at bottom centre.
"""
from pathlib import Path
import bpy, bmesh, json, math, itertools
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
if not (ROOT / 'project.godot').exists():
    ROOT = Path('D:/Echoes-of-the-void-main')
HULL_PATH = ROOT/'assetss/blender/eva_shuttle_dock/eva_shuttle_dock.glb'
ATLAS = ROOT/'assetss/blender/solar_repair/repair_atlas.png'
MOUNT = Vector((-3.62, 3.55, 1.48))  # Blender dock-local coordinates.
RES = (1600, 1050)
MATS = {}
ACTIVE_COLLECTION = None
VARIANTS = {}
MOTIONS = {}
CABLES = {}


def p(co):
    return Vector((co[0], -co[1], co[2]))


def link(obj):
    ACTIVE_COLLECTION.objects.link(obj)
    return obj


def move_to_collection(obj):
    for c in list(obj.users_collection): c.objects.unlink(obj)
    ACTIVE_COLLECTION.objects.link(obj)


def material(name, color, metallic=0.0, rough=.78, tile=None):
    m=bpy.data.materials.new(name);m.use_nodes=True;m.diffuse_color=(*color,1)
    n=m.node_tree.nodes.get('Principled BSDF')
    n.inputs['Base Color'].default_value=(*color,1)
    n.inputs['Roughness'].default_value=rough;n.inputs['Metallic'].default_value=metallic
    if tile is not None:
        im=bpy.data.images.load(str(ATLAS),check_existing=True);im.pack()
        tex=m.node_tree.nodes.new('ShaderNodeTexImage');tex.image=im;tex.interpolation='Closest'
        m.node_tree.links.new(tex.outputs['Color'],n.inputs['Base Color'])
    m['atlas_quadrant']=-1 if tile is None else tile
    MATS[name]=m
    return m


def assign(o, mat, parent, bevel=0, role='fixed', contact=''):
    o.name=mat[0] if isinstance(mat,tuple) else o.name
    mat=mat[1] if isinstance(mat,tuple) else mat
    o.data.materials.append(MATS[mat]);o.parent=parent
    o['audit_role']=role;o['intentional_contact']=contact
    if bevel:
        bevel=min(bevel,min(o.dimensions)*.22)
        mod=o.modifiers.new('Manufactured edge radius','BEVEL');mod.width=bevel;mod.segments=2
        bpy.context.view_layer.objects.active=o
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if MATS[mat].get('atlas_quadrant',-1)>=0:
        bpy.context.view_layer.objects.active=o
        bpy.ops.object.select_all(action='DESELECT');o.select_set(True)
        bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT')
        bpy.ops.uv.smart_project(island_margin=.025)
        bpy.ops.object.mode_set(mode='OBJECT')
        q=MATS[mat]['atlas_quadrant']
        for loop in o.data.uv_layers.active.data:
            loop.uv.x=loop.uv.x*.44+.03+(q%2)*.5
            loop.uv.y=loop.uv.y*.44+.03+(.5 if q<2 else 0)
    bm=bmesh.new();bm.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(o.data);bm.free()
    return o


def empty(name, pos=(0,0,0), parent=None):
    o=bpy.data.objects.new(name,None);link(o);o.location=p(pos);o.parent=parent
    o.empty_display_type='PLAIN_AXES';o.empty_display_size=.06
    return o


def mesh(name, verts, faces, mat, parent, role='fixed', bevel=0, contact=''):
    data=bpy.data.meshes.new(name);data.from_pydata([p(v) for v in verts],[],faces);data.update()
    o=link(bpy.data.objects.new(name,data))
    return assign(o,mat,parent,bevel,role,contact)


def box(name, pos, size, mat='Enamel', parent=None, bevel=.008, role='fixed', contact=''):
    bpy.ops.mesh.primitive_cube_add(size=1,location=p(pos));o=bpy.context.object
    move_to_collection(o);o.name=name;o.dimensions=size
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    return assign(o,mat,parent,bevel,role,contact)


def bar(name,a,b,r=.018,mat='Alloy',parent=None,vertices=12,role='fixed',contact=''):
    a,b=p(a),p(b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices,radius=r,depth=(b-a).length,location=(a+b)/2)
    o=bpy.context.object;move_to_collection(o);o.name=name
    o.rotation_euler=(b-a).to_track_quat('Z','Y').to_euler()
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    return assign(o,mat,parent,min(.003,r*.15),role,contact)


def ring(name,center,outer,inner,thick,axis='d',mat='Alloy',parent=None,role='fixed',contact=''):
    v=[];n=24
    for s in (-thick/2,thick/2):
        for radius in (outer,inner):
            for i in range(n):
                t=2*math.pi*i/n
                if axis=='u':co=(center[0]+s,center[1]+radius*math.cos(t),center[2]+radius*math.sin(t))
                else:co=(center[0]+radius*math.cos(t),center[1]+s,center[2]+radius*math.sin(t))
                v.append(co)
    f=[]
    for i in range(n):
        j=(i+1)%n
        f.extend([(i,j,n+j,n+i),(2*n+i,3*n+i,3*n+j,2*n+j),(i,2*n+i,2*n+j,j),(n+i,n+j,3*n+j,3*n+i)])
    return mesh(name,v,f,mat,parent,role,.0012,contact)


def prism(name,profile,u0,u1,mat,parent,role='fixed',contact=''):
    n=len(profile);v=[(u,d,z) for u in (u0,u1) for d,z in profile]
    f=[tuple(range(n-1,-1,-1)),tuple(range(n,2*n))]
    f.extend((i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n))
    return mesh(name,v,f,mat,parent,role,.005,contact)


def cable(name, points, radius, parent, role='cable', mat='Rubber'):
    curve=bpy.data.curves.new(name,'CURVE');curve.dimensions='3D';curve.resolution_u=5
    curve.bevel_depth=radius;curve.bevel_resolution=1;curve.use_fill_caps=True
    s=curve.splines.new('BEZIER');s.bezier_points.add(len(points)-1)
    for b,co in zip(s.bezier_points,points):b.co=p(co);b.handle_left_type='AUTO';b.handle_right_type='AUTO'
    o=link(bpy.data.objects.new(name,curve));o.parent=parent;o.data.materials.append(MATS[mat]);o['audit_role']=role
    return o


def update_cable(obj,points):
    for b,co in zip(obj.data.splines[0].bezier_points,points):b.co=p(co)


def stencil(value,pos,size,parent):
    cu=bpy.data.curves.new('Legible stencil '+value,'FONT');cu.body=value;cu.size=size;cu.align_x='CENTER'
    cu.extrude=.00015;cu.font=bpy.data.fonts.load('C:/Windows/Fonts/arialbd.ttf',check_existing=True)
    o=link(bpy.data.objects.new('Stencil '+value,cu));o.parent=parent;o.location=p(pos)
    o.rotation_euler=(math.pi/2,0,0);o.data.materials.append(MATS['Stencil'])
    o['audit_role']='lettering';return o


def fastener(name,pos,parent,axis='d',r=.013,role='fixed',contact=''):
    u,d,z=pos
    if axis=='u':
        bar(name+' captive head',(u-.008,d,z),(u+.008,d,z),r,'Alloy',parent,6,role,contact)
        box(name+' slot',(u+.0085,d,z),(.001,.014,.003),'Black',parent,0,role,contact)
    else:
        bar(name+' captive head',(u,d-.008,z),(u,d+.008,z),r,'Alloy',parent,6,role,contact)
        box(name+' slot',(u,d+.0085,z),(.014,.001,.003),'Black',parent,0,role,contact)


def hull_at(world_y,world_z):
    start=Vector((-8,world_y,world_z));inv=HULL.matrix_world.inverted()
    hit,loc,normal,index=HULL.ray_cast(inv@start,inv.to_3x3()@Vector((1,0,0)))
    if not hit:raise RuntimeError('No hull under mounting foot')
    return HULL.matrix_world@loc


def fitted_pad(name,u,z,parent):
    bpy.context.view_layer.update();inv=parent.matrix_world.inverted();verts=[]
    for outward in (-.001,.014):
        for du,dz in ((-.055,-.055),(.055,-.055),(.055,.055),(-.055,.055)):
            world=parent.matrix_world@p((u+du,0,z+dz));hit=hull_at(world.y,world.z)
            co=inv@hit;co.y-=outward
            verts.append((co.x,-co.y,co.z))
    faces=[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]
    pad=mesh(name,verts,faces,'Dark alloy',parent,contact='hull_pad: authored 1 mm seating overlap')
    centre=inv@hull_at((parent.matrix_world@p((u,0,z))).y,(parent.matrix_world@p((u,0,z))).z)
    d=-centre.y
    bar(name+' standoff',(u,d+.010,z),(u,.048,z),.024,'Alloy',parent,12,contact='mount_join')
    fastener(name+' bolt',(u,.104,z),parent,r=.014,contact='mount_join')
    return pad


def base(letter):
    root=empty('AntennaRepair_'+letter)
    root.location=MOUNT;root.rotation_euler.z=-math.pi/2
    root['variant']=letter;root['preview_only']=True
    root['facing']='Godot +Z when exported neutral; placement yaw -90 deg'
    root['mount_dock_local_godot']=[MOUNT.x,MOUNT.z,-MOUNT.y]
    box(letter+' mounting plate',(0,.065,.37),(.82,.065,.74),'Enamel',root,.018,contact='mount_join')
    box(letter+' bottom reinforcement',(0,.112,.087),(.68,.036,.10),'Dark alloy',root,.008,contact='mount_join')
    for u,z in itertools.product((-.34,.34),(.105,.635)):fitted_pad(letter+' hull pad',u,z,root)
    for u in (-.24,.24):
        prism(letter+' triangular foot gusset',[(.108,.12),(.25,.12),(.108,.29)],u-.018,u+.018,'Alloy',root,contact='mount_join')
    box(letter+' ID plate',(-.23,.111,.37),(.22,.012,.095),'Black',root,.003,contact='plate_join')
    stencil('COM-3',(-.23,.119,.352),.039,root)
    return root


def dish(parent,prefix,centre=(0,.30,.38),radius=.33):
    # Closed, thick parabolic reflector with rolled rim and a real feed cage.
    n=24;rings=5;verts=[]
    for back in (False,True):
        for j in range(rings):
            r=radius*(.07+.93*j/(rings-1))
            for i in range(n):
                t=math.tau*i/n;d=centre[1]+.105*(r/radius)**2-(.015 if back else 0)
                verts.append((centre[0]+r*math.cos(t),d,centre[2]+r*math.sin(t)))
    faces=[];side=rings*n
    for off in (0,side):
        for j in range(rings-1):
            for i in range(n):
                a=off+j*n+i;b=off+j*n+(i+1)%n
                faces.append((a,b,b+n,a+n))
    for i in range(n):
        j=(i+1)%n
        faces.extend([(i,side+i,side+j,j),((rings-1)*n+i,(rings-1)*n+j,side+(rings-1)*n+j,side+(rings-1)*n+i)])
    bowl=mesh(prefix+' formed reflector',verts,faces,'Dish alloy',parent,'dish')
    ring(prefix+' rolled perimeter',(centre[0],centre[1]+.105,centre[2]),radius+.006,radius-.010,.016,'d','Dark alloy',parent,'dish')
    bar(prefix+' rear feed body',(0,centre[1]-.055,centre[2]),(0,centre[1]+.020,centre[2]),.072,'Dark alloy',parent,16,'dish',contact='dish_join')
    bar(prefix+' central feed',(0,centre[1]+.02,centre[2]),(0,centre[1]+.28,centre[2]),.019,'Alloy',parent,12,'dish',contact='dish_join')
    bar(prefix+' feed cap',(0,centre[1]+.265,centre[2]),(0,centre[1]+.31,centre[2]),.048,'Enamel',parent,12,'dish',contact='dish_join')
    for a in (math.radians(30),math.radians(150),math.radians(270)):
        u=radius*.87*math.cos(a);z=centre[2]+radius*.87*math.sin(a)
        bar(prefix+' feed support',(u,centre[1]+.079,z),(0,centre[1]+.278,centre[2]),.007,'Alloy',parent,8,'dish',contact='dish_join')
    # Rear ribs articulate the form and reinforce the thin reflector.
    for a in range(0,360,60):
        t=math.radians(a)
        bar(prefix+' formed rear rib',(0,centre[1]-.023,centre[2]),(radius*.92*math.cos(t),centre[1]+.065,centre[2]+radius*.92*math.sin(t)),.008,'Dark alloy',parent,8,'dish',contact='dish_join')
    return bowl


def build_a():
    root=base('A')
    box('A reduction housing',(0,.192,.33),(.37,.16,.29),'Enamel',root,.025,contact='housing_join')
    box('A bearing base',(0,.209,.545),(.45,.14,.12),'Dark alloy',root,.012,contact='bearing_join')
    for u in (-.265,.265):
        prism('A protective yoke cheek',[(.145,.50),(.40,.50),(.42,.68),(.36,.79),(.20,.79),(.145,.65)],u-.026,u+.026,'Enamel',root,contact='bearing_join')
        ring('A spindle bearing',(u,.285,.665),.078,.049,.036,'u','Dark alloy',root,contact='bearing_join')
        for d,z in ((.20,.55),(.35,.55)):fastener('A yoke screw',(u-.031 if u<0 else u+.031,d,z),root,'u',.012,contact='bearing_join')
    bar('A hinge spindle',(-.315,.285,.665),(.315,.285,.665),.046,'Alloy',root,16,contact='bearing_join')
    hinge=empty('A_DishHinge',(0,.285,.665),root)
    hinge['axis']='X';hinge['angle_degrees']=[-35,25]
    prism('A pivot cradle',[(-.01,-.035),(.11,-.035),(.26,.24),(.29,.34),(.18,.40),(.10,.24)],-.085,.085,'Alloy',hinge,'dish','bearing_join')
    box('A antenna back block',(0,.231,.34),(.19,.12,.17),'Enamel',hinge,.013,'dish','dish_join')
    dish(hinge,'A')
    bar('A crank shoulder',(.30,0,0),(.40,0,0),.057,'Dark alloy',hinge,16,'dish','bearing_join')
    prism('A shaped manual crank',[(0,-.045),(.07,-.04),(.22,-.28),(.20,-.35),(.15,-.34),(-.035,-.03)],.38,.415,'Ochre',hinge,'dish','crank_join')
    bar('A crank grip axle',(.395,.18,-.31),(.605,.18,-.31),.006882353,'Alloy',hinge,12,'dish','crank_join')
    bar('A ergonomic rubber grip',(.445,.18,-.31),(.585,.18,-.31),.013,'Rubber',hinge,12,'dish','crank_join')
    for u in (.458,.48,.502,.524,.546,.568):ring('A grip raised band',(u,.18,-.31),.013573529,.011470588,.007,'u','Rubber',hinge,'dish','crank_join')
    empty('A_CrankGripContact',(.515,.193573529,-.31),hinge)
    # Release latch is beside the spindle, visibly distinct from the crank.
    lock=empty('A_LockPin',(-.35,.405,.495),root);lock['linear_travel_m']=.055
    box('A lock guide',(-.315,.405,.495),(.07,.11,.105),'Dark alloy',root,.008,contact='lock_join')
    bar('A locking pin',(-.01,0,0),(-.12,0,0),.014,'Alloy',lock,12,'lock','lock_join')
    bar('A release knob',(-.09,0,0),(-.14,0,0),.031,'Ochre',lock,12,'lock','lock_join')
    ring('A release collar',(-.09,0,0),.032,.021,.01,'u','Red',lock,'lock','lock_join')
    empty('A_ReleaseGripContact',(-.13,.025,0),lock)
    stencil('LOCK',(-.16,.116,.14),.036,root)
    # Strain reliefs and a slack cable remain attached throughout articulation.
    bar('A fixed cable gland',(-.20,.13,.24),(-.20,.205,.24),.029,'Dark alloy',root,12,contact='cable_end')
    c=cable('A articulated signal cable',[(0,.50,1),(-.14,.42,.90),(-.37,.19,.68),(-.39,.20,.43),(-.20,.20,.24)],.012,root)
    CABLES['A']=c;MOTIONS['A']=hinge
    for z in (.27,.33,.39):box('A housing cooling slot',(.07,.275,z),(.18,.003,.018),'Black',root,.003,contact='housing_join')
    VARIANTS['A']=root
    set_a(-18)
    return root


def set_a(degrees):
    h=MOTIONS['A'];h.rotation_euler.x=math.radians(degrees);bpy.context.view_layer.update()
    root=VARIANTS['A'];inv=root.matrix_world.inverted()
    def relative(co):
        q=inv@h.matrix_world@p(co);return (q.x,-q.y,q.z)
    update_cable(CABLES['A'],[relative((0,.205,.34)),relative((-.38,.13,.30)),(-.40,.11,.68),(-.40,.13,.43),(-.20,.20,.24)])


def cavity_box(root):
    w,h=.58,.48;z=.39;ch=.026;wall=.034
    def profile(width,height):
        a,b=width/2,height/2
        return [(-a+ch,-b),(a-ch,-b),(a,-b+ch),(a,b-ch),(a-ch,b),(-a+ch,b),(-a,b-ch),(-a,-b+ch)]
    outer=profile(w,h);inner=profile(w-2*wall,h-2*wall)
    v=[]
    for contour,d in ((outer,.15),(outer,.37),(inner,.37),(inner,.205)):
        v.extend((u,d,z+dz) for u,dz in contour)
    n=8;f=[tuple(range(7,-1,-1)),tuple(range(24,32))]
    for i in range(n):
        j=(i+1)%n;f.extend([(i,j,n+j,n+i),(n+i,n+j,2*n+j,2*n+i),(2*n+i,2*n+j,3*n+j,3*n+i)])
    o=mesh('B recessed sealed connector well',v,f,'Enamel',root,bevel=.004,contact='housing_join')
    # A real wall penetration, not a cable drawn through an uncut panel.
    cutter=bar('B temporary gland bore',(.20,.28,.255),(.38,.28,.255),.025,'Black',root,16)
    mod=o.modifiers.new('Machined cable entry bore','BOOLEAN');mod.operation='DIFFERENCE';mod.solver='EXACT';mod.object=cutter
    bpy.context.view_layer.objects.active=o;bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(cutter,do_unlink=True)
    return o


def connector(root,name,u,z):
    ring(name+' flange',(u,.219,z),.068,.030,.018,'d','Alloy',root,contact='socket_join')
    ring(name+' insulated barrel',(u,.247,z),.048,.030,.045,'d','Rubber',root,contact='socket_join')
    bar(name+' black insert',(u,.215,z),(u,.245,z),.028,'Black',root,12,contact='socket_join')
    for a in (0,90,180,270):
        t=math.radians(a)
        bar(name+' contact',(u+.014*math.cos(t),.247,z+.014*math.sin(t)),(u+.014*math.cos(t),.269,z+.014*math.sin(t)),.004,'Copper',root,8,contact='socket_join')


def build_b():
    root=base('B');cavity_box(root)
    box('B fixed antenna spine',(0,.165,.79),(.13,.13,.41),'Dark alloy',root,.014,contact='mast_join')
    prism('B mast reinforcing web',[(.09,.61),(.27,.61),(.17,.95),(.09,.95)],-.10,.10,'Alloy',root,contact='mast_join')
    head=empty('B_FixedReflector',(0,.19,.93),root);head.rotation_euler.x=math.radians(-18)
    dish(head,'B',(0,.09,.19),.30)
    connector(root,'B captive line socket',.13,.43)
    connector(root,'B fixed reference socket',-.13,.34)
    bar('B reference port dust cap',(-.13,.258,.34),(-.13,.287,.34),.043,'Dark alloy',root,12,contact='socket_join')
    ring('B reference cap rim',(-.13,.285,.34),.047,.031,.013,'d','Ochre',root,contact='socket_join')
    plug=empty('B_CaptiveConnector',(.13,.29,.43),root);plug['linear_depth_travel_m']=.17
    bar('B keyed signal plug',(0,-.045,0),(0,.035,0),.039,'Dark alloy',plug,12,'plug','socket_join')
    ring('B plug locking collar',(0,-.006,0),.047,.029,.035,'d','Ochre',plug,'plug','socket_join')
    bar('B plug rubber tail',(0,.025,0),(0,.054,0),.026,'Rubber',plug,12,'plug','cable_end')
    empty('B_ConnectorGripContact',(0,.048,0),plug)
    ring('B side entry gland',(.291,.28,.255),.037,.023,.023,'u','Dark alloy',root,contact='cable_entry')
    bar('B lower fixed strain relief',(.13,.12,-.015),(.13,.19,-.015),.03,'Dark alloy',root,12,contact='cable_end')
    flex=cable('B captive connector service loop',[(.13,.344,.43),(.18,.33,.29),(.26,.28,.255),(.36,.28,.255),(.405,.30,.14),(.35,.24,-.015),(.13,.19,-.015)],.011,root)
    CABLES['B']=flex
    hinge=empty('B_ServiceCoverHinge',(0,.387,.67),root);hinge['axis']='X';hinge['angle_degrees']=[0,-105]
    for u in (-.225,.225):
        bar('B fixed hinge lug',(u-.045,.387,.67),(u+.045,.387,.67),.028,'Alloy',root,12,contact='hinge_join')
    bar('B cover hinge pin',(-.18,0,0),(.18,0,0),.016,'Alloy',hinge,12,'cover','hinge_join')
    box('B pressed cover',(0,.012,-.28),(.625,.027,.49),'Enamel',hinge,.019,'cover')
    box('B cover gasket',(0,-.007,-.28),(.565,.013,.43),'Rubber',hinge,.012,'cover','gasket_join')
    for u in (-.23,.23):box('B stamped lid stiffener',(u,.035,-.28),(.024,.012,.35),'Dark alloy',hinge,.006,'cover','cover_join')
    for u in (-.14,.14):box('B hinge strap',(u,0,-.042),(.035,.025,.085),'Alloy',hinge,.003,'cover','hinge_join')
    box('B lower cover grip',(0,.064,-.475),(.23,.05,.058),'Ochre',hinge,.013,'cover','cover_join')
    empty('B_CoverPalmContact',(0,.093,-.475),hinge)
    # Captive latch belongs to the cover; its receiver sits on the fixed well.
    latch=empty('B_CoverLatch',(0,.042,-.545),hinge)
    bar('B latch captive shaft',(0,-.012,0),(0,.04,0),.015,'Alloy',latch,12,'cover','latch_join')
    box('B latch lever',(0,.045,-.012),(.12,.022,.035),'Dark alloy',latch,.007,'cover','latch_join')
    box('B latch keeper',(0,.451,.110),(.15,.06,.045),'Dark alloy',root,.006,contact='latch_join')
    stencil('LINK',(-.015,.113,.72),.04,root)
    MOTIONS['B']=(hinge,plug);VARIANTS['B']=root
    set_b(-98,.17)
    return root


def set_b(cover_degrees,offset):
    hinge,plug=MOTIONS['B'];hinge.rotation_euler.x=math.radians(cover_degrees)
    plug.location=p((.13,.29+offset,.43))
    update_cable(CABLES['B'],[(.13,.344+offset,.43),(.18,.33+offset*.85,.29),(.26,.28,.255),(.36,.28,.255),(.405,.30,.14),(.35,.24,-.015),(.13,.19,-.015)])
    bpy.context.view_layer.update()


def children(root):
    return [root]+list(root.children_recursive)


def bounds(objects):
    pts=[]
    for o in objects:
        if o.type in ('MESH','CURVE','FONT'):
            pts.extend(o.matrix_world@Vector(v) for v in o.bound_box)
    return {'min':[round(min(v[i] for v in pts),6) for i in range(3)],'max':[round(max(v[i] for v in pts),6) for i in range(3)]}


def topology(objects):
    rows=[];deps=bpy.context.evaluated_depsgraph_get()
    for o in objects:
        if o.type not in ('MESH','CURVE','FONT'):continue
        evaluated=o.evaluated_get(deps);me=evaluated.to_mesh();bm=bmesh.new();bm.from_mesh(me)
        raw_nonmanifold=sum(not e.is_manifold for e in bm.edges)
        before=len(bm.verts);bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=1e-6)
        duplicate_vertices=before-len(bm.verts)
        bm.normal_update()
        zero=sum(f.calc_area()<1e-10 for f in bm.faces)
        nonmanifold=sum(not e.is_manifold for e in bm.edges)
        face_keys={};duplicates=0
        for f in bm.faces:
            key=tuple(sorted(tuple(round(float(c),6) for c in v.co) for v in f.verts))
            duplicates+=key in face_keys;face_keys[key]=1
        volume=bm.calc_volume(signed=True) if not nonmanifold else None
        rows.append({'name':o.name,'role':o.get('audit_role',''), 'vertices':len(me.vertices),'faces':len(me.polygons),'degenerate_faces':zero,'duplicate_faces':duplicates,'coincident_vertices':duplicate_vertices,'raw_render_seam_edges':raw_nonmanifold,'nonmanifold_edges':nonmanifold,'signed_volume':volume,'normal_zero_faces':sum(f.normal.length<.99 for f in bm.faces)})
        bm.free();evaluated.to_mesh_clear()
    return rows


def surface_tree(o):
    deps=bpy.context.evaluated_depsgraph_get();ev=o.evaluated_get(deps);me=ev.to_mesh()
    vs=[o.matrix_world@v.co for v in me.vertices];fs=[tuple(x.vertices) for x in me.polygons]
    bvh=BVHTree.FromPolygons(vs,fs,all_triangles=False,epsilon=0)
    ev.to_mesh_clear();return bvh


def bb_overlap(a,b):
    for i in range(3):
        if a['max'][i] < b['min'][i]-.00001 or b['max'][i] < a['min'][i]-.00001:return False
    return True


def audit_motion(letter):
    root=VARIANTS[letter]
    objs=[o for o in children(root) if o.type in ('MESH','CURVE')]
    static=[o for o in objs if o.get('audit_role')=='fixed']
    static_data={o.name:(surface_tree(o),bounds([o])) for o in static}
    hull_tree=surface_tree(HULL)
    expected=[];unexpected=[];cases=0;hull_hits=[]
    poses=([('hinge',v,0) for v in range(-35,26,5)]+[('release_pin',-18,v/1000) for v in range(0,56,5)]) if letter=='A' else [('cover',v,0) for v in range(0,-106,-7)]+[('connector',-105,v/100) for v in range(0,18,1)]
    for kind,a,b in poses:
        if letter=='A':
            set_a(a)
            pin=next(o for o in children(root) if o.name=='A_LockPin')
            pin.location=p((-.35-b,.405,.495));bpy.context.view_layer.update()
        else:set_b(a,b)
        cases+=1
        moving=[o for o in objs if o.get('audit_role') in ('dish','cover','plug','cable','lock')]
        moving_data={o.name:(surface_tree(o),bounds([o])) for o in moving}
        for m in moving:
            mt,mb=moving_data[m.name]
            overlaps=mt.overlap(hull_tree)
            if overlaps:hull_hits.append({'pose':(kind,a,b),'object':m.name,'triangle_pairs':len(overlaps)})
            for s in static:
                st,sb=static_data[s.name]
                if not bb_overlap(mb,sb):continue
                hit=mt.overlap(st)
                if not hit:continue
                contact=m.get('intentional_contact','');sc=s.get('intentional_contact','')
                allowed=(contact and contact==sc) or (m.get('audit_role')=='cable' and sc in ('cable_end','cable_entry','socket_join'))
                row={'pose':(kind,a,b),'moving':m.name,'fixed':s.name,'triangle_pairs':len(hit)}
                (expected if allowed else unexpected).append(row)
        if letter=='B':
            # Legal cover travel occurs with the connector fully seated. During
            # connector travel the cover is fully open; both are tested above.
            covers=[o for o in moving if o.get('audit_role')=='cover']
            others=[o for o in moving if o.get('audit_role') in ('plug','cable')]
            for c in covers:
                ct,cb=moving_data[c.name]
                for o in others:
                    ot,ob=moving_data[o.name]
                    if bb_overlap(cb,ob):
                        hit=ct.overlap(ot)
                        if hit:unexpected.append({'pose':(kind,a,b),'moving':c.name,'fixed':o.name,'triangle_pairs':len(hit)})
    return {'poses_tested':cases,'unexpected_surface_intersections':unexpected,'intentional_joint_contacts':expected,'moving_or_cable_hull_intersections':hull_hits,'method':'BVH triangle surface overlap after broad-phase bounds; actual hull; intentional bearing/gland contacts classified separately. Not a hand/skin or physics audit.'}


def setup_scene():
    global ACTIVE_COLLECTION,HULL
    bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
    for collection in list(bpy.data.collections):
        if collection.name.startswith(('Original game hull context','Variant A','Variant B','Review camera and real lights')):
            bpy.data.collections.remove(collection)
    ACTIVE_COLLECTION=bpy.data.collections.new('Original game hull context');bpy.context.scene.collection.children.link(ACTIVE_COLLECTION)
    bpy.ops.import_scene.gltf(filepath=str(HULL_PATH))
    for o in list(bpy.context.selected_objects):move_to_collection(o)
    HULL=bpy.data.objects['AriadnaTripoHull']
    for o in ACTIVE_COLLECTION.objects:
        if o.name in ('TetherArt','InnerGateArt','InteriorLiner'):o.hide_render=True;o.hide_set(True)
    for name,color,metallic,tile in (
        ('Enamel',(.44,.43,.34),.1,0),('Alloy',(.33,.35,.34),.68,1),
        ('Rubber',(.035,.035,.029),0,2),('Dark alloy',(.105,.12,.115),.5,None),
        ('Dish alloy',(.31,.33,.32),.58,1),('Ochre',(.44,.29,.065),.16,None),
        ('Black',(.018,.021,.019),0,None),('Stencil',(.70,.71,.64),0,None),
        ('Red',(.32,.055,.035),.05,None),('Copper',(.42,.28,.13),.65,None)):
        material(name,color,metallic,tile=tile)
    for letter,builder in (('A',build_a),('B',build_b)):
        ACTIVE_COLLECTION=bpy.data.collections.new('Variant '+letter);bpy.context.scene.collection.children.link(ACTIVE_COLLECTION)
        builder()
    ACTIVE_COLLECTION=bpy.data.collections.new('Review camera and real lights');bpy.context.scene.collection.children.link(ACTIVE_COLLECTION)
    scene=bpy.context.scene
    scene.render.engine='CYCLES';scene.cycles.device='CPU';scene.cycles.samples=24;scene.cycles.use_denoising=True
    scene.render.resolution_x=RES[0];scene.render.resolution_y=RES[1];scene.render.resolution_percentage=100
    scene.render.image_settings.file_format='PNG';scene.render.film_transparent=False
    scene.world.use_nodes=True;scene.world.node_tree.nodes.get('Background').inputs['Color'].default_value=(.010,.014,.019,1)
    scene.world.node_tree.nodes.get('Background').inputs['Strength'].default_value=.18
    scene.view_settings.view_transform='AgX';scene.view_settings.look='AgX - Medium High Contrast';scene.view_settings.exposure=.5
    cam_data=bpy.data.cameras.new('Review eye');cam=link(bpy.data.objects.new('Review eye',cam_data));scene.camera=cam
    cam.location=(-7.6,1.05,3.55);target=Vector((-3.62,3.25,2.14))
    cam.rotation_euler=(target-Vector(cam.location)).to_track_quat('-Z','Y').to_euler();cam.data.lens=48
    def area(name,pos,target,power,size,color):
        data=bpy.data.lights.new(name,'AREA');data.energy=power;data.shape='DISK';data.size=size;data.color=color
        o=link(bpy.data.objects.new(name,data));o.location=pos;o.rotation_euler=(Vector(target)-Vector(pos)).to_track_quat('-Z','Y').to_euler()
    area('Inspection lamp',(-7,-.3,5.5),(-3.8,3.4,2.2),800,4,(.80,.88,1))
    area('Soft mechanism fill',(-5.3,7.8,3.3),(-3.8,3.5,2.1),480,3,(.72,.80,.78))
    area('Airlock practical',(-4.3,.3,2.1),(-3.8,3.0,1.8),80,.6,(1,.78,.47))
    return scene


def export_variant(letter):
    root=VARIANTS[letter];old=root.matrix_world.copy()
    root.matrix_world=Matrix.Identity(4);bpy.context.view_layer.update()
    bpy.ops.object.select_all(action='DESELECT')
    for o in children(root):o.hide_set(False);o.select_set(True)
    bpy.context.view_layer.objects.active=root
    path=HERE/('antenna_variant_'+letter+'.glb')
    bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',use_selection=True,export_extras=True,export_animations=False,export_cameras=False,export_lights=False)
    local=bounds(children(root));root.matrix_world=old;bpy.context.view_layer.update()
    return {'file':str(path),'neutral_blender_bounds':local,'game_model_origin':'bottom centre','game_model_facing':'+Z','mount_dock_local_godot':[MOUNT.x,MOUNT.z,-MOUNT.y],'placement_yaw_degrees':-90}


def main():
    scene=setup_scene()
    # Export both isolated mechanisms, with no imported hull or review lights.
    exports={letter:export_variant(letter) for letter in ('A','B')}
    report={'source_hull':str(HULL_PATH),'preview_only':True,'skin_and_hands_tested':False,'exports':exports,'variants':{}}
    for letter in ('A','B'):
        rows=topology(children(VARIANTS[letter]));motion=audit_motion(letter)
        report['variants'][letter]={'topology':rows,'motion':motion,'world_blender_bounds':bounds(children(VARIANTS[letter]))}
        print('ANTENNA_AUDIT',letter,'objects',len(rows),'degenerate',sum(x['degenerate_faces'] for x in rows),'nonmanifold',sum(x['nonmanifold_edges'] for x in rows),'duplicate_faces',sum(x['duplicate_faces'] for x in rows),'unexpected_motion_pairs',len(motion['unexpected_surface_intersections']),'hull_pairs',len(motion['moving_or_cable_hull_intersections']),flush=True)
    set_a(-18);set_b(-98,.17)
    bpy.data.objects['A_LockPin'].location=p((-.35,.405,.495))
    (HERE/'defect_audit.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf-8')
    for letter in ('A','B'):
        for other in ('A','B'):
            collection=bpy.data.collections['Variant '+other];collection.hide_render=other!=letter
            for o in collection.objects:o.hide_set(other!=letter)
        scene.render.filepath=str(HERE/('antenna_variant_'+letter+'.png'))
        bpy.ops.render.render(write_still=True)
        print('ANTENNA_PREVIEW_SAVED',scene.render.filepath,flush=True)
    bpy.data.collections['Variant A'].hide_render=False;bpy.data.collections['Variant B'].hide_render=True
    for letter in ('A','B'):
        for o in bpy.data.collections['Variant '+letter].objects:o.hide_set(letter!='A')
    bpy.ops.wm.save_as_mainfile(filepath=str(HERE/'antenna_variants.blend'))
    print('ANTENNA_VARIANTS_COMPLETE',flush=True)


if __name__=='__main__':main()
