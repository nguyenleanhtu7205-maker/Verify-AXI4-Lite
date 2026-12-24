#!/bin/bash
#==============================================================================
# run_regression.sh - run every UVM test with several seeds on Xcelium,
#                     collect PASS/FAIL and merge functional/code coverage.
#
# Usage: ./run_regression.sh [num_seeds]      (default 3 seeds per test)
#==============================================================================
cd "$(dirname "$0")" || exit 1

NUM_SEEDS=${1:-3}
TESTS=(
  axil_smoke_test
  axil_decode_test
  axil_wstrb_test
  axil_order_test
  axil_error_test
  axil_random_test
  axil_backpressure_test
  axil_concurrent_test
  axil_b2b_test
  axil_full_test
)

mkdir -p logs reports
rm -rf cov_work
SUMMARY=reports/regression_summary.txt
printf "%-26s %-10s %-8s %s\n" "TEST" "SEED" "RESULT" "UVM_ERROR/FATAL" > $SUMMARY
printf "%s\n" "-----------------------------------------------------------------" >> $SUMMARY

pass=0; fail=0
for t in "${TESTS[@]}"; do
  for ((i = 1; i <= NUM_SEEDS; i++)); do
    seed=$((RANDOM * 7 + i))
    make -s run TEST=$t SEED=$seed VERB=UVM_LOW COV=1 > /dev/null 2>&1
    log=logs/${t}_${seed}.log
    if grep -q "TEST PASSED" "$log" 2>/dev/null; then
      res=PASS; pass=$((pass + 1))
    else
      res=FAIL; fail=$((fail + 1))
    fi
    nerr=$(grep -E "^UVM_(ERROR|FATAL) :" "$log" 2>/dev/null | awk '{s+=$3} END {print s+0}')
    printf "%-26s %-10s %-8s %s\n" "$t" "$seed" "$res" "$nerr" | tee -a $SUMMARY
  done
done

printf "%s\n" "-----------------------------------------------------------------" >> $SUMMARY
printf "TOTAL: %d PASS, %d FAIL\n" $pass $fail | tee -a $SUMMARY

# Merge coverage of all runs and produce text reports
make -s merge  > logs/merge.log  2>&1
make -s report > logs/report.log 2>&1
echo "Coverage reports: reports/cov_summary.txt, reports/cov_covergroup.txt"
[ $fail -eq 0 ]
