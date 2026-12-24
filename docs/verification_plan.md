# Kế hoạch kiểm thử (Verification Plan) – AXI4-Lite Interconnect 1M-4S

## 1. Mục tiêu
Chứng minh `axil_interconnect_1x4` (1) định tuyến đúng mọi giao dịch theo bản đồ địa
chỉ, (2) truyền nguyên vẹn địa chỉ/dữ liệu/strobe/response, (3) tuân thủ giao thức
AXI4-Lite trên cả 5 cổng, (4) xử lý đúng lỗi SLVERR/DECERR, (5) hoạt động đúng dưới
mọi kiểu trễ, back-pressure và khi đọc/ghi diễn ra đồng thời.

## 2. Phương pháp
- **UVM**, coverage-driven, constrained-random kết hợp directed.
- Kiểm tra tự động bằng **scoreboard + reference model** và **SVA**.
- Tiêu chí hoàn thành: 100% test PASS trên nhiều seed, functional coverage ≥ 95%
  (các bin không thể đạt được giải thích rõ), 0 assertion fail, code coverage của DUT
  được rà soát.

## 3. Danh sách tính năng → kiểm tra

| ID   | Tính năng | Cách kiểm tra | Test | Coverage |
|------|-----------|---------------|------|----------|
| F01 | Giải mã địa chỉ 4 vùng | Scoreboard so cổng slave quan sát với `decode()` | decode, random, full | `cp_target`, `x_kind_target` |
| F02 | Biên vùng (word đầu/cuối/giữa) | Directed biên + ngay ngoài biên | decode | `cp_pos`, `x_kind_target_pos` |
| F03 | Địa chỉ không ánh xạ → DECERR, RDATA = 0 | Scoreboard + SVA `IC_UNMAPPED_*` | decode, error | `x_kind_target_resp` |
| F04 | SLVERR từ slave được trả nguyên vẹn | Cửa sổ lỗi S1/S3 | error, full | `cp_resp`, cross |
| F05 | WSTRB (16 tổ hợp) | Ghi xoá → ghi một phần → đọc lại | wstrb | `cp_strb`, `x_target_strb` |
| F06 | AWPROT/ARPROT truyền nguyên vẹn | So sánh master ↔ slave | mọi test | `cp_prot` |
| F07 | AW trước W, W trước AW, cùng chu kỳ | Trễ AW/W khác nhau | order, random | `cp_order` (master), `x_slv_order` (slave) |
| F08 | Slave chậm / READY trước VALID | Cấu hình trễ slave, `ready_first_pct` | backpressure, b2b | `cp_aw_wait`, `cp_ar_wait`, `cp_lat` |
| F09 | Master back-pressure trên B/R | `bready_delay`, `rready_delay` | backpressure | `cp_b_bp`, `cp_r_bp` |
| F10 | Đọc và ghi đồng thời | Hai luồng không chặn, địa chỉ rời nhau | concurrent | `COV_RD_WR_SAME` |
| F11 | Giao dịch liên tiếp (back-to-back) | Trễ 0, slave luôn sẵn sàng | b2b | `cp_b2b` |
| F12 | Quy tắc giao thức AXI4-Lite | SVA trên 5 cổng | mọi test | cover property |
| F13 | Chỉ một slave được chọn | SVA `IC_*_ONEHOT` | mọi test | – |
| F14 | Reset | SVA `AXIL_RST_VALID_LOW` | mọi test | – |

## 4. Kiến trúc testbench
- `mst_agt` (active, master): sequencer + master driver + monitor tại cổng `s_axil_*`.
- `slv_agt[0..3]` (active, slave): slave driver phản hồi (bộ nhớ thưa, trễ ngẫu nhiên,
  cửa sổ SLVERR) + monitor tại `m_axil_*[i]`.
- `axil_scoreboard`: so khớp master ↔ slave (định tuyến, pass-through), dự đoán response,
  reference memory theo byte strobe, kiểm tra cuối test không còn giao dịch treo.
- `axil_coverage`: `cg_mst` (phía master), `cg_slv` (phía slave).
- `axil_protocol_checker` ×5 + assertion mức interconnect trong `tb_top`.

## 5. Danh sách test

| Test | Mô tả | Cấu hình |
|------|-------|----------|
| `axil_smoke_test` | Ghi/đọc mỗi slave + 1 DECERR | mặc định |
| `axil_decode_test` | Biên vùng, địa chỉ lẻ byte, lỗ địa chỉ | mặc định |
| `axil_wstrb_test` | 16 mẫu WSTRB × 4 slave | mặc định |
| `axil_order_test` | 7 cặp trễ AW/W × 4 slave | mặc định |
| `axil_error_test` | SLVERR S1 [0xF00–0xFFF], S3 [0xF0–0xFF] + DECERR | cửa sổ lỗi |
| `axil_random_test` | 1000 giao dịch ngẫu nhiên có ràng buộc | mặc định |
| `axil_backpressure_test` | 300 giao dịch, slave trễ 2–12, master giữ BREADY/RREADY | slave chậm |
| `axil_concurrent_test` | 400 cặp ghi/đọc chồng lấn thời gian | mặc định |
| `axil_b2b_test` | 300 ghi rồi 300 đọc liên tiếp, trễ 0 | slave trễ 0 |
| `axil_full_test` | Chạy tuần tự tất cả sequence | cửa sổ lỗi |

## 6. Assertion (SVA)

| Assertion | Nội dung |
|-----------|----------|
| `AXIL_RST_VALID_LOW` | Mọi VALID = 0 khi reset |
| `AXIL_xx_STABLE` / `AXIL_xx_PAYLOAD` | VALID giữ và payload không đổi cho tới READY (5 kênh) |
| `AXIL_CTRL_X`, `AXIL_xx_X` | Không X/Z trên VALID/READY và trên payload khi VALID |
| `AXIL_B_RESP`, `AXIL_R_RESP` | Không có EXOKAY |
| `AXIL_B_AFTER_AW_W` | BVALID chỉ sau khi đã nhận đủ AW và W |
| `AXIL_R_AFTER_AR` | RVALID chỉ sau AR |
| `IC_AW/W/AR/B/R_ONEHOT` | Tối đa một slave được kích hoạt mỗi kênh |
| `IC_UNMAPPED_AW/AR` | Giao dịch không ánh xạ không xuất hiện ở phía slave |
