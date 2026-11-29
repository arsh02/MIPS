# RTL source list for the open-source flow, in compile order.
# Paths are relative to the repository root. '#' starts a comment.

# --- Memory model (open-source stand-in for the encrypted Xilinx IP) ---
mem/SRAM_SP_WRAPPER/model/SRAM_SP_WRAPPER.vhd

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
hdl/MUXAfterIM.vhd
hdl/MUXBranch.vhd
hdl/MUX_JUMP.vhd
hdl/MemoryController.vhd
hdl/PC.vhd
hdl/PCIMMux.vhd
hdl/Reg_Mux.vhd
hdl/ShiftLeftJUMP.vhd
hdl/Sign_Extend.vhd
hdl/MIPS_top.vhd

# --- Testbench ---
sim/TB.vhd
