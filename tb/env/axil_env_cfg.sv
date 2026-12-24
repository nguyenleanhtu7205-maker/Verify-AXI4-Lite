//==============================================================================
// File        : axil_env_cfg.sv
// Description : Environment configuration: one master agent config and one
//               config per downstream slave agent.
//==============================================================================
class axil_env_cfg extends uvm_object;
  `uvm_object_utils(axil_env_cfg)

  axil_agent_cfg mst_cfg;
  axil_agent_cfg slv_cfg[AXIL_NUM_SLV];

  bit has_scoreboard = 1;
  bit has_coverage   = 1;

  function new(string name = "axil_env_cfg");
    super.new(name);
    mst_cfg      = axil_agent_cfg::type_id::create("mst_cfg");
    mst_cfg.role = AXIL_MASTER;
    mst_cfg.id   = -1;
    foreach (slv_cfg[i]) begin
      slv_cfg[i]      = axil_agent_cfg::type_id::create($sformatf("slv_cfg%0d", i));
      slv_cfg[i].role = AXIL_SLAVE;
      slv_cfg[i].id   = i;
    end
  endfunction

  // Expected response for an access seen on the master port
  function bit [1:0] expected_resp(bit [31:0] addr);
    int idx = decode(addr);
    if (idx == UNMAPPED)                return AXI_DECERR;
    if (slv_cfg[idx].is_err_addr(addr)) return AXI_SLVERR;
    return AXI_OKAY;
  endfunction

endclass : axil_env_cfg
