#!/usr/bin/env python3
"""
Clock routing: Src cell in partition A → Dest cells in partitions B, C, D
through channel blockage partitions (blkg_spine, blkg_B, blkg_C, blkg_D).

Buffer cells are inserted every BUFFER_INTERVAL (200) distance units along
each routed path.

Layout overview (not to scale)
───────────────────────────────
      Partition B   Partition C   Partition D
         (Dest_B)     (Dest_C)     (Dest_D)
            ▲            ▲            ▲
         blkg_B       blkg_C       blkg_D   ← vertical channel blockages
            │            │            │
  ══════════╪════════════╪════════════╪══════  blkg_spine (horizontal)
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
    the source).  A buffer is never placed exactly at the final destination.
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
        # the end of this segment (strict < avoids placing at the destination).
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
    """Return all partitions in the design."""
    return {
        # Source partition
        "A": Partition("A", 0, 300, 200, 400, "#ADD8E6"),
        # Horizontal spine channel blockage
        "blkg_spine": Partition("blkg_spine", 200, 450, 900, 100, "#FFE066"),
        # Vertical channel blockages leading to each destination
        "blkg_B": Partition("blkg_B", 350, 550, 100, 200, "#FFE066"),
        "blkg_C": Partition("blkg_C", 600, 550, 100, 200, "#FFE066"),
        "blkg_D": Partition("blkg_D", 850, 550, 100, 200, "#FFE066"),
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

    Each path follows:
      Src  ──► blkg_spine (horizontal)  ──► blkg_X (vertical)  ──► Dest X
    """
    src = cells["Src"]
    spine = partitions["blkg_spine"]
    spine_y = spine.cy  # y-centre of the horizontal spine

    dest_configs = [
        ("B", "blkg_B", cells["Dest_B"]),
        ("C", "blkg_C", cells["Dest_C"]),
        ("D", "blkg_D", cells["Dest_D"]),
    ]

    routes: List[ClockRoute] = []
    for dest_name, blkg_name, dest_cell in dest_configs:
        blkg_v = partitions[blkg_name]
        branch_x = blkg_v.cx  # x-centre of the vertical channel blockage

        waypoints: List[Tuple[float, float]] = [
            (src.x, src.y),            # start at Src
            (spine.x, src.y),          # move right to spine left edge
            (spine.x, spine_y),        # move to spine centre-line
            (branch_x, spine_y),       # travel along spine to branch x
            (branch_x, blkg_v.top),    # ascend through vertical blkg channel
            (dest_cell.x, dest_cell.y),  # arrive at Dest
        ]

        buffers = place_buffers(waypoints, dest_name)
        routes.append(ClockRoute(dest_name, waypoints, buffers))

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
    print(f"Buffer interval: {BUFFER_INTERVAL} units")
    print()
    for route in routes:
        dest = cells[f"Dest_{route.dest_name}"]
        print(f"Route : Src → {dest.name}")
        print(f"  Total length : {route.total_length():.1f} units")
        print(f"  Buffers      : {len(route.buffers)}")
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

    # --- buffer cells (yellow squares) ---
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
        f"Clock Routing: Src (A) → Dest B / C / D through blkg* channels\n"
        f"Buffer cells (■ yellow) every {BUFFER_INTERVAL:.0f} units",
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
