"""Outer shell of the three #7 merchant case studies, in layout units.

Parts are centred on the liner. The last bead on every variant leaves exactly
808 x 396 of clear opening with a 12-unit mitre. Keep card supports in interior.py.
"""

from parts import ring, slab, stud, poly


def _band(label, start, end, bottom, top, clip, material, bevel):
    # Interpolating both corners keeps the mouldings aligned at each mitre.
    def corner(offset):
        return clip + (12 - clip) * offset / 23

    ring(label, 0, 0, (top + bottom) / 2, 854 - 2 * start, 442 - 2 * start,
         top - bottom, corner(start), end - start, material, bevel,
         inner_clip=corner(end))


def _diamond(name, x, y, rx, ry, z, mat):
    poly(name, [(x + rx, y), (x, y + ry), (x - rx, y), (x, y - ry)],
         z + .5, 1, mat, .22)


def _corner(v, sx, sy, height):
    # Coordinates measure inwards from the (uncut) outer corner. Both wings
    # terminate outside the liner. These tabs sit on top of the mitred rails.
    def xy(u, w):
        return sx * (427 - u), sy * (221 - w)

    def plate(label, outline, z, h, mat, bevel):
        points = [xy(*p) for p in outline]
        if sx * sy < 0:
            points.reverse()
        poly(label, points, z + h / 2, h, mat, bevel)

    def tack(u, w, radius, z, metal="bright"):
        stud("Flush pin", *xy(u, w), z + .6, radius, 1.2, metal)

    if v == "A":
        # One fine diagonal binding with a pair of flush pins.
        plate("Mitre clasp", [(19, 1), (39, 1), (39, 11), (11, 39),
                              (1, 39), (1, 19)], height - .3, 1.8, "rail", .6)
        for a, b in [(30, 7), (7, 30)]:
            tack(a, b, 1.65, height + 1.5)
        _diamond("Corner inlay", *xy(17, 17), 5, 5, height + 1.5, "bright")
    elif v == "B":
        # Broad campaign corner with twin strap ends and capped bolt heads.
        plate("Wraparound guard", [(29, 0), (69, 0), (76, 7), (76, 15),
                                    (70, 21), (34, 21), (21, 34),
                                    (21, 70), (15, 76), (7, 76), (0, 69),
                                    (0, 29)], height - 1, 4.3, "rail", 1.35)
        plate("Struck corner ridge", [(31, 2), (43, 2), (2, 43), (2, 31)],
              height + 3, 1.8, "bright", .55)
        for u, w in [(62, 10), (10, 62), (39, 11), (11, 39)]:
            stud("Bolt seat", *xy(u, w), height + 3.65, 4.15, .9, "dark")
            tack(u, w, 2.65, height + 4)
    else:
        # Two nested cut plates terminating in faceted spear points.
        plate("Escutcheon", [(25, 1), (48, 1), (55, 6), (66, 6), (77, 11),
                             (66, 16), (55, 16), (49, 21), (35, 21),
                             (21, 35), (21, 49), (16, 55), (16, 66),
                             (11, 77), (6, 66), (6, 55), (1, 48), (1, 25)],
              height - .6, 2.6, "trim", .75)
        plate("Corner stepped cover", [(27, 4), (46, 4), (54, 11), (46, 18),
                                       (34, 18), (18, 34), (18, 46), (11, 54),
                                       (4, 46), (4, 27)], height + 1.85, 1.8, "rail", .55)
        _diamond("Lozenge recess", *xy(21, 21), 9, 9, height + 3.65, "dark")
        _diamond("Keystone", *xy(21, 21), 6.4, 6.4, height + 4.65, "bright")
        for u, w in [(42, 11), (11, 42)]:
            tack(u, w, 2.3, height + 3.65)
        for u, w in [(62, 11), (11, 62)]:
            tack(u, w, 1.6, height + 2)


def _fittings(v, length, x, y, high):
    # Local axes follow the rail. Rotated copies also bind the two short sides.
    def place(u, across=0):
        return (x - across, u) if not y else (x + u, y + across)

    def mount(label, width, depth, z, h, cut, material):
        w, d = (depth, width) if not y else (width, depth)
        slab(label, x, y, z + h / 2, w, d, h, cut, material, .55)

    if v == "A":
        mount("Fine rail splice", 22, 19, high - .5, 2, 2, "trim")
        stud("Splice rivet", x, y, high + 2, 2.1, 1, "bright")
    elif v == "B":
        mount("Binding strap", length, 22, high - .25, 3, 3, "trim")
        mount("Binding field", length - 6, 15, high + 2.6, 1.3, 2.5, "rail")
        for pos in [-length / 2 + 8, length / 2 - 8]:
            stud("Binding rivet", *place(pos), high + 4.5, 2.2, 1.2, "bright")
    else:
        profile = [(-length / 2, 0), (-length / 4, -5), (-8, -5), (0, -10),
                   (8, -5), (length / 4, -5), (length / 2, 0),
                   (length / 4, 5), (8, 5), (0, 10), (-8, 5), (-length / 4, 5)]
        poly("Rail cartouche", [place(*p) for p in profile], high + .4, 2.1, "trim", .55)
        _diamond("Recess", x, y, 7, 7, high + 1.45, "dark")
        _diamond("Faceted stud", x, y, 4.5, 4.5, high + 2.45, "bright")


def build(variant):
    clip = {"A": 18, "B": 28, "C": 24}[variant]
    slab("Solid floor", 0, 0, -7, 854, 442, 10, clip, "body", 1.45)
    if variant == "A":
        high = 8
        _band("Rebated edge", 0, 23, -2, 5, clip, "body", .8)
        _band("Fine outside bead", 0, 4, 5, high, clip, "bright", 1.15)
        _band("Inset stile", 5, 17, 5, 6.4, clip, "trim", .4)
        _band("Fine inside bead", 18, 23, 5, high, clip, "rail", 1.1)
    elif variant == "B":
        high = 15
        _band("Heavy case wall", 0, 23, -2, 8, clip, "body", .85)
        _band("Outer guard", 0, 5, 8, 13, clip, "dark", 1.1)
        _band("Rounded rail", 5, 19, 8, high, clip, "rail", 2.1)
        _band("Inner cap", 19, 23, 8, 12, clip, "bright", .85)
    else:
        high = 13
        _band("Tiered wall", 0, 23, -2, 6, clip, "dark", .65)
        _band("Outer step", 0, 3, 6, 10, clip, "trim", .6)
        _band("Crown moulding", 3, 7, 6, high, clip, "bright", 1.1)
        _band("Recessed frieze", 8, 15, 6, 10.5, clip, "rail", .6)
        _band("Raised fillet", 16, 19, 6, high, clip, "bright", .7)
        _band("Inner step", 19, 23, 6, 8, clip, "trim", .55)
    positions = {"A": [-210, 210], "B": [-244, 0, 244], "C": [-255, 0, 255]}
    for sign in [-1, 1]:
        for other in [-1, 1]:
            _corner(variant, sign, other, high)
        for x in positions[variant]:
            # Long-side details are positioned with the same local axes.
            _fittings(variant, 82 if variant == "C" else 40, x, sign * 209.5, high)
        _fittings(variant, 68 if variant == "C" else 32, sign * 415.5, 0, high)
