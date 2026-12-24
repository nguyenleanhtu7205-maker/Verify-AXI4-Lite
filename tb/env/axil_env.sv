//==============================================================================
// File        : axil_env.sv
// Description : AXI4-Lite interconnect verification environment.
//
//      +-----------+     s_axil_*     +--------------+  m_axil_*[0]  +-----------+
//      | mst_agt   |=================>|              |==============>| slv_agt[0]|
//      | (active)  |                  | axil_        |      ...      |   ...     |
//      +-----+-----+                  | interconnect |  m_axil_*[3]  +-----------+
//            | mon.ap                 |    _1x4      |==============>| slv_agt[3]|
//            v                        +--------------+               +-----+-----+
//      +-----------+ <------------------------------------------------------+ mon.ap
//      | scoreboard|  +  axil_coverage
//      +-----------+
//==============================================================================
class axil_env extends uvm_env;
  `uvm_component_utils(axil_env)

  axil_env_cfg     cfg;
  axil_agent       mst_agt;
  axil_agent       slv_agt [AXIL_NUM_SLV];
  axil_scoreboard  sb;
  axil_coverage    cov;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null)
      if (!uvm_config_db #(axil_env_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "axil_env: no axil_env_cfg")

    mst_agt     = axil_agent::type_id::create("mst_agt", this);
    mst_agt.cfg = cfg.mst_cfg;
    foreach (slv_agt[i]) begin
      slv_agt[i]     = axil_agent::type_id::create($sformatf("slv_agt%0d", i), this);
      slv_agt[i].cfg = cfg.slv_cfg[i];
    end
    if (cfg.has_scoreboard) begin
      sb     = axil_scoreboard::type_id::create("sb", this);
      sb.cfg = cfg;
    end
    if (cfg.has_coverage)
      cov = axil_coverage::type_id::create("cov", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (sb != null) begin
      mst_agt.mon.ap.connect(sb.mst_export);
      foreach (slv_agt[i]) slv_agt[i].mon.ap.connect(sb.slv_export);
    end
    if (cov != null) begin
      mst_agt.mon.ap.connect(cov.mst_export);
      foreach (slv_agt[i]) slv_agt[i].mon.ap.connect(cov.slv_export);
    end
  endfunction

endclass : axil_env
