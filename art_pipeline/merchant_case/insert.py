"""Three fitted inserts for the merchant case. XY is the working plane.

The velvet face is the support datum Z=0 for all cards. The socket geometry
and tokens are supplied by the game, never baked into the removable linings.
"""
from parts import box, ring, slab, stud, poly

DECKS = (-210, 0, 210)
SPINE = -13
PITCH = 127.56  # measured pitch at the foreground display plane
STOCK_EDGE = -2 * PITCH


def _beam(label, x, y, length, width, height, vertical=False, cap=0):
    """A rail seated into the liner, optionally capped by a narrower strip."""
    w, d = (width, length) if vertical else (length, width)
    box(label, x, y, (height - .5) / 2, w, d, height + .5,
        'dark' if cap else 'rail', min(.85, width * .18))
    if cap:
        box(label + ' cap', x, y, height + .5,
            cap if vertical else w, d if vertical else cap, 1.3, 'bright', .35)


def _shoe(x, y, z, width):
    slab('Pinned joint', x, y, z + .4, width, width, 1.6,
         width * .24, 'rail', .44)
    stud('Flush rivet', x, y, z + 1.55, width * .21, 1, 'bright')


def _stock_wall(width, height, gap):
    # The cutaway exposes the side of the stack to the dealer's fingers.
    for a, b in [(-198, -106-gap), (-106+gap, SPINE)]:
        _beam('Stock cheek', STOCK_EDGE, (a+b)/2, b-a, width, height, True)


def _refined():
    _beam('Fine cross rail', 0, SPINE, 808, 4, 4)
    _stock_wall(3, 4, 25)
    for x in DECKS:
        # Fine, nearly flush piping around each pad leaves an open velvet
        # margin. A short price rule flanks the sockets without enclosing them.
        ring('Deck piping', x, 93, .3, 141, 198, 1.2, 9, 2.1, 'trim', .36)
        for sign in (-1, 1):
            box('Price rule', x+sign*56, 10, .25, 26, 1.7, 1, 'trim', .32)
    for x in (-386, STOCK_EDGE, 386):
        _shoe(x, SPINE, 4, 8)


def _reinforced():
    _beam('Spine', 0, SPINE, 808, 12, 9, cap=6)
    _stock_wall(5, 8, 17)
    for x in (-315, -105, 105, 315):
        _beam('Deep partition', x, 95.5, 205, 13, 9, True, cap=6)
        _shoe(x, SPINE, 10, 19)
        _shoe(x, 187, 10, 17)
    # Reinforced end cheeks with recessed handholds. Keep the broad
    # display shelf continuous below the spine.
    for x in (-362, 362):
        ring('End brace', x, 95, 3.5, 78, 195, 8, 15, 11, 'body', 1.3)
        ring('End brace lip', x, 95, 8, 65, 182, 1.6, 11, 3, 'rail', .5)
        slab('Handle recess', x, 95, .4, 50, 155, 1.6, 11, 'dark', .6)
        for y in (30,160):
            slab('Grip foot', x, y, 3.9, 29, 23, 6, 5, 'rail', .9)
            stud('Grip pin', x, y, 7.2, 4, 1, 'bright')
        box('Inset grip', x, 95, 7, 16, 110, 7, 'rail', 2.2)
    for x in DECKS:
        for sign in (-1,1):
            # Low beveled locator blocks, with a gap to retrieve the deck.
            for y in (43,161):
                slab('Deck stop', x+sign*75, y, 1.5, 8, 42, 4, 3, 'rail', .7)


def _collector():
    import bpy
    import math
    # Cut one continuous padded shelf. The original lining at z=0 remains
    # visible at the bottom of each opening and supports the game stacks.
    shelf = box('Padded deck shelf', 0, 110, 4.75, 806, 174, 10, 'felt')
    for x in (-214.24, 0, 214.24):
        outline = []
        for sx, sy, start in [(1,-1,-90),(1,1,0),(-1,1,90),(-1,-1,180)]:
            if sy == sx:
                for i in range(17):
                    t = math.pi*i/16
                    outline.append((x+sx*(68+16*math.sin(t)),104-sx*22*math.cos(t)))
            for i in range(7):
                t = math.radians(start+15*i)
                outline.append((x+sx*61+7*math.cos(t),104+sy*72+7*math.sin(t)))
        cutter = poly('Well opening',outline,5,16,'dark')
        cut = shelf.modifiers.new('Cut through to lining','BOOLEAN')
        cut.operation='DIFFERENCE'
        cut.solver='EXACT'
        cut.object=cutter
        bpy.context.view_layer.objects.active=shelf
        bpy.ops.object.modifier_apply(modifier=cut.name)
        bpy.data.objects.remove(cutter,do_unlink=True)
    bevel=shelf.modifiers.new('Rolled velvet edges','BEVEL')
    bevel.width=.014
    bevel.segments=3
    bevel.limit_method='ANGLE'
    bevel.angle_limit=.65
    for x in (-351,351):
        stud('End rosette seat',x,103,10,19,2,'body')
        stud('End rosette rim',x,103,11,16,2,'rail')
        stud('End rosette boss',x,103,12,12,3,'trim')
    _beam('Price shelf edge',0,SPINE,808,6,5)
    _stock_wall(4,6,21)


def build(variant):
    slab('Fitted lining', 0, 0, -1, 810, 398, 2, 14, 'felt', .57)
    if variant in ('D', 'E', 'F', 'G'):
        return _fitted(variant)
    {'A': _refined, 'B': _reinforced, 'C': _collector}[variant]()


# Fitted studies D-G use C's outer shell. Layout Y converts to real tabletop
# depth once on export (see assembly.py). Prices and cards all rest at z=0.
def _fitted(v):
    import bpy
    from math import cos, sin, radians
    decks = (-214.24,0,214.24)
    offers = [(i-2.5)*PITCH for i in range(6)]
    def rounded(x,y,w,h,r):
        return [(x+sx*(w/2-r)+r*cos(radians(a+t)),
                 y+sy*(h/2-r)+r*sin(radians(a+t)))
                for sx,sy,a in [(1,-1,-90),(1,1,0),(-1,1,90),(-1,-1,180)]
                for t in range(0,91,15)]
    def pad(y,h,depth):
        return slab('Velvet bolster',0,y,(depth-.5)/2,806,h,depth+.5,10,'felt')
    def cut(obj,x,y,w,h,r=6):
        tool=poly('Pocket tool',rounded(x,y,w,h,r),4,20,'dark')
        mod=obj.modifiers.new('Pocket','BOOLEAN')
        mod.operation='DIFFERENCE'
        mod.object=tool
        bpy.context.view_layer.objects.active=obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
        bpy.data.objects.remove(tool,do_unlink=True)
        assert len(obj.data.vertices)>8, 'Pocket cut failed'
    def finish(obj):
        bevel=obj.modifiers.new('Soft bound edge','BEVEL')
        bevel.width=.009
        bevel.segments=3
        bevel.angle_limit=.65
    def end_straps(surface):
        for x in (-353,353):
            if v=='G':
                # Bend a constant-thickness band between two flat pinned ends.
                from parts import solid
                profile=[(-47,0),(-33,0)]
                for i in range(1,24):
                    profile.append((-33+66*i/24,6*sin(radians(180*i/24))**2))
                profile.extend([(33,0),(47,0)])
                verts=[(x+dx,101.5+y,h+z) for y,h in profile
                       for dx,z in ((-11,-.25),(11,-.25),(11,1.05),(-11,1.05))]
                faces=[(0,1,2,3),tuple(reversed(range(len(verts)-4,len(verts))))]
                for base in range(0,len(verts)-4,4):
                    for j in range(4):
                        a,b=base+j,base+(j+1)%4
                        faces.append((a,a+4,b+4,b))
                solid('Arched keeper',verts,faces,'body',.45)
                for y in (62,141):
                    stud('Strap stud',x,y,1,4.2,2,'trim')
                continue
            for y in (62,141):
                stud('Strap stud',x,y,surface+1,6,2,'trim')
            box('Keeper strap',x,101.5,surface+.4,22,94,1.3,'body',.5)
    if v=='D':
        # One unbroken bed per deck, with its price on the same lining.
        # Both card areas measure 123 x 154 before the Y correction.
        # The 29.6-unit foot leaves room for the largest three-coin price.
        panel=pad(0,394,6)
        for x in decks:
            cut(panel,x,86.8,123,183.6)
        for x in offers:
            cut(panel,x,-106,123,154)
        finish(panel)
        box('Fine binding',0,-16,6.25,806,3,1,'rail',.4)
        end_straps(6)
    elif v=='E':
        # Both rows open into a common level field. No ledge beneath a deck.
        upper=pad(110,174,7)
        lower=pad(-111,172,7)
        for x in decks: cut(upper,x,93.6,123,170)
        for x in offers: cut(lower,x,-96,123,174)
        finish(upper)
        finish(lower)
        for x in (-350,350):
            stud('Fastener surround',x,110,7.6,14,2,'body')
            stud('Button',x,110,9,10,2.4,'rail')
    else:
        # Continuous lining with flush stitched outlines, discreet end stays.
        for x,y in [(x,101.6) for x in decks]+[(x,-106) for x in offers]:
            ring('Pressed border',x,y,.05,123,154,.46,4,1.2,'body',.14)
        for x in (-392,392):
            box('End stay',x,0,1,9,393,3,'rail',.65)
            for y in (-183,183):
                stud('Stay pin',x,y,3,5,2,'trim')
        _beam('Bound seam',0,-15,806,3,1.5)
        if v=='G':
            end_straps(0)
