-- Data memory (Harvard architecture).
--
-- Accessed in the MEM stage, independently of instruction fetch:
--   * synchronous write on the rising clock edge when we = '1' (SW)
--   * asynchronous read; the value is captured by the MEM/WB register (LW)
-- Starts zeroed. Infers a distributed RAM in synthesis.

library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;

entity DMEM is
  generic (
    ADDR_WIDTH : natural := 8                -- 2**ADDR_WIDTH words
  );
  port (
    clk   : in  std_logic;
    we    : in  std_logic;
    addr  : in  std_logic_vector(ADDR_WIDTH - 1 downto 0);   -- word address
    wdata : in  std_logic_vector(31 downto 0);
    rdata : out std_logic_vector(31 downto 0)
  );
end DMEM;

architecture rtl of DMEM is

  type ram_t is array (0 to 2**ADDR_WIDTH - 1) of std_logic_vector(31 downto 0);
  signal ram : ram_t := (others => (others => '0'));

begin

  process (clk)
  begin
    if rising_edge(clk) then
      if we = '1' then
        ram(to_integer(unsigned(addr))) <= wdata;
      end if;
    end if;
  end process;

  rdata <= ram(to_integer(unsigned(addr)));

end rtl;
