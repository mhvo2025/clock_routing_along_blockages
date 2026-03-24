#!/usr/bin/env tclsh
# test_clock_routing.tcl
#
# Basic test suite for clock_routing.tcl
# Run with:  tclsh test_clock_routing.tcl

source [file join [file dirname [info script]] clock_routing.tcl]

# ---------------------------------------------------------------------------
# Minimal test harness
# ---------------------------------------------------------------------------
set ::test_count  0
set ::fail_count  0

proc assert_equal {description actual expected} {
    incr ::test_count
    if {$actual eq $expected} {
        puts "  PASS: $description"
    } else {
        incr ::fail_count
        puts "  FAIL: $description"
        puts "        expected: $expected"
        puts "        actual  : $actual"
    }
}

proc assert_not_empty {description value} {
    incr ::test_count
    if {[llength $value] > 0} {
        puts "  PASS: $description"
    } else {
        incr ::fail_count
        puts "  FAIL: $description -- value was empty"
    }
}

proc assert_empty {description value} {
    incr ::test_count
    if {[llength $value] == 0} {
        puts "  PASS: $description"
    } else {
        incr ::fail_count
        puts "  FAIL: $description -- expected empty, got: $value"
    }
}

# ---------------------------------------------------------------------------
# Test 1 – init clears state
# ---------------------------------------------------------------------------
puts "\nTest 1: init clears state"
ClockRouter::init 10 10
assert_equal "blockages empty after init" $ClockRouter::blockages {}
assert_equal "partitions empty after init" $ClockRouter::partitions {}
assert_equal "source_id empty after init" $ClockRouter::source_id ""
assert_equal "dest_ids empty after init"  $ClockRouter::dest_ids  {}
assert_equal "grid_width set"  $ClockRouter::grid_width  10
assert_equal "grid_height set" $ClockRouter::grid_height 10

# ---------------------------------------------------------------------------
# Test 2 – add_blockage marks cells blocked
# ---------------------------------------------------------------------------
puts "\nTest 2: add_blockage marks cells"
ClockRouter::init 10 10
ClockRouter::add_blockage 2 2 4 4
assert_equal "cell inside blockage is blocked"   $ClockRouter::grid(3,3) 1
assert_equal "cell outside blockage is free"     $ClockRouter::grid(0,0) 0
assert_equal "corner of blockage is blocked"     $ClockRouter::grid(2,2) 1
assert_equal "cell just outside blockage is free" $ClockRouter::grid(5,5) 0

# ---------------------------------------------------------------------------
# Test 3 – BFS finds a direct path when no blockage
# ---------------------------------------------------------------------------
puts "\nTest 3: BFS – direct path"
ClockRouter::init 10 10
set path [ClockRouter::_bfs 0 0 3 0]
assert_not_empty "path found" $path
assert_equal "path starts at origin"      [lindex $path 0] {0 0}
assert_equal "path ends at destination"   [lindex $path end] {3 0}
assert_equal "path length along x-axis"  [llength $path] 4

# ---------------------------------------------------------------------------
# Test 4 – BFS routes around a blockage
# ---------------------------------------------------------------------------
puts "\nTest 4: BFS – route around blockage"
ClockRouter::init 10 10
# Vertical wall at x=5, y=0..8 (leave y=9 open as passage)
ClockRouter::add_blockage 5 0 5 8
set path [ClockRouter::_bfs 0 5 9 5]
assert_not_empty "path found around blockage" $path
assert_equal "path starts at (0,5)"  [lindex $path 0] {0 5}
assert_equal "path ends at (9,5)"    [lindex $path end] {9 5}
# Verify no step lies on the blocked column (x=5, y=0..8)
set passes_through_blockage 0
foreach pt $path {
    lassign $pt px py
    if {$px == 5 && $py >= 0 && $py <= 8} {
        set passes_through_blockage 1
    }
}
assert_equal "path does not cross blockage" $passes_through_blockage 0

# ---------------------------------------------------------------------------
# Test 5 – BFS returns empty list when path is impossible
# ---------------------------------------------------------------------------
puts "\nTest 5: BFS – impossible path"
ClockRouter::init 6 6
# Completely enclose origin with blockages
ClockRouter::add_blockage 1 0 1 5   ;# right wall
ClockRouter::add_blockage 0 1 0 5   ;# bottom wall (origin is at 0,0)
set path [ClockRouter::_bfs 0 0 5 5]
assert_empty "no path when source is enclosed" $path

# ---------------------------------------------------------------------------
# Test 6 – Full routing with two destinations
# ---------------------------------------------------------------------------
puts "\nTest 6: full route – two destinations"
ClockRouter::init 15 10
ClockRouter::add_blockage 4 0 4 7   ;# vertical blockage

ClockRouter::add_partition "S"  1 5
ClockRouter::add_partition "D1" 7 1
ClockRouter::add_partition "D2" 7 8

ClockRouter::set_source      "S"
ClockRouter::add_destination "D1"
ClockRouter::add_destination "D2"
ClockRouter::route

assert_equal "two route segments produced" [llength $ClockRouter::routes] 2

# Every segment must have a non-empty path
foreach seg $ClockRouter::routes {
    lassign $seg from to path
    assert_not_empty "segment $from->$to has a path" $path
    assert_equal "segment $from->$to starts at $from" \
        [lindex $path 0] [ClockRouter::_get_partition_coords $from]
    assert_equal "segment $from->$to ends at $to" \
        [lindex $path end] [ClockRouter::_get_partition_coords $to]
}

# ---------------------------------------------------------------------------
# Test 7 – Demo runs without error
# ---------------------------------------------------------------------------
puts "\nTest 7: demo runs without error"
incr ::test_count
if {[catch {ClockRouter::run_demo} err]} {
    incr ::fail_count
    puts "  FAIL: demo threw an error: $err"
} else {
    puts "  PASS: demo completed successfully"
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
