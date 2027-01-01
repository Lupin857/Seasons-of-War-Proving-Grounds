"""Rebuild a private frozen Map frame in Blender. Run with --background."""
import argparse
import json
import math
from pathlib import Path
import sys

import bpy
from mathutils import Matrix, Vector


OUTPUT = Path(__file__).resolve().parents[2] / ".playtest"


def xyz(p):
    # Right-handed change of coordinates from Godot Y up to Blender Z up.
    return Vector((p[0], -p[2], p[1]))


def add_object(scene, data):
    obj = bpy.data.objects.new(data.name, data)
    scene.collection.objects.link(obj)
    return obj


def material(kind, src):
    paper = kind == "paper"
    mat = bpy.data.materials.new(kind)
    mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    link = tree.links.new

    def node(name, x, y):
        n = tree.nodes.new("ShaderNode" + name)
        n.location = x, y
        return n

    def tex(key, y):
        n = node("TexImage", -1300, y)
        n.image = bpy.data.images.load(str(OUTPUT / src[key]), check_existing=True)
        n.image.colorspace_settings.name = "Non-Color" if key == "relief" else "sRGB"
        n.extension = "EXTEND" if paper else "REPEAT"
        return n.outputs

    def mix(a, b, factor, x, y, op="MIX"):
        n = node("Mix", x, y)
        n.data_type = "RGBA"
        n.blend_type = op
        for socket, value in ((0, factor), (6, a), (7, b)):
            if isinstance(value, bpy.types.NodeSocket):
                link(value, n.inputs[socket])
            else:
                n.inputs[socket].default_value = value
        return n.outputs[2]

    art = tex("art", 600)
    color = art["Color"]
    if paper:
        verso = tex("reverse", 280)
        # The original paper controls the torn silhouette on both sides.
        mask = node("Math", -1000, 720)
        mask.operation = "GREATER_THAN"
        link(art["Alpha"], mask.inputs[0])
        mask.inputs[1].default_value = .9
        front = mix(verso["Color"], color, mask.outputs[0], -780, 720)
        back = mix(verso["Color"], (.91, .91, .91, 1), 1., -780, 350, "MULTIPLY")
        geo = node("NewGeometry", -760, 0)
        color = mix(front, back, geo.outputs["Backfacing"], -540, 600)
    tint = tuple(v * src["brightness"] for v in src["tint"][:3]) + (1.,)
    albedo = mix(color, tint, 1., -300, 620, "MULTIPLY")
    # Oasis stores height in B. Approximate Z as 1 for the low-slope weave.
    raw = tex("relief", -450)
    split = node("SeparateXYZ", -960, -450)
    link(raw["Color"], split.inputs[0])
    normal = node("CombineXYZ", -700, -460)
    for channel in (0, 1):
        link(split.outputs[channel], normal.inputs[channel])
    normal.inputs[2].default_value = 1.
    tangent = node("NormalMap", -440, -400)
    link(normal.outputs[0], tangent.inputs["Color"])
    tangent.inputs["Strength"].default_value = src.get("relief_strength", .69 if paper else .64)
    bsdf = node("BsdfPrincipled", 0, 600)
    link(albedo, bsdf.inputs["Base Color"])
    link(tangent.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Roughness"].default_value = src["roughness"]
    bsdf.inputs["Specular IOR Level"].default_value = .11 if paper else .10
    if paper:
        link(verso["Alpha"], bsdf.inputs["Alpha"])
    link(bsdf.outputs[0], node("OutputMaterial", 350, 600).inputs["Surface"])
    return mat


def surface(scene, kind, src):
    mesh = bpy.data.meshes.new(kind)
    mesh.from_pydata([xyz(p) for p in src["vertices"]], [], src["faces"])
    mesh.update()
    if mesh.validate():
        raise ValueError(f"Invalid {kind} export")
    uv = mesh.uv_layers.new(name="UVMap")
    for loop in mesh.loops:
        u, v = src["uv"][loop.vertex_index]
        uv.data[loop.index].uv = u, 1. - v
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.normals_split_custom_set_from_vertices([xyz(n) for n in src["normals"]])
    mesh.materials.append(material(kind, src))
    add_object(scene, mesh)
    print(kind, len(mesh.vertices), "vertices", len(mesh.polygons), "triangles")


def main():
    if not bpy.app.background:
        raise RuntimeError("Use a separate background process.")
    parser = argparse.ArgumentParser()
    parser.add_argument("--samples", type=int, default=8)
    parser.add_argument("--width", type=int, default=1720)
    parser.add_argument("--exposure", type=float, default=1.76)
    parser.add_argument("--fill", type=float, default=.21)
    options = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    spec = json.loads((OUTPUT / "cycles-scene.json").read_text(encoding="utf-8-sig"))
    camera, sun = spec["camera"], spec["sun"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = options.samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 5
    scene.cycles.diffuse_bounces = 4
    scene.cycles.glossy_bounces = 2
    scene.cycles.transparent_max_bounces = 32
    scene.render.resolution_x = options.width
    scene.render.resolution_y = round(options.width * camera["height"] / camera["width"])
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = math.log2(options.exposure)
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.filepath = str(OUTPUT / "light-cycles.png")

    cam = bpy.data.cameras.new("Opening camera")
    cam.sensor_fit = "VERTICAL"
    cam.lens = cam.sensor_height * .5 / math.tan(math.radians(camera["fov"]) * .5)
    scene.camera = add_object(scene, cam)
    rotation = Matrix([xyz(axis) for axis in camera["basis"]]).transposed()
    scene.camera.matrix_world = rotation.to_4x4()
    scene.camera.location = xyz(camera["position"])
    offset = camera.get("shift", [0., 0.])
    cam.shift_x = offset[0] * .5 * camera["width"] / camera["height"]
    cam.shift_y = offset[1] * .5

    key = bpy.data.lights.new("Sun C", "SUN")
    key.angle = math.radians(sun["diameter"])
    key.color = sun["color"][:3]
    # Match normalized Lambert diffuse on a plane perpendicular to the sun.
    key.energy = math.pi * sun["energy"]
    light = add_object(scene, key)
    light.rotation_euler = xyz(sun["direction"]).to_track_quat("-Z", "Y").to_euler()
    # Environment approximates open tent illumination. Cycles computes reflected
    # light, occlusion, and soft shadows without projected decals or fill lights.
    scene.world = bpy.data.worlds.new("Tent sky")
    scene.world.use_nodes = True
    sky = scene.world.node_tree.nodes["Background"]
    sky.inputs["Color"].default_value = tuple(sun.get("ambient_color", [1., 1., 1.])[:3]) + (1.,)
    sky.inputs["Strength"].default_value = options.fill
    for name in ("wood", "paper"):
        surface(scene, name, spec[name])
    bpy.ops.wm.save_as_mainfile(filepath=str(OUTPUT / "reference.blend"))
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
