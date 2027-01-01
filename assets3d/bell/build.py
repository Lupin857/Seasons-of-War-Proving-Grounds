"""Build the approved shell. Add -- --stage to copy its GLB for Godot import."""
from pathlib import Path
from math import cos, sin, pi, tau, dist
import bpy
import json
import sys
import shutil

HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / ".playtest" / "bell"
SPEC = json.loads((HERE / "parts.json").read_text(encoding="utf8"))
OUTPUT.mkdir(exist_ok=True, parents=True)
if not bpy.app.background:
    raise RuntimeError("Run in a separate Blender background process")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0
clay = bpy.data.materials.new("Graybox")
clay.diffuse_color = (.37,.37,.37,1)
clay.roughness = .62


def turn(name, steps, profile, loop=False):
    """Turn a section about local Z. Bore through closed sections, cap open sections."""
    part = SPEC["parts"][name]
    radius = part["radius"]
    assert max(r for r,h in profile) == radius
    assert min(h for r,h in profile) == part["bottom"]
    assert max(h for r,h in profile) == part["top"]
    arc = [0 if loop else profile[0][0]]
    for a,b in zip(profile, profile[1:]):
        arc.append(arc[-1] + dist(a,b))
    length = arc[-1] + (dist(profile[-1],profile[0]) if loop else profile[-1][0])
    theta = [pi/2 + tau*i/steps for i in range(steps)]
    verts = [(r*cos(a),r*sin(a),h) for r,h in profile for a in theta]
    count = len(verts)
    if not loop:
        verts.extend([(0,0,profile[0][1]),(0,0,profile[-1][1])])
    faces,uvs = [],[]
    for i in range(steps):
        j = (i+1)%steps
        u,v = i/steps,(i+1)/steps
        for row in range(len(profile) if loop else len(profile)-1):
            a,b = row*steps+i,row*steps+j
            faces.append((a,b,(b+steps)%count,(a+steps)%count))
            lo = arc[row]/length
            hi = arc[row+1]/length if row+1<len(profile) else 1
            uvs.extend([(u,lo),(v,lo),(v,hi),(u,hi)])
        if not loop:
            faces.extend([(count,j,i),(count+1,count-steps+i,count-steps+j)])
            uvs.extend([((u+v)/2,0),(v,arc[0]/length),(u,arc[0]/length),
                        ((u+v)/2,1),(u,arc[-1]/length),(v,arc[-1]/length)])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    mesh.update()
    assert not mesh.validate() and all(p.area>0 for p in mesh.polygons)
    for p in mesh.polygons:
        p.use_smooth=True
    # Match the water bowl's diameter-normalized projection + continuous lathe.
    mesh.uv_layers.new(name="Face")
    mesh.uv_layers.new(name="Turned")
    for corner,(u,v) in zip(mesh.loops,uvs,strict=True):
        x,y,_ = verts[corner.vertex_index]
        mesh.uv_layers[0].data[corner.index].uv = x/2,1+y/2
        mesh.uv_layers[1].data[corner.index].uv = u,1-v
    obj = bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(clay)
    print(name,len(mesh.loop_triangles),"triangles")


# Low foot roll, undercut fillet, sloping shoulder, recessed shelf and axle.
turn("BellPlate",80,[
    (.936,0),(.977,0),(.992,.005),(1,.017),(1,.063),(.995,.073),(.987,.079),
    (.968,.082),(.966,.088),(.966,.101),(.957,.117),(.941,.138),(.931,.167),
    (.926,.201),(.925,.231),(.92,.243),(.91,.25),(.901,.248),(.893,.238),
    (.889,.22),(.883,.139),(.876,.111),(.854,.094),(.821,.086),(.724,.086),
    (.684,.094),(.66,.112),(.59,.193),(.55,.216),(.489,.237),(.442,.26),
    (.411,.30),(.385,.37),(.36,.463),(.301,.54),(.19,.628),(.141,.687),
    (.126,.75),(.126,1.05),(.066,1.05),(.066,.75),(.05,.75)
])

# Hollow shell from boss down the inner wall, over rolled lip and up the crown.
turn("BellShell",80,[
    (.066,1.05),(.126,1.05),(.23,1.033),(.398,.989),(.518,.933),(.606,.865),
    (.646,.79),(.66,.677),(.685,.55),(.733,.424),(.765,.38),
    (.776,.37),(.792,.37),(.802,.377),(.805,.388),(.805,.399),(.8,.41),
    (.776,.434),(.757,.473),(.736,.537),(.72,.612),(.708,.718),
    (.7,.79),(.687,.839),(.663,.884),(.629,.923),(.584,.956),(.531,.984),
    (.454,1.015),(.366,1.045),(.273,1.068),(.226,1.077),(.207,1.087),
    (.196,1.101),(.187,1.107),(.152,1.108),(.145,1.113),(.14,1.15),
    (.137,1.171),(.129,1.18),(.105,1.18),(.066,1.18)
],loop=True)

# A turned moving pin. Lower flange begins just above the fully depressed stop.
turn("Striker",48,[
    (.054,1),(.054,1.366),(.054,1.39),(.071,1.398),(.076,1.41),(.069,1.424),
    (.061,1.445),(.06,1.466),(.065,1.483),(.078,1.503),(.102,1.522),
    (.148,1.541),(.223,1.558),(.236,1.563),(.239,1.578),(.235,1.589),
    (.215,1.598),(.182,1.61),(.154,1.626),(.127,1.648),(.112,1.656),
    (.078,1.661),(.066,1.669),(.05,1.683),(.033,1.689),(.015,1.69)
])
bpy.ops.wm.save_as_mainfile(filepath=str(OUTPUT/"bell.blend"))
result = bpy.ops.export_scene.gltf(filepath=str(OUTPUT/"bell.glb"),export_format="GLB",export_yup=True,
                                  export_texcoords=True,export_normals=True,export_animations=False,
                                  export_tangents=False)
assert "FINISHED" in result
if "--stage" in sys.argv:
    # Runtime shader overrides share the bowl maps. Do not embed duplicate images.
    shutil.copyfile(OUTPUT/"bell.glb", HERE.parents[1]/"godot/art/map/table/service-bell.glb")
