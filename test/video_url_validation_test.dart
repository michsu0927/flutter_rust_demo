import 'package:flutter_rust_demo/view/video_list_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseValidYouTubeWatchUri', () {
    test('accepts standard YouTube watch URLs with valid 11-character video IDs', () {
      final validUrls = [
        'https://www.youtube.com/watch?v=abcDEF12345',
        'https://www.youtube.com/watch?v=aB_12-34_xy',
      ];
      for (final url in validUrls) {
        final uri = parseValidYouTubeWatchUri(url);
        expect(uri, isNotNull, reason: 'Expected valid URL: $url');
        expect(uri.toString(), url);
      }
    });

    test('rejects injected parameters, fragments, wrong origins, and malformed IDs', () {
      final invalidUrls = [
        '',
        'not a url',
        'http://www.youtube.com/watch?v=abcDEF12345',
        'javascript:alert(1)',
        'https://youtube.com/watch?v=abcDEF12345',
        'https://evil.com/watch?v=abcDEF12345',
        'https://user@www.youtube.com/watch?v=abcDEF12345',
        'https://www.youtube.com:8443/watch?v=abcDEF12345',
        'https://www.youtube.com/embed/abcDEF12345',
        'https://www.youtube.com/watch/extra?v=abcDEF12345',
        'https://www.youtube.com/watch?v=abcDEF12345&extra=marker',
        'https://www.youtube.com/watch?v=abcDEF12345&extra=marker#frag',
        'https://www.youtube.com/watch?v=abcDEF12345#frag',
        'https://www.youtube.com/watch?v=abcDEF12345#',
        'https://www.youtube.com/watch?v=abcDEF12345&v=xyzXYZ98765',
        'https://www.youtube.com/watch?v=abcDEF12345&',
        'https://www.youtube.com/watch',
        'https://www.youtube.com/watch?v=short12345',
        'https://www.youtube.com/watch?v=tooLong12345',
        'https://www.youtube.com/watch?v=abcDE/12345',
        'https://www.youtube.com/watch?v=abcDE%2012345',
      ];
      for (final url in invalidUrls) {
        expect(
          parseValidYouTubeWatchUri(url),
          isNull,
          reason: 'Expected invalid URL to be rejected: $url',
        );
      }
    });
  });
}
