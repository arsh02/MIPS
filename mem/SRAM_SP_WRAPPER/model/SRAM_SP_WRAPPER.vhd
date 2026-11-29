-- Open-source behavioural model of the Vivado dist_mem_gen IP "SRAM_SP_WRAPPER".
--
-- The Xilinx sources in mem/SRAM_SP_WRAPPER are IEEE-1735 encrypted and cannot
-- be compiled by open-source tools, so this model stands in for them during
-- simulation. It matches the IP configuration (dist_mem_gen v8.0, C_MEM_TYPE=1):
--   * 256 x 32 single-port distributed RAM
--   * synchronous write on the rising clock edge when we = '1'
--   * asynchronous (combinational) read on spo
--   * initialised from SRAM_SP_WRAPPER.mif (one binary word per line),
--     remaining words default to zero
--
-- Simulation only; not intended for synthesis.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity SRAM_SP_WRAPPER is
  generic (
    INIT_FILE : string := "SRAM_SP_WRAPPER.mif"   -- resolved relative to the run directory
  );
  port (
    a   : in  std_logic_vector(7 downto 0);
    d   : in  std_logic_vector(31 downto 0);
    clk : in  std_logic;
    we  : in  std_logic;
    spo : out std_logic_vector(31 downto 0)
  );
end SRAM_SP_WRAPPER;

architecture behav of SRAM_SP_WRAPPER is

  constant DEPTH : natural := 256;
  type ram_t is array (0 to DEPTH - 1) of std_logic_vector(31 downto 0);

  impure function load_mif (name : string) return ram_t is
    file     f    : text;
    variable stat : file_open_status;
    variable l    : line;
    variable word : bit_vector(31 downto 0);
    variable ok   : boolean;
    variable ram  : ram_t   := (others => (others => '0'));
    variable i    : natural := 0;
  begin
    file_open(stat, f, name, read_mode);
    if stat /= open_ok then
      report "SRAM_SP_WRAPPER: cannot open '" & name & "', memory starts zeroed"
        severity warning;
      return ram;
    end if;
    while not endfile(f) and i < DEPTH loop
      readline(f, l);
      read(l, word, ok);
      if ok then
        ram(i) := to_stdlogicvector(word);
        i      := i + 1;
      end if;
    end loop;
    file_close(f);
    return ram;
  end function;

begin

  -- The memory is a process variable loaded on the first delta cycle, so the
  -- .mif is read at run time from the simulation directory (some simulators
  -- evaluate signal initialisers during elaboration, in another directory).
  ram_proc : process (clk, a)
    variable ram    : ram_t;
    variable loaded : boolean := false;
  begin
    if not loaded then
      ram    := load_mif(INIT_FILE);
      loaded := true;
    end if;

    -- synchronous write
    if rising_edge(clk) and we = '1' then
      if is_x(a) then
        report "SRAM_SP_WRAPPER: write with unknown address ignored" severity warning;
      else
        ram(to_integer(unsigned(a))) := d;
      end if;
    end if;

    -- asynchronous read (re-evaluated on address change and after a write)
    if is_x(a) then
      spo <= (others => 'X');
    else
      spo <= ram(to_integer(unsigned(a)));
    end if;
  end process;

end behav;
