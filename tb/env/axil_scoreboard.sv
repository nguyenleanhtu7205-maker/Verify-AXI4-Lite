//==============================================================================
// File        : axil_scoreboard.sv
// Description : Scoreboard of the AXI4-Lite interconnect.
//
//  Inputs : - transactions observed on the upstream master port (write_mst)
//           - transactions observed on each downstream slave port (write_slv)
//
//  Checks : 1. ROUTING   : every master transaction to a mapped address is
//                          seen on exactly the decoded slave port, and on no
//                          other port. Unmapped addresses reach no slave.
//           2. PASS-THRU : ADDR/PROT/WDATA/WSTRB arrive unchanged at the slave
//                          and BRESP/RRESP/RDATA come back unchanged.
//           3. RESPONSE  : DECERR for unmapped, SLVERR inside a slave error
//                          window, OKAY otherwise.
//           4. DATA      : end-to-end reference memory model (byte strobes)
//                          predicts every OKAY read.
//           5. END-OF-TEST: no transaction left unmatched.
//
//  Note   : the reference memory assumes that a read and a write to the SAME
//           word are not in flight at the same time; the concurrent test keeps
//           its read and write address sets disjoint.
//==============================================================================
`uvm_analysis_imp_decl(_mst)
`uvm_analysis_imp_decl(_slv)

class axil_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(axil_scoreboard)

  uvm_analysis_imp_mst #(axil_item, axil_scoreboard) mst_export;
  uvm_analysis_imp_slv #(axil_item, axil_scoreboard) slv_export;

  axil_env_cfg cfg;

  // Reference memory model (word address -> data)
  bit [31:0] ref_mem [bit [31:0]];

  // Matching queues, index 0 = READ, 1 = WRITE
  axil_item pend_mst [2][$];
  axil_item pend_slv [2][AXIL_NUM_SLV][$];

  // Statistics
  int unsigned n_wr, n_rd, n_okay, n_slverr, n_decerr;
  int unsigned n_route_ok, n_data_ok;
  int unsigned n_err;
  int unsigned n_per_slv [AXIL_NUM_SLV+1];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    mst_export = new("mst_export", this);
    slv_export = new("slv_export", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("NOCFG", "axil_scoreboard: cfg is null")
  endfunction

  //--------------------------------------------------------------- ref model
  function bit [31:0] ref_read(bit [31:0] addr);
    bit [31:0] wa = {addr[31:2], 2'b00};
    return ref_mem.exists(wa) ? ref_mem[wa] : mem_init_value(wa);
  endfunction

  function void ref_write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb);
    bit [31:0] wa  = {addr[31:2], 2'b00};
    bit [31:0] cur = ref_read(wa);
    for (int b = 0; b < 4; b++)
      if (strb[b]) cur[b*8 +: 8] = data[b*8 +: 8];
    ref_mem[wa] = cur;
  endfunction

  function void fail(string id, string msg);
    n_err++;
    `uvm_error(id, msg)
  endfunction

  //--------------------------------------------------------------- master side
  function void write_mst(axil_item t);
    int        k   = (t.kind == AXIL_WRITE);
    int        idx = decode(t.addr);
    bit [1:0]  exp_resp = cfg.expected_resp(t.addr);

    if (t.kind == AXIL_WRITE) n_wr++; else n_rd++;
    n_per_slv[idx]++;

    // ---- 3. response check
    if (t.resp !== exp_resp)
      fail("SB_RESP", $sformatf("Wrong response: exp=%0d got=%0d : %s",
                                exp_resp, t.resp, t.convert2string()));
    case (t.resp)
      AXI_OKAY:   n_okay++;
      AXI_SLVERR: n_slverr++;
      AXI_DECERR: n_decerr++;
      default: ;
    endcase

    // ---- 4. data check / model update
    if (t.kind == AXIL_WRITE) begin
      if (exp_resp == AXI_OKAY) ref_write(t.addr, t.data, t.strb);
    end else begin
      if (exp_resp == AXI_OKAY) begin
        bit [31:0] exp_data = ref_read(t.addr);
        if (t.data !== exp_data)
          fail("SB_DATA", $sformatf("Read data mismatch @0x%08h exp=0x%08h got=0x%08h",
                                    t.addr, exp_data, t.data));
        else n_data_ok++;
      end else if (exp_resp == AXI_DECERR && t.data !== 32'h0) begin
        fail("SB_DATA", $sformatf("DECERR read must return 0, got 0x%08h @0x%08h",
                                  t.data, t.addr));
      end
    end

    // ---- 1/2. routing check
    if (idx == UNMAPPED) begin
      for (int j = 0; j < AXIL_NUM_SLV; j++)
        if (pend_slv[k][j].size() != 0) begin
          axil_item s = pend_slv[k][j].pop_front();
          fail("SB_ROUTE", $sformatf("Unmapped access reached S%0d: %s",
                                     j, s.convert2string()));
        end
      n_route_ok++;
      return;
    end

    if (pend_slv[k][idx].size() > 0) begin
      axil_item s = pend_slv[k][idx].pop_front();
      compare_pair(t, s);
    end else begin
      for (int j = 0; j < AXIL_NUM_SLV; j++)
        if (j != idx && pend_slv[k][j].size() != 0) begin
          axil_item s = pend_slv[k][j].pop_front();
          fail("SB_ROUTE", $sformatf("Expected S%0d but S%0d saw: %s", idx, j,
                                     s.convert2string()));
        end
      pend_mst[k].push_back(t);
    end
  endfunction

  //--------------------------------------------------------------- slave side
  function void write_slv(axil_item s);
    int k = (s.kind == AXIL_WRITE);
    if (s.src_id < 0 || s.src_id >= AXIL_NUM_SLV) begin
      fail("SB_ROUTE", {"Slave transaction with bad src_id: ", s.convert2string()});
      return;
    end
    if (pend_mst[k].size() > 0) begin
      axil_item m = pend_mst[k].pop_front();
      if (decode(m.addr) != s.src_id)
        fail("SB_ROUTE", $sformatf("Mis-routed: master %s seen on S%0d",
                                   m.convert2string(), s.src_id));
      else
        compare_pair(m, s);
    end else begin
      // Expected: at most one per channel because of the 1-outstanding rule
      pend_slv[k][s.src_id].push_back(s);
    end
  endfunction

  //--------------------------------------------------------------- pair check
  function void compare_pair(axil_item m, axil_item s);
    string diff = "";
    if (decode(m.addr) != s.src_id) diff = {diff, " port"};
    if (m.addr !== s.addr)          diff = {diff, " addr"};
    if (m.prot !== s.prot)          diff = {diff, " prot"};
    if (m.resp !== s.resp)          diff = {diff, " resp"};
    if (m.data !== s.data)          diff = {diff, " data"};
    if (m.kind == AXIL_WRITE && m.strb !== s.strb) diff = {diff, " strb"};
    if (diff != "")
      fail("SB_PASS", $sformatf("Master/slave mismatch on [%s ]\n  MST: %s\n  SLV: %s",
                                diff, m.convert2string(), s.convert2string()));
    else begin
      n_route_ok++;
      `uvm_info("SB", $sformatf("match %s", m.convert2string()), UVM_HIGH)
    end
  endfunction

  //--------------------------------------------------------------- end checks
  function void check_phase(uvm_phase phase);
    for (int k = 0; k < 2; k++) begin
      if (pend_mst[k].size() != 0)
        fail("SB_EOT", $sformatf("%0d master %s transaction(s) never seen on a slave port",
                                 pend_mst[k].size(), k ? "write" : "read"));
      for (int j = 0; j < AXIL_NUM_SLV; j++)
        if (pend_slv[k][j].size() != 0)
          fail("SB_EOT", $sformatf("%0d S%0d %s transaction(s) never seen on the master port",
                                   pend_slv[k][j].size(), j, k ? "write" : "read"));
    end
    if (n_wr + n_rd == 0)
      fail("SB_EOT", "No transaction was checked");
  endfunction

  function void report_phase(uvm_phase phase);
    string s;
    s = $sformatf("\n---------------- AXI4-Lite SCOREBOARD SUMMARY ----------------");
    s = {s, $sformatf("\n Writes checked        : %0d", n_wr)};
    s = {s, $sformatf("\n Reads checked         : %0d", n_rd)};
    s = {s, $sformatf("\n Per target S0/S1/S2/S3/UNMAPPED : %0d/%0d/%0d/%0d/%0d",
                      n_per_slv[0], n_per_slv[1], n_per_slv[2], n_per_slv[3], n_per_slv[4])};
    s = {s, $sformatf("\n Responses OKAY/SLVERR/DECERR    : %0d/%0d/%0d",
                      n_okay, n_slverr, n_decerr)};
    s = {s, $sformatf("\n Routing + pass-through OK       : %0d", n_route_ok)};
    s = {s, $sformatf("\n Read data matched ref model     : %0d", n_data_ok)};
    s = {s, $sformatf("\n Scoreboard errors     : %0d", n_err)};
    s = {s, "\n--------------------------------------------------------------"};
    `uvm_info("SB", s, UVM_NONE)
  endfunction

endclass : axil_scoreboard
