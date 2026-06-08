# Pipelined RISC‑V Core with Cache Hierarchy (RTL)

## Overview

This project implements a 5-stage in-order pipelined RISC‑V core with an optional cache hierarchy.
It includes a hazard unit (forwarding + stall/flush control), a write buffer for stores, a unified L2 cache, and an AXI4‑Lite-like memory interface model.

For the full deep-dive documentation (architecture, cache hierarchy, buses, FSMs, hazards, predictor, integration):
- [doc/00_documentation_index.md](doc/00_documentation_index.md)

## Block diagram

![Pipelined RISC‑V + Cache Hierarchy Block Diagram](doc/riscv_soc_block_diagram.png)

## Technical specs (current RTL)

| Category | Item | Value | Where in RTL / TB |
|---|---|---:|---|
| Core | Pipeline | 5 stages (F/D/E/M/W) | rtl/core/* |
| Core | Data width | 32-bit (RV32-style datapath) | rtl/common/* |
| Branch | Predictor structures | BHT (2-bit counters) + BTB (tag+target) | rtl/core/Branch_Predictor.v |
| Branch | BHT size | 256 entries | rtl/core/Pipeline_Top.v (params) |
| Branch | BTB size | 64 entries | rtl/core/Pipeline_Top.v (params) |
| L1 I$ | Mapping / policy | Direct-mapped, read-only | rtl/cache/L1_Cache.v + rtl/core/Fetch_cycle.v |
| L1 I$ | Line size | 16 bytes (4×32-bit words) | rtl/cache/L1_Cache.v |
| L1 I$ | Capacity | 1 KB (64 lines × 16 B) | rtl/core/Fetch_cycle.v |
| L1 D$ | Mapping / policy | Direct-mapped, write-back + write-allocate | rtl/cache/L1_Cache.v + rtl/core/Memory_cycle.v |
| L1 D$ | Line size | 16 bytes (4×32-bit words) | rtl/cache/L1_Cache.v |
| L1 D$ | Capacity | 1 KB (64 lines × 16 B) | rtl/core/Memory_cycle.v |
| Stores | Write buffer | 4-entry FIFO + CAM store→load forwarding | rtl/cache/Write_Buffer.v |
| L2$ | Type | Unified, 4-way set associative | rtl/cache/L2_Cache.v |
| L2$ | Sets / ways | 128 sets × 4 ways | rtl/core/Pipeline_Top.v |
| L2$ | Line size | 16 bytes (4×32-bit words) | rtl/cache/L2_Cache.v |
| L2$ | Capacity | 8 KB (128×4×16 B) | rtl/core/Pipeline_Top.v |
| L2$ | Lookup latency model | 3 cycles | rtl/core/Pipeline_Top.v (L2_LATENCY=3) |
| Memory | Main memory depth (cache mode) | 8192 words (32 KB) | rtl/core/Pipeline_Top.v (MEM_DEPTH=8192) |
| Memory | Main memory latency model | 10 cycles | rtl/core/Pipeline_Top.v (LATENCY=10) |
| Bus | L1↔L2 | Custom `req/ready` line transactions (128-bit lines) | rtl/cache/L1_Cache.v + rtl/cache/L2_Cache.v |
| Bus | L2↔Memory | AXI4‑Lite-like (AW/W/B/AR/R), 128-bit line data | rtl/cache/L2_Cache.v + rtl/memory/Main_Memory.v |
| Clock | TB clock period | 20 ns (50 MHz) | tb/Pipeline_Top_tb.v |

Notes:
- `USE_CACHE=1` enables the full L1/L2 hierarchy.
- `USE_CACHE=0` uses `Mem_ReadOnly` (read-only AXI master with a 1-line buffer) for instruction and data reads.
- Branch predictor is instantiated and updated; current cache-mode Fetch wiring ties prediction inputs off (behavior is effectively “predict not taken”).

## Results (Array Sum benchmark)

Benchmark:
- Program: Array sum of 32 words (sum(1..32)=528)
- Testbench: [tb/Pipeline_Top_tb.v](tb/Pipeline_Top_tb.v)
- Clock: 20 ns period

| Mode | Total cycles | IPC | Exec time (ns) | Pipeline stalls | Pipeline flushes | I$ misses | D$ misses | Pass |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| Cache (USE_CACHE=1) | 504 | 0.388889 | 10080 | 245 | 63 | 4 | 8 | Yes |
| No-cache (USE_CACHE=0) | 1242 | 0.157810 | 24840 | 983 | 63 | — | — | Yes |

## Build and run

Requirements:
- `iverilog`, `vvp` (and optionally `gtkwave`)

Commands:
- `make run-cache` — cache-mode benchmark
- `make run-nocache` — no-cache benchmark
- `make run` — runs both sequentially
- `make vcd` — runs with VCD dump
- `make view` — opens `sim/Pipeline.vcd` in GTKWave

## Documentation

Start here:
- [doc/00_documentation_index.md](doc/00_documentation_index.md)

Key chapters:
- Pipeline architecture: [doc/02_pipeline_architecture.md](doc/02_pipeline_architecture.md)
- Hazards/forwarding/stalls: [doc/04_hazards_forwarding_stalls.md](doc/04_hazards_forwarding_stalls.md)
- Cache hierarchy: [doc/06_cache_hierarchy_l1_l2.md](doc/06_cache_hierarchy_l1_l2.md)
- Bus + AXI protocol: [doc/07_bus_axi_and_protocols.md](doc/07_bus_axi_and_protocols.md)
- FSM reference: [doc/09_fsm_reference.md](doc/09_fsm_reference.md)
