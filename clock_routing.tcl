#!/usr/bin/env tclsh
# clock_routing.tcl
#
# Route a clock signal from a source partition to multiple destination
# partitions through channels between placement blockages.
#
# Usage:
#   tclsh clock_routing.tcl
# or source this file inside an EDA tool's Tcl interpreter and call
# the ClockRouter procedures directly.

namespace eval ClockRouter {
    # blockages: list of {x1 y1 x2 y2} rectangles (inclusive, grid units)
    variable blockages {}

    # partitions: list of {id cx cy} where cx,cy is the centre grid cell
    variable partitions {}

    # source partition id
    variable source_id ""

    # destination partition ids (list)
    variable dest_ids {}

    # grid dimensions
    variable grid_width  0
    variable grid_height 0

    # grid array: grid(x,y) == 1 means the cell is blocked
    variable grid

    # routing result: list of {from_id to_id path}
    # where path is a list of {x y} waypoints
    variable routes {}
}

# ---------------------------------------------------------------------------
# init -- set up an empty grid of the given width x height
# ---------------------------------------------------------------------------
proc ClockRouter::init {width height} {
    variable grid_width
    variable grid_height
    variable grid
    variable blockages
    variable partitions
    variable source_id
    variable dest_ids
    variable routes

    set grid_width  $width
    set grid_height $height
    set blockages   {}
    set partitions  {}
    set source_id   ""
    set dest_ids    {}
    set routes      {}

    array unset grid
    for {set x 0} {$x < $width} {incr x} {
        for {set y 0} {$y < $height} {incr y} {
            set grid($x,$y) 0
        }
    }
}

# ---------------------------------------------------------------------------
# add_blockage -- register a rectangular blockage and mark its cells blocked
# ---------------------------------------------------------------------------
proc ClockRouter::add_blockage {x1 y1 x2 y2} {
    variable blockages
    variable grid
    variable grid_width
    variable grid_height

    # Normalise so x1 <= x2, y1 <= y2
    if {$x1 > $x2} { set tmp $x1; set x1 $x2; set x2 $tmp }
    if {$y1 > $y2} { set tmp $y1; set y1 $y2; set y2 $tmp }

    lappend blockages [list $x1 $y1 $x2 $y2]

    # Mark every grid cell that falls inside the blockage as blocked
    for {set x $x1} {$x <= $x2} {incr x} {
        for {set y $y1} {$y <= $y2} {incr y} {
            if {$x >= 0 && $x < $grid_width && $y >= 0 && $y < $grid_height} {
                set grid($x,$y) 1
            }
        }
    }
}

# ---------------------------------------------------------------------------
# add_partition -- register a partition with its centre cell coordinates
# ---------------------------------------------------------------------------
proc ClockRouter::add_partition {id cx cy} {
    variable partitions
    lappend partitions [list $id $cx $cy]
}

# ---------------------------------------------------------------------------
# set_source -- designate which partition drives the clock
# ---------------------------------------------------------------------------
proc ClockRouter::set_source {id} {
    variable source_id
    set source_id $id
}

# ---------------------------------------------------------------------------
# add_destination -- add a partition that must receive the clock
# ---------------------------------------------------------------------------
proc ClockRouter::add_destination {id} {
    variable dest_ids
    lappend dest_ids $id
}

# ---------------------------------------------------------------------------
# _get_partition_coords -- return {cx cy} for a given partition id
# ---------------------------------------------------------------------------
proc ClockRouter::_get_partition_coords {id} {
    variable partitions
    foreach p $partitions {
        lassign $p pid cx cy
        if {$pid eq $id} {
            return [list $cx $cy]
        }
    }
    error "Partition '$id' not found"
}

# ---------------------------------------------------------------------------
# _bfs -- Lee's algorithm: find shortest path on the grid from (sx,sy) to
#         (dx,dy) avoiding blocked cells.  Returns a list of {x y} steps,
#         or an empty list if no path exists.
# ---------------------------------------------------------------------------
proc ClockRouter::_bfs {sx sy dx dy} {
    variable grid
    variable grid_width
    variable grid_height

    if {$sx == $dx && $sy == $dy} {
        return [list [list $sx $sy]]
    }

    # Each queue entry: {x y parent_key}
    # We store the predecessor in a separate array to reconstruct the path.
    array set visited  {}
    array set parent   {}

    set visited($sx,$sy) 1
    set parent($sx,$sy) ""
    set queue [list [list $sx $sy]]

    set directions {{0 1} {0 -1} {1 0} {-1 0}}
    set found 0

    while {[llength $queue] > 0} {
        set current [lindex $queue 0]
        set queue   [lrange $queue 1 end]
        lassign $current cx cy

        foreach dir $directions {
            lassign $dir ddx ddy
            set nx [expr {$cx + $ddx}]
            set ny [expr {$cy + $ddy}]

            # Bounds check
            if {$nx < 0 || $nx >= $grid_width || $ny < 0 || $ny >= $grid_height} {
                continue
            }
            if {[info exists visited($nx,$ny)]} continue
            if {$grid($nx,$ny) == 1}             continue

            set visited($nx,$ny) 1
            set parent($nx,$ny) "$cx,$cy"

            if {$nx == $dx && $ny == $dy} {
                set found 1
                break
            }
            lappend queue [list $nx $ny]
        }
        if {$found} break
    }

    if {!$found} { return {} }

    # Reconstruct path by walking parent links back from destination
    set path {}
    set key  "$dx,$dy"
    while {$key ne ""} {
        lassign [split $key ","] px py
        set path [linsert $path 0 [list $px $py]]
        set key  $parent($key)
    }
    return $path
}

# ---------------------------------------------------------------------------
# route -- build the clock tree.
#
# Strategy: use a greedy nearest-neighbour Steiner-like approach.
#   1. Start from the source partition.
#   2. Repeatedly connect the closest unconnected destination to the
#      nearest already-connected node on the current tree.
#   3. Use BFS to find the actual grid path for each segment.
#
# All computed paths are stored in the 'routes' variable.
# ---------------------------------------------------------------------------
proc ClockRouter::route {} {
    variable source_id
    variable dest_ids
    variable routes

    set routes {}

    if {$source_id eq ""} {
        error "No source partition defined. Call ClockRouter::set_source first."
    }
    if {[llength $dest_ids] == 0} {
        error "No destination partitions defined. Call ClockRouter::add_destination first."
    }

    # The set of nodes already in the clock tree (partition ids)
    set tree_nodes [list $source_id]

    # Keep routing until every destination is connected
    set remaining $dest_ids

    while {[llength $remaining] > 0} {
        set best_dist    -1
        set best_dest    ""
        set best_from    ""
        set best_path    {}

        # Find the (tree_node, dest) pair with the shortest BFS path
        foreach tree_node $tree_nodes {
            lassign [_get_partition_coords $tree_node] tx ty

            foreach dest $remaining {
                lassign [_get_partition_coords $dest] dx dy
                set path [_bfs $tx $ty $dx $dy]

                if {[llength $path] == 0} continue

                set dist [llength $path]
                if {$best_dist < 0 || $dist < $best_dist} {
                    set best_dist $dist
                    set best_dest $dest
                    set best_from $tree_node
                    set best_path $path
                }
            }
        }

        if {$best_dest eq ""} {
            puts "WARNING: No path found to one or more destinations: $remaining"
            break
        }

        lappend routes [list $best_from $best_dest $best_path]
        lappend tree_nodes $best_dest
        set remaining [lsearch -inline -all -not -exact $remaining $best_dest]
    }
}

# ---------------------------------------------------------------------------
# report -- print a human-readable summary of the routing result
# ---------------------------------------------------------------------------
proc ClockRouter::report {} {
    variable source_id
    variable dest_ids
    variable routes
    variable blockages
    variable partitions

    puts "================================================================"
    puts " Clock Routing Report"
    puts "================================================================"
    puts "Source    : $source_id"
    puts "Destinations: [join $dest_ids {, }]"
    puts "Blockages : [llength $blockages]"
    puts ""

    if {[llength $routes] == 0} {
        puts "No routes computed. Run ClockRouter::route first."
        return
    }

    set segment 1
    foreach r $routes {
        lassign $r from to path
        set hops [expr {[llength $path] - 1}]
        puts "Segment $segment: $from -> $to  (wire length: $hops)"
        puts "  Waypoints: [join $path { -> }]"
        incr segment
    }
    puts "================================================================"
}

# ---------------------------------------------------------------------------
# ascii_map -- render the grid, blockages, partitions, and routes as ASCII art
# ---------------------------------------------------------------------------
proc ClockRouter::ascii_map {} {
    variable grid_width
    variable grid_height
    variable grid
    variable partitions
    variable source_id
    variable routes

    # Build a character canvas
    for {set y 0} {$y < $grid_height} {incr y} {
        for {set x 0} {$x < $grid_width} {incr x} {
            if {$grid($x,$y) == 1} {
                set canvas($x,$y) "#"
            } else {
                set canvas($x,$y) "."
            }
        }
    }

    # Draw route paths
    foreach r $routes {
        lassign $r from to path
        foreach pt $path {
            lassign $pt px py
            if {$canvas($px,$py) ne "#"} {
                set canvas($px,$py) "+"
            }
        }
    }

    # Draw partition centres
    foreach p $partitions {
        lassign $p id cx cy
        if {$id eq $source_id} {
            set canvas($cx,$cy) "S"
        } else {
            set canvas($cx,$cy) "D"
        }
    }

    # Print (y=0 at top)
    puts ""
    for {set y 0} {$y < $grid_height} {incr y} {
        set row ""
        for {set x 0} {$x < $grid_width} {incr x} {
            append row $canvas($x,$y)
        }
        puts $row
    }
    puts ""
    puts "Legend: S=source  D=destination  #=blockage  +=routed wire  .=free"
}

# ===========================================================================
# Example / demo
# ===========================================================================
# Uncomment the block below (or call these procs from your own script) to run
# a standalone demonstration.
#
# Layout (20 x 14 grid):
#
#   +--------------------+
#   |  S                 |   Source at (1,1)
#   |    ######          |   Blockage A: cols 4-9,  rows 0-5
#   |    ######          |
#   |    ######   #####  |   Blockage B: cols 13-17, rows 2-8
#   |    ######   #####  |
#   |    ######   #####  |
#   |         channel    |
#   |    ######   #####  |
#   |    ######   #####  |
#   |             #####  |
#   |                    |
#   |      D        D    |   Dest1 at (6,11), Dest2 at (15,11)
#   |                 D  |   Dest3 at (17,12)
#   +--------------------+
#

proc ClockRouter::run_demo {} {
    ClockRouter::init 20 14

    # Blockage A (columns 4-9, rows 0-5)
    ClockRouter::add_blockage 4 0 9 5

    # Blockage B (columns 13-17, rows 2-8)
    ClockRouter::add_blockage 13 2 17 8

    # Partitions
    ClockRouter::add_partition "SRC"   1  1
    ClockRouter::add_partition "DEST1" 6  11
    ClockRouter::add_partition "DEST2" 15 11
    ClockRouter::add_partition "DEST3" 17 12

    ClockRouter::set_source "SRC"
    ClockRouter::add_destination "DEST1"
    ClockRouter::add_destination "DEST2"
    ClockRouter::add_destination "DEST3"

    ClockRouter::route
    ClockRouter::report
    ClockRouter::ascii_map
}

# Run demo when executed directly (not when sourced)
if {[info script] eq $argv0} {
    ClockRouter::run_demo
}
