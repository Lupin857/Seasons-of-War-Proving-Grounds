"""Blender --background --factory-startup --python-exit-code 1 --python assembly.py -- ABC"""
from pathlib import Path
import bpy, sys
from mathutils import Vector
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here))
import frame, insert, parts
out=here.parents[1]/'.playtest'
out.mkdir(exist_ok=True)
args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
def aim(obj,loc):
    obj.location=loc
    obj.rotation_euler=(-Vector(loc)).to_track_quat('-Z','Y').to_euler()

def build(v):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene
    fitted = v in 'DEFG'
    frame.build('C' if fitted else v)
    insert.build(v)
    if fitted:
        # Match the measured table span before export so the standalone
        # model, orthographic inspection and Godot use the same proportions.
        for obj in scene.objects:
            if obj.type=='MESH':
                for point in obj.data.vertices:
                    point.co.y *= 1.10975
                obj.data.update()
    bpy.context.view_layer.update()
    print('Case',v,'parts',len(scene.objects),flush=True)
    bpy.ops.export_scene.gltf(filepath=str(out/f'case-{v}.glb'),export_apply=True,export_format='GLB',export_yup=True)
    bpy.ops.object.camera_add()
    cam=scene.camera=bpy.context.object
    cam.data.type='ORTHO'
    cam.data.ortho_scale=9.12
    aim(cam,(0,0,11))
    cam.rotation_euler.z=0 if fitted else 3.14159265
    scene.world=bpy.data.worlds.new('Gallery')
    scene.world.color=(.30,.30,.30)
    bpy.ops.object.light_add(type='AREA')
    key=bpy.context.object
    key.data.energy=940
    key.data.shape='DISK'
    key.data.size=4
    aim(key,(-4,3,7))
    bpy.ops.object.light_add(type='AREA')
    fill=bpy.context.object
    fill.data.energy=360
    fill.data.size=6
    aim(fill,(3,-3,6))
    bpy.ops.mesh.primitive_plane_add(size=60,location=(0,0,-.136))
    plane=bpy.context.object
    plane.name='Studio floor'
    plane.data.materials.append(parts.material('dark'))
    scene.render.engine='CYCLES'
    scene.cycles.samples=5
    scene.cycles.max_bounces=2
    scene.cycles.use_denoising=True
    scene.render.resolution_x=1280
    scene.render.resolution_y=700
    scene.render.resolution_percentage=100
    scene.render.image_settings.file_format='PNG'
    scene.render.use_persistent_data=True
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.object.select_all(action='DESELECT')
    for area in bpy.context.screen.areas:
        if area.type=='VIEW_3D':
            area.spaces.active.region_3d.view_distance=12
            area.spaces.active.shading.color_type='MATERIAL'
    bpy.ops.wm.save_as_mainfile(filepath=str(out/f'case-{v}.blend'))
    def snap(tag):
        scene.render.filepath=str(out/f'case-{v}-{tag}.png')
        bpy.ops.render.render(write_still=True)
    if 'export' in args: return
    snap('empty')
    aim(cam,(3.8,-9.8,9.3) if fitted else (-3.8,9.8,9.3))
    cam.data.ortho_scale=10.25
    scene.render.resolution_y=840
    snap('angle')
    # Show the original editable control cage, without tessellating flat faces.
    for ob in scene.objects:
        if ob.type=='MESH' and ob!=plane:
            ob.modifiers.clear()
            wire=ob.modifiers.new('Cage','WIREFRAME')
            wire.thickness=.008
            wire.use_even_offset=False
            wire.use_replace=False
            ob.data.materials.clear()
            ob.data.materials.append(parts.material('trim'))
            ob.data.materials.append(parts.material('dark'))
            wire.material_offset=1
    scene.cycles.samples=4
    snap('wire')
for variant in (args[0] if args else 'ABC'): build(variant)
