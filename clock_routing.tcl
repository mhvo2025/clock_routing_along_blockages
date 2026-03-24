#!/usr/bin/env tclsh
# clock_routing.tcl
#
# Route a clock signal from Src cell in partition A to Dest cells in
# partitions B, C, and D through channel blockage partitions (blkg_spine,
# blkg_B, blkg_C, blkg_D).
#
# Buffer cells are inserted every BUFFER_INTERVAL (200) distance units
# along each routed path.
#
# Layout overview (not to scale)
# ──────────────────────────────
#       Partition B   Partition C   Partition D
#          (Dest_B)     (Dest_C)     (Dest_D)
#             ▲            ▲            ▲
#          blkg_B       blkg_C       blkg_D   <- vertical channel blockages
#             │            │            │
#   ══════════╪════════════╪════════════╪══  blkg_spine (horizontal)
#             │
#   ┌──────┐  │  (entry point, route travels right along spine)
#   │  A   ├──┘
#   │ (Src)│
#   └──────┘
#
# Usage:
#   tclsh clock_routing.tcl

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
set BUFFER_INTERVAL 200.0

# ---------------------------------------------------------------------------
# Partition helpers
# Each partition is a dict with keys: name x y width height
# Derived properties are computed by helper procs.
# ---------------------------------------------------------------------------

proc partition_right {p} {
    return [expr {[dict get $p x] + [dict get $p width]}]
}

proc partition_top {p} {
    return [expr {[dict get $p y] + [dict get $p height]}]
}

proc partition_cx {p} {
    return [expr {[dict get $p x] + [dict get $p width] / 2.0}]
}

proc partition_cy {p} {
    return [expr {[dict get $p y] + [dict get $p height] / 2.0}]
}

# ---------------------------------------------------------------------------
# build_floorplan -- return a dict mapping partition name to partition dict
# ---------------------------------------------------------------------------
proc build_floorplan {} {
    set partitions [dict create]

    # Source partition
    dict set partitions A [dict create name A x 0 y 300 width 200 height 400]

    # Horizontal spine channel blockage
    dict set partitions blkg_spine [dict create name blkg_spine x 200 y 450 width 900 height 100]

    # Vertical channel blockages leading to each destination
    dict set partitions blkg_B [dict create name blkg_B x 350 y 550 width 100 height 200]
    dict set partitions blkg_C [dict create name blkg_C x 600 y 550 width 100 height 200]
    dict set partitions blkg_D [dict create name blkg_D x 850 y 550 width 100 height 200]

    # Destination partitions
    dict set partitions B [dict create name B x 250 y 750 width 300 height 300]
    dict set partitions C [dict create name C x 500 y 750 width 300 height 300]
    dict set partitions D [dict create name D x 750 y 750 width 300 height 300]

    return $partitions
}

# ---------------------------------------------------------------------------
# build_cells -- return a dict mapping cell name to cell dict
# Each cell dict has keys: name x y type  (type: src | dest)
# ---------------------------------------------------------------------------
proc build_cells {} {
    set cells [dict create]
    dict set cells Src    [dict create name Src    x 100 y 500 type src]
    dict set cells Dest_B [dict create name Dest_B x 400 y 900 type dest]
    dict set cells Dest_C [dict create name Dest_C x 650 y 900 type dest]
    dict set cells Dest_D [dict create name Dest_D x 900 y 900 type dest]
    return $cells
}

# ---------------------------------------------------------------------------
# hypot2 -- Euclidean distance between two points {x0 y0} and {x1 y1}
# ---------------------------------------------------------------------------
proc hypot2 {x0 y0 x1 y1} {
    set dx [expr {$x1 - $x0}]
    set dy [expr {$y1 - $y0}]
    return [expr {sqrt($dx*$dx + $dy*$dy)}]
}

# ---------------------------------------------------------------------------
# place_buffers -- walk the piecewise-linear waypoints list and insert a
# buffer cell every BUFFER_INTERVAL distance units (cumulative from the
# source).  A buffer is never placed at the final destination.
#
# waypoints : list of {x y} pairs
# route_name: string prefix for buffer cell names
# interval  : buffer spacing distance (default: $BUFFER_INTERVAL)
#
# Returns a list of buffer dicts (name x y type=buffer).
# ---------------------------------------------------------------------------
proc place_buffers {waypoints route_name {interval ""}} {
    global BUFFER_INTERVAL
    if {$interval eq ""} { set interval $BUFFER_INTERVAL }

    set buffers  {}
    set buf_idx  0
    set cumul    0.0
    set next_buf $interval

    set n [llength $waypoints]
    for {set i 1} {$i < $n} {incr i} {
        lassign [lindex $waypoints [expr {$i - 1}]] x0 y0
        lassign [lindex $waypoints $i]               x1 y1

        set dx      [expr {$x1 - $x0}]
        set dy      [expr {$y1 - $y0}]
        set seg_len [expr {sqrt($dx*$dx + $dy*$dy)}]
        if {$seg_len == 0.0} continue

        set ux      [expr {$dx / $seg_len}]
        set uy      [expr {$dy / $seg_len}]
        set seg_end [expr {$cumul + $seg_len}]

        # Place every buffer whose cumulative distance falls strictly before
        # seg_end (strict < avoids placing a buffer at the final destination).
        while {$next_buf < $seg_end} {
            set t  [expr {$next_buf - $cumul}]
            set bx [expr {$x0 + $ux * $t}]
            set by [expr {$y0 + $uy * $t}]
            incr buf_idx
            lappend buffers [dict create \
                name "buf_${route_name}_${buf_idx}" \
                x    $bx \
                y    $by \
                type buffer]
            set next_buf [expr {$next_buf + $interval}]
        }

        set cumul $seg_end
    }

    return $buffers
}

# ---------------------------------------------------------------------------
# route_length -- total Manhattan/Euclidean path length of a waypoints list
# ---------------------------------------------------------------------------
proc route_length {waypoints} {
    set total 0.0
    set n [llength $waypoints]
    for {set i 1} {$i < $n} {incr i} {
        lassign [lindex $waypoints [expr {$i - 1}]] x0 y0
        lassign [lindex $waypoints $i]               x1 y1
        set total [expr {$total + sqrt(($x1-$x0)*($x1-$x0) + ($y1-$y0)*($y1-$y0))}]
    }
    return $total
}

# ---------------------------------------------------------------------------
# compute_routes -- compute clock routes from Src (partition A) to each Dest.
#
# Each path follows:
#   Src -> blkg_spine left edge -> spine centre-y -> branch x ->
#          vertical blkg top -> Dest
#
# Returns a list of route dicts, each with keys:
#   dest_name  waypoints  buffers  (list)
# ---------------------------------------------------------------------------
proc compute_routes {partitions cells} {
    set src   [dict get $cells Src]
    set spine [dict get $partitions blkg_spine]

    set spine_x [dict get $spine x]
    set spine_y [partition_cy $spine]

    set src_x [dict get $src x]
    set src_y [dict get $src y]

    set configs [list \
        [list B blkg_B Dest_B] \
        [list C blkg_C Dest_C] \
        [list D blkg_D Dest_D] \
    ]

    set routes {}
    foreach cfg $configs {
        lassign $cfg dest_name blkg_name cell_name

        set blkg_v    [dict get $partitions $blkg_name]
        set branch_x  [partition_cx $blkg_v]
        set blkg_top  [partition_top $blkg_v]

        set dest_cell [dict get $cells $cell_name]
        set dest_x    [dict get $dest_cell x]
        set dest_y    [dict get $dest_cell y]

        set waypoints [list \
            [list $src_x    $src_y   ] \
            [list $spine_x  $src_y   ] \
            [list $spine_x  $spine_y ] \
            [list $branch_x $spine_y ] \
            [list $branch_x $blkg_top] \
            [list $dest_x   $dest_y  ] \
        ]

        set buffers [place_buffers $waypoints $dest_name]

        lappend routes [dict create \
            dest_name  $dest_name \
            waypoints  $waypoints \
            buffers    $buffers]
    }

    return $routes
}

# ---------------------------------------------------------------------------
# print_report -- print a human-readable routing summary to stdout
# ---------------------------------------------------------------------------
proc print_report {cells routes} {
    set src [dict get $cells Src]
    puts [string repeat "=" 60]
    puts "CLOCK ROUTING REPORT"
    puts [string repeat "=" 60]
    puts [format "Source         : %s  at (%.0f, %.0f)" \
              [dict get $src name] [dict get $src x] [dict get $src y]]
    global BUFFER_INTERVAL
    puts [format "Buffer interval: %.0f units" $BUFFER_INTERVAL]
    puts ""

    foreach route $routes {
        set dest_name [dict get $route dest_name]
        set dest      [dict get $cells "Dest_${dest_name}"]
        set length    [route_length [dict get $route waypoints]]
        set buffers   [dict get $route buffers]

        puts [format "Route : Src -> Dest_%s" $dest_name]
        puts [format "  Total length : %.1f units" $length]
        puts [format "  Buffers      : %d" [llength $buffers]]
        foreach buf $buffers {
            puts [format "    %-30s  (%7.1f, %7.1f)" \
                      [dict get $buf name] [dict get $buf x] [dict get $buf y]]
        }
        puts ""
    }
    puts [string repeat "=" 60]
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
proc main {} {
    set partitions [build_floorplan]
    set cells      [build_cells]
    set routes     [compute_routes $partitions $cells]
    print_report $cells $routes
}

# Run main when executed directly (not when sourced by tests)
if {[info script] eq $argv0} {
    main
}
