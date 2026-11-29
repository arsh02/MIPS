-- Instruction memory (Harvard architecture).
--
-- Read-only, asynchronous read: the instruction for the current PC is
-- available in the same cycle and decoded directly by the ID stage.
-- Contents are loaded from INIT_FILE (one 32-bit binary word per line);
-- words past the end of the file are zero (NOP).
-- Infers a distributed ROM in synthesis.

library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;
use STD.TEXTIO.all;

entity IMEM is
  generic (
    ADDR_WIDTH : natural := 8;               -- 2**ADDR_WIDTH words
    INIT_FILE  : string  := "imem.mif"       -- resolved relative to the run directory
  );
  port (
    addr  : in  std_logic_vector(ADDR_WIDTH - 1 downto 0);   -- word address (PC >> 2)
    instr : out std_logic_vector(31 downto 0)
  );
end IMEM;

architecture rtl of IMEM is

  type rom_t is array (0 to 2**ADDR_WIDTH - 1) of std_logic_vector(31 downto 0);

  impure function load_rom (name : string) return rom_t is
    file     f    : text;
    variable stat : file_open_status;
    variable l    : line;
    variable word : bit_vector(31 downto 0);
    variable ok   : boolean;
    variable rom  : rom_t   := (others => (others => '0'));
    variable i    : natural := 0;
  begin
    file_open(stat, f, name, read_mode);
    if stat /= open_ok then
      report "IMEM: cannot open '" & name & "', memory is all NOPs" severity warning;
      return rom;
    end if;
    while not endfile(f) and i < rom'length loop
      readline(f, l);
      read(l, word, ok);
      if ok then
        rom(i) := to_stdlogicvector(word);
        i      := i + 1;
      end if;
    end loop;
    file_close(f);
    return rom;
  end function;

  constant ROM : rom_t := load_rom(INIT_FILE);

begin

  instr <= ROM(to_integer(unsigned(addr)));

end rtl;
