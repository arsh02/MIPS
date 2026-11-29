# MIPS Processor Architecture: Princeton (von Neumann)

A 32-bit MIPS-subset processor written in VHDL-93. It is a pipelined, in-order
**Princeton** (von Neumann) design: instructions and data share **one
single-port memory**, and a memory controller FSM gives the memory to either
instruction fetch or a load/store each cycle.

- **Top level:** `hdl/MIPS_top.vhd`
- **Testbench:** `sim/TB.vhd`
- **Build / simulation:** `scripts/Makefile` (open-source, nvc or GHDL), see [Simulation](#simulation)
- **Harvard version:** the `harvard` branch has separate instruction and data
  memories, hazard fixes and a branch predictor. See
  [Comparison with the Harvard branch](#comparison-with-the-harvard-branch).

---

## Contents

1. [Overview](#overview)
2. [Top-level interface](#top-level-interface)
3. [Pipeline](#pipeline)
4. [Datapath](#datapath)
5. [Memory system](#memory-system)
6. [Memory controller](#memory-controller)
7. [Instruction set](#instruction-set)
8. [Control unit](#control-unit)
9. [Data hazards](#data-hazards)
10. [Control flow](#control-flow)
11. [Module reference](#module-reference)
12. [Simulation](#simulation)
13. [Known issues](#known-issues)
14. [Comparison with the Harvard branch](#comparison-with-the-harvard-branch)

---

## Overview

| Property            | Value                                                          |
|---------------------|----------------------------------------------------------------|
| Data width          | 32 bits                                                        |
| Registers           | 32 × 32-bit GPRs (`$0` hard-wired to zero), plus HI/LO for `multu` |
| Pipeline            | 4 stages: FD → EX → MEM → WB                                   |
| Memory organisation | Princeton: one 256 × 32 single-port RAM for instructions and data |
| Memory arbitration  | `MemoryController` FSM. Fetch pauses while a load or store uses the memory |
| Reset vector        | `0x0004_0000`                                                  |
| Branch handling     | Resolved in MEM, no prediction, 2 delay slots                  |
| Hazards handled     | EX→EX and WB→EX forwarding only (see [Data hazards](#data-hazards)) |
| Cost of a load/store | `lw`: 2 bubble cycles, `sw`: 1 bubble cycle                   |

---

## Top-level interface

`MIPS_top` entity:

| Port         | Dir | Width | Description                                                     |
|--------------|-----|-------|-----------------------------------------------------------------|
| `clk`        | in  | 1     | Clock. All state updates on the rising edge.                    |
| `reset`      | in  | 1     | Asynchronous, active-high. Clears the pipeline registers and GPRs, and puts the memory controller in `LOAD`. |
| `start`      | in  | 1     | Run enable. While low, the PC is held at the reset vector and the controller waits in `LOAD`. |
| `regselbit`  | in  | 5     | Selects a GPR to observe on `readoutreg` (debug port).          |
| `readoutreg` | out | 32    | Contents of GPR `regselbit`.                                    |
| `clk_out`    | out | 1     | `clk` passed through.                                           |

---

## Pipeline

Instruction fetch and decode happen in the **same cycle**. The memory reads
asynchronously, so the instruction at the current PC passes through the memory
controller straight into the control unit, register file and sign extender.
There are three pipeline registers and four stages:

```
           ┌────────┐   ┌────────┐   ┌────────┐
   FD ───► │ ID/EX  │ ─►│ EX/MEM │ ─►│ MEM/WB │ ─► WB
 (fetch +  └────────┘   └────────┘   └────────┘   (write GPR)
  decode)      EX           MEM
```

`IFIDReg` does **not** hold the instruction. It holds only PC+4, one cycle late
(see [Branch target calculation](#branch-target-calculation)).

| Stage   | Work done                                                                                    |
|---------|----------------------------------------------------------------------------------------------|
| **FD**  | Shared-memory read at `PC` (when the controller allows fetch); decode; GPR read; sign-extend; PC+4. `jal` writes `$31` here. |
| **EX**  | Forwarding muxes; ALU; branch target; jump target; `jr` redirect. The controller sees `lw`/`sw` here and plans the memory access. |
| **MEM** | Shared memory used for data: `sw` writes, `lw` read data is captured in the controller. Taken branches and jumps redirect the PC. |
| **WB**  | Select ALU result or loaded data (`MemtoReg`) and write the GPR.                             |

### Timing example

Without loads or stores, instructions complete one per cycle:

```
cycle        1    2    3    4    5    6
addu $1 ..   FD   EX   MEM  WB
addu $2 ..        FD   EX   MEM  WB
addu $3 ..             FD   EX   MEM  WB
```

---

## Datapath

```mermaid
flowchart LR
    subgraph FD["FD: fetch + decode"]
        PC[PC] --> PC4["ALU_PC<br/>PC+4 (if PCstart)"]
        PC -->|"PC[7:2]"| MC
        MC -->|instruction or NOP| CU[ControlUnit]
        MC --> GPR[GPR<br/>32×32]
        MC --> SE[Sign_Extend]
        MC --> JAL["JALMUX<br/>$31 ← PC+8"]
        PC4 --> IFID["IFIDReg<br/>(PC+4 only)"]
    end

    subgraph MEMSYS["Shared memory"]
        MC[MemoryController<br/>FSM]
        SRAM[SRAM_SP_WRAPPER<br/>256×32 single port]
        MC <-->|"addr / data / we"| SRAM
    end

    subgraph EX["EX"]
        FWD[ForwardingMUXes] --> ALU[ALU]
        ALUC[ALU_Control] --> ALU
        BT["ALU_BRANCH<br/>branch target"]
        JT["ShiftLeftJUMP<br/>jump target"]
        RM["Reg_Mux<br/>rt / rd"]
    end

    subgraph WB["WB"]
        WBM["Data_Memory<br/>(WB mux)"]
    end

    FD -->|ID/EX| EX
    EX -->|EX/MEM| MEMSTAGE["MEM"]
    MEMSTAGE -->|MEM/WB| WB
    MEMSTAGE -->|"data addr, store data"| MC
    MC -->|load data| WBM
    WBM -->|write-back| GPR
    WBM -.->|forward| FWD
    MEMSTAGE -.->|forward ALU result| FWD
    MC -->|PCstart| PC4

    PC4 --> MB["MUXBranch<br/>(MEM)"]
    MB --> MJ["MUX_JUMP<br/>(MEM)"]
    MJ --> JR["JRMUX<br/>(EX)"]
    JR --> PC
```

### Pipeline register contents

| Register   | Fields                                                                                  |
|------------|-----------------------------------------------------------------------------------------|
| **IF/ID**  | PC+4 only.                                                                              |
| **ID/EX**  | PC+4 from IF/ID (i.e. one cycle late), rs/rt data, sign-extended immediate, rs/rt/rd numbers, shamt, instr[25:0], control (RegDst, Branch, Jump, MemRead, MemtoReg, ALUOp, MemWrite, ALUSrc, RegWrite, BNECtrl). |
| **EX/MEM** | Zero, branch target, ALU result, rt data (store data, **not** forwarded), jump target, destination register, Branch, Jump, MemRead, MemWrite, MemtoReg, RegWrite. |
| **MEM/WB** | ALU result, destination register, MemtoReg, RegWrite. Load data does **not** pass through it; the memory controller supplies it to WB directly. |

---

## Memory system

All instructions and data live in a single **256 × 32** memory, `SRAM_SP_WRAPPER`
(`mem/SRAM_SP_WRAPPER.vhd`). It is a behavioural model that replaces the
original Vivado `dist_mem_gen` v8.0 IP (now removed from the repository), with
the same entity name, ports and behaviour:

| Property | Value |
|----------|-------|
| Ports    | One address port `a[7:0]`, write data `d`, write enable `we`, read data `spo` |
| Write    | Synchronous, rising edge, when `we = 1` |
| Read     | Asynchronous (`spo = mem[a]`) |
| Contents at power-up | `SRAM_SP_WRAPPER.mif` (one binary word per line); remaining words zero |

Only one address can be used per cycle, so instruction fetch and data access
take turns. The `MemoryController` decides who has the memory each cycle.

The model loads the `.mif` with VHDL file I/O when simulation starts, so it is
**simulation-only**. Synthesising this design needs a synthesisable memory with
the same interface (e.g. a regenerated `dist_mem_gen` IP, or an inferred RAM
initialised from the `.mif`).

### Address map

| Words     | Region       | Reached by                                         |
|-----------|--------------|----------------------------------------------------|
| 0 – 63    | Instructions | Fetch address `"00" & PC[7:2]`                     |
| 64 – 127  | Unused       | Not reachable by fetch or data access              |
| 128 – 255 | Data         | Data address `'1' & addr[8:2]` (`addr` = `lw`/`sw` effective address) |

Consequences:

- **Code:** at most 64 instructions. Code starts at the reset vector
  `0x0004_0000` (word 0). The fetch address wraps back to word 0 after word 63.
- **Data:** 128 words. Bits other than `[8:2]` of the effective address are
  ignored, so for example the MARS-style data base `0x1001_0000` maps to word 128.
  Accesses are word-only.
- Code cannot read or write itself as data, because the two regions don't overlap.

### Program image format

`SRAM_SP_WRAPPER.mif` holds one 32-bit binary word per line, starting at word 0.
The program occupies the instruction region, and anything placed at word 128+
initialises data memory. **Word 0 is never executed** (see
[Start-up](#start-up)), so programs begin with a NOP.

The default program is `mem/SRAM_SP_WRAPPER.mif`. The build copies it into the
simulation run directory, where the memory model reads it.

---

## Memory controller

`hdl/MemoryController.vhd` is an FSM. Each cycle it decides whether
the shared memory serves **instruction fetch** or a **load/store**. While the
memory is busy with data, it:

- feeds a NOP into decode (`InstrOut = 0`), and
- holds the PC (`PCstart = 0`, so `ALU_PC` outputs PC instead of PC+4).

```mermaid
stateDiagram-v2
    [*] --> LOAD : reset
    LOAD --> LOAD : start = 0
    LOAD --> EXHOLD : start = 1
    EXHOLD --> EXE
    EXE --> EXE : no memory op in EX
    EXE --> LWHOLD : lw in EX
    EXE --> SWMEM : sw in EX
    LWHOLD --> LWMEM
    LWMEM --> EXE : no memory op in EX
    LWMEM --> LWHOLD : lw in EX
    LWMEM --> SWMEM : sw in EX
    SWMEM --> EXE : no memory op in EX
    SWMEM --> LWHOLD : lw in EX
    SWMEM --> SWMEM : sw in EX
```

The FSM recognises memory instructions from the **ID/EX** control bits:
`MemRead = 0` marks a memory instruction (the signal is active-low), and
`MemWrite` then tells `sw` (1) from `lw` (0).

| State    | Memory address        | Memory use              | Decode gets  | PC      | Purpose |
|----------|-----------------------|-------------------------|--------------|---------|---------|
| `LOAD`   | –                     | –                       | NOP          | held    | Wait for `start` |
| `EXHOLD` | fetch (`PC[7:2]`)     | read                    | NOP          | +4      | One start-up cycle |
| `EXE`    | fetch (`PC[7:2]`)     | read instruction        | instruction  | +4      | Normal execution |
| `LWHOLD` | data (`'1' & addr[8:2]`) | read; data saved in the controller's `Data` register | NOP | held | `lw` in MEM |
| `LWMEM`  | data                  | –; `Data` sent to WB    | NOP          | held    | `lw` in WB |
| `SWMEM`  | data                  | **write** `we = 1`, data = EX/MEM rt | NOP | held    | `sw` in MEM |

### Load and store timing

The controller only sees a memory instruction once it reaches **EX**. By then
the next instruction has already been fetched, so the bubbles fall **after the
instruction following the load or store**:

```
cycle               1    2    3      4      5    6    7
lw   $2,0($10)      FD   EX   MEM    WB
next instr (X)           FD   EX     MEM    WB
(bubble)                      FD*    EX     MEM  WB            * LWHOLD: memory busy, NOP fetched
(bubble)                             FD*    EX   MEM  WB       * LWMEM
X+1                                         FD   EX   MEM  WB
FSM state           EXE  EXE  LWHOLD LWMEM  EXE
```

```
cycle               1    2    3      4    5
sw   $1,0($10)      FD   EX   MEM               ← write at the end of cycle 3
next instr (X)           FD   EX     MEM  WB
(bubble)                      FD*    EX   MEM   * SWMEM
X+1                                  FD   EX
FSM state           EXE  EXE  SWMEM  EXE
```

So a `lw` costs 2 extra cycles and an `sw` costs 1. The `lw` result reaches WB
in `LWMEM`: the controller's `Data` register drives the WB mux, and `MemtoReg`
from MEM/WB selects it.

### Start-up

After `start` rises, `LOAD` → `EXHOLD` → `EXE`. In `EXHOLD` the PC advances but
decode receives a NOP, so the instruction at **word 0 is skipped** and execution
effectively starts at word 1.

If `start` falls again, the PC is held at the reset vector, but the controller
isn't reset and keeps fetching word 0.

---

## Instruction set

| Instruction | Format | Opcode / funct | Operation                                    |
|-------------|--------|----------------|----------------------------------------------|
| `addu`      | R      | 0x00 / 0x21    | rd ← rs + rt                                 |
| `subu`      | R      | 0x00 / 0x23    | rd ← rs − rt                                 |
| `and`       | R      | 0x00 / 0x24    | rd ← rs & rt                                 |
| `or`        | R      | 0x00 / 0x25    | rd ← rs \| rt                                |
| `xor`       | R      | 0x00 / 0x26    | rd ← rs ^ rt                                 |
| `sll`       | R      | 0x00 / 0x00    | rd ← rt << shamt                             |
| `srl`       | R      | 0x00 / 0x02    | rd ← rt >> shamt (logical)                   |
| `sra`       | R      | 0x00 / 0x03    | rd ← rt >> shamt (arithmetic)                |
| `slt`       | R      | 0x00 / 0x2A    | rd ← (rs < rt) signed (see [Known issues](#known-issues)) |
| `sltu`      | R      | 0x00 / 0x2B    | rd ← (rs < rt) unsigned                      |
| `multu`     | R      | 0x00 / 0x19    | {HI, LO} ← rs × rt                           |
| `mfhi`      | R      | 0x00 / 0x10    | rd ← HI                                      |
| `mflo`      | R      | 0x00 / 0x12    | rd ← LO                                      |
| `jr`        | R      | 0x00 / 0x08    | PC ← rs (1 delay slot)                       |
| `addiu`     | I      | 0x09           | rt ← rs + sign-extended imm                  |
| `lui`       | I      | 0x0F           | rt ← imm << 16                               |
| `lw`        | I      | 0x23           | rt ← MEM[rs + imm]                           |
| `sw`        | I      | 0x2B           | MEM[rs + imm] ← rt                           |
| `beq`       | I      | 0x04           | if rs = rt: branch (2 delay slots, see [Branch target calculation](#branch-target-calculation)) |
| `bne`       | I      | 0x05           | if rs ≠ rt: branch (2 delay slots)           |
| `j`         | J      | 0x02           | PC ← {PC[31:28], target, 00} (2 delay slots) |
| `jal`       | J      | 0x03           | `$31` ← PC + 8; jump (2 delay slots)         |

Any other opcode decodes as a NOP.

---

## Control unit

`ControlUnit` decodes `instr[31:26]`. `ALU_Control` combines `ALUOp` with the
funct field to produce the 4-bit ALU operation.

| Instr  | RegDst | ALUSrc | MemtoReg | RegWrite | MemRead* | MemWrite | Branch | Jump | ALUOp | Other         |
|--------|:------:|:------:|:--------:|:--------:|:--------:|:--------:|:------:|:----:|:-----:|---------------|
| R-type | 1      | 0      | 0        | 1        | 1        | 0        | 0      | 0    | 11    |               |
| addiu  | 0      | 1      | 0        | 1        | 1        | 0        | 0      | 0    | 10    |               |
| lui    | 0      | 1      | 0        | 1        | 1        | 0        | 0      | 0    | 10    | LUICtrl = 1   |
| lw     | 0      | 1      | 1        | 1        | **0**    | 0        | 0      | 0    | 00    |               |
| sw     | –      | 1      | –        | 0        | **0**    | 1        | 0      | 0    | 00    |               |
| beq    | –      | 0      | –        | 0        | 1        | 0        | 1      | 0    | 01    |               |
| bne    | –      | 0      | –        | 0        | 1        | 0        | 1      | 0    | 01    | BNECtrl = 1   |
| j      | –      | –      | –        | 0        | 1        | 0        | 0      | 1    | –     |               |
| jal    | –      | –      | –        | 0        | 1        | 0        | 0      | 1    | –     | `$31` written by JALMUX |

\* `MemRead` is **active-low**: 0 means "memory instruction". The memory
controller uses it together with `MemWrite`.

Notes:

- `BNECtrl` inverts the ALU `Zero` flag, so `Branch AND Zero` means "taken" for
  both `beq` and `bne`.
- `ALU_Control` maps `ALUOp` = 00/10 → add, 01 → subtract, and 11 → decode by funct.
- After reset, ID/EX is all zeros, which looks like `MemRead = 0, MemWrite = 0` (an
  `lw`). The controller ignores this because it is still in `LOAD`/`EXHOLD`.

---

## Data hazards

"Distance" below counts **cycles in FD**. Each bubble inserted by the memory
controller counts as one.

| Distance after producer | Mechanism | Result |
|---|---|---|
| 1 | Forward EX/MEM ALU result → EX (`ForwardA/B = 10`) | Correct, except after `lw` (see load-use) |
| 2 | Forward WB mux output → EX (`ForwardA/B = 01`) | Correct |
| 3 | **None.** The GPR is written at the end of the producer's WB cycle, but the consumer read it earlier in that same cycle. | **Stale value** |
| ≥ 4 | GPR already updated | Correct |

| Hazard | Behaviour |
|--------|-----------|
| **Load-use** (`lw` → next instruction) | No stall. The next instruction is in EX while the `lw` is in MEM, and EX/MEM forwarding supplies the **address** instead of the loaded data. Because of the bubble placement above, the instruction 2 after a `lw` sits behind two bubbles and reads the GPR correctly. Exception: when the `lw` directly follows an `sw`, the `sw`'s bubble lands between them and the next instruction is safe. |
| **Store data** | Not forwarded. EX/MEM captures the rt value read in FD, so the `sw` data must be produced at least 4 cycles earlier. |
| **Memory op straight after `lw`** | `LWHOLD` always moves to `LWMEM` without checking ID/EX. An `lw` or `sw` immediately after an `lw` is **never serviced**: the `lw` reads 0, the `sw` is dropped. `sw` → `lw` and `sw` → `sw` work, because `SWMEM` checks ID/EX. |

`ForwardignUnit` (spelled this way in the source) gives EX/MEM priority over
WB, and never forwards `$0`. Programs for this core avoid the unhandled cases by
padding with NOPs.

---

## Control flow

There is no branch prediction and no squashing. Whatever is fetched after a
branch or jump executes (**delay slots**):

| Instruction  | Decided in | Selected by | Delay slots |
|--------------|------------|-------------|-------------|
| `beq`, `bne` | MEM | `MUXBranch`: EX/MEM `Branch AND Zero` | 2 |
| `j`, `jal`   | MEM | `MUX_JUMP`: EX/MEM `Jump` | 2 |
| `jr`         | EX  | `JRMUX`: `ALUCtrl = 1110`; target = rs via the ALU | 1 |

The muxes form a chain, so a later stage in the chain wins:

```
PC+4 (or PC if PCstart = 0) ─► MUXBranch ─► MUX_JUMP ─► JRMUX ─► PC
```

A "delay slot" is a fetch cycle, so if the memory controller inserts bubbles
during those cycles, fewer real instructions execute after the branch.

### Branch target calculation

The branch target is computed in EX as `PC field + (sext(imm) << 2)` (`ALU_BRANCH`).
ID/EX takes its PC field from `IFIDReg`, which captured `PC+4` of the
instruction fetched **in the previous cycle**. So the effective target is:

```
target = (PC of the instruction in FD one cycle before the branch) + 4 + (imm << 2)
```

- **Sequential fetch, or after a bubble:** the previous FD instruction is the
  one before the branch, so `target = PC_branch + (imm << 2)`. That is **one
  instruction earlier** than standard MIPS (`PC_branch + 4 + (imm << 2)`).
- **Branch fetched straight after a redirect** (the branch is itself the target
  of a branch or jump): the previous FD instruction was the last delay slot,
  so the computed target is **wrong**.

For example, the common halt idiom `beq $0,$0,-1` at word 15 branches to word
14. It re-executes the instruction before it and loops 14 → 15 → 16 → 17 rather
than staying on itself.

### Link register (`jal`)

`JALMUX` writes `$31` **directly from FD**, through a second register-file write
port, with `PC+4 + 4` (= PC+8, the return address for MIPS's single delay
slot). With this core's **two** delay slots, PC+8 is the second delay slot, so
that instruction runs once before the call and again after the return. The
write happens in FD, ahead of older
instructions still in the pipeline. If an older instruction also writes `$31`,
it overwrites the link value when it reaches WB.

---

## Module reference

| File                        | Entity             | Stage   | Role |
|-----------------------------|--------------------|---------|------|
| `hdl/MIPS_top.vhd`          | `MIPS_top`         | –       | Top level: instances and pipeline wiring |
| `hdl/PC.vhd`                | `PC`               | FD      | Program counter; async reset and `start=0` → `0x0004_0000` |
| `hdl/ALU_PC.vhd`            | `ALU_PC`           | FD      | PC + 4 when `PCstart = 1`, else PC (fetch hold) |
| `hdl/MemoryController.vhd`  | `MemoryController` | FD/MEM  | FSM sharing the single memory between fetch and load/store |
| `hdl/ControlUnit.vhd`       | `ControlUnit`      | FD      | Main decoder |
| `hdl/GPR.vhd`               | `GPR`              | FD/WB   | 32×32 register file: 2 read ports, WB and `$31` write ports, debug read port. No bypass |
| `hdl/Sign_Extend.vhd`       | `Sign_Extend`      | FD      | Sign-extends imm16; `LUICtrl` shifts it to the upper half |
| `hdl/JALMUX.vhd`            | `JALMUX`           | FD      | `$31` ← PC + 8 for `jal` |
| `hdl/IFIDReg.vhd`           | `IFIDReg`          | –       | IF/ID register (PC+4 only) |
| `hdl/IDEXReg.vhd`           | `IDEXReg`          | –       | ID/EX pipeline register |
| `hdl/ForwardignUnit.vhd`    | `ForwardignUnit`   | EX      | Forwarding control |
| `hdl/ForwardingMUXes.vhd`   | `ForwardingMUXes`  | EX      | Operand forwarding muxes |
| `hdl/ALU_Control.vhd`       | `ALU_Control`      | EX      | ALUOp + funct → ALU operation |
| `hdl/ALU.vhd`               | `ALU`              | EX      | ALU, HI/LO register, `Zero` flag (inverted for `bne`) |
| `hdl/ALU_BRANCH.vhd`        | `ALU_BRANCH`       | EX      | Branch target |
| `hdl/ShiftLeftJUMP.vhd`     | `ShiftLeftJUMP`    | EX      | J/JAL target |
| `hdl/Reg_Mux.vhd`           | `Reg_Mux`          | EX      | Destination register: rt or rd |
| `hdl/JRMUX.vhd`             | `JRMUX`            | EX      | Next PC: `jr` target |
| `hdl/EXMEMReg.vhd`          | `EXMEMReg`         | –       | EX/MEM pipeline register |
| `hdl/MUXBranch.vhd`         | `MUXBranch`        | MEM     | Next PC: branch target |
| `hdl/MUX_JUMP.vhd`          | `MUX_JUMP`         | MEM     | Next PC: jump target |
| `hdl/MEMWBReg.vhd`          | `MEMWBReg`         | –       | MEM/WB pipeline register (load-data field present but commented out) |
| `hdl/Data_Memory.vhd`       | `Data_Memory`      | WB      | Write-back mux (ALU result / load data). Despite the name, it contains no memory |
| `mem/SRAM_SP_WRAPPER.vhd`   | `SRAM_SP_WRAPPER`  | FD/MEM  | Shared 256×32 single-port memory: behavioural model, loaded from `mem/SRAM_SP_WRAPPER.mif` (simulation only) |

---

## Simulation

The flow uses open-source tools: **nvc** (default) or **GHDL**. The source list
is `scripts/sources.f`; the shared memory is the behavioural model
`mem/SRAM_SP_WRAPPER.vhd`.

```sh
make -C scripts setup              # check prerequisites
make -C scripts sim                # compile, elaborate, run (10 µs)
make -C scripts sim WAVES=1        # also dump sim/nvc/tb.fst
make -C scripts sim STOP_TIME=50us
make -C scripts waves              # open in Surfer / GTKWave
```

| Output                 | Location            |
|------------------------|---------------------|
| Compiled libraries     | `comp/<sim>/work/`  |
| Compile/elab logs      | `comp/<sim>/logs/`  |
| Run directory, waveform| `sim/<sim>/`        |
| Simulation log         | `sim/<sim>/logs/`   |

**Program file:** the memory model loads `SRAM_SP_WRAPPER.mif` from the run
directory, and `make sim` copies `mem/SRAM_SP_WRAPPER.mif` there.
To run another program, pass a file that is also named `SRAM_SP_WRAPPER.mif`:
`make -C scripts sim MIF=path/to/SRAM_SP_WRAPPER.mif`. The model reads it at run
time, so no re-elaboration is needed.

**Testbench (`sim/TB.vhd`):**

- 25 MHz clock (40 ns period).
- `reset` is asserted for the first 10 ns.
- `start` rises at 50 ns.
- `$2` is shown on `readoutreg`.
- The testbench never ends on its own, so the run length is set by `STOP_TIME`.

**Programs:**

- `mem/SRAM_SP_WRAPPER.mif` (default): stores 7 to data word 128,
  loads it, and calls an integer square-root-style subroutine through `jal`/`jr`.
  It leaves `$2 = 2` and `$3 = 3` and stores them to data words 129 and 130. The
  final `beq $0,$0,-1` loops over the preceding `sw`, so word 130 is rewritten
  repeatedly.
- `sim/Instructions.coe`: a Fibonacci generator in Vivado COE format. On this
  core, `beq $8` reads `$8` exactly 3 cycles after `slt` writes it, so it sees a
  stale value. The first pass therefore exits early, runs off the end of the
  64-word code region, wraps to word 0, and the generator then runs on the
  second pass.

---

## Known issues

The memory-controller and hazard items below were confirmed in simulation on
this branch. All are fixed on the `harvard` branch.

1. **Load-use:** the instruction after a `lw` receives the load address, not the
   data (no stall, no detection).
2. **Distance-3 register read:** an instruction reading a register 3 cycles after
   its producer gets the stale value (no register-file bypass).
3. **Store data not forwarded:** `sw` stores the stale value unless its data was
   produced at least 4 cycles earlier.
4. **Memory instruction straight after `lw`:** a following `lw` loads 0, and a
   following `sw` is dropped.
5. **Branch target:** one instruction short of standard MIPS, and wrong when the
   branch is fetched straight after a branch or jump redirect.
6. **`jal` write ordering:** `$31` is written from FD and can be overwritten by
   an older instruction that writes `$31` later.
7. **`jr` priority:** `JRMUX` is last in the next-PC chain. A `jr` in EX
   overrides an older taken branch or jump resolving in MEM in the same cycle
   (from the code; not exercised by the test programs).
8. **Signed `slt` with two negative operands** returns the inverted result. The
   ALU compares the low 31 bits with `>` instead of `<`.
9. **Word 0 is never executed** (start-up `EXHOLD` cycle).
10. **No exceptions or interrupts**; undefined opcodes execute as NOPs.
11. **No synthesisable memory:** the Xilinx IP was removed, and the remaining
    `SRAM_SP_WRAPPER` model is simulation-only.

---

## Comparison with the Harvard branch

| Aspect | `princeton` (this branch) | `harvard` |
|--------|---------------------------|-----------|
| Memories | One shared 256×32 RAM (behavioural model, simulation only) | Separate 256×32 IMEM (ROM) and DMEM (RAM), synthesisable RTL |
| Code / data space | 64 / 128 words | 256 / 256 words |
| Arbitration | `MemoryController` FSM | None needed |
| `lw` / `sw` cost | +2 / +1 cycles | 0 (+1 only for load-use) |
| Load-use | Unhandled (gets address) | 1-cycle stall + WB forwarding |
| Distance-3 read | Stale | Register-file bypass |
| Store data | Not forwarded | Forwarded |
| Branches | Resolved in MEM, 2 delay slots, target off by one | 2-bit predictor in FD, verified in EX, 1-cycle mispredict penalty, no delay slots, standard MIPS target |
| `j` / `jal` | 2 delay slots, `$31` = PC+8 written from FD | Redirect in FD (no penalty), `$31` = PC+4 written in WB |
| `jr` | 1 delay slot | Squashes the wrong-path instruction |
| `slt` | Bug with two negative operands | Fixed |
