"""After build.py, render a private Cycles study using the live water-bowl maps."""
from pathlib import Path
import bpy
from mathutils import Vector

if not bpy.app.background:
    raise RuntimeError("Use a separate Blender background process")
root = Path(__file__).resolve().parents[2]
study = root / ".playtest/bell"
bpy.ops.wm.open_mainfile(filepath=str(study/"bell.blend"))
bpy.context.preferences.filepaths.save_version = 0
stock = {}
for channel in ("albedo", "roughness", "metallic", "normal"):
    image = bpy.data.images.load(str(root / f"godot/art/map/table/bowl-{channel}.png"))
    image.colorspace_settings.name = "sRGB" if channel=="albedo" else "Non-Color"
    stock[channel] = image


def brass(name, wraps, length, fade, hammer):
    obj = bpy.data.objects[name]
    mat = bpy.data.materials.new(name + " • bowl brass")
    obj.data.materials[0] = mat
    mat.use_nodes=True
    graph = mat.node_tree
    graph.nodes.clear()

    def node(kind, x, y, **props):
        n = graph.nodes.new("ShaderNode"+kind)
        n.location = x,y
        for key,value in props.items():
            setattr(n,key,value)
        return n

    def wire(source, target, socket):
        if isinstance(source,bpy.types.NodeSocket):
            graph.links.new(source,target.inputs[socket])
        else:
            target.inputs[socket].default_value = source

    def vector(op, value, factor, x, y):
        v = node("VectorMath",x,y,operation=op)
        wire(value,v,0)
        wire(factor,v,1)
        return v.outputs[0]

    def mix(a,b,t,x,y):
        m = node("MixRGB",x,y)
        for i,s in enumerate((t,a,b)):
            wire(s,m,i)
        return m.outputs[0]

    # Blender's V is the inverse of the exported V. Preserve the rear seam.
    face = node("UVMap",-1800,300,uv_map="Face").outputs[0]
    side = node("UVMap",-1800,-850,uv_map="Turned").outputs[0]
    front = vector("ADD",face,(.5,-.5,0),-1400,300)
    turned = vector("MULTIPLY",side,(wraps,length,1),-1600,-850)
    turned = vector("ADD",turned,(0,1-length,0),-1400,-850)
    location = node("TexCoord",-1800,800).outputs["Object"]
    if name=="Striker":
        sep = node("SeparateXYZ",-1400,800)
        wire(location,sep,0)
        coordinate = sep.outputs["Z"]
    else:
        planar = vector("MULTIPLY",location,(1,1,0),-1600,800)
        radius = node("VectorMath",-1400,800,operation="LENGTH")
        wire(planar,radius,0)
        coordinate = radius.outputs["Value"]
    fade_node = node("MapRange",-1200,800,interpolation_type="SMOOTHSTEP")
    wire(coordinate,fade_node,0)
    wire(fade[0],fade_node,1)
    wire(fade[1],fade_node,2)
    if name=="Striker":
        wire(1.,fade_node,3)
        wire(0.,fade_node,4)
    wall = fade_node.outputs[0]
    maps = {}
    for i,(key,image) in enumerate(stock.items()):
        outputs=[]
        for j,(uv,projection) in enumerate(((front,"Face"),(turned,"Turned"))):
            y=400-i*700-j*340
            texture=node("TexImage",-950,y,image=image)
            wire(uv,texture,0)
            data=texture.outputs[0]
            if key=="normal":
                tangent=node("NormalMap",-630,y,uv_map=projection)
                wire(hammer,tangent,"Strength")
                wire(data,tangent,"Color")
                data=tangent.outputs[0]
            outputs.append(data)
        maps[key]=mix(*outputs,wall,-400,400-i*550)
    luma=node("RGBToBW",-170,420)
    wire(maps["albedo"],luma,0)
    color=mix(maps["albedo"],luma.outputs[0],.24,50,420)
    alloy=vector("MULTIPLY",color,(.95,.95,.84),275,420)
    bsdf=node("BsdfPrincipled",540,420)
    wire(alloy,bsdf,"Base Color")
    for key in ("metallic","roughness","normal"):
        wire(maps[key],bsdf,key.title())
    wire(bsdf.outputs[0],node("OutputMaterial",870,420),"Surface")


brass("BellShell",3,1.262191,(.47,.66),.48)
brass("BellPlate",3,1.627912,(.68,.89),.24)
brass("Striker",1,.518475,(1.585,1.656),.14)

# Independent softbox lighting. Let physical occlusion and reflection carry the gap.
scene=bpy.context.scene
scene.world=bpy.data.worlds.new("Room")
scene.world.color=(.18,.16,.135)
bpy.ops.mesh.primitive_plane_add(size=80,location=(0,0,-.0001))
ground=bpy.data.materials.new("Backdrop")
ground.diffuse_color=(.34,.275,.19,1)
bpy.context.object.data.materials.append(ground)


def aim(obj,target):
    obj.rotation_euler=(Vector(target)-obj.location).to_track_quat("-Z","Y").to_euler()


for pos,width,height,power in [((-3,-3.5,4),2.6,3.5,320),((3,1,2.5),1.2,3,150),((0,3,5),3,1.2,215)]:
    bpy.ops.object.light_add(type="AREA",location=pos)
    lamp=bpy.context.object
    aim(lamp,(0,0,.5))
    lamp.data.shape="RECTANGLE"
    lamp.data.size=width
    lamp.data.size_y=height
    lamp.data.energy=power
bpy.ops.object.camera_add(location=(0,-6,2))
scene.camera=bpy.context.object
scene.camera.data.type="ORTHO"
scene.camera.data.ortho_scale=2.87
aim(scene.camera,(0,0,.76))
scene.render.engine="CYCLES"
scene.cycles.samples=12
scene.cycles.use_denoising=True
scene.cycles.max_bounces=5
scene.render.resolution_x=768
scene.render.resolution_y=640
scene.render.resolution_percentage=100
scene.render.filepath=str(study/"cycles-brass.png")
bpy.ops.wm.save_as_mainfile(filepath=str(study/"cycles-brass.blend"))
bpy.ops.render.render(write_still=True)
