class_name Surface
## What the ball is lying on. The numbers are stored in saved courses: never renumber, only add.

enum { OUT = 0, ROUGH = 1, WOODS = 2, FAIRWAY = 3, TEE = 4, FRINGE = 5, GREEN = 6, BUNKER = 7, WATER = 8, PATH = 9, DEEP_ROUGH = 10 }

const COUNT := 11
const NAMES: Array[String] = ["Out of bounds", "Rough", "Trees", "Fairway", "Tee", "Fringe", "Green", "Bunker", "Water", "Path", "Deep rough"]
## Order areas are painted into the surface grid: later wins.
const PAINT_ORDER: Array[int] = [ROUGH, DEEP_ROUGH, WOODS, FAIRWAY, PATH, TEE, FRINGE, GREEN, BUNKER, WATER]
