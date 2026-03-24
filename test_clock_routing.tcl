#!/usr/bin/env tclsh
# test_clock_routing.tcl
#
# Unit tests for clock_routing.tcl
# Run with:  tclsh test_clock_routing.tcl

source [file join [file dirname [info script]] clock_routing.tcl]

# ---------------------------------------------------------------------------
# Minimal test harness
# ---------------------------------------------------------------------------
set ::test_count 0
set ::fail_count 0

proc assert_equal {description actual expected} {
    incr ::test_count
    # Use expr to compare numeric values (with tolerance for floats)
    if {$actual eq $expected} {
        puts "  PASS: $description"
    } else {
        incr ::fail_count
        puts "  FAIL: $description"
        puts "        expected: $expected"
        puts "        actual  : $actual"
    }
}

proc assert_true {description expr_result} {
    incr ::test_count
    if {$expr_result} {
        puts "  PASS: $description"
    } else {
        incr ::fail_count
        puts "  FAIL: $description -- condition was false"
    }
}

proc assert_near {description actual expected {tol 1e-6}} {
    incr ::test_count
    if {[expr {abs($actual - $expected) <= $tol}]} {
        puts "  PASS: $description"
    } else {
        incr ::fail_count
        puts "  FAIL: $description"
        puts "        expected: $expected"
        puts "        actual  : $actual"
    }
}

# ---------------------------------------------------------------------------
# Test 1 – place_buffers: straight line with two buffers
# ---------------------------------------------------------------------------
puts "\nTest 1: place_buffers – straight line two buffers"
set waypoints [list {0.0 0.0} {600.0 0.0}]
set buffers [place_buffers $waypoints test]
assert_equal "two buffers on 600-unit path" [llength $buffers] 2
assert_near  "first buffer x=200"  [dict get [lindex $buffers 0] x] 200.0
assert_near  "first buffer y=0"    [dict get [lindex $buffers 0] y] 0.0
assert_near  "second buffer x=400" [dict get [lindex $buffers 1] x] 400.0
assert_near  "second buffer y=0"   [dict get [lindex $buffers 1] y] 0.0

# ---------------------------------------------------------------------------
# Test 2 – place_buffers: path shorter than one interval
# ---------------------------------------------------------------------------
puts "\nTest 2: place_buffers – no buffer on short path"
set waypoints [list {0.0 0.0} {150.0 0.0}]
set buffers [place_buffers $waypoints test]
assert_equal "no buffers on 150-unit path" [llength $buffers] 0

# ---------------------------------------------------------------------------
# Test 3 – place_buffers: buffer not placed at destination
# ---------------------------------------------------------------------------
puts "\nTest 3: place_buffers – no buffer at destination"
# Total length = 400 -> buffer at 200, not at 400 (destination)
set waypoints [list {0.0 0.0} {400.0 0.0}]
set buffers [place_buffers $waypoints test]
assert_equal "exactly one buffer on 400-unit path" [llength $buffers] 1
assert_near  "buffer at x=200, not at destination" \
    [dict get [lindex $buffers 0] x] 200.0

# ---------------------------------------------------------------------------
# Test 4 – place_buffers: L-shaped route
# ---------------------------------------------------------------------------
puts "\nTest 4: place_buffers – L-shaped route"
# 100 horiz + 300 vert = 400 total -> 1 buffer at cumulative 200
# Buffer is on the vertical segment: x=100, y=100
set waypoints [list {0.0 0.0} {100.0 0.0} {100.0 300.0}]
set buffers [place_buffers $waypoints test]
assert_equal "one buffer on L-shaped 400-unit path" [llength $buffers] 1
assert_near  "L-shaped buffer x=100" [dict get [lindex $buffers 0] x] 100.0
assert_near  "L-shaped buffer y=100" [dict get [lindex $buffers 0] y] 100.0

# ---------------------------------------------------------------------------
# Test 5 – place_buffers: buffer names are unique
# ---------------------------------------------------------------------------
puts "\nTest 5: place_buffers – unique buffer names"
set waypoints [list {0.0 0.0} {1000.0 0.0}]
set buffers [place_buffers $waypoints routeX]
set names {}
foreach buf $buffers { lappend names [dict get $buf name] }
set unique_names [lsort -unique $names]
assert_equal "all buffer names unique" [llength $names] [llength $unique_names]

# ---------------------------------------------------------------------------
# Test 6 – place_buffers: all cells have type=buffer
# ---------------------------------------------------------------------------
puts "\nTest 6: place_buffers – cell type is buffer"
set waypoints [list {0.0 0.0} {500.0 0.0}]
set buffers [place_buffers $waypoints r]
set all_buffer 1
foreach buf $buffers {
    if {[dict get $buf type] ne "buffer"} { set all_buffer 0 }
}
assert_true "all cells have type buffer" $all_buffer

# ---------------------------------------------------------------------------
# Test 7 – place_buffers: custom interval
# ---------------------------------------------------------------------------
puts "\nTest 7: place_buffers – custom interval"
set waypoints [list {0.0 0.0} {500.0 0.0}]
set buffers [place_buffers $waypoints r 100.0]
assert_equal "4 buffers with interval 100 on 500-unit path" [llength $buffers] 4
assert_near  "first buffer at x=100"  [dict get [lindex $buffers 0] x] 100.0
assert_near  "last buffer at x=400"   [dict get [lindex $buffers 3] x] 400.0

# ---------------------------------------------------------------------------
# Test 8 – place_buffers: zero-length segment skipped
# ---------------------------------------------------------------------------
puts "\nTest 8: place_buffers – zero-length segment skipped"
set waypoints [list {0.0 0.0} {0.0 0.0} {400.0 0.0}]
set buffers [place_buffers $waypoints r]
assert_equal "one buffer after skipping zero-length segment" [llength $buffers] 1
assert_near  "buffer at x=200 after zero-length skip" \
    [dict get [lindex $buffers 0] x] 200.0

# ---------------------------------------------------------------------------
# Test 9 – place_buffers: multi-segment spacing at exact multiples
# ---------------------------------------------------------------------------
puts "\nTest 9: place_buffers – multi-segment exact cumulative spacing"
# Three segments of 300 units each, total = 900 -> 4 buffers at 200,400,600,800
set waypoints [list {0.0 0.0} {300.0 0.0} {300.0 300.0} {600.0 300.0}]
set buffers [place_buffers $waypoints r]
assert_equal "4 buffers on 900-unit 3-segment path" [llength $buffers] 4

proc path_dist_to_pt {wps px py} {
    set cumul 0.0
    set n [llength $wps]
    for {set i 1} {$i < $n} {incr i} {
        lassign [lindex $wps [expr {$i-1}]] ax ay
        lassign [lindex $wps $i]            bx by
        set seg [hypot2 $ax $ay $bx $by]
        set d   [hypot2 $ax $ay $px $py]
        if {$d <= $seg + 1e-9} {
            set cross [expr {abs(($bx-$ax)*($py-$ay) - ($by-$ay)*($px-$ax))}]
            if {$cross < [expr {1e-6 * max($seg,1.0)}]} {
                return [expr {$cumul + $d}]
            }
        }
        set cumul [expr {$cumul + $seg}]
    }
    return $cumul
}

global BUFFER_INTERVAL
for {set i 0} {$i < [llength $buffers]} {incr i} {
    set buf  [lindex $buffers $i]
    set dist [path_dist_to_pt $waypoints [dict get $buf x] [dict get $buf y]]
    set exp  [expr {($i + 1) * $BUFFER_INTERVAL}]
    assert_near "buffer $i at cumulative dist $exp" $dist $exp 1e-6
}

# ---------------------------------------------------------------------------
# Test 10 – build_floorplan: all partitions present
# ---------------------------------------------------------------------------
puts "\nTest 10: build_floorplan – all partitions present"
set parts [build_floorplan]
foreach name {A blkg_spine blkg_B blkg_C blkg_D B C D} {
    assert_true "partition $name present" [dict exists $parts $name]
}

# ---------------------------------------------------------------------------
# Test 11 – build_floorplan: four blkg partitions
# ---------------------------------------------------------------------------
puts "\nTest 11: build_floorplan – four blkg partitions"
set parts [build_floorplan]
set blkg_count 0
dict for {name p} $parts {
    if {[string match blkg* $name]} { incr blkg_count }
}
assert_equal "four blkg partitions" $blkg_count 4

# ---------------------------------------------------------------------------
# Test 12 – build_cells: all cells present
# ---------------------------------------------------------------------------
puts "\nTest 12: build_cells – all cells present"
set cells [build_cells]
foreach name {Src Dest_B Dest_C Dest_D} {
    assert_true "cell $name present" [dict exists $cells $name]
}

# ---------------------------------------------------------------------------
# Test 13 – build_cells: Src cell inside partition A
# ---------------------------------------------------------------------------
puts "\nTest 13: Src cell inside partition A"
set parts [build_floorplan]
set cells [build_cells]
set src [dict get $cells Src]
set a   [dict get $parts A]
assert_true "Src x in partition A" [expr {
    [dict get $src x] >= [dict get $a x] &&
    [dict get $src x] <= [partition_right $a]
}]
assert_true "Src y in partition A" [expr {
    [dict get $src y] >= [dict get $a y] &&
    [dict get $src y] <= [partition_top $a]
}]

# ---------------------------------------------------------------------------
# Test 14 – build_cells: Dest cells inside their respective partitions
# ---------------------------------------------------------------------------
puts "\nTest 14: Dest cells inside their partitions"
set parts [build_floorplan]
set cells [build_cells]
foreach label {B C D} {
    set dest [dict get $cells "Dest_${label}"]
    set part [dict get $parts $label]
    assert_true "Dest_${label} x in partition ${label}" [expr {
        [dict get $dest x] >= [dict get $part x] &&
        [dict get $dest x] <= [partition_right $part]
    }]
    assert_true "Dest_${label} y in partition ${label}" [expr {
        [dict get $dest y] >= [dict get $part y] &&
        [dict get $dest y] <= [partition_top $part]
    }]
}

# ---------------------------------------------------------------------------
# Test 15 – compute_routes: three routes produced
# ---------------------------------------------------------------------------
puts "\nTest 15: compute_routes – three routes"
set parts  [build_floorplan]
set cells  [build_cells]
set routes [compute_routes $parts $cells]
assert_equal "three routes produced" [llength $routes] 3

# ---------------------------------------------------------------------------
# Test 16 – compute_routes: routes to all three destinations
# ---------------------------------------------------------------------------
puts "\nTest 16: compute_routes – routes to B, C, D"
set dest_names {}
foreach r $routes { lappend dest_names [dict get $r dest_name] }
set dest_names [lsort $dest_names]
assert_equal "destinations are B C D" $dest_names {B C D}

# ---------------------------------------------------------------------------
# Test 17 – compute_routes: each route starts at Src
# ---------------------------------------------------------------------------
puts "\nTest 17: compute_routes – each route starts at Src"
set src [dict get $cells Src]
foreach r $routes {
    lassign [lindex [dict get $r waypoints] 0] fx fy
    assert_near "route to [dict get $r dest_name] starts at Src x" $fx [dict get $src x]
    assert_near "route to [dict get $r dest_name] starts at Src y" $fy [dict get $src y]
}

# ---------------------------------------------------------------------------
# Test 18 – compute_routes: each route ends at its Dest cell
# ---------------------------------------------------------------------------
puts "\nTest 18: compute_routes – each route ends at its Dest"
foreach r $routes {
    set dn   [dict get $r dest_name]
    set dest [dict get $cells "Dest_${dn}"]
    lassign [lindex [dict get $r waypoints] end] lx ly
    assert_near "route to $dn ends at Dest x" $lx [dict get $dest x]
    assert_near "route to $dn ends at Dest y" $ly [dict get $dest y]
}

# ---------------------------------------------------------------------------
# Test 19 – compute_routes: each route has at least one buffer
# ---------------------------------------------------------------------------
puts "\nTest 19: compute_routes – each route has buffers"
foreach r $routes {
    assert_true "route to [dict get $r dest_name] has buffers" \
        [expr {[llength [dict get $r buffers]] > 0}]
}

# ---------------------------------------------------------------------------
# Test 20 – compute_routes: routes pass through blkg_spine
# ---------------------------------------------------------------------------
puts "\nTest 20: compute_routes – routes pass through blkg_spine"
set spine [dict get $parts blkg_spine]
foreach r $routes {
    set inside 0
    foreach pt [dict get $r waypoints] {
        lassign $pt wx wy
        if {$wx >= [dict get $spine x] && $wx <= [partition_right $spine] &&
            $wy >= [dict get $spine y] && $wy <= [partition_top  $spine]} {
            set inside 1
        }
    }
    assert_true "route to [dict get $r dest_name] passes through blkg_spine" $inside
}

# ---------------------------------------------------------------------------
# Test 21 – compute_routes: routes pass through their vertical blkg channel
# ---------------------------------------------------------------------------
puts "\nTest 21: compute_routes – routes pass through vertical blkg"
foreach r $routes {
    set dn   [dict get $r dest_name]
    set blkg [dict get $parts "blkg_${dn}"]
    set inside 0
    foreach pt [dict get $r waypoints] {
        lassign $pt wx wy
        if {$wx >= [dict get $blkg x] && $wx <= [partition_right $blkg] &&
            $wy >= [dict get $blkg y] && $wy <= [partition_top  $blkg]} {
            set inside 1
        }
    }
    assert_true "route to $dn passes through blkg_$dn" $inside
}

# ---------------------------------------------------------------------------
# Test 22 – compute_routes: consecutive buffer distance <= BUFFER_INTERVAL
# ---------------------------------------------------------------------------
puts "\nTest 22: compute_routes – buffer spacing <= interval"
global BUFFER_INTERVAL
foreach r $routes {
    set src [dict get $cells Src]
    set prev_x [dict get $src x]
    set prev_y [dict get $src y]
    foreach buf [dict get $r buffers] {
        set bx   [dict get $buf x]
        set by   [dict get $buf y]
        set dist [hypot2 $prev_x $prev_y $bx $by]
        assert_true "buffer spacing <= $BUFFER_INTERVAL on route to [dict get $r dest_name]" \
            [expr {$dist <= $BUFFER_INTERVAL + 1e-6}]
        set prev_x $bx
        set prev_y $by
    }
}

# ---------------------------------------------------------------------------
# Test 23 – main runs without error
# ---------------------------------------------------------------------------
puts "\nTest 23: main runs without error"
incr ::test_count
if {[catch {main} err]} {
    incr ::fail_count
    puts "  FAIL: main threw an error: $err"
} else {
    puts "  PASS: main completed successfully"
}

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
puts ""
puts "Results: [expr {$::test_count - $::fail_count}]/$::test_count tests passed"
if {$::fail_count > 0} {
    puts "FAILED ($::fail_count failures)"
    exit 1
} else {
    puts "ALL TESTS PASSED"
}
