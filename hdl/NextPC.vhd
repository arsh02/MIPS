-- Next-PC selection and control-hazard handling.
--
-- Pipeline: FD (fetch + decode) -> EX -> MEM -> WB. Control flow is handled
-- without delay slots:
--   * J / JAL      target known in FD, redirect immediately (no penalty)
--   * BEQ / BNE    predicted in FD by the 2-bit predictor and verified in EX;
--                  a misprediction squashes the FD instruction (1-cycle penalty)
--   * JR           target (rs) known in EX; squashes the FD instruction
--
-- Priority (highest first): EX redirect (mispredict / JR), load-use stall,
-- FD jump, FD predicted-taken branch, PC + 4.

library IEEE;
use IEEE.STD_LOGIC_1164.all;

entity NextPC is
  port (
    PC             : in  std_logic_vector(31 downto 0);
    PC4            : in  std_logic_vector(31 downto 0);   -- PC + 4 of FD instruction
    Stall          : in  std_logic;                       -- load-use stall
    -- FD stage
    FDJump         : in  std_logic;
    FDJumpTarget   : in  std_logic_vector(31 downto 0);
    FDBranch       : in  std_logic;
    FDPredTaken    : in  std_logic;
    FDBranchTarget : in  std_logic_vector(31 downto 0);
    -- EX stage
    EXBranch       : in  std_logic;
    EXTaken        : in  std_logic;                       -- actual outcome
    EXPredTaken    : in  std_logic;                       -- prediction made in FD
    EXPC4          : in  std_logic_vector(31 downto 0);
    EXBranchTarget : in  std_logic_vector(31 downto 0);
    EXJR           : in  std_logic;
    EXJRTarget     : in  std_logic_vector(31 downto 0);
    -- outputs
    PCNext         : out std_logic_vector(31 downto 0);
    Flush          : out std_logic;                       -- squash FD instruction
    Mispredict     : out std_logic
  );
end NextPC;

architecture Behavioral of NextPC is
  signal mispredict_i : std_logic;
begin

  mispredict_i <= EXBranch and (EXTaken xor EXPredTaken);
  Mispredict   <= mispredict_i;
  Flush        <= mispredict_i or EXJR;

  process (PC, PC4, Stall, FDJump, FDJumpTarget, FDBranch, FDPredTaken,
           FDBranchTarget, EXTaken, EXPC4, EXBranchTarget, EXJR, EXJRTarget,
           mispredict_i)
  begin
    if mispredict_i = '1' then
      if EXTaken = '1' then
        PCNext <= EXBranchTarget;
      else
        PCNext <= EXPC4;
      end if;
    elsif EXJR = '1' then
      PCNext <= EXJRTarget;
    elsif Stall = '1' then
      PCNext <= PC;
    elsif FDJump = '1' then
      PCNext <= FDJumpTarget;
    elsif FDBranch = '1' and FDPredTaken = '1' then
      PCNext <= FDBranchTarget;
    else
      PCNext <= PC4;
    end if;
  end process;

end Behavioral;
