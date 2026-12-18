import 'package:flutter_rust_demo/src/rust/api/youtube.dart';
import 'package:flutter_rust_demo/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 在實機/桌面上驗證 Rust bridge 可呼叫（不打網路）。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => await RustLib.init());

  testWidgets('feed URL 與 Atom 解析', (tester) async {
    final url = await feedUrlForChannel(
      channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
      longOnly: true,
    );
    expect(
      url,
      'https://www.youtube.com/feeds/videos.xml'
      '?playlist_id=UULFuHHKbwC0TWjeqxbqdO-N_g',
    );

    final videos = await parseFeed(
      xml: '''
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015"
      xmlns:media="http://search.yahoo.com/mrss/"
      xmlns="http://www.w3.org/2005/Atom">
 <entry>
  <yt:videoId>abcDEF12345</yt:videoId>
  <yt:channelId>UCuHHKbwC0TWjeqxbqdO-N_g</yt:channelId>
  <title>測試影片</title>
  <author><name>PanSci 泛科學</name></author>
  <published>2026-12-17T10:00:00+00:00</published>
  <media:group>
   <media:thumbnail url="https://i.ytimg.com/vi/abcDEF12345/hqdefault.jpg"/>
   <media:description>簡介</media:description>
   <media:community><media:statistics views="42"/></media:community>
  </media:group>
 </entry>
</feed>
''',
    );
    expect(videos, hasLength(1));
    expect(videos.single.title, '測試影片');
    expect(videos.single.viewCount, 42);
  });
}
