"""Rebuild the frozen, viewer-visible Map board in Cycles for comparison."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector


OUT = Path(__file__).resolve().parents[2] / ".playtest"


def axis(v):
    return Vector((v[0], -v[2], v[1]))


def attach(scene, data):
    obj = bpy.data.objects.new(data.name, data)
    scene.collection.objects.link(obj)
    return obj


def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def mask_image(name, values):
    height, width = values.shape
    image = bpy.data.images.new(name, width, height, float_buffer=True)
    image.colorspace_settings.name = "Non-Color"
    pixels = np.ones((height, width, 4), dtype=np.float32)
    pixels[:, :, :3] = values[:, :, None]
    image.pixels.foreach_set(pixels.ravel())
    image.update()
    image.pack()
    return image


def dome_image():
    # Bell shader's twelve chased leaves, expressed in grain UV space.
    z, x = np.mgrid[0:512, 0:512]
    x, z = ((x+.5)/512-.5)/.45, (.5-(z+.5)/512)/.45
    radius = np.hypot(x, z)
    blade = np.abs((np.arctan2(z, x)*1.909859+.5) % 1-.5)
    width = .42*np.sin(np.clip((radius-.305)/.578, 0, 1)*np.pi)**.72
    zone = smooth(.285, .33, radius)*(1-smooth(.85, .895, radius))
    cut = 1-smooth(.02, .115, np.abs(blade-width))
    spine = (1-smooth(.01, .06, blade))*(1-smooth(.60, .79, radius))
    band = np.minimum(np.abs(radius-.905), np.abs(radius-.312))
    grooves = np.maximum(np.maximum(cut, spine)*zone, 1-smooth(.007, .024, band))
    return mask_image("Leaf relief", (.67+.43*smooth(-.08, .08, width-blade)*zone)*(1-.81*grooves))


def emblem_image(path):
    # Source mark is the upper-right corner of the faction's order back.
    src = bpy.data.images.load(str(OUT / path), check_existing=True)
    w, h = src.size
    rgba = np.empty(w*h*4, dtype=np.float32)
    src.pixels.foreach_get(rgba)
    y, x = np.mgrid[0:256, 0:256]
    x, y = (x+.5)-128, 128-(y+.5)
    col = np.clip(((651.5+x)*w/750).astype(int), 0, w-1)
    row = np.clip(((99.5+y)*h/1050).astype(int), 0, h-1)
    green = rgba.reshape(h, w, 4)[h-1-row, col, 1]
    return mask_image("Order emblem", smooth(.10, .42, green)*(1-smooth(44, 51, np.hypot(x, y))))


def material(src):
    kind = src["kind"]
    mat = bpy.data.materials.new(kind)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.clear()
    link = mat.node_tree.links.new

    def node(tag, x, y):
        n = nodes.new("ShaderNode"+tag)
        n.location = x, y
        return n

    def image(key, y, data=False):
        n = node("TexImage", -1450, y)
        n.image = bpy.data.images.load(str(OUT / src[key]), check_existing=True)
        n.image.colorspace_settings.name = "Non-Color" if data else "sRGB"
        n.extension = "REPEAT" if kind in ("wood", "brass", "cloth") else "EXTEND"
        return n.outputs

    def mix(a, b, factor, x, op="MIX"):
        n = node("Mix", x, 480)
        n.data_type = "RGBA"
        n.blend_type = op
        for socket, val in ((0, factor), (6, a), (7, b)):
            if isinstance(val, bpy.types.NodeSocket):
                link(val, n.inputs[socket])
            else:
                n.inputs[socket].default_value = val
        return n.outputs[2]

    shader = node("BsdfPrincipled", 100, 550)
    ins = shader.inputs
    link(shader.outputs[0], node("OutputMaterial", 450, 550).inputs["Surface"])
    ins["Metallic"].default_value = src.get("metallic", 0)
    ins["Roughness"].default_value = src.get("roughness", .62)
    ins["Specular IOR Level"].default_value = {
        "wood": .10, "paper": .11, "rug": .12, "cloth": .19, "card": .24
    }.get(kind, .5)
    tint = tuple(v*src.get("brightness", 1) for v in src["tint"][:3])+(1.,)
    color = tint
    if src.get("art"):
        art = image("art", 600)
        color = mix(art["Color"], tint, 1., -1080, "MULTIPLY")
        if src.get("mask"):
            link(image("mask", 290)["Alpha"], ins["Alpha"])
        elif src.get("alpha", False):
            link(art["Alpha"], ins["Alpha"])
    if src.get("mark"):
        mark = node("TexImage", -910, -40)
        mark.image = emblem_image(src["mark"])
        mark.extension = "CLIP"
        uv = node("UVMap", -1150, -40)
        uv.uv_map = "Emblem"
        link(uv.outputs[0], mark.inputs["Vector"])
        color = mix(color, (.92, .57, .215, 1), mark.outputs[0], -350)
    if src.get("dome"):
        relief = node("TexImage", -910, -40)
        relief.image = dome_image()
        color = mix(color, (.64, .36, .12, 1), .43, -680)
        color = mix(color, relief.outputs[0], 1., -350, "MULTIPLY")
    if isinstance(color, bpy.types.NodeSocket):
        link(color, ins["Base Color"])
    else:
        ins["Base Color"].default_value = color
    if src.get("normal") or src.get("relief"):
        raw = image("normal" if src.get("normal") else "relief", -450, True)["Color"]
        if not src.get("normal"):
            separate = node("SeparateXYZ", -1100, -450)
            combine = node("CombineXYZ", -900, -450)
            link(raw, separate.inputs[0])
            for i in (0, 1):
                link(separate.outputs[i], combine.inputs[i])
            combine.inputs[2].default_value = 1.
            raw = combine.outputs[0]
        normal = node("NormalMap", -500, -450)
        link(raw, normal.inputs["Color"])
        normal.inputs["Strength"].default_value = src.get("relief_strength", .6)
        link(normal.outputs[0], ins["Normal"])
    return mat


def surface(scene, src, materials):
    mesh = bpy.data.meshes.new(src["name"])
    mesh.from_pydata([axis(v) for v in src["vertices"]], [], src["faces"])
    mesh.update()
    if mesh.validate():
        print("Cleaned degenerate geometry", src["name"])
    if src.get("uv"):
        uv = mesh.uv_layers.new(name="Print")
        if src.get("mark"):
            mark = mesh.uv_layers.new(name="Emblem")
            uv = mesh.uv_layers["Print"]
        for loop in mesh.loops:
            idx = loop.vertex_index
            x, y = src["uv"][idx]
            if src.get("mark"):
                panel, length = src["uv2"][idx]
                if panel >= 0:
                    mark.data[loop.index].uv = .5+(x-.5)*144/256, .5-(length-.255)/.67*144/256
                    x, y = .32+x*.1, .11+length
                else:
                    mark.data[loop.index].uv = -1, -1
                    x, y = .35+.008*x, .2+.19*y
            uv.data[loop.index].uv = x, 1.-y
        mesh.uv_layers["Print"].active_render = True
    if src.get("normals"):
        mesh.polygons.foreach_set("use_smooth", [True]*len(mesh.polygons))
        mesh.normals_split_custom_set_from_vertices([axis(n) for n in src["normals"]])
    key = json.dumps({k: v for k, v in src.items() if k not in
                      ("name","vertices","normals","uv","uv2","faces")}, sort_keys=True)
    if key not in materials:
        materials[key] = material(src)
    mesh.materials.append(materials[key])
    attach(scene, mesh)


def main():
    if not bpy.app.background:
        raise RuntimeError("Use background Blender.")
    parser = argparse.ArgumentParser()
    parser.add_argument("--samples", type=int, default=4)
    parser.add_argument("--width", type=int, default=1720)
    parser.add_argument("--exposure", type=float, default=1.76)
    parser.add_argument("--fill", type=float, default=.21)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    spec = json.loads((OUT/"full-scene.json").read_text(encoding="utf-8-sig"))
    camera, sun = spec["camera"], spec["sun"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = args.samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 5
    scene.cycles.diffuse_bounces = 4
    scene.cycles.glossy_bounces = 2
    scene.cycles.transparent_max_bounces = 32
    scene.render.resolution_x = args.width
    scene.render.resolution_y = round(args.width*camera["height"]/camera["width"])
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = math.log2(args.exposure)
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.filepath = str(OUT/"full-cycles.png")
    cam = bpy.data.cameras.new("Map camera")
    cam.sensor_fit = "VERTICAL"
    cam.lens = cam.sensor_height*.5/math.tan(math.radians(camera["fov"])*.5)
    scene.camera = attach(scene, cam)
    scene.camera.matrix_world = Matrix([axis(v) for v in camera["basis"]]).transposed().to_4x4()
    scene.camera.location = axis(camera["position"])
    dx, dy = camera.get("shift", [0., 0.])
    cam.shift_x, cam.shift_y = dx*.5*camera["width"]/camera["height"], dy*.5
    light = bpy.data.lights.new("Sun C", "SUN")
    light.angle = math.radians(sun["diameter"])
    light.color = sun["color"][:3]
    light.energy = math.pi*sun["energy"]
    key = attach(scene, light)
    key.rotation_euler = axis(sun["direction"]).to_track_quat("-Z","Y").to_euler()
    scene.world = bpy.data.worlds.new("Tent sky")
    scene.world.use_nodes = True
    sky = scene.world.node_tree.nodes["Background"]
    sky.inputs["Color"].default_value = tuple(sun["ambient_color"][:3])+(1.,)
    sky.inputs["Strength"].default_value = args.fill
    materials = {}
    print("Meshes", Counter(m["kind"] for m in spec["meshes"]))
    for src in spec["meshes"]:
        surface(scene, src, materials)
    print("Materials", len(materials))
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"full-reference.blend"))
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
