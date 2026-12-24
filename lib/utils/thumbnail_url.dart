/// Defense-in-depth validator for YouTube thumbnail URLs before Flutter
/// image widgets issue any network request.
library;

const List<String> _trustedThumbnailHostSuffixes = [
  '.ytimg.com',
  '.ggpht.com',
  '.googleusercontent.com',
];

final RegExp _dnsLabelPattern = RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$');

/// Returns `true` only when [url] is a well-formed `https://` URL without
/// embedded userinfo or non-443 port, pointing to a trusted YouTube image CDN
/// host (`.ytimg.com`, `.ggpht.com`, or `.googleusercontent.com`).
bool isSafeThumbnailUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.codeUnits.any((c) => c <= 0x20 || c == 0x7F)) return false;

  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  if (uri.scheme != 'https') return false;
  if (uri.userInfo.isNotEmpty || uri.authority.contains('@')) return false;
  if (uri.authority.contains('\\')) return false;

  // Also check raw authority slice because Uri.tryParse strips empty userinfo
  // such as `https://@i.ytimg.com/...`.
  final schemeSep = trimmed.indexOf('://');
  if (schemeSep == -1) return false;
  final afterScheme = trimmed.substring(schemeSep + 3);
  final authEnd = afterScheme.indexOf(RegExp(r'[/?#]'));
  final rawAuthority =
      authEnd == -1 ? afterScheme : afterScheme.substring(0, authEnd);
  if (rawAuthority.contains('@') || rawAuthority.contains('\\')) return false;

  if (uri.hasPort && uri.port != 443) return false;

  final host = uri.host.toLowerCase();
  if (host.isEmpty) return false;

  return _isTrustedThumbnailHost(host);
}

bool _isTrustedThumbnailHost(String host) {
  final matchesSuffix = _trustedThumbnailHostSuffixes.any(host.endsWith);
  if (!matchesSuffix) return false;
  final labels = host.split('.');
  return labels.length >= 3 && labels.every(_dnsLabelPattern.hasMatch);
}
