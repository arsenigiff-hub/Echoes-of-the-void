from pathlib import Path
import bpy,runpy
ROOT=Path(__file__).resolve().parents[2]
h=runpy.run_path(str(Path(__file__).with_name('export_reactor_wiring.py')))
out=ROOT/'assetss/intro/hands';out.mkdir(parents=True,exist_ok=True)
for side in ('Right','Left'):
    scene=next(s for s in bpy.data.scenes if side+' bare pilot hand' in s.name)
    bpy.context.window.scene=scene
    scene.render.engine='CYCLES';scene.cycles.samples=1;scene.cycles.device='CPU'
    skin=next(o for o in scene.objects if o.name.startswith(side+'PilotHandSkin'))
    rig=skin.parent
    upper=next(o for o in scene.objects if o.name.startswith('UpperSleeve'))
    upper.hide_render=False
    upper.hide_viewport=False
    upper.hide_set(False)
    # Keep the anatomical skin's source UVs while baking the hand-only atlas.
    h['select'](skin)
    original_uv=skin.data.uv_layers[0];original_uv.name='SourceSkinUV'
    for slot in skin.material_slots:
        tree=slot.material.node_tree
        for node in list(tree.nodes):
            if node.type=='TEX_IMAGE':
                uv_node=tree.nodes.new('ShaderNodeUVMap');uv_node.uv_map='SourceSkinUV'
                tree.links.new(uv_node.outputs['UV'],node.inputs['Vector'])
    game_uv=skin.data.uv_layers.new(name='GameUV');skin.data.uv_layers.active=game_uv
    game_uv.active_render=True
    bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.uv.smart_project(island_margin=.004);bpy.ops.object.mode_set(mode='OBJECT')
    image=bpy.data.images.new(side+'PilotHandAlbedo',width=1024,height=1024,alpha=False)
    targets=[]
    for slot in skin.material_slots:
        material=slot.material.copy();slot.material=material
        node=material.node_tree.nodes.new('ShaderNodeTexImage');node.image=image;material.node_tree.nodes.active=node;targets.append((material,node))
    bpy.ops.object.bake(type='DIFFUSE',pass_filter={'COLOR'},margin=3)
    image.pack()
    for material,node in targets:
        tree=material.node_tree;shader=tree.nodes.get('Principled BSDF')
        tree.links.new(node.outputs['Color'],shader.inputs['Base Color']);node.interpolation='Closest'
        shader.inputs['Subsurface Weight'].default_value=0
    h['select'](skin,rig,upper)
    bpy.ops.export_scene.gltf(filepath=str(out/('flight_arm_'+side.lower()+'.glb')),use_selection=True,use_active_scene=True,
        export_yup=True,export_animations=False,export_cameras=False,export_lights=False)
    print('INTRO_HAND_EXPORTED',side)
