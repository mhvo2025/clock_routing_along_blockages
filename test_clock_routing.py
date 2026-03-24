"""Unit tests for clock_routing.py."""

import math
import pytest

from clock_routing import (
    BUFFER_INTERVAL,
    Cell,
    ClockRoute,
    Partition,
    build_cells,
    build_floorplan,
    compute_routes,
    place_buffers,
)


# ---------------------------------------------------------------------------
# place_buffers
# ---------------------------------------------------------------------------


class TestPlaceBuffers:
    def test_straight_line_two_buffers(self):
        """600-unit horizontal path → 2 buffers at 200 and 400."""
        waypoints = [(0.0, 0.0), (600.0, 0.0)]
        buffers = place_buffers(waypoints, "test")
        assert len(buffers) == 2
        assert abs(buffers[0].x - 200) < 1e-9
        assert abs(buffers[0].y - 0) < 1e-9
        assert abs(buffers[1].x - 400) < 1e-9
        assert abs(buffers[1].y - 0) < 1e-9

    def test_no_buffer_short_path(self):
        """Path shorter than one interval → no buffers."""
        waypoints = [(0.0, 0.0), (150.0, 0.0)]
        buffers = place_buffers(waypoints, "test")
        assert buffers == []

    def test_buffer_not_placed_at_final_waypoint(self):
        """Buffer is never placed at the exact final waypoint."""
        # Total length = 400 → buffer at 200, not at 400 (final waypoint)
        waypoints = [(0.0, 0.0), (400.0, 0.0)]
        buffers = place_buffers(waypoints, "test")
        assert len(buffers) == 1
        assert abs(buffers[0].x - 200) < 1e-9

    def test_l_shaped_route(self):
        """L-shaped route: 100 horiz + 300 vert = 400 total → 1 buffer at 200."""
        waypoints = [(0.0, 0.0), (100.0, 0.0), (100.0, 300.0)]
        buffers = place_buffers(waypoints, "test")
        assert len(buffers) == 1
        assert abs(buffers[0].x - 100) < 1e-9
        assert abs(buffers[0].y - 100) < 1e-9

    def test_buffer_names_are_unique(self):
        """Each buffer on a route must have a unique name."""
        waypoints = [(0.0, 0.0), (1000.0, 0.0)]
        buffers = place_buffers(waypoints, "routeX")
        names = [b.name for b in buffers]
        assert len(names) == len(set(names))

    def test_buffer_type_is_buffer(self):
        """All returned cells must have cell_type == 'buffer'."""
        waypoints = [(0.0, 0.0), (500.0, 0.0)]
        buffers = place_buffers(waypoints, "r")
        assert all(b.cell_type == "buffer" for b in buffers)

    def test_custom_interval(self):
        """Custom interval is respected."""
        waypoints = [(0.0, 0.0), (500.0, 0.0)]
        buffers = place_buffers(waypoints, "r", interval=100.0)
        assert len(buffers) == 4  # at 100, 200, 300, 400
        xs = [b.x for b in buffers]
        assert abs(xs[0] - 100) < 1e-9
        assert abs(xs[3] - 400) < 1e-9

    def test_zero_length_segment_skipped(self):
        """Duplicate waypoints (zero-length segment) are skipped gracefully."""
        waypoints = [(0.0, 0.0), (0.0, 0.0), (400.0, 0.0)]
        buffers = place_buffers(waypoints, "r")
        assert len(buffers) == 1
        assert abs(buffers[0].x - 200) < 1e-9

    def test_buffer_spacing_multi_segment(self):
        """Buffers are placed at exactly n * BUFFER_INTERVAL cumulative path distance."""
        # Three segments of 300 units each, total = 900 → 4 buffers at 200, 400, 600, 800
        waypoints = [(0.0, 0.0), (300.0, 0.0), (300.0, 300.0), (600.0, 300.0)]
        buffers = place_buffers(waypoints, "r")
        assert len(buffers) == 4

        def path_dist_to_point(wps, pt):
            """Cumulative path distance to pt (which lies on one of the segments)."""
            cumul = 0.0
            for j in range(1, len(wps)):
                p0, p1 = wps[j - 1], wps[j]
                seg = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
                d = math.hypot(pt[0] - p0[0], pt[1] - p0[1])
                if d <= seg + 1e-9:
                    cross = abs(
                        (p1[0] - p0[0]) * (pt[1] - p0[1])
                        - (p1[1] - p0[1]) * (pt[0] - p0[0])
                    )
                    if cross < 1e-6 * max(seg, 1.0):
                        return cumul + d
                cumul += seg
            return cumul

        for i, buf in enumerate(buffers):
            dist = path_dist_to_point(waypoints, (buf.x, buf.y))
            expected = (i + 1) * BUFFER_INTERVAL
            assert abs(dist - expected) < 1e-6, (
                f"buffer {i} at cumulative dist {dist:.4f}, expected {expected}"
            )


# ---------------------------------------------------------------------------
# build_floorplan / build_cells
# ---------------------------------------------------------------------------


class TestFloorplan:
    def test_all_partitions_present(self):
        parts = build_floorplan()
        expected = {"A", "guide_spine", "guide_B", "guide_C", "guide_D", "B", "C", "D"}
        assert set(parts.keys()) == expected

    def test_guide_channel_partitions_named_correctly(self):
        parts = build_floorplan()
        guide_names = [n for n in parts if n.startswith("guide")]
        assert len(guide_names) == 4  # spine + B + C + D

    def test_guide_channel_flag_set_for_guide_partitions(self):
        """Partitions with 'guide' prefix must have is_guide_channel == True."""
        parts = build_floorplan()
        for name, part in parts.items():
            if name.startswith("guide"):
                assert part.is_guide_channel, f"{name} should be a guide channel"

    def test_non_guide_partitions_have_flag_false(self):
        """Non-guide partitions must have is_guide_channel == False."""
        parts = build_floorplan()
        for name, part in parts.items():
            if not name.startswith("guide"):
                assert not part.is_guide_channel, (
                    f"{name} should not be a guide channel"
                )

    def test_all_cells_present(self):
        cells = build_cells()
        assert "Src" in cells
        assert "Dest_B" in cells
        assert "Dest_C" in cells
        assert "Dest_D" in cells

    def test_src_cell_in_partition_a(self):
        parts = build_floorplan()
        cells = build_cells()
        src = cells["Src"]
        a = parts["A"]
        assert a.x <= src.x <= a.right
        assert a.y <= src.y <= a.top

    def test_dest_cells_in_correct_partitions(self):
        parts = build_floorplan()
        cells = build_cells()
        for dest_label in ("B", "C", "D"):
            dest = cells[f"Dest_{dest_label}"]
            part = parts[dest_label]
            assert part.x <= dest.x <= part.right, f"Dest_{dest_label} x out of range"
            assert part.y <= dest.y <= part.top, f"Dest_{dest_label} y out of range"


# ---------------------------------------------------------------------------
# compute_routes
# ---------------------------------------------------------------------------


class TestComputeRoutes:
    def setup_method(self):
        self.partitions = build_floorplan()
        self.cells = build_cells()
        self.routes = compute_routes(self.partitions, self.cells)

    def test_three_routes_produced(self):
        assert len(self.routes) == 3

    def test_routes_to_all_destinations(self):
        dest_names = {r.dest_name for r in self.routes}
        assert dest_names == {"B", "C", "D"}

    def test_each_route_starts_at_src(self):
        src = self.cells["Src"]
        for route in self.routes:
            first = route.waypoints[0]
            assert abs(first[0] - src.x) < 1e-9
            assert abs(first[1] - src.y) < 1e-9

    def test_each_route_ends_at_dest(self):
        for route in self.routes:
            dest = self.cells[f"Dest_{route.dest_name}"]
            last = route.waypoints[-1]
            assert abs(last[0] - dest.x) < 1e-9
            assert abs(last[1] - dest.y) < 1e-9

    def test_each_route_has_buffers(self):
        for route in self.routes:
            assert len(route.buffers) > 0, (
                f"Route to {route.dest_name} has no buffers"
            )

    def test_routes_pass_through_guide_spine(self):
        """Every route must have at least one waypoint inside guide_spine."""
        spine = self.partitions["guide_spine"]
        for route in self.routes:
            inside = any(
                spine.x <= wx <= spine.right and spine.y <= wy <= spine.top
                for wx, wy in route.waypoints
            )
            assert inside, (
                f"Route to {route.dest_name} does not pass through guide_spine"
            )

    def test_routes_pass_through_vertical_guide_channel(self):
        """Every route must have at least one waypoint inside its vertical guide channel."""
        for route in self.routes:
            guide = self.partitions[f"guide_{route.dest_name}"]
            inside = any(
                guide.x <= wx <= guide.right and guide.y <= wy <= guide.top
                for wx, wy in route.waypoints
            )
            assert inside, (
                f"Route to {route.dest_name} does not pass through guide_{route.dest_name}"
            )

    def test_buffers_placed_within_guide_channels(self):
        """All buffer cells must lie within a guide routing channel region."""
        guide_channels = [
            p for p in self.partitions.values() if p.is_guide_channel
        ]
        for route in self.routes:
            for buf in route.buffers:
                in_channel = any(
                    ch.x <= buf.x <= ch.right and ch.y <= buf.y <= ch.top
                    for ch in guide_channels
                )
                assert in_channel, (
                    f"Buffer {buf.name} at ({buf.x},{buf.y}) is not inside any "
                    f"guide routing channel"
                )

    def test_buffer_cell_type(self):
        """All buffer cells returned by compute_routes must have cell_type 'buffer'."""
        for route in self.routes:
            for buf in route.buffers:
                assert buf.cell_type == "buffer", (
                    f"{buf.name} has unexpected cell_type '{buf.cell_type}'"
                )

    def test_buffer_names_unique_per_route(self):
        """Buffer names within a single route must be unique."""
        for route in self.routes:
            names = [b.name for b in route.buffers]
            assert len(names) == len(set(names)), (
                f"Duplicate buffer names in route to {route.dest_name}"
            )

    def test_buffer_straight_line_distance_bounded(self):
        """Consecutive buffers on any route must be ≤ BUFFER_INTERVAL apart."""
        for route in self.routes:
            if not route.buffers:
                continue
            src = self.cells["Src"]
            prev = (src.x, src.y)
            for buf in route.buffers:
                dist = math.hypot(buf.x - prev[0], buf.y - prev[1])
                assert dist <= BUFFER_INTERVAL + 1e-6
                prev = (buf.x, buf.y)

    def test_route_b_buffer_count(self):
        """Route to B: channel length 550 units → 2 buffers at 200 and 400."""
        route_b = next(r for r in self.routes if r.dest_name == "B")
        assert len(route_b.buffers) == 2

    def test_route_c_buffer_count(self):
        """Route to C: channel length 800 units → 3 buffers at 200, 400, 600."""
        route_c = next(r for r in self.routes if r.dest_name == "C")
        assert len(route_c.buffers) == 3

    def test_route_d_buffer_count(self):
        """Route to D: channel length 1050 units → 5 buffers at 200, 400, 600, 800, 1000."""
        route_d = next(r for r in self.routes if r.dest_name == "D")
        assert len(route_d.buffers) == 5

    def test_route_total_lengths(self):
        """Total route lengths (channel + terminal) match expected values."""
        expected = {"B": 700.0, "C": 950.0, "D": 1200.0}
        for route in self.routes:
            assert abs(route.total_length() - expected[route.dest_name]) < 1e-6, (
                f"Route to {route.dest_name}: expected {expected[route.dest_name]}, "
                f"got {route.total_length():.4f}"
            )
