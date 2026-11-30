# Mô hình môi trường, cảm biến ảo và kịch bản của Simulator

Tài liệu này giải thích **mọi con số** mà thiết bị ảo của Device Simulator
(một phần của Admin Console) gửi lên hệ thống: chúng sinh ra từ đâu, theo
công thức nào, dựa trên nguồn nào, và chỗ nào là giả định. Dùng làm cơ sở cho
báo cáo đồ án.

Code: `device-simulator/backend/src/environment/` (khí hậu, vật lý, mô hình
nhà, tham số, thời tiết Gateway), `src/scenarios/` (kịch bản, chấm điểm, chạy
hàng loạt), `src/runtime/hazard-siren.ts` và `irrigation-controller.ts`
(firmware ảo), route `src/api/routes/scenarios.ts`. Console: tab
**Môi trường & kịch bản** của mỗi thiết bị và khung **Kịch bản hàng loạt**
ở trang Kiểm thử tải.

## 1. Vấn đề trước đây và nguyên tắc mới

Trước đây Simulator cho mỗi số đo "bước ngẫu nhiên" trong toàn dải của
catalog (nhiệt độ −40…125 °C, mỗi lần ±1,65 °C), nên có lúc gửi 125 °C, khí
gas nhảy lung tung, độ ẩm đất không liên quan gì tới việc tưới hay mưa.

Nguyên tắc mới:

1. **Không có số ngẫu nhiên.** Mỗi số đo là hàm của thời gian, vùng khí hậu,
   các nguyên nhân vật lý đang tác động và đặc tính của cảm biến. Nhiễu đo
   được tạo bằng hàm băm (MAC, thời điểm lấy mẫu) nên cùng một thiết bị ở
   cùng một thời điểm luôn ra cùng một số: chạy lại là ra lại kết quả.
2. **Ba lớp, như thiết bị thật:**

   ```
   Môi trường (giá trị thật)  →  Cảm biến ảo                →  Firmware ảo
   khí hậu, bếp, vườn, bể,       dải đo, độ phân giải,          ngưỡng, mức nguy hiểm,
   mưa, Wi-Fi                     sai số riêng, nhiễu, độ trễ,   sự cố, tưới, mái che,
                                  lỗi, thời gian làm nóng        sự kiện MQTT
   ```

3. **Không nhập tay số đo.** Số đo do cảm biến tạo ra (nhiệt độ, độ ẩm, gas,
   khói, lửa, độ ẩm đất, mực nước, mưa, RSSI, uptime, mức nguy hiểm) không
   sửa trực tiếp được (API trả 409 `ENVIRONMENT_MANAGED_STATE`). Muốn đổi thì
   tạo **nguyên nhân vật lý** (rò gas, có lửa, mưa, đất khô…) và để mô hình
   tự sinh ra số đo; giá trị nào vượt dải đo thì cảm biến bão hòa ở trần như
   cảm biến thật (DHT11 không bao giờ báo quá 50 °C).
4. **Mỗi người dùng ảo ở một vùng**, tháng là tháng hiện tại, mưa theo
   "Thời tiết giả lập"/dự báo của Gateway cho nhà của người đó.

## 2. Khí hậu theo vùng (QCVN 02:2022/BXD)

Nguồn: QCVN 02:2022/BXD "Quy chuẩn kỹ thuật quốc gia về Số liệu điều kiện tự
nhiên dùng trong xây dựng", Phụ lục A. Các bảng được chép nguyên văn vào
`climate-data.ts`:

| Bảng | Nội dung | Dùng cho |
|---|---|---|
| A.1 | Tọa độ, độ cao trạm | vĩ độ cho bức xạ Ra |
| A.2 | Nhiệt độ trung bình tháng | mức trung bình của ngày |
| A.3, A.4 | Nhiệt độ cao nhất, thấp nhất trung bình tháng | ET0 Hargreaves |
| A.8 | Nhiệt độ trung bình từng giờ trong tháng | hình dạng ngày đêm |
| A.10 | Độ ẩm tương đối trung bình tháng | mức trung bình |
| A.13 | Độ ẩm tương đối trung bình từng giờ | hình dạng ngày đêm |

Ba vùng:

| Vùng | Trạm | Vĩ độ | Tỉnh đặt làm vị trí nhà |
|---|---|---|---|
| Miền Bắc | Láng (Hà Nội) | 21,03° N | `ha_noi` |
| Miền Trung | Đà Nẵng | 16,03° N | `da_nang` |
| Miền Nam | Cần Thơ | 10,03° N | `can_tho` |

**TP. Hồ Chí Minh (trạm Tân Sơn Hòa) không có số liệu trong các bảng A.2–A.4,
A.8, A.10, A.13 của quy chuẩn**, nên miền Nam dùng Cần Thơ — trạm gần nhất có
đủ bảng.

Cách tính tại một thời điểm (giờ Việt Nam, UTC+7):

- Lấy hình dạng ngày đêm từ A.8 (nhiệt độ) và A.13 (độ ẩm) của tháng hiện
  tại, nội suy tuyến tính giữa hai giờ.
- **Dịch cả đường cong** cho trung bình 24 giờ bằng đúng giá trị A.2 / A.10
  của tháng. Lý do: hai nhóm bảng của quy chuẩn lấy từ chuỗi số liệu khác
  nhau, trung bình các bảng giờ lệch A.2 tới 1,2 °C (Láng) và lệch A.10
  khoảng −2 đến −4 %RH; A.2/A.10 là giá trị tham chiếu theo tháng, bảng giờ
  chỉ cho hình dạng.
- Trong 12 giờ quanh thời điểm sang tháng, hai tháng được nối dần (tỷ lệ
  tuyến tính), để nửa đêm ngày 1 không có bước nhảy (Hà Nội tháng 11 → 12
  chênh 3,6 °C).
- Kiểm tra (test): trung bình 24 giờ bằng A.2 sai < 0,05 °C, bằng A.10 sai
  < 0,2 %RH cho cả 3 vùng, 12 tháng; trung bình năm của các bảng tháng khớp
  giá trị năm của quy chuẩn.

**Mỗi người dùng ảo một vùng**: vùng = băm(id tài khoản) mod 3, nên mọi thiết
bị của một người cùng một vùng, khởi động lại vẫn giữ nguyên, và 3 000 tài
khoản chia gần đều 3 vùng (test). Thiết bị xưởng không có người dùng ảo thì
dùng MAC. Khi đọc thời tiết lần đầu, nếu tài khoản chưa có vị trí nhà,
Simulator đặt vị trí nhà là tỉnh của vùng đó (`PUT /me/home-location`), nên
app cũng hiện thời tiết của đúng vùng.

## 3. Bếp (thiết bị An toàn bếp)

### 3.1 Nhiệt độ và độ ẩm trong bếp

- **Nhiệt độ** = nhiệt độ ngoài trời + 2 °C + phần do nấu ăn.
  TCVN 5687:2024 (§5.1.2) cho phòng thông gió tự nhiên mùa nóng: không khí
  trong nhà không nên nóng hơn ngoài trời quá 3 °C. **Giả định** 2 °C (nằm
  trong giới hạn đó) cho nhiệt từ người và thiết bị.
- **Độ ẩm** tính qua áp suất hơi nước, không cộng trừ %RH tùy tiện: áp suất
  hơi ngoài trời e = RH/100 · e°(T) với e°(T) = 0,6108·exp(17,27T/(T + 237,3))
  kPa (FAO-56, phương trình 11); trong bếp RH = e/e°(T_bếp). Vì bếp ấm hơn
  nên RH trong bếp thấp hơn ngoài trời đúng như vật lý, và khi bếp nóng lên
  (cháy) thì RH tụt.
- **Nấu ăn** (giả định): 3 bữa (khoảng 6:15, 11:15, 17:45, dài 20/40/50 phút,
  mỗi hộ lệch tối đa ±15–25 phút cố định theo MAC). Trong bữa, không khí ấm
  thêm tối đa 3 °C, hơi nước thêm 0,3 kPa, MQ-2 thấy khoảng 1 % LEL sản phẩm
  cháy (dưới ngưỡng đo 300 ppm của MQ-2), tăng theo hằng số thời gian 5 phút,
  giảm 10 phút. Mục đích: một ngày bình thường có biến động thật nhưng
  không bao giờ chạm ngưỡng cảnh báo (test: 3 vùng × 5 tháng × 3 thiết bị
  sai số khác nhau, 24 giờ mỗi lần, luôn "An toàn", không sự kiện nào).

### 3.2 Khí gas (LPG)

**Mô hình phòng trộn đều** (well-mixed room model, AIHA 2009; được đánh giá
thực nghiệm bởi Arnold, Shao & Ramachandran 2017):

```
dC/dt = G/V − (Q/V)·C   →   C(t) = C∞ + (C0 − C∞)·e^(−ACH·t),   C∞ = G/Q,  Q = ACH·V
```

- **Vùng cảm biến V = 5 m³** (giả định): bếp 10 m² × 2,5 m; LPG nặng hơn
  không khí 1,45–2 lần (OSHA) nên đọng sát sàn, đầu dò LPG đặt thấp; coi khí
  trộn đều trong lớp 0,5 m sát sàn.
- **Thông gió**: đóng kín 0,5 lần/giờ (thẩm thấu thông thường của nhà đóng
  cửa); quạt hút 5 lần/giờ (ASHRAE 62.2: hút liên tục ở bếp 5 lần thể tích
  bếp mỗi giờ).
- **LEL** = 1,9 % thể tích (butan; propan 2,1 %; OSHA/NIOSH, dùng giá trị
  thấp hơn cho an toàn). 10 % LEL = 1 900 ppm (NIOSH đặt IDLH của LPG là
  2 000 ppm, ghi chú "10 % of LEL").
- **Lưu lượng rò**:
  - Họng đốt mở không có lửa: P/(LHV·ρ) = 2,5 kW / (46 MJ/kg · 2,2 kg/m³)
    ≈ **1,5 L/phút** (công suất họng đốt 2,5 kW và hỗn hợp 50/50 là giả định;
    LHV propan 46,4, butan 45,7 MJ/kg; khối lượng riêng 1,88 / 2,45 kg/m³).
  - Tuột ống: lưu lượng do van điều áp giới hạn, **giả định 1,5 kg/h ≈
    11 L/phút**.
- Vì phương trình có nghiệm chính xác cho mọi bước thời gian, kết quả không
  phụ thuộc chu kỳ lấy mẫu; và **thời điểm vượt ngưỡng tính trước được**:
  t = −ln(1 − C_ngưỡng/C∞)/ACH (+ độ trễ MQ-2). Đây chính là "thời điểm dự
  kiến" của các kịch bản.

### 3.3 Lửa, khói và nhiệt khi cháy (kịch bản)

Giả định cho kịch bản cháy chảo dầu: không khí gần cảm biến nóng 10 °C/phút
tới 70 °C (nhanh hơn tiêu chí tăng nhiệt 8,3 °C/phút của đầu báo nhiệt —
tiêu chí đó tồn tại chính vì đám cháy phát triển nhanh vượt nó), khói được
MQ-2 thấy như gas 6 L/phút; dập lửa thì nguội 2 °C/phút và khói tan theo
thông gió.

## 4. Cảm biến ảo

### DHT11 (nhiệt độ, độ ẩm)

Datasheet DHT11 (Aosong / D-Robotics):

| Đặc tính | Datasheet | Simulator |
|---|---|---|
| Dải đo | 0–50 °C, 20–90 %RH | báo đúng trong dải; ngoài dải thì **bão hòa ở trần/sàn** |
| Độ phân giải | 1 °C, 1 %RH | số nguyên |
| Độ chính xác | ±2 °C, ±5 %RH | sai số riêng mỗi thiết bị (theo MAC) tối đa ±1,5 °C / ±3 %RH + nhiễu σ 0,25 °C / 0,5 %RH cắt ở ±0,5 °C / ±1 %RH → tổng luôn trong ±2 °C / ±5 %RH |
| Thời gian đáp ứng (63 %) | nhiệt 6–30 s, ẩm 6–15 s | trễ bậc nhất τ = 18 s / 10 s (giữa dải) |
| Lỗi đọc | — | firmware thật: đọc ra NaN → giữ giá trị hợp lệ cuối, báo `sensor_fault` |

### MQ-2 (gas và khói)

Datasheet MQ-2 (Zhengzhou Winsen):

- Dải đo LPG/propan 300–10 000 ppm → báo **tối đa 52,6 % LEL** (10 000 / 19 000);
  dưới 300 ppm số đo chỉ là sàn nhiễu (~0–1 % LEL).
- Điều kiện chuẩn 20 °C / 55 %RH; datasheet không cho thời gian đáp ứng →
  **giả định** trễ τ = 10 s. Nhiễu σ 0,2 % LEL.
- **Làm nóng 30 s** sau khi cấp điện (firmware `MQ2_WARMUP_MS = 30 000`):
  `calibration_state = warming_up`, mức nguy hiểm `sensor_fault`, rồi `ready`.
  Trong lúc làm nóng không có số đo (`gas_level = null`) và không xét ngưỡng
  gas: bộ nhiệt chưa đủ nóng thì MQ-2 thật đọc cao hơn nhiều so với thực tế.
  (Datasheet khuyên ủ 24–48 giờ cho độ ổn định lâu dài; firmware dùng 30 s.)
- **Một kênh analog**: firmware thật đặt `smoke_level = gas_level`; Simulator
  làm y như vậy. Đơn vị `normalized` của catalog được hiểu là **% LEL**
  (cảm biến đã hiệu chuẩn). Firmware thật (2.6.0, `mq2_sensor.h`) đổi điện áp
  AO ra % LEL: Rs/RL = (Vc − Vout)/Vout, R0 học một lần trong không khí sạch
  (Rs/R0 = 9,83 theo datasheet), rồi đường LPG của biểu đồ độ nhạy (Rs/R0 =
  1,62 ở 200 ppm, hệ số góc −0,47 trên trục log–log) cho ppm, chia cho LEL
  19 000 ppm.

### Cảm biến lửa

Chống dội 250 ms (`FLAME_DEBOUNCE_MS`) trong vòng đọc cảm biến 2 s
(`SENSOR_INTERVAL_MS`) như firmware: lửa xuất hiện được báo sau 2–4 s.

### Đầu dò độ ẩm đất, cảm biến bể, cảm biến mưa

- Đầu dò đất (điện dung) hiệu chuẩn 0 = khô, 100 = bão hòa: số đo = 100·θ/θs,
  sai số hiệu chuẩn mỗi đầu dò ±2 điểm (giả định), nhiễu σ 0,3.
- Cảm biến mức bể: 100·V/V_max, nhiễu σ 0,3 (gợn mặt nước).
- Cảm biến mưa: tấm ướt khi trời mưa; **chống dội giả định** (câu hỏi mở của
  phần cứng): ướt liên tục 10 s → `rain_detected = true` (`rain_started`), khô
  liên tục 10 phút → `false` (`rain_stopped`).

### Wi-Fi (RSSI)

ITU-R P.1238 (trong nhà): L = 20·log10(f) + N·log10(d) + Lf(n) − 28 dB, f =
2 437 MHz, N = 28 (nhà ở), Lf = 4 dB mỗi tầng. Mỗi thiết bị một khoảng cách
4–20 m và 30 % ở khác tầng (theo MAC), router phát 20 dBm (giả định) → mức
trung bình khoảng −40 đến −67 dBm; dao động σ 1,5 dB (người đi lại). −67 dBm
là ngưỡng "ổn định" thường dùng (Cisco).

### Uptime

Số giây từ lúc thiết bị ảo khởi động (trước đây tăng 1 mỗi lần gửi, sai).

## 5. Vườn (thiết bị Tưới cây)

Cân bằng nước vùng rễ theo FAO-56 (Allen và cộng sự 1998):

- **Đất thịt (loam)**, Rawls, Brakensiek & Saxton (1982): θs = 0,463, θFC =
  0,270, θWP = 0,117 m³/m³ (nằm trong FAO-56 Bảng 19). Tầng rễ Zr = 0,3 m
  (FAO-56 Bảng 22: rau ăn lá 0,3–0,5 m; giả định luống vườn) → TAW =
  1000(θFC − θWP)Zr = **45,9 mm** (phương trình 82).
- **ET0** Hargreaves (phương trình 52): 0,0023(Tmean + 17,8)(Tmax − Tmin)^0,5·0,408·Ra,
  với Tmax/Tmin/Tmean của tháng (A.3/A.4/A.2) và Ra theo vĩ độ, ngày trong năm
  (phương trình 21–25). Ví dụ: Hà Nội tháng 1 ≈ 2 mm/ngày, Cần Thơ tháng 4
  ≈ 4,9 mm/ngày (FAO-56 Bảng 2: nhiệt đới ẩm 3–5, nóng 5–7 mm/ngày).
- ET trải theo nửa hình sin từ 6:00 đến 18:00 (tích phân chính xác, tổng ngày
  đúng bằng ET0 với mọi bước lấy mẫu); ban đêm và lúc mưa ET = 0.
- **ETc** = Kc·Ks·ET0 với Kc = 1,0 (FAO-56 Bảng 12, rau nhỏ giữa vụ 1,0–1,05)
  và hệ số thiếu nước Ks = (TAW − Dr)/((1 − p)TAW), p = 0,4 (phương trình 84):
  đất càng khô càng bốc ít, không khô quá điểm héo.
- Nước trên θFC thoát xuống dưới với hằng số 12 giờ (giả định; FAO-56 coi
  là thoát trong ngày).
- **Mưa** 3 mm/giờ khi trời mưa: đúng lượng mưa "Thời tiết giả lập" của
  Gateway dùng (`forecast.ts`, kịch bản `raining`), thuộc cấp "mưa vừa"
  2,5–7,6 mm/giờ (AMS Glossary of Meteorology).
- **Bơm** 2 L/phút (giả định, bơm 12 V nhỏ) tưới luống 2 m² (giả định) =
  1 mm/phút ≈ +0,72 điểm độ ẩm đất mỗi phút; nước lấy từ **bể 100 L** (giả
  định, không tự châm), bể cạn thì bơm chạy khô không tưới được.

## 6. Firmware ảo: ngưỡng và quy tắc

### 6.1 An toàn bếp

Thứ tự và ngưỡng giống hệt firmware thật (`firmware/hazard-controller`
2.6.0, `hazard_risk.cpp`; test native kiểm từng ngưỡng):

| Thứ tự | Điều kiện | Mức |
|---|---|---|
| 1 | Có lửa | `emergency` (Khẩn cấp) |
| 2 | MQ-2 ≥ 20 % LEL (giữ đến khi < 18 %) | `alarm` (Báo động) |
| 3 | MQ-2 chưa sẵn sàng (làm nóng/lỗi) hoặc DHT11 lỗi | `sensor_fault` |
| 4 | MQ-2 ≥ 10 % LEL (giữ đến < 8 %), hoặc DHT11 ≥ 43 °C (giữ đến < 42 °C), hoặc tăng ≥ 8 °C trong 60 s, hoặc DHT11 ở 90 %RH đủ 10 phút | `warning` (Cần chú ý) |
| 5 | Còn lại | `normal` (An toàn) |

Cơ sở từng ngưỡng:

- **Gas 10 / 20 % LEL**: EN 50194-1 (đầu báo khí cháy dân dụng) — ngưỡng báo
  thường 10–20 % LEL; 10 % LEL cũng là IDLH của LPG (NIOSH). Vùng trễ 2 % LEL
  (giả định) để nhiễu không làm trạng thái nhảy qua lại và không bắn thông
  báo liên tục.
- **Nhiệt 43 °C** = 50 °C (nhiệt độ ứng dụng tối đa của đầu báo nhiệt lớp A1,
  EN 54-5; trùng với trần đo của DHT11) − 2 °C (sai số DHT11) − 8,3 °C/phút ×
  30 s (độ trễ lớn nhất của DHT11 ở tốc độ tăng của tiêu chí tăng nhiệt) ≈
  43,9 → làm tròn xuống 43 °C theo độ phân giải 1 °C. Ngưỡng cố định 54 °C
  của đầu báo A1 nằm ngoài dải đo DHT11 nên DHT11 chỉ cảnh báo sớm được;
  báo cháy là việc của cảm biến lửa.
- **Tăng nhiệt ≥ 8 °C trong 60 s**: tiêu chí rate-of-rise 15 °F/phút
  (8,3 °C/phút) của UL 521 / FM 3210; DHT11 bước 1 °C nên dùng 8 °C.
- **Ẩm 90 % đủ 10 phút**: DHT11 đo tối đa 90 %RH; ở trần đo lâu nghĩa là
  không khí gần ngưng tụ — datasheet MQ-2 cảnh báo ngưng tụ làm giảm độ nhạy.
  10 phút để bỏ qua hơi nước thoáng qua khi nấu (giả định).
- Theo lựa chọn của dự án, **nhiệt và ẩm chỉ góp vào "Cần chú ý"**, không mở
  sự cố; sự cố chỉ do gas/khói (báo động) hoặc lửa.

**Sự cố** (theo catalog): vào `alarm`/`emergency` khi đang `idle` → mở sự cố,
sự kiện `incident_started` (cause `gas`, `flame` hoặc `multiple`). Sự cố
**không tự đóng** khi hết nguy hiểm. `acknowledge_incident`: phải đúng mã sự
cố → `incident_acknowledged` (source `remote`). `reset_incident`: đúng mã,
hết nguy hiểm, cảm biến khỏe → `incident_resolved`; sai điều kiện thì thiết
bị từ chối (`INCIDENT_ID_MISMATCH`, `HAZARD_STILL_ACTIVE`, `SENSOR_FAULT`).

**Sự kiện từ cảm biến**: `flame_detected` khi có lửa; khi MQ-2 vào vùng cảnh
báo: không có lửa → `gas_threshold_crossed`, có lửa → `smoke_threshold_crossed`
(một kênh MQ-2: có lửa thì đó là khói), mỗi lần vào vùng chỉ một sự kiện.

### 6.2 Tưới cây

- Ngưỡng là **hằng số của catalog** (app hiện đúng các số này): mục tiêu 50,
  trễ 5 → **bắt đầu tưới ≤ 45 %, dừng ≥ 50 %** hoặc hết chu kỳ 300 s, tối đa
  900 s, nghỉ 60 s giữa hai lần.
- Thang đo đất là θ/θs của đất thịt, nên 45 % ↔ θ = 0,208 ↔ đã cạn 40 % nước
  hữu hiệu (TAW), đúng bằng hệ số p của cà chua (0,40) và nằm giữa xà lách
  (0,30) và bắp cải (0,45) trong FAO-56 Bảng 22: ngưỡng của catalog hợp lý về
  nông học. Dừng ở 50 % (cạn 25 %) chừa chỗ cho mưa.
- Muốn tưới mà không được: báo một lần mỗi đợt `automatic_watering_suppressed`
  với lý do `soil_sensor_fault`, `reservoir_unknown`, `low_water` hoặc
  `cooldown`.

### 6.3 Bể nước

- `low` khi dưới **10 %**: không đủ nước cho một chu kỳ mặc định của catalog
  (300 s × 2 L/phút = 10 L = 10 % của 100 L); firmware chỉ tưới khi nước
  `available`, nên đang tưới mà xuống dưới 10 % thì bơm dừng (`low_water`).
- `empty` khi ≤ 2 % (giả định: đầu hút sắp hút khí). Trễ 2 điểm cho cả hai.
- Đổi trạng thái → `water_availability_changed {from, to}`.

### 6.4 Mái che

Chế độ tự động: có mưa (sau chống dội 10 s) thì tự đóng mái (5 s) và không cho
mở khi còn mưa (giữ nguyên logic cũ, nay `rain_detected` do cảm biến mưa tạo).

## 7. Lấy mẫu và gửi dữ liệu

- Firmware thật đọc cảm biến mỗi 2 s, gửi telemetry định kỳ và **gửi ngay**
  khi mức nguy hiểm đổi. Simulator: khi có thay đổi nhanh (đang rò gas, có
  lửa, nhiệt/ẩm đang bị giữ, gas còn cao, đang chống dội mưa) hoặc đang chạy
  kịch bản, thiết bị lấy mẫu mỗi 2 s và gửi ngay khi trạng thái quan trọng
  đổi (mức nguy hiểm, sự cố, còi, lửa, trạng thái cảm biến, nước, mưa, mái,
  bơm). Lúc yên tĩnh chỉ lấy mẫu theo chu kỳ telemetry (khí hậu thay đổi
  chậm), để 30 000 thiết bị không tốn CPU vô ích. Khi bơm chạy, đất và bể được
  tính mỗi giây.
- Kết thúc làm nóng MQ-2 có một lần lấy mẫu riêng đúng lúc 30 s.

## 8. Nối với "Thời tiết giả lập" của Gateway

- Simulator đọc `GET /weather` **như app của người dùng ảo** (cửa chính thức),
  nên theo đúng thứ tự của Gateway: thời tiết giả lập của tài khoản → của
  tỉnh/toàn quốc (`WEATHER_MODE=mock`) → dự báo thật của khu vực.
- **Chỉ lấy mưa** (`current.raining`). Nhiệt độ và độ ẩm vẫn theo QCVN của
  vùng vì thời tiết giả lập "Nắng" mặc định 31 °C quanh năm, trái với mùa
  (Hà Nội tháng 1 trung bình 16,6 °C).
- Chỉ đọc cho tài khoản có cảm biến mưa hoặc vườn; mỗi tài khoản mỗi
  `SIM_WEATHER_POLL_SECONDS` (mặc định 120 s), tối đa `SIM_WEATHER_CONCURRENCY`
  (4) cùng lúc và `SIM_WEATHER_MAX_REQUESTS_PER_SECOND` (5) tổng cộng: 5 000
  tài khoản thì mỗi tài khoản khoảng 17 phút một lần, để bài kiểm thử tải
  không bị lượt đọc thời tiết lấn át. `SIM_WEATHER_POLL_SECONDS=0` tắt nối.
- Không đọc được (thời tiết tắt, chưa có phiên) thì coi là trời khô và hỏi
  lại thưa hơn 4 lần.

## 9. Tác động vật lý (API)

`POST /api/devices/:mac/environment` (Console: tab Môi trường & kịch bản):

| `type` | Nội dung |
|---|---|
| `intervene` | `gas_leak_l_min` (0–60), `ventilation` (`closed`/`exhaust`), `flame`, `kitchen_temperature` / `kitchen_humidity` (`{target, rate_per_min}`: không khí đổi dần tới giá trị rồi giữ, không nhảy), `dht_fault`, `mq2_fault`, `soil_sensor_fault`, `tank_sensor_fault`, `rain` (`true`/`false`; `null` = theo Gateway), `wifi_rssi` (−100…−20). `null` = bỏ tác động |
| `soil`, `tank` | đặt độ ẩm đất / mực nước (điều kiện đầu của thử nghiệm) |
| `reboot` | khởi động lại (MQ-2 làm nóng lại, uptime về 0) |
| `reset` | bỏ mọi tác động, bếp về trạng thái tự nhiên ngay |

`GET /api/devices/:mac/environment` trả giá trị thật của môi trường cạnh số
đo của cảm biến (Console hiện thành bảng "Thật / Cảm biến báo").

## 10. Danh mục kịch bản

Kịch bản = chuỗi nguyên nhân theo thời gian + phản ứng firmware phải có, mỗi
phản ứng có **thời điểm dự kiến tính từ chính mô hình** và hạn chót (dự kiến
× 1,15 + 6 s, tức hai lần lấy mẫu). Chạy theo thời gian thực. Kết thúc,
Simulator đợi 10 s rồi đọc lại sự kiện của thiết bị qua API (như chủ thiết
bị) để kiểm tra **hệ thống đã ghi nhận đủ sự kiện** và đo độ trễ thiết bị →
API. API: `GET|POST|DELETE /api/devices/:mac/scenario`, danh mục
`GET /api/scenarios`.

Thời điểm dưới đây cho thiết bị không sai số, bếp 26 °C / 70 %RH; khi chạy,
Simulator tính lại theo đúng sai số và môi trường của thiết bị đó.

| Kịch bản | Diễn biến | Kiểm tra (dự kiến · hạn) |
|---|---|---|
| Quên khóa bếp gas (1,5 L/phút) | rò vào bếp đóng kín; phút 15 khóa van, bật quạt hút | "Cần chú ý" + `gas_threshold_crossed` 6:45 · 7:52; báo động, còi, `incident_started` (gas) 13:43 · 15:53; hết báo động 17:34 · 20:19; "An toàn" 27:18 · 31:31; sự cố vẫn mở tới cuối |
| Tuột ống dẫn gas (11 L/phút) | phút 3 khóa van, bật quạt hút | cảnh báo 1:00 · 1:16; báo động 1:51 · 2:14; hết báo động 11:18 · 13:06; "An toàn" 21:02 · 24:17; sự cố vẫn mở |
| Cháy chảo dầu | lửa 4 phút, rồi dập + quạt hút | "Khẩn cấp" + `flame_detected` + `incident_started` (lửa) 0:02 · 0:08; DHT11 chạm trần 50 °C ~2:39 · 4:30; không giá trị nào vượt dải; rời "Khẩn cấp" khi hết lửa 4:02 · 4:10; về "An toàn" trước 21:00 |
| Bếp nóng bất thường (47 °C) | nóng 2 °C/phút tới 47 °C, phút 14 nguội | "Cần chú ý" khi đọc ≥ 43 °C 8:33 · 10:16; không báo động suốt; "An toàn" 17:03 · 20:03 |
| Nhiệt tăng nhanh (12 °C/phút) | tăng 14 °C trong 70 s | "Cần chú ý" do tăng nhanh 0:55 · 1:40; không báo động; về "An toàn" |
| Nồm ẩm | ẩm lên 97 % (3 %/phút), giữ, rồi khô | chưa cảnh báo trước 10 phút ở 90 %; "Cần chú ý" 16:50 · 19:58; hết cảnh báo 22:50 · 24:20 |
| DHT11 hỏng | 2 phút | `sensor_fault` 0:02 · 0:08; thay xong "An toàn" 2:02 · 2:10 |
| MQ-2 lỗi | 2 phút | `fault` + `sensor_fault`; trở lại `ready` + "An toàn" |
| Mất điện rồi có điện lại | khởi động lại | `warming_up` + `sensor_fault`, uptime về 0; sau 30 s `ready` + "An toàn" 0:32 · 0:40 |
| Đất khô → tự tưới | tự động, đất 43 % | tự bật bơm (`watering_started` automatic) 0:02 · 0:20; đất tăng ≥ 1,5 điểm 2:05 · 3:20; dừng sau chu kỳ 300 s 5:02 · 5:20; không tưới lại (≈ 46,6 %) |
| Bể sắp cạn khi đang tưới | bể 14 %, bấm tưới | bơm chạy; `water_availability_changed` available → low 2:00 · 2:44; bơm dừng `low_water` 2:01 · 2:46 |
| Đầu dò đất hỏng (tự động) | 2 phút | `fault` + `automatic_watering_suppressed` (soil_sensor_fault); không bơm; thay xong `ready` |
| Trời mưa → mái tự đóng | mái mở, tự động; mưa 5 phút | `rain_detected` + `rain_started` 0:22 · 0:32; mái đóng 0:27 · 0:42; `rain_stopped` sau 10 phút khô 15:02 · 15:22 |
| Wi-Fi yếu (−80 dBm) | 3 phút | RSSI ≤ −76 dBm; trở lại > −72 dBm |

**Kịch bản hàng loạt** (`/api/simulation-runs/:id/scenario-batch`; Console:
trang Kiểm thử tải): cùng một kịch bản trên tối đa 2 000 thiết bị hợp kịch bản
của một run, khởi động rải đều trong N giây; bảng tổng hợp số thiết bị đạt /
không đạt từng kiểm tra, trung vị và chậm nhất của thời điểm thực tế, số sự
kiện hệ thống đã ghi và độ trễ trung vị.

## 11. Kiểm chứng

`npm test` trong `device-simulator/backend` (186 test), trong đó:

- `environment.test.ts`: QCVN (trung bình tháng, nối tháng), ET0 trong dải
  FAO-56 và tích phân chính xác, các phương trình vật lý, **một ngày bình
  thường không bao giờ cảnh báo** (3 vùng × 5 tháng × 3 thiết bị × 24 giờ),
  cảm biến bão hòa đúng dải, MQ-2 làm nóng 30 s, vòng đời sự cố, hoãn tưới
  chỉ báo một lần, không nhập tay số đo, chia vùng đều, giới hạn lượt đọc
  thời tiết.
- `scenarios.test.ts`: chạy **từng kịch bản** trên mô hình + firmware ảo với
  đồng hồ giả, 5 thiết bị có sai số âm/dương khác nhau × 2 vùng/mùa: mọi kiểm
  tra phải đạt trước hạn. Ở các kịch bản gas, thời điểm thực tế lệch dự kiến
  dưới 5 % (ví dụ cảnh báo lúc 6:29, dự kiến 6:45: sớm hơn vì nhiễu của MQ-2
  tới ±0,6 % LEL; báo động 13:38 so với 13:43).
- `runtime-environment.test.ts`: thiết bị ảo chạy thật (đồng hồ giả, không
  MQTT): làm nóng MQ-2, chạy kịch bản tuột ống tới báo động, lửa → khẩn cấp.

## 12. Giả định và giới hạn

Giả định (đều đánh dấu `ASSUMPTION` trong `parameters.ts`): kích thước bếp và
vùng cảm biến 5 m³; +2 °C do nhà; lịch và mức của nấu ăn; công suất họng đốt
2,5 kW, hỗn hợp LPG 50/50, van điều áp 1,5 kg/h; trễ MQ-2 10 s; nhiệt và khói
khi cháy; thời gian 10 phút của quy tắc ẩm; luống 2 m², tầng rễ 0,3 m, bơm
2 L/phút, bể 100 L, ngưỡng cạn 2 %, thoát nước 12 giờ; chống dội mưa 10 s /
10 phút; router 20 dBm, khoảng cách 4–20 m; sai số hiệu chuẩn đầu dò đất.

Giới hạn:

- Mỗi bếp một vùng cảm biến trộn đều; không mô phỏng luồng khí cục bộ quanh
  chỗ rò (gần chỗ rò nồng độ cao hơn, xa thì thấp hơn).
- MQ-2: không mô phỏng ảnh hưởng chéo của nhiệt độ/độ ẩm lên độ nhạy và
  đỉnh nhiễu lúc mới cấp điện.
- Khí hậu là trung bình nhiều năm (QCVN), không có đợt rét/nóng bất thường
  trừ khi tạo bằng tác động hoặc kịch bản; mưa chỉ đến từ Gateway hoặc
  Console.
- Tác động và kịch bản nằm trong bộ nhớ: khởi động lại Simulator thì chúng
  dừng (đất, bể, mưa được dựng lại từ trạng thái đã lưu).
- Chưa có thiết bị thật. Firmware tham chiếu `hazard-controller` 2.6.0 đã dùng
  đúng ngưỡng và cách đổi MQ-2 ra % LEL như Simulator (test native), nhưng chưa
  build/nạp cho ESP32 và chưa kiểm trên phần cứng đã hiệu chuẩn; tài liệu này là
  hợp đồng mà thiết bị thật phải theo.

## 13. Tài liệu tham khảo

1. Bộ Xây dựng (2022). *QCVN 02:2022/BXD — Quy chuẩn kỹ thuật quốc gia về Số
   liệu điều kiện tự nhiên dùng trong xây dựng*, Phụ lục A (bảng A.1–A.4, A.8,
   A.10, A.13).
2. Bộ Khoa học và Công nghệ (2024). *TCVN 5687:2024 — Thông gió, điều hòa
   không khí — Tiêu chuẩn thiết kế*, §5.1.2 và Phụ lục A.
3. Allen R.G., Pereira L.S., Raes D., Smith M. (1998). *Crop
   evapotranspiration — Guidelines for computing crop water requirements*.
   FAO Irrigation and Drainage Paper 56. Phương trình 11, 21–25, 52, 82–84;
   Bảng 2, 12, 19, 22.
4. Rawls W.J., Brakensiek D.L., Saxton K.E. (1982). Estimation of soil water
   properties. *Transactions of the ASAE* 25(5): 1316–1320.
5. AIHA (2009). *Mathematical Models for Estimating Occupational Exposure to
   Chemicals*, 2nd ed. (Keil C.B., Simmons C.E., Anthony T.R., eds.) — mô hình
   phòng trộn đều.
6. Arnold S.F., Shao Y., Ramachandran G. (2017). Evaluating well-mixed room
   and near-field–far-field model performance under highly controlled
   conditions. *J Occup Environ Hyg* 14(6): 427–437. doi:10.1080/15459624.2017.1285492
7. OSHA Occupational Chemical Database — Liquefied Petroleum Gas
   (https://www.osha.gov/chemicaldata/484); NIOSH Pocket Guide to Chemical
   Hazards — LPG: LEL 2,1 % (propan) / 1,9 % (butan), IDLH 2 000 ppm (10 % LEL).
8. EN 50194-1:2009. *Electrical apparatus for the detection of combustible
   gases in domestic premises* (ngưỡng báo thường 10–20 % LEL).
9. ANSI/ASHRAE Standard 62.2. *Ventilation and Acceptable Indoor Air Quality
   in Residential Buildings* — hút liên tục ở bếp 5 lần thể tích/giờ.
10. EN 54-5. *Fire detection and fire alarm systems — Part 5: Heat detectors
    — Point detectors* (lớp A1: nhiệt độ ứng dụng tối đa 50 °C).
11. UL 521 / FM Approvals 3210 — tiêu chí tăng nhiệt 15 °F/phút (8,3 °C/phút)
    của đầu báo nhiệt.
12. Aosong / D-Robotics. *DHT11 Humidity & Temperature Sensor* datasheet.
13. Zhengzhou Winsen Electronics. *MQ-2 Flammable Gas and Smoke Sensor*
    datasheet.
14. ITU-R Recommendation P.1238. *Propagation data and prediction methods
    for the planning of indoor radiocommunication systems*.
15. American Meteorological Society. *Glossary of Meteorology* — "rain"
    (cấp cường độ nhẹ < 2,5, vừa 2,5–7,6, to > 7,6 mm/giờ).
16. Firmware dự án: `firmware/hazard-controller/include/board_config.h`
    (`SENSOR_INTERVAL_MS`, `MQ2_WARMUP_MS`, `FLAME_DEBOUNCE_MS`),
    `include/hazard_risk.h` (ngưỡng), `src/hazard_risk.cpp`
    (`HazardRiskEvaluator`), `src/mq2_sensor.cpp` (% LEL) và `src/main.cpp`
    (`updateSensors`).
