"""Anatomical bare pilot hands from MakeHuman's CC0 base, with authored sleeves.

Source geometry, joint positions, skin and deformation weights are retained under
blender/reference/intro_hands. No generated finger primitives or glove pads.
"""
from pathlib import Path
import json,math,bpy,bmesh
from zipfile import ZipFile
from mathutils import Vector,Matrix
ROOT=Path(__file__).resolve().parents[2]
REF=ROOT/'blender/reference/intro_hands'
QA=ROOT/'.codex_qa/earth_intro'
QA.mkdir(parents=True,exist_ok=True)
with ZipFile(REF/'anatomy_source.zip') as archive:
    SOURCE={name:archive.read(name).decode('utf-8') for name in ('base.obj','default.mhskel','default_weights.mhw')}

def read_obj():
    vertices=[];uv=[];faces=[];group=''
    for line in SOURCE['base.obj'].splitlines():
        fields=line.split()
        if not fields:continue
        if fields[0]=='v':vertices.append(Vector(tuple(float(v) for v in fields[1:4])))
        elif fields[0]=='vt':uv.append(tuple(float(v) for v in fields[1:3]))
        elif fields[0]=='g':group=fields[1]
        elif fields[0]=='f' and group=='body':
            faces.append([(int(c.split('/')[0])-1,int(c.split('/')[1])-1) for c in fields[1:]])
    return vertices,uv,faces

VERTICES,UV,FACES=read_obj()
SCHEMA=json.loads(SOURCE['default.mhskel'])
WEIGHTS=json.loads(SOURCE['default_weights.mhw'])['weights']

def source_joint(bone,end):
    ids=SCHEMA['joints'][SCHEMA['bones'][bone][end]]
    return sum((VERTICES[i] for i in ids),Vector())/len(ids)

def make_material(name,color):
    material=bpy.data.materials.new(name);material.use_nodes=True
    bsdf=material.node_tree.nodes['Principled BSDF']
    bsdf.inputs['Base Color'].default_value=(*color,1)
    bsdf.inputs['Roughness'].default_value=.73
    bsdf.inputs['Specular IOR Level'].default_value=.22
    return material

def assign_weights(obj, original_ids, bone_map):
    groups={n:obj.vertex_groups.new(name=n) for n in set(bone_map.values())}
    combined={i:{} for i in original_ids}
    for source,target in bone_map.items():
        for vertex,weight in WEIGHTS.get(source,[]):
            if vertex in combined:combined[vertex][target]=combined[vertex].get(target,0)+weight
    for index,old in enumerate(original_ids):
        weights=combined[old];total=sum(weights.values())
        if total<.001:weights={'Forearm':1};total=1
        for name,weight in weights.items():groups[name].add([index],weight/total,'REPLACE')

def build(side):
    suffix='R' if side=='Right' else 'L'
    scene=bpy.data.scenes.new('ARIADNA | '+side+' bare pilot hand');bpy.context.window.scene=scene
    origin=source_joint('wrist.'+suffix,'head')
    forward=(source_joint('finger3-3.'+suffix,'tail')-origin).normalized()
    across=(source_joint('finger5-1.'+suffix,'head')-source_joint('finger2-1.'+suffix,'head')).normalized()
    across=(across-forward*across.dot(forward)).normalized()*(1 if side=='Right' else -1)
    dorsal=across.cross(forward).normalized()
    frame=Matrix((across,forward,dorsal))
    def convert(point):return frame@(point-origin)*.108
    converted=[convert(v) for v in VERTICES]
    source_names=[n for n in WEIGHTS if n.endswith('.'+suffix) and (n.startswith(('finger','metacarpal','lowerarm','upperarm')) or n.startswith('wrist'))]
    influenced=set(i for n in source_names for i,weight in WEIGHTS[n] if weight>.01)
    arm_weight={}
    for n in source_names:
        for i,w in WEIGHTS[n]:arm_weight[i]=arm_weight.get(i,0)+w
    keep=[]
    for face in FACES:
        ids=[v for v,_ in face]
        if not all(i in influenced for i in ids):continue
        center=sum((converted[i] for i in ids),Vector())/len(ids)
        if center.y>-.065:keep.append(face)
    used=sorted({i for f in keep for i,_ in f});mapping={old:i for i,old in enumerate(used)}
    mesh=bpy.data.meshes.new(side+' anatomical hand topology')
    mesh.from_pydata([tuple(converted[i]) for i in used],[],[[mapping[i] for i,_ in f] for f in keep]);mesh.update()
    uv=mesh.uv_layers.new(name='MakeHumanUV')
    for polygon,face in zip(mesh.polygons,keep):
        polygon.use_smooth=True
        for loop,(_,source_uv) in zip(polygon.loop_indices,face):uv.data[loop].uv=UV[source_uv]
    skin=bpy.data.objects.new(side+'BareHandSkin',mesh);scene.collection.objects.link(skin)
    skin_mat=make_material('Natural pilot skin '+side,(.45,.27,.18))
    nodes=skin_mat.node_tree.nodes
    tex=nodes.new('ShaderNodeTexImage');tex.image=bpy.data.images.load(str(REF/'skin_diffuse.png'),check_existing=True);tex.image.pack()
    skin_mat.node_tree.links.new(tex.outputs['Color'],nodes['Principled BSDF'].inputs['Base Color'])
    nodes['Principled BSDF'].inputs['Subsurface Weight'].default_value=.06
    mesh.materials.append(skin_mat)
    rig_data=bpy.data.armatures.new(side+'HumanFlightArm')
    rig=bpy.data.objects.new(side+'ArmRig',rig_data);scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active=rig;rig.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    shoulder=convert(source_joint('upperarm01.'+suffix,'head'))
    elbow=convert(source_joint('lowerarm01.'+suffix,'head'))
    bone=rig_data.edit_bones.new('UpperArm');bone.head=shoulder;bone.tail=elbow;bone.align_roll(Vector((0,0,1)))
    bone=rig_data.edit_bones.new('Forearm');bone.head=elbow;bone.tail=(0,0,0);bone.parent=rig_data.edit_bones['UpperArm'];bone.align_roll(Vector((0,0,1)))
    bone=rig_data.edit_bones.new('Hand');bone.head=(0,0,0);bone.tail=convert(source_joint('finger3-1.'+suffix,'head'));bone.parent=rig_data.edit_bones['Forearm'];bone.align_roll(Vector((0,0,1)))
    bone_map={}
    for name in source_names:
        if name.startswith(('upperarm','lowerarm','wrist','metacarpal')):
            bone_map[name]='UpperArm' if name.startswith('upperarm') else ('Forearm' if name.startswith('lowerarm') else 'Hand')
    pad_points={}
    for number,name in enumerate(('Thumb','Index','Middle','Ring','Little'),1):
        for segment in range(1,4):
            source=f'finger{number}-{segment}.{suffix}'
            target=name+str(segment);bone_map[source]=target
            bone=rig_data.edit_bones.new(target)
            bone.head=convert(source_joint(source,'head'));bone.tail=convert(source_joint(source,'tail'))
            bone.parent=rig_data.edit_bones['Hand' if segment==1 else name+str(segment-1)]
            bone.align_roll(Vector((0,0,1)))
        # Attach the contact marker to the fingertip pad, not a joint inside it.
        candidates=[converted[i] for i,w in WEIGHTS[f'finger{number}-3.{suffix}'] if w>.9]
        direction=(bone.tail-bone.head).normalized()
        furthest=max(p.dot(direction) for p in candidates)
        pad_point=min((p for p in candidates if p.dot(direction)>furthest-.006),key=lambda p:p.z)
        pad_points[name]=pad_point
        tip=rig_data.edit_bones.new(name+'Tip');tip.head=pad_point;tip.tail=pad_point+direction*.005;tip.parent=bone;tip.use_deform=False
    bpy.ops.object.mode_set(mode='OBJECT')
    assign_weights(skin,used,bone_map)
    bpy.context.view_layer.objects.active=skin;rig.select_set(False);skin.select_set(True)
    smooth=skin.modifiers.new('Preserve anatomical loops','SUBSURF');smooth.levels=2
    bpy.ops.object.modifier_apply(modifier=smooth.name)
    # Snap pad markers to the subdivided skin so contact uses the visible surface.
    for name,pad_point in pad_points.items():
        group=skin.vertex_groups[name+'3'].index
        vertices=[v for v in skin.data.vertices if any(g.group==group and g.weight>.99 for g in v.groups)]
        pad_points[name]=min(vertices,key=lambda v:(v.co-pad_point).length_squared).co.copy()
    bpy.context.view_layer.objects.active=rig;skin.select_set(False);rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
    for name,point in pad_points.items():
        tip=rig_data.edit_bones[name+'Tip'];direction=(tip.tail-tip.head).normalized();tip.head=point;tip.tail=point+direction*.005
    bpy.ops.object.mode_set(mode='OBJECT')
    skin.parent=rig;armature=skin.modifiers.new('Human hand articulation','ARMATURE');armature.object=rig
    # A continuous fitted sleeve follows the original anatomical arm topology.
    # Both its upper arm and forearm retain real, fixed bone lengths.
    fabric=make_material('Flight suit olive canvas '+side,(.075,.105,.088))
    whole=bpy.data.meshes.new('Temporary anatomical normals');whole.from_pydata([tuple(v) for v in converted],[],[[i for i,_ in f] for f in FACES]);whole.update()
    normals=[v.normal.copy() for v in whole.vertices];bpy.data.meshes.remove(whole)
    sleeve_faces=[f for f in FACES if all(arm_weight.get(i,0)>.60 for i,_ in f) and sum(converted[i].y for i,_ in f)/len(f)<-.040]
    sleeve_ids=sorted({i for f in sleeve_faces for i,_ in f});sleeve_map={old:i for i,old in enumerate(sleeve_ids)}
    vertices=[]
    for old in sleeve_ids:
        p=converted[old];near_elbow=math.exp(-((p-elbow).length/.10)**2)
        fold=.0016*math.sin((p-elbow).length*115)*near_elbow
        vertices.append(tuple(p+normals[old]*(.007+fold)))
    sleeve_mesh=bpy.data.meshes.new(side+' continuous flight sleeve');sleeve_mesh.from_pydata(vertices,[],[[sleeve_map[i] for i,_ in f] for f in sleeve_faces]);sleeve_mesh.update();sleeve_mesh.materials.append(fabric)
    bm=bmesh.new();bm.from_mesh(sleeve_mesh);bmesh.ops.holes_fill(bm,edges=[e for e in bm.edges if e.is_boundary],sides=0);bm.to_mesh(sleeve_mesh);bm.free()
    sleeve=bpy.data.objects.new(side+'Sleeve',sleeve_mesh);scene.collection.objects.link(sleeve)
    for face in sleeve_mesh.polygons:face.use_smooth=True
    assign_weights(sleeve,sleeve_ids,bone_map)
    bpy.context.view_layer.objects.active=sleeve;rig.select_set(False);sleeve.select_set(True)
    smooth=sleeve.modifiers.new('Cloth surface','SUBSURF');smooth.levels=1;bpy.ops.object.modifier_apply(modifier=smooth.name)
    sleeve.parent=rig;mod=sleeve.modifiers.new('Sleeve articulation','ARMATURE');mod.object=rig
    # Join without losing existing UVs and weights; one material atlas is baked on export.
    bpy.ops.object.select_all(action='DESELECT');skin.select_set(True);sleeve.select_set(True);bpy.context.view_layer.objects.active=skin;bpy.ops.object.join()
    skin.name=side+'PilotHandSkin'
    rig['asset_kind']='bare human hand with flight sleeve'
    scene.world=bpy.data.worlds.new('Neutral hand studio');scene.world.use_nodes=True
    scene.world.node_tree.nodes['Background'].inputs['Color'].default_value=(.075,.085,.09,1)
    scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value=.45
    for position,energy,size in (((.25,.3,.48),8,.5),((-.3,-.2,.2),4,.45)):
        bpy.ops.object.light_add(type='AREA',location=position);light=bpy.context.object;light.data.energy=energy;light.data.shape='DISK';light.data.size=size
        light.rotation_euler=(Vector((0,.04,0))-light.location).to_track_quat('-Z','Y').to_euler()
    bpy.ops.object.camera_add(location=(.25,.26,.40));camera=bpy.context.object;camera.data.lens=48;scene.camera=camera
    scene.render.engine='CYCLES';scene.cycles.samples=32;scene.cycles.device='CPU'
    scene.render.resolution_x=1200;scene.render.resolution_y=900;scene.render.resolution_percentage=100
    scene.view_settings.view_transform='AgX'
    if globals().get('RENDER_PREVIEW',True):
        for view,location in (('back',(.25,.26,.40)),('palm',(-.23,.29,-.39))):
            camera.location=location;camera.rotation_euler=(Vector((0,.045,0))-camera.location).to_track_quat('-Z','Y').to_euler()
            scene.render.filepath=str(QA/f'bare_{side.lower()}_{view}.png');bpy.ops.render.render(write_still=True)
    print('BARE_HAND_BUILT',side,len(skin.data.vertices),'vertices',len(rig_data.bones),'bones','lengths',round((shoulder-elbow).length,3),round(elbow.length,3),flush=True)
    return scene

if __name__=='__main__':
    scenes={build('Right'),build('Left')}
    bpy.data.libraries.write(str(ROOT/'blender/intro_hands.blend'),scenes,fake_user=True)
    print('BARE_HANDS_SAVED')
