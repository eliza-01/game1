from collections import deque
from pathlib import Path
from PIL import Image

src = Path(r"C:\Users\Сильвестр\Downloads\interface_gameplay_02_640x512_atlas.png")
dst = Path("interface_gameplay_02_640x512_atlas_no_frames.png")
im = Image.open(src).convert("RGBA")
px = im.load()

# The atlas uses 128px cells: five icons on row 1 and two on row 2.
cells = [(i * 128, 0) for i in range(5)] + [(i * 128, 128) for i in range(3)]

def dist(a, b):
    return sum((a[i] - b[i]) ** 2 for i in range(3)) ** 0.5

for ox, oy in cells:
    # Flood-fill the dark interior backdrop from a safe point in each cell.
    seed = (ox + 63, oy + 63)
    # If the center is occupied, use a nearby dark point.
    candidates = [(ox + x, oy + y) for y in (28, 38, 48, 58, 68, 78, 88, 98)
                  for x in (28, 38, 48, 58, 68, 78, 88, 98)]
    candidates.sort(key=lambda p: sum(px[p][i] for i in range(3)))
    seed = next((p for p in candidates if px[p][3] and sum(px[p][:3]) < 230), seed)
    base = px[seed]
    q = deque([seed])
    seen = {seed}
    while q:
        x, y = q.popleft()
        r, g, b, a = px[x, y]
        if not a or dist((r, g, b), base[:3]) > 75:
            continue
        px[x, y] = (r, g, b, 0)
        for nx, ny in ((x-1,y),(x+1,y),(x,y-1),(x,y+1),(x-1,y-1),(x+1,y-1),(x-1,y+1),(x+1,y+1)):
            if ox <= nx < ox + 128 and oy <= ny < oy + 128 and (nx, ny) not in seen:
                seen.add((nx, ny))
                q.append((nx, ny))

    # Remove the decorative perimeter while retaining the original artwork.
    for y in range(128):
        for x in range(128):
            dx, dy = x - 63.5, y - 63.5
            if dx * dx + dy * dy > 37 * 37:
                r, g, b, a = px[ox + x, oy + y]
                if a:
                    px[ox + x, oy + y] = (r, g, b, 0)

im.save(dst)
print(dst)
