#!/bin/bash
#==============================================================================
# chay_tat_ca.sh - run everything the report needs with ONE command and pack it
#                  into ONE file: ket_qua_xcelium_2.tar.gz
#
# Usage (inside AXI_DV/sim): bash chay_tat_ca.sh
#
#   1. collect_results.sh       regression, bug injection, default address map
#   2. sanity testbench         correct RTL and BUG1..BUG5 (BUG4: DEFMAP=1)
#   3. axil_full_test, seed 1   coverage of every coverpoint (on a copy)
#
# rtl/ and tb/ are never modified.
#==============================================================================
cd "$(dirname "$0")" || exit 1
exec < /dev/null
RES=ket_qua_xcelium_2
TXT=so_lieu_bo_sung.txt

rm -rf cov_check "$RES" "$RES.tar.gz" ket_qua_xcelium.tar.gz
bash collect_results.sh 5

{ date; xrun -version 2>&1; } > $TXT

echo "##### SANITY" | tee -a $TXT
rm -rf logs_sanity; mkdir -p logs_sanity
make -s sanity LOG_DIR=logs_sanity > /dev/null 2>&1
grep -E "Checks passed|SANITY TEST|watchdog|\*[EF]," logs_sanity/sanity.log | tee -a $TXT
for b in BUG1 BUG2 BUG3 BUG4 BUG5; do
  map=0; [ $b = BUG4 ] && map=1
  echo "== $b (DEFMAP=$map)" | tee -a $TXT
  [ -d bug_runs/$b/rtl ] || { echo "THIEU bug_runs/$b" | tee -a $TXT; continue; }
  cat bug_runs/$b/change.diff >> $TXT
  rm -f bug_runs/$b/sim/logs/sanity.log
  make -s -C bug_runs/$b/sim sanity DEFMAP=$map > /dev/null 2>&1
  grep -E "Checks passed|SANITY TEST|watchdog|\*[EF]," bug_runs/$b/sim/logs/sanity.log | tee -a $TXT
  cp bug_runs/$b/sim/logs/sanity.log logs_sanity/sanity_$b.log 2>/dev/null
done

echo "##### TUNG COVERPOINT: axil_full_test seed 1" | tee -a $TXT
mkdir -p cov_check/sim
cp -r ../rtl ../tb cov_check/
cp Makefile filelist.f cov_check/sim/
{
  grep -v '^endclass' ../tb/env/axil_coverage.sv
  echo '  function void final_phase(uvm_phase phase);'
  for p in cp_kind cp_target cp_resp cp_pos cp_strb cp_prot cp_order cp_aw_wait cp_ar_wait \
           cp_b_bp cp_r_bp cp_lat cp_b2b x_kind_target x_kind_target_resp x_kind_target_pos x_target_strb; do
    echo '    $display("[COVP] cg_mst.'$p' = %0.2f%%", cg_mst.'$p'.get_inst_coverage());'
  done
  for p in cp_slv cp_kind cp_order cp_resp cp_aw_w x_slv_order x_slv_kind; do
    echo '    $display("[COVP] cg_slv.'$p' = %0.2f%%", cg_slv.'$p'.get_inst_coverage());'
  done
  echo '  endfunction'
  echo 'endclass : axil_coverage'
} > cov_check/tb/env/axil_coverage.sv
make -s -C cov_check/sim run TEST=axil_full_test SEED=1 COV=1 > /dev/null 2>&1
grep -E "COVP|Functional coverage|TEST PASSED|TEST FAILED|\*[EF],|Writes checked|Reads checked" \
     cov_check/sim/logs/axil_full_test_1.log | tee -a $TXT

mkdir -p "$RES"
cp -r $TXT logs_sanity "$RES/"
cp ket_qua_xcelium.tar.gz "$RES/" 2>/dev/null || echo "!! THIEU ket_qua_xcelium.tar.gz"
cp cov_check/sim/logs/axil_full_test_1.log "$RES/" 2>/dev/null || echo "!! THIEU log axil_full_test_1"
tar -czf "$RES.tar.gz" "$RES" && rm -rf "$RES"
echo
echo "==== XONG. CHI CAN GUI 1 FILE: $(pwd)/$RES.tar.gz ===="
