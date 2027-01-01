# Runs only after the export. Lighting, floor and cameras never enter the GLB.
scene=bpy.context.scene
scene.render.engine='CYCLES'
scene.cycles.samples=10
scene.cycles.max_bounces=4
scene.cycles.use_denoising=True
scene.render.resolution_x=1350
scene.render.resolution_y=800
scene.render.resolution_percentage=100
scene.render.image_settings.file_format="PNG"
scene.world=bpy.data.worlds.new("Stage")
scene.world.color=(.13,.13,.13)
bpy.ops.mesh.primitive_plane_add(size=100,location=(0,0,-.0362))
bpy.context.object.data.materials.append(clay('Backdrop',.11))
def aim(obj,at):
    obj.rotation_euler=(Vector(at)-obj.location).to_track_quat('-Z','Y').to_euler()
for pos,power,size in [((-4,-4,6),820,4),((3,5,3),520,4)]:
    bpy.ops.object.light_add(type='AREA',location=pos)
    lamp=bpy.context.object
    lamp.data.energy=power
    lamp.data.shape='DISK'
    lamp.data.size=size
    aim(lamp,(0,0,0))
bpy.ops.object.camera_add()
cam=scene.camera=bpy.context.object
cam.data.type="ORTHO"
for name,loc,scale in [('angle',(3,-8,10),11.8),('plan',(0,0,10),9.65)]:
    cam.location=loc
    aim(cam,(0,0,0))
    cam.data.ortho_scale=scale
    scene.render.filepath=str(out/('roll-'+name+'.png'))
    bpy.ops.render.render(write_still=True)
