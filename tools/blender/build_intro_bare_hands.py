"""Anatomical bare pilot hands from MakeHuman's CC0 base, with authored sleeves.

Source geometry, joint positions, skin and deformation weights are retained under
blender/reference/intro_hands. No generated finger primitives or glove pads.
"""
from pathlib import Path
import json,math,bpy,runpy
from zipfile import ZipFile
import numpy as np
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
    source_names=[n for n in WEIGHTS if n.endswith('.'+suffix) and (n.startswith(('finger','metacarpal','lowerarm')) or n.startswith('wrist'))]
    influenced=set(i for n in source_names for i,weight in WEIGHTS[n] if weight>.01)
    keep=[]
    for face in FACES:
        ids=[v for v,_ in face]
        if not all(i in influenced for i in ids):continue
        center=sum((converted[i] for i in ids),Vector())/len(ids)
        if center.y>-.075:keep.append(face)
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
    lower=convert(source_joint('lowerarm01.'+suffix,'head'))
    arm_axis=Vector((0,-1,0))
    bone=rig_data.edit_bones.new('Forearm');bone.head=arm_axis*.31;bone.tail=(0,0,0);bone.align_roll(Vector((0,0,1)))
    bone=rig_data.edit_bones.new('Hand');bone.head=(0,0,0);bone.tail=convert(source_joint('finger3-1.'+suffix,'head'));bone.parent=rig_data.edit_bones['Forearm'];bone.align_roll(Vector((0,0,1)))
    bone_map={}
    for name in source_names:
        if name.startswith(('lowerarm','wrist','metacarpal')):
            bone_map[name]='Forearm' if name.startswith('lowerarm') else 'Hand'
    for number,name in enumerate(('Thumb','Index','Middle','Ring','Little'),1):
        for segment in range(1,4):
            source=f'finger{number}-{segment}.{suffix}'
            target=name+str(segment);bone_map[source]=target
            bone=rig_data.edit_bones.new(target)
            bone.head=convert(source_joint(source,'head'));bone.tail=convert(source_joint(source,'tail'))
            bone.parent=rig_data.edit_bones['Hand' if segment==1 else name+str(segment-1)]
            bone.align_roll(Vector((0,0,1)))
        tip=rig_data.edit_bones.new(name+'Tip');tip.head=bone.tail;tip.tail=bone.tail+(bone.tail-bone.head).normalized()*.005;tip.parent=bone;tip.use_deform=False
    bpy.ops.object.mode_set(mode='OBJECT')
    groups={n:skin.vertex_groups.new(name=n) for n in set(bone_map.values())}
    combined={i:{} for i in used}
    for source,target in bone_map.items():
        for vertex,weight in WEIGHTS.get(source,[]):
            if vertex in combined:combined[vertex][target]=combined[vertex].get(target,0)+weight
    for old,weights in combined.items():
        total=sum(weights.values())
        if total<.001:weights={'Forearm':1};total=1
        for name,weight in weights.items():groups[name].add([mapping[old]],weight/total,'REPLACE')
    bpy.context.view_layer.objects.active=skin;rig.select_set(False);skin.select_set(True)
    smooth=skin.modifiers.new('Preserve anatomical loops','SUBSURF');smooth.levels=2
    bpy.ops.object.modifier_apply(modifier=smooth.name)
    skin.parent=rig;armature=skin.modifiers.new('Human hand articulation','ARMATURE');armature.object=rig
    # Sleeve and sewn cuff are fitted around the actual forearm axis.
    fabric=make_material('Flight suit olive canvas '+side,(.075,.105,.088))
    vertices=[];faces=[];rings=26;segments=16
    for i in range(rings):
        t=i/(rings-1);distance=.31*(1-t)+.043*t
        center=arm_axis*distance
        radius=.050*(1-t)+.034*t
        fold=.0018*math.sin(i*1.9)+.0012*math.sin(i*4.7)
        for j in range(segments):
            angle=j/segments*math.tau
            vertices.append(tuple(center+Vector((math.cos(angle)*(radius+fold),0,math.sin(angle)*(radius*.85+fold)))))
        if i:
            for j in range(segments):
                a=(i-1)*segments+j;b=(i-1)*segments+(j+1)%segments;faces.append((a,b,b+segments,a+segments))
    # Fold the open cuff back into the sleeve; no razor-thin or torn-looking edge.
    previous=(rings-1)*segments
    for distance,radius in ((.040,.034),(.040,.030),(.049,.030)):
        start=len(vertices);center=arm_axis*distance
        for j in range(segments):
            angle=j/segments*math.tau
            vertices.append(tuple(center+Vector((math.cos(angle)*radius,0,math.sin(angle)*radius*.85))))
        for j in range(segments):faces.append((previous+j,previous+(j+1)%segments,start+(j+1)%segments,start+j))
        previous=start
    sleeve_mesh=bpy.data.meshes.new(side+' fitted flight sleeve');sleeve_mesh.from_pydata(vertices,[],faces);sleeve_mesh.update();sleeve_mesh.materials.append(fabric)
    sleeve=bpy.data.objects.new(side+'Sleeve',sleeve_mesh);scene.collection.objects.link(sleeve)
    for face in sleeve_mesh.polygons:face.use_smooth=True
    group=sleeve.vertex_groups.new(name='Forearm');group.add(list(range(len(vertices))),1,'REPLACE')
    sleeve.parent=rig;mod=sleeve.modifiers.new('Sleeve articulation','ARMATURE');mod.object=rig
    # Join without losing existing UVs and weights; one material atlas is baked on export.
    bpy.ops.object.select_all(action='DESELECT');skin.select_set(True);sleeve.select_set(True);bpy.context.view_layer.objects.active=skin;bpy.ops.object.join()
    skin.name=side+'PilotHandSkin'
    rig['asset_kind']='bare human hand with flight sleeve'
    # The upper sleeve is a separate authored section, attached to the shoulder
    # in the shot. A reaching arm therefore has an elbow rather than an exposed cut.
    upper_vertices=[];upper_faces=[]
    profiles=[(-.035,.002),(0,.047),(.025,.052),(.08,.054),(.18,.055),(.35,.059),(.55,.060),(.78,.063),(1,.065)]
    for i,(y,radius) in enumerate(profiles):
        for j in range(16):
            a=j/16*math.tau
            upper_vertices.append((math.cos(a)*radius,y,math.sin(a)*radius*.90))
        if i:
            for j in range(16):
                a=(i-1)*16+j;b=(i-1)*16+(j+1)%16;upper_faces.append((a,b,b+16,a+16))
    upper_data=bpy.data.meshes.new(side+' upper flight sleeve');upper_data.from_pydata(upper_vertices,[],upper_faces);upper_data.materials.append(fabric)
    upper=bpy.data.objects.new('UpperSleeve'+side,upper_data);scene.collection.objects.link(upper);upper.hide_render=True;upper.hide_set(True)
    for face in upper_data.polygons:face.use_smooth=True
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
    for view,location in (('back',(.25,.26,.40)),('palm',(-.23,.29,-.39))):
        camera.location=location;camera.rotation_euler=(Vector((0,.045,0))-camera.location).to_track_quat('-Z','Y').to_euler()
        scene.render.filepath=str(QA/f'bare_{side.lower()}_{view}.png');bpy.ops.render.render(write_still=True)
    print('BARE_HAND_BUILT',side,len(skin.data.vertices),'vertices',len(rig_data.bones),'bones',flush=True)
    return scene

if __name__=='__main__':
    scenes={build('Right'),build('Left')}
    bpy.data.libraries.write(str(ROOT/'blender/intro_hands.blend'),scenes,fake_user=True)
    print('BARE_HANDS_SAVED')
