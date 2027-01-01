"""Blender --background --factory-startup --python-exit-code 1 --python assets3d/tabletop/build.py"""

import json
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector


HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / ".playtest"


def board(spec, clay, name, xmin, xmax, bottom, top, bevel):
    """Place a closed solid with its origin at the center and unit scale."""
    half = Vector(((xmax - xmin) / 2, spec["length"] / 2, (top - bottom) / 2))
    if min(half) <= bevel or bevel < 0 or top > 0:
        raise ValueError(f"Invalid tabletop bounds for {name}")
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2, calc_uvs=False)
    bmesh.ops.scale(bm, vec=half, verts=bm.verts[:])
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:] + bm.verts[:], offset=bevel,
                        segments=spec["segments"], profile=0.5, affect="EDGES")
    bm.normal_update()
    if not all(edge.is_manifold for edge in bm.edges):
        raise ValueError(f"Open solid: {name}")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = ((xmin + xmax) / 2, 0, (top + bottom) / 2)
    obj.data.materials.append(clay)

    # Match the live table's top UVs. glTF flips V and maps Blender +Y to
    # Godot -Z. Side projections keep thickness from collapsing to a line.
    uv = mesh.uv_layers.new(name="Table")
    for face in mesh.polygons:
        face.use_smooth = bool(bevel)
        axis = max(range(3), key=lambda i: abs(face.normal[i]))
        for index in face.loop_indices:
            x, y, z = mesh.vertices[mesh.loops[index].vertex_index].co + obj.location
            if axis == 0:
                x += (top - z) * face.normal.x
            elif axis == 1:
                y += (top - z) * face.normal.y
            uv.uv[index].vector = (0.5 + x / spec["width"], 0.5 + y / spec["length"])

    if bevel:
        # Analytic roundover normals keep the wide flat faces truly planar.
        inner = half - Vector((bevel,) * 3)
        normals = []
        for vertex in mesh.vertices:
            p = vertex.co
            closest = Vector(tuple(max(-r, min(r, v)) for r, v in zip(inner, p)))
            normals.append((p - closest).normalized())
        mesh.normals_split_custom_set_from_vertices(normals)
    mesh.update()
    return obj


def main():
    if not bpy.app.background:
        raise RuntimeError("Use a separate background Blender process.")
    spec = json.loads((HERE / "parts.json").read_text(encoding="utf-8-sig"))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    clay = bpy.data.materials.new("Graybox")
    clay.diffuse_color = (0.37, 0.37, 0.37, 1)
    clay.roughness = 0.62
    for part in spec["planks"]:
        board(spec, clay, part["id"], part["xmin"], part["xmax"],
              -spec["thickness"], part["top"], spec["bevel"])
    base = spec["backing"]
    board(spec, clay, "Backing", -spec["width"]/2, spec["width"]/2,
          base["bottom"], base["top"], 0)
    bpy.context.view_layer.update()
    OUTPUT.mkdir(exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(OUTPUT / "tabletop.blend"))
    result = bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT / "tabletop.glb"), export_format="GLB",
        export_yup=True, export_normals=True, export_texcoords=True, export_tangents=True)
    if "FINISHED" not in result:
        raise RuntimeError("Tabletop GLB export failed")


if __name__ == "__main__":
    main()
