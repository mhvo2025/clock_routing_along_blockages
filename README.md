# clock_routing_along_blockages

Route a clock signal from a **Src** cell in partition **A** to **Dest** cells in
partitions **B**, **C**, and **D** through channel blockage partitions (`blkg_spine`,
`blkg_B`, `blkg_C`, `blkg_D`).  Buffer cells are inserted automatically every
**200 units** along each routed path.

## Layout

```
      Partition B   Partition C   Partition D
         (Dest_B)     (Dest_C)     (Dest_D)
            ▲            ▲            ▲
         blkg_B       blkg_C       blkg_D    ← vertical channel blockages
            │            │            │
  ══════════╪════════════╪════════════╪═══════  blkg_spine (horizontal channel)
            │
  ┌──────┐  │  (entry — route travels right along spine then branches up)
  │  A   ├──┘
  │ Src  │
  └──────┘
```

## Requirements

```
matplotlib
```

Install with:

```bash
pip install matplotlib
```

## Usage

```bash
python clock_routing.py
```

The script prints a routing report to stdout and writes
`clock_routing_result.png` to the current directory.

**Sample output**

```
============================================================
CLOCK ROUTING REPORT
============================================================
Source         : Src  at (100, 500)
Buffer interval: 200.0 units

Route : Src → Dest_B
  Total length : 700.0 units
  Buffers      : 3
    buf_B_1   (300.0, 500.0)
    buf_B_2   (400.0, 600.0)
    buf_B_3   (400.0, 800.0)
...
```

## Running tests

```bash
pip install pytest
python -m pytest test_clock_routing.py -v
```
