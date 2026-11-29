-- 2-bit saturating-counter branch predictor (branch history table).
--
-- 2**IDX_BITS counters indexed by PC+4 bits (IDX_BITS+1 downto 2); the same
-- indexing is used for lookup and update, so it is equivalent to indexing by
-- the branch PC.
--
--   counter  state                 prediction
--     00     strongly not taken    not taken
--     01     weakly not taken      not taken   (reset value)
--     10     weakly taken          taken
--     11     strongly taken        taken
--
-- Lookup is combinational in the fetch/decode stage. The counter is updated
-- when the branch resolves in EX: incremented if taken, decremented if not,
-- saturating at 11 / 00.

library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;

entity BranchPredictor is
  generic (
    IDX_BITS : natural := 6                            -- 64 entries
  );
  port (
    clk, reset : in  std_logic;
    -- lookup (FD stage)
    LookupPC4  : in  std_logic_vector(31 downto 0);
    PredTaken  : out std_logic;
    -- update (EX stage)
    UpdateEn   : in  std_logic;
    UpdatePC4  : in  std_logic_vector(31 downto 0);
    Taken      : in  std_logic
  );
end BranchPredictor;

architecture Behavioral of BranchPredictor is
  type bht_t is array (0 to 2**IDX_BITS - 1) of unsigned(1 downto 0);
  signal bht : bht_t;

  function idx (pc4 : std_logic_vector(31 downto 0)) return natural is
  begin
    return to_integer(unsigned(pc4(IDX_BITS + 1 downto 2)));
  end function;
begin

  PredTaken <= bht(idx(LookupPC4))(1);

  process (clk, reset)
    variable c : unsigned(1 downto 0);
  begin
    if reset = '1' then
      bht <= (others => "01");
    elsif rising_edge(clk) then
      if UpdateEn = '1' then
        c := bht(idx(UpdatePC4));
        if Taken = '1' and c /= "11" then
          bht(idx(UpdatePC4)) <= c + 1;
        elsif Taken = '0' and c /= "00" then
          bht(idx(UpdatePC4)) <= c - 1;
        end if;
      end if;
    end if;
  end process;

end Behavioral;
