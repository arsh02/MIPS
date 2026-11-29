# MIPS Processor Architecture

A 32-bit MIPS-subset processor written in VHDL-93. It is a pipelined, in-order
**Harvard** design with separate instruction and data memories, full operand
forwarding, load-use hazard detection and a **2-bit branch predictor**.

- **Top level:** `hdl/MIPS_top.vhd`
- **Testbench:** `sim/TB.vhd`
- **Build / simulation:** `scripts/Makefile` (open-source, nvc or GHDL), see [Simulation](#simulation)
- **Princeton version:** the `princeton` branch has the original shared-memory
  (von Neumann) design. See
  [Comparison with the Princeton branch](#comparison-with-the-princeton-branch).

---

## Contents

1. [Overview](#overview)
2. [Top-level interface](#top-level-interface)
3. [Pipeline](#pipeline)
4. [Datapath](#datapath)
5. [Memory system](#memory-system)
6. [Instruction set](#instruction-set)
7. [Control unit](#control-unit)
8. [Data hazards](#data-hazards)
9. [Control hazards and branch prediction](#control-hazards-and-branch-prediction)
10. [Module reference](#module-reference)
11. [Simulation](#simulation)
12. [Known limitations](#known-limitations)
13. [Comparison with the Princeton branch](#comparison-with-the-princeton-branch)

---

## Overview

| Property            | Value                                                          |
|---------------------|----------------------------------------------------------------|
| Data width          | 32 bits                                                        |
| Registers           | 32 × 32-bit GPRs (`$0` hard-wired to zero), plus HI/LO for `multu` |
| Pipeline            | 4 stages: FD → EX → MEM → WB                                   |
| Memory organisation | Harvard: 256-word instruction ROM, 256-word data RAM           |
| Reset vector        | `0x0004_0000`                                                  |
| Branch handling     | 2-bit saturating counters (64 entries), resolved in EX         |
| Delay slots         | None. Wrong-path instructions are squashed.                    |
| Hazards handled     | EX→EX and WB→EX forwarding, register-file bypass, load-use stall, store-data forwarding |

---

## Top-level interface

`MIPS_top` entity:

| Port         | Dir | Width | Description                                                     |
|--------------|-----|-------|-----------------------------------------------------------------|
| `clk`        | in  | 1     | Clock. All state updates on the rising edge.                    |
| `reset`      | in  | 1     | Asynchronous, active-high. Clears the pipeline registers, GPRs and branch history. |
| `start`      | in  | 1     | Run enable. While low, the PC is held at the reset vector and NOPs are fetched. |
| `regselbit`  | in  | 5     | Selects a GPR to observe on `readoutreg` (debug port).          |
| `readoutreg` | out | 32    | Contents of GPR `regselbit`.                                    |
| `clk_out`    | out | 1     | `clk` passed through.                                           |

---

## Pipeline

Instruction fetch and decode happen in the **same cycle**. The instruction
memory reads asynchronously, so the instruction at the current PC goes straight
into the control unit, register file and sign extender. The pipeline therefore
has three pipeline registers and four stages:

```
           ┌────────┐   ┌────────┐   ┌────────┐
   FD ───► │ ID/EX  │ ─►│ EX/MEM │ ─►│ MEM/WB │ ─► WB
 (fetch +  └────────┘   └────────┘   └────────┘   (write GPR)
  decode)      EX           MEM
```

| Stage   | Work done                                                                                    |
|---------|----------------------------------------------------------------------------------------------|
| **FD**  | IMEM read at `PC`; decode; GPR read (with bypass); sign-extend; compute `PC+4`; compute branch and jump targets; branch prediction; load-use check; select next PC. |
| **EX**  | Forwarding muxes; ALU operation; `jal` substitutes PC+4 for the result and `$31` for the destination; branch outcome (`Zero`) and verification against the prediction; branch-history update; `jr` target. |
| **MEM** | DMEM access: `sw` writes on the clock edge, `lw` reads asynchronously.                       |
| **WB**  | Select ALU result or loaded data (`MemtoReg`) and write the GPR.                             |

### Timing example

Independent instructions complete one per cycle:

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
        PC[PC] --> IMEM[IMEM<br/>256×32 ROM]
        PC --> PC4["ALU_PC<br/>PC+4"]
        IMEM --> CU[ControlUnit]
        IMEM --> GPR[GPR<br/>32×32, bypass]
        IMEM --> SE[Sign_Extend]
        IMEM --> HU[HazardUnit]
        IMEM --> JT["ShiftLeftJUMP<br/>jump target"]
        PC4 --> BTF["ALU_BRANCH (FD)<br/>branch target"]
        SE --> BTF
        PC4 --> BP[BranchPredictor<br/>64 × 2-bit]
        NPC[NextPC]
    end

    subgraph EX["EX"]
        FWD[ForwardingMUXes] --> ALU[ALU]
        ALUC[ALU_Control] --> ALU
        BTE["ALU_BRANCH (EX)<br/>branch target"]
        RM["Reg_Mux<br/>rt / rd"]
        LNK["jal link mux<br/>PC+4 → $31"]
        ALU --> LNK
        RM --> LNK
    end

    subgraph MEM["MEM"]
        DMEM[DMEM<br/>256×32 RAM]
    end

    subgraph WB["WB"]
        WBM["Data_Memory<br/>(WB mux)"]
    end

    FD -->|ID/EX| EX
    EX -->|EX/MEM| MEM
    MEM -->|MEM/WB| WB
    WBM -->|write-back| GPR
    WBM -.->|forward| FWD
    MEM -.->|forward ALU result| FWD
    ALU -->|taken / jr target| NPC
    BTE --> NPC
    BP --> NPC
    BTF --> NPC
    JT --> NPC
    HU -->|stall| NPC
    NPC --> PC
```

### Pipeline register contents

| Register   | Fields                                                                                  |
|------------|-----------------------------------------------------------------------------------------|
| **ID/EX**  | PC+4, rs/rt data, sign-extended immediate, rs/rt/rd numbers, shamt, instr[25:0], control (RegDst, Branch, Jump, MemRead, MemtoReg, ALUOp, MemWrite, ALUSrc, RegWrite, BNECtrl, **Link**), **PredTaken**. `Bubble` input loads all zeros (a NOP). |
| **EX/MEM** | ALU result (PC+4 for `jal`), store data (forwarded), destination register, MemWrite, MemtoReg, RegWrite, plus legacy branch/jump fields that are no longer used. |
| **MEM/WB** | ALU result, DMEM read data, destination register, MemtoReg, RegWrite.                   |

An all-zero ID/EX entry decodes as `sll $0,$0,0`. It writes only to `$0`, so it
is a NOP, and both stalls and squashes insert bubbles this way.

---

## Memory system

The processor uses a **Harvard** organisation. Instruction fetch (FD) and data
access (MEM) use separate memories and never conflict, so no stage stalls for
memory.

| Memory   | File            | Size       | Access                                   | Address           | Initial contents |
|----------|-----------------|------------|------------------------------------------|-------------------|------------------|
| **IMEM** | `hdl/IMEM.vhd`  | 256 × 32   | Read-only, asynchronous read             | `PC[9:2]`         | `INIT_FILE` (default `imem.mif`); missing words are NOP |
| **DMEM** | `hdl/DMEM.vhd`  | 256 × 32   | Synchronous write, asynchronous read     | `ALU result[9:2]` | All zeros        |

Both infer distributed memory (LUT RAM/ROM) in synthesis.

### Address map

Both memories decode only address bits `[9:2]`, so each 1 KiB window aliases
across the whole 32-bit space:

- **Code** starts at the reset vector `0x0004_0000` (IMEM word 0). Execution
  wraps back to word 0 after word 255.
- **Data** is word-addressed by `addr[9:2]`. For example, the MARS-style data
  base `0x1001_0000` maps to DMEM word 0. Accesses are word-only; byte and
  halfword loads and stores are not supported.

### Program image format

`imem.mif` holds one 32-bit binary word per line, starting at word 0. Text after
the 32 bits on a line is ignored, and lines that don't start with a valid word
are skipped. The default program is `mem/imem.mif`. Pass a different one with
`make -C scripts sim PROGRAM=path/to/prog.mif`.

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
| `slt`       | R      | 0x00 / 0x2A    | rd ← (rs < rt) signed                        |
| `sltu`      | R      | 0x00 / 0x2B    | rd ← (rs < rt) unsigned                      |
| `multu`     | R      | 0x00 / 0x19    | {HI, LO} ← rs × rt                           |
| `mfhi`      | R      | 0x00 / 0x10    | rd ← HI                                      |
| `mflo`      | R      | 0x00 / 0x12    | rd ← LO                                      |
| `jr`        | R      | 0x00 / 0x08    | PC ← rs                                      |
| `addiu`     | I      | 0x09           | rt ← rs + sign-extended imm                  |
| `lui`       | I      | 0x0F           | rt ← imm << 16                               |
| `lw`        | I      | 0x23           | rt ← MEM[rs + imm]                           |
| `sw`        | I      | 0x2B           | MEM[rs + imm] ← rt                           |
| `beq`       | I      | 0x04           | if rs = rt: PC ← PC + 4 + (imm << 2)         |
| `bne`       | I      | 0x05           | if rs ≠ rt: PC ← PC + 4 + (imm << 2)         |
| `j`         | J      | 0x02           | PC ← {PC+4[31:28], target, 00}               |
| `jal`       | J      | 0x03           | `$31` ← PC + 4; PC ← {PC+4[31:28], target, 00} |

Branches and jumps follow standard MIPS semantics **without delay slots**, the
same as the MARS simulator's default. Any other opcode decodes as a NOP.

---

## Control unit

`ControlUnit` decodes `instr[31:26]`. `ALU_Control` combines `ALUOp` with the
funct field to produce the 4-bit ALU operation.

| Instr  | RegDst | ALUSrc | MemtoReg | RegWrite | MemWrite | Branch | Jump | ALUOp | Other         |
|--------|:------:|:------:|:--------:|:--------:|:--------:|:------:|:----:|:-----:|---------------|
| R-type | 1      | 0      | 0        | 1        | 0        | 0      | 0    | 11    |               |
| addiu  | 0      | 1      | 0        | 1        | 0        | 0      | 0    | 10    |               |
| lui    | 0      | 1      | 0        | 1        | 0        | 0      | 0    | 10    | LUICtrl = 1   |
| lw     | 0      | 1      | 1        | 1        | 0        | 0      | 0    | 00    |               |
| sw     | –      | 1      | –        | 0        | 1        | 0      | 0    | 00    |               |
| beq    | –      | 0      | –        | 0        | 0        | 1      | 0    | 01    |               |
| bne    | –      | 0      | –        | 0        | 0        | 1      | 0    | 01    | BNECtrl = 1   |
| j      | –      | –      | –        | 0        | 0        | 0      | 1    | –     |               |
| jal    | –      | –      | 0        | 1        | 0        | 0      | 1    | –     | Link = 1      |

Notes:

- `MemRead` is active-low (0 for `lw`/`sw`). It is left over from the earlier
  shared-memory controller and is no longer used.
- `BNECtrl` inverts the ALU `Zero` flag, so `Branch AND Zero` means "taken" for
  both `beq` and `bne`.
- `ALU_Control` maps `ALUOp` = 00/10 → add, 01 → subtract, and 11 → decode by funct.

---

## Data hazards

| Hazard | Example | Mechanism |
|--------|---------|-----------|
| **Producer 1 instruction ahead** | `addu $1,..` → `addu ..,$1,..` | Forward the EX/MEM ALU result to EX (`ForwardA/B = 10`). |
| **Producer 2 instructions ahead** | `addu $1,..` → x → `addu ..,$1,..` | Forward the WB mux output to EX (`ForwardA/B = 01`). |
| **Producer 3 instructions ahead** | `addu $1,..` → x → y → `addu ..,$1,..` | The register file bypasses its write port: a register written this cycle is returned to the FD read in the same cycle (`GPR`). |
| **Load-use** | `lw $1,..` → `addu ..,$1,..` | `HazardUnit` stalls for 1 cycle: the PC and FD instruction are held, and a bubble goes into ID/EX. The loaded value is then forwarded from WB. |
| **Store data** | `addu $1,..` → `sw $1,..` | EX/MEM captures the store data after the forwarding muxes, not the raw register value. |

`ForwardignUnit` (spelled this way in the source) gives EX/MEM priority over
WB, so the most recent value wins. Register `$0` is never forwarded.

### Load-use stall timing

```
cycle            1    2    3    4    5    6
lw   $1,0($2)    FD   EX   MEM  WB
addu $3,$1,$1         FD   FD   EX   MEM  WB      ← held one cycle; $1 forwarded from WB
                           ^ bubble into ID/EX
```

`HazardUnit` checks only the registers an instruction actually reads, so it never
stalls unnecessarily:

- rs is read by every instruction except `j`, `jal` and `lui`.
- rt is read by R-type instructions, `beq`, `bne` and `sw`.

---

## Control hazards and branch prediction

### Overview

| Instruction   | Resolved in | Prediction           | Penalty                          |
|---------------|-------------|----------------------|----------------------------------|
| `j`, `jal`    | FD          | Not needed; target is known when decoded | 0 cycles                 |
| `beq`, `bne`  | EX          | 2-bit BHT, made in FD | 0 if predicted correctly, 1 if mispredicted |
| `jr`          | EX          | None (always squashes) | 1 cycle                        |

### Branch history table

`BranchPredictor` has 64 two-bit saturating counters, indexed by `(PC+4)[7:2]`.
The same index is used for lookup and update, so this is equivalent to indexing
by the branch's own PC.

```
                taken            taken            taken
   ┌────────┐ ───────► ┌────────┐ ───────► ┌────────┐ ───────► ┌────────┐
   │   00   │          │   01   │          │   10   │          │   11   │
   │ strong │          │  weak  │          │  weak  │          │ strong │
   │   NT   │ ◄─────── │   NT   │ ◄─────── │   T    │ ◄─────── │   T    │
   └────────┘ not taken└────────┘ not taken└────────┘ not taken└────────┘
     predict not taken ◄──────────┘└──────────► predict taken
```

- **Reset:** every counter starts at `01` (weakly not taken).
- **Lookup (FD):** the counter's MSB is the prediction. If the FD instruction is a
  branch predicted taken, the next PC is the branch target, computed in FD by a
  second `ALU_BRANCH` as `PC+4 + (sext(imm) << 2)`.
- **Verify and update (EX):** the actual outcome is `Branch AND Zero`. The counter
  moves one step toward the outcome, saturating at `00` and `11`. The prediction
  travels with the branch in ID/EX (`PredTaken`).
- **Mispredict:** the instruction fetched after the branch, now in FD, is
  squashed (bubble into ID/EX). The PC is redirected to the branch target if the
  branch was taken, otherwise to the branch's PC+4.

Because hysteresis needs two consecutive wrong outcomes to flip a prediction,
loop back-branches mispredict only on the first iteration and on loop exit.

### Next-PC selection

`NextPC` chooses the next PC with this priority (highest first):

| # | Condition                           | Next PC                                    | Effect on FD instruction |
|---|-------------------------------------|--------------------------------------------|--------------------------|
| 1 | Branch in EX mispredicted           | taken ? EX branch target : EX PC+4         | squashed                 |
| 2 | `jr` in EX                          | rs (forwarded, via the ALU)                | squashed                 |
| 3 | Load-use stall                      | PC (hold)                                  | held                     |
| 4 | `j` / `jal` in FD                   | jump target                                | proceeds                 |
| 5 | Branch in FD predicted taken        | FD branch target                           | proceeds                 |
| 6 | Otherwise                           | PC + 4                                     | proceeds                 |

EX redirects have priority because the instruction in EX is older than the one
in FD. A stall and an EX redirect never happen together, because a stall needs
a `lw` in EX.

### Link register (`jal`)

`jal` redirects the PC in FD, but writes its return address through the normal
pipeline. The control unit sets `RegWrite` and `Link`. In EX, a mux replaces the
ALU result with PC+4 and the destination register with `$31`. The link value
then goes through MEM and WB like any other result, which means:

- it is written **in program order**, after any older instruction that writes `$31`;
- a `$31` read at any distance after the `jal` is covered by the normal
  forwarding paths and the register-file bypass, e.g. `jr $31` as the
  subroutine's first instruction;
- a squashed `jal` never writes `$31`, because the bubble clears its `RegWrite`.

---

## Module reference

| File                        | Entity            | Stage | Role |
|-----------------------------|-------------------|-------|------|
| `hdl/MIPS_top.vhd`          | `MIPS_top`        | –     | Top level: instances and pipeline wiring |
| `hdl/PC.vhd`                | `PC`              | FD    | Program counter; async reset and `start=0` → `0x0004_0000` |
| `hdl/ALU_PC.vhd`            | `ALU_PC`          | FD    | PC + 4 |
| `hdl/IMEM.vhd`              | `IMEM`            | FD    | Instruction ROM, loaded from `.mif` |
| `hdl/ControlUnit.vhd`       | `ControlUnit`     | FD    | Main decoder (includes `Link` for `jal`) |
| `hdl/GPR.vhd`               | `GPR`             | FD/WB | 32×32 register file, 2 read ports, 1 write port (WB), write-through bypass, debug read port |
| `hdl/Sign_Extend.vhd`       | `Sign_Extend`     | FD    | Sign-extends imm16; `LUICtrl` shifts it to the upper half |
| `hdl/ShiftLeftJUMP.vhd`     | `ShiftLeftJUMP`   | FD    | J/JAL target |
| `hdl/ALU_BRANCH.vhd`        | `ALU_BRANCH`      | FD, EX | Branch target `PC+4 + (imm << 2)`; one instance per stage |
| `hdl/HazardUnit.vhd`        | `HazardUnit`      | FD    | Load-use stall detection |
| `hdl/BranchPredictor.vhd`   | `BranchPredictor` | FD/EX | 64-entry 2-bit BHT |
| `hdl/NextPC.vhd`            | `NextPC`          | FD/EX | Next-PC priority mux, squash and mispredict signals |
| `hdl/IDEXReg.vhd`           | `IDEXReg`         | –     | ID/EX pipeline register with bubble input |
| `hdl/ForwardignUnit.vhd`    | `ForwardignUnit`  | EX    | Forwarding control |
| `hdl/ForwardingMUXes.vhd`   | `ForwardingMUXes` | EX    | Operand forwarding muxes |
| `hdl/ALU_Control.vhd`       | `ALU_Control`     | EX    | ALUOp + funct → ALU operation |
| `hdl/ALU.vhd`               | `ALU`             | EX    | ALU, HI/LO register, `Zero` flag (inverted for `bne`) |
| `hdl/Reg_Mux.vhd`           | `Reg_Mux`         | EX    | Destination register: rt or rd |
| `hdl/EXMEMReg.vhd`          | `EXMEMReg`        | –     | EX/MEM pipeline register |
| `hdl/DMEM.vhd`              | `DMEM`            | MEM   | Data RAM |
| `hdl/MEMWBReg.vhd`          | `MEMWBReg`        | –     | MEM/WB pipeline register |
| `hdl/Data_Memory.vhd`       | `Data_Memory`     | WB    | Write-back mux (ALU result / load data). Despite the name, it contains no memory. |

---

## Simulation

The flow uses open-source tools: **nvc** (default) or **GHDL**.

```sh
make -C scripts setup                    # check prerequisites
make -C scripts sim                      # compile, elaborate, run (10 µs)
make -C scripts sim WAVES=1              # also dump sim/nvc/tb.fst
make -C scripts sim PROGRAM=my.mif STOP_TIME=50us
make -C scripts waves                    # open in Surfer / GTKWave
```

| Output                 | Location            |
|------------------------|---------------------|
| Compiled libraries     | `comp/<sim>/work/`  |
| Compile/elab logs      | `comp/<sim>/logs/`  |
| Run directory, waveform| `sim/<sim>/`        |
| Simulation log         | `sim/<sim>/logs/`   |

**Testbench (`sim/TB.vhd`):**

- 25 MHz clock (40 ns period).
- `reset` is asserted for the first 10 ns.
- `start` rises at 50 ns.
- `$2` is shown on `readoutreg`.
- The testbench never ends on its own, so the run length is set by `STOP_TIME`.

**Programs:**

- `mem/imem.mif` (default): stores a value, calls an integer square-root-style
  subroutine through `jal`/`jr`, stores the results, then halts with `beq $0,$0,-1`.
- `sim/Instructions.coe`: a Fibonacci generator that writes the sequence to
  data memory. It is in Vivado COE format; convert it to one word per line to
  use it as `PROGRAM`.

---

## Known limitations

- **No exceptions or interrupts.** Overflow, unaligned accesses and undefined
  opcodes are not trapped; undefined opcodes execute as NOPs.
- **Small memories.** 256 words each, with address aliasing (see [Address map](#address-map)).

---

## Comparison with the Princeton branch

The `princeton` branch has the original design this one was converted from. Both
share the same 4-stage pipeline (FD → EX → MEM → WB), instruction subset,
forwarding unit and top-level ports. They differ in the memory system and in how
hazards and control flow are handled.

| Aspect | `harvard` (this branch) | `princeton` |
|--------|-------------------------|-------------|
| Memories | Separate 256×32 IMEM (ROM) and DMEM (RAM), synthesisable RTL | One shared 256×32 single-port RAM, synthesisable RTL |
| Code / data space | 256 / 256 words | 64 / 128 words (words 64–127 unreachable) |
| Memory arbitration | None needed: fetch and data access happen in parallel | `MemoryController` FSM pauses fetch for every `lw`/`sw` |
| `lw` / `sw` cost | No extra cycles (+1 stall only for load-use) | +2 / +1 cycles |
| Load-use | 1-cycle stall, then forwarded from WB | Unhandled: the next instruction gets the address |
| Memory instruction right after `lw` | Works | Not serviced (`lw` reads 0, `sw` is dropped) |
| Register read 3 instructions after its producer | Register-file bypass | Stale value |
| Store data | Forwarded | Not forwarded (must be produced ≥ 4 cycles earlier) |
| Branches | 2-bit predictor (64 entries) in FD, verified in EX, 1-cycle mispredict penalty | No prediction, resolved in MEM, 2 delay slots |
| Branch target | Standard MIPS: PC + 4 + (imm << 2) | One instruction short; wrong when the branch follows a redirect |
| `j` / `jal` | Redirect in FD, no penalty, no delay slots | Resolved in MEM, 2 delay slots |
| `jal` link | `$31` = PC + 4, written in WB in program order | `$31` = PC + 8, written from FD (an older `$31` write can overwrite it) |
| `jr` | Resolved in EX, wrong-path instruction squashed | Resolved in EX, 1 delay slot |
| Start-up | Word 0 executes | Word 0 is skipped (`EXHOLD` cycle) |
| Program file | `mem/imem.mif`; select another with `PROGRAM=` | `mem/SRAM_SP_WRAPPER.mif`; select another with `MIF=` |
| Synthesis | IMEM infers a distributed ROM, DMEM a distributed RAM | The shared memory infers one distributed RAM |

Because branch and jump behaviour differ (delay slots, target calculation, link
address), a program is not guaranteed to behave the same on both branches. The
NOP-padded default program gives the same results on both (`$2 = 2`, `$3 = 3`,
stored values 7, 2, 3). Two things differ: `$31` holds the different link
address, and the data lands at different word addresses (from word 0 here, from
word 128 on `princeton`).
