# Đặc tả thiết kế – `axil_interconnect_1x4`

## 1. Chức năng
Kết nối **một master AXI4-Lite** tới **bốn slave AXI4-Lite** dựa trên giải mã địa chỉ.
Địa chỉ không thuộc slave nào được một *default slave* nội bộ trả lời bằng `DECERR`.

## 2. Tham số

| Tham số    | Mặc định | Ý nghĩa                                         |
|------------|----------|-------------------------------------------------|
| `ADDR_W`   | 32       | Độ rộng địa chỉ                                  |
| `DATA_W`   | 32       | Độ rộng dữ liệu                                  |
| `NUM_SLV`  | 4        | Số slave                                         |
| `SLV_BASE` | packed   | Địa chỉ nền của từng slave (slave 0 ở bit thấp)  |
| `SLV_MASK` | packed   | Mặt nạ: slave i được chọn khi `(addr & MASK_i) == BASE_i` |

## 3. Giao tiếp
- `s_axil_*`: cổng slave của interconnect (nối với master), đủ 5 kênh AW, W, B, AR, R.
- `m_axil_*`: các cổng master của interconnect (nối với slave), dạng vector packed,
  slave i dùng lát `[i*W +: W]`.
- Xung clock `aclk`, reset bất đồng bộ tích cực mức thấp `aresetn`.

## 4. Kiến trúc
Hai đường độc lập: **đường ghi** (AW/W/B) và **đường đọc** (AR/R). Mỗi đường xử lý
một giao dịch tại một thời điểm (đúng tinh thần AXI4-Lite, không có ID / burst).

### 4.1 FSM đường ghi
| Trạng thái | Hành vi |
|-----------|---------|
| `W_IDLE`  | `s_axil_awready = 1`. Khi bắt tay AW: chốt địa chỉ, PROT, giải mã → `W_FWD` |
| `W_FWD`   | Đưa AW xuống slave được chọn (`m_awvalid[sel]`), đồng thời chuyển tiếp W (`m_wvalid[sel] = s_wvalid`, `s_wready = m_wready[sel]`). Hai cờ `aw_done`, `w_done` cho phép slave nhận AW và W theo thứ tự bất kỳ. Khi cả hai xong → `W_RESP`. Với DECERR: không đưa AW xuống, nuốt W (`s_wready = 1`). |
| `W_RESP`  | Chuyển tiếp B từ slave lên master (`s_bvalid = m_bvalid[sel]`, `m_bready[sel] = s_bready`); DECERR: tự tạo `BVALID` với `BRESP = 2'b11`. Bắt tay B → `W_IDLE` |

### 4.2 FSM đường đọc
| Trạng thái | Hành vi |
|-----------|---------|
| `R_IDLE`  | `s_axil_arready = 1`. Khi bắt tay AR: chốt địa chỉ → `R_ADDR` (trúng) hoặc `R_DATA` (DECERR) |
| `R_ADDR`  | `m_arvalid[sel] = 1` tới khi slave nhận → `R_DATA` |
| `R_DATA`  | Chuyển tiếp R (dữ liệu, RRESP); DECERR: `RVALID = 1`, `RDATA = 0`, `RRESP = 2'b11`. Bắt tay R → `R_IDLE` |

## 5. Độ trễ
- AW: 1 chu kỳ chốt ở interconnect + thời gian chờ slave.
- W, B, R: chuyển tiếp tổ hợp (không thêm chu kỳ).
- DECERR ghi: B xuất hiện ngay chu kỳ sau khi nhận đủ W; DECERR đọc: R ngay chu kỳ sau AR.

## 6. Các quy tắc giao thức được đảm bảo
- Mọi VALID đầu ra = 0 trong reset; VALID giữ đến khi có READY; payload ổn định.
- Tại mỗi thời điểm có tối đa một `m_awvalid`, `m_wvalid`, `m_arvalid`, `m_bready`, `m_rready` ở mức 1.
- Không có hoạt động nào ở phía slave với địa chỉ không ánh xạ.
- Không sinh `EXOKAY`.
