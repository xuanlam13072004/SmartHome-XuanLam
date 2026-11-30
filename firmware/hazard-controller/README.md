# Hazard Controller firmware

Firmware tham chiếu cho `prod_hazard_mitigation` revision 6, dùng ESP32 +
MQ2 + cảm biến lửa + DHT11 + buzzer + nút tắt âm cục bộ. Phiên bản 2.6.0.

## Mức nguy hiểm và ngưỡng

Cùng thứ tự và ngưỡng với firmware ảo của Simulator (`include/hazard_risk.h`;
nguồn của từng ngưỡng: `docs/architecture/simulator-models.md` mục 6.1):

| Thứ tự | Điều kiện | Mức |
|---|---|---|
| 1 | Cảm biến lửa báo có lửa (chống dội 250 ms) | `emergency` |
| 2 | MQ-2 ≥ 20 % LEL (giữ tới khi < 18 %) | `alarm` |
| 3 | MQ-2 đang làm nóng/học R0/lỗi, hoặc DHT11 đọc lỗi | `sensor_fault` |
| 4 | MQ-2 ≥ 10 % LEL (giữ tới < 8 %), hoặc ≥ 43 °C (giữ tới < 42 °C), hoặc tăng ≥ 8 °C trong 60 s, hoặc 90 %RH liền 10 phút | `warning` |
| 5 | Còn lại | `normal` |

Gas 10/20 % LEL theo EN 50194-1 (10 % LEL cũng là IDLH của LPG); 43 °C = 50 °C
(đầu báo nhiệt lớp A1, EN 54-5) − 2 °C (sai số DHT11) − độ trễ DHT11; tăng
8 °C/phút theo tiêu chí rate-of-rise UL 521 / FM 3210. Nhiệt và ẩm chỉ đưa tới
`warning`; sự cố chỉ mở do gas (`alarm`) hoặc lửa.

## MQ-2 đo theo % LEL

`gas_level` (và `smoke_level`, cùng một kênh) là % LEL của LPG
(`include/mq2_sensor.h`): Rs/RL = (Vc − Vout)/Vout từ điện áp AO; R0 học một
lần trong không khí sạch (Rs/R0 = 9,83 theo datasheet); đường LPG của biểu đồ
độ nhạy (1,62 ở 200 ppm, hệ số góc −0,47 log–log) cho ppm; LEL = 19 000 ppm;
tối đa 52,6 % LEL (đỉnh dải 10 000 ppm). Vì R0 học tại chỗ nên không cần biết
điện trở tải RL của module.

- **30 s đầu** sau khi cấp điện: làm nóng, `calibration_state = warming_up`,
  `gas_level = null`, không xét ngưỡng gas (bộ nhiệt chưa đủ nóng thì đọc quá
  cao), mức nguy hiểm `sensor_fault`.
- **Lần đầu bật**: thêm 30 s học R0 (15 mẫu, vẫn `warming_up`), lưu NVS
  (`hazard-v2`/`mq2R0`). **Bật lần đầu ở nơi không khí sạch**; học R0 trong
  gas sẽ làm firmware báo thấp hơn thực tế. Muốn học lại: build một lần với
  `-D SMARTHOME_MQ2_RECALIBRATE=1`, bật ở nơi không khí sạch, rồi build lại
  không có cờ đó.
- **Đấu dây**: module MQ-2 cấp 5 V (bộ nhiệt cần 5,0 V ±0,1 V); AO qua cầu
  chia 10 kΩ/20 kΩ vào GPIO34 (`SMARTHOME_MQ2_DIVIDER_RATIO = 0.6667`; nối
  thẳng thì đặt `1.0`). ADC của ESP32 chỉ đo được từ khoảng 150 mV: điện áp ở
  chân ADC thấp hơn thế bị coi là lỗi cảm biến (`calibration_state = fault`,
  mức `sensor_fault`) vì không phân biệt được không khí sạch với bộ nhiệt hỏng
  hay đứt dây. Nếu ở không khí sạch mà vẫn báo lỗi, RL của module quá nhỏ cho
  ADC này: thay RL lớn hơn (ví dụ 10 kΩ; datasheet cho phép chỉnh RL).

## Hành vi an toàn

- Cảm biến và còi hoạt động cục bộ, không phụ thuộc Internet.
- Nguy hiểm `alarm` hoặc `emergency` bật còi ngay.
- Nút tại chỗ tắt còi 60 giây. Lệnh từ backend chỉ nhận 1, 3, 5, 10 hoặc
  30 phút.
- Còi mặc định ở trạng thái chờ và tự bật khi mức nguy hiểm là `alarm` hoặc
  `emergency`; người dùng không điều khiển bật còi thủ công trong ứng dụng.
- Người dùng có thể tắt còi trước hoặc trong cảnh báo. Trong khoảng tắt, còi
  giữ im nhưng incident, telemetry và cảnh báo trên ứng dụng vẫn hoạt động.
- Khi hết hạn, còi bật ngay nếu nguy hiểm còn tồn tại; nếu an toàn, còi quay
  lại trạng thái chờ.
- Người dùng có thể bật lại cảnh báo trước hạn từ ứng dụng hoặc nhấn nút tại
  chỗ lần nữa. Deadline bị hủy; còi kêu ngay nếu đang nguy hiểm, nếu không thì
  trở về trạng thái chờ.
- `test_siren` chỉ chạy 1–30 giây và bị từ chối khi đang có nguy hiểm.
- Deadline tắt còi được lưu trong NVS. Nếu thiết bị khởi động lại mà chưa lấy
  được thời gian NTP, firmware chọn fail-safe: không kéo dài trạng thái tắt còi.

## Cấu hình và build

Các chân GPIO, Wi-Fi, MQTT và thông số điện của MQ-2 nằm tại
`include/board_config.h` và có thể override bằng PlatformIO build flags (ngưỡng
nằm ở `include/hazard_risk.h`). Ví dụ:

```ini
build_flags =
    -D SMARTHOME_WIFI_SSID=\"MyWifi\"
    -D SMARTHOME_WIFI_PASSWORD=\"secret\"
    -D SMARTHOME_MQTT_HOST=\"192.168.1.10\"
```

Sau khi cài PlatformIO:

```powershell
pio test -e native
pio run -e esp32dev
pio run -e esp32dev -t upload
pio device monitor
```

Không đưa mật khẩu thật vào Git. Với môi trường triển khai, truyền secret qua
build flags/CI secret hoặc cơ chế provisioning riêng.

## Danh tính MQTT

Broker bắt buộc xác thực (`docs/architecture/mqtt-security.md`). Firmware luôn
đăng nhập với username = MAC của thiết bị và chỉ được dùng topic
`smarthome/<MAC>/...`. Mật khẩu là secret riêng của từng thiết bị, cấp ở bước
factory:

```powershell
docker compose exec api-gateway node dist/tools/factory.js mqtt-password AA:BB:CC:DD:EE:FF
```

Thiết bị phải có bản ghi xưởng (`factory_devices`) trước. Ghi giá trị
`mqttPassword` in ra vào NVS namespace `factory`, key `mqttPassword`; mật khẩu
chỉ in một lần, hệ thống chỉ giữ hash (bảng `mqtt_accounts`, EMQX kiểm tra khi
thiết bị đăng nhập). Chạy lại lệnh sẽ xoay mật khẩu; `mqtt-revoke` thay cho
`mqtt-password` để thu hồi.
Riêng mạng lab có thể dùng `-D SMARTHOME_MQTT_PASSWORD=\"...\"` làm dự phòng
khi NVS chưa có giá trị. Kết nối chưa có TLS nên chỉ dùng trong mạng tin cậy.

## Giới hạn phần cứng chưa được phép đoán

`database/catalog-v2/hardware-profile.json` vẫn chưa chốt GPIO thực tế, mạch
MQ2 (RL, cầu chia) và debounce cảm biến lửa. Ngưỡng đã chọn có cơ sở (mục trên)
nhưng thiết bị này là tham chiếu để học và test tích hợp, không phải đầu báo
đã chứng nhận; độ chính xác % LEL phụ thuộc lần học R0 và đường cong datasheet
(sai số MQ-2 lớn, nhạy với nhiệt độ/độ ẩm).

MQ2 chỉ có một tín hiệu analog, nên firmware báo `gas_level` và `smoke_level`
từ cùng một giá trị % LEL. Muốn phân biệt đáng tin cậy hai loại nguy cơ cần cảm
biến hoặc mô hình bổ sung.

Backend đã có contract Hub–Node nhưng repository chưa chốt giao thức vô tuyến
vật lý giữa các ESP32 (ESP-NOW, BLE Mesh hoặc giao thức khác). Firmware này hỗ
trợ đầy đủ thiết bị Hub và Node ở `direct_fallback`; nếu Hub nhận lệnh relay cho
Node khi chưa có adapter vô tuyến, nó trả ACK lỗi
`EMBEDDED_RELAY_TRANSPORT_UNCONFIGURED` thay vì báo thành công giả. Phần adapter
vô tuyến cần được triển khai sau khi giao thức vật lý được chốt.

Vì chưa có adapter vô tuyến, firmware **không gửi `network_fingerprint`** trong
presence: backend để mỗi bộ ESP32 thật là Hub của mạng riêng, không gộp nó với
thiết bị khác (nếu gộp, bộ làm Node sẽ im lặng và lệnh gửi qua Hub bị từ chối).
Khi có adapter, firmware gửi `network_fingerprint` = sha256 (hex thường) của
`smarthome.network.v1\n<SSID>\n<IP gateway>\n<netmask>` trong mọi presence,
kể cả presence chưa có `transport` lúc chờ được nhận; backend tự gộp các thiết
bị cùng chủ, cùng mạng (`docs/architecture/README.md`, mục Hub–Node). Assignment
của một mạng khác được nhận bất kể epoch (thiết bị được chuyển mạng).
