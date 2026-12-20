import math
import os
import sys

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = argv[0] if argv else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'render')

RES_X, RES_Y = 1200, 1592
YAW = math.radians(15)
PITCH = math.radians(4)

W, H, T = 0.150, 0.220, 0.036
CT = 0.0022
R = 0.0012
SPINE_WALL = 0.002

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
col = scene.collection


def material(name, gray, rough=0.7, spec=0.05, emit=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (gray, gray, gray, 1)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Specular IOR Level'].default_value = spec
    if emit > 0:
        b.inputs['Emission Color'].default_value = (1, 1, 1, 1)
        b.inputs['Emission Strength'].default_value = emit
    return m


def emission(name, rgb):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    em = nt.nodes.new('ShaderNodeEmission')
    em.inputs[0].default_value = (*rgb, 1)
    nt.links.new(em.outputs[0], out.inputs[0])
    return m


cover_mat = material('cover', 0.07, 0.75, 0.05)
spine_mat = material('spine', 0.03, 0.85, 0.0)
page_mat_a = material('pages_a', 0.88, 0.85, 0.02, 0.30)
page_mat_b = material('pages_b', 0.62, 0.85, 0.02, 0.20)
page_mat_c = material('pages_c', 0.42, 0.85, 0.02, 0.14)
edge_mat = material('pages_edge', 0.30, 0.8, 0.02, 0.08)
KEY = emission('key', (0, 1, 0))
MASK = emission('mask', (1, 1, 1))


def add_mesh(name, verts, faces, mat, bevel=0.0, segments=3, smooth=False):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.validate()
    ob = bpy.data.objects.new(name, me)
    col.objects.link(ob)
    ob.data.materials.append(mat)
    if smooth:
        for poly in me.polygons:
            poly.use_smooth = True
    if bevel > 0:
        mod = ob.modifiers.new('bevel', 'BEVEL')
        mod.width = bevel
        mod.segments = segments
        mod.limit_method = 'ANGLE'
        mod.harden_normals = True
    return ob


def box(name, x0, x1, y0, y1, z0, z1, mat, bevel=0.0, segments=3):
    verts = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
             (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    return add_mesh(name, verts, faces, mat, bevel, segments)


def prism(name, profile, z0, z1, mat, smooth=False):
    n = len(profile)
    verts = [(x, y, z0) for x, y in profile] + [(x, y, z1) for x, y in profile]
    faces = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, n + j, n + i))
    return add_mesh(name, verts, faces, mat, smooth=smooth)


def page_material(name, gray, emit):
    m = material(name, gray, 0.85, 0.02, emit)
    nodes, links = m.node_tree.nodes, m.node_tree.links
    tex = nodes.new('ShaderNodeTexCoord')
    sep = nodes.new('ShaderNodeSeparateXYZ')
    links.new(tex.outputs['Object'], sep.inputs[0])
    rng = nodes.new('ShaderNodeMapRange')
    rng.inputs['From Min'].default_value = -0.004
    rng.inputs['From Max'].default_value = 0.05
    rng.inputs['To Min'].default_value = 0.32
    rng.inputs['To Max'].default_value = 1.0
    rng.clamp = True
    links.new(sep.outputs['X'], rng.inputs['Value'])
    mix = nodes.new('ShaderNodeMix')
    mix.data_type = 'RGBA'
    mix.blend_type = 'MULTIPLY'
    mix.inputs['Factor'].default_value = 1.0
    mix.inputs[6].default_value = (gray, gray, gray, 1)
    links.new(rng.outputs['Result'], mix.inputs[7])
    bsdf = nodes['Principled BSDF']
    links.new(mix.outputs[2], bsdf.inputs['Base Color'])
    return m


R_OUT = T / 2 + 0.001
R_IN = T / 2 - SPINE_WALL
ARC_STEPS = 24


def arc(radius, a0, a1, steps=ARC_STEPS):
    return [(radius * math.cos(a0 + (a1 - a0) * i / steps),
             -T / 2 + radius * math.sin(a0 + (a1 - a0) * i / steps)) for i in range(steps + 1)]


def spine():
    outer = arc(R_OUT, math.pi / 2, 3 * math.pi / 2)
    inner = arc(R_IN, 3 * math.pi / 2, math.pi / 2)
    profile = outer + inner
    n = len(profile)
    verts = [(x, y, 0.0) for x, y in profile] + [(x, y, H) for x, y in profile]
    faces = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, n + j, n + i))
    me = bpy.data.meshes.new('spine')
    me.from_pydata(verts, [], faces)
    me.validate()
    ob = bpy.data.objects.new('spine', me)
    col.objects.link(ob)
    ob.data.materials.append(spine_mat)
    ob.data.materials.append(cover_mat)
    for poly in me.polygons:
        poly.use_smooth = True
    half = len(outer) - 1
    for i, poly in enumerate(me.polygons):
        light = False
        if i < 2:
            light = True
        else:
            edge = i - 2
            light = half < edge < half + len(inner) - 1 or edge >= half + len(inner) - 1 or edge == half
        poly.material_index = 1 if light else 0
    return ob


def page_slab(name, y0, y1, mat, steps=8):
    rc = R_IN - 0.0006
    pts = []
    for i in range(steps + 1):
        y = y0 + (y1 - y0) * i / steps
        dy = y + T / 2
        x = -math.sqrt(max(rc * rc - dy * dy, 0.0))
        pts.append((x, y))
    profile = pts + [(W - 0.004, y1), (W - 0.004, y0)]
    return prism(name, profile, 0.0002, H - 0.0001, mat)


front = box('front_cover', 0, W, -CT, 0, 0, H, cover_mat, R, 2)
back = box('back_cover', 0, W, -T, -T + CT, 0, H, cover_mat, R, 2)
sp = spine()

weights = [1.0, 0.55, 1.35, 0.75, 1.15, 0.6, 1.4, 0.8, 1.1, 0.7, 1.25]
count = len(weights)
gap = 0.00022
y_from, y_to = -T + CT + 0.0018, -CT - 0.0008
total = sum(weights)
usable = (y_to - y_from - gap * (count - 1)) / total
y = y_from
slabs = []
for i, weight in enumerate(weights):
    span = usable * weight
    slabs.append(page_slab(f'pages{i}', y, y + span, [page_mat_a, page_mat_b, page_mat_c][i % 3]))
    y = y + span + gap
slabs.append(box('page_edge', W - 0.0052, W - 0.004, y_from, y_to, 0.0002, H - 0.0001, edge_mat, 0.0002, 1))

for ob in [front, back, sp] + slabs:
    ob.select_set(True)
bpy.context.view_layer.objects.active = front
bpy.ops.object.convert(target='MESH')
bpy.ops.object.join()
book = bpy.context.active_object
book.name = 'book'


book.rotation_mode = 'XYZ'
book.rotation_euler = (0, 0, YAW)
bpy.context.view_layer.update()

key = box('key', 0, W, -T - 0.0004, -T - 0.0002, 0, H, KEY)
key.rotation_euler = (0, 0, YAW)

bb = [book.matrix_world @ Vector(c) for c in book.bound_box]
center = sum(bb, Vector()) / 8

scene.render.engine = 'CYCLES'
scene.cycles.samples = 64
scene.cycles.device = 'CPU'
scene.cycles.use_denoising = False
scene.render.resolution_x = RES_X
scene.render.resolution_y = RES_Y
scene.render.film_transparent = True
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.render.image_settings.color_depth = '8'
scene.view_settings.view_transform = 'Standard'
scene.view_settings.look = 'None'

scene.world = bpy.data.worlds.new('W')
scene.world.use_nodes = True
bg = scene.world.node_tree.nodes['Background']
bg.inputs[0].default_value = (0.8, 0.8, 0.8, 1)
bg.inputs[1].default_value = 0.2


def area(name, loc, energy, size, target=center):
    data = bpy.data.lights.new(name, 'AREA')
    data.energy = energy
    data.size = size
    light = bpy.data.objects.new(name, data)
    col.objects.link(light)
    light.location = loc
    light.rotation_euler = (Vector(target) - light.location).to_track_quat('-Z', 'Y').to_euler()
    return light


area('key_light', center + Vector((0.55, -1.0, 0.3)), 65, 1.0)
area('fill', center + Vector((-0.7, -0.6, 0.0)), 22, 1.0)
area('rim', center + Vector((-0.7, 0.7, 0.3)), 45, 0.7)
area('top', center + Vector((0.45, -0.3, 0.8)), 45, 0.5)

cam_data = bpy.data.cameras.new('cam')
cam = bpy.data.objects.new('cam', cam_data)
col.objects.link(cam)
scene.camera = cam
cam_data.lens = 800
cam_data.sensor_width = 36

key.visible_diffuse = False
key.visible_glossy = False
key.visible_transmission = False
key.visible_volume_scatter = False
key.visible_shadow = False


def place(d):
    cam.location = center + Vector((0.0, -d * math.cos(PITCH), d * math.sin(PITCH)))
    cam.rotation_euler = (center - cam.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.view_layer.update()


def extent():
    xs, ys = [], []
    for p in bb:
        ndc = world_to_camera_view(scene, cam, p)
        xs.append(ndc.x)
        ys.append(ndc.y)
    return max(max(xs) - min(xs), max(ys) - min(ys))


d = 1.1
for _ in range(4):
    place(d)
    d *= extent() / 0.80
place(d)
print('CAM distance %.4f extent %.4f' % (d, extent()))

scene.render.filepath = OUT + '-a.png'
bpy.ops.render.render(write_still=True)

for ob in bpy.data.objects:
    if ob.type == 'MESH' and ob is not key:
        ob.hide_render = True
key.data.materials[0] = MASK
scene.world.node_tree.nodes['Background'].inputs[0].default_value = (0, 0, 0, 1)
scene.world.node_tree.nodes['Background'].inputs[1].default_value = 1.0
scene.render.filepath = OUT + '-b.png'
bpy.ops.render.render(write_still=True)
