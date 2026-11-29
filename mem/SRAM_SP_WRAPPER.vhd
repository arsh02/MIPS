-- Shared instruction/data memory (Princeton architecture), synthesisable RTL.
--
-- 256 x 32 single-port RAM holding both the program and the data:
--   * synchronous write on the rising clock edge when we = '1'
--   * asynchronous (combinational) read on spo
--   * initial contents from INIT_FILE, one 32-bit binary word per line
--     starting at word 0; words past the end of the file are zero
-- Infers a distributed (LUT) RAM. The initial contents are computed by an
-- impure function at elaboration, the RAM-initialisation pattern used in
-- Vivado's VHDL templates, so the same file serves simulation and synthesis.
--
-- Keeps the entity name, ports and behaviour of the original Vivado
-- dist_mem_gen IP "SRAM_SP_WRAPPER" (dist_mem_gen v8.0, C_MEM_TYPE=1), so
-- MIPS_top instantiates it unchanged. Address map, as used by
-- MemoryController: instructions at words 0-63, data at words 128-255.

library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;
use STD.TEXTIO.all;

entity SRAM_SP_WRAPPER is
  generic (
    INIT_FILE : string := "SRAM_SP_WRAPPER.mif"   -- relative to the elaboration / synthesis directory
  );
  port (
    a   : in  std_logic_vector(7 downto 0);
    d   : in  std_logic_vector(31 downto 0);
    clk : in  std_logic;
    we  : in  std_logic;
    spo : out std_logic_vector(31 downto 0)
  );
end SRAM_SP_WRAPPER;

architecture rtl of SRAM_SP_WRAPPER is

  constant DEPTH : natural := 256;
  type ram_t is array (0 to DEPTH - 1) of std_logic_vector(31 downto 0);

  impure function init_ram (name : string) return ram_t is
    file     f    : text open read_mode is name;
    variable l    : line;
    variable word : bit_vector(31 downto 0);
    variable ram  : ram_t := (others => (others => '0'));
  begin
    for i in ram_t'range loop
      exit when endfile(f);
      readline(f, l);
      read(l, word);
      ram(i) := to_stdlogicvector(word);
    end loop;
    return ram;
  end function;

  signal ram : ram_t := init_ram(INIT_FILE);

begin

  process (clk)
  begin
    if rising_edge(clk) then
      if we = '1' then
        ram(to_integer(unsigned(a))) <= d;
      end if;
    end if;
  end process;

  spo <= ram(to_integer(unsigned(a)));

end rtl;
