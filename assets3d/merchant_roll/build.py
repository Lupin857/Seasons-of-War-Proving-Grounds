"""Quiet graybox study. Run using Blender 5.3 background mode."""
from pathlib import Path
import bpy
import json
from math import sin, cos, tau, dist
from mathutils import Vector

if not bpy.app.background:
    raise RuntimeError("Use Blender background mode")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0
here = Path(__file__).resolve().parent
out = here.parents[1] / ".playtest"
out.mkdir(exist_ok=True)
spec = json.loads((here / "parts.json").read_text(encoding="utf-8-sig"))
cloth, binding, roll, cap = (spec["parts"][k] for k in ("Velvet","Binding","Roll","Cap"))


def clay(name, tone):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (tone,tone,tone,1)
    m.roughness = 0.62
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = m.diffuse_color
    bsdf.inputs["Roughness"].default_value = m.roughness
    return m


pile = clay("Clay_lining",.26)
seam = clay("Clay_binding",.34)
wrap = clay("Clay_wrap",.165)
brass = clay("Clay_fitting",.58)


def place(name, xyz, parent=None, mesh=None):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.parent = parent
    obj.location = xyz
    if not mesh:
        obj.empty_display_size = .075
    return obj


def shape(name, verts, faces, uv, material, parent=None, xyz=(0,0,0)):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    mesh.update()
    assert not mesh.validate()
    assert min(p.area for p in mesh.polygons)>0
    mesh.materials.append(material)
    for p in mesh.polygons:
        p.use_smooth = len(p.vertices)==4
    layer = mesh.uv_layers.new(name="UVMap")
    for i,point in enumerate(uv):
        layer.data[i].uv = point
    assert len(uv)==len(mesh.loops)
    return place(name,xyz,parent,mesh)


# Turned parts use the Blender Y axis, hence X and -Z form the polar plane.
def lathe(name, parent, profile, material, n=40):
    v,f,uv = [],[],[]
    arc=[profile[0][1]]
    for a,b in zip(profile,profile[1:]):
        arc.append(arc[-1]+dist(a,b))
    total = arc[-1]+profile[-1][1]
    for k,(y,r) in enumerate(profile):
        for i in range(n):
            t = tau*i/n
            v.append((r*cos(t),y,-r*sin(t)))
            if not k: continue
            a,b = (k-1)*n+i, (k-1)*n+(i+1)%n
            f.append([a,b,b+n,a+n])
            uv.extend([(i/n,arc[k-1]/total),((i+1)/n,arc[k-1]/total),
                       ((i+1)/n,arc[k]/total),(i/n,arc[k]/total)])
    for k in (0,len(profile)-1):
        v.append((0,profile[k][0],0))
        for i in range(n):
            a,b = k*n+i,k*n+(i+1)%n
            f.append([len(v)-1,a,b] if k else [len(v)-1,b,a])
            h = arc[k]/total
            uv.extend([((i+.5)/n,1. if k else 0.), ((i+int(not k))/n,h), ((i+int(bool(k)))/n,h)])
    return shape(name,v,f,uv,material,parent)


L,R,H = roll["half_length"],roll["radius"],roll["y"]
for sign,side in ((-1,"Left"),(1,"Right")):
    pivot = place("Roll"+side,(sign*roll["x"],0,H))
    lathe("Wrap"+side,pivot,[(-L,.133),(-L+.002,.140),(-L+.006,R),(-L+.03,R),
         (-L+.038,R-.001), (0,R-.001),(L-.038,R-.001),(L-.03,R),(L-.006,R),(L-.002,.140),(L,.133)],wrap)
    # Restrained ferrule with two narrow shoulders and a low rounded button.
    profile = [(L,.134),(L+.002,.15),(L+.006,.169),(L+.012,.177),(L+.019,cap["radius"]),
            (L+.029,cap["radius"]),(L+.035,.175),(L+.038,.166),(L+.043,.163),
            (L+.048,.168),(L+.051,.171),(L+.135,.171),(L+.141,.168),
            (L+.144,.163),(L+.148,.163),(L+.152,.169),(L+.158,.178),
            (L+.166,.18),(L+.171,.177),(L+.179,.166),(L+.186,.134),(L+.189,.065),
            (L+.19,.042),(L+.196,.04),(L+.201,.043),(L+.206,.042),
            (L+.212,.036),(cap["end"],.021)]
    lathe("CapFar"+side,pivot,profile,brass)
    lathe("CapNear"+side,pivot,[(-a,b) for a,b in reversed(profile)],brass)
    place("Pull"+side,(0,-spec["anchors"]["Pull"+side][2],0),pivot)

# Sweep a closed YZ section along X. Vertices over the length permit a wind-up
# around each spool in a future preview. Keep the stock plane perfectly flat.
def strip(name, section, material, raised=False):
    span = cloth["x"]
    xs = [-span+2*span*i/64 for i in range(65)]
    v,f,uv = [],[],[]
    m = len(section)
    arc = [0]
    for i,p in enumerate(section):
        arc.append(arc[-1]+dist(p,section[(i+1)%m]))
    for k,x in enumerate(xs):
        u = k/(len(xs)-1)
        t = max(0,1-(span-abs(x))/.12)**2
        for j,(y,z) in enumerate(section):
            v.append((x,y,z*(1-.94*t)+.002*t if raised else z+.002*t*float(z==0)))
            if k==0: continue
            a,b=(k-1)*m+j,(k-1)*m+(j+1)%m
            f.append([a,b,b+m,a+m])
            lo,hi = arc[j]/arc[-1],arc[j+1]/arc[-1]
            prev=(k-1)/(len(xs)-1)
            uv.extend([(prev,lo),(prev,hi),(u,hi),(u,lo)])
    for k in (0,len(xs)-1):
        loop=list(range(m)) if k else list(reversed(range(m)))
        f.append([k*m+j for j in loop])
        uv.extend([(.5+section[j][0]/(2*L), (.04+section[j][1])/.06) for j in loop])
    return shape(name,v,f,uv,material)


h=cloth["thickness"]
d=cloth["half_depth"]
strip("Velvet",[(-d+.012,-h),(d-.012,-h),(d-.003,-h+.003),(d,-h+.008),
    (d,-.008),(d-.003,-.003),(d-.01,0),(d-.06,0),(-d+.06,0),(-d+.01,0),
    (-d+.003,-.003),(-d,-.008),(-d,-h+.008),(-d+.003,-h+.003)],pile)
for sign,name in [(-1,"BindingNear"),(1,"BindingFar")]:
    start=d-binding["width"]
    section=[(start,0),(d-.01,0),(d-.004,-.002),(d,-.008),(d+.002,-.007),
             (d+.002,.002),(d-.002,.008),(d-.008,binding["rise"]),(d-.014,.009),
             (d-.019,.005),(start+.017,.005),(start+.012,.008),(start+.006,.008),(start+.002,.005)]
    if sign<0: section=[(-y,z) for y,z in reversed(section)]
    strip(name,section,seam,True)

for tag,(x,y,z) in spec["anchors"].items():
    if not tag.startswith("Pull"):
        place(tag,(x,-z,y))
bpy.context.view_layer.update()
bpy.ops.export_scene.gltf(filepath=str(out/"roll.glb"),export_format="GLB",export_yup=True,
                          export_texcoords=True,export_normals=True,export_materials="EXPORT")
bpy.context.preferences.filepaths.file_preview_type = 'NONE'
bpy.ops.wm.save_as_mainfile(filepath=str(out/"roll.blend"))
print("ROLL EXPORTED",flush=True)
exec(compile((here/"preview.py").read_text(encoding="utf-8-sig"),"preview.py","exec"))

