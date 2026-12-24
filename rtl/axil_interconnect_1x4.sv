//==============================================================================
// File        : axil_interconnect_1x4.sv
// Project     : AXI4-Lite Bus Interconnect - Design & Verification
// Description : AXI4-Lite interconnect, 1 master port -> NUM_SLV slave ports.
//               - Address decoding by (addr & MASK) == BASE for each slave.
//               - Any address that does not hit a slave is answered by an
//                 internal default slave with DECERR (rdata = 0).
//               - Write path and read path are fully independent.
//               - One outstanding transaction per path (AXI4-Lite style).
//               - W data is forwarded to the selected slave as soon as the
//                 AW address has been decoded, so the downstream slave may
//                 see W before, together with, or after AW.
//
// Port naming : s_axil_* : slave port of the interconnect (connect to master)
//               m_axil_* : master ports of the interconnect (connect to slaves)
//               Vectors are packed, slave i uses slice [i*W +: W].
//==============================================================================
`timescale 1ns/1ps

module axil_interconnect_1x4 #(
  parameter int ADDR_W  = 32,
  parameter int DATA_W  = 32,
  parameter int NUM_SLV = 4,
  // Address map (packed, slave 0 in the LSB slice)
  parameter logic [NUM_SLV*ADDR_W-1:0] SLV_BASE = {32'h8000_0000, 32'h0001_0000,
                                                   32'h0000_1000, 32'h0000_0000},
  parameter logic [NUM_SLV*ADDR_W-1:0] SLV_MASK = {32'hFFFF_FF00, 32'hFFFF_0000,
                                                   32'hFFFF_F000, 32'hFFFF_F000}
)(
  input  logic                        aclk,
  input  logic                        aresetn,

  //---------------- Slave port (from the single master) --------------------
  input  logic [ADDR_W-1:0]           s_axil_awaddr,
  input  logic [2:0]                  s_axil_awprot,
  input  logic                        s_axil_awvalid,
  output logic                        s_axil_awready,

  input  logic [DATA_W-1:0]           s_axil_wdata,
  input  logic [DATA_W/8-1:0]         s_axil_wstrb,
  input  logic                        s_axil_wvalid,
  output logic                        s_axil_wready,

  output logic [1:0]                  s_axil_bresp,
  output logic                        s_axil_bvalid,
  input  logic                        s_axil_bready,

  input  logic [ADDR_W-1:0]           s_axil_araddr,
  input  logic [2:0]                  s_axil_arprot,
  input  logic                        s_axil_arvalid,
  output logic                        s_axil_arready,

  output logic [DATA_W-1:0]           s_axil_rdata,
  output logic [1:0]                  s_axil_rresp,
  output logic                        s_axil_rvalid,
  input  logic                        s_axil_rready,

  //---------------- Master ports (to the NUM_SLV slaves) -------------------
  output logic [NUM_SLV*ADDR_W-1:0]   m_axil_awaddr,
  output logic [NUM_SLV*3-1:0]        m_axil_awprot,
  output logic [NUM_SLV-1:0]          m_axil_awvalid,
  input  logic [NUM_SLV-1:0]          m_axil_awready,

  output logic [NUM_SLV*DATA_W-1:0]   m_axil_wdata,
  output logic [NUM_SLV*DATA_W/8-1:0] m_axil_wstrb,
  output logic [NUM_SLV-1:0]          m_axil_wvalid,
  input  logic [NUM_SLV-1:0]          m_axil_wready,

  input  logic [NUM_SLV*2-1:0]        m_axil_bresp,
  input  logic [NUM_SLV-1:0]          m_axil_bvalid,
  output logic [NUM_SLV-1:0]          m_axil_bready,

  output logic [NUM_SLV*ADDR_W-1:0]   m_axil_araddr,
  output logic [NUM_SLV*3-1:0]        m_axil_arprot,
  output logic [NUM_SLV-1:0]          m_axil_arvalid,
  input  logic [NUM_SLV-1:0]          m_axil_arready,

  input  logic [NUM_SLV*DATA_W-1:0]   m_axil_rdata,
  input  logic [NUM_SLV*2-1:0]        m_axil_rresp,
  input  logic [NUM_SLV-1:0]          m_axil_rvalid,
  output logic [NUM_SLV-1:0]          m_axil_rready
);

  localparam int SEL_W = (NUM_SLV > 1) ? $clog2(NUM_SLV) : 1;

  localparam logic [1:0] RESP_OKAY   = 2'b00;
  localparam logic [1:0] RESP_DECERR = 2'b11;

  //--------------------------------------------------------------------------
  // Address decoder: returns {hit, index} (lowest index wins if
  // the address map is mis-configured with overlapping regions).
  //--------------------------------------------------------------------------
  function automatic logic [SEL_W:0] decode(input logic [ADDR_W-1:0] addr);
    logic             hit;
    logic [SEL_W-1:0] sel;
    hit = 1'b0;
    sel = '0;
    for (int i = NUM_SLV-1; i >= 0; i--) begin
      if ((addr & SLV_MASK[i*ADDR_W +: ADDR_W]) == SLV_BASE[i*ADDR_W +: ADDR_W]) begin
        hit = 1'b1;
        sel = i[SEL_W-1:0];
      end
    end
    return {hit, sel};   // {hit flag, slave index}
  endfunction

  //==========================================================================
  // WRITE PATH
  //==========================================================================
  typedef enum logic [1:0] {W_IDLE = 2'd0, W_FWD = 2'd1, W_RESP = 2'd2} wstate_t;

  wstate_t             wstate_q;
  logic [ADDR_W-1:0]   aw_addr_q;
  logic [2:0]          aw_prot_q;
  logic [SEL_W-1:0]    w_sel_q;
  logic                w_hit_q;
  logic                aw_done_q;   // AW already handed to the slave
  logic                w_done_q;    // W  already handed to the slave

  logic                aw_hit_d;
  logic [SEL_W-1:0]    aw_sel_d;
  logic                aw_hs_up;    // handshake on the upstream AW channel
  logic                aw_hs_dn;    // handshake on the selected downstream AW
  logic                w_hs_up;     // handshake on the upstream W channel
  logic                b_hs_up;     // handshake on the upstream B channel

  assign {aw_hit_d, aw_sel_d} = decode(s_axil_awaddr);

  // Upstream AW is only accepted when the write path is idle
  assign s_axil_awready = (wstate_q == W_IDLE);
  assign aw_hs_up       = s_axil_awvalid & s_axil_awready;

  // Broadcast address / data / strobe, qualify with VALID per slave
  always_comb begin
    for (int i = 0; i < NUM_SLV; i++) begin
      m_axil_awaddr[i*ADDR_W   +: ADDR_W  ] = aw_addr_q;
      m_axil_awprot[i*3        +: 3       ] = aw_prot_q;
      m_axil_wdata [i*DATA_W   +: DATA_W  ] = s_axil_wdata;
      m_axil_wstrb [i*DATA_W/8 +: DATA_W/8] = s_axil_wstrb;
    end
  end

  always_comb begin
    m_axil_awvalid = '0;
    m_axil_wvalid  = '0;
    m_axil_bready  = '0;
    s_axil_wready  = 1'b0;
    s_axil_bvalid  = 1'b0;
    s_axil_bresp   = RESP_OKAY;

    case (wstate_q)
      W_FWD: begin
        if (w_hit_q) begin
          m_axil_awvalid[w_sel_q] = ~aw_done_q;
          if (!w_done_q) begin
            m_axil_wvalid[w_sel_q] = s_axil_wvalid;
            s_axil_wready          = m_axil_wready[w_sel_q];
          end
        end else begin
          // Default slave: swallow the write data
          s_axil_wready = ~w_done_q;
        end
      end
      W_RESP: begin
        if (w_hit_q) begin
          s_axil_bvalid          = m_axil_bvalid[w_sel_q];
          s_axil_bresp           = m_axil_bresp[w_sel_q*2 +: 2];
          m_axil_bready[w_sel_q] = s_axil_bready;
        end else begin
          s_axil_bvalid = 1'b1;
          s_axil_bresp  = RESP_DECERR;
        end
      end
      default: ;
    endcase
  end

  assign aw_hs_dn = w_hit_q & m_axil_awvalid[w_sel_q] & m_axil_awready[w_sel_q];
  assign w_hs_up  = s_axil_wvalid & s_axil_wready;
  assign b_hs_up  = s_axil_bvalid & s_axil_bready;

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      wstate_q  <= W_IDLE;
      aw_addr_q <= '0;
      aw_prot_q <= '0;
      w_sel_q   <= '0;
      w_hit_q   <= 1'b0;
      aw_done_q <= 1'b0;
      w_done_q  <= 1'b0;
    end else begin
      case (wstate_q)
        W_IDLE: begin
          if (aw_hs_up) begin
            aw_addr_q <= s_axil_awaddr;
            aw_prot_q <= s_axil_awprot;
            w_sel_q   <= aw_sel_d;
            w_hit_q   <= aw_hit_d;
            aw_done_q <= ~aw_hit_d;   // nothing to forward for DECERR
            w_done_q  <= 1'b0;
            wstate_q  <= W_FWD;
          end
        end
        W_FWD: begin
          if (aw_hs_dn) aw_done_q <= 1'b1;
          if (w_hs_up)  w_done_q  <= 1'b1;
          if ((aw_done_q | aw_hs_dn) && (w_done_q | w_hs_up))
            wstate_q <= W_RESP;
        end
        W_RESP: begin
          if (b_hs_up) begin
            aw_done_q <= 1'b0;
            w_done_q  <= 1'b0;
            wstate_q  <= W_IDLE;
          end
        end
        default: wstate_q <= W_IDLE;
      endcase
    end
  end

  //==========================================================================
  // READ PATH
  //==========================================================================
  typedef enum logic [1:0] {R_IDLE = 2'd0, R_ADDR = 2'd1, R_DATA = 2'd2} rstate_t;

  rstate_t             rstate_q;
  logic [ADDR_W-1:0]   ar_addr_q;
  logic [2:0]          ar_prot_q;
  logic [SEL_W-1:0]    r_sel_q;
  logic                r_hit_q;

  logic                ar_hit_d;
  logic [SEL_W-1:0]    ar_sel_d;
  logic                ar_hs_up;
  logic                ar_hs_dn;
  logic                r_hs_up;

  assign {ar_hit_d, ar_sel_d} = decode(s_axil_araddr);

  assign s_axil_arready = (rstate_q == R_IDLE);
  assign ar_hs_up       = s_axil_arvalid & s_axil_arready;

  always_comb begin
    for (int i = 0; i < NUM_SLV; i++) begin
      m_axil_araddr[i*ADDR_W +: ADDR_W] = ar_addr_q;
      m_axil_arprot[i*3      +: 3     ] = ar_prot_q;
    end
  end

  always_comb begin
    m_axil_arvalid = '0;
    m_axil_rready  = '0;
    s_axil_rvalid  = 1'b0;
    s_axil_rdata   = '0;
    s_axil_rresp   = RESP_OKAY;

    case (rstate_q)
      R_ADDR: begin
        m_axil_arvalid[r_sel_q] = 1'b1;
      end
      R_DATA: begin
        if (r_hit_q) begin
          s_axil_rvalid          = m_axil_rvalid[r_sel_q];
          s_axil_rdata           = m_axil_rdata[r_sel_q*DATA_W +: DATA_W];
          s_axil_rresp           = m_axil_rresp[r_sel_q*2 +: 2];
          m_axil_rready[r_sel_q] = s_axil_rready;
        end else begin
          s_axil_rvalid = 1'b1;
          s_axil_rdata  = '0;
          s_axil_rresp  = RESP_DECERR;
        end
      end
      default: ;
    endcase
  end

  assign ar_hs_dn = m_axil_arvalid[r_sel_q] & m_axil_arready[r_sel_q];
  assign r_hs_up  = s_axil_rvalid & s_axil_rready;

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      rstate_q  <= R_IDLE;
      ar_addr_q <= '0;
      ar_prot_q <= '0;
      r_sel_q   <= '0;
      r_hit_q   <= 1'b0;
    end else begin
      case (rstate_q)
        R_IDLE: begin
          if (ar_hs_up) begin
            ar_addr_q <= s_axil_araddr;
            ar_prot_q <= s_axil_arprot;
            r_sel_q   <= ar_sel_d;
            r_hit_q   <= ar_hit_d;
            rstate_q  <= ar_hit_d ? R_ADDR : R_DATA;
          end
        end
        R_ADDR: if (ar_hs_dn) rstate_q <= R_DATA;
        R_DATA: if (r_hs_up)  rstate_q <= R_IDLE;
        default: rstate_q <= R_IDLE;
      endcase
    end
  end

endmodule : axil_interconnect_1x4
