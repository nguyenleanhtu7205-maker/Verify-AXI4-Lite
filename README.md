# AXI4-Lite Bus Interconnect – Design & Verification (UVM)

Project DV hoàn chỉnh cho một **bus AXI4-Lite 1 master – 4 slave**: từ thiết kế RTL,
kế hoạch kiểm thử, môi trường UVM (agent master/slave, scoreboard, reference model,
functional coverage, SVA) đến script chạy regression trên **Cadence Xcelium**.

Nhóm thực hiện: Nguyễn Lê Anh Tú (23521700), Nguyễn Minh Tuấn (23521721).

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
│   └── sanity/                      Testbench tự kiểm tra không dùng UVM
├── sim/
│   ├── filelist.f                   Danh sách file biên dịch (xrun -F)
│   ├── Makefile                     run / gui / regress / sanity
│   ├── run_regression.sh            Chạy toàn bộ test x nhiều seed
│   ├── collect_results.sh           Regression, tham số mặc định, cấy lỗi, dạng sóng; gom log thành 1 file
│   ├── chay_tat_ca.sh               Một lệnh chạy tất cả (collect_results.sh + sanity + coverage chi tiết)
│   ├── cov_report.tcl               Script xuất báo cáo code coverage (chưa dùng)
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
./run_regression.sh 5                         # 10 test x 5 seed
make sanity                                   # testbench không UVM
make run TEST=axil_full_test DEFMAP=1         # DUT dùng bản đồ địa chỉ mặc định của RTL
bash chay_tat_ca.sh                           # chạy tất cả, gom vào ket_qua_xcelium_2.tar.gz
```

Mặc định dùng UVM 1.2 đi kèm Xcelium (`-uvmhome CDNS-1.2`). Nếu server dùng UVM 1.1d:
`make run UVM_HOME=CDNS-1.1d`. Kết quả mỗi test nằm ở `sim/logs/<test>_<seed>.log`;
dòng cuối có `*** TEST PASSED ***` hoặc `*** TEST FAILED ***`.

Danh sách test: `axil_smoke_test`, `axil_decode_test`, `axil_wstrb_test`, `axil_order_test`,
`axil_error_test`, `axil_random_test`, `axil_backpressure_test`, `axil_concurrent_test`,
`axil_b2b_test`, `axil_full_test`.

## 4. Chạy testbench sanity (không cần UVM)

```bash
cd sim && make sanity
```

## 5. Kết quả trên Cadence Xcelium 25.03 (UVM CDNS-1.2)

- Regression 10 test x 5 seed: 50/50 lượt PASS, 28.430 giao dịch, 0 UVM_ERROR, 0 assertion lỗi.
- Functional coverage của `axil_full_test`: cg_mst 100%, cg_slv 100%.
- Assertion được kích hoạt: 112/112; cover property: 40/42 (2 trường hợp còn lại không thể xảy ra).
- Testbench sanity: 3.028 giao dịch, 15.328 điểm kiểm tra, 0 lỗi.
- Cấy lỗi vào RTL: cả 5 lỗi (BUG1–BUG5) đều bị phát hiện; BUG4 cần chạy với `DEFMAP=1`.
- Chưa đánh giá code coverage; reset chỉ được kiểm tra lúc khởi động.
