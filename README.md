# clock_routing_along_blockages

Route a clock signal from a **Src** cell in partition **A** to **Dest** cells in
partitions **B**, **C**, and **D** through **guide routing channels**
(`guide_spine`, `guide_B`, `guide_C`, `guide_D`).

## Concept

Guide routing channels are dedicated corridors in the floorplan where:
- Clock **nets are routed** along the channel centre-lines
- **Buffer cells are placed** at regular intervals *within* the channel boundaries

This is distinct from placement blockages — cells may be placed inside guide
channels.

## Implementation (`clock_routing.py`)

- **Floorplan**: 8 partitions — `A` (source), `guide_spine` (horizontal channel),
  `guide_B/C/D` (vertical channel branches), `B/C/D` (destinations)
- **Routing topology**: spine-and-branch — Src travels right along `guide_spine`,
  then branches vertically through `guide_B`, `guide_C`, or `guide_D` to each
  destination via a short terminal wire
- **Buffer placement**: `place_buffers()` is called only on the *guide-channel*
  portion of each route, so every buffer cell is guaranteed to lie within a guide
  channel region
- **Visualization**: renders partitions, routed paths with directional arrows, and
  yellow buffer squares to `clock_routing_result.png`

```
Route lengths, channel lengths, and buffer counts:
  Src → Dest_B  total 700 units  channel 550 units  → 2 buffers @ 200, 400
  Src → Dest_C  total 950 units  channel 800 units  → 3 buffers @ 200, 400, 600
  Src → Dest_D  total 1200 units channel 1050 units → 5 buffers @ 200, 400, 600, 800, 1000
```

## Running

```bash
pip install -r requirements.txt
python clock_routing.py        # prints report + saves clock_routing_result.png
python -m pytest test_clock_routing.py -v  # 31 unit tests
```

## Tests (`test_clock_routing.py`)

31 unit tests covering: buffer interval correctness, no buffer at final waypoint,
multi-segment spacing, floorplan partition presence, `is_guide_channel` flag,
route topology (Src → guide_spine → guide_X → Dest), and the key invariant that
**every buffer cell lies within a guide channel region**.
