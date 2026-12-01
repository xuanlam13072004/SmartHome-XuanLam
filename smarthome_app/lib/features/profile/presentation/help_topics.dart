import 'package:flutter/widgets.dart';
import 'package:lucide_icons/lucide_icons.dart';

class HelpTopic {
  const HelpTopic({
    required this.icon,
    required this.title,
    required this.steps,
    this.numbered = true,
  });

  final IconData icon;
  final String title;
  final List<String> steps;
  final bool numbered;
}

const helpGuides = <HelpTopic>[
  HelpTopic(
    icon: LucideIcons.plusCircle,
    title: 'Thêm thiết bị mới',
    steps: [
      'Ở trang Tổng quan, nhấn nút "+ Thêm" để mở màn hình quét mã.',
      'Đưa camera vào tem QR dán trên thiết bị. Nếu không quét được, chọn "Dán mã ghép nối", hoặc "Nhập mã thủ công" với mã thiết bị và mã bảo mật in trên tem.',
      'Đặt tên dễ nhớ, chọn phòng nếu muốn, rồi bấm "Kết nối". Thiết bị xuất hiện trong danh sách sau vài giây khi đã có điện và Wi-Fi.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.home,
    title: 'Xếp thiết bị theo phòng',
    steps: [
      'Mở tab Phòng, nhấn + để tạo phòng, đặt tên và chọn biểu tượng.',
      'Ở thẻ phòng (menu ⋮) hoặc trong phòng, chọn "Chọn thiết bị" để thêm hay bớt thiết bị. Từ trang thiết bị cũng được: menu ⋮ → Chuyển phòng.',
      'Còn thiết bị chưa thuộc phòng nào, ứng dụng gợi ý "Xếp phòng nhanh"; xem lại bất cứ lúc nào ở menu ⋮ → "Gợi ý xếp phòng".',
      'Trong mỗi phòng có Điều khiển nhanh và nhiệt độ, độ ẩm trung bình. Phòng là của riêng bạn: người được chia sẻ thiết bị tự xếp phòng của họ.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.clapperboard,
    title: 'Tạo và chạy kịch bản',
    steps: [
      'Mở tab Kịch bản, nhấn + và đặt tên, ví dụ "Ra khỏi nhà". Nhấn "Thêm bước" để chọn thiết bị và thao tác: khóa cửa, đóng mái, bật tưới…',
      'Từ bước thứ hai, chạm "Không chờ" để đợi trước bước đó (5 giây đến 1 giờ). Kéo tay nắm ở cuối dòng để đổi thứ tự, rồi bấm Lưu.',
      'Nhấn nút chạy trên thẻ kịch bản để chạy và xem từng bước. Kịch bản có thao tác cần bảo vệ (nút hình ổ khóa) sẽ hỏi mật khẩu tài khoản.',
      'Menu ⋮ → Hẹn giờ để kịch bản tự chạy vào giờ và ngày bạn chọn. Nút lịch sử ở trên cùng mở "Lịch sử chạy" với kết quả từng bước.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.zap,
    title: 'Để nhà tự phản ứng: tự động hóa',
    steps: [
      'Mở tab Kịch bản → Tự động, nhấn + hoặc chọn một mục trong "Gợi ý cho bạn".',
      'Khi: điều làm tự động hóa chạy — thiết bị đổi trạng thái (cửa mở, trời mưa…), thiết bị báo sự kiện (nhập sai mã PIN…) hoặc đến giờ.',
      'Nếu (không bắt buộc): trạng thái thiết bị khác, thời tiết ở nhà (cần đặt Vị trí nhà & thời tiết), hoặc chỉ trong một khung giờ.',
      'Thì: chạy một kịch bản, gửi thông báo cho bạn, hoặc cả hai. Kịch bản cần mật khẩu không chạy tự động được.',
      '"Không lặp lại trong" tránh chạy liên tục. Gạt công tắc trên thẻ để tạm tắt một tự động hóa.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.keyRound,
    title: 'Mở cửa từ xa bằng mã PIN',
    steps: [
      'Lần đầu, chủ thiết bị mở trang cửa → "Mã PIN mở cửa" để đặt mã 6 số (cần mật khẩu tài khoản). Đây cũng là mã dùng trên bàn phím cửa.',
      'Nhấn "Mở khóa" rồi nhập mã PIN. Chính cửa kiểm tra mã; ứng dụng và máy chủ không lưu mã của bạn.',
      'Nhập sai 3 lần thì bàn phím và mở từ xa cùng tạm khóa 30 giây. Mở xong, cửa tự khóa lại sau 30 giây nếu không ai mở cửa.',
      'Khóa cửa không cần mã. Kịch bản và tự động hóa không mở cửa được, vì mã phải nhập mỗi lần.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.video,
    title: 'Xem camera trực tiếp và xem lại',
    steps: [
      'Mở thiết bị camera, chọn "Trực tiếp" để xem hình ngay lúc này.',
      'Chọn "Xem lại" để mở thước thời gian: đoạn tô vàng là có bản ghi, đoạn trắng là không có.',
      'Chụm hai ngón hoặc cuộn chuột để phóng to thước (nhỏ nhất 2 phút), kéo để di chuyển, chạm vào đoạn vàng để phát.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.users,
    title: 'Chia sẻ thiết bị cho người thân',
    steps: [
      'Mở thiết bị → menu ⋮ → Chia sẻ thiết bị (hoặc Cá nhân → Chia sẻ thiết bị → chọn thiết bị).',
      'Nhấn "Mời người dùng", nhập email và chọn quyền: Chỉ xem hoặc Điều khiển.',
      'Người được mời đăng nhập bằng email đó, vào Cá nhân → Chia sẻ thiết bị để chấp nhận. Lời mời hết hạn sau 7 ngày.',
      'Chạm vào một người trong danh sách để đổi quyền hoặc xóa quyền truy cập bất cứ lúc nào.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.sparkles,
    title: 'Trò chuyện với trợ lý Ace',
    steps: [
      'Nhấn nút có đôi mắt ở giữa thanh menu. Gõ vào ô "Nhắn cho Ace…", hoặc nhấn micro, nói rồi bấm "Gửi câu nói".',
      'Ace trả lời câu hỏi bất kỳ, cho biết nhà mình có gì cần chú ý, kể lại chuyện đã xảy ra ("hôm qua cửa mở mấy lần?") và thời tiết ở nhà.',
      'Nhờ Ace điều khiển, ví dụ "khóa cửa chính": thao tác cần xác nhận sẽ chờ bạn bấm, mở cửa cần nhập mã PIN của cửa.',
      'Nói "mỗi tối 10 giờ khóa cửa" hay "khi trời mưa thì đóng mái": Ace soạn sẵn kịch bản hoặc tự động hóa, chỉ tạo khi bạn bấm "Lưu".',
      'Nút loa trên thanh bật/tắt tự đọc câu trả lời; "Nghe" đọc lại một tin. Lệnh nói bằng giọng cần đăng ký giọng nói trước.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.fingerprint,
    title: 'Đăng ký giọng nói',
    steps: [
      'Cá nhân → Giọng nói → "Bắt đầu đăng ký", đọc 3 câu ngắn (khoảng 1 phút) ở nơi yên tĩnh.',
      'Từ đó, lệnh nói với Ace làm thay đổi thiết bị chỉ chạy khi đúng giọng bạn. Câu hỏi thì ai nói cũng được trả lời; lệnh gõ chữ vẫn dùng bình thường.',
      '"Thử giọng nói" để kiểm tra. Hay bị từ chối nhầm (bị cảm, đổi điện thoại): dùng "Hiệu chỉnh độ nhạy" hoặc "Thêm mẫu giọng". "Dạy chống giả mạo" giúp từ chối giọng phát lại từ loa.',
      'Bị từ chối 5 lần liền trong thời gian ngắn, lệnh bằng giọng tạm khóa 15 phút và bạn nhận một thông báo bảo mật. "Xóa giọng nói" cần mật khẩu tài khoản.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.crown,
    title: 'Gói dịch vụ của trợ lý',
    steps: [
      'Cá nhân → Gói dịch vụ: xem gói đang dùng và phần trợ lý đã dùng trong tháng. Chỉ trợ lý Ace tính theo gói; điều khiển thiết bị và cảnh báo luôn dùng được.',
      'Chọn "Mua gói", "Nâng cấp" hoặc "Gia hạn", chọn 1 hay 12 tháng rồi "Tiếp tục thanh toán". Cũng có thể nhờ Ace, ví dụ "mình muốn nâng cấp gói".',
      'Quét mã QR bằng ứng dụng ngân hàng, giữ nguyên nội dung chuyển khoản (mã đơn bắt đầu bằng SH). Gói được kích hoạt khi tiền về; đã chuyển mà chưa thấy thì bấm "Tôi đã chuyển khoản".',
      'Mã QR dùng trong 15 phút, tiền đến muộn vẫn được tính. Ứng dụng nhắc trước 3 ngày và 1 ngày khi gói sắp hết.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.shieldCheck,
    title: 'Giữ tài khoản an toàn',
    steps: [
      'Cá nhân → Phiên đăng nhập: xem các máy đang đăng nhập, đăng xuất máy lạ.',
      'Cá nhân → Đổi mật khẩu: các máy khác sẽ bị đăng xuất ngay, máy đang dùng vẫn giữ đăng nhập.',
      'Quyền xóa bản ghi camera, mã PIN, cài đặt an toàn và gỡ thiết bị không bao giờ được chia sẻ.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.bell,
    title: 'Thông báo và lịch sử',
    steps: [
      'Cảnh báo từ thiết bị (khói, khí gas, sai mã PIN, trời mưa…) hiện ngay khi đang mở ứng dụng và được lưu ở Cá nhân → Thông báo.',
      'Cá nhân → Loại thông báo: tắt những loại không cần. Cảnh báo cháy nổ luôn bật.',
      'Cá nhân → Lịch sử hoạt động: xem lại các thao tác bạn đã làm.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.sunMoon,
    title: 'Đổi giao diện sáng / tối',
    steps: [
      'Vào Cá nhân → Cài đặt ứng dụng → Giao diện.',
      'Chọn Sáng, Tối hoặc Theo hệ thống. Lựa chọn được lưu trên máy này.',
    ],
  ),
];

const helpFaq = <HelpTopic>[
  HelpTopic(
    icon: LucideIcons.wifiOff,
    title: 'Thiết bị hiện "Ngoại tuyến"?',
    numbered: false,
    steps: [
      'Kiểm tra thiết bị còn điện và trong vùng phủ Wi-Fi.',
      'Trạng thái tự cập nhật khi thiết bị kết nối lại, thường trong vòng một phút.',
      'Xem mục Trạng thái hệ thống ở đầu trang này để biết máy chủ có đang hoạt động không.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.mailQuestion,
    title: 'Không thấy lời mời chia sẻ?',
    numbered: false,
    steps: [
      'Lời mời gắn với email: hãy đăng nhập đúng email mà chủ thiết bị đã nhập.',
      'Lời mời hết hạn sau 7 ngày hoặc khi chủ thiết bị hủy; khi đó hãy nhờ họ mời lại.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.logIn,
    title: 'Bị đưa về màn hình đăng nhập?',
    numbered: false,
    steps: [
      'Tài khoản đã được đăng xuất khỏi máy này từ một máy khác, hoặc mật khẩu vừa được đổi.',
      'Đăng nhập lại bằng mật khẩu hiện tại. Nếu bạn không làm việc đó, hãy đổi mật khẩu ngay.',
    ],
  ),
  HelpTopic(
    icon: LucideIcons.cameraOff,
    title: 'Không thấy bản ghi camera?',
    numbered: false,
    steps: [
      'Camera chỉ ghi khi có nguồn hình; phút đang ghi xem lại được sau vài giây.',
      'Đổi ngày ở thanh xem lại nếu bản ghi thuộc ngày khác, hoặc nhấn "Bản ghi mới nhất".',
    ],
  ),
];
