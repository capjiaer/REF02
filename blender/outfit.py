"""A fitted racing kit for Mesh2Motion's human T-pose mannequin.

All dimensions below are millimetres in the source armature's rest space.
Only the mannequin mesh is adjusted. Controls and actions stay untouched.
"""

from math import cos, sin, pi, asin, copysign
import bpy

NAVY, INK, SLATE, WHITE, ORANGE, EMBER, GLASS, MINT = range(8)


def _palette():
    result = []
    for name, color, roughness, metal in (
        ("Indigo knit", "17263D", .75, 0),
        ("Midnight rubber", "0B1425", .55, 0),
        ("Storm panels", "344A64", .46, .12),
        ("Porcelain", "F5F2E7", .32, .12),
        ("Tangerine", "FF5714", .45, .04),
        ("Burnt orange", "CA3011", .48, .03),
        ("Polarized visor", "06243A", .19, .5),
        ("Ice edge", "43F1E3", .26, .2),
    ):
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        rgb = tuple(((v / 255 + .055) / 1.055) ** 2.4 for v in bytes.fromhex(color))
        material.diffuse_color = (*rgb, 1)
        shader = material.node_tree.nodes.get("Principled BSDF")
        shader.inputs["Base Color"].default_value = (*rgb, 1)
        material.roughness = shader.inputs["Roughness"].default_value = roughness
        material.metallic = shader.inputs["Metallic"].default_value = metal
        result.append(material)
    return result


def _mix(marks, position):
    """Interpolate between successive joints along a limb."""
    if position <= marks[0][0]:
        return {marks[0][1]: 1}
    for (a, first), (b, second) in zip(marks, marks[1:]):
        if position <= b:
            if first == second:
                return {first: 1}
            t = (position - a) / (b - a)
            return {first: 1 - t, second: t}
    return {marks[-1][1]: 1}


class _Garment:
    def __init__(self):
        self.vertices, self.weights, self.faces, self.colors = [], [], [], []

    def strip(self, rows, n, surface, skin, fabric, *, loop=True, reverse=False, cap=False):
        """Sweep sections in order. A closed sweep may also have end caps."""
        def face(ids, color):
            self.faces.append(tuple(reversed(ids)) if reverse else ids)
            self.colors.append(color)

        width = n if loop else n + 1
        base = len(self.vertices)
        for i, row in enumerate(rows):
            for j in range(width):
                p = surface(row, j / n)
                self.vertices.append(tuple(v / 1000 for v in p))
                self.weights.append(skin(*p))
            if i == 0:
                continue
            start = base + (i - 1) * width
            for j in range(n):
                a, b = start + j, start + (j + 1) % width
                face([a, b, b + width, a + width], fabric(i, (j + .5) / n))
        if cap:
            face(range(base + n - 1, base - 1, -1), fabric(1, 0))
            face(range(len(self.vertices) - n, len(self.vertices)), fabric(len(rows) - 1, 0))

    def finish(self, name, arm, body, palette):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        for mat in palette:
            mesh.materials.append(mat)
        for face, color in zip(mesh.polygons, self.colors):
            face.material_index = color
            face.use_smooth = len(face.vertices) == 4
        obj = bpy.data.objects.new(name, mesh)
        body.users_collection[0].objects.link(obj)
        obj.parent = arm
        obj.matrix_world = body.matrix_world.copy()
        groups = {}
        for i, weights in enumerate(self.weights):
            for joint, value in weights.items():
                if value < .0001:
                    continue
                if joint not in groups:
                    groups[joint] = obj.vertex_groups.new(name=joint)
                groups[joint].add([i], value, 'REPLACE')
        obj.modifiers.new("Skin", "ARMATURE").object = arm
        return obj


def _circle(row, u):
    z, rx, y, ry = row[:4]
    return rx * sin(2*pi*u), y - ry * cos(2*pi*u), z


def _helm():
    obj = _Garment()
    def skull(*_):
        return {"head": 1}
    # Chin guard, dark wrap-around visor gasket and vented crown.
    shell = [
        (1567, 57, -37, 65), (1576, 68, -35, 84), (1587, 75, -30, 99),
        (1603, 83, -20, 113), (1630, 93, -9, 120), (1644, 97, -6, 122),
        (1652, 98, -5, 123), (1710, 103, -3, 126), (1734, 103, -3, 127),
        (1741, 103, -3, 127), (1764, 99, -1, 122), (1793, 90, 3, 106),
        (1819, 73, 5, 83), (1836, 46, 6, 50), (1842, 18, 5, 20),
    ]
    def panel(i, u):
        if i <= 2:
            return INK
        if i in (6, 7, 8):
            return INK if abs(u-.5) > .18 else SLATE
        if i == 9 or (i == 5 and abs(u-.5) < .28):
            return ORANGE
        if i < 6 and abs(u-.5) < .25:
            return NAVY
        if i >= 10 and abs(sin(u*2*pi)) < .18:
            return ORANGE
        if i in (11, 12) and .48 < abs(sin(u*2*pi)) < .62:
            return INK
        return WHITE
    obj.strip(shell, 40, _circle, skull, panel, cap=True)

    def lens(row, u):
        radius, depth, front, temple = row
        angle = (u - .5) * 2.96
        return (radius * sin(angle), -6 - depth*cos(angle),
                front + (temple-front) * (1-cos(angle)))
    obj.strip([(96, 119, 1641, 1660), (104, 132, 1647, 1663),
               (106, 139, 1655, 1667), (108, 143, 1709, 1711),
               (108, 142, 1713, 1714), (106, 139, 1729, 1721),
               (104, 134, 1733, 1726), (98, 120, 1736, 1730)],
              32, lens, skull, lambda i, u: (INK, INK, GLASS, MINT, GLASS, INK, INK)[i-1],
              loop=False)
    for side in (-1, 1):
        # Earpieces form a concentric hinge.
        rings = [(88, 43), (101, 43), (105, 39), (108, 34),
                 (109, 24), (111, 22), (113, 16), (114, 10)]
        obj.strip(rings, 24,
                  lambda r, u: (side*r[0], 5+r[1]*sin(u*2*pi), 1689-r[1]*cos(u*2*pi)),
                  skull, lambda i, u: (INK, SLATE, WHITE, WHITE, ORANGE, INK, MINT)[i-1],
                  reverse=side < 0, cap=True)
    return obj


def _jersey(obj):
    cuts = [
        (1002, 141, 3, 125), (1017, 151, 3, 126), (1035, 150, 0, 119),
        (1041, 148, -1, 116), (1069, 143, -10, 117), (1100, 144, -19, 115),
        (1176, 144, -18, 121), (1190, 148, -18, 122), (1200, 149, -18, 122),
        (1225, 154, -14, 128), (1240, 160, -10, 133), (1270, 173, -1, 138),
        (1310, 183, 7, 145), (1360, 190, 15, 157), (1410, 188, 23, 157),
        (1460, 182, 35, 143), (1490, 173, 46, 125), (1516, 156, 52, 109),
        (1536, 118, 50, 101), (1542, 86, 45, 99), (1548, 79, 42, 97),
        (1558, 77, 40, 95), (1563, 68, 36, 84),
    ]
    def skin(x, y, z):
        return _mix([(990, "pelvis"), (1090, "spine_01"), (1190, "spine_02"),
                     (1350, "spine_03"), (1490, "spine_03"), (1610, "neck_01")], z)
    def contour(r, u):
        x, y, z = _circle(r, u)
        if 1170 < z < 1275:
            z += 35 * (abs(x)/r[1]) ** 1.45
        return x, y, z
    def panels(i, u):
        lateral = abs(sin(2*pi*u))
        if i < 4:
            return (INK, SLATE, ORANGE)[i-1]
        if i >= 19:
            return (NAVY, INK, SLATE, ORANGE)[i-19]
        if i >= 17:
            return WHITE
        if lateral > .93:
            return NAVY
        if i in (7, 9):
            return WHITE
        if i == 8:
            return INK
        if i >= 10:
            return EMBER if lateral > .8 else ORANGE
        return NAVY if lateral < .72 else SLATE
    obj.strip(cuts, 40, contour, skin, panels, cap=True)
    # Screen-printed markings use the jersey's own cross-sections and weights.
    def print_strip(rows, back=True, color=WHITE):
        def stamp(row, u):
            z, x0, x1 = row
            x = (x0 + u*(x1-x0)) * (-1 if back else 1)
            a, b = next((a,b) for a,b in zip(cuts, cuts[1:]) if a[0] <= z <= b[0])
            t = (z - a[0]) / (b[0] - a[0])
            rx, y, ry = [v + (w-v)*t for v, w in zip(a[1:], b[1:])]
            y += (1 if back else -1) * (ry*cos(asin(x/rx)) + 3.5)
            return x, y, z
        obj.strip(rows, 5, stamp, skin, lambda i, u: color, loop=False)

    # Slanted varsity 07. Each numeral follows the curvature of the back.
    print_strip([(1310,-67,-28), (1329,-84,-10)])
    print_strip([(1329,-84,-61), (1360,-80,-57), (1410,-73,-50), (1426,-71,-48)])
    print_strip([(1329,-33,-10), (1360,-29,-6), (1410,-22,1), (1426,-20,3)])
    print_strip([(1426,-71,3), (1445,-53,-12)])
    print_strip([(1310,9,36), (1360,35,62), (1410,60,87), (1425,68,95)])
    print_strip([(1425,16,95), (1445,19,98)])
    print_strip([(1470,-44,44), (1479,-40,40)], color=NAVY)
    for q in (-1, 1):
        def bar(z, a, b):
            return z, min(a*q,b*q), max(a*q,b*q)
        print_strip([bar(1311, 0, 2), bar(1336, 0, 53), bar(1360, 49, 104),
                     bar(1374, 78, 109)], False)
        print_strip([bar(1360,0,2), bar(1382,0,49), bar(1394,25,74)], False, NAVY)
        print_strip([bar(1450,88,110), bar(1460,83,105), bar(1490,70,92)], False)

def _limbs(obj, side):
    suffix = "_l" if side > 0 else "_r"
    def arm_skin(x, y, z):
        return _mix([(115,"clavicle"+suffix), (205,"upperarm"+suffix),
                     (432,"upperarm"+suffix), (505,"lowerarm"+suffix),
                     (710,"lowerarm"+suffix), (776,"hand"+suffix)], abs(x))
    def sleeve(row, u):
        x, radius, h, _ = row
        return side*x, 65+radius*sin(u*2*pi), h-radius*.94*cos(u*2*pi)
    arm = [
        (115,50,1453,NAVY), (152,77,1456,WHITE), (176,87,1457,WHITE),
        (207,88,1456,WHITE), (240,84,1453,WHITE), (262,83,1449,ORANGE),
        (272,83,1446,WHITE), (298,84,1437,ORANGE), (317,84,1434,ORANGE),
        (325,82,1434,INK), (329,61,1434,NAVY),
    ]
    pad = [
        (406,54,1436,INK), (411,63,1436,INK), (427,65,1436,SLATE),
        (454,62,1436,NAVY), (472,65,1437,NAVY), (488,66,1436,NAVY),
        (514,68,1435,SLATE), (539,70,1434,SLATE), (545,70,1434,WHITE),
        (558,69,1433,ORANGE), (561,49,1433,INK),
    ]
    cuff = [(682,40,1433,INK), (686,49,1433,INK), (698,49,1433,ORANGE),
            (706,48,1433,WHITE), (732,44,1433,SLATE), (740,35,1433,INK)]
    for rows in (arm, pad, cuff):
        obj.strip(rows, 20, sleeve, arm_skin,
                  lambda i,u: WHITE if rows is pad and .08<u<.43 and 3<=i<=6 else rows[i][-1],
                  reverse=side < 0, cap=True)

    def leg_skin(x, y, z):
        return _mix([(80,"foot"+suffix), (154,"calf"+suffix), (492,"calf"+suffix),
                     (555,"thigh"+suffix), (864,"thigh"+suffix), (1040,"pelvis")], z)
    def leg(row, u):
        dx, y, z = _circle(row, u)
        return side*(94+dx), y, z
    shorts = [
        (610,54,-17,64,INK), (615,76,-17,82,INK), (628,78,-17,84,WHITE),
        (639,78,-17,85,NAVY), (647,78,-17,85,ORANGE), (705,79,-15,100,NAVY),
        (784,85,-8,106,NAVY), (859,87,-6,109,NAVY), (912,86,0,109,NAVY),
        (960,80,2,98,NAVY), (992,70,2,84,NAVY),
    ]
    shin = [
        (166,24,45,43,INK), (174,39,45,58,INK), (200,40,46,59,SLATE),
        (252,47,48,63,SLATE), (322,58,51,73,SLATE), (380,67,42,78,SLATE),
        (402,65,39,77,NAVY), (413,63,36,75,WHITE), (422,51,35,63,INK),
    ]
    def trim(i, u):
        if i>4 and .21 < u < .29:
            return ORANGE
        if i>4 and .14 < u < .36:
            return SLATE
        return shorts[i][-1]
    obj.strip(shorts, 24, leg, leg_skin, trim, reverse=side<0, cap=True)
    obj.strip(shin, 20, leg, leg_skin,
              lambda i,u: ORANGE if 2<i<6 and min(u, 1-u)<.055 else shin[i][-1],
              reverse=side<0, cap=True)


def _trainers(obj, side):
    suffix = "_l" if side > 0 else "_r"
    def skin(x, y, z):
        if z > 88:
            return _mix([(88,"foot"+suffix), (159,"calf"+suffix)], z)
        return _mix([(-180,"ball"+suffix), (-79,"foot"+suffix)], y)
    def shoe(row, u):
        z, a, y, b, _ = row
        def squash(t):
            return copysign(abs(t)**.76, t)
        x = 91 + a*squash(sin(2*pi*u)) + 7*cos(2*pi*u)
        return side*x, y - b*squash(cos(2*pi*u)), z
    def color(i, u):
        d = min(u, 1-u)
        if i in (5, 6, 7, 8) and .18 < d < .35:
            return ORANGE if d > .22 else NAVY
        if i in (7,8,9) and d < .1:
            return NAVY
        if i in (3,4) and d > .39:
            return EMBER
        return rows[i][-1]
    rows = [
        (0,57,-50,137,INK), (5,66,-53,150,INK), (12,68,-53,159,INK),
        (29,69,-54,161,WHITE), (36,68,-54,161,WHITE), (44,65,-53,155,SLATE),
        (60,61,-41,142,WHITE), (77,58,-19,119,WHITE), (100,54,10,91,WHITE),
        (123,49,40,68,WHITE), (140,45,44,61,ORANGE), (150,42,45,58,NAVY),
        (152,30,45,46,INK),
    ]
    obj.strip(rows, 28, shoe, skin, color, reverse=side<0, cap=True)


def dress(arm, body):
    """Fit the kit in local rest space. Return the extra skinned export meshes."""
    palette = _palette()
    garment, trainers = _Garment(), _Garment()
    _jersey(garment)
    for side in (-1, 1):
        _limbs(garment, side)
        _trainers(trainers, side)
    # Recess the inner mannequin under the fitted layers to avoid z-fighting.
    mesh = body.data
    # A few finger weights in the source exceed 1 by a float rounding error.
    mesh.validate(clean_customdata=False)
    mesh.materials.clear()
    for mat in palette:
        mesh.materials.append(mat)
    for v in mesh.vertices:
        x, y, z = v.co
        if z > 1.566:
            v.co.x *= .82
            v.co.y *= .77
            v.co.z = 1.566 + (z - 1.566)*.89
        elif z > .985 and x < .169:
            v.co.x *= .81
            v.co.y *= .73
        elif .635 < z < .985:
            v.co.y *= .85
        elif z < .143:
            v.co.x = .091 + (x - .091)*.75
            v.co.y = .034 + (y - .034)*.88
            v.co.z = .016 + z*.9
    mesh.update()
    for p in mesh.polygons:
        x, y, z = p.center
        p.use_smooth = True
        p.material_index = INK if x>.735 or .455<z<.572 else NAVY
    return [
        _helm().finish("AeroHelmet", arm, body, palette),
        garment.finish("TrackKit07", arm, body, palette),
        trainers.finish("SprintShoes", arm, body, palette),
    ]
