# AXI4-Lite Bus Interconnect – Design & Verification (UVM)

Project DV hoàn chỉnh cho một **bus AXI4-Lite 1 master – 4 slave**: từ thiết kế RTL,
kế hoạch kiểm thử, môi trường UVM (agent master/slave, scoreboard, reference model,
functional coverage, SVA) đến script chạy regression trên **Cadence Xcelium**.

Nhóm thực hiện: Nguyễn Lê Anh Tú (23521700), Nguyễn Minh Tuấn (23521777).

---

## 1. Cấu trúc thư mục

```
AXI_DV/
├── rtl/
│   └── axil_interconnect_1x4.sv     DUT: interconnect AXI4-Lite 1M-4S + default slave (DECERR)
├── tb/
│   ├── pkg/axil_addr_map_pkg.sv     Bản đồ địa chỉ, hàm decode tham chiếu
│   ├── pkg/axil_tb_pkg.sv           Package UVM (include toàn bộ class)
│   ├── if/axil_if.sv                Interface AXI4-Lite + clocking block
│   ├── sva/axil_protocol_checker.sv Checker giao thức AXI4-Lite (SVA)
│   ├── agent/                       item, cfg, master driver, slave driver, monitor, agent
│   ├── env/                         env cfg, scoreboard, coverage, env
│   ├── seq/axil_seq_lib.sv          Thư viện sequence
│   ├── test/axil_test_lib.sv        Thư viện test
│   ├── top/tb_top.sv                Top testbench (DUT + 5 interface + checker)
│   └── sanity/                      Testbench tự kiểm tra không dùng UVM (chạy được cả Icarus)
├── sim/
│   ├── filelist.f                   Danh sách file biên dịch (xrun -F)
│   ├── Makefile                     run / gui / regress / merge / report / sanity
│   ├── run_regression.sh            Chạy toàn bộ test x nhiều seed + merge coverage
│   ├── cov_report.tcl               Script IMC xuất báo cáo coverage
│   └── waves.tcl                    Ghi dạng sóng SHM cho SimVision
└── docs/
    ├── design_spec.md               Đặc tả thiết kế DUT
    └── verification_plan.md        Kế hoạch kiểm thử (feature → test → coverage)
```

## 2. Bản đồ địa chỉ

| Slave | Base         | Kích thước | Mask          |
|-------|--------------|-----------|---------------|
| S0    | 0x0000_0000  | 4 KB      | 0xFFFF_F000   |
| S1    | 0x0000_1000  | 4 KB      | 0xFFFF_F000   |
| S2    | 0x0001_0000  | 64 KB     | 0xFFFF_0000   |
| S3    | 0x8000_0000  | 256 B     | 0xFFFF_FF00   |
| khác  | –            | –         | DECERR        |

## 3. Chạy trên Cadence Xcelium

```bash
cd sim
make run TEST=axil_smoke_test SEED=1          # một test, chế độ batch
make run TEST=axil_random_test SEED=random    # seed ngẫu nhiên
make run TEST=axil_full_test WAVE=1           # ghi dạng sóng waves.shm
make gui TEST=axil_order_test                 # mở SimVision
make regress                                  # 10 test x 3 seed + merge coverage
imc -load cov_work/scope/merged               # xem coverage bằng GUI IMC
make sanity                                   # testbench không UVM
```

Mặc định dùng UVM 1.2 đi kèm Xcelium (`-uvmhome CDNS-1.2`). Nếu server dùng UVM 1.1d:
`make run UVM_HOME=CDNS-1.1d`. Kết quả mỗi test nằm ở `sim/logs/<test>_<seed>.log`;
dòng cuối có `*** TEST PASSED ***` hoặc `*** TEST FAILED ***`.

Danh sách test: `axil_smoke_test`, `axil_decode_test`, `axil_wstrb_test`, `axil_order_test`,
`axil_error_test`, `axil_random_test`, `axil_backpressure_test`, `axil_concurrent_test`,
`axil_b2b_test`, `axil_full_test`.

## 4. Chạy testbench sanity (không cần UVM)

```bash
# Xcelium
cd sim && make sanity
# Icarus Verilog
iverilog -g2012 -o sanity.vvp rtl/axil_interconnect_1x4.sv tb/sanity/axil_slave_bfm.sv tb/sanity/tb_sanity.sv
vvp sanity.vvp +VCD
```

## 5. Trạng thái kiểm tra trước khi bàn giao

- RTL + toàn bộ testbench UVM biên dịch và elaborate sạch (0 error, 0 warning) bằng
  QuestaSim 10.2c / UVM 1.1d (vlog + vopt).
- Testbench sanity chạy trên Icarus Verilog 12: 3.028 giao dịch, 15.322 kiểm tra, 0 lỗi.
- Mutation test (cố ý cài lỗi vào RTL): sai mã DECERR, W đi sai slave, cờ AW không
  được set, RREADY không truyền xuống đều bị testbench phát hiện.
- Testbench UVM cần được chạy trên Xcelium để lấy log PASS/FAIL và coverage thật.
