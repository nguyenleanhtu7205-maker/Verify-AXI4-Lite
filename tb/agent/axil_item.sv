//==============================================================================
// File        : axil_item.sv
// Description : AXI4-Lite transaction (sequence item). One item = one read or
//               one write. Also carries timing knobs for the master driver and
//               timing information measured by the monitor.
//==============================================================================
typedef enum bit {AXIL_READ = 1'b0, AXIL_WRITE = 1'b1} axil_kind_e;

class axil_item extends uvm_sequence_item;

  //---------------------------------------------------------------- payload
  rand axil_kind_e  kind;
  rand bit [31:0]   addr;
  rand bit [31:0]   data;     // WDATA for write, RDATA for read (filled in)
  rand bit [3:0]    strb;     // WSTRB (write only)
  rand bit [2:0]    prot;
  bit      [1:0]    resp;     // BRESP / RRESP (filled in)

  // Target slave used to steer address randomization (0..3, 4 = unmapped)
  rand int unsigned target;

  //------------------------------------------------- master driver knobs
  rand int unsigned aw_delay;     // cycles before AWVALID
  rand int unsigned w_delay;      // cycles before WVALID
  rand int unsigned ar_delay;     // cycles before ARVALID
  rand int unsigned bready_delay; // cycles before BREADY (back-pressure)
  rand int unsigned rready_delay; // cycles before RREADY (back-pressure)

  //------------------------------------------------- monitor information
  int               src_id = -1;  // -1 = master port, 0..3 = slave port i
  longint unsigned  start_cycle;  // first VALID of the address channel
  longint unsigned  aw_vld_cycle, w_vld_cycle;   // first VALID cycle
  longint unsigned  aw_hs_cycle,  w_hs_cycle;    // handshake cycle
  longint unsigned  end_cycle;    // B / R handshake cycle
  int unsigned      aw_wait, w_wait, b_wait, ar_wait, r_wait; // VALID&&!READY cycles

  //------------------------------------------------- completion flag
  bit done;

  //---------------------------------------------------------------- constraints
  constraint c_target {
    target inside {[0:AXIL_NUM_SLV]};
    target dist { [0:AXIL_NUM_SLV-1] :/ 90, AXIL_NUM_SLV :/ 10 };
  }

  constraint c_addr_map {
    solve target before addr;
    (target == 0) -> ((addr & S0_MASK) == S0_BASE);
    (target == 1) -> ((addr & S1_MASK) == S1_BASE);
    (target == 2) -> ((addr & S2_MASK) == S2_BASE);
    (target == 3) -> ((addr & S3_MASK) == S3_BASE);
    (target == AXIL_NUM_SLV) -> (((addr & S0_MASK) != S0_BASE) &&
                                 ((addr & S1_MASK) != S1_BASE) &&
                                 ((addr & S2_MASK) != S2_BASE) &&
                                 ((addr & S3_MASK) != S3_BASE));
  }

  constraint c_align { soft addr[1:0] == 2'b00; }

  constraint c_strb {
    (kind == AXIL_READ) -> (strb == 4'h0);
    (kind == AXIL_WRITE) -> strb dist { 4'hF :/ 60, [4'h0:4'hE] :/ 40 };
  }

  constraint c_prot { prot dist { 3'b000 :/ 50, [3'b001:3'b111] :/ 50 }; }

  constraint c_delays {
    aw_delay     dist { 0 :/ 60, [1:3] :/ 30, [4:8] :/ 10 };
    w_delay      dist { 0 :/ 60, [1:3] :/ 30, [4:8] :/ 10 };
    ar_delay     dist { 0 :/ 60, [1:3] :/ 30, [4:8] :/ 10 };
    bready_delay dist { 0 :/ 70, [1:3] :/ 20, [4:8] :/ 10 };
    rready_delay dist { 0 :/ 70, [1:3] :/ 20, [4:8] :/ 10 };
  }

  `uvm_object_utils_begin(axil_item)
    `uvm_field_enum(axil_kind_e, kind, UVM_ALL_ON)
    `uvm_field_int(addr,  UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(data,  UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(strb,  UVM_ALL_ON | UVM_BIN)
    `uvm_field_int(prot,  UVM_ALL_ON | UVM_BIN)
    `uvm_field_int(resp,  UVM_ALL_ON | UVM_BIN)
    `uvm_field_int(src_id, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
  `uvm_object_utils_end

  function new(string name = "axil_item");
    super.new(name);
  endfunction

  function string resp_str();
    case (resp)
      AXI_OKAY:   return "OKAY";
      AXI_EXOKAY: return "EXOKAY";
      AXI_SLVERR: return "SLVERR";
      default:    return "DECERR";
    endcase
  endfunction

  virtual function string convert2string();
    string port = (src_id < 0) ? "MST" : $sformatf("S%0d", src_id);
    if (kind == AXIL_WRITE)
      return $sformatf("[%s] WRITE addr=0x%08h data=0x%08h strb=%04b prot=%03b resp=%s",
                       port, addr, data, strb, prot, resp_str());
    else
      return $sformatf("[%s] READ  addr=0x%08h data=0x%08h prot=%03b resp=%s",
                       port, addr, data, prot, resp_str());
  endfunction

endclass : axil_item
