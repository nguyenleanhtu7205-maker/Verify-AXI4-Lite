//==============================================================================
// File        : axil_agent.sv
// Description : AXI4-Lite agent.
//               MASTER role : sequencer + master driver + monitor
//               SLAVE  role : reactive slave driver (memory) + monitor
//               PASSIVE     : monitor only
//==============================================================================
typedef uvm_sequencer #(axil_item) axil_sequencer;

class axil_agent extends uvm_agent;
  `uvm_component_utils(axil_agent)

  axil_agent_cfg      cfg;
  axil_sequencer      sqr;
  axil_master_driver  mdrv;
  axil_slave_driver   sdrv;
  axil_monitor        mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null)
      if (!uvm_config_db #(axil_agent_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", {"No axil_agent_cfg for ", get_full_name()})
    if (cfg.vif == null)
      `uvm_fatal("NOVIF", {"Virtual interface not set for ", get_full_name()})

    mon     = axil_monitor::type_id::create("mon", this);
    mon.cfg = cfg;

    if (cfg.is_active == UVM_ACTIVE) begin
      if (cfg.role == AXIL_MASTER) begin
        sqr      = axil_sequencer::type_id::create("sqr", this);
        mdrv     = axil_master_driver::type_id::create("mdrv", this);
        mdrv.cfg = cfg;
      end else begin
        sdrv     = axil_slave_driver::type_id::create("sdrv", this);
        sdrv.cfg = cfg;
      end
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (mdrv != null) mdrv.seq_item_port.connect(sqr.seq_item_export);
  endfunction

endclass : axil_agent
