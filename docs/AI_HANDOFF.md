# SmartHome-XuanLam — tài liệu bàn giao cho AI tiếp tục dự án

> Cập nhật: 2026-12-01 chiều (mục đầu: đợt sửa 4 sau rà soát — Trợ giúp đủ mọi tính năng, test Simulator chạy không cần .env; tiếp theo: đợt sửa 3 — chữ và giao diện cho người dùng cuối: màn quét QR, thêm thiết bị, Giọng nói, mạng Hub–Node bằng lời dễ hiểu, trang thiết bị có nút quay lại, bỏ màn /init; tiếp theo: đợt sửa 2 — trạng thái thiết bị không bị ghi đè, lệnh lỗi chỉ hoàn lại đúng giá trị đó, tự kết nối lại khi quay về app, báo cháy/gas/khói toàn màn hình; tiếp theo: đợt sửa 1 — mở app khi mất mạng, Thử lại ở Tổng quan, lời báo lỗi, biểu tượng app quả cầu Ace và màn hình lúc mở không còn trắng; tiếp theo: sửa nút Đăng xuất, màn chờ/đăng nhập/đăng ký mới có Ace, "cần chú ý" nói rõ thiết bị và Ace trả lời khớp; tiếp theo: app và trợ lý tên Ace; tiếp theo: thiết bị quét QR tự vào Hub–Node, ngưỡng báo cháy firmware khớp Simulator, giới hạn máy chủ media; tiếp theo: mở cửa từ xa cần mã PIN do chính cửa kiểm tra, thẻ thiết bị chờ thiết bị trả lời, sửa màn hình đỏ của hộp thoại nhập; tiếp theo: Simulator có mô hình môi trường, cảm biến ảo và kịch bản kiểm thử; thanh toán không còn chế độ thử; broker EMQX, API xưởng). Đây là bản tóm lược định hướng và bản đồ đọc code, không thay cho việc kiểm tra trạng thái Git, test hoặc code liên quan trước mỗi lần sửa.

## Hướng dẫn nhanh cho AI nhận bàn giao

Bạn đang làm việc trong monorepo SmartHome-XuanLam. Trước khi sửa:

1. Đọc file này, `docs/architecture/README.md`, `database/README.md` và README của module liên quan.
2. Chạy `git status --short` và kiểm tra diff của đúng các file cần đụng. Working tree đang có nhiều thay đổi chưa commit; đó có thể là công việc của người dùng. Không reset, checkout, clean hoặc ghi đè hàng loạt.
3. Xác nhận hành vi từ source hiện tại và test. Không xem nội dung tài liệu cũ, cuộc hội thoại trước hay knowledge graph là bằng chứng code hiện đang chạy.
4. Không chạy migration phá hủy, xóa dữ liệu trên ổ E, hoặc `docker compose down -v` nếu chưa có yêu cầu rõ ràng.
5. Khi test simulator, dùng DB/test data được giới hạn rõ ràng; không để lại user, device, file video hoặc dữ liệu rác trong hệ thống người dùng.

Không được giả định dịch vụ Docker hiện đang chạy hoặc image đã được rebuild. Kiểm tra trạng thái thực tế trước khi hướng dẫn/chạy.

## Thay đổi ngày 2026-12-01 (chiều): đợt sửa 4 sau rà soát app (đợt cuối)

Đợt 4 = mục 20, 23. Cả 23 việc của báo cáo rà soát đã xong.

- **Trợ giúp đủ mọi tính năng** (mục 20, `help_topics.dart`): thêm hướng dẫn Xếp thiết bị
  theo phòng, Tạo và chạy kịch bản, Tự động hóa, Mở cửa từ xa bằng mã PIN, Trò chuyện với
  trợ lý Ace, Đăng ký giọng nói, Gói dịch vụ; "Thêm thiết bị mới" dùng tên nút và ô mới
  ("+ Thêm", "Mã thiết bị", "Mã bảo mật", "Kết nối"). Mỗi bước khớp tên nút, menu và quy tắc
  hiện có (PIN 6 số, sai 3 lần khóa 30 giây, tự khóa lại sau 30 giây; giọng nói khóa 15
  phút sau 5 lần bị từ chối; QR thanh toán 15 phút, nhắc trước 3 và 1 ngày). Đổi giao diện
  hay quy tắc thì sửa hướng dẫn cùng lúc. Test `test/help_topics_test.dart` (đủ chủ đề,
  không có chữ dành cho lập trình viên).
- **Test Simulator chạy không cần `.env`** (mục 23): `device-simulator/backend/test/setup-env.ts`
  được nạp trước mọi tệp test (`"test": "tsx --import ./test/setup-env.ts --test …"`), cho
  mỗi biến bắt buộc của `src/config/env.ts` một giá trị thử trỏ vào cổng đóng trên máy
  (không test nào chạm hệ thống thật). Giá trị đã có trong biến môi trường được giữ. Kết
  quả: 186/186 (trước đây 108/126 vì 18 tệp dừng ngay lúc nạp cấu hình). README của
  Simulator có mục "Tests".

## Thay đổi ngày 2026-12-01 (chiều): đợt sửa 3 sau rà soát app

Đợt 3 = mục 12–14, 16–19, 21, 22 (mục 15 đã làm ở đợt 1). Nguyên tắc: người dùng chỉ thấy
những gì họ hiểu và làm được; không nhắc Simulator, JSON, MAC, Hub/Node, số phiên.

- **Màn quét QR** (`qr_scanner_screen.dart`, mục 12, 13, 21):
  - Hộp "Dán mã ghép nối" nói về tem QR, gợi ý "Dán mã ghép nối vào đây", không còn
    "trong Simulator…", mẫu JSON hay "nhấn Ctrl+V".
  - Camera lỗi → khối tiếng Việt `_CameraProblem` theo `MobileScannerErrorCode`: không có
    quyền ("Ace chưa được dùng camera" + Thử lại), máy không có camera (không Thử lại), lỗi
    khác (Thử lại). `errorBuilder` của thư viện chỉ còn nền đen.
  - Bố cục theo kích thước màn: câu hướng dẫn ngay trên khung quét, hai nút ở đáy trong
    `SafeArea`; ở 320 px không còn đè nhau. Nút đèn chỉ hiện khi camera đang chạy.
  - `QRScannerScreen(controller:)` cho test truyền camera không tự bật.
- **Thêm thiết bị bằng tay** (`add_device_sheet.dart`, mục 14): "Mã thiết bị", "Mã bảo
  mật"; `DeviceClaimRules` khớp `claimSchema` của Gateway (mã dạng AA:BB:…, mã bảo mật
  8–128 ký tự, tên tối đa 120, giới hạn im lặng bằng `LengthLimitingTextInputFormatter`).
- **Thẻ Giọng nói** (`voice_screen.dart`, mục 16): bỏ AS-norm/cosine, số phiên bản chống
  giả mạo, "tối đa N mẫu", "ngưỡng mặc định"; ví dụ "Đã nhớ 5 mẫu giọng của bạn",
  "30 ngày qua: nhận ra bạn 12 lần, từ chối 1 lần".
- **Mạng Hub–Node bằng lời dễ hiểu** (mục 17, người dùng chốt "Đổi sang lời dễ hiểu"):
  - `DeviceTopologyPanel` chỉ còn một câu chính + một câu giải thích
    (`DeviceTopologyPanel.explain`): "Đang là thiết bị trung tâm", "Kết nối qua Cửa chính",
    "Đang kết nối thẳng tới máy chủ", "Thiết bị đang ngoại tuyến". Bỏ thứ tự ưu tiên, phiên
    topology, MAC của Hub, mã mạng.
  - Tên thiết bị trung tâm lấy từ `DeviceNames` (InheritedWidget do trang thiết bị đặt);
    chip kết nối lấy tên trước khi mở bảng (bảng nằm ngoài cây trang).
  - Nhãn chip trên trang thiết bị (`DeviceTopology.connectionLabel`): "Trung tâm", "Qua
    trung tâm"; chip co lại (tối đa 150 px) thay vì tràn ở 320 px. Bỏ `TopologyBadge` (trùng
    với câu chính) và `roleLabel`. Chip thẻ nhà "1 thiết bị trung tâm".
- **Trang thiết bị lúc chưa có danh sách** (mục 18): đang tải hay lỗi đều có thanh tiêu đề
  với nút quay lại; lỗi có lý do và "Thử lại". Danh sách cũ vẫn hiện khi tải lại hoặc tải
  lại lỗi (`valueOrNull`). Mở thẳng từ thông báo mà không có gì để quay lại → về Tổng quan.
- **Tên phiên đăng nhập** (mục 19): "Ứng dụng Ace · Android" (`client_info.dart`); phiên cũ
  giữ tên cũ tới lần đăng nhập sau.
- **Bỏ màn thừa** (mục 22): xóa `lib/features/init/` và đường dẫn `/init`.
- Test: `test/end_user_text_test.dart`; sửa nhãn trong `capability_widgets_test.dart`,
  `product_ui_registry_test.dart`.

## Thay đổi ngày 2026-12-01 (chiều): đợt sửa 2 sau rà soát app

Đợt 2 = mục 4, 5, 6, 7, 10 của báo cáo rà soát ("Trạng thái thiết bị luôn đúng"):

- **Trạng thái thiết bị không bị ghi đè** (mục 4, `devices_provider.dart`). Gộp telemetry
  phải chờ (danh mục sản phẩm), nên hai bản tin đến gần nhau từng đọc cùng một danh sách cũ
  và bản sau xóa thay đổi của bản trước. Giờ `_handleTelemetry` ghi vào danh sách *lúc ghi*;
  nếu chính thiết bị đó đổi trong lúc chờ thì gộp lại lên trạng thái mới (tối đa 5 lần).
  `_handleInitialState` (cả trạng thái gửi lại khi kết nối lại) dùng `_settle`: thiết bị
  đổi trong lúc chờ giữ trạng thái của nó trừ khi ảnh chụp có `stateVersion` mới hơn.
- **Lệnh lỗi chỉ hoàn lại đúng giá trị đó** (mục 5): trước đây trả cả danh sách về ảnh cũ;
  giờ dùng chung `_restore` với lệnh bị thiết bị từ chối (chỉ khi giá trị vẫn là giá trị
  hiện sớm).
- **Lệnh không gửi được thì nói rõ** (mục 6): danh sách chưa tải, thiết bị hay chức năng
  không còn → ném `DeviceCommandNotSent` với câu tiếng Việt; `applyCapabilityChange` hiện
  bằng `AppErrorMapper` như mọi lỗi khác (trước đây im lặng trả null).
- **Quay về app thì kiểm tra kết nối ngay** (mục 7): `AccountEventListener` có
  `AppLifecycleListener(onResume)` → `WebSocketClient.wake()`: đang kết nối thì ping, không
  trả lời trong `wakeTimeout` (5 s) thì mở lại; đang chờ thử lại (tới 30 s) thì thử ngay.
  Kết nối lại xong máy chủ gửi `initial_state` nên màn hình bắt kịp. `WebSocketClient` nhận
  tham số `open` (mở socket) để test thay bằng socket giả.
- **Báo cháy, gas, khói toàn màn hình** (mục 10, người dùng chọn "Hộp cảnh báo toàn màn
  hình"): sự kiện `critical` nhóm `safety` (gas/khói vượt ngưỡng, có lửa, `incident_started`)
  lúc đang mở app → `notifications/widgets/safety_alarm.dart` (nền đỏ, tên sự kiện, thiết
  bị, giờ; "Xem thiết bị" mở trang thiết bị, "Tôi đã biết"/Back đóng). Báo động đến khi màn
  đang mở thì gộp vào ("Cũng vừa báo"), không mở màn thứ hai. Cảnh báo khác (mưa, sai PIN,
  bàn phím tạm khóa…) vẫn là dải thông báo.
- **`Devices` đọc `state.valueOrNull`, không dùng `state.value`**: với Riverpod 2,
  `AsyncError.value` (chưa có dữ liệu cũ) *ném lại lỗi*, nên khi danh sách tải lỗi, mọi
  bản tin thời gian thực đều ném lỗi và việc tự tải lại khi kết nối trở lại (đợt 1, mục 2)
  không chạy. Giờ đã có test cho trường hợp đó.
- Test: `test/device_state_test.dart`, `test/reconnect_on_resume_test.dart`,
  `test/safety_alarm_test.dart`.

## Thay đổi ngày 2026-12-01 (chiều): đợt sửa 1 sau rà soát app

Báo cáo rà soát (23 việc, 4 đợt) là tài liệu "Rà soát app Ace trước khi hoàn thiện" của
người dùng. Đợt 1 = mục 1, 2, 3, 8, 9, 11 (+ 15 làm luôn vì cùng tệp):

- **Mở app khi mất mạng / máy chủ tắt không còn về màn đăng nhập** (mục 1). Trước đây
  access token (15 phút) hết hạn mà không gia hạn được thì `checkAuth` coi như chưa đăng
  nhập. Giờ `IAuthRepository.hasSession()` (còn refresh token + session id) → vẫn
  `authenticated`; Tổng quan báo "Mất kết nối" và tự tải lại khi kết nối trực tiếp đăng
  nhập lại. Chỉ khi máy chủ trả 401 (phiên đã kết thúc) mới về đăng nhập.
- **Tổng quan không còn kẹt khi tải thiết bị lỗi** (mục 2): khối lỗi dùng `EmptyState`
  có "Thử lại" và lý do (bộ dịch lỗi); kéo xuống để tải lại (thiết bị + phòng);
  `Devices._handleInitialState` tự `invalidateSelf()` khi danh sách đang lỗi và kết nối
  trực tiếp vừa vào lại (máy chủ trả lời được).
- **Lời báo lỗi** (mục 3, 9, 15): `AppErrorMapper` không bao giờ hiện mã ("Lỗi: CODE") hay
  câu tiếng Anh: mã chưa biết → lời tiếng Việt của máy chủ nếu có (giọng nói, trợ lý, thanh
  toán, thông báo đẩy) → câu theo HTTP status → `AppErrorMapper.generic`;
  `messageForCode` mã lạ → `genericReason`. Thêm ~18 mã (chia sẻ thiết bị, lịch sử,
  vùng thời tiết…), bỏ chữ "token", "Product", "tài nguyên", "cấu hình". Ngoại lệ chỉ
  hiện chữ khi là tiếng Việt viết cho người dùng.
- **Xóa thiết bị lỗi** (mục 8): "Chưa xóa được thiết bị: <lý do tiếng Việt>".
- **Biểu tượng app và màn hình lúc mở** (mục 11; người dùng chọn mẫu B "quả cầu trên nền
  sáng" ở canvas "Màn chờ và đăng nhập Ace"). Thay biểu tượng Flutter mặc định:
  - Android: biểu tượng thích ứng `mipmap-anydpi-v26/ic_launcher.xml` = nền
    `drawable/ic_launcher_background.xml` (gradient #FAFBFD→#E6E9F0) + quả cầu
    `mipmap-*/ic_launcher_foreground.png`; `mipmap-*/ic_launcher.png` bo góc cho Android < 8.
  - iOS `AppIcon.appiconset` (ảnh vuông kín, iOS tự bo góc); web `favicon.png`,
    `icons/Icon-*.png`, `manifest.json` màu #EEF0F5; Windows `runner/resources/app_icon.ico`.
  - Màn hình hệ thống hiện trước màn chờ Flutter không còn trắng: Android
    `@color/launch_background` = #EEF0F5 (`values/colors.xml`), tối #1E2028
    (`values-night/colors.xml`); Android 12+ thêm `windowSplashScreenBackground`
    (`values-v31`, `values-night-v31`). iOS `LaunchScreen.storyboard` nền #EEF0F5 (chỉ màu sáng).
  - Ảnh được dựng từ đúng CSS quả cầu của canvas (Playwright, script không nằm trong repo).
    Đổi biểu tượng cần `flutter clean` rồi chạy lại mới thấy.
- Test: `test/offline_start_test.dart` (mở app mất mạng/401/gia hạn/chưa đăng nhập, Thử lại
  ở Tổng quan, lời báo lỗi).

## Thay đổi ngày 2026-12-01 (sáng): nút Đăng xuất, màn chờ, đăng nhập, đăng ký

- **Đăng xuất không còn bị kẹt** (`auth_provider.dart` `logout()`): trước đây
  `FirebaseMessaging.deleteToken()` không trả lời thì nút "Đăng xuất" không làm gì.
  Giờ mỗi bước nói với Firebase/máy chủ (bỏ push token, kết thúc phiên) chỉ chờ tối
  đa 4 giây (`AuthController.stepLimit`) và lỗi bị bỏ qua; xóa phiên trên máy và
  chuyển về đăng nhập luôn xảy ra. Hồ sơ hiện hộp "Đang đăng xuất…" trong lúc đó.
  Test: `test/auth_logout_test.dart`.
- **Màn chờ, đăng nhập, đăng ký mới** theo bản phác người dùng duyệt (artifact "Màn chờ
  và đăng nhập Ace"). Màn chờ: Ace hiện dần rồi mở mắt, chữ "Ace" và "Ngôi nhà biết
  lắng nghe", ba chấm "Đang mở nhà của bạn…" (vẫn chờ 800 ms rồi `checkAuth()`).
  Đăng nhập/đăng ký: ô nhập lõm mềm có nhãn, viền xanh khi đang nhập, nút hiện/ẩn mật
  khẩu, nút chính xanh đậm `#00796B`, lỗi hiện thành dải đỏ trong trang (không còn
  SnackBar), dải vàng khi phiên hết hạn. Ace lịch sự: nhìn xuống ô đang gõ, **nhắm mắt
  khi gõ mật khẩu**, hé một mắt khi bấm hiện mật khẩu, suy nghĩ khi chờ máy chủ, xịu
  xuống khi có lỗi, cười khi vào được (`AceOrb.gaze`: `AceGaze.ahead/down/closed/peeking`).
- Kiểm tra trên máy trước khi gửi, khớp máy chủ (`auth/schemas.ts`):
  `lib/features/auth/auth_rules.dart` (email dạng a@b.c, mật khẩu ≥ 8, tối đa 128; tên
  ≤ 120; email ≤ 254). Đăng ký xong: báo "Tạo tài khoản xong! Mời bạn đăng nhập." và
  quay về đăng nhập. Phần dùng chung: `lib/features/auth/widgets/auth_widgets.dart`.
  Chưa có "Quên mật khẩu" (máy chủ chưa có chức năng này).
- Test: `test/auth_screens_test.dart` (3 bề rộng × sáng/tối, Ace nhìn/nhắm/hé, lỗi máy
  chủ, đăng ký rồi quay về, màn chờ có/không chuyển động). flutter analyze sạch, 123/123 test.
- **"Cần chú ý" nói rõ và Ace trả lời khớp**: trước đây thẻ nhà và nút ở màn chào Ace
  chỉ ghi "1 thiết bị cần chú ý"; bấm vào thì Ace (chỉ thấy trạng thái thô) lúc nói bình
  thường, lúc trả câu "chưa chắc bạn muốn làm gì" (nó định tự khóa cửa, máy chủ chặn vì
  người dùng chỉ hỏi). Giờ một thiết bị thì ghi "Đã mở khóa · Virtual Device 14-2"
  (`HomeSummary.firstAttention`, `ProductCardData.concern` cho "Bể đã cạn", "Cảnh báo
  sớm"); máy chủ gắn `alarm`/`attention` kèm lý do vào từng thiết bị trong dữ liệu nhà
  (`api-gateway/src/modules/assistant/attention.ts`, cùng quy tắc với thẻ thiết bị của
  app: cửa chưa khóa/khóa lỗi, bếp cảnh báo/cảm biến lỗi/còi kêu, bể cạn, camera mất
  hình; thiết bị mất kết nối để riêng) và prompt dặn kể đúng các thiết bị đó, chỉ gợi ý,
  không tự làm. Đổi quy tắc ở một bên thì đổi cả bên kia. Câu thử 175–178 (178 câu); test
  `test/assistant-attention.test.ts`, `smarthome_app/test/home_attention_test.dart`;
  flutter 126/126 test. Chạy lại `npm run assistant:eval -- --only 175,176,177,178`.
- **Loại thông báo không còn nói về Firebase**: người dùng chọn chưa bật Firebase (chỉ
  nhận cảnh báo khi đang mở app). Trang chỉ nhắc thông báo đẩy khi nó chạy ("Thông báo
  đẩy đang bật" + "Gửi thông báo thử") hoặc khi người dùng tắt trong Cài đặt điện thoại
  (giờ ghi "→ Ace →", trước ghi SmartHome); còn lại không hiện gì và câu đầu trang chỉ
  hứa "trong ứng dụng và trong trang Thông báo". Test `test/notification_settings_test.dart`.

## Thay đổi ngày 2026-11-30 (khuya): app và trợ lý tên Ace

- App hiện tên **Ace** (Android `android:label`, iOS `CFBundleDisplayName`/`CFBundleName`,
  web `manifest.json`/`index.html`, cửa sổ Windows, `MaterialApp.title`, `appName`,
  màn đăng nhập, màn chờ, Trợ giúp → Giới thiệu). Giữ nguyên mã gói/bundle id, tên
  DB, topic MQTT, tên thư mục và tên nhà sản xuất "SmartHome XuanLam Ltd." trong catalog.
- Trợ lý tự giới thiệu là **Ace**, xưng "mình", gọi "bạn" (`prompt.ts` mục TÊN GỌI,
  `ANSWER_PROMPT`). Người dùng gọi "Ace", "trợ lý" hay không gọi tên đều được; lời gọi
  (kể cả nhận dạng giọng nói ghi thành "Ây", "Ết", "Ây-xơ") không phải tên thiết bị
  hay một phần của lệnh. Câu đăng ký giọng nói giữ nguyên.
- Bộ câu thử 174 câu (+17 câu gọi tên); trường mới `reply_has` (câu trả lời phải có
  từ đó, sai tính `wrong_reply`, không làm hỏng lượt chạy). Chạy lại bằng
  `npm run assistant:eval -- --only 84,158,159,…,174` (cần `GEMINI_API_KEY`).
- Giao diện trợ lý mới theo bản phác người dùng duyệt (artifact "Giao diện trợ lý Ace"):
  Ace là quả cầu xanh ngọc **có mắt** (`widgets/ace_orb.dart`, 6 trạng thái: sẵn sàng,
  nghe, nghĩ, nói, xong, chưa được; đứng yên khi máy bật giảm chuyển động), lời chào
  theo giờ và tên, tình trạng nhà, gợi ý theo thiết bị (`ace_texts.dart`), khung nghe có
  "Hủy", nút tròn đổi mic ↔ gửi, thẻ lệnh có biểu tượng thiết bị và trạng thái, bản nháp
  có biểu tượng kịch bản (`draft.icon` từ máy chủ). Nút giữa thanh menu mang đôi mắt Ace.
  Khi đọc to, "Ace" đọc là "Ây-xơ" (người dùng chọn "ây s"; giọng tiếng Việt không đọc
  được "s" cuối). Test: `test/assistant_ace_test.dart`; flutter analyze sạch, 106/106 test.
- Còn lại theo thứ tự đã thống nhất: hẹn giờ một lần, chọn mô hình theo độ khó, sổ tay
  ghi nhớ, đọc nhanh từng câu, gợi ý chủ động.

## Thay đổi ngày 2026-11-30 (tối): Hub–Node cho thiết bị quét QR, ngưỡng báo cháy, giới hạn camera

Người dùng chưa làm thiết bị thật: ưu tiên Simulator giống thật để sau này làm phần
cứng không lệch. Không build/nạp firmware.

- **Hub–Node theo mạng thiết bị báo** (`docs/architecture/README.md`, mục Hub–Node):
  presence có `network_fingerprint` (sha256 mạng nội bộ, không phải tên Wi-Fi). Trước
  claim, MQTT Worker giữ `device:reported_network:<MAC>` (7 ngày) và claim dùng nó
  (ưu tiên: thiết bị báo → client gửi → mạng riêng). Sau claim, báo khác mạng thì
  Worker phát `device.network.reported`, Topology Coordinator chuyển thiết bị
  (`moveTopologyMembership`, sự kiện `change.type = 'move'`, không phải unpair).
  Thiết bị Xưởng của Simulator báo một mạng nhà ảo (`FACTORY_HOME_NETWORK_FINGERPRINT`),
  nên các thiết bị một tài khoản quét QR gộp một mạng (cái đầu là Hub); thiết bị đã
  ghép trước đây tự chuyển vào khi chạy lại. Camera và firmware ESP32 chưa có bộ vô
  tuyến không báo, nên đứng riêng. Unpair xóa giá trị đã báo. Firmware nhận
  assignment của mạng khác bất kể epoch.
- **Báo cháy**: firmware tham chiếu `hazard-controller` 2.6.0 dùng đúng ngưỡng của
  Simulator (`include/hazard_risk.h`: gas 10/20 % LEL trễ 2, ≥ 43 °C trễ 1, +8 °C/60 s,
  90 %RH liền 10 phút) và đổi MQ-2 ra % LEL (`mq2_sensor.h`, R0 học trong không khí
  sạch); đồng hồ 64-bit chống tràn `millis()`. Test native 14/14; **chưa build cho
  ESP32**. Simulator: MQ-2 đang làm nóng thì `gas_level = null` và không xét ngưỡng.
- **Camera**: máy chủ media giới hạn mảnh live ≤ 4 MB và luồng live ≤ 2 lần bitrate
  hồ sơ (`FRAGMENT_TOO_LARGE`, `BANDWIDTH_EXCEEDED`); tài liệu camera cập nhật theo
  trạng thái thật (còn: bước Cloudflare trên tài khoản người dùng, kiểm thử tải).
- **Test thống kê thiết bị**: FerretDB của bộ test không có `$subtract/$divide/$floor/
  $avg/$min/$max`; 2 test đó tự bỏ qua kèm lý do (`isFerretDb`), chạy đủ với MongoDB
  thật (production dùng `mongo:8.0`).
- Kiểm tra: Gateway 167 qua + 2 bỏ qua (FerretDB), Simulator 186/186, MQTT Worker
  25/25, media relay 6/6, firmware báo cháy native 14/14, `tsc` Gateway/Simulator/relay sạch.

## Thay đổi ngày 2026-11-30: mở cửa cần mã PIN, thẻ thiết bị chờ thiết bị trả lời

Người dùng: mở cửa bằng trợ lý "lỗi và không hoạt động", thoát ra không thấy
cửa mở, nhấn mở thì "đỏ cả màn hình"; muốn **mở cửa bằng trợ lý phải nhập mã
PIN** thay vì xác nhận suông; kiểm tra và sửa các thẻ thiết bị. Hợp đồng chi
tiết: `docs/architecture/door-pin.md`.

- **Mở cửa từ xa (thẻ cửa, Điều khiển nhanh, trợ lý) cần mã PIN của cửa**, do
  **chính cửa kiểm tra** (catalog: credential `pin` do firmware xác minh,
  write-only), Gateway không giữ bản nào (kể cả hash). Gateway
  (`device/devicePin.ts`) niêm phong PIN cho đúng thiết bị và đúng lệnh vào
  `context.access_proof` (envelope như credential job; tên khóa không có
  "pin" vì DB chặn payload outbox có khóa như bí mật). Cửa dùng chung 3 lần
  thử và 30 giây tạm khóa với bàn phím; ACK trả `DEVICE_PIN_INVALID`
  (`attempts_remaining`), `DEVICE_PIN_LOCKED_OUT`, `DEVICE_PIN_NOT_SET`…, mở
  được kèm `relock_after_seconds: 30`. Catalog không đổi (revision 6);
  `GET /products` gắn thêm `device_pin` cho thao tác cần PIN. Kịch bản và tự
  động hóa không chứa mở khóa cửa nữa (`SCENE_ACTION_NEEDS_PIN`; trợ lý
  `pin_step`); khóa cửa vẫn được.
- **Trợ lý**: lệnh mở cửa chờ với `confirmation: device_pin`;
  `POST /assistant/confirm {pending_id, device_pin}` **chờ cửa trả lời** (tối
  đa `ASSISTANT_CONFIRM_WAIT_MS` 15 s) rồi mới nói "Đã mở khóa (Cửa chính).
  Cửa sẽ tự khóa lại sau 30 giây nếu không mở cửa." — trước đây chỉ "Đã gửi
  lệnh", và cửa tự khóa lại sau 30 s nên thoát ra thấy vẫn khóa. Sai PIN còn
  lượt thì lệnh chờ lại với `pending_id` mới. Mọi lệnh xác nhận trong chat đều
  chờ kết quả thiết bị.
- **Màn hình đỏ**: các hộp thoại nhập (mật khẩu, PIN mới, đổi tên) huỷ
  `TextEditingController` ngay khi `showDialog` trả về, lúc ô nhập còn đang
  vẽ hiệu ứng đóng → lỗi khung đỏ. Thay bằng `core/widgets/dialogs/
  text_prompt_dialog.dart` (hộp thoại tự giữ và tự huỷ controller); dùng cho
  cả bàn phím PIN.
- **Thẻ thiết bị (app)**: sau khi gửi lệnh, app **chờ thiết bị trả lời**
  (`GET /devices/:mac/operations/:id`, tối đa 12 s); thiết bị từ chối thì trả
  lại trạng thái cũ trên màn hình và báo lý do (trước đây kẹt ở "Đang mở
  mái…", "Đang khóa…" vì lệnh bị từ chối không làm đổi telemetry). Trạng thái
  hiện trước lấy từ `effects` của catalog (trước đây tắt còi hiện
  `audible_state = 60`, tưới hiện `pump_output_state = 300`, xác nhận sự cố
  hiện id sự cố). Không cho bấm việc thiết bị chắc chắn từ chối: thử còi khi
  còi đang tắt hoặc đang có nguy hiểm, tưới khi bể sắp hết nước.
- **Mã lý do cụ thể** ở Simulator, khớp firmware khi có: `UNSAFE_DOOR_POSITION`,
  `ACTIVE_HAZARD`, `SIREN_MUTED`, `INVALID_DURATION`, `RAIN_PROTECTION_ACTIVE`,
  `IRRIGATION_CYCLE_ACTIVE`, `PUMP_COOLDOWN`, `LOW_WATER`,
  `RESERVOIR_SENSOR_FAULT`; app có câu tiếng Việt cho từng mã.
- **Firmware cửa 2.4.0**: `SecurePinStore::verifyAccessProof`,
  `EntranceController::requestRemoteUnlock`. Firmware 2.3.0 bỏ qua proof và
  vẫn mở khi nhận lệnh trần: phải nạp 2.4.0 trước khi dùng với cửa thật.
- Kiểm tra: Gateway 160/162 (2 test `device-stats` hỏng sẵn từ trước vì
  FerretDB của môi trường test chưa có `$floor`, MongoDB thật không sao; test
  mới `door-pin.test.ts`, trợ lý chờ kết quả cửa, sai PIN, khóa tạm); tsc
  sạch. Simulator 183/183 (mới: kiểm PIN từ xa, envelope). Firmware: state
  machine 10/10 và kiểm proof chạy native (Unity, mbedtls 2.28, envelope niêm
  phong như Gateway); `main.cpp` chưa build ở đây. App: `flutter analyze`
  sạch, `flutter test` 91/91 (chạy trên máy người dùng bằng tác vụ VS Code
  "Claude: kiểm tra Flutter" trong `.vscode/` — thư mục này không lên git;
  kết quả ghi ở `smarthome_app/build/claude-check/`).

## Thay đổi ngày 2026-11-29 (chiều): Simulator đo như thật, có cơ sở khoa học

Người dùng: "mọi chỉ số từ simulator … phải chặt chẽ, kịch bản phải rõ ràng,
không được nhảy loạn (thấy nhiệt độ lên 125 °C)"; mọi số liệu phải có cơ sở
để viết báo cáo; chưa đụng thiết bị thật. Chi tiết, công thức, nguồn và giả
định: `docs/architecture/simulator-models.md`.

- **Bỏ bước ngẫu nhiên** trong `telemetry-generator.ts` (`evolveState` giờ chỉ
  ghi số đo của cảm biến ảo và uptime thật). Ba lớp mới trong
  `device-simulator/backend/src/environment/`: môi trường (khí hậu QCVN
  02:2022/BXD theo vùng và tháng hiện tại, bếp, vườn FAO-56, mưa, Wi-Fi ITU-R
  P.1238) → cảm biến ảo (DHT11, MQ-2 theo datasheet: dải đo, độ phân giải,
  sai số riêng theo MAC, trễ, làm nóng 30 s) → firmware ảo (`hazard-siren.ts`,
  `irrigation-controller.ts`). Nhiễu là hàm băm (MAC, thời điểm): chạy lại ra
  lại đúng số. Mọi hằng số ở `parameters.ts`, chỗ giả định ghi `ASSUMPTION`.
- **Mỗi người dùng ảo một vùng** (băm id tài khoản: Bắc/Láng, Trung/Đà Nẵng,
  Nam/Cần Thơ — TP.HCM không có số liệu trong các bảng giờ của QCVN). Simulator
  đặt vị trí nhà của tài khoản ảo (nếu chưa có) là tỉnh của vùng và đọc
  `GET /weather` như app để lấy **mưa** (Thời tiết giả lập/dự báo); nhiệt độ,
  độ ẩm vẫn theo QCVN. Có giới hạn lượt đọc (`SIM_WEATHER_*`).
- **Ngưỡng firmware ảo** (chỉ Simulator; firmware thật chưa đổi): gas
  10/20 % LEL (trễ 2), nhiệt ≥ 43 °C hoặc +8 °C/60 s, ẩm 90 % đủ 10 phút →
  "Cần chú ý" (nhiệt/ẩm không mở sự cố); `gas_level` hiểu là % LEL,
  `smoke_level = gas_level` như firmware thật. Tưới giữ hằng số catalog 45/50;
  bể `low` dưới 10 %, `empty` ≤ 2 %. Firmware ảo phát sự kiện của catalog:
  `flame_detected`, `gas_threshold_crossed`/`smoke_threshold_crossed`,
  `incident_started` (cause), `incident_acknowledged`, `incident_resolved`
  (reset kiểm tra ràng buộc catalog), `rain_started`/`rain_stopped`,
  `water_availability_changed`, `automatic_watering_suppressed`.
- **Không nhập tay số đo**: PATCH state các giá trị do cảm biến đo trả 409
  `ENVIRONMENT_MANAGED_STATE`. Thay bằng tác động vật lý
  `POST /api/devices/:mac/environment` và **kịch bản** (14 kịch bản,
  `src/scenarios/`: rò gas, cháy, nóng, nồm, lỗi cảm biến, khởi động lại, tự
  tưới, bể cạn, mưa đóng mái, Wi-Fi yếu) có thời điểm dự kiến tính từ mô hình,
  tự chấm và đối chiếu sự kiện đã vào backend; chạy hàng loạt theo run.
  Thiết bị lấy mẫu 2 s khi có biến động/kịch bản, gửi ngay khi trạng thái
  quan trọng đổi.
- Console: tab **Môi trường & kịch bản** ở chi tiết thiết bị
  (`EnvironmentWorkbench.tsx`, biểu đồ `ScenarioChart.tsx`), khung **Kịch bản
  hàng loạt** ở trang Kiểm thử tải; các ô sửa số đo cũ thành chỉ đọc.
- Kiểm tra: Simulator 177/177 test (mới: `environment.test.ts`,
  `scenarios.test.ts` chạy từng kịch bản trên mô hình với nhiều sai số cảm
  biến, `runtime-environment.test.ts`); tsc sạch; Console tsc/oxlint/vite sạch.

## Thay đổi ngày 2026-11-29: thanh toán như thật, đọc to theo lựa chọn, thanh menu dáng núi Phú Sĩ, Tổng quan mới

Người dùng muốn app "như thật": QR thật trong chat, không có nút giả lập; chưa
dùng SePay thì khách báo đã chuyển và kế toán xác nhận trên Admin Console (người
dùng bỏ ý gửi ảnh biên lai: mã đơn trong nội dung chuyển tiền là đủ).

- **Bỏ chế độ thử** `PAYMENT_MODE=mock`, route `/simulate`, nút "Giả lập đã thanh
  toán". Chỉ còn `bank` (mặc định; thiếu `PAYMENT_BANK_BIN`/`PAYMENT_BANK_ACCOUNT` thì
  coi như tắt, Gateway log lúc khởi động) và `off`. Đơn cũ `paid_via='mock'` không tính doanh thu.
- **"Tôi đã chuyển khoản"** (migration 216 `reported_at`, `staff_note`,
  `applied_plan_code`; `POST /payments/orders/:code/report`): đơn đã báo không hết hạn,
  khách không tự hủy, không tạo đơn mới được cho đến khi kế toán xác nhận hoặc hủy.
  Console → Thanh toán có tab đầu **Chờ xác nhận** (tự làm mới 30 s, chép mã); hủy thì
  lý do thành `staff_note`, khách thấy trong app, chat và thông báo đẩy. Xác nhận thiếu
  tiền thì bỏ cờ báo, khách chuyển nốt rồi báo lại.
- **Không bán gói thấp hơn khi gói trả phí còn hạn**: `createOrder` 409
  `PAYMENT_PLAN_LOWER`, `/payments/options` chỉ trả gói mua được, trợ lý đánh dấu
  `can_buy: false` và server chặn `offer_plan` (lý do `lower_plan`, câu trả lời do server
  viết), tặng gói thấp hơn 409 `PLAN_GIFT_LOWER`. Tiền về muộn cho đơn gói thấp (đơn
  cũ bị thay) thì cộng thêm thời gian cho gói cao đang dùng theo giá trị tiền.
- **Trợ lý đọc to**: mặc định không đọc; nút loa trên từng câu trả lời; công tắc trên
  thanh tiêu đề "tự đọc câu trả lời" được nhớ (`LocalPreferences`).
- Thử: điền tài khoản của chính mình vào `.env`, tạo đơn, bấm "Tôi đã chuyển khoản",
  xác nhận trên Console (`docs/architecture/payments.md`, mục Testing without spending).
- **Simulator nối thẳng tới hệ thống trên cùng máy**: sau khi build lại, mọi thiết bị ảo báo
  "connack timeout" (EMQX vẫn ổn: không log lỗi, mqtt-worker kết nối bình thường). Nguyên nhân:
  nhóm công cụ đi tới hệ thống qua `host-gateway`, tức qua bộ chuyển tiếp ở tầng người dùng của
  Docker Desktop (vpnkit), không chịu nổi hàng nghìn kết nối MQTT. Nay hệ thống tạo mạng
  `smarthome-public` (chỉ `api-gateway`, `emqx`, `media-relay-service`), nhóm
  `docker-compose.admin-console.yml` tham gia mạng đó (`external`), địa chỉ là tên dịch vụ, hoặc
  `SMARTHOME_SYSTEM_HOST` khi hai máy (máy A tạo mạng rỗng một lần). Đăng nhập bị từ chối giờ
  được thử lại chậm (80 s, 160 s, rồi 5 phút) thay vì bỏ hẳn; ô MQTT ở trang Hệ thống kiểm tra
  bằng một lần đăng nhập thật (phải có câu trả lời của broker). Hai máy: mỗi kết nối MQTT đi qua
  bộ chuyển tiếp `com.docker.backend` của Docker Desktop ở cả hai máy (ra ở máy A, vào ở máy B);
  sức chịu của nó chưa đo: buổi test hai máy bắt đầu bằng tăng dần 2 000 → 5 000 → 10 000 thiết bị.
- **Thanh menu mới** (người dùng muốn giao diện bớt "cứng nhắc, vô hồn"; đây là bước đầu, chọn
  hướng "Tối giản" từ bản phác): giữa thanh, mép trên nhô lên dáng núi Phú Sĩ, trên đỉnh là nút
  **Trợ lý** tròn màu teal phát sáng nhẹ, mở trợ lý toàn màn hình
  (`core/navigation/widgets/neu_bottom_bar.dart`: `CustomPainter` vẽ thanh, bóng theo token
  `raisedStrong`, chỉ nhận chạm bên trong hình; chế độ tối thanh sáng hơn nền một bậc). Bỏ nút ✨ ở
  Tổng quan và mục "Trợ lý nhà" ở Cá nhân. Thanh cao hơn khoảng 20 px: màn hình dùng `PageScaffold`
  tự chừa chỗ (SafeArea), Tổng quan chừa theo `MediaQuery.paddingOf(context).bottom`.
- **Tổng quan mới** (người dùng chọn bố cục B trong bản phác): lời chào và chip kết nối (chỉ hiện khi
  chưa nối được: "Đang kết nối…", "Mất kết nối"); **thẻ nhà**
  (`features/dashboard/widgets/home_hero_card.dart`) mang màu trời theo giờ (sáng, chiều, hoàng hôn,
  đêm) hoặc mưa, với nhiệt độ, dự báo hôm nay, câu tóm tắt nhà (`HomeSummary`: báo động, cần chú ý,
  mất kết nối hoặc "Mọi thứ đều ổn"), số thiết bị trực tuyến và số Hub; trời sáng chữ xanh đậm, trời
  tối hoặc mưa chữ trắng; chạm mở trang vị trí nhà. Bỏ `WeatherCard` (một dòng thời tiết), thẻ đếm
  thiết bị và nút "+" nổi: nút "+ Thêm" nằm cạnh tiêu đề "Thiết bị". Thẻ lần lượt hiện lên khi mở
  trang hoặc đổi chip phòng (thẻ dựng sau, lúc cuộn, thì hiện ngay; tắt khi hệ thống yêu cầu giảm
  chuyển động).
- **Thẻ thiết bị "Màu riêng từng loại"** (hướng 3 "có hồn"): mỗi loại Product một màu và một cảnh nhỏ
  vẽ từ trạng thái (`products/widgets/product_scenes.dart`: cửa và ổ khóa, mái che dưới nắng/mưa,
  nồi trên bếp hoặc ngọn lửa, vườn và mực nước bể, sân trước camera), chỉ chuyển động khi thiết bị
  đang làm việc. Đỏ dành cho báo động (vòng sáng nhịp chậm), xám cho ngoại tuyến, chữ trạng thái màu
  hổ phách khi cần chú ý. Product đọc capability thành `ProductCardData` (trạng thái, mức
  `ProductTone`, cảnh, 2 thông tin ngắn) trong `product_mini_cards.dart` và camera, `ProductCard` vẽ;
  thẻ nhà cộng các mức ("cần chú ý" gồm cả cửa chưa khóa, camera lỗi; luôn bao trọn những gì trang
  Phòng tính là cảnh báo). Thẻ đọc thuộc tính theo đúng cặp capability–thuộc tính như trang Product
  (`productProperty`; trước đây so khớp lỏng nên thẻ Tưới cây có thể lấy nhầm mức nước làm trạng thái
  bể, bể cạn không được báo). Thẻ chung `DeviceCard` cùng kiểu (nhận sẵn thông tin đã kèm đơn vị,
  trước đây hiện "30celsius"). Khung chung `core/widgets/cards/color_card.dart`. Thẻ không còn biểu tượng
  Hub/Node. Chữ trạng thái đủ ngắn cho máy 360 dp; thông tin thứ hai chỉ hiện khi vừa một hàng. Kiến
  trúc capability không đổi. Chế độ tối: màu thẻ và màu trời đậm hơn một bậc, nền Tổng quan tông tối.
  Phông tiêu đề đổi Outfit → Be Vietnam Pro (Outfit thiếu ử, ổ, ợ, ư, ơ, ạ, ệ…, máy lấy các chữ đó từ
  phông khác nên lệch nét).

## Thay đổi ngày 2026-11-27: broker EMQX, API xưởng, Simulator đứng ngoài hệ thống

Người dùng chọn phương án B sau lần thử 10 000 thiết bị dừng ở ~3 400 (connack
timeout: Mosquitto Dynamic Security ghi lại cả file JSON mỗi lần thêm thiết bị,
~150 ms ở 30 000 thiết bị, chặn luồng broker; Simulator mở kết nối dồn dập).

- **Broker: EMQX 5.8.9** (Apache-2.0) thay Mosquitto. Đăng nhập MQTT là các dòng của
  bảng `mqtt_accounts` (migration 215): thêm thiết bị = thêm một dòng, không ghi
  lại gì. EMQX đọc qua role chỉ-đọc `emqx_auth` (chỉ 3 cột của 1 bảng; tạo bởi
  `database/initialize_v2.js`). ACL `emqx/acl.conf` theo `${username}` = MAC.
  Xem `docs/architecture/mqtt-security.md`. Đã xóa `mosquitto/`, `mosquitto.conf`,
  dịch vụ `mqtt-initialize`, công cụ dynsec của worker.
- **API xưởng** (`api-gateway/src/modules/factory`): `POST /factory/devices`,
  `/factory/devices/status`, `/factory/devices/retire`, khóa `X-Factory-Key`
  (`FACTORY_API_KEY`), không đi qua tunnel. Thiết bị thật: CLI
  `node dist/tools/factory.js mqtt-password|mqtt-revoke <MAC>`. Gateway thêm
  `GET /admin/load/ingest-latency` (Console hiển thị).
- **Simulator viết lại phần chạm hệ thống**: chỉ dùng API công khai (với phiên của
  từng user ảo, `security/user-session.ts`), API xưởng và MQTT; không còn
  PostgreSQL/MongoDB chính trong code và env. Có MongoDB riêng
  (`simulator-mongodb`). Mọi kết nối MQTT hàng loạt qua
  `runtime/connect-scheduler.ts` (50/giây, 200 chờ CONNACK, thử lại 5 s→5 phút,
  bị từ chối đăng nhập thì không thử lại, trạng thái `auth_rejected`). Sinh dữ
  liệu: một lần gọi xưởng cho mọi thiết bị của user, claim mất phản hồi thì tìm
  trong danh sách thiết bị của user, đăng ký mất phản hồi thì đăng nhập bằng mật
  khẩu ngẫu nhiên để chứng minh tài khoản là của Simulator. Dọn dữ liệu chạy nền
  (`cleanup/cronjob.ts`, `CLEANUP_CONCURRENCY`): tắt thiết bị → gỡ thiết bị và
  `DELETE /me` với tư cách user → retire ở xưởng → quên bản ghi; user bị chặn/lỗi
  được liệt kê, user khác vẫn chạy tiếp; tiến độ `cleanup_progress` trên run.
  Khởi động lại kiểm quyền sở hữu bằng `/factory/devices/status` (500/lần).
- **Console**: độ trễ ingest lấy từ Gateway; "quá tải" chỉ theo event loop
  (> 200 ms); ô "Đang mở kết nối"; tiến độ và danh sách user chưa dọn được; trang
  thiết bị đọc shadow/sự kiện qua API với tư cách user, lệnh từ nhật ký Simulator.
  Xưởng không còn hiện email người mua (nhà máy không biết người mua).
- **Docker: hai nhóm** — `docker-compose.yml` (hệ thống) và `docker-compose.admin-console.yml`
  (Admin Console + Simulator + MongoDB riêng của Simulator, như trước). Nhóm công cụ chỉ đi qua
  cửa công khai của hệ thống (API Gateway, EMQX, media relay): cùng máy thì qua mạng Docker
  `smarthome-public` (chỉ có ba dịch vụ đó, hệ thống tạo ra; từ 2026-11-29, thay cho `host-gateway`),
  máy khác thì qua IP máy hệ thống (`SMARTHOME_SYSTEM_HOST`; người dùng định: máy A chạy Console,
  máy B chạy hệ thống). Dữ liệu trong **named volume** (ổ đĩa ảo Docker Desktop đặt trên E:), không còn bind
  mount `E:\smarthome_data\…`; sao lưu `scripts/backup.ps1` → `E:\smarthome_data\backups`.
  Hướng dẫn hai máy: `docs/architecture/load-testing.md`.

## Nguyên tắc cốt lõi và mục tiêu quy mô (người dùng xác nhận 2026-11-03)

- Simulator chỉ là công cụ quản lý/tạo user và thiết bị ảo. App Flutter và
  backend không được biết thiết bị nào là ảo: mọi kết nối của thiết bị ảo đi qua
  đúng các kênh chính như thiết bị thật (REST API Gateway, MQTT broker có xác
  thực, Worker, WebSocket). Đã kiểm tra: không có nhánh `simulat`/`virtual`
  trong API Gateway, MQTT Worker, real-time-service, schema DB và Flutter.
- Mục tiêu: khoảng 7.000–8.000 user và 30.000 thiết bị (ảo hoặc thật) hoạt động
  được. Đánh giá mọi thay đổi theo mức tải này.
- Thứ tự ưu tiên đã thống nhất: làm ngay những gì thay đổi contract (xác thực,
  quyền, giao thức); tối ưu hiệu năng nội bộ (batch/concurrency của MQTT Worker,
  vòng quét topology, `SKIP LOCKED`, giới hạn simulator 30k) để sau khi tính
  năng ổn định, rồi đo tải theo bậc.

## Thay đổi ngày 2026-11-03

- JWT secret đã đổi; `.env.docker` không còn được Git theo dõi, dùng
  `*.env.docker.example`. Root `.env` (Git-ignored) chứa mật khẩu broker.
- Rate limit của Gateway lưu trong Redis và tính theo email/phiên/tài khoản
  (`RATE_LIMIT_*`), không còn theo IP (trừ trần thô cho đăng ký/đăng nhập).
- real-time-service xác minh token qua Gateway `/auth/me` (status +
  `token_version`) và đóng socket khi token hết hạn (`token_expired`).
- Thêm index `device_shadows.access_account_ids`,
  `active_operations.operation.actor_account_id`; Redis Streams giới hạn
  `REDIS_STREAM_MAXLEN`.
- MQTT bắt buộc xác thực: Mosquitto 2.1.2 + Dynamic Security, ACL theo MAC
  (`docs/architecture/mqtt-security.md`). Simulator không còn subscription
  wildcard `smarthome/+/topology`; thiết bị ảo nghe topic của chính nó, Node
  relay nhận topology qua Hub. Firmware đọc mật khẩu MQTT từ NVS
  `factory/mqttPassword`.
- Test mới: `api-gateway` và `real-time-service` đã có `npm test`.

## Mục tiêu sản phẩm

Xây dựng một hệ thống nhà thông minh đầu-cuối gồm:

- Ứng dụng Flutter để đăng nhập, thêm thiết bị, xem trạng thái realtime và điều khiển thiết bị.
- Backend chịu trách nhiệm danh tính, quyền sở hữu/chia sẻ, topology thiết bị, operation, bảo vệ dữ liệu và API.
- Luồng MQTT để thiết bị thật và thiết bị ảo dùng chung hợp đồng telemetry, presence, command, ACK và event.
- Product Catalog định nghĩa capability, trạng thái, operation, resource, quyền và quy tắc sản phẩm; app/backend/simulator phải cùng diễn giải hợp đồng này.
- Device Simulator tạo user và device thử nghiệm thật trong các luồng API/database/MQTT, đồng thời cung cấp Dashboard để quan sát/thao tác.
- Firmware ESP32 làm logic an toàn cục bộ; mất Internet không được khiến logic vật lý thiết yếu phụ thuộc backend.

Simulator không phải bộ mock đứng ngoài hệ thống. Virtual device cần hành xử qua cùng API, Catalog, MQTT contract, topology, operation/ACK và history như thiết bị thật. Backend và Flutter không nên chứa nhánh nghiệp vụ `isSimulator`.

## Kiến trúc cấp cao

```text
Flutter App ──REST──> API Gateway ──PostgreSQL (dữ liệu nghiệp vụ chuẩn)
      │                    │
      │ WebSocket          ├── MongoDB chính (catalog, shadow, telemetry, event)
      │                    ├── Redis (cache, route/lease, fan-out)
      │                    └── MQTT broker <──> MQTT Worker <──> ESP32 / Device Simulator
      │
      └── API/media session cho resource bảo vệ (camera là kế hoạch chưa triển khai)

Device Simulator: Dashboard React + backend Node/TypeScript + virtual runtime,
MongoDB riêng `DeviceSimulatorDB`, kết nối API Gateway/MQTT và điều khiển thiết bị ảo.
```

### Module chính

| Thư mục | Vai trò | Điểm bắt đầu nên đọc |
|---|---|---|
| `api-gateway/` | Fastify REST, auth, quyền, claim/unpair, operation/resource session, outbox/workers | `src/index.ts`, `src/app.ts`, `src/modules/device/routes.ts`, `src/modules/device/service.ts` |
| `mqtt-worker-service/` | MQTT consumers, contract validation, telemetry/shadow, event, presence, command/credential ACK và topology | `src/index.js`, `src/workers/`, `src/services/` |
| `real-time-service/` | WebSocket, xác thực/subscription và fan-out Redis/Mongo tới app | `src/server.ts`, `src/handlers/wsHandler.ts`, `src/services/connectionManager.ts` |
| `database/` | Schema PostgreSQL, Mongo collections/indexes, initializer và contract tests | `postgres/schema_v2.sql`, `mongodb/v2/collections.js`, `initialize_v2.js` |
| `shared/catalog-v2/` | Catalog compiler/loader/linter, shared contracts và tests | `index.js`, `loader.js`, `compiler.js`, `catalog-v2.test.js` |
| `device-simulator/backend/` | Generation queue, provisioning, registry, virtual device runtime, MQTT, cleanup/recovery | `src/index.ts`, `src/generation/queue.ts`, `src/runtime/manager.ts`, `src/runtime/device-runtime.ts` |
| `admin-console/` | Admin Console: backend Fastify (đăng nhập nhân viên, cookie, chuyển tiếp tới Gateway `/admin` và Simulator) + React/Vite (quản trị, nhân viên, phần Simulator: run/user/device, workbench vật lý ảo, telemetry/history) | `backend/src/app.ts`, `frontend/src/App.tsx`, `frontend/src/console/`, `frontend/src/components/DeviceDetail.tsx` |
| `firmware/entrance-controller/` | Firmware tham chiếu ESP32 cho cửa: PIN, servo, MPU6050, LCD, keypad và MQTT | `README.md`, `src/`, `include/`, `test/` |
| `smarthome_app/` | Flutter/Riverpod UI, REST/WS, product-specific UI và capability mapping | `lib/main.dart`, `lib/features/dashboard/`, `lib/features/products/`, `lib/domain/mappers/capability_assembler.dart` |
| `firmware/hazard-controller/` | Firmware tham chiếu ESP32 cho báo cháy/khí gas: MQ2, lửa, DHT11, còi, nút tắt âm | `README.md`, `src/`, `include/`, `test/` |
| `emqx/` | Cấu hình broker EMQX (đăng nhập từ `mqtt_accounts`, ACL) | `emqx.conf`, `acl.conf`, `docs/architecture/mqtt-security.md` |
| `docker-compose.yml` | Hệ thống chính: PostgreSQL, MongoDB, Redis, EMQX, initializer DB và services; dữ liệu trong named volume | Compose root |
| `docker-compose.admin-console.yml` | Nhóm Docker riêng `admin-console`: Admin Console + Simulator backend + MongoDB của Simulator; gọi hệ thống qua cửa công khai: cùng máy qua mạng `smarthome-public`, máy khác qua `SMARTHOME_SYSTEM_HOST` | `docker compose -f docker-compose.admin-console.yml up -d --build` |

## Ranh giới sở hữu dữ liệu

- **PostgreSQL là source of truth** cho account/session, factory identity, device ownership/sharing, Hub–Node, quyền/policy, operation, durable outbox, credential job metadata, resource access sessions và audit.
- **MongoDB chính** giữ Product Catalog đã publish, device shadow, telemetry, device events, incidents, active-operation projection và ingest receipts. Reported physical state có authority từ firmware/device runtime.
- **Redis** là cache/route/lease và realtime transport; không phải source of truth.
- **MQTT** chuyên chở telemetry/presence/operation/ACK/credential/event theo contract; không chở video frame.
- **DeviceSimulatorDB** nằm trong MongoDB riêng của Simulator (`simulator-mongodb`); Simulator không mở database nào của hệ thống (chỉ API công khai, API xưởng, MQTT).
- Dữ liệu Docker nằm trong named volume (`postgres_data`, `mongodb_data`, `emqx_data`…, trong ổ đĩa ảo của Docker Desktop đặt trên E:). Không chạy `docker compose down -v` để “dọn test”; sao lưu bằng `scripts/backup.ps1`.
- Schema PostgreSQL V2 dùng migration/schema version `201`; initializer từ chối schema cũ/thiếu thay vì tự xóa dữ liệu.

## Hợp đồng Product Catalog và tính nhất quán

Catalog định nghĩa capability instances, reported state, desired state, operation, permission, event, resource, credential, firmware compatibility và giao diện sản phẩm. Runtime compiler chỉ đưa instance `active` vào runtime; instance `planned` không có operation/resource hữu dụng.

Khi đổi Catalog, lần theo tất cả consumer: API Gateway, MQTT worker, simulator loader/runtime, Flutter mapper/UI registry, firmware và tests. Revision đã pin trên thiết bị không được âm thầm nâng cấp hàng loạt. Cần migration/versioning tương thích rõ.

> **Tài liệu có chỗ mâu thuẫn:** `database/catalog-v2/README.md` mô tả Catalog V2 như draft và nói runtime dùng `database/seeds`. Đã xác minh 2026-11-03: thư mục `database/seeds` không còn, manifest `lifecycle: published` (revision 12), Gateway/Worker/seed đều import `shared/catalog-v2`. README đó đã cũ. `docs/products/README.md` ghi `prod_hazard_monitor` nhưng ID thật là `prod_hazard_mitigation`.

## Các luồng nghiệp vụ cần nắm

### Tạo user/device trong Simulator

1. Dashboard gửi cấu hình run (số user, khoảng thiết bị/user, phân phối product/network).
2. Generation queue tạo tài khoản qua API Gateway, lưu registry riêng trong Simulator.
3. Factory provisioning tạo identity/secret thiết bị; credential nhạy cảm trong registry được mã hóa.
4. Simulator đăng nhập user, claim thiết bị qua API Gateway và khởi tạo DeviceRuntime.
5. DeviceRuntime publish presence/telemetry, nhận operation, thay đổi state, ACK và tuân theo topology bằng MQTT giống contract thiết bị.
6. Dashboard đọc trạng thái, run metrics, users/devices và SSE events. Generation có thể partial, pause/resume, retry hoặc cleanup.

Không giả định user đã xuất hiện đồng nghĩa toàn bộ device đã provision/claim. Đọc riêng target, created, claimed và trạng thái run.

### Hub–Node

- Hub election thuộc về **mạng thiết bị**, không thuộc tài khoản/user.
- Mạng được nhận diện bằng fingerprint; thiết bị đầu tiên có thứ tự ưu tiên cao nhất, thiết bị sau có rank thấp dần.
- Nodes relay qua Hub đang hoạt động; nếu Hub mất lease, Nodes chuyển direct MQTT fallback để dữ liệu không bị unreachable; topology epoch mới hợp lệ đưa chúng về relay.
- ACK/downlink phải được fence bằng device/network/epoch/route.
- Backend giữ topology chính thức; runtime ảo mô phỏng việc relay/fallback. Firmware hiện mới có contract/adapter boundary, không được báo relay phần cứng thành công khi adapter vô tuyến chưa được cấu hình.
- Thiết bị thuộc mạng nào: thiết bị có bộ vô tuyến Hub–Node báo `network_fingerprint` (sha256 mạng nội bộ, không phải tên Wi-Fi) trong presence, kể cả trước khi được nhận; cùng chủ + cùng fingerprint = cùng mạng. Báo khác mạng đang ở thì Gateway chuyển thiết bị sang (`moveTopologyMembership`, sự kiện `change.type = 'move'`). Camera và firmware ESP32 chưa có adapter vô tuyến không báo, nên mỗi cái là Hub của mạng riêng.

### Firmware cửa chính

- PIN 6 chữ số được xác minh tại thiết bị, không gửi PIN thô lên backend. Mở khóa từ xa (2.4.0) cũng cần PIN: PIN đi kèm lệnh đã được Gateway niêm phong cho đúng thiết bị và đúng lệnh (`docs/architecture/door-pin.md`).
- PIN đúng mở chốt bằng servo; mở khóa khác với cửa vật lý mở. MPU6050 đo cánh cửa; auto-lock theo điều kiện/thời gian firmware.
- LCD 4x20, keypad, door state và event theo contract chung. Simulator có workbench tương ứng để kiểm thử.
- Không làm logic an toàn cửa phụ thuộc camera, app hoặc kết nối Internet.
- Firmware hiện trong repo là tham chiếu `esp32dev`, chưa phải PCB/sản phẩm đã chốt; GPIO, trục MPU, cơ khí và nguồn phải đo thật.

## Quyết định camera đã chốt với người dùng (2026-11-04)

Contract chi tiết: `docs/architecture/camera-contract.md` (v0.6; trạng thái triển khai ở
đầu file). Các mục dưới đây là quyết định của người dùng:

- **Một** Product camera riêng `prod_security_camera` (MAC, danh tính broker riêng),
  độc lập với bộ khóa cửa trên app, không tham gia Hub–Node.
- **Ưu tiên Simulator.** Thiết bị thật làm sau; Simulator dùng để phát triển sản
  phẩm tương lai, nên chất lượng theo webcam/micro laptop: H.264 đến 1080p30 +
  AAC, fMP4 mảnh 2 giây, file ghi 1 phút. Phần cứng thật sau này phải đáp ứng đúng
  hồ sơ đó (ESP32-S3 không đủ; ứng viên ESP32-P4).
- Âm thanh: chỉ thu (micro), không loa/đàm thoại hai chiều.
- Ghi liên tục 24/7, chưa ghi theo sự kiện. Snapshot để sau.
- Xem trực tiếp và xem lại kể cả từ ngoài nhà qua máy chủ trung gian
  (`media-relay-service`, HLS); tối đa 5 người xem mỗi camera.
- Xóa: khi đầy (ghi vòng), khi unpair/đổi chủ, hoặc chủ thiết bị tự xóa trên app
  (quyền mới `camera.recording.manage`). Không xóa theo tuổi. Simulator: trần tổng
  10 GB, xóa sạch khi dọn lần chạy.
- **Bỏ hẳn** `door_camera` và `face_auth` khỏi bộ khóa cửa, tăng revision và migrate
  dữ liệu thiết bị cửa, nạp lại firmware cửa.
- RTC: người dùng có module, dùng khi làm thiết bị thật (chưa ưu tiên).
- Truy cập từ ngoài: Cloudflare Tunnel cố định trên tên miền của người dùng. API và
  WebSocket qua hostname công khai; video (máy chủ media) qua tuyến mạng riêng +
  Cloudflare WARP, vì điều khoản Cloudflare cấm truyền video qua hostname công khai
  trên gói miễn phí (contract mục 11.1).
- Thứ tự: backend B1–B8 + Catalog revision 13 → Simulator → media relay → Flutter →
  tunnel (contract mục 16).
- **Bước 1 đã làm (2026-11-04):** Catalog revision 13 (`prod_security_camera`,
  `camera_stream` rev 2, `video_recording` rev 1, `media_profile`; cửa revision 6
  không còn camera/face, firmware cửa `CATALOG_REVISION = 6`), PostgreSQL schema
  **202** (quyền `camera.recording.manage`, `device_operations.result`,
  `device_resource_sessions.ingest_token_hash`), Gateway B1–B7. Camera ảo trả lời
  `CAMERA_UNAVAILABLE` cho tới bước 2. Người dùng cho phép **xóa sạch dữ liệu dự án**
  khi đổi schema (không viết migration 201→202).
- **Bước 2 đã làm (2026-11-05):** camera ảo dùng webcam/micro của trình duyệt mở phần Simulator (nay trong Admin Console).
  Trình duyệt (Chrome/Edge, WebCodecs) mã hóa H.264 + AAC, khung hình khóa mỗi 2 giây,
  gửi chunk đã mã hóa về backend Simulator qua HTTP nội bộ
  (`/api/devices/:mac/camera/*`, chỉ Admin Console dùng). Backend đóng vai firmware:
  `src/media/fmp4.ts` (đóng gói CMAF, đã kiểm bằng ffmpeg), `camera-recorder.ts` (file
  1 phút theo phút UTC, mỗi file có init segment), `media-store.ts` (thẻ SD ảo, trần
  toàn kho `SIMULATOR_MEDIA_QUOTA_BYTES` = 10 GB, ghi vòng, khôi phục `.part`, xóa theo
  thế hệ chủ), `runtime/security-camera.ts` (trạng thái, `list_recordings`,
  `delete_recordings`, sự kiện `recordings_deleted`/`storage_recycled`/`recordings_wiped`).
  Live/xem lại trả `MEDIA_INGEST_UNAVAILABLE` cho tới bước 3 (`media-relay-service`).
  Docker: volume `simulator_media` (trước 2026-11-27 là thư mục trên E:).
- **Bước 3 + 5 đã làm (2026-11-06):** dịch vụ mới `media-relay-service` (cổng 8090,
  HLS live dùng chung tối đa 5 người, VOD xem lại lấy file từ camera khi cần, kiểm vé
  qua Redis projection, thu hồi qua `media.session.revoked`); camera ảo mở ingest
  theo context của operation. Flutter **web** (người dùng demo bằng Chrome/Edge):
  profile `security_camera`, `lib/features/camera/` (API, giữ phiên, trình phát
  hls.js, dòng thời gian, xóa bản ghi). Chưa chạy được `flutter analyze` ở môi
  trường của AI (không tải được Flutter SDK); người dùng cần chạy. Chi tiết: contract
  mục 14.3–14.4.
- **Giao diện trang sản phẩm làm lại (2026-11-07, theo yêu cầu người dùng):** app chỉ
  giữ chức năng người dùng cần; chẩn đoán (Wi-Fi, firmware, uptime), MAC và chi tiết
  Hub–Node không hiện trên trang (chẩn đoán chỉ còn ở Simulator). Bộ khung chung
  `lib/features/products/widgets/product_page_kit.dart`: header trạng thái (chip kết
  nối Hub–Node, chạm để xem chi tiết), một điều khiển chính lớn, ô thông số, cài
  đặt dạng danh sách. Trang riêng: `entrance_product_page.dart` (nút khóa lớn; lời
  nhắn LCD trong bottom sheet), `roof_product_page.dart`, `hazard_product_page.dart`
  (xác nhận/kết thúc sự cố, tắt/thử còi), `irrigation_product_page.dart`; lịch sử
  hoạt động chung `product_activity_panel.dart` (chỉ chủ thiết bị, Gateway chỉ cho
  chủ đọc). Camera: trang là khung video tự phát trực tiếp, không Hub–Node. Đã kiểm
  cú pháp toàn bộ Dart bằng tree-sitter-dart; chưa chạy `flutter analyze/test`.
- **Trình phát Android (làm 2026-11-11).** `hls_video_view_native.dart` dùng
  `video_player` (ExoPlayer phát HLS fMP4); `hls_playlist.dart` tự đọc
  `EXT-X-PROGRAM-DATE-TIME` để tua theo giờ và hiện giờ khung hình; toàn màn hình
  là trang ngang riêng. Manifest có quyền `INTERNET` và cleartext (dev).
  `AppConfig.baseUrl` mặc định `10.0.2.2:3000` trên emulator, điện thoại thật
  dùng `--dart-define=API_BASE_URL=http://<IP máy tính>:3000`; URL video mà
  server công bố là `localhost` được đổi sang host của API
  (`AppConfig.reachableUrl`), nên không phải sửa `MEDIA_PUBLIC_URL` khi dev.

## Xưởng sản xuất và tem QR của Simulator (2026-11-07)

Người dùng yêu cầu: mỗi thiết bị Simulator sinh ra có tem QR để người dùng thật quét
và thêm vào tài khoản; Simulator "sản xuất" được thiết bị trắng chưa thuộc về ai.

- **Mô hình.** Thiết bị xuất xưởng nằm trong `simulated_devices` với
  `origin = 'factory'`, `run_id = 'factory'`, `simulator_user_id = ''`,
  `factory_batch_id`, `serial_number` (`SX-CAM-2611-0007`), `retention_policy =
  permanent`. Lô ở `factory_batches` (`LOT-261107-003`), bộ đếm ở
  `factory_counters`. Không thuộc lần chạy nào nên cleanup lần chạy không đụng tới;
  chỉ thao tác **Tiêu hủy** (thiết bị chưa có chủ) mới xóa `factory_devices`, danh
  tính broker, registry, dữ liệu MongoDB chính theo MAC và video. Code:
  `device-simulator/backend/src/factory/{pairing,service}.ts`,
  `api/routes/factory.ts`.
- **Firmware chờ ghép nối.** `DeviceRuntime` có option `awaitClaim`: giữ phiên
  broker, nghe `smarthome/{mac}/topology`, không gửi telemetry/presence/event
  (`runtime_state = 'awaiting_claim'`). Assignment đầu tiên chính là claim:
  `RuntimeManager.recordFactoryClaim` ghi `provisioning_state = claimed`,
  `device_id`, rồi thiết bị chạy như thường. Unpair (tombstone rỗng) với thiết bị
  xưởng thì **reset về kệ** (`provisioned`, quay lại chờ ghép nối, xóa video), không
  retire như thiết bị của lần chạy. Bật nguồn thiết bị đã có chủ thì kiểm
  `device_metadata` còn active; nếu chủ đã gỡ lúc thiết bị tắt thì reset.
  Khởi động lại Simulator: `FactoryService.recover()` bật lại thiết bị có công tắc
  nguồn đang bật.
- **API/Dashboard.** `GET/POST /api/factory/batches`, `GET /api/factory/devices`
  (`include_pairing=1` trả nội dung QR), `POST /api/factory/devices/:mac/power`,
  `.../scrap`, `POST /api/factory/batches/:id/scrap-unclaimed`,
  `GET /api/devices/:mac/pairing` (tem của mọi thiết bị, kể cả thiết bị của lần
  chạy). Dashboard: trang **Xưởng sản xuất** và tab **Tem QR** trong chi tiết thiết
  bị; tem vẽ bằng `qrcode-generator` (SVG, tải PNG, in nhiều tem trên A4). Đã kiểm
  QR giải mã đúng payload (jsQR) cả bản SVG và PNG.
- **App.** Không đổi giao thức: nội dung QR đúng `DeviceQrPayload`
  (`{"type":"smarthome-device","version":1,"mac","secret_key"}`). Màn quét có thêm
  **Dán mã ghép nối** vì trên web camera laptop không quét được tem đang hiện trên
  chính màn hình đó.
- **Hub–Node (từ 2026-11-30).** Thiết bị Xưởng coi như lắp chung một mạng Wi-Fi ảo
  (`FACTORY_HOME_NETWORK_FINGERPRINT`) và báo nó trong presence ngay khi chờ ghép
  nối; claim từ app dùng giá trị thiết bị báo, nên các thiết bị một tài khoản quét
  QR gộp chung một mạng Hub–Node (camera vẫn riêng). Chi tiết: mục Hub–Node trong
  `docs/architecture/README.md`. Thiết bị của lần chạy cũng có tem, nhưng khi tài
  khoản ảo gỡ thì nó tắt theo lần chạy; thiết bị trắng thì dùng Xưởng.
- Env: `FACTORY_TELEMETRY_INTERVAL_SECONDS` (30), `FACTORY_MAX_BATCH_SIZE` (20).
  Test: `device-simulator/backend/test/factory.test.ts`.

## Simulator làm lại cho kiểm thử tải (2026-11-08)

Người dùng chọn: mục đích chính là **kiểm thử tải**, làm lại toàn bộ (giao diện +
backend), gọn còn ít trang. Đã làm:

- **Lõi runtime** (đo trên runtime không mạng: 30 000 thiết bị, chu kỳ 30 s ≈
  1 000 msg/s, khoảng 1/3 lõi CPU; trước đó bộ lập lịch quét-và-sắp-xếp chỉ đạt
  ~130 msg/s ở 100 % CPU):
  `runtime/telemetry-scheduler.ts` dùng min-heap; `DeviceRuntime` thuê seq theo khối
  (`SEQUENCE_LEASE_SIZE`, trả phần dư khi dừng sạch; crash thì backend chỉ log
  khoảng trống seq); `runtime/registry-writer.ts` gom ghi `state_snapshot`/
  `runtime_state` bằng `bulkWrite` (thao tác tay thì ghi ngay, kèm phần đang chờ);
  `events/service.ts` gom sự kiện bằng `insertMany`; API chi tiết/danh sách thiết bị
  phủ trạng thái sống từ runtime. Danh tính broker không đăng ký lại mỗi lần khởi
  động (2026-11-27: thay bằng EMQX + `mqtt_accounts`, xem mục đầu file). Reconnect có jitter.
  Khôi phục sau restart kiểm quyền sở hữu theo lô và chạy song song 64
  (`runtime/restore-run.ts`). Docker: `UV_THREADPOOL_SIZE=16`, `ulimits nofile`
  cho simulator-backend và broker.
- **Sinh dữ liệu**: bỏ chờ cố định `REGISTRATION_DELAY_MS`/`CLAIM_DELAY_MS`; chạy
  `GENERATION_CONCURRENCY` user song song, nhịp theo `generation/pacer.ts`
  (token bucket: đăng ký/đăng nhập theo IP, claim theo tài khoản) khớp rate limit
  của Gateway; 429 vẫn tự chờ `Retry-After`. Nút thắt còn lại là đăng ký 20/phút
  của Gateway: chạy 7 500 user cần nâng `RATE_LIMIT_REGISTER_PER_IP_PER_MINUTE`
  (Gateway) và `GATEWAY_REGISTER_PER_MINUTE` (Simulator) cùng giá trị — chỉ là cấu
  hình, không có nhánh code cho Simulator.
- **API**: `GET /api/overview` (CPU/RAM/event loop của Simulator, runtime, msg/s,
  độ trễ ingest p50/p95 từ `device_telemetry.ingested_at - observed_at`, giới hạn);
  `/api/devices` và `/api/users` phân trang + lọc phía server; `/api/events?severity=warning`.
- **Dashboard 5 mục** (người dùng yêu cầu tính năng phải thấy ngay, không giấu
  trong tab): Kiểm thử tải (`components/load/`), Thiết bị
  (`components/registry/DevicesPage.tsx`, có nút "Tạo thiết bị trắng" và "Tạo người
  dùng và thiết bị"), Người dùng (`UsersPage.tsx`: danh sách + bảng bên phải luôn
  hiện email/mật khẩu đăng nhập app, thiết bị, thao tác), Xưởng sản xuất, Hệ thống.
  Mỗi mục trên menu có dòng mô tả ngắn. Danh sách thiết bị xếp tự nhiên trong từng
  lần chạy (Virtual Device 1-1, 1-2 … 10-1; collation `numericOrdering`, index
  `run_natural_name`); danh sách thiết bị của người dùng hiện cả loại sản phẩm. Đã xóa
  ControlPanel, RunsList, RunMetricsPanel, UsersPage, UserDetail, StatsOverview,
  CommandPalette, DevicesPage và CSS không còn dùng.
- Dữ liệu Simulator cũ vẫn tương thích (không cần xóa). Test backend: 132.

## Trạng thái camera (cập nhật 2026-11-30)

Đã làm xong theo contract v0.6 (chi tiết và mã nguồn: các mục "Bước 1/2/3 + 5" ở
trên và `docs/architecture/camera-contract.md`):

- Camera ảo trong Simulator (webcam/micro của trình duyệt mở trang Simulator trong
  Admin Console, H.264 + AAC, fMP4 mảnh 2 giây, file 1 phút trên thẻ SD ảo, trần
  toàn kho 10 GB, ghi vòng, xóa theo thế hệ chủ khi unpair).
- `media-relay-service`: HLS live dùng chung (tối đa 5 người xem) và xem lại (2 phiên)
  qua phiên do Gateway cấp (vé chỉ lưu hash, thu hồi ngay khi đóng phiên/unpair);
  giới hạn mảnh ≤ 4 MB, luồng live ≤ 2 lần bitrate hồ sơ, dừng khi rảnh.
- App (web và Android): xem trực tiếp, dòng thời gian, xem lại, xóa bản ghi
  (`camera.recording.manage`). Xem/xóa ghi vào `device_operations` nên có trong lịch
  sử hoạt động.
- Kiểm thử đầu-cuối camera ảo + máy chủ media: `media-relay-service/test/camera-e2e.test.ts`.

Còn lại: các bước một lần trên tài khoản Cloudflare để xem video từ ngoài nhà
(`docs/cloudflare-tunnel.md`, phần "Làm một lần trên Cloudflare" và "Trên điện
thoại demo"), kiểm thử tải camera, phần cứng thật (contract mục 12: ESP32-S3 không
đủ, ứng viên ESP32-P4).

## Cá nhân, Phòng, Kịch bản (2026-11-09 → 11-13)

- Schema PostgreSQL = baseline 203 (`schema_v2.sql`) + bước nâng cấp trong `database/postgres/migrations` (`migrate.js`, giữ dữ liệu). Hiện là **214**.
- Trang Cá nhân: `docs/architecture/account-center.md`. Phòng (204): `docs/architecture/rooms.md`. Kịch bản (205 + hẹn giờ 206 + tự động hóa 207): `docs/architecture/scenes.md`.
- Kịch bản: đã xong cả 3 đợt — chạy tay + lịch sử, hẹn giờ, tự động hóa (Khi trạng thái/sự kiện/giờ → Nếu → Thì chạy kịch bản/gửi thông báo) + gợi ý. Bộ máy: `workers/automationEngine.ts` (nghe Redis `device.telemetry/event/status`, chỉ mục MAC trong bộ nhớ), `modules/automations/firing.ts` (khóa dòng → đúng 1 lần dù nhiều Gateway). Thông báo của tự động hóa nằm ở bảng `account_notifications`, gộp vào `GET /me/notifications`.
  Đã chốt: bước "được bảo vệ" (catalog `confirmation` khác `none`, vd mở khóa cửa) chỉ cho chạy tay và phải nhập mật khẩu mỗi lần; không cho trong hẹn giờ/tự động hóa.
  Người được chia sẻ tạo kịch bản riêng với thao tác họ có quyền.
- Cloudflare Tunnel (2026-11-20, hướng dẫn `docs/cloudflare-tunnel.md`): dịch vụ `cloudflared` trong docker-compose, cấu hình `cloudflared/config.yml` (`api-datn` → `api-gateway:3000`, `ws-datn` → `real-time-service:3001`), file bí mật mount từ `CLOUDFLARED_CREDENTIALS_FILE` (`.env` gốc). Video theo phương án B: không có tên miền công khai, đi private route `10.250.0.2/32` (mạng Docker `media_net`) cho điện thoại có Cloudflare One Agent (WARP); app dùng `MEDIA_BASE_URL` (`AppConfig.mediaUrl`). Tên miền chỉ một cấp con vì chứng chỉ miễn phí của Cloudflare không phủ `a.b.<tên-miền>`.
  docker-compose công bố 3000/3001/8090 trên `PUBLISH_HOST` (mặc định 127.0.0.1), Postgres/Mongo chỉ 127.0.0.1, MQTT 1883 vẫn mở cho thiết bị. Gateway lấy IP thật từ X-Forwarded-For qua `TRUST_PROXY` (mặc định `loopback,linklocal,uniquelocal`, `src/config/trustProxy.ts`, `test/trust-proxy.test.ts`); mở LAN (`PUBLISH_HOST=0.0.0.0`) thì phải đặt `TRUST_PROXY=` rỗng. App: `flutter run` (từ 2026-11-28 Android/iOS mặc định đi qua tunnel; máy ảo trỏ thẳng máy tính: `--dart-define=API_BASE_URL=http://10.0.2.2:3000`).

- Giọng nói — đợt A (2026-11-21, `docs/architecture/voice.md`): xác minh 1:1 "đúng giọng chủ tài khoản, giọng thật" cho trợ lý giọng nói sau này. Dịch vụ mới `voice-service/` (Python 3.12, FastAPI, ECAPA-TDNN + RawNet2 chống giả mạo theo từng người, AS-norm khi có cohort), chỉ Gateway gọi qua token `VOICE_SERVICE_TOKEN` (`.env` gốc, bắt buộc). Bảng 208: `voice_profiles/templates/clips/antispoof_models/attempts` + `account_notifications.kind`. Gateway `modules/voice` (multipart, rate limit, khóa tạm 15 phút sau 5 lần không khớp + thông báo `security`, xóa hồ sơ phải nhập mật khẩu). App: Cá nhân → Giọng nói (gói `record`, ghi 16 kHz mono, tắt AGC/khử ồn, kiểm tra chất lượng ngay trên máy giống hệt server). Công cụ: `tools/build_cohort.py`, `tools/evaluate.py` (EER/FAR/FRR cho báo cáo).
- Trợ lý — đợt B (2026-11-21, `docs/architecture/assistant.md`): chatbot hỏi đáp chung + điều khiển nhà. Gemini REST (`GEMINI_API_KEY` ở `.env` gốc, mặc định `gemini-3.8-flash`) chỉ *đề xuất* qua hàm `control_device`/`run_scene`/`ask_clarification` với id ngắn trong ngữ cảnh nhà; máy chủ kiểm id, cụm trích nguyên văn (bỏ dấu, chặn phủ định), giá trị theo schema; thao tác cần xác nhận/mật khẩu chờ `POST /assistant/confirm`; lệnh bằng giọng phải đúng giọng chủ (voice-service `/v1/listen`: PhoWhisper-small bản gốc + xác minh). Bảng 209: `assistant_plans` (3 gói), `account_plans`, `assistant_usage`, `assistant_turns`, `voice_attempts.for_command`. Bộ 103 câu `api-gateway/test/assistant/cases.json` + `npm run assistant:eval` (Gemini thật, `wrong_command` phải = 0). App: màn Trợ lý (chat, mic, đọc to `flutter_tts`), Cá nhân → Gói dịch vụ.
- Thanh toán — đợt C (2026-11-22, `docs/architecture/payments.md`): mua gói trợ lý bằng chuyển khoản VietQR (Gateway tự sinh chuỗi NAPAS/EMVCo, không qua bên thứ ba), xác nhận bằng webhook SePay (HMAC-SHA256 hoặc API key, lưu mỗi giao dịch một lần), bằng tay qua CLI `node dist/tools/payments.js list|confirm|cancel`, hoặc giả lập khi `PAYMENT_MODE=mock` (mặc định trong compose). Giá do máy chủ tính (12 tháng = 10 × giá tháng, cột `price_12m_vnd`), mã đơn `SH` + 8 ký tự, 15 phút; trả thiếu cộng dồn, trả muộn vẫn kích hoạt; cùng gói nối tiếp, đổi gói quy đổi thời gian còn lại theo giá. Bảng 210: `payment_orders`, `payment_transactions`. App: Gói dịch vụ → Mua/Gia hạn → màn Thanh toán (mã QR `qr_flutter`, chép số tài khoản/nội dung, đếm ngược, tự cập nhật), lịch sử thanh toán; sự kiện realtime `payment_updated`.
- Trợ lý bán gói ngay trong chat (2026-11-22, `docs/architecture/assistant.md` → Plans in the chat): ngữ cảnh gửi Gemini có thêm `account` (gói, token đã dùng, ngày làm mới, bảng giá, thanh toán bật/tắt) để tư vấn; hàm mới `offer_plan(plan_code, months?, quote)` chỉ khi người dùng muốn mua/nâng cấp/gia hạn (máy chủ kiểm thêm `asksToBuy`: có từ mua/nâng cấp/gia hạn/đăng ký hoặc "có/ok" ngay sau khi trợ lý hỏi có muốn nâng cấp). Lượt trả `offer` + câu hỏi xác nhận do máy chủ viết; **chưa tạo đơn cho tới khi người dùng bấm "Xác nhận"**, rồi app gọi `POST /payments/orders`, hiện mã QR trong chat, theo dõi (4 s khi mở chat + sự kiện `payment_updated`) và báo thành công / còn thiếu / hết hạn ("Tạo mã mới") / đã hủy ngay trong cuộc trò chuyện (có đọc to). Thanh toán xong thì Gateway ghi một dòng vào bộ nhớ trợ lý. App: `assistantChatProvider` giữ cuộc trò chuyện khi rời màn hình, xóa khi đăng xuất; widget QR dùng chung `payments/widgets/payment_widgets.dart`. Bộ câu thử thành 115 (thêm 12 câu về gói, kết quả `wrong_offer`).
- Thông báo đẩy + nhắc gói hết hạn (2026-11-22, `docs/architecture/push.md`): cảnh báo thiết bị (warning/critical, theo thành viên và loại đã tắt; an toàn không tắt được), thông báo tự động hóa/bảo mật, thanh toán, chia sẻ, nhắc gói đến điện thoại cả khi app tắt qua Firebase Cloud Messaging HTTP v1 (Gateway tự ký JWT RS256 từ service account, không cần SDK). `workers/pushNotifier.ts` nghe cùng kênh Redis với realtime (`device.event`, `account.event`), `SET NX` theo hash tin để chỉ một Gateway gửi, gộp cùng cảnh báo cùng thiết bị 60 s. Bảng 211: `push_tokens` (gắn với phiên đăng nhập: phiên hết/bị thu hồi là ngừng nhận), `plan_reminders` (3 ngày, 1 ngày, đã hết hạn; mỗi mốc một lần; gia hạn bắt đầu vòng mới) — sự kiện `plan_expiring`/`plan_expired` (realtime thêm họ `plan`). API `PUT/DELETE /me/push-tokens`, `POST /me/push-tokens/test`. Bí mật máy chủ: `secrets/firebase-service-account.json` (thư mục `secrets/` bị Git bỏ qua trừ README, compose gắn chỉ đọc). App: `firebase_core`/`firebase_messaging`, `lib/features/push/push_notifications.dart`, kênh Android `alerts`/`general` trong `MainActivity.kt`, plugin google-services chỉ áp dụng khi có `android/app/google-services.json` (không có vẫn build được); Cá nhân → Loại thông báo có trạng thái + "Gửi thông báo thử"; bấm thông báo nhắc gói mở chat trợ lý kèm thẻ gia hạn (`/assistant?renew=<gói>`). iOS: deployment target nâng lên 13.0 (Firebase).
- Trợ lý tạo kịch bản và tự động hóa bằng lời (2026-11-22, `docs/architecture/assistant.md` → Scenes and automations in the chat): hàm `draft_automation` (trigger time/watch/event/none, điều kiện, khung giờ, các bước, thông báo); dữ liệu "automation" (trạng thái w…, sự kiện e… theo quy tắc của màn Tự động, bỏ chẩn đoán Wi-Fi/firmware và bộ đếm) chỉ gửi khi câu có thể là về lịch/quy tắc (`mayBeAutomation`). `drafts.ts` kiểm (thuần), `draftStore.ts` giữ bản nháp 30 phút trong Redis; `POST /assistant/drafts/:id/save {timezone}` kiểm lại bằng `resolveSteps`/`resolveAutomation` rồi tạo kịch bản + tự động hóa trong một giao dịch. Thao tác cần xác nhận/mật khẩu (mở khóa) bị từ chối trong tự động hóa nhưng được trong kịch bản chạy tay; hẹn một lần thì hỏi lại. Nhãn tiếng Việt máy chủ: `automations/labels.ts` (giống `automation_labels.dart`). App: thẻ `DraftCard` (Lưu và bật / Lưu kịch bản / Thôi, sau đó Mở trong trình sửa Kịch bản). Bộ câu thử thành 123 (kết quả `wrong_draft`).
- Kiểm thử tải và số đo (2026-11-22, `docs/architecture/load-testing.md`): `prom-client` cho api-gateway (cổng nội bộ 9101: thời gian trả lời theo route mẫu, độ trễ lệnh accepted→completed ghi trong `operationStatusConsumer`, push, lượt trợ lý), real-time-service (9102: số kết nối, tin gửi theo sự kiện), mqtt-worker (9100 có sẵn + số đo tiến trình). `docker compose --profile monitoring up -d`: Prometheus v3.1.0 (127.0.0.1:9090, volume `prometheus_data`, 7 ngày) + Grafana 11.4.0 (127.0.0.1:3005, xem không cần đăng nhập) với bảng đo dựng sẵn `monitoring/grafana/dashboards/smarthome.json`. Simulator: "Đo độ trễ đầu-cuối" (`workload/probe.ts`, `probe-service.ts`, `/api/probes`, `ProbePanel.tsx`) — người dùng ảo gửi lệnh an toàn tới thiết bị đang kết nối qua API (đo tới `completed_at`) hoặc mở app (GET danh sách); kết quả p50/p95/p99, lỗi, thông lượng, bối cảnh tải và cấu hình máy, tải CSV/JSON, lưu 50 kết quả trong `load_probes`.
- Biểu đồ hoạt động thiết bị (2026-11-22, `docs/architecture/device-stats.md`): `GET /devices/:mac/stats?range=24h|7d|30d` (`api-gateway/src/modules/device/stats.ts`) — số đo (thuộc tính Catalog `history: sampled`, kiểu số, có `maximum`: TB/thấp/cao theo giờ hoặc ngày từ `device_telemetry`), sự kiện (`device_events`; thành viên chỉ đếm cảnh báo như mục Thông báo), lệnh thành công (`device_operations`, bỏ thao tác `ui_hint: query`). Giờ/ngày cắt theo giờ Việt Nam (UTC+7), một quy tắc ô `floor((t − start)/size)` cho Mongo, Postgres và app. Ai cũng chỉ thấy dữ liệu từ lúc có thiết bị (`device_memberships.created_at`) và của chủ hiện tại (`owner_id`). Cache Redis 2 phút (24 giờ) / 10 phút (7–30 ngày), khóa đổi theo giờ/ngày hiện tại. App: `lib/features/device_stats/` (tự vẽ bằng `CustomPainter`, không thêm thư viện), route `/device/:mac/stats`, nút biểu đồ trên trang thiết bị. Test API cần MongoDB thật (FerretDB không có `$floor`/`$divide` trong `$group`).
- Admin Console (2026-11-23, `docs/architecture/admin.md`): ứng dụng web nội bộ `admin-console/` (cổng 4000, mặc định chỉ 127.0.0.1, `ADMIN_CONSOLE_HOST=0.0.0.0` mở LAN, không bao giờ qua tunnel) là cấp cao nhất; Simulator là một phần của nó (dashboard cũ `device-simulator/frontend` đã chuyển thành `admin-console/frontend`, Simulator không còn trang riêng, API 4001 chỉ 127.0.0.1). Nhân viên: đúng một admin gốc, tạo bằng `node dist/tools/staff.js create-root|reset-root|list` trong container Gateway; admin gốc tạo nhân viên khác ở trang Nhân viên và tick quyền (`overview.view`, `accounts.view|manage`, `payments.view|manage`, `plans.gift`, `assistant.view`, `audit.view`, `simulator.view|manage`; mẫu Hỗ trợ khách hàng/Kế toán/Kỹ thuật; `staff.manage` chỉ admin gốc). Migration 213: `staff_accounts`, `staff_sessions`, `admin_audit_log.staff_id/staff_email`. Đăng nhập: argon2, mật khẩu ≥ 10 ký tự, sai 5 lần khóa 15 phút, mật khẩu tạm phải đổi trước; phiên = token ngẫu nhiên trong cookie httpOnly `sh_console` SameSite=Strict (DB chỉ giữ SHA-256), rảnh 30 phút hoặc tối đa 12 giờ. Console backend (Fastify) chuyển `/api/admin/*` → Gateway `/admin/*` kèm `X-Admin-Key` (`ADMIN_API_KEY`) + phiên nhân viên; `/api/simulator/*` → Simulator kèm `ADMIN_TOKEN` (`SIMULATOR_ADMIN_TOKEN` ở `.env` gốc) sau khi kiểm `simulator.view` (đọc) / `simulator.manage` (thay đổi, ghi nhật ký `simulator.request`); mọi thay đổi cần header `X-Console-Request: 1`. Gateway `modules/admin/` (guard onRequest: không có khóa → 404, qua Cloudflare Tunnel → 403, sai khóa → 401 có giới hạn, rồi phiên và quyền của từng route `config.adminPermission`). Màn Vận hành: Tổng quan (số liệu + biểu đồ 30 ngày, cache 60 s), Tài khoản khách (tìm email/tên/MAC; khóa/mở khóa, đăng xuất mọi thiết bị, tặng/gia hạn gói), Thanh toán (thiếu tiền, đang chờ, đã trả, tiền chưa khớp; xác nhận tiền, hủy đơn — cùng hàm với CLI, CLI cũng ghi nhật ký), Trợ lý (chỉ đếm, không đọc chat), Nhật ký (ai làm, lý do bắt buộc). Migration 212: `admin_audit_log`. Để sau: xác thực 2 bước cho admin gốc. Khóa tài khoản = `status disabled`: thu hồi mọi phiên, đăng nhập đúng mật khẩu báo 403 `ACCOUNT_LOCKED`, lịch hẹn giờ và tự động hóa của tài khoản tạm dừng (không chạy bù khi mở khóa), thiết bị vẫn dùng tại chỗ và người được chia sẻ vẫn dùng. Tặng gói dùng `extendPlan` chung với mua gói, sự kiện `plan_gifted` (snackbar + push).
- Trợ lý trả lời về lịch sử ngôi nhà (2026-11-23, `docs/architecture/assistant.md` → History in the chat): hàm `look_up_history` (what: events/readings/commands/runs; thiết bị d…, sự kiện v…, số đo m…, tự động hóa u…, kịch bản s…; period today/yesterday/last_hours/last_days/this_week/last_week/this_month/dates + from_hour/to_hour; tối đa 3 phiếu/câu, chỉ 30 ngày). Dữ liệu `history` chỉ gửi khi câu có dấu hiệu hỏi quá khứ (`mayBeHistory`) hoặc nối tiếp câu trả lời lịch sử. `history.ts` (thuần: kiểm phiếu, khoảng thời gian theo giờ Việt Nam, chi tiết sự kiện bằng lời, chốt chặn con số, câu dự phòng), `historyQuery.ts` (Mongo device_events/device_telemetry theo chủ hiện tại và từ ngày có thiết bị; thành viên chỉ cảnh báo + lệnh của mình; chủ thấy tên người ra lệnh; scene_runs/account_notifications; cache Redis 60 s; không dùng $min/$max/$avg trong $group để chạy được cả FerretDB). Lượt 2 gọi Gemini không có tools (`ANSWER_PROMPT`); mọi con số trong câu trả lời phải có trong kết quả tra hoặc câu hỏi, sai → câu máy chủ tự viết. Phản hồi có `charts` → app hiện nút "Xem biểu đồ" (mở Biểu đồ hoạt động đúng khoảng 24h/7d/30d qua `?range=`). Bộ câu thử 146 (thêm `expect: history`, `lookups`, chỉ số `wrong_history`). Test: `test/assistant-history.test.ts`.
- Tự động theo thời tiết (2026-11-24, `docs/architecture/weather.md`): vị trí nhà là **1 trong 63 khu vực cố định** (63 tỉnh/thành trước sáp nhập 2025, đọc ở trung tâm cũ; từ 2026-11-26 thay cho tìm phường/xã và ô 0,1°; không dùng GPS): người dùng chọn tỉnh mới (34) rồi khu vực trong tỉnh (`provinces.ts`: `PROVINCES`, `AREAS`, tỉnh sáp nhập có 2–3 khu vực, khu vực ở trung tâm tỉnh đứng đầu, ví dụ Lào Cai → Yên Bái). Lưu ở `account_preferences.home_latitude/home_longitude/home_place` (migration 214) = tâm và tên khu vực; luôn đọc thành khu vực gần nhất nên nhà đặt theo phường/xã trước đây tự vào khu vực quanh nó, không cần migration. `PUT /me/home-location` nhận `{area}` hoặc `{province}`. Dự báo Open-Meteo (miễn phí, không khóa, CC BY 4.0 → app và Console ghi nguồn kèm link open-meteo.com) giữ theo khu vực trong Redis (`weather:area:<code>`, 6 giờ; dùng được 3 giờ; "bây giờ" = khối current trong giờ đầu, sau đó là giờ dự báo hiện tại). **Chỉ vòng làm mới gọi Open-Meteo** (`workers/weatherRefresher.ts`, 1 Gateway mỗi chu kỳ nhờ khóa Redis): cả 63 khu vực mỗi 30 phút trong 2 request = 3.024 lượt/ngày, không phụ thuộc số người dùng; lỗi thì thử lại sau 5, 10, 20… phút; app, trợ lý, tự động hóa chỉ đọc Redis. `WEATHER_DAILY_CALL_LIMIT` (8000) là lưới an toàn. Console hiện trạng thái thật (khu vực còn mới, lần làm mới cuối, lượt gọi hôm nay). Thời tiết **chỉ là điều kiện "Nếu"** (CHECK của `trigger_kind` không mở rộng được vì migration chỉ thêm): 7 điều kiện `rain_now`, `rain_next_1h/3h/6h/12h`, `temperature`, `temperature_max_today` (gt/lt, −10…50), lưu `{"kind":"weather","weather","operator","value"}` trong `automations.conditions`; không biết thời tiết = không đạt, ghi `automations.last_skip_reason = 'weather_unavailable'`. Gợi ý mới `weather_water` (6:00 tưới nếu 12 giờ tới không mưa), `weather_roof` (17:00 đóng mái + báo nếu 6 giờ tới có mưa). Trợ lý: hàm `look_up_weather` (now/today/tomorrow/day_after/next_hours + from_hour/to_hour, tối đa 2), dữ liệu nhà luôn có `weather: {place}` (null = chưa đặt, vắng = máy chủ tắt), trả lời qua cùng lượt 2 + chốt chặn con số như lịch sử (`weatherLookup.ts`); soạn tự động hóa có điều kiện thời tiết (watch "Thời tiết ở …" chỉ dùng cho "nếu"). `WEATHER_MODE=live|mock|off`; giả lập đặt ở Admin Console → Thời tiết giả lập: **cho một tài khoản** ở mọi chế độ trừ off (theo email, 1–24 giờ, mặc định 2, tự hết hạn bằng TTL Redis `weather:mock:account:<id>` + sorted set `weather:mock:accounts`; chỉ tài khoản đó thấy, app ghi "Thời tiết giả lập"; nhật ký `weather.account_mock_set|account_mock_cleared`, từ 2026-11-27) và, chỉ khi `WEATHER_MODE=mock`, theo tỉnh mới của khu vực hoặc mọi nơi ( nắng / sắp mưa / đang mưa / nắng nóng; ghi nhật ký `weather.mock_set|mock_cleared`; test chạy mock). App: Cá nhân → Nhà → Vị trí nhà & thời tiết (chọn tỉnh → khu vực; ghi nguồn mở open-meteo.com qua `url_launcher`), dòng thời tiết ở Tổng quan, nhóm "Thời tiết" trong chọn điều kiện. Bộ câu thử 157. Test: `test/weather.test.ts`, `smarthome_app/test/weather_models_test.dart`.

## Mục tiêu và lộ trình tiếp theo

### Ưu tiên 1 — tiếp tục ổn định những phần đã sửa

- Rà soát run generation partial/recovery, rate-limit retry, count target/created/claimed và duplicate prevention trên source đang có.
- Kiểm tra revoke/unpair và cleanup đảm bảo không xóa dữ liệu của chủ cũ/sở hữu hiện tại sai cách.
- Rà soát regression xuyên Catalog → API/MQTT → Simulator → Flutter cho tưới tiêu, báo động, mái che và cửa.
- Trước mỗi thay đổi nhỏ, tái hiện bằng test cô lập; chạy đúng test/build của module liên quan. Không tuyên bố pass nếu chưa chạy lại trên code hiện thời.

### Ưu tiên 2 — camera: phần còn lại

1. Cloudflare Zero Trust một lần (tổ chức Free, quyền đăng ký thiết bị, tuyến riêng
   `10.250.0.2/32`, Split Tunnels) rồi demo xem camera từ ngoài nhà bằng điện
   thoại có Cloudflare One Agent.
2. Kiểm thử tải: nhiều camera ảo phát cùng lúc và đủ 5 người xem mỗi camera; đo
   CPU/RAM của `media-relay-service` và độ trễ live.
3. Phần cứng thật làm sau, phải xuất đúng hồ sơ `h264_aac_cmaf_v1`.

### Mục tiêu dài hạn của dự án

- Hoàn thiện các product controller/sensor với firmware thật và safe local behavior.
- Chốt adapter mạng Hub–Node vật lý sau khi chọn công nghệ vô tuyến; giữ nguyên backend contract và direct fallback.
- Hoàn tất quyền thành viên, lịch sử thiết bị, operation/event và realtime UX.
- Dùng Simulator để test chức năng, tải và lỗi mạng mà không để dữ liệu kiểm thử làm bẩn hệ thống.
- Đóng gói khởi động Docker dễ hiểu, dữ liệu persistent tại E, health/preflight rõ, tài liệu vận hành có test.

## Build/test/khởi chạy để tham khảo

Chỉ chạy khi cần và sau khi đọc module config/scripts hiện thời:

```powershell
# Từ repository root: database/catalog contract
node --test database/v2-tests/database-contract.test.js
node --test shared/catalog-v2/catalog-v2.test.js

# Simulator backend
cd device-simulator/backend
npm test
npm run build

# MQTT worker
cd ../../mqtt-worker-service
npm test

# Flutter
cd ../smarthome_app
flutter test
flutter analyze

# Firmware cửa: PlatformIO cần toolchain/thư viện phù hợp
cd ../firmware/entrance-controller
pio test -e native
pio run -e esp32dev
```

Lệnh Docker khởi chạy phải đối chiếu compose/env thật trước khi dùng. Root compose chứa DB, broker và backend chính; Simulator dùng compose riêng và network ngoài. Rebuild image không đồng nghĩa đã thay đổi container đang chạy.

## Rủi ro/điểm cần hỏi hoặc xác minh sớm

- Có nhiều thay đổi chưa commit trong repo (thời điểm lập bản này, `git status --short` báo khoảng 88 entries). Giữ nguyên và phân biệt code của người dùng với phần sửa của AI.
- `.understand-anything/knowledge-graph.json` được sinh 2026-08-11, hash commit cũ; dùng để định hướng đọc, không dùng làm trạng thái hiện tại.
- (Đã sửa 2026-11-22) README Catalog V2 và `docs/products/README.md` đã cập nhật đúng trạng thái published, revision 13, 5 sản phẩm.
- Camera hardware còn chưa có module/pin/SD hardware profile được chốt; không sửa pin map hoặc hứa ghi/stream đồng thời trước khi thử phần cứng.
- Không giả định Docker đang chạy, hoặc dữ liệu E là dữ liệu test có thể xóa.
- Nếu yêu cầu người dùng là review/giải thích/kế hoạch, không tự ý sửa code; nếu họ nói triển khai/sửa thì mới thay đổi và báo file/test cụ thể.

## Prompt gợi ý để dùng với AI nhận bàn giao

> Đọc toàn bộ `docs/AI_HANDOFF.md` trước. Sau đó đọc `docs/architecture/README.md`, `database/README.md` và những source/test liên quan trực tiếp yêu cầu của tôi. Trước khi sửa, báo lại ngắn gọn luồng hiện tại và kiểm tra `git status --short`; giữ nguyên toàn bộ thay đổi chưa commit của tôi. Không xóa database, không reset Git, không tự chạy Docker destructive. Phân biệt rõ hành vi đã có với kế hoạch chưa làm. Với thay đổi code, sửa theo từng lát nhỏ, thêm regression tests và chạy test/build liên quan; cuối cùng báo file đã sửa, cách xử lý, kết quả xác minh và việc nào còn phụ thuộc phần cứng/quyết định của tôi.
