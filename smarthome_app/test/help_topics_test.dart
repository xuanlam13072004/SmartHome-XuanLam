import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/features/profile/presentation/help_topics.dart';

void main() {
  test('Trợ giúp covers every feature of the app (item 20)', () {
    final titles = helpGuides.map((topic) => topic.title).toList();
    for (final topic in [
      'Thêm thiết bị mới',
      'Xếp thiết bị theo phòng',
      'Tạo và chạy kịch bản',
      'Để nhà tự phản ứng: tự động hóa',
      'Mở cửa từ xa bằng mã PIN',
      'Xem camera trực tiếp và xem lại',
      'Chia sẻ thiết bị cho người thân',
      'Trò chuyện với trợ lý Ace',
      'Đăng ký giọng nói',
      'Gói dịch vụ của trợ lý',
      'Giữ tài khoản an toàn',
      'Thông báo và lịch sử',
      'Đổi giao diện sáng / tối',
    ]) {
      expect(titles, contains(topic));
    }
    expect(titles.toSet(), hasLength(titles.length), reason: 'no topic twice');
  });

  test('guides speak to users: no developer words', () {
    for (final topic in [...helpGuides, ...helpFaq]) {
      expect(topic.steps, isNotEmpty, reason: topic.title);
      for (final step in [topic.title, ...topic.steps]) {
        for (final word in ['Simulator', 'Hub', 'Node', 'MAC', 'token', 'JSON', 'API', 'Firebase']) {
          expect(step.contains(word), isFalse, reason: '"$word" in: $step');
        }
      }
    }
  });
}
