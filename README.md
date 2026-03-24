# clock_routing_along_blockages

Route a clock signal from a source partition to multiple destination partitions
through the channels that exist between placement blockages.

## Files

| File | Description |
|------|-------------|
| `clock_routing.tcl` | Core implementation – grid model, BFS pathfinder, clock-tree builder, ASCII visualiser |
| `test_clock_routing.tcl` | Self-contained test suite |

## Requirements

* Tcl 8.5 or newer (standard `tclsh`)

## Quick start

```tcl
# Run the built-in demo
tclsh clock_routing.tcl

# Run the test suite
tclsh test_clock_routing.tcl
```

## API

```tcl
source clock_routing.tcl

# 1. Initialise a grid (width x height, in routing units)
ClockRouter::init 20 14

# 2. Define rectangular blockages {x1 y1 x2 y2}
ClockRouter::add_blockage 4 0 9 5
ClockRouter::add_blockage 13 2 17 8

# 3. Register partitions with their centre-cell coordinates
ClockRouter::add_partition "SRC"   1  1
ClockRouter::add_partition "DEST1" 6  11
ClockRouter::add_partition "DEST2" 15 11

# 4. Set source and destinations
ClockRouter::set_source      "SRC"
ClockRouter::add_destination "DEST1"
ClockRouter::add_destination "DEST2"

# 5. Run the router
ClockRouter::route

# 6. View results
ClockRouter::report    ;# text summary
ClockRouter::ascii_map ;# ASCII-art layout
```

### Procedures

| Procedure | Arguments | Description |
|-----------|-----------|-------------|
| `ClockRouter::init` | `width height` | Reset state and create an empty routing grid |
| `ClockRouter::add_blockage` | `x1 y1 x2 y2` | Add a rectangular placement blockage |
| `ClockRouter::add_partition` | `id cx cy` | Register a partition with its centre cell |
| `ClockRouter::set_source` | `id` | Designate the clock-source partition |
| `ClockRouter::add_destination` | `id` | Add a clock-sink partition |
| `ClockRouter::route` | *(none)* | Build the clock tree using BFS through free channels |
| `ClockRouter::report` | *(none)* | Print a textual routing report |
| `ClockRouter::ascii_map` | *(none)* | Render the layout and routes as ASCII art |

## Algorithm

1. **Grid representation** – the floorplan is modelled as a 2-D grid;
   every cell covered by a blockage rectangle is marked as blocked.
2. **BFS pathfinding (Lee's algorithm)** – for each routing segment the
   shortest unblocked path between two points is found by breadth-first
   search, naturally navigating through the channels between blockages.
3. **Greedy clock-tree construction** – starting from the source, the
   algorithm repeatedly connects the nearest unconnected destination to
   the closest node already in the clock tree, producing a compact
   spanning tree.

## Demo output

```
....######..........
.S..######..........
.+..######...#####..
.+..######...#####..
.+..######...#####..
.+..######...#####..
.+...........#####..
.+...........#####..
.+...........#####..
.+..................
.+..................
.+++++D++++++++D....
...............++D..
....................

Legend: S=source  D=destination  #=blockage  +=routed wire  .=free
```
