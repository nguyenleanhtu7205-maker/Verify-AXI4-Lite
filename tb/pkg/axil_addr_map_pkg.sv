//==============================================================================
// File        : axil_addr_map_pkg.sv
// Description : System address map shared by tb_top (DUT parameters) and the
//               UVM environment (constraints, scoreboard, coverage).
//
//   Slave | Base address | Size  | Mask
//   ------+--------------+-------+-------------
//   S0    | 0x0000_0000  | 4 KB  | 0xFFFF_F000
//   S1    | 0x0000_1000  | 4 KB  | 0xFFFF_F000
//   S2    | 0x0001_0000  | 64 KB | 0xFFFF_0000
//   S3    | 0x8000_0000  | 256 B | 0xFFFF_FF00
//   other | -            | -     | DECERR (internal default slave)
//==============================================================================
package axil_addr_map_pkg;

  localparam int AXIL_ADDR_W  = 32;
  localparam int AXIL_DATA_W  = 32;
  localparam int AXIL_NUM_SLV = 4;

  localparam logic [31:0] S0_BASE = 32'h0000_0000;
  localparam logic [31:0] S0_MASK = 32'hFFFF_F000;
  localparam logic [31:0] S1_BASE = 32'h0000_1000;
  localparam logic [31:0] S1_MASK = 32'hFFFF_F000;
  localparam logic [31:0] S2_BASE = 32'h0001_0000;
  localparam logic [31:0] S2_MASK = 32'hFFFF_0000;
  localparam logic [31:0] S3_BASE = 32'h8000_0000;
  localparam logic [31:0] S3_MASK = 32'hFFFF_FF00;

  // Packed form used to parameterize the DUT (slave 0 in LSB slice)
  localparam logic [AXIL_NUM_SLV*32-1:0] SLV_BASE_PACKED = {S3_BASE, S2_BASE, S1_BASE, S0_BASE};
  localparam logic [AXIL_NUM_SLV*32-1:0] SLV_MASK_PACKED = {S3_MASK, S2_MASK, S1_MASK, S0_MASK};

  // AXI response encodings
  localparam logic [1:0] AXI_OKAY   = 2'b00;
  localparam logic [1:0] AXI_EXOKAY = 2'b01;
  localparam logic [1:0] AXI_SLVERR = 2'b10;
  localparam logic [1:0] AXI_DECERR = 2'b11;

  // Index used for "no slave hit" (default slave / DECERR)
  localparam int UNMAPPED = AXIL_NUM_SLV;

  function automatic logic [31:0] slv_base(int idx);
    case (idx)
      0: return S0_BASE;
      1: return S1_BASE;
      2: return S2_BASE;
      default: return S3_BASE;
    endcase
  endfunction

  function automatic logic [31:0] slv_mask(int idx);
    case (idx)
      0: return S0_MASK;
      1: return S1_MASK;
      2: return S2_MASK;
      default: return S3_MASK;
    endcase
  endfunction

  // Size of the region in bytes
  function automatic logic [31:0] slv_size(int idx);
    return (~slv_mask(idx)) + 1;
  endfunction

  // Reference decoder: same priority rule as the RTL (lowest index wins)
  function automatic int decode(logic [31:0] addr);
    for (int i = 0; i < AXIL_NUM_SLV; i++)
      if ((addr & slv_mask(i)) == slv_base(i)) return i;
    return UNMAPPED;
  endfunction

  // Position of an address inside its region (for coverage)
  //   0 = first word, 1 = middle, 2 = last word, 3 = unmapped
  function automatic int region_pos(logic [31:0] addr);
    int idx = decode(addr);
    logic [31:0] off;
    if (idx == UNMAPPED) return 3;
    off = addr & ~slv_mask(idx);
    if (off[31:2] == 0)                              return 0;
    if (off[31:2] == ((~slv_mask(idx)) >> 2))        return 2;
    return 1;
  endfunction

  // Initial content of a never-written word in every slave memory model.
  // Address dependent so that a mis-routed read is detected by data check.
  function automatic logic [31:0] mem_init_value(logic [31:0] addr);
    return {addr[31:2], 2'b00} ^ 32'hA5A5_5A5A;
  endfunction

endpackage : axil_addr_map_pkg
