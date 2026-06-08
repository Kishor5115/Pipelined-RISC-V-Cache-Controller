# Architecture overview (RTL-accurate)

This repository implements a 5-stage in-order pipelined RISC-V core with an optional cache hierarchy.
This file is a short, high-level overview.
For the full deep-dive documentation (1500+ lines), start at:
- [doc/00_documentation_index.md](00_documentation_index.md)

![Architecture Block Diagram (Conceptual)](./riscv_soc_block_diagram.png)

## What is implemented in this RTL

Core:
- 5-stage pipeline: Fetch, Decode, Execute, Memory, Writeback.
- Hazard unit: forwarding, load-use stall, cache-stall integration, flush on redirect.
- Branch predictor module: BHT (2-bit counters) + BTB (target + tag).

Cache hierarchy (USE_CACHE=1):
- L1 I-Cache: direct-mapped, read-only, 64 lines × 16 bytes/line = 1 KB.
- L1 D-Cache: direct-mapped, write-back + write-allocate, 1 KB.
- Write buffer: 4-entry store FIFO + CAM store-to-load forwarding.
- Unified L2: 128 sets × 4 ways × 16 bytes/line = 8 KB, true-LRU counters.
- Main memory: AXI4-Lite-like slave, configurable latency, 128-bit line transfers.

No-cache mode (USE_CACHE=0):
- Mem_ReadOnly converts word reads into AXI line reads and buffers the last line.
- The testbench models Harvard memory using separate instruction and data Main_Memory instances.

Interconnects:
- L1↔L2: custom line-transaction handshake (`req/we/addr/wdata/rdata/ready`).
- L2↔Main memory: AXI4-Lite-like 5-channel interface (AW/W/B/AR/R), 128-bit data.

## Notes about current integration

- The branch predictor is instantiated at the top level and updated by Execute outcomes.
- In the current cache-mode wiring, Fetch does not consume predictor outputs (prediction inputs are tied off).
- Functional correctness is maintained via Execute-stage redirects + pipeline flush.

## Clock period (simulation)

- The supplied testbench runs with a 20 ns clock period (50 MHz).
- See tb/Pipeline_Top_tb.v and doc/01_project_overview.md.
