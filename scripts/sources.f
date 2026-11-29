# RTL source list for the open-source flow, in compile order.
# Paths are relative to the repository root. '#' starts a comment.

# --- Shared instruction/data memory (synthesisable RAM, initialised from the .mif) ---
mem/SRAM_SP_WRAPPER.vhd

# --- Design ---
hdl/ALU.vhd
hdl/ALU_BRANCH.vhd
hdl/ALU_Control.vhd
hdl/ALU_PC.vhd
hdl/ControlUnit.vhd
hdl/Data_Memory.vhd
hdl/EXMEMReg.vhd
hdl/ForwardignUnit.vhd
hdl/ForwardingMUXes.vhd
hdl/GPR.vhd
hdl/IDEXReg.vhd
hdl/IFIDReg.vhd
hdl/JALMUX.vhd
hdl/JRMUX.vhd
hdl/MEMWBReg.vhd
hdl/MUXBranch.vhd
hdl/MUX_JUMP.vhd
hdl/MemoryController.vhd
hdl/PC.vhd
hdl/Reg_Mux.vhd
hdl/ShiftLeftJUMP.vhd
hdl/Sign_Extend.vhd
hdl/MIPS_top.vhd

# --- Testbench ---
sim/TB.vhd
