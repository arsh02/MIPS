-- Shared-memory controller (Princeton architecture).
--
-- Arbitrates the single-port memory between instruction fetch and data access.
-- It sees a LW/SW when it reaches EX (ID/EX MemRead = '0', active low;
-- MemWrite tells SW from LW) and, while the memory serves data, feeds NOPs to
-- decode (InstrOut = 0) and holds the PC (PCstart = '0').
--
--   LOAD    wait for start
--   EXHOLD  one start-up cycle (word 0 is fetched but not executed)
--   EXE     fetch at "00" & PC(7:2), instruction to decode
--   LWHOLD  LW in MEM: read data word, capture it in the Data register
--   LWMEM   LW in WB: Data drives the write-back mux
--   SWMEM   SW in MEM: write the data word
--
-- Address map: instructions at words 0-63 ("00" & PC(7:2)),
-- data at words 128-255 ('1' & address(8:2)).
-- Cost: LW +2 cycles, SW +1 cycle. LWHOLD does not check ID/EX, so a LW or SW
-- immediately after a LW is not serviced. CSxI is not connected to the memory.

-- Single shared memory for instructions and data (Princeton / von Neumann).

library IEEE;
use IEEE.STD_LOGIC_1164.all;
use ieee.std_logic_unsigned.all;
use IEEE.numeric_std.all;



entity MemoryController is
  port (clk       : in  std_logic;
        reset     : in  std_logic;
        start     : in  std_logic;
        MemRead   : in  std_logic;
        MemWrite  : in  std_logic;
        DataIn    : in  std_logic_vector (31 downto 0);
        DataAddr  : in  std_logic_vector (7 downto 0);
        PCin      : in  std_logic_vector(7 downto 0);
        Input     : in  std_logic_vector(31 downto 0);
        InstrOut  : out std_logic_vector(31 downto 0);
        DataOut   : out std_logic_vector(31 downto 0);
        DO        : out std_logic_vector (31 downto 0);
        Addr      : out std_logic_vector (7 downto 0);
        CSxI      : out std_logic;
        WExI      : out std_logic;
        PCstart   : out std_logic
        );
end MemoryController;

architecture Behavioral of MemoryController is
  type   state is (LOAD , EXE , EXHOLD, LWMEM, LWHOLD, SWMEM);
  signal currentstate, nextstate : state;

  signal instrcounter, instrcounternext                 : integer;
  signal addrcounter, addrcounternext                   : std_logic_vector(7 downto 0);
  signal PCdiv                                          : std_logic_vector(7 downto 0);
  signal MemDataAddr                                    : std_logic_vector(7 downto 0);
  signal Data, Datanext                               : std_logic_vector(31 downto 0);
  signal Instr1, Instr2, Instr3, Instr4                 : std_logic_vector(7 downto 0);
  signal Instr1next, Instr2next, Instr3next, Instr4next : std_logic_vector(7 downto 0);
  signal addrflag                                       : std_logic;

begin
  PCdiv       <= "00" & PCin (7 downto 2);
  MemDataAddr <= '1' & DataAddr (6 downto 0);
  process(clk, reset)
  begin
    if (reset = '1') then
      Data        <= (others => '0');
      currentstate <= LOAD;
    elsif(rising_edge(clk)) then

      Data        <= Datanext;
      currentstate <= nextstate;
    end if;
  end process;








  
  
  process (currentstate, Start, PCdiv, DataAddr, MemRead, MemWrite, DataIn,
           MemDataAddr, addrcounter, Input, Data)
  begin
    nextstate <= currentstate;
    CSxI      <= '1';
    WExI      <= '0';
    PCstart   <= '0';
    InstrOut  <= (others => '0');
    DataOut   <= (others => '0');
    DO        <= (others => '0');
    Addr      <= (others => '0');
    Datanext <= Data;
    case (currentstate) is
      
      when LOAD => CSxI <= '0';         -- Idle: wait for start (program is preloaded from the .mif)
                   WExI     <= '0';
--                   DO       <= Instr;
--                   Addr     <= addrcounter;
--                   InstrOut <= (others => '0');

                   if (Start = '1') then
                     nextstate <= EXHOLD;
                   else
                     nextstate <= LOAD;
                   end if;
                   
      when EXHOLD => CSxI <= '0';  -- Start-up: fetch word 0 but send a NOP to decode
                     WExI     <= '0';
                     PCstart  <= '1';
                     Addr     <= PCdiv;
                     InstrOut <= (others => '0');

                     nextstate <= EXE;
                     
      when EXE => CSxI <= '0';  -- Execute: fetch instructions from memory
                  WExI     <= '0';
                  PCstart  <= '1';
                  Addr     <= PCdiv;
                  InstrOut <= Input;

                  if (MemRead = '0' and MemWrite = '0') then
                    nextstate <= LWHOLD;
                  elsif (MemRead = '0' and MemWrite = '1') then
                    nextstate <= SWMEM;
                  else
                    nextstate <= EXE;
                  end if;
                  
      when LWHOLD => CSxI <= '0';  -- LW in MEM: read the data word into the Data register
                     WExI     <= '0';
                     PCstart  <= '0';
                     Addr     <= MemDataAddr;
                     DataOut  <= (others => '0');
                     Datanext <= Input;

                     nextstate <= LWMEM;
                     
      when LWMEM => CSxI <= '1';  -- LW in WB: Data register drives the write-back mux
                    WExI    <= '0';
                    PCstart <= '0';
                    Addr    <= MemDataAddr;
                    DataOut <= Data;

                    if (MemRead = '0' and MemWrite = '0') then
                      nextstate <= LWHOLD;
                    elsif (MemRead = '0' and MemWrite = '1') then
                      nextstate <= SWMEM;
                    else
                      nextstate <= EXE;
                    end if;
                    
      when SWMEM => CSxI <= '0';  -- SW in MEM: write the data word to memory
                    WExI    <= '1';
                    PCstart <= '0';
                    Addr    <= MemDataAddr;
                    DO      <= DataIn;

                    if (MemRead = '0' and MemWrite = '0') then
                      nextstate <= LWHOLD;
                    elsif (MemRead = '0' and MemWrite = '1') then
                      nextstate <= SWMEM;
                    else
                      nextstate <= EXE;
                    end if;
                    
      when others => nextstate <= currentstate;  -- Default case
                     CSxI     <= '1';
                     WExI     <= '1';
                     PCstart  <= '0';
                     InstrOut <= (others => '0');
                     DataOut  <= (others => '0');
                     DO       <= (others => '0');
                     Addr     <= (others => '0');
                     
    end case;

  end process;
  
  


end Behavioral;

