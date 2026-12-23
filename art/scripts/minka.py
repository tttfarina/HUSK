import sys, os; sys.path.insert(0, os.path.dirname(__file__))
from lib import *
reset()
cedar = mat("cedar", (0.42,0.30,0.20), 0.9); noise_tex(cedar, 14, 0.5)
dark  = mat("darkwood", (0.20,0.13,0.09), 0.9); noise_tex(dark, 20, 0.5)
plaster = mat("plaster", (0.88,0.82,0.70), 0.95); noise_tex(plaster, 10, 0.3)
tile  = mat("tile", (0.22,0.24,0.27), 0.55); noise_tex(tile, 30, 0.5)
washi = mat("washi", (0.98,0.94,0.80), 0.9, emit=(0.9,0.7,0.35))
stone = mat("stone", (0.50,0.50,0.46), 1.0); noise_tex(stone, 6, 0.6)
moss  = mat("moss", (0.25,0.38,0.16), 1.0)
grass = mat("grass", (0.36,0.52,0.24), 1.0); noise_tex(grass, 18, 0.4)
red   = mat("lantern", (0.8,0.2,0.12), 0.7, emit=(1,0.5,0.2))

box("ground", (7,6,0.3), (0,0,-0.15), grass, bevel=0.05)
# fondations en pierres
for i in range(8):
    box(f"f{i}", (0.9,0.5,0.35), (-1.9+i*0.55, -1.05, 0.12), stone, bevel=0.05)
box("base", (3.8,2.5,0.4), (0,0,0.2), stone, bevel=0.04)
# murs + ossature
box("walls", (3.4,2.2,1.5), (0,0,1.15), plaster)
for x in (-1.7,-0.85,0,0.85,1.7):
    box("post", (0.12,0.12,1.55), (x,-1.12,1.15), dark, bevel=0.02)
    box("post", (0.12,0.12,1.55), (x,1.12,1.15), dark, bevel=0.02)
box("beam", (3.6,0.16,0.14), (0,-1.14,1.92), dark); box("beam", (3.6,0.16,0.14), (0,1.14,1.92), dark)
# façade avant : shoji
for i,x in enumerate((-1.2,-0.4,0.4,1.2)):
    box("shoji", (0.7,0.05,1.1), (x,-1.12,1.12), washi, bevel=0.01)
    box("frame", (0.04,0.07,1.12), (x-0.35,-1.15,1.12), dark); box("frame", (0.7,0.07,0.04), (x,-1.15,1.12), dark)
    box("frame", (0.7,0.07,0.04), (x,-1.15,0.7), dark); box("frame", (0.7,0.07,0.04), (x,-1.15,1.5), dark)
# engawa (véranda)
box("engawa", (3.8,0.9,0.1), (0,-1.6,0.5), cedar, bevel=0.015)
for x in (-1.8,0,1.8): cyl("pil", 0.07, 0.5, (x,-1.95,0.27), dark)
# marches en pierre
for i,(x,y) in enumerate([(0.2,-2.15),(0.45,-2.65),(0.1,-3.1)]):
    box("step", (0.7,0.45,0.12+0.06*(2-i)), (x,y,0.08+0.03*(2-i)), stone, rot=(0,0,0.15*(i-1)), bevel=0.04)
# toit en croupe + faîtage
hip_roof("roof", 3.4, 2.2, 1.7, 0.7, (0,0,1.85), tile, ridge=0.5)
box("ridge", (1.75,0.22,0.16), (0,0,3.6), dark, bevel=0.05)
for sx in (-0.9,0.9): box("rend", (0.2,0.3,0.26), (sx,0,3.62), dark, bevel=0.05)
# cheminée / lanterne / pots
cyl("chim", 0.18, 0.7, (1.2,0.5,3.0), stone)
box("lant_base", (0.22,0.22,0.5), (2.2,-2.0,0.25), stone, bevel=0.03)
box("lant_top", (0.34,0.34,0.3), (2.2,-2.0,0.65), red, bevel=0.04)
box("lant_cap", (0.5,0.5,0.1), (2.2,-2.0,0.85), stone, bevel=0.03)
for x in (-1.5,1.5):
    cyl("pot", 0.14, 0.2, (x,-2.0,0.6), mat("terracotta",(0.65,0.32,0.2),0.9))
    sphere("plant", 0.2, (x,-2.0,0.8), moss, (1,1,0.8))
# buissons + pierres
random.seed(3)
for p in [(-2.7,-1.5),(-2.9,1.0),(2.8,1.4),(-1.2,2.3),(2.5,-0.2)]:
    sphere("bush", 0.45+random.random()*0.25, (p[0],p[1],0.35), moss, (1,1,0.8), 12)
os.makedirs(os.path.join(os.path.dirname(__file__),"..","out"), exist_ok=True)
out = os.path.abspath(os.path.join(os.path.dirname(__file__),"..","out","minka_n1.png"))
setup_render(out, cam_loc=(7.5,-9.5,5.8), target=(0,-0.3,1.3))

bpy.ops.wm.usd_export(filepath=os.path.abspath(os.path.join(os.path.dirname(__file__),"..","out","minka_n1.usdz")), export_materials=True, selected_objects_only=False)
