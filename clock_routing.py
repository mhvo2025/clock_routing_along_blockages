#!/usr/bin/env python3
"""
Clock routing: Src cell in partition A → Dest cells in partitions B, C, D
through guide routing channels (guide_spine, guide_B, guide_C, guide_D).

Guide routing channels are dedicated routing corridors where clock nets are
routed and buffer cells are placed.  Cells are placed and nets are routed
strictly within the guide channel regions.  A short terminal wire then
connects each channel exit directly to its destination cell.

Buffer cells are inserted every BUFFER_INTERVAL (200) distance units along
the channel segments of each routed path.

Layout overview (not to scale)
───────────────────────────────
      Partition B   Partition C   Partition D
         (Dest_B)     (Dest_C)     (Dest_D)
            ▲            ▲            ▲
         guide_B      guide_C      guide_D   ← vertical guide routing channels
            │            │            │
  ══════════╪════════════╪════════════╪══════  guide_spine (horizontal)
            │
  ┌──────┐  │  (entry point, route travels right along spine)
  │  A   ├──┘
  │ (Src)│
  └──────┘
"""

import math
import matplotlib

matplotlib.use("Agg")  # non-interactive backend
import matplotlib.pyplot as plt
import matplotlib.patches as mpatches
from dataclasses import dataclass, field
from typing import Dict, List, Tuple

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

BUFFER_INTERVAL: float = 200.0  # place a buffer cell every this many units


# ---------------------------------------------------------------------------
# Data classes
# ---------------------------------------------------------------------------


@dataclass
class Partition:
    """Rectangular partition in the floorplan."""

    name: str
    x: float  # left edge
    y: float  # bottom edge
    width: float
    height: float
    color: str = "#FFFFFF"
    is_guide_channel: bool = False  # True for guide routing channel partitions

    @property
    def cx(self) -> float:
        return self.x + self.width / 2

    @property
    def cy(self) -> float:
        return self.y + self.height / 2

    @property
    def right(self) -> float:
        return self.x + self.width

    @property
    def top(self) -> float:
        return self.y + self.height


@dataclass
class Cell:
    """A named cell (source, destination, or buffer) with a 2-D location."""

    name: str
    x: float
    y: float
    cell_type: str  # 'src' | 'dest' | 'buffer'


@dataclass
class ClockRoute:
    """A complete clock route from Src to one Dest cell."""

    dest_name: str
    waypoints: List[Tuple[float, float]] = field(default_factory=list)
    buffers: List[Cell] = field(default_factory=list)

    def total_length(self) -> float:
        total = 0.0
        for i in range(1, len(self.waypoints)):
            p0, p1 = self.waypoints[i - 1], self.waypoints[i]
            total += math.hypot(p1[0] - p0[0], p1[1] - p0[1])
        return total


# ---------------------------------------------------------------------------
# Buffer placement
# ---------------------------------------------------------------------------


def place_buffers(
    waypoints: List[Tuple[float, float]],
    route_name: str,
    interval: float = BUFFER_INTERVAL,
) -> List[Cell]:
    """Walk the piecewise-linear path defined by *waypoints* and insert a
    buffer cell every *interval* distance units (measured cumulatively from
    the start).  A buffer is never placed exactly at the final waypoint.

    Pass only the guide-channel portion of a route's waypoints so that
    buffer cells are placed strictly within the guide channel regions.
    """
    buffers: List[Cell] = []
    buf_idx = 0
    cumulative = 0.0
    next_buf = interval  # cumulative distance at which the next buffer goes

    for i in range(1, len(waypoints)):
        p0, p1 = waypoints[i - 1], waypoints[i]
        dx, dy = p1[0] - p0[0], p1[1] - p0[1]
        seg_len = math.hypot(dx, dy)
        if seg_len == 0:
            continue
        ux, uy = dx / seg_len, dy / seg_len
        seg_end = cumulative + seg_len

        # Place every buffer whose cumulative position falls strictly before
        # the end of this segment (strict < avoids placing at the final waypoint).
        while next_buf < seg_end:
            t = next_buf - cumulative
            bx = p0[0] + ux * t
            by = p0[1] + uy * t
            buf_idx += 1
            buffers.append(Cell(f"buf_{route_name}_{buf_idx}", bx, by, "buffer"))
            next_buf += interval

        cumulative = seg_end

    return buffers


# ---------------------------------------------------------------------------
# Floorplan & cell definitions
# ---------------------------------------------------------------------------


def build_floorplan() -> Dict[str, Partition]:
    """Return all partitions in the design.

    Guide routing channels (guide_spine, guide_B, guide_C, guide_D) are
    dedicated routing corridors where clock nets are routed and buffer cells
    are placed.  They are distinct from placement blockages: cells may be
    placed inside guide channels.
    """
    return {
        # Source partition
        "A": Partition("A", 0, 300, 200, 400, "#ADD8E6"),
        # Horizontal guide routing channel (spine)
        "guide_spine": Partition(
            "guide_spine", 200, 450, 900, 100, "#FFE066", is_guide_channel=True
        ),
        # Vertical guide routing channels leading to each destination
        "guide_B": Partition(
            "guide_B", 350, 550, 100, 200, "#FFE066", is_guide_channel=True
        ),
        "guide_C": Partition(
            "guide_C", 600, 550, 100, 200, "#FFE066", is_guide_channel=True
        ),
        "guide_D": Partition(
            "guide_D", 850, 550, 100, 200, "#FFE066", is_guide_channel=True
        ),
        # Destination partitions
        "B": Partition("B", 250, 750, 300, 300, "#90EE90"),
        "C": Partition("C", 500, 750, 300, 300, "#90EE90"),
        "D": Partition("D", 750, 750, 300, 300, "#90EE90"),
    }


def build_cells() -> Dict[str, Cell]:
    """Return source and destination cells."""
    return {
        "Src": Cell("Src", 100, 500, "src"),
        "Dest_B": Cell("Dest_B", 400, 900, "dest"),
        "Dest_C": Cell("Dest_C", 650, 900, "dest"),
        "Dest_D": Cell("Dest_D", 900, 900, "dest"),
    }


# ---------------------------------------------------------------------------
# Routing
# ---------------------------------------------------------------------------


def compute_routes(
    partitions: Dict[str, Partition],
    cells: Dict[str, Cell],
) -> List[ClockRoute]:
    """Compute clock routes from Src (partition A) to each Dest cell.

    Each path follows guide routing channels:
      Src  ──► guide_spine (horizontal channel)  ──► guide_X (vertical channel)
           ──► Dest X (short terminal wire, no buffers)

    Cells (buffers) are placed and nets are routed strictly within the guide
    channel regions.  The short terminal connection from the channel exit to
    each destination is outside the guide channel and receives no buffers.
    """
    src = cells["Src"]
    spine = partitions["guide_spine"]
    spine_y = spine.cy  # y-centre of the horizontal spine channel

    dest_configs = [
        ("B", "guide_B", cells["Dest_B"]),
        ("C", "guide_C", cells["Dest_C"]),
        ("D", "guide_D", cells["Dest_D"]),
    ]

    routes: List[ClockRoute] = []
    for dest_name, guide_name, dest_cell in dest_configs:
        guide_v = partitions[guide_name]
        branch_x = guide_v.cx  # x-centre of the vertical guide channel

        # Waypoints within guide routing channels.
        # Buffer cells are placed only along these channel segments.
        channel_waypoints: List[Tuple[float, float]] = [
            (src.x, src.y),           # start at Src
            (spine.x, spine_y),       # enter guide_spine at its left edge
            (branch_x, spine_y),      # travel along guide_spine to branch point
            (branch_x, guide_v.top),  # ascend through vertical guide channel
        ]

        # Short terminal connection from guide channel exit to destination.
        # No buffers are placed in this segment — it is outside the guide channel.
        terminal: List[Tuple[float, float]] = [
            (branch_x, guide_v.top),
            (dest_cell.x, dest_cell.y),
        ]

        # Place buffer cells only within the guide channel segments
        buffers = place_buffers(channel_waypoints, dest_name)

        # Full route: channel path + terminal connection (drop duplicate junction)
        all_waypoints = channel_waypoints + terminal[1:]

        routes.append(ClockRoute(dest_name, all_waypoints, buffers))

    return routes


# ---------------------------------------------------------------------------
# Reporting
# ---------------------------------------------------------------------------


def print_report(cells: Dict[str, Cell], routes: List[ClockRoute]) -> None:
    """Print a human-readable routing summary to stdout."""
    src = cells["Src"]
    print("=" * 60)
    print("CLOCK ROUTING REPORT")
    print("=" * 60)
    print(f"Source         : {src.name}  at ({src.x}, {src.y})")
    print(f"Buffer interval: {BUFFER_INTERVAL} units (within guide channels)")
    print()
    for route in routes:
        dest = cells[f"Dest_{route.dest_name}"]
        print(f"Route : Src → {dest.name}")
        print(f"  Total length : {route.total_length():.1f} units")
        print(f"  Buffers      : {len(route.buffers)} (all within guide channels)")
        for buf in route.buffers:
            print(f"    {buf.name:<30s}  ({buf.x:7.1f}, {buf.y:7.1f})")
        print()
    print("=" * 60)


# ---------------------------------------------------------------------------
# Visualisation
# ---------------------------------------------------------------------------

_ROUTE_COLORS = ["#E63946", "#8338EC", "#FB8500"]


def visualize(
    partitions: Dict[str, Partition],
    cells: Dict[str, Cell],
    routes: List[ClockRoute],
    output_file: str = "clock_routing_result.png",
) -> None:
    """Render the floorplan, routes and buffer placements to a PNG file."""
    fig, ax = plt.subplots(figsize=(14, 10))

    # --- partitions ---
    for part in partitions.values():
        rect = mpatches.FancyBboxPatch(
            (part.x, part.y),
            part.width,
            part.height,
            boxstyle="round,pad=2",
            linewidth=2,
            edgecolor="#333333",
            facecolor=part.color,
            alpha=0.7,
        )
        ax.add_patch(rect)
        ax.text(
            part.cx,
            part.cy,
            part.name,
            ha="center",
            va="center",
            fontsize=10,
            fontweight="bold",
            color="#111111",
        )

    # --- routes ---
    for idx, route in enumerate(routes):
        color = _ROUTE_COLORS[idx % len(_ROUTE_COLORS)]
        xs = [p[0] for p in route.waypoints]
        ys = [p[1] for p in route.waypoints]
        ax.plot(
            xs,
            ys,
            "-",
            color=color,
            linewidth=2.5,
            zorder=4,
            label=f"Route → Dest {route.dest_name}",
        )
        # arrowheads on each segment
        for i in range(1, len(route.waypoints)):
            p0, p1 = route.waypoints[i - 1], route.waypoints[i]
            if math.hypot(p1[0] - p0[0], p1[1] - p0[1]) > 5:
                ax.annotate(
                    "",
                    xy=p1,
                    xytext=p0,
                    arrowprops=dict(
                        arrowstyle="->", color=color, lw=1.5, mutation_scale=15
                    ),
                    zorder=5,
                )

    # --- buffer cells (yellow squares, placed within guide channels) ---
    for route in routes:
        for buf in route.buffers:
            ax.add_patch(
                mpatches.Rectangle(
                    (buf.x - 8, buf.y - 8),
                    16,
                    16,
                    linewidth=1.5,
                    edgecolor="#FF8C00",
                    facecolor="yellow",
                    zorder=6,
                )
            )

    # --- source / destination cells ---
    for cell in cells.values():
        if cell.cell_type == "src":
            marker, color, size = "D", "limegreen", 14
        else:
            marker, color, size = "s", "dodgerblue", 12
        ax.plot(
            cell.x,
            cell.y,
            marker=marker,
            markersize=size,
            color=color,
            markeredgecolor="black",
            markeredgewidth=1.5,
            zorder=7,
        )
        ax.text(
            cell.x,
            cell.y + 20,
            cell.name,
            ha="center",
            va="bottom",
            fontsize=9,
            fontweight="bold",
        )

    ax.legend(loc="upper left", fontsize=9)
    ax.set_xlim(-40, 1120)
    ax.set_ylim(240, 1100)
    ax.set_aspect("equal")
    ax.grid(True, linestyle="--", alpha=0.35)
    ax.set_xlabel("X (units)", fontsize=11)
    ax.set_ylabel("Y (units)", fontsize=11)
    ax.set_title(
        f"Clock Routing: Src (A) → Dest B / C / D through guide routing channels\n"
        f"Buffer cells (■ yellow) every {BUFFER_INTERVAL:.0f} units, placed within guide channels",
        fontsize=13,
    )
    plt.tight_layout()
    plt.savefig(output_file, dpi=120, bbox_inches="tight")
    plt.close()
    print(f"Visualization saved → {output_file}")


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------


def main() -> None:
    partitions = build_floorplan()
    cells = build_cells()
    routes = compute_routes(partitions, cells)
    print_report(cells, routes)
    visualize(partitions, cells, routes)


if __name__ == "__main__":
    main()
