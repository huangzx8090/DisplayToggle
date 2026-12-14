"""Blender 5: blender -b --factory-startup -P tools/macbook.py -- /tmp/preview"""
import bpy
import json
import math
import sys
from pathlib import Path

import numpy as np

out = Path(sys.argv[sys.argv.index("--") + 1])
out.mkdir(exist_ok=True)
if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Use blender -b --factory-startup")
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Pingheng"
parts = {}


def plate(name, center, width, depth, radius, levels, steps=8, orientation="deck"):
    # 沿圆角矩形轮廓放样。每层指定向内收缩量和高度，尺寸单位为毫米。
    vertices, faces = parts.setdefault(name, ([], []))
    start = len(vertices)
    n = 4 * (steps + 1)
    for layer, (inset, height) in enumerate(levels):
        for corner, (sx, sy) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
            for i in range(steps + 1):
                a = (corner + i / steps) * math.pi / 2
                x = sx * (width / 2 - radius) + (radius - inset) * math.cos(a)
                y = sy * (depth / 2 - radius) + (radius - inset) * math.sin(a)
                p = (x, y, height)
                if orientation == "front":
                    p = (x, -height, y)
                elif orientation == "side":
                    p = (height, x, y)
                vertices.append(tuple(a + b for a, b in zip(center, p)))
        k = start + layer * n
        if layer:
            for i in range(n):
                j = (i + 1) % n
                faces.append((k+i-n, k+j-n, k+j, k+i))
    if len(levels) > 1:
        faces.append(tuple(reversed(range(start, start+n))))
    faces.append(tuple(range(k, k+n)))


plate("aluminum", (0, 0, 0), 314, 214, 13,
      [(8,-11), (5,-10.7), (2,-9.5), (.5,-7.6), (0,-5.5), (0,-.55), (.55,0)])
plate("well", (0, 38, 0), 276, 109, 6, [(0,-.2),(0,.06)])
keys = json.loads((out / "keys.json").read_text())
for x, y, w, h in keys:
    plate("keys", (x,y,0), w,h,2.3,
          [(0,.07),(0,.48),(.26,.79),(.62,.92),(1.8,.84)], 5)
x, y = keys[13][:2]
plate("ring", (x,y,0), 13,13,6.49, [(0,.84),(0,.97)], 10)
plate("sensor", (x,y,0), 12,12,5.99, [(0,.97),(.18,1.02)], 10)
for side in [-1, 1]:
    for i in range(7):
        for j in range(76):
            x = side*(141.4+i*1.34)
            y = -12+j*1.32+(i%2)*.66
            plate("grille", (x,y,0), .83,.83,.414, [(0,.04)], 1)
plate("seam", (0,-61,0), 134, 79, 6, [(0,-.1),(0,.06)])
plate("trackpad", (0,-61,0), 132.8, 77.8, 5.5, [(0,.06),(0,.12)])
plate("lip", (0,-107,-2), 63, 3.6, 1.7, [(0,-.1),(0,.16)], 8, "front")
for y, w, h in [(82,13,4.5),(60,9,3.5),(30,25,2)]:
    plate("rim", (157,y,-3.6), w+.8,h+.8,h*.49, [(0,-.1),(.28,.09)], 8, "side")
    plate("ports", (157,y,-3.6), w,h,h*.48, [(0,.09),(0,.14)], 8, "side")
    if w < 20:
        plate("pin", (157,y,-3.6), w-3,.85,.4, [(0,.14),(0,.2)], 5, "side")
for side in [-1,1]:
    for y in [-86,86]:
        plate("feet", (133*side,y,-11), 19,19,9.49, [(1,-1.3),(0,-.6),(0,.1)])
    plate("joint", (side*135,103,0), 10,7,3, [(0,-2),(0,1.4),(1,1.8)])
plate("split", (0,0,0), 314.04,214.04,13, [(0,-5.49),(0,-5.22)])
plate("hinge", (0,103,0), 260, 7, 3, [(0,-2),(0,1.6)])

# 上盖局部原点位于转轴，初始姿态为直立。
def panel(name, x, z, w, h, r, levels):
    plate(name, (x,0,z), w, h, r, levels, 12, "front")


panel("shell", 0,105,314,214,13, [(2,-3.9),(.6,-3.4),(0,-2.4),(0,.25),(.55,.8)])
panel("glass", 0,105,312.6,212.6,12.3, [(0,.8),(.3,1.1)])
panel("screen", 0,109,304,196,8, [(0,1.1),(0,1.15)])
panel("notch", 0,204,34,7,2, [(0,1.15),(0,1.2)])
panel("lens", 0,204,2.8,2.8,1.39, [(0,1.2),(0,1.24)])
plate("shadow", (0,0,-12.32), 410, 308, 20, [(0,-.1),(0,0)])

# 为实时预览烘焙壁纸和柔边接触阴影。
def texture(name, pixels):
    h, w, _ = pixels.shape
    image = bpy.data.images.new(name, width=w, height=h, alpha=True)
    image.pixels.foreach_set(pixels.astype('f').ravel())
    image.filepath_raw = str(out / (name + ".png"))
    image.save()
    return image


y, x = np.mgrid[0:784,0:1216] / np.array([783,1215])[:,None,None]
rgb = np.array([.22,.32,.93]) + y[:,:,None]*[.37,.52,.06]
for offset, slope, wave, phase, dark, light in [
        (.81,-.36,.14,1.1,[.24,.15,.78],[.83,.83,1]),
        (.12,.68,.15,.4,[.11,.15,.68],[.41,.86,1]),
        (.45,-.32,.14,1.7,[.09,.07,.48],[.65,.49,1]),
        (-.16,.54,.13,1,[.08,.14,.52],[.27,.58,1])]:
    d = offset + slope*x + wave*np.cos(5*x+phase) - y
    color = dark + (np.array(light)-dark)*np.exp(-5*np.maximum(d,0))[:,:,None]
    mix = np.clip(d*390+.5,0,1)[:,:,None]
    rgb = color*mix + rgb*(1-mix)
wallpaper = texture("screen", np.dstack([rgb,np.ones_like(x)]))
y, x = np.mgrid[-154:154,-205:205]
d = np.maximum(abs(x)-139,0)**2 + np.maximum(abs(y)-94,0)**2
shadow = texture("shadow", np.dstack([x*0,y*0,x*0,.34*np.exp(-d/590)]))

keyboard = bpy.data.images.load(str(out / "keys.png"))
for image in [keyboard, wallpaper, shadow]:
    image.pack()
pivot = bpy.data.objects.new("Lid • X", None)
scene.collection.objects.link(pivot)
pivot.location = (0,105,2.2)
pivot.rotation_euler.x = math.radians(-23)
result = []
for name, (vertices, faces) in parts.items():
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    lid = name in ("shell","glass","screen","notch","lens")
    if lid:
        obj.parent = pivot
    mat = bpy.data.materials.new(name)
    if bpy.app.version < (5, 0, 0):
        mat.use_nodes = True
    nodes = mat.node_tree.nodes
    shader = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
    value = {"aluminum":.81, "shell":.81, "trackpad":.73, "lip":.93,
             "rim":.96, "ring":.43, "joint":.61, "pin":.38, "sensor":.09,
             "keys":.024, "grille":.08, "lens":.14, "seam":.12}.get(name,.006)
    shader.inputs[0].default_value = (value,value,value,1)
    mat.diffuse_color = (value,value,value,1)
    if name in ("aluminum", "shell", "trackpad"):
        shader.inputs["Metallic"].default_value = .62
    mesh.materials.append(mat)
    coords = []
    if name in ("screen","shadow","keys"):
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = {"screen": wallpaper, "shadow": shadow, "keys": keyboard}[name]
        mat.node_tree.links.new(tex.outputs[0], shader.inputs[0])
        mat.node_tree.links.new(tex.outputs[1], shader.inputs["Alpha"])
        uv = mesh.uv_layers.new()
        for x,y,z in vertices:
            if lid:
                coords.append((x/304+.5,(z-109)/196+.5))
            elif name == "keys":
                coords.append((x/276+.5,(y-38)/110+.5))
            else:
                coords.append((x/410+.5,y/308+.5))
        for loop in mesh.loops:
            uv.data[loop.index].uv = coords[loop.vertex_index]
    mesh.calc_loop_triangles()
    result.append(dict(name=name, lid=lid, gray=value, vertices=vertices, uv=coords,
                       triangles=[list(t.vertices) for t in mesh.loop_triangles]))
(out / "mesh.json").write_text(json.dumps(result))
from mathutils import Vector

for area in bpy.context.screen.areas:
    if area.type == "VIEW_3D":
        view = area.spaces.active
        view.clip_end = 5000
        view.overlay.show_overlays = False
        view.shading.color_type = "TEXTURE"
        view.region_3d.view_distance = 620
        view.region_3d.view_location = (0,26,97)
        view.region_3d.view_rotation = Vector((220,-526,203)).to_track_quat("Z","Y")
        view.region_3d.view_perspective = "ORTHO"
bpy.ops.wm.save_as_mainfile(filepath=str(out / "Pingheng.blend"), compress=True)
print(len(result), "parts", sum(len(m["triangles"]) for m in result), "triangles")
