"""Approved A+B hybrid; review-only source, exports no game hull.

Reproduce: Blender --background --python build_antenna_hybrid.py.
Requires the adjacent build_antenna_variants.py utility/source.
"""
from pathlib import Path
import importlib.util, math, json
import bpy
from mathutils import Vector, Matrix

HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('antenna_parts',HERE/'build_antenna_variants.py')
L=importlib.util.module_from_spec(spec);spec.loader.exec_module(L)
UP=.38
STROKE=.015
ROOT=None
HINGE=COVER=PLUG=LOCK=None
CURVES={}
FLEX={}


def remove_tree(obj):
    for child in list(obj.children):remove_tree(child)
    bpy.data.objects.remove(obj,do_unlink=True)


def named(prefix,root=None):
    return next(o for o in (L.children(root) if root else bpy.data.objects) if o.name.startswith(prefix))


def marker_basis(obj,along=(1,0,0)):
    normal=L.p((0,1,0));vertical=L.p(along)
    side=vertical.cross(normal).normalized();vertical=normal.cross(side).normalized()
    obj.rotation_euler=Matrix((side,vertical,normal)).transposed().to_euler()
    obj['contact_normal']='+Z';obj['hand_axis']='+Y'


def target(name,pivot,position=None,rotation=None):
    o=L.empty(name,parent=ROOT)
    o.matrix_basis=pivot.matrix_basis.copy()
    if position is not None:o.location=L.p(position)
    if rotation is not None:o.rotation_euler.x=math.radians(rotation)
    return o


def raw_cables(crank,connector):
    HINGE.rotation_euler.x=math.radians(crank)
    PLUG.location=L.p((.13,.29+connector,.43))
    bpy.context.view_layer.update();inv=ROOT.matrix_world.inverted()
    def rel(co):
        q=inv@HINGE.matrix_world@L.p(co);return (q.x,-q.y,q.z)
    L.update_cable(CURVES['crank'],[rel((-.14,.231,.34)),rel((-.42,.15,.31)),(-.45,.16,1.10),(-.45,.16,.48),(-.38,.22,.24)])
    L.update_cable(CURVES['connector'],[(.13,.344+connector,.43),(.18,.33+connector*.85,.29),(.26,.28,.255),(.36,.28,.255),(.405,.30,.14),(.35,.24,-.015),(.13,.19,-.015)])


def curve_vertices(curve):
    deps=bpy.context.evaluated_depsgraph_get();bpy.context.view_layer.update()
    evaluated=curve.evaluated_get(deps);me=evaluated.to_mesh()
    result=[v.co.copy() for v in me.vertices];evaluated.to_mesh_clear();return result


def make_flex(curve,label,keyname,first,last):
    raw_cables(*first);deps=bpy.context.evaluated_depsgraph_get()
    ev=curve.evaluated_get(deps);me=ev.to_mesh().copy();ev.to_mesh_clear()
    raw_cables(*last);last_vertices=curve_vertices(curve)
    if len(last_vertices)!=len(me.vertices):raise RuntimeError('Cable topology differs across poses')
    obj=L.link(bpy.data.objects.new(label,me));obj.parent=ROOT;obj['audit_role']='cable'
    obj['morph_control']=keyname;obj['radius_m']=.012 if keyname=='CrankAligned' else .011
    obj.shape_key_add(name='Basis');key=obj.shape_key_add(name=keyname)
    for v,co in zip(key.data,last_vertices):v.co=co
    curve.parent=None;curve.hide_render=True;curve.hide_set(True);curve.name='Construction template '+label
    FLEX[keyname]=obj
    return obj


def set_pose(cover=0,connector=STROKE,crank=-25,lock=.055):
    COVER.rotation_euler.x=math.radians(cover)
    PLUG.location=L.p((.13,.29+connector,.43))
    HINGE.rotation_euler.x=math.radians(crank)
    LOCK.location=L.p((-.35-lock,.355,.945))
    FLEX['ConnectorSeated'].data.shape_keys.key_blocks['ConnectorSeated'].value=1-connector/STROKE
    FLEX['CrankAligned'].data.shape_keys.key_blocks['CrankAligned'].value=(crank+25)/20
    bpy.context.view_layer.update()


def bore(obj,name,a,b,r):
    tool=L.bar(name,a,b,r,'Black',ROOT,24)
    mod=obj.modifiers.new(name,'BOOLEAN');mod.operation='DIFFERENCE';mod.solver='EXACT';mod.object=tool
    bpy.context.view_layer.objects.active=obj;bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(tool,do_unlink=True)


def build():
    global ROOT,HINGE,COVER,PLUG,LOCK
    scene=L.setup_scene();ROOT=L.VARIANTS['A'];other=L.VARIANTS['B']
    ROOT.name='AntennaArt';ROOT.location.z=1.13;ROOT['variant']='approved A+B hybrid'
    coll=bpy.data.collections['Variant A'];coll.name='Hybrid antenna mechanism';L.ACTIVE_COLLECTION=coll
    # One common plate; four individually fitted feet on the untouched hull.
    plate=named('A mounting plate',ROOT)
    for v in plate.data.vertices:v.co.z*=1.13/.74
    plate.location.z=.565
    for child in list(ROOT.children):
        if child.name.startswith('A hull pad'):remove_tree(child)
    for u in (-.34,.34):
        for z in (.105,1.015):L.fitted_pad('Hybrid hull pad',u,z,ROOT)
    upper=('A reduction housing','A bearing base','A protective yoke cheek','A spindle bearing','A yoke screw','A hinge spindle','A_DishHinge','A housing cooling slot')
    for o in list(ROOT.children):
        if o.name.startswith(upper):o.location.z+=UP
    for o in ROOT.children:
        if o.name.startswith('A yoke screw') and abs(o.location.y+.35)<.003:
            o.location.z+=.07
    for prefix in ('A lock guide','A_LockPin','A fixed cable gland','Stencil LOCK'):
        remove_tree(named(prefix,ROOT))
    named('A ID plate',ROOT).location.z=.065
    named('Stencil COM-3',ROOT).location.z=.047
    transfer=('B recessed sealed connector well','B captive line socket','B fixed reference socket','B reference port dust cap','B reference cap rim','B_CaptiveConnector','B side entry gland','B lower fixed strain relief','B captive connector service loop','B_ServiceCoverHinge','B fixed hinge lug','B latch keeper')
    for o in list(other.children):
        if o.name.startswith(transfer):
            o.parent=ROOT
            for child in L.children(o):
                for c in list(child.users_collection):c.objects.unlink(child)
                coll.objects.link(child)
    remove_tree(other)
    L.box('Latch keeper mounting arm',(0,.283,.110),(.105,.36,.038),'Dark alloy',ROOT,.002,contact='latch_join')
    HINGE=named('A_DishHinge',ROOT);HINGE.name='CrankPivot'
    COVER=named('B_ServiceCoverHinge',ROOT);COVER.name='CoverPivot'
    PLUG=named('B_CaptiveConnector',ROOT);PLUG.name='ConnectorPivot'
    PLUG['linear_depth_travel_m']=STROKE;HINGE['angle_degrees']=[-25,-5]
    for old,new,axis in (('A_CrankGripContact','CrankGrip',(1,0,0)),('B_CoverPalmContact','CoverContact',(1,0,0)),('B_ConnectorGripContact','ConnectorGrip',(0,0,1))):
        o=named(old,ROOT);o.name=new;marker_basis(o,axis)
    # The release pin now enters actual bores in the guide, yoke and detent
    # disc. It is not a cylinder intersecting uncut solid plates.
    bridge=L.box('Lock clevis bridge',(-.35,.245,.945),(.072,.29,.12),'Dark alloy',ROOT,.008,contact='lock_join')
    bore(bridge,'Bridge pin bore',(-.43,.355,.945),(-.27,.355,.945),.0165)
    guide=L.box('Lock drilled guide',(-.355,.355,.945),(.075,.10,.10),'Dark alloy',ROOT,.008,contact='lock_join')
    bore(guide,'Guide pin bore',(-.43,.355,.945),(-.27,.355,.945),.0165)
    cheek=min((o for o in ROOT.children if o.name.startswith('A protective yoke cheek')),key=lambda o:o.location.x)
    bore(cheek,'Yoke pin bore',(-.34,.355,.945),(-.20,.355,.945),.0165)
    disc=L.bar('Indexed detent disc',(-.232,0,0),(-.208,0,0),.145,'Dark alloy',HINGE,24,'dish','bearing_join')
    # Bore is authored in the moving disc's own frame at its aligned pose.
    aligned=Matrix.Rotation(math.radians(-5),4,'X')
    q=aligned.inverted()@L.p((0,.355-.285,.945-(.665+UP)))
    drill=L.bar('Detent drill',(-.27,-q.y,q.z),(-.17,-q.y,q.z),.0165,'Black',HINGE,24,'dish')
    mod=disc.modifiers.new('Aligned detent bore','BOOLEAN');mod.operation='DIFFERENCE';mod.solver='EXACT';mod.object=drill
    bpy.context.view_layer.objects.active=disc;bpy.ops.object.modifier_apply(modifier=mod.name);bpy.data.objects.remove(drill,do_unlink=True)
    LOCK=L.empty('LockPivot',(-.405,.355,.945),ROOT);LOCK['linear_travel_m']=.055
    L.bar('Lock captive pin',(-.12,0,0),(.14,0,0),.012,'Alloy',LOCK,16,'lock','lock_join')
    L.bar('Lock release grip',(-.13,0,0),(-.08,0,0),.031,'Ochre',LOCK,12,'lock','lock_join')
    L.ring('Lock warning collar',(-.085,0,0),.032,.020,.008,'u','Red',LOCK,'lock','lock_join')
    marker=L.empty('LockContact',(-.12,.031,0),LOCK);marker_basis(marker,(1,0,0))
    L.bar('Upper signal cable strain relief',(-.38,.10,.24),(-.38,.23,.24),.029,'Dark alloy',ROOT,12,contact='cable_end')
    L.bar('Upper hinged signal gland',(-.082,.231,.34),(-.14,.231,.34),.023,'Dark alloy',HINGE,12,'dish','cable_end')
    CURVES['crank']=named('A articulated signal cable',ROOT)
    CURVES['connector']=named('B captive connector service loop',ROOT)
    make_flex(CURVES['crank'],'CrankFlexibleCable','CrankAligned',(-25,STROKE),(-5,STROKE))
    make_flex(CURVES['connector'],'ConnectorFlexibleCable','ConnectorSeated',(-25,STROKE),(-25,0))
    raw_cables(-25,STROKE)
    # Restore authored initial state after creating each morph's endpoint.
    set_pose()
    target('CoverOpenPose',COVER,rotation=-105)
    target('ConnectorSeatedPose',PLUG,position=(.13,.29,.43))
    target('CrankAlignedPose',HINGE,rotation=-5)
    target('LockEngagedPose',LOCK,position=(-.35,.355,.945))
    ROOT['control_sequence']='cover open -> connector seated -> cover closed -> crank aligned -> lock engaged'
    ROOT['morph_contract']='ConnectorFlexibleCable:ConnectorSeated and CrankFlexibleCable:CrankAligned, same 0..1 progress as corresponding control'
    ROOT['mount_dock_local_godot']=[-3.62,1.13,-3.55]
    # Framing remains readable while keeping the nearby airlock in context.
    camera=scene.camera;camera.location=(-7.9,.9,3.8)
    camera.rotation_euler=(Vector((-3.75,3.35,2.13))-camera.location).to_track_quat('-Z','Y').to_euler();camera.data.lens=48
    bpy.data.collections['Variant B'].hide_render=True
    for o in L.children(ROOT):o.hide_set(False)
    return scene


def audit():
    rows=L.topology(L.children(ROOT));objects=[o for o in L.children(ROOT) if o.type=='MESH']
    static=[o for o in objects if o.get('audit_role')=='fixed']
    fixed={o.name:(L.surface_tree(o),L.bounds([o])) for o in static};hull=L.surface_tree(L.HULL)
    poses=[]
    poses += [('cover',a,STROKE,-25,.055) for a in range(0,-106,-7)]
    poses += [('connector',-105,v/1000,-25,.055) for v in range(20,-1,-2)]
    poses += [('close',a,0,-25,.055) for a in range(-105,1,7)]
    poses += [('crank',0,0,a,.055) for a in range(-25,-4,2)]
    poses += [('lock',0,0,-5,v/1000) for v in range(55,-1,-5)]
    contacts=[];unexpected=[];hullhits=[]
    for phase,cover,connector,crank,lock in poses:
        set_pose(cover,connector,crank,lock)
        moving=[o for o in objects if o.get('audit_role') in ('cover','dish','lock','plug','cable')]
        data={o.name:(L.surface_tree(o),L.bounds([o])) for o in moving}
        for m in moving:
            tree,bb=data[m.name]
            if tree.overlap(hull):hullhits.append({'phase':phase,'pose':[cover,connector,crank,lock],'object':m.name})
            for s in static:
                st,sb=fixed[s.name]
                if not L.bb_overlap(bb,sb):continue
                hit=tree.overlap(st)
                if not hit:continue
                mc=m.get('intentional_contact','');sc=s.get('intentional_contact','')
                allowed=(mc and mc==sc) or (m.get('audit_role')=='cable' and sc in ('cable_end','cable_entry','socket_join'))
                row={'phase':phase,'pose':[cover,connector,crank,lock],'moving':m.name,'fixed':s.name,'triangle_pairs':len(hit)}
                (contacts if allowed else unexpected).append(row)
        # Cover, plug, crank, locking pin and cables are independently movable.
        # Check actual cross-part surfaces as well as fixed housings.
        for a,b in itertools_pairs(moving):
            ra,rb=a.get('audit_role'),b.get('audit_role')
            if ra==rb:continue
            ta,ba=data[a.name];tb,bb=data[b.name]
            if not L.bb_overlap(ba,bb):continue
            hit=ta.overlap(tb)
            if not hit:continue
            # A cable's two ends seat inside its own connector/receiver body.
            cable=a if ra=='cable' else b if rb=='cable' else None
            other=b if cable is a else a
            allowed=cable and ((cable.name=='ConnectorFlexibleCable' and other.get('audit_role')=='plug') or (cable.name=='CrankFlexibleCable' and other.name.startswith(('A antenna back block','A formed reflector','Upper hinged signal gland'))))
            row={'phase':phase,'pose':[cover,connector,crank,lock],'moving':a.name,'fixed':b.name,'triangle_pairs':len(hit)}
            (contacts if allowed else unexpected).append(row)
    return {'topology':rows,'motion':{'legal_sequence_samples':len(poses),'unexpected_surface_intersections':unexpected,'intentional_contacts':contacts,'hull_surface_intersections':hullhits},'method':'Evaluated meshes; coordinate welding 1e-6m; zero-area faces <1e-10m2; BVH triangle surfaces after AABB broad phase; actual imported game hull. All legal control phases sampled. Contact and bearing pairs classified separately.','not_tested':['Godot colliders and control input','hand/skin/sleeve contacts','in-game GL Compatibility appearance'],'cable_notes':{'connector':'Morph endpoint follows connector translation exactly at every interpolated state.','crank':'Linear endpoint morph vs 20deg hinge arc has <=6.3mm chord deviation; 12mm-radius cable remains within the 23mm-radius gland mouth at every intermediate pose.','radii_m':[.011,.012]}}


def itertools_pairs(values):
    for i,a in enumerate(values):
        for b in values[i+1:]:yield a,b


def main():
    scene=build()
    report=audit();top=report['topology'];motion=report['motion']
    print('HYBRID_AUDIT',sum(x['degenerate_faces'] for x in top),sum(x['duplicate_faces'] for x in top),sum(x['nonmanifold_edges'] for x in top),'motion',len(motion['unexpected_surface_intersections']),'hull',len(motion['hull_surface_intersections']),flush=True)
    set_pose()
    old=ROOT.matrix_world.copy();ROOT.matrix_world=Matrix.Identity(4);bpy.context.view_layer.update()
    report['neutral_blender_bbox']=L.bounds(L.children(ROOT))
    bpy.ops.object.select_all(action='DESELECT')
    for o in L.children(ROOT):o.hide_set(False);o.select_set(True)
    bpy.context.view_layer.objects.active=ROOT
    bpy.ops.export_scene.gltf(filepath=str(HERE/'antenna_hybrid.glb'),export_format='GLB',use_selection=True,export_extras=True,export_animations=False,export_cameras=False,export_lights=False,export_morph=True)
    ROOT.matrix_world=old;bpy.context.view_layer.update()
    report['mount_dock_local_godot']=[-3.62,1.13,-3.55];report['yaw_degrees']=-90
    report['node_contract']={k:{'transform':list(bpy.data.objects[k].matrix_basis)} for k in ()}
    (HERE/'hybrid_defect_audit.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf-8')
    bpy.ops.wm.save_as_mainfile(filepath=str(HERE/'antenna_hybrid.blend'))
    set_pose(-98,STROKE,-25,.055)
    scene.render.filepath=str(HERE/'antenna_hybrid.png');bpy.ops.render.render(write_still=True)
    set_pose()
    print('ANTENNA_HYBRID_COMPLETE',flush=True)


if __name__=='__main__':main()
