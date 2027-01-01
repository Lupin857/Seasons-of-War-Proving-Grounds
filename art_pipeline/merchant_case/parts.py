"""Shared untextured construction primitives. 100 drafting units per exported unit."""
import bpy, math
scale = .01
colors = dict(body=.065,rail=.235,bright=.38,dark=.018,felt=.102,trim=.30)
def material(key):
    m=bpy.data.materials.get(key)
    if m is None:
        m=bpy.data.materials.new(key)
        v=colors[key]
        m.diffuse_color=(v,v,v,1)
        m.roughness=.62
        m.use_nodes=True
        shader=m.node_tree.nodes.get('Principled BSDF')
        shader.inputs['Base Color'].default_value=(v,v,v,1)
        shader.inputs['Roughness'].default_value=.72
    return m

def contour(x,y,w,d,c):
    a,b=w/2,d/2
    assert 0<=c<min(a,b)
    corners=[(-a+c,-b),(a-c,-b),(a,-b+c),(a,b-c),(a-c,b),(-a+c,b),(-a,b-c),(-a,-b+c)]
    return [(x+i,y+j) for i,j in (corners if c else corners[::2])]

def solid(name,verts,faces,mat,bevel):
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(a*scale for a in v) for v in verts],[],faces)
    assert not mesh.validate(),name
    mesh.update()
    ob=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(ob)
    mesh.materials.append(material(mat))
    if bevel>0:
        mod=ob.modifiers.new('Soft cut','BEVEL')
        mod.width=bevel*scale
        mod.segments=3
        mod.harden_normals=True
        mod.limit_method='ANGLE'
    return ob

def poly(name,points,z,h,mat,bevel=0.0):
    p=list(points)
    n=len(p)
    if sum(p[i-1][0]*p[i][1]-p[i][0]*p[i-1][1] for i in range(n))<0: p.reverse()
    faces=[list(reversed(range(n))),list(range(n,2*n))]
    for i in range(n):
        j=(i+1)%n
        faces.append([i,j,j+n,i+n])
    return solid(name,[(a,b,k) for k in (z-h/2,z+h/2) for a,b in p],faces,mat,bevel)

def box(name,x,y,z,w,d,h,mat,bevel=0.0):
    return slab(name,x,y,z,w,d,h,0,mat,bevel)
def slab(name,x,y,z,w,d,h,clip,mat,bevel=0.0):
    return poly(name,contour(x,y,w,d,clip),z,h,mat,bevel)
def ring(name,x,y,z,w,d,h,clip,thick,mat,bevel=0.0,inner_clip=None):
    if inner_clip is None: inner_clip=max(.05,clip-.585786*thick) if clip else 0
    o=contour(x,y,w,d,clip)
    t=contour(x,y,w-2*thick,d-2*thick,inner_clip)
    n=len(o)
    assert len(t)==n,name
    faces=[]
    for i in range(n):
        j=(i+1)%n
        faces.extend([(i,j,j+2*n,i+2*n),(j+n,i+n,i+3*n,j+3*n),
                      (i+2*n,j+2*n,j+3*n,i+3*n),(j,i,i+n,j+n)])
    return solid(name,[(a,b,k) for k in (z-h/2,z+h/2) for a,b in o+t],faces,mat,bevel)
def stud(name,x,y,z,r,h,mat):
    return poly(name,[(x+r*math.cos(i*math.pi/10),y+r*math.sin(i*math.pi/10)) for i in range(20)],z,h,mat,min(.42*h,.28*r))
