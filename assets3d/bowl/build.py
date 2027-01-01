"""Build the private neutral bowl with Blender --background --factory-startup."""
from pathlib import Path
from math import cos, sin, pi, tau, dist
import json
import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / ".playtest"
SPEC = json.loads((HERE / "parts.json").read_text(encoding="utf8"))
SHELL = SPEC["shell"]
N = SHELL["angular_segments"]


def ease(t):
    t = max(0., min(1., t))
    return t*t*(3-2*t)


def profile():
    lip, flare, contact = (SHELL[k] for k in ("lip", "flare", "contact_curve"))
    p = list(SHELL["outer_to_flare"])
    inside = []
    for k in range(1, flare["segments"]+1):
        # Extra samples at the tighter shoulder turn before the polished edge.
        t = 1-(1-k/flare["segments"])**1.35
        s = 1-t
        weights = (s**3, 3*s*s*t, 3*s*t*t, t**3)
        r, z = [sum(w*point[d] for w, point in zip(weights, flare["inner_bezier"]))
                for d in (0, 1)]
        width = flare["start_width"]*ease(s) + lip["radial_width"]*ease(t)
        p.append((r+width, z))
        inside.append((r, z))
    outer = len(p)-1
    mid, z = lip["center"]
    for k in range(1, lip["segments"]):
        a = k*pi/lip["segments"]
        p.append((mid+lip["radius"]*cos(a), z+lip["radius"]*sin(a)))
    inner = len(p)
    p.extend(reversed(inside))
    # Match water_pile.gd through the highest playable contact patch.
    for k in range(contact["segments"], -1, -1):
        delta = (contact["r_start"]-contact["r_end"])*k/contact["segments"]
        p.append((contact["r_end"]+delta, contact["flat_floor_y"]+14*delta**2))
    p.append((.25, contact["flat_floor_y"]))
    return p, outer, inner


def form(angle, r, z):
    f = SHELL["forming"]
    weight = ease((z-f["start_height"])/(f["full_height"]-f["start_height"]))
    # Unequal broad low spots, with the axes at the nominal footprint.
    drift = sin(2*angle)**2 * (.54+.3*sin(3*angle+.6)+.16*cos(5*angle-.3))
    r -= weight*f["max_radial_drift"]*drift
    drop = .5 - .29*cos(3*angle) - .14*cos(5*angle) - .07*cos(8*angle)
    z -= weight*f["max_height_drop"]*drop
    return Vector((r*cos(angle), r*sin(angle), z))


def build():
    p, outer, inner = profile()
    arc = [p[0][0]]
    for a, b in zip(p, p[1:]):
        arc.append(arc[-1]+dist(a,b))
    total = arc[-1]+p[-1][0]
    angles = [pi/2+tau*i/N for i in range(N)]
    vertices = [form(a,r,z) for r,z in p for a in angles]
    base = len(vertices)
    vertices.extend([Vector((0,0,0)), Vector((0,0,p[-1][1]))])
    faces, coords = [], []
    for i in range(N):
        j = (i+1)%N
        u, v = i/N, (i+1)/N
        for row in range(len(p)-1):
            a, b = row*N+i, row*N+j
            faces.append((a,b,b+N,a+N))
            lo, hi = arc[row]/total, arc[row+1]/total
            coords.extend([(u,lo),(v,lo),(v,hi),(u,hi)])
        faces.extend([(base,j,i),(base+1,base-N+i,base-N+j)])
        coords.extend([((u+v)/2,0),(v,arc[0]/total),(u,arc[0]/total),
                       ((u+v)/2,1),(u,arc[-1]/total),(v,arc[-1]/total)])

    mesh = bpy.data.meshes.new(SHELL["name"])
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    assert not mesh.validate() and all(f.area>0 for f in mesh.polygons)
    for f in mesh.polygons:
        f.use_smooth = True
    # Export flips V. Preserve XZ coordinates used for the coin shadows.
    mesh.uv_layers.new(name="Contact")
    mesh.uv_layers.new(name="Turned")
    for loop, (u,v) in zip(mesh.loops, coords, strict=True):
        x,y,_ = vertices[loop.vertex_index]
        mesh.uv_layers[0].data[loop.index].uv = x,1+y
        mesh.uv_layers[1].data[loop.index].uv = u,1-v
    normals = [v.normal.copy() for v in mesh.vertices]
    # Exact vertical shoulder tangents, including the slight azimuthal variation.
    for row, sign in ((outer,1),(inner,-1)):
        for i in range(N):
            along = vertices[row*N+(i+1)%N]-vertices[row*N+(i-1)%N]
            normals[row*N+i] = Vector((along.y,-along.x,0)).normalized()*sign
    mesh.normals_split_custom_set_from_vertices(normals)
    obj = bpy.data.objects.new(SHELL["name"], mesh)
    bpy.context.collection.objects.link(obj)
    clay = bpy.data.materials.new("Graybox")
    clay.diffuse_color = (.37,.37,.37,1.)
    clay.roughness = .62
    mesh.materials.append(clay)
    bpy.context.view_layer.update()
    assert dist(obj.dimensions, (1,1,.402)) < 1e-6
    assert all(v.xy.length <= .500001 and 0 <= v.z <= .402001 for v in vertices)
    assert all(abs((vertices[outer*N+i]-vertices[inner*N+i]).length-.013)<1e-6 for i in range(N))
    print("BOWL", obj.dimensions[:], len(mesh.loop_triangles), "triangles", flush=True)


if __name__ == "__main__":
    if not bpy.app.background:
        raise RuntimeError("Use a separate background process")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    build()
    OUTPUT.mkdir(exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(OUTPUT/"bowl-study.blend"))
    result = bpy.ops.export_scene.gltf(filepath=str(OUTPUT/"bowl-study.glb"),
        export_format="GLB", export_yup=True, export_normals=True,
        export_texcoords=True, export_tangents=False)
    assert "FINISHED" in result
