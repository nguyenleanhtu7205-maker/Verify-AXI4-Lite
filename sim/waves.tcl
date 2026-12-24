# Xcelium TCL: record all signals of tb_top into an SHM database (SimVision)
# Used by "make run WAVE=1" (xrun ... -input waves.tcl)
database -open waves -shm -default
probe -create tb_top -depth all -all -database waves
run
exit
