//==============================================================================
// File        : axil_agent_cfg.sv
// Description : Configuration object of an AXI4-Lite agent.
//               role = AXIL_MASTER : active agent that drives a DUT slave port
//               role = AXIL_SLAVE  : reactive responder (memory model) that
//                                    answers a DUT master port
//==============================================================================
typedef enum bit {AXIL_MASTER = 1'b0, AXIL_SLAVE = 1'b1} axil_role_e;

class axil_agent_cfg extends uvm_object;

  virtual axil_if       vif;
  axil_role_e           role      = AXIL_MASTER;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  int                   id        = -1;     // -1 master port, 0..3 slave index

  //---------------------------------------------- master driver
  // 1: present the next address/data while the previous response is pending
  bit           early_addr = 0;

  //---------------------------------------------- slave responder timing
  // Delays are picked uniformly in [min:max] for every transaction.
  int unsigned  awready_dly_min = 0, awready_dly_max = 3;
  int unsigned  wready_dly_min  = 0, wready_dly_max  = 3;
  int unsigned  arready_dly_min = 0, arready_dly_max = 3;
  int unsigned  bvalid_dly_min  = 0, bvalid_dly_max  = 3;
  int unsigned  rvalid_dly_min  = 0, rvalid_dly_max  = 3;
  // Percentage of transactions where READY is raised before VALID is seen
  int unsigned  ready_first_pct = 30;

  //---------------------------------------------- slave error injection
  // Accesses whose offset (addr - base) falls in [err_lo:err_hi] get SLVERR
  bit           err_en = 0;
  bit [31:0]    err_lo = 0;
  bit [31:0]    err_hi = 0;

  `uvm_object_utils_begin(axil_agent_cfg)
    `uvm_field_enum(axil_role_e, role, UVM_ALL_ON)
    `uvm_field_enum(uvm_active_passive_enum, is_active, UVM_ALL_ON)
    `uvm_field_int(id, UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(awready_dly_max, UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(wready_dly_max,  UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(arready_dly_max, UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(bvalid_dly_max,  UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(rvalid_dly_max,  UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(ready_first_pct, UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(err_en, UVM_ALL_ON)
    `uvm_field_int(err_lo, UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(err_hi, UVM_ALL_ON | UVM_HEX)
  `uvm_object_utils_end

  function new(string name = "axil_agent_cfg");
    super.new(name);
  endfunction

  // Set all slave-side delays at once
  function void set_delays(int unsigned min_d, int unsigned max_d);
    awready_dly_min = min_d; awready_dly_max = max_d;
    wready_dly_min  = min_d; wready_dly_max  = max_d;
    arready_dly_min = min_d; arready_dly_max = max_d;
    bvalid_dly_min  = min_d; bvalid_dly_max  = max_d;
    rvalid_dly_min  = min_d; rvalid_dly_max  = max_d;
  endfunction

  // Does this slave answer SLVERR for the given address?
  function bit is_err_addr(bit [31:0] addr);
    bit [31:0] off;
    if (!err_en || id < 0) return 0;
    off = addr & ~slv_mask(id);
    return (off >= err_lo) && (off <= err_hi);
  endfunction

endclass : axil_agent_cfg
