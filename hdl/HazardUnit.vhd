-- Load-use hazard detection.
--
-- A LW in EX produces its data only after the MEM stage, too late to forward
-- to an instruction that needs it in the very next cycle. When the instruction
-- in the fetch/decode (FD) stage reads the register being loaded, the pipeline
-- stalls for one cycle: the PC and FD instruction are held and a bubble is
-- inserted into ID/EX. The value is then forwarded from WB.
--
-- Only registers an instruction actually reads are checked, so e.g. LUI or J
-- never cause a false stall:
--   rs is read by everything except J, JAL and LUI
--   rt is read by R-type, BEQ, BNE and SW

library IEEE;
use IEEE.STD_LOGIC_1164.all;

entity HazardUnit is
  port (
    IDEXMemtoReg : in  std_logic;                      -- '1' only for LW
    IDEXRt       : in  std_logic_vector(4 downto 0);   -- LW destination
    FDOpcode     : in  std_logic_vector(5 downto 0);
    FDRs         : in  std_logic_vector(4 downto 0);
    FDRt         : in  std_logic_vector(4 downto 0);
    Stall        : out std_logic
  );
end HazardUnit;

architecture Behavioral of HazardUnit is
  signal uses_rs, uses_rt : std_logic;
begin

  uses_rs <= '0' when FDOpcode = "000010"     -- j
                   or FDOpcode = "000011"     -- jal
                   or FDOpcode = "001111"     -- lui
             else '1';

  uses_rt <= '1' when FDOpcode = "000000"     -- R-type
                   or FDOpcode = "000100"     -- beq
                   or FDOpcode = "000101"     -- bne
                   or FDOpcode = "101011"     -- sw
             else '0';

  Stall <= '1' when IDEXMemtoReg = '1' and IDEXRt /= "00000" and
                    ((uses_rs = '1' and IDEXRt = FDRs) or
                     (uses_rt = '1' and IDEXRt = FDRt))
           else '0';

end Behavioral;
