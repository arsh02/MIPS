library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use ieee.numeric_std.all;
use ieee.std_logic_unsigned.all;

entity MIPS_top is
  Port (
        clk, reset  :   in  std_logic;
        start       :   in  std_logic;
        regselbit   :   in  std_logic_vector(4 downto 0); 
        readoutreg  :   out std_logic_vector(31 downto 0);
        clk_out     :   out std_logic
        );  
end MIPS_top;

architecture Behavioral of MIPS_top is

component ALU is
    Port ( clk, reset   : in std_logic;
           sdata1       : in std_logic_vector (31 downto 0);
           sdata2       : in std_logic_vector (31 downto 0);
           Sign_Extended: in std_logic_vector (31 downto 0);           
           shamt        : in std_logic_vector (4 downto 0);
           alu_control  : in std_logic_vector (3 downto 0);
           ALUSrc       : in std_logic;
           alu_result   : out std_logic_vector (31 downto 0);
		   BNECtrl      : in std_logic;	
           Zero         : out std_logic
           );           
end component;

component ALU_Control is
    Port (  ALUOp   : in std_logic_vector(1 downto 0);
            Funct   : in std_logic_vector(5 downto 0);
            ALUCtrl : out std_logic_vector(3 downto 0)
         );
end component;

component GPR is
  Port (clk, reset  : in std_logic;
        RegWrite    : in std_logic;
        readreg1    : in std_logic_vector (4 downto 0);
        readreg2    : in std_logic_vector (4 downto 0);
        writereg    : in std_logic_vector (4 downto 0);
        writedata   : in std_logic_vector (31 downto 0);
        reg1data    : out std_logic_vector (31 downto 0);
        reg2data    : out std_logic_vector (31 downto 0);
        regselbit   : in std_logic_vector (4 downto 0);
        readoutreg  : out std_logic_vector (31 downto 0)       
        );      
end component;

component Reg_Mux is
  Port (SrcReg  : in std_logic_vector(4 downto 0);
        DstReg  : in std_logic_vector(4 downto 0);
        RegDst  : in std_logic;
        WriteReg: out std_logic_vector(4 downto 0)
   );
end component;



component PC is
    Port ( clk, reset   : in  STD_LOGIC;
           PCin         : in  STD_LOGIC_VECTOR (31 downto 0);
           PCout        : out  STD_LOGIC_VECTOR (31 downto 0);
	   start	: in	STD_LOGIC
           );
end component;

component ALU_PC is
  Port (PC_in   : in std_logic_vector(31 downto 0);
        start   : in std_logic;
        PC_out  : out std_logic_vector(31 downto 0)     
  );
end component;

component ALU_BRANCH is
      Port (PCin            : in    std_logic_vector(31 downto 0); 
            ExtendedIn      : in    std_logic_vector(31 downto 0);
            BranchAddResult : out   std_logic_vector(31 downto 0) 
   );
end component;

component Data_Memory is
  Port( MemtoReg        : in std_logic;
        MemDatain       : in std_logic_vector(31 downto 0);
        ALUResult       : in std_logic_vector(31 downto 0);    
        Dataout         : out std_logic_vector(31 downto 0)      
        );
end component;

-- Hazard detection, branch prediction and next-PC selection
component HazardUnit is
  port (
    IDEXMemtoReg : in  std_logic;
    IDEXRt       : in  std_logic_vector(4 downto 0);
    FDOpcode     : in  std_logic_vector(5 downto 0);
    FDRs         : in  std_logic_vector(4 downto 0);
    FDRt         : in  std_logic_vector(4 downto 0);
    Stall        : out std_logic
  );
end component;

component BranchPredictor is
  generic (
    IDX_BITS : natural := 6
  );
  port (
    clk, reset : in  std_logic;
    LookupPC4  : in  std_logic_vector(31 downto 0);
    PredTaken  : out std_logic;
    UpdateEn   : in  std_logic;
    UpdatePC4  : in  std_logic_vector(31 downto 0);
    Taken      : in  std_logic
  );
end component;

component NextPC is
  port (
    PC             : in  std_logic_vector(31 downto 0);
    PC4            : in  std_logic_vector(31 downto 0);
    Stall          : in  std_logic;
    FDJump         : in  std_logic;
    FDJumpTarget   : in  std_logic_vector(31 downto 0);
    FDBranch       : in  std_logic;
    FDPredTaken    : in  std_logic;
    FDBranchTarget : in  std_logic_vector(31 downto 0);
    EXBranch       : in  std_logic;
    EXTaken        : in  std_logic;
    EXPredTaken    : in  std_logic;
    EXPC4          : in  std_logic_vector(31 downto 0);
    EXBranchTarget : in  std_logic_vector(31 downto 0);
    EXJR           : in  std_logic;
    EXJRTarget     : in  std_logic_vector(31 downto 0);
    PCNext         : out std_logic_vector(31 downto 0);
    Flush          : out std_logic;
    Mispredict     : out std_logic
  );
end component;

-- Harvard architecture: separate instruction and data memories
component IMEM is
  generic (
    ADDR_WIDTH : natural := 8;
    INIT_FILE  : string  := "imem.mif"
  );
  port (
    addr  : in  std_logic_vector(ADDR_WIDTH - 1 downto 0);
    instr : out std_logic_vector(31 downto 0)
  );
end component;

component DMEM is
  generic (
    ADDR_WIDTH : natural := 8
  );
  port (
    clk   : in  std_logic;
    we    : in  std_logic;
    addr  : in  std_logic_vector(ADDR_WIDTH - 1 downto 0);
    wdata : in  std_logic_vector(31 downto 0);
    rdata : out std_logic_vector(31 downto 0)
  );
end component;

component Sign_Extend is
  Port (instr   : in    std_logic_vector(15 downto 0);
        LUICtrl : in    std_logic;
        extended: out   std_logic_vector(31 downto 0)  
  );
end component;

component ControlUnit is
	Port (	InstructionIn	:	in	std_logic_vector (5 downto 0);
			RegDst			:	out	std_logic;
			Branch			:	out	std_logic;
			Jump			:	out	std_logic;
			MemRead			:	out	std_logic;
			MemtoReg		:	out	std_logic;
			ALUOp			:	out	std_logic_vector (1 downto 0);
			MemWrite		:	out	std_logic;
			ALUSrc			:	out	std_logic;
			LUICtrl         	:   	out 	std_logic;
			RegWrite		:	out	std_logic;
		    	BNECtrl         	:   	out 	std_logic;
            Link            :   out std_logic	
					
	);
end component;



component ShiftLeftJUMP is
    Port (
            InstrionIn  :   in      std_logic_vector ( 25 downto 0 );
            PC4         :   in      std_logic_vector ( 3 downto 0  );
            JumpAddr    :   out     std_logic_vector ( 31 downto 0  )
        );
end component;




component ForwardignUnit is
    Port ( 
            EXWriteReg          :   in  std_logic_vector ( 4  downto 0 );
            WBEXWriteReg        :   in  std_logic_vector ( 4  downto 0 );
            IDEXInstructionRT   :   in  std_logic_vector ( 4  downto 0 );
            IDEXInstructionRS   :   in  std_logic_vector ( 4  downto 0 );
            EXRegWrite          :   in  std_logic;
            WBEXRegWrite        :   in  std_logic;
            ForwardA            :   out std_logic_vector  (1  downto 0);
            ForwardB            :   out std_logic_vector  (1  downto 0)             
         );
end component;


component ForwardingMUXes is
    Port ( 
            ForwardA            :   in  std_logic_vector ( 1  downto 0 );
            ForwardB            :   in  std_logic_vector ( 1  downto 0 );
            WBMUXDataoutout     :   in  std_logic_vector ( 31 downto 0 );
            IDEXreg1data        :   in  std_logic_vector ( 31 downto 0 );
            IDEXreg2data        :   in  std_logic_vector ( 31 downto 0 );
            EXaluresult         :   in  std_logic_vector ( 31 downto 0 );
            ALUOperand1         :   out std_logic_vector ( 31 downto 0 );
            ALUOperand2         :   out std_logic_vector ( 31 downto 0 )
         );
end component;

component EXMEMReg is
    Port ( 
            clk, reset          :   in  std_logic;
            Zero                :   in  std_logic;
            BranchPCout         :   in  std_logic_vector ( 31 downto 0);
            aluresult           :   in  std_logic_vector ( 31 downto 0);
            sdata2              :   in  std_logic_vector ( 31 downto 0);
            WriteReg            :   in  std_logic_vector ( 4  downto 0);
            JumpAddr            :   in  std_logic_vector ( 31 downto 0);
            IDEXBranch          :   in  std_logic;
            IDEXJump            :   in  std_logic;
            IDEXMemRead         :   in  std_logic;
            IDEXMemWrite        :   in  std_logic;
            IDEXMemtoReg        :   in  std_logic;         
            IDEXRegWrite        :   in  std_logic;
            EXZero              :   out std_logic;
            EXBranchPCout       :   out std_logic_vector ( 31 downto 0);
            EXaluresult         :   out std_logic_vector ( 31 downto 0);
            EXsdata2            :   out std_logic_vector ( 31 downto 0);
            EXJumpAddr          :   out std_logic_vector ( 31 downto 0);
            EXWriteReg          :   out std_logic_vector ( 4  downto 0);
            EXBranch            :   out std_logic;
            EXJump              :   out std_logic;
            EXMemRead           :   out std_logic;
            EXMemWrite          :   out std_logic;
            EXMemtoReg          :   out std_logic;         
            EXRegWrite          :   out std_logic
         );
end component;

component IDEXReg is
    Port (
            clk, reset          :   in  std_logic;
            Bubble              :   in  std_logic;
            PredTaken           :   in  std_logic;
            Link                :   in  std_logic;
            IFIDregPCOut        :   in  std_logic_vector (31 downto 0);
            reg1data            :   in  std_logic_vector (31 downto 0);
            reg2data            :   in  std_logic_vector (31 downto 0);
            extended            :   in  std_logic_vector (31 downto 0);
            InstructionRT       :   in  std_logic_vector (4  downto 0);
            InstructionRS       :   in  std_logic_vector (4  downto 0);
            InstructionRDst     :   in  std_logic_vector (4  downto 0);
	    shamt		:   in  std_logic_vector (4 downto 0);
            IntructionJump      :   in  std_logic_vector (25 downto 0);
            RegDst              :	in	std_logic;
            Branch              :   in  std_logic;
            Jump                :   in  std_logic;
            MemRead             :   in  std_logic;
            MemtoReg            :   in  std_logic;
            ALUOp               :   in  std_logic_vector (1 downto 0);
            MemWrite            :   in  std_logic;
            ALUSrc              :   in  std_logic;            
            RegWrite            :   in  std_logic;
            BNECtrl             :   in  std_logic;
            IDEXregPCOut        :   out std_logic_vector (31 downto 0);
            IDEXreg1data        :   out std_logic_vector (31 downto 0);
            IDEXreg2data        :   out std_logic_vector (31 downto 0);
            IDEXextended        :   out std_logic_vector (31 downto 0);
            IDEXInstructionRT   :   out std_logic_vector (4  downto 0);
            IDEXInstructionRDst :   out std_logic_vector (4  downto 0);
	        IDEXShamt   	    :   out std_logic_vector (4  downto 0);
            IDEXInstructionRS   :   out  std_logic_vector (4  downto 0);
            IDEXIntructionJump  :   out std_logic_vector (25 downto 0);       
            IDEXRegDst          :   out std_logic;
            IDEXBranch          :   out std_logic;
            IDEXJump            :   out std_logic;
            IDEXMemRead         :   out std_logic;
            IDEXMemtoReg        :   out std_logic;
            IDEXALUOp           :   out std_logic_vector (1 downto 0);
            IDEXMemWrite        :   out std_logic;
            IDEXALUSrc          :   out std_logic;            
            IDEXRegWrite        :   out std_logic;
            IDEXBNECtrl         :   out std_logic;
            IDEXPredTaken       :   out std_logic;
            IDEXLink            :   out std_logic
     );
end component;



component MEMWBReg is
    Port (
            clk, reset          :   in  std_logic;
            ALUResult           :   in  std_logic_vector ( 31 downto 0 );    
              DMDataout           :   in  std_logic_vector ( 31 downto 0 );
            EXWriteReg          :   in  std_logic_vector ( 4  downto 0 );
            EXMemtoReg          :   in  std_logic;         
            EXRegWrite          :   in  std_logic;
            WBALUResult         :   out std_logic_vector ( 31 downto 0 );    
              WBDMDataout         :   out std_logic_vector ( 31 downto 0 );
            WBEXWriteReg        :   out std_logic_vector ( 4  downto 0 );
            WBEXMemtoReg        :   out std_logic;         
            WBEXRegWrite        :   out std_logic
         );
end component;














  
    signal  PC4toIFIDRegSig             :   std_logic_vector ( 31 downto 0 );
    signal  PC4fromIDEXRegSig           :   std_logic_vector ( 31 downto 0 );
    signal  PC4fromALUBranchSig         :   std_logic_vector ( 31 downto 0 );
    signal  PC4fromEXMEMRegSig          :   std_logic_vector ( 31 downto 0 );
    signal  PCtoIMSig                   :   std_logic_vector ( 31 downto 0 );
    signal  InstructiontoIFIDRegSig     :   std_logic_vector ( 31 downto 0 );
    signal  InstructionFrmIFIDRegSig    :   std_logic_vector ( 31 downto 0 );
    signal  InstructionFrmIMMux		:   std_logic_vector ( 31 downto 0 );
    signal  ReadData1toIDEXRegSig       :   std_logic_vector ( 31 downto 0 );
    signal  ReadData2toIDEXRegSig       :   std_logic_vector ( 31 downto 0 );
    signal  SignExtentoIDEXRegSig       :   std_logic_vector ( 31 downto 0 );
    signal  ReadData1fromIDEXRegSig     :   std_logic_vector ( 31 downto 0 );
    signal  ReadData2fromIDEXRegSig     :   std_logic_vector ( 31 downto 0 );
    signal  SignExtenfromIDEXRegSig     :   std_logic_vector ( 31 downto 0 );
    signal  InstrRTfromIDEXRegSig       :   std_logic_vector ( 4  downto 0 );
    signal  InstrRDstfromIDEXRegSig     :   std_logic_vector ( 4  downto 0 );
    signal  ALUResultToEXMEMRegSig      :   std_logic_vector ( 31 downto 0 );
    signal  RegDstMuxToEXMEMRegSig      :   std_logic_vector ( 4  downto 0 );
    signal  IntstrJFromIDEXRegSig       :   std_logic_vector ( 25 downto 0 );
    signal  JumpAddrToEXMemSig          :   std_logic_vector ( 31 downto 0 );
    signal  JumpAddrFromEXMemSig        :   std_logic_vector ( 31 downto 0 );
    signal  ALUResultFromEXMEMRegSig    :   std_logic_vector ( 31 downto 0 );
    signal  ReadData2fromEXRegSig       :   std_logic_vector ( 31 downto 0 );
    signal  RegDstMuxFromEXMEMRegSig    :   std_logic_vector ( 4  downto 0 );
    signal  RegDstMuxFromWBRegSig       :   std_logic_vector ( 4  downto 0 );
    signal  DataOutFromDMSig            :   std_logic_vector ( 31 downto 0 );
    signal  InstrFromIMEMSig            :   std_logic_vector ( 31 downto 0 );
    -- hazards / branch prediction
    signal  StallSig                    :   std_logic;   -- load-use stall
    signal  FlushSig                    :   std_logic;   -- squash FD (mispredict / JR)
    signal  BubbleSig                   :   std_logic;   -- NOP into ID/EX
    signal  MispredictSig               :   std_logic;
    signal  PCNextSig                   :   std_logic_vector ( 31 downto 0 );
    signal  BHTPredSig                  :   std_logic;
    signal  PredTakenFDSig              :   std_logic;
    signal  PredTakenFromIDEXSig        :   std_logic;
    signal  BranchTargetFDSig           :   std_logic_vector ( 31 downto 0 );
    signal  JumpTargetFDSig             :   std_logic_vector ( 31 downto 0 );
    signal  TakenEXSig                  :   std_logic;
    signal  JRinEXSig                   :   std_logic;
    -- JAL link through the pipeline
    signal  LinksigToIDEX               :   std_logic;
    signal  LinksigFromIDEX             :   std_logic;
    signal  EXResultSig                 :   std_logic_vector ( 31 downto 0 );
    signal  EXWriteRegSig               :   std_logic_vector ( 4  downto 0 );
    signal  ALUResultFromWBRegSig       :   std_logic_vector ( 31 downto 0 );
    signal  DataOutDMFromWBRegSig       :   std_logic_vector ( 31 downto 0 );
    signal  DataOutWBMUXSig             :   std_logic_vector ( 31 downto 0 );
    signal  RegDstsigToIDEX             :   std_logic;
    signal  BranchsigToIDEX             :   std_logic;
    signal  JumpsigToIDEX               :   std_logic;
    signal  MemReadsigToIDEX            :   std_logic;
    signal  MemtoRegsigToIDEX           :   std_logic;
    signal  ALUOpsigToIDEX              :   std_logic_vector ( 1  downto 0 );
    signal  MemWritesigToIDEX           :   std_logic;
    signal  ALUSrcsigToIDEX             :   std_logic;    
    signal  BNECtrlsigToIDEX            :   std_logic;
    signal  RegWritesigToIDEX           :   std_logic;
    signal  RegDstsigFromIDEX           :   std_logic;
    signal  BranchsigFromIDEX           :   std_logic;
    signal  JumpsigFromIDEX             :   std_logic;
    signal  MemReadsigFromIDEX          :   std_logic;
    signal  MemtoRegsigFromIDEX         :   std_logic;
    signal  ALUOpsigFromIDEX            :   std_logic_vector ( 1  downto 0 );
    signal  MemWritesigFromIDEX         :   std_logic;
    signal  ALUSrcsigFromIDEX           :   std_logic;    
    signal  BNECtrlsigFromIDEX          :   std_logic;
    signal  RegWritesigFromIDEX         :   std_logic;  
    signal  ZeroToEX                    :   std_logic;
    signal  ZeroSigFromEX               :   std_logic;
    signal  LUICtrlsig                  :   std_logic;
    signal  ALUCtrlSig                  :   std_logic_vector (3 downto 0);        
    signal  BranchsigFromEX             :   std_logic;    
    signal  JumpsigFromEX               :   std_logic;    
    signal  MemReadsigFromEX            :   std_logic;    
    signal  MemWritesigFromEX           :   std_logic;    
    signal  MemtoRegsigFromEX           :   std_logic;    
    signal  RegWritesigFromEX           :   std_logic;    
    signal  MemtoRegsigFromWB           :   std_logic;    
    signal  RegWritesigFromWB           :   std_logic;
    signal  IntrRSFromIDEXSig           :   std_logic_vector ( 4  downto 0 );
    signal  ShiftsigFromIDEX            :   std_logic_vector ( 4  downto 0 );
    signal  FMUX1toALUSig               :   std_logic_vector ( 31 downto 0 );
    signal  FMUX2toALUSig               :   std_logic_vector ( 31 downto 0 );
    signal  ForwardASig                 :   std_logic_vector ( 1  downto 0 );
    signal  ForwardBSig                 :   std_logic_vector ( 1  downto 0 );
    signal  Ntclock			            :   std_logic; 
    

begin
    
    clk_out  <=  clk;
    
    ALU_inst    : ALU
    port map(
            clk             => clk,
            reset           => reset,
            sdata1          => FMUX1toALUSig,
            sdata2          => FMUX2toALUSig,
            Sign_Extended   => SignExtenfromIDEXRegSig,
            shamt           => ShiftsigFromIDEX,
            alu_control     => ALUCtrlSig,
            ALUSrc          => ALUSrcsigFromIDEX,
            alu_result      => ALUResultToEXMEMRegSig,
            BNECtrl         => BNECtrlsigFromIDEX,
            Zero            => ZeroToEX
            );
            
            
    ALU_control_inst    : ALU_Control
    port map(
            ALUOp           => ALUOpsigFromIDEX,
            Funct           => IntstrJFromIDEXRegSig( 5 downto 0),
            ALUCtrl         => ALUCtrlSig
    );  
    
    
    GPR_inst    : GPR
    port map(
            clk         => clk,
            reset       => reset,
            RegWrite    => RegWritesigFromWB,
            readreg1    => InstructionFrmIMMux( 25 downto 21 ),
            readreg2    => InstructionFrmIMMux( 20 downto 16 ), 
            writereg    => RegDstMuxFromWBRegSig,
            writedata   => DataOutWBMUXSig,
            reg1data    => ReadData1toIDEXRegSig,
            reg2data    => ReadData2toIDEXRegSig,
            regselbit   => regselbit,
            readoutreg  => readoutreg
    );     
    
    Reg_Mux_inst    : Reg_Mux
    port map(
            SrcReg  => InstrRTfromIDEXRegSig,
            DstReg  => InstrRDstfromIDEXRegSig,
            RegDst  => RegDstsigFromIDEX,
            WriteReg=> RegDstMuxToEXMEMRegSig
    );  
    



    
    PC_inst         : PC
    port map(
             clk    => clk,
             reset  => reset,
             PCin   => PCNextSig,
             PCout  => PCtoIMSig,
	     start   => start
    );   
    
    ALU_PC_inst     : ALU_PC
    port map(
            start   => start,
            PC_in   => PCtoIMSig,
            PC_out  => PC4toIFIDRegSig
    );
    
    ALU_BRANCH_inst   : ALU_BRANCH
    port map(
            PCin            => PC4fromIDEXRegSig,
            ExtendedIn      => SignExtenfromIDEXRegSig,
            BranchAddResult => PC4fromALUBranchSig
    );
    
    Data_Memory_MUX_inst    : Data_Memory
    port map(
            MemtoReg    =>  MemtoRegsigFromWB,
            MemDatain   =>  DataOutDMFromWBRegSig, 
            ALUResult   =>  ALUResultFromWBRegSig,
            Dataout     =>  DataOutWBMUXSig
    ); 
    

    
    Sign_Extend_inst    : Sign_Extend
    port map(
            instr   => InstructionFrmIMMux( 15 downto 0 ),
            LUICtrl => LUICtrlsig,
            extended=> SignExtentoIDEXRegSig
    );
    
    ControlUnit_inst        : ControlUnit
    port map(
            InstructionIn   =>   InstructionFrmIMMux( 31 downto 26 ),
            RegDst          =>   RegDstsigToIDEX  ,
            Branch          =>   BranchsigToIDEX  ,
            Jump            =>   JumpsigToIDEX    ,
            MemRead         =>   MemReadsigToIDEX ,
            MemtoReg        =>   MemtoRegsigToIDEX,
            ALUOp           =>   ALUOpsigToIDEX   ,
            MemWrite        =>   MemWritesigToIDEX,
            ALUSrc          =>   ALUSrcsigToIDEX  ,
            LUICtrl         =>   LUICtrlsig       ,
            BNECtrl         =>   BNECtrlsigToIDEX ,
            Link            =>   LinksigToIDEX    ,
            RegWrite        =>   RegWritesigToIDEX
    );
    
    
    
    ShiftLeftJUMPinst        :  ShiftLeftJUMP           -- FD stage: J/JAL target
    Port map(
                InstrionIn  =>  InstructionFrmIMMux( 25 downto 0 ),
                PC4         =>  PC4toIFIDRegSig( 31 downto 28 ),
                JumpAddr    =>  JumpTargetFDSig
            );

    -- Jumps resolve in FD, so nothing is carried down the pipeline.
    JumpAddrToEXMemSig  <= (others => '0');
    
    ForwardignUnitinst      :   ForwardignUnit
    Port map( 
                EXWriteReg           =>     RegDstMuxFromEXMEMRegSig,
                WBEXWriteReg         =>     RegDstMuxFromWBRegSig,
                IDEXInstructionRT    =>     InstrRTfromIDEXRegSig,
                IDEXInstructionRS    =>     IntrRSFromIDEXSig,    
                EXRegWrite           =>     RegWritesigFromEX,
                WBEXRegWrite         =>     RegWritesigFromWB,
                ForwardA             =>     ForwardASig,
                ForwardB             =>     ForwardBSig    
             );
    
    
    ForwardingMUXesinst     :   ForwardingMUXes
    Port map(                        
                ForwardA             =>     ForwardASig,
                ForwardB             =>     ForwardBSig, 
                WBMUXDataoutout      =>     DataOutWBMUXSig,
                IDEXreg1data         =>     ReadData1fromIDEXRegSig,
                IDEXreg2data         =>     ReadData2fromIDEXRegSig,
                EXaluresult          =>     ALUResultFromEXMEMRegSig,
                ALUOperand1          =>     FMUX1toALUSig,
                ALUOperand2          =>     FMUX2toALUSig
             );
                 
    
    EXMEMReginst    :   EXMEMReg
        Port map( 
                clk                 =>       clk,  
                reset               =>       reset,
                Zero                =>       ZeroToEX,
                BranchPCout         =>       PC4fromALUBranchSig,
                aluresult           =>       EXResultSig,
                sdata2              =>       FMUX2toALUSig,            -- forwarded store data
                WriteReg            =>       EXWriteRegSig,
                JumpAddr            =>       JumpAddrToEXMemSig,
                IDEXBranch          =>       BranchsigFromIDEX  ,
                IDEXJump            =>       JumpsigFromIDEX    ,
                IDEXMemRead         =>       MemReadsigFromIDEX ,
                IDEXMemWrite        =>       MemWritesigFromIDEX,
                IDEXMemtoReg        =>       MemtoRegsigFromIDEX,
                IDEXRegWrite        =>       RegWritesigFromIDEX,
                EXZero              =>       ZeroSigFromEX,
                EXBranchPCout       =>       PC4fromEXMEMRegSig,
                EXaluresult         =>       ALUResultFromEXMEMRegSig,
                EXsdata2            =>       ReadData2fromEXRegSig,
                EXWriteReg          =>       RegDstMuxFromEXMEMRegSig,
                EXJumpAddr          =>       JumpAddrFromEXMemSig,
                EXBranch            =>       BranchsigFromEX  ,
                EXJump              =>       JumpsigFromEX    ,
                EXMemRead           =>       MemReadsigFromEX ,
                EXMemWrite          =>       MemWritesigFromEX,
                EXMemtoReg          =>       MemtoRegsigFromEX,
                EXRegWrite          =>       RegWritesigFromEX
             );
    
    IDEXReginst     :   IDEXReg
        Port map(
                clk                 =>      clk,  
                reset               =>      reset,
                Bubble              =>      BubbleSig,
                PredTaken           =>      PredTakenFDSig,
                Link                =>      LinksigToIDEX,
                IFIDregPCOut        =>      PC4toIFIDRegSig,
                reg1data            =>      ReadData1toIDEXRegSig,
                reg2data            =>      ReadData2toIDEXRegSig,
                extended            =>      SignExtentoIDEXRegSig,
                InstructionRT       =>      InstructionFrmIMMux( 20 downto 16 ),
                InstructionRS       =>      InstructionFrmIMMux( 25 downto 21 ),
                InstructionRDst     =>      InstructionFrmIMMux( 15 downto 11 ),
                IntructionJump      =>      InstructionFrmIMMux( 25 downto 0  ), 
		        shamt		        =>      InstructionFrmIMMux( 10 downto 6 ),           
                RegDst              =>      RegDstsigToIDEX  , 
                Branch              =>      BranchsigToIDEX  , 
                Jump                =>      JumpsigToIDEX    , 
                MemRead             =>      MemReadsigToIDEX , 
                MemtoReg            =>      MemtoRegsigToIDEX, 
                ALUOp               =>      ALUOpsigToIDEX   , 
                MemWrite            =>      MemWritesigToIDEX, 
                ALUSrc              =>      ALUSrcsigToIDEX  , 
                RegWrite            =>      RegWritesigToIDEX, 
                BNECtrl             =>      BNECtrlsigToIDEX , 
                IDEXregPCOut        =>      PC4fromIDEXRegSig,      
                IDEXreg1data        =>      ReadData1fromIDEXRegSig,
                IDEXreg2data        =>      ReadData2fromIDEXRegSig,
                IDEXextended        =>      SignExtenfromIDEXRegSig,
                IDEXInstructionRT   =>      InstrRTfromIDEXRegSig,
                IDEXInstructionRS   =>      IntrRSFromIDEXSig,      
                IDEXInstructionRDst =>      InstrRDstfromIDEXRegSig,      
                IDEXIntructionJump  =>      IntstrJFromIDEXRegSig,
                IDEXRegDst          =>      RegDstsigFromIDEX  ,
                IDEXBranch          =>      BranchsigFromIDEX  ,
                IDEXJump            =>      JumpsigFromIDEX    ,
		        IDEXShamt	        =>      ShiftsigFromIDEX, 
                IDEXMemRead         =>      MemReadsigFromIDEX ,
                IDEXMemtoReg        =>      MemtoRegsigFromIDEX,
                IDEXALUOp           =>      ALUOpsigFromIDEX   ,
                IDEXMemWrite        =>      MemWritesigFromIDEX,
                IDEXALUSrc          =>      ALUSrcsigFromIDEX  ,
                IDEXRegWrite        =>      RegWritesigFromIDEX ,
                IDEXBNECtrl         =>      BNECtrlsigFromIDEX,
                IDEXPredTaken       =>      PredTakenFromIDEXSig,
                IDEXLink            =>      LinksigFromIDEX
         );
    
    
    
    MEMWBReginst    :   MEMWBReg
        Port map(
                clk                 =>      clk,  
                reset               =>      reset,
                ALUResult           =>      ALUResultFromEXMEMRegSig,
                DMDataout           =>      DataOutFromDMSig,
                EXWriteReg          =>      RegDstMuxFromEXMEMRegSig,
                EXMemtoReg          =>      MemtoRegsigFromEX,
                EXRegWrite          =>      RegWritesigFromEX,
                WBALUResult         =>      ALUResultFromWBRegSig,
                WBDMDataout         =>      DataOutDMFromWBRegSig,
                WBEXWriteReg        =>      RegDstMuxFromWBRegSig,
                WBEXMemtoReg        =>      MemtoRegsigFromWB,
                WBEXRegWrite        =>      RegWritesigFromWB
             );
            
    
        
             
    -- Instruction memory: fetched every cycle at PC, decoded in the same cycle.
    IMEM_inst   : IMEM
        port map(
                addr    => PCtoIMSig( 9 downto 2 ),
                instr   => InstrFromIMEMSig
        );

    -- Fetch NOPs until the processor is started.
    InstructionFrmIMMux <= InstrFromIMEMSig when start = '1' else (others => '0');

    -- Data memory: accessed in the MEM stage (EX/MEM register outputs).
    DMEM_inst   : DMEM
        port map(
                clk     => clk,
                we      => MemWritesigFromEX,
                addr    => ALUResultFromEXMEMRegSig( 9 downto 2 ),
                wdata   => ReadData2fromEXRegSig,
                rdata   => DataOutFromDMSig
        );



    ------------------------------------------------------------------
    -- Data hazards: load-use stall
    ------------------------------------------------------------------
    HazardUnitinst  :   HazardUnit
      Port map(
            IDEXMemtoReg            =>      MemtoRegsigFromIDEX,
            IDEXRt                  =>      InstrRTfromIDEXRegSig,
            FDOpcode                =>      InstructionFrmIMMux( 31 downto 26 ),
            FDRs                    =>      InstructionFrmIMMux( 25 downto 21 ),
            FDRt                    =>      InstructionFrmIMMux( 20 downto 16 ),
            Stall                   =>      StallSig
            );

    BubbleSig       <= StallSig or FlushSig;

    ------------------------------------------------------------------
    -- Control hazards: 2-bit branch prediction, resolved in EX
    ------------------------------------------------------------------
    -- FD: branch target = PC + 4 + (sign-extended offset << 2)
    ALU_BRANCH_FD_inst  : ALU_BRANCH
    port map(
            PCin            => PC4toIFIDRegSig,
            ExtendedIn      => SignExtentoIDEXRegSig,
            BranchAddResult => BranchTargetFDSig
    );

    BranchPredictorinst : BranchPredictor
      Port map(
            clk                     =>      clk,
            reset                   =>      reset,
            LookupPC4               =>      PC4toIFIDRegSig,
            PredTaken               =>      BHTPredSig,
            UpdateEn                =>      BranchsigFromIDEX,
            UpdatePC4               =>      PC4fromIDEXRegSig,
            Taken                   =>      TakenEXSig
            );

    PredTakenFDSig  <= BranchsigToIDEX and BHTPredSig;

    -- EX: actual outcome (Zero already accounts for BNE) and JR detection
    TakenEXSig      <= BranchsigFromIDEX and ZeroToEX;
    JRinEXSig       <= '1' when ALUCtrlSig = "1110" else '0';

    -- JAL: write the return address (PC+4) to $31 through the normal
    -- EX -> MEM -> WB path, so it is ordered with older writes and is
    -- forwarded like any other result.
    EXResultSig     <= PC4fromIDEXRegSig when LinksigFromIDEX = '1' else ALUResultToEXMEMRegSig;
    EXWriteRegSig   <= "11111"           when LinksigFromIDEX = '1' else RegDstMuxToEXMEMRegSig;

    NextPCinst      :   NextPC
      Port map(
            PC                      =>      PCtoIMSig,
            PC4                     =>      PC4toIFIDRegSig,
            Stall                   =>      StallSig,
            FDJump                  =>      JumpsigToIDEX,
            FDJumpTarget            =>      JumpTargetFDSig,
            FDBranch                =>      BranchsigToIDEX,
            FDPredTaken             =>      BHTPredSig,
            FDBranchTarget          =>      BranchTargetFDSig,
            EXBranch                =>      BranchsigFromIDEX,
            EXTaken                 =>      TakenEXSig,
            EXPredTaken             =>      PredTakenFromIDEXSig,
            EXPC4                   =>      PC4fromIDEXRegSig,
            EXBranchTarget          =>      PC4fromALUBranchSig,
            EXJR                    =>      JRinEXSig,
            EXJRTarget              =>      ALUResultToEXMEMRegSig,
            PCNext                  =>      PCNextSig,
            Flush                   =>      FlushSig,
            Mispredict              =>      MispredictSig
            );
             

 
    
end Behavioral;
