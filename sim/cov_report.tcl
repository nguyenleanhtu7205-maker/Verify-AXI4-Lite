# IMC batch script: load the merged coverage database and write text reports.
# Used by "make report" (imc -exec cov_report.tcl).
load -run cov_work/scope/merged
report -summary -out reports/cov_summary.txt
report -detail -metrics covergroup -all -out reports/cov_covergroup.txt
report -detail -metrics assertion -all -out reports/cov_assertion.txt
exit
