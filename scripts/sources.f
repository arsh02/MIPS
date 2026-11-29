# RTL source list for the open-source flow, in compile order.
# Paths are relative to the repository root. '#' starts a comment.

# --- Design (Harvard: separate instruction and data memories) ---
hdl/IMEM.vhd
hdl/DMEM.vhd
hdl/HazardUnit.vhd
hdl/BranchPredictor.vhd
hdl/NextPC.vhd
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
hdl/MEMWBReg.vhd
hdl/PC.vhd
hdl/Reg_Mux.vhd
hdl/ShiftLeftJUMP.vhd
hdl/Sign_Extend.vhd
hdl/MIPS_top.vhd

# --- Testbench ---
sim/TB.vhd
