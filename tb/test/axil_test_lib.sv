//==============================================================================
// File        : axil_test_lib.sv
// Description : Test library. Run a test with +UVM_TESTNAME=<name>.
//
//   axil_smoke_test        basic write/read on every slave + one DECERR
//   axil_decode_test       address decoding: region edges and holes
//   axil_wstrb_test        all byte-strobe combinations
//   axil_random_test       constrained-random traffic, random delays
//   axil_backpressure_test slow slaves + master BREADY/RREADY back-pressure
//   axil_concurrent_test   reads and writes in flight simultaneously
//   axil_b2b_test          back-to-back traffic, zero-delay slaves
//   axil_order_test        AW/W ordering (AW first, W first, same cycle)
//   axil_error_test        SLVERR windows on S1/S3 and DECERR holes
//   axil_full_test         all of the above sequences in one simulation
//==============================================================================

class axil_base_test extends uvm_test;
  `uvm_component_utils(axil_base_test)

  axil_env      env;
  axil_env_cfg  cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = axil_env_cfg::type_id::create("cfg");

    if (!uvm_config_db #(virtual axil_if)::get(this, "", "mst_vif", cfg.mst_cfg.vif))
      `uvm_fatal("NOVIF", "mst_vif not found in config_db")
    foreach (cfg.slv_cfg[i])
      if (!uvm_config_db #(virtual axil_if)::get(this, "", $sformatf("slv_vif%0d", i),
                                                  cfg.slv_cfg[i].vif))
        `uvm_fatal("NOVIF", $sformatf("slv_vif%0d not found in config_db", i))

    configure(cfg);

    env     = axil_env::type_id::create("env", this);
    env.cfg = cfg;
  endfunction

  // Hook for derived tests to change the configuration
  virtual function void configure(axil_env_cfg c);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    if (uvm_report_enabled(UVM_HIGH)) uvm_top.print_topology();
  endfunction

  // Derived tests override this to run their stimulus
  virtual task run_seq();
  endtask

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait (cfg.mst_cfg.vif.aresetn === 1'b1);
    repeat (5) @(posedge cfg.mst_cfg.vif.aclk);
    run_seq();
    repeat (20) @(posedge cfg.mst_cfg.vif.aclk);
    phase.drop_objection(this);
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    int n_err = svr.get_severity_count(UVM_ERROR) + svr.get_severity_count(UVM_FATAL);
    if (n_err == 0)
      `uvm_info("TEST", $sformatf("\n\n*** TEST PASSED : %s ***\n", get_type_name()), UVM_NONE)
    else
      `uvm_info("TEST", $sformatf("\n\n*** TEST FAILED : %s (%0d errors) ***\n",
                                  get_type_name(), n_err), UVM_NONE)
  endfunction

endclass : axil_base_test

//------------------------------------------------------------------------------
class axil_smoke_test extends axil_base_test;
  `uvm_component_utils(axil_smoke_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  task run_seq();
    axil_smoke_seq seq = axil_smoke_seq::type_id::create("seq");
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_decode_test extends axil_base_test;
  `uvm_component_utils(axil_decode_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  task run_seq();
    axil_decode_seq seq = axil_decode_seq::type_id::create("seq");
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_wstrb_test extends axil_base_test;
  `uvm_component_utils(axil_wstrb_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  task run_seq();
    axil_wstrb_seq seq = axil_wstrb_seq::type_id::create("seq");
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_random_test extends axil_base_test;
  `uvm_component_utils(axil_random_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  task run_seq();
    axil_random_seq seq = axil_random_seq::type_id::create("seq");
    seq.num_txn = 1000;
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_backpressure_test extends axil_base_test;
  `uvm_component_utils(axil_backpressure_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void configure(axil_env_cfg c);
    foreach (c.slv_cfg[i]) begin
      c.slv_cfg[i].set_delays(2, 12);
      c.slv_cfg[i].ready_first_pct = 10;
    end
  endfunction

  task run_seq();
    axil_random_seq seq = axil_random_seq::type_id::create("seq");
    seq.num_txn  = 300;
    seq.heavy_bp = 1;   // force master back-pressure on B and R
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_concurrent_test extends axil_base_test;
  `uvm_component_utils(axil_concurrent_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  task run_seq();
    axil_concurrent_seq seq = axil_concurrent_seq::type_id::create("seq");
    seq.num_pairs = 400;
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_b2b_test extends axil_base_test;
  `uvm_component_utils(axil_b2b_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void configure(axil_env_cfg c);
    foreach (c.slv_cfg[i]) begin
      c.slv_cfg[i].set_delays(0, 0);
      c.slv_cfg[i].ready_first_pct = 100;
    end
  endfunction

  task run_seq();
    axil_b2b_seq seq = axil_b2b_seq::type_id::create("seq");
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_order_test extends axil_base_test;
  `uvm_component_utils(axil_order_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  task run_seq();
    axil_order_seq seq = axil_order_seq::type_id::create("seq");
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
class axil_error_test extends axil_base_test;
  `uvm_component_utils(axil_error_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void configure(axil_env_cfg c);
    // S1: last 256 bytes of its 4 KB window, S3: last 16 bytes of 256 B window
    c.slv_cfg[1].err_en = 1; c.slv_cfg[1].err_lo = 32'hF00; c.slv_cfg[1].err_hi = 32'hFFF;
    c.slv_cfg[3].err_en = 1; c.slv_cfg[3].err_lo = 32'h0F0; c.slv_cfg[3].err_hi = 32'h0FF;
  endfunction

  task run_seq();
    axil_error_seq seq = axil_error_seq::type_id::create("seq");
    seq.env_cfg = cfg;
    seq.start(env.mst_agt.sqr);
  endtask
endclass

//------------------------------------------------------------------------------
// Runs every sequence back to back (good for a single coverage run)
//------------------------------------------------------------------------------
class axil_full_test extends axil_error_test;
  `uvm_component_utils(axil_full_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  task run_seq();
    axil_smoke_seq      s0 = axil_smoke_seq::type_id::create("s0");
    axil_decode_seq     s1 = axil_decode_seq::type_id::create("s1");
    axil_wstrb_seq      s2 = axil_wstrb_seq::type_id::create("s2");
    axil_order_seq      s3 = axil_order_seq::type_id::create("s3");
    axil_concurrent_seq s4 = axil_concurrent_seq::type_id::create("s4");
    axil_b2b_seq        s5 = axil_b2b_seq::type_id::create("s5");
    axil_random_seq     s6 = axil_random_seq::type_id::create("s6");
    axil_error_seq      s7 = axil_error_seq::type_id::create("s7");
    axil_early_addr_seq s8 = axil_early_addr_seq::type_id::create("s8");
    s7.env_cfg = cfg;
    s8.env_cfg = cfg;
    s0.start(env.mst_agt.sqr);
    s1.start(env.mst_agt.sqr);
    s2.start(env.mst_agt.sqr);
    s3.start(env.mst_agt.sqr);
    s4.start(env.mst_agt.sqr);
    s5.start(env.mst_agt.sqr);
    s6.start(env.mst_agt.sqr);
    s7.start(env.mst_agt.sqr);
    s8.start(env.mst_agt.sqr);
  endtask
endclass
