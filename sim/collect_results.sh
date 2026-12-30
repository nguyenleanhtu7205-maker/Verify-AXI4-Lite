#!/bin/bash
#==============================================================================
# collect_results.sh - run everything the report needs on Xcelium and pack the
#                      logs and coverage reports into one archive.
#
# Usage: bash collect_results.sh [num_seeds]      (default 5 seeds per test)
#
#   1. axil_smoke_test once: stop here if the environment does not work
#   2. run_regression.sh: all tests x num_seeds + merged coverage
#   3. default address map (DEFMAP=1) on the correct RTL, then bug injection:
#      BUG1..BUG5, each in its own copy under sim/bug_runs (BUG4 with DEFMAP=1)
#   4. axil_backpressure_test with waves (sim/waves.shm, for the screenshot)
#   5. pack into sim/ket_qua_xcelium.tar.gz
#
# imc is optional: without it the merged code coverage reports are missing, the
# raw data stays in cov_work.
#
# The original rtl/ and tb/ files are never modified.
#==============================================================================
cd "$(dirname "$0")" || exit 1
exec < /dev/null                      # no tool may stop at an interactive prompt

NUM_SEEDS=${1:-5}
OUT=ket_qua_xcelium
RTL=rtl/axil_interconnect_1x4.sv

say() { echo; echo "==== $* ===="; }

# One line per log: result, transactions, UVM errors, simulator errors.
# Assertions report through $error, which UVM does not count, so "*E," lines
# have to be checked separately from the TEST PASSED message.
summarize() {
  printf "%-50s %-7s %8s %9s %9s %9s\n" LOG RESULT TXN UVM_ERROR UVM_FATAL "SIM_*E/*F"
  for f in "$@"; do
    [ -f "$f" ] || continue
    awk -v f="$f" '
      /TEST PASSED/       { r = "PASS" }
      /TEST FAILED/       { r = "FAIL" }
      /Writes checked/    { n += $NF }
      /Reads checked/     { n += $NF }
      /^UVM_ERROR *:/     { e = $NF }
      /^UVM_FATAL *:/     { t = $NF }
      /\*[EF],/           { s++ }
      END { printf "%-50s %-7s %8d %9s %9s %9d\n", f, (r ? r : "NO_END"), n,
                   (e == "" ? "-" : e), (t == "" ? "-" : t), s }' "$f"
  done
}

# Functional coverage of each full test, and the assertions / cover properties
# hit in at least one regression run: [SVA_HIT] flags are ORed over all logs.
coverage() {
  echo; echo "Functional coverage (one run each, not merged):"
  grep -H "Functional coverage:" logs/axil_full_test_*.log 2>/dev/null | sed 's/:.*Functional coverage:/ :/'
  echo; echo "Assertions activated / cover properties hit (all regression runs):"
  cat logs/axil_*.log 2>/dev/null | awk '
    BEGIN {
      split("RST_VALID_LOW AW_STABLE AW_PAYLOAD W_STABLE W_PAYLOAD B_STABLE B_PAYLOAD AR_STABLE AR_PAYLOAD R_STABLE R_PAYLOAD CTRL_X AW_X W_X B_X AR_X R_X B_RESP R_RESP B_AFTER_AW_W R_AFTER_AR", A)
      split("AW_WAIT W_WAIT B_WAIT AR_WAIT R_WAIT AW_W_SAME W_BEFORE_AW RD_WR_SAME", C)
      split("AW_ONEHOT W_ONEHOT AR_ONEHOT B_ONEHOT R_ONEHOT UNMAPPED_AW UNMAPPED_AR", IA)
      split("UNMAPPED_WR UNMAPPED_RD", IC)
    }
    function add(port, kind, bits,   i, n) {
      n = length(bits); len[port, kind] = n
      for (i = 1; i <= n; i++) if (substr(bits, n + 1 - i, 1) == "1") hit[port, kind, i] = 1
    }
    /\[SVA_HIT\]/ {
      for (f = 1; f <= NF; f++) if ($f == "[SVA_HIT]") p = $(f + 1)
      if (!(p in seen)) { seen[p] = 1; order[++np] = p }
      for (f = 1; f <= NF; f++) {
        if ($f ~ /^A=/) add(p, "A", substr($f, 3))
        if ($f ~ /^C=/) add(p, "C", substr($f, 3))
      }
    }
    function report(kind, title,   j, i, p, h, t, miss, nm) {
      for (j = 1; j <= np; j++) {
        p = order[j]
        for (i = 1; i <= len[p, kind]; i++) {
          t++
          if ((p, kind, i) in hit) { h++; continue }
          if (p == "IC") nm = (kind == "A") ? IA[i] : IC[i]
          else           nm = (kind == "A") ? A[i]  : C[i]
          miss = miss " " p "." nm
        }
      }
      printf "  %-16s %d / %d   not hit:%s\n", title, h, t, (miss == "" ? " none" : miss)
    }
    END { report("A", "assertions"); report("C", "cover properties") }'
}

pack() {
  say "Dong goi ket qua"
  rm -rf "$OUT" "$OUT.tar.gz"
  mkdir -p "$OUT/bug_runs"
  {
    date
    xrun -version 2>&1
    imc -version 2>&1
    echo; echo "Source checksums:"
    ( cd .. && find rtl tb -type f | sort | xargs cksum )
  } > "$OUT/info.txt"
  for d in logs reports logs_smoke logs_wave logs_defmap; do
    [ -d "$d" ] && cp -r "$d" "$OUT/"
  done
  for b in bug_runs/BUG*; do
    [ -d "$b" ] || continue
    mkdir -p "$OUT/$b"
    cp -r "$b/sim/logs" "$b/change.diff" "$OUT/$b/" 2>/dev/null
  done
  summarize logs_smoke/*.log logs/axil_*.log logs_wave/*.log logs_defmap/*.log \
            bug_runs/BUG*/sim/logs/*.log > "$OUT/tom_tat.txt"
  coverage >> "$OUT/tom_tat.txt"
  command -v imc > /dev/null || echo "Khong co imc: bo qua code coverage." >> "$OUT/tom_tat.txt"
  command -v imc > /dev/null && for f in cov_summary cov_covergroup cov_assertion; do
    [ -s "reports/$f.txt" ] || \
      echo "!! THIEU reports/$f.txt (xem logs/merge.log, logs/report.log)" >> "$OUT/tom_tat.txt"
  done
  cat "$OUT/tom_tat.txt"
  tar -czf "$OUT.tar.gz" "$OUT" && rm -rf "$OUT"
  say "XONG. File can gui: $(pwd)/$OUT.tar.gz"
}

for tool in xrun make; do
  command -v $tool > /dev/null || {
    echo "Khong tim thay lenh '$tool'. Hay nap moi truong Cadence truoc."; exit 1; }
done

# Keep the results of earlier runs out of this one, without deleting them
# (cov_work is the exception: run_regression.sh clears it)
stamp=$(date +%Y%m%d_%H%M%S)
for d in logs reports logs_smoke logs_wave logs_defmap bug_runs cov_work; do
  [ -d "$d" ] && mkdir -p "old_$stamp" && mv "$d" "old_$stamp/"
done

say "1/4 Chay thu axil_smoke_test"
make run TEST=axil_smoke_test SEED=1 COV=0 LOG_DIR=logs_smoke
if ! grep -q "TEST PASSED" logs_smoke/axil_smoke_test_1.log 2>/dev/null; then
  echo "!! Smoke test chua PASS nen dung tai day."
  pack
  exit 1
fi

say "2/4 Regression: 10 test x $NUM_SEEDS seed"
bash run_regression.sh "$NUM_SEEDS"

say "3/4 Ban do dia chi mac dinh + cay loi vao RTL (tren ban sao)"
make -s run TEST=axil_full_test SEED=1 COV=0 DEFMAP=1 LOG_DIR=logs_defmap > /dev/null 2>&1
make -s sanity DEFMAP=1 LOG_DIR=logs_defmap > /dev/null 2>&1
MAP=0
bug() {   # bug <name> <sed expression> <test>...
  local name=$1 expr=$2 dir=bug_runs/$1 t; shift 2
  mkdir -p "$dir/sim"
  cp -r ../rtl ../tb "$dir/"
  cp Makefile filelist.f "$dir/sim/"
  sed "$expr" "../$RTL" > "$dir/$RTL"
  diff "../$RTL" "$dir/$RTL" > "$dir/change.diff"
  if [ "$(grep -c '^>' "$dir/change.diff")" != 1 ]; then
    echo "!! $name: khong sua duoc dung 1 dong RTL, bo qua"; return
  fi
  for t in "$@"; do
    echo "-- $name: $t"
    if [ "$t" = sanity ]; then
      make -s -C "$dir/sim" sanity DEFMAP=$MAP > /dev/null 2>&1
    else
      make -s -C "$dir/sim" run TEST=$t SEED=1 COV=0 DEFMAP=$MAP > /dev/null 2>&1
    fi
  done
}
bug BUG1 "s/s_axil_rresp  = RESP_DECERR;/s_axil_rresp  = RESP_OKAY;/" axil_smoke_test axil_full_test
bug BUG2 "s/m_axil_wvalid\[w_sel_q\] =/m_axil_wvalid[w_sel_q ^ 1'b1] =/" axil_full_test
bug BUG3 "s/if (aw_hs_dn) aw_done_q <= 1'b1;/if (aw_hs_dn) aw_done_q <= 1'b0;/" axil_full_test
MAP=1
bug BUG4 "s/32'hFFFF_FF00, 32'hFFFF_0000,/32'hFFFF_FF00, 32'hFFFE_0000,/" axil_full_test sanity
MAP=0
bug BUG5 "s/m_axil_rready\[r_sel_q\] = s_axil_rready;/m_axil_rready[r_sel_q] = 1'b1;/" axil_full_test

say "4/4 Ghi dang song axil_backpressure_test"
make -s run TEST=axil_backpressure_test SEED=1 COV=0 WAVE=1 LOG_DIR=logs_wave > /dev/null 2>&1

pack
