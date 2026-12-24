import 'package:material_ui/material_ui.dart';

import 'accessible_media.dart';

/// 具備無障礙語意標籤與即時區域（live region）的載入指示器。
///
/// 強制要求非空的 [label]，確保螢幕閱讀器能朗讀進度用途（WCAG 2.2 SC 4.1.2）。
/// 獨立呈現的載入指示器預設啟用 [liveRegion]（WCAG 2.2 SC 4.1.3）；
/// 若嵌入按鈕或其他互動元件內部，請將 [liveRegion] 設為 `false` 並搭配
/// 獨立的 [LiveStatusRegion] 播報狀態。
class AccessibleLoadingIndicator extends StatelessWidget {
  const AccessibleLoadingIndicator({
    super.key,
    required this.label,
    this.liveRegion = true,
    this.strokeWidth,
    this.size,
  }) : assert(
         label != '',
         'AccessibleLoadingIndicator requires a non-empty label.',
       );

  /// 給輔助科技朗讀的載入狀態描述（不可為空字串）。
  final String label;

  /// 是否將指示器包在 `Semantics(liveRegion: true)` 中。
  final bool liveRegion;

  /// 傳給 [CircularProgressIndicator.strokeWidth] 的線條寬度。
  final double? strokeWidth;

  /// 可選的正方形尺寸；未指定時維持 [CircularProgressIndicator] 預設大小。
  final double? size;

  @override
  Widget build(BuildContext context) {
    final indicator = CircularProgressIndicator(
      strokeWidth: strokeWidth,
      semanticsLabel: label,
    );
    final sized = size == null
        ? indicator
        : SizedBox.square(dimension: size, child: indicator);
    if (!liveRegion) {
      return sized;
    }
    return Semantics(liveRegion: true, child: sized);
  }
}

/// 將簡短狀態文字包在 `Semantics(liveRegion: true, container: true)` 中，
/// 讓螢幕閱讀器在不移動焦點的情況下主動播報狀態更新（WCAG 2.2 SC 4.1.3）。
///
/// 僅應放入簡短的結果摘要、空狀態或錯誤訊息，勿將按鈕或清單項目包入其中。
class LiveStatusRegion extends StatelessWidget {
  const LiveStatusRegion({
    super.key,
    required this.message,
    this.style,
    this.textAlign,
  }) : assert(message != '', 'LiveStatusRegion requires a non-empty message.');

  /// 要顯示並透過 live region 播報的狀態文字（不可為空字串）。
  final String message;

  /// 可選的文字樣式。
  final TextStyle? style;

  /// 可選的文字對齊方式。
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Text(message, style: style, textAlign: textAlign),
    );
  }
}

/// 共用的無障礙錯誤檢視元件。
///
/// 僅將錯誤訊息放入 [LiveStatusRegion]，重試按鈕保留於 live region 外部，
/// 避免互動元件在狀態更新時造成重複或冗長的語音播報。
class AccessibleErrorView extends StatelessWidget {
  const AccessibleErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.retryLabel = '重試',
  }) : assert(
         message != '',
         'AccessibleErrorView requires a non-empty message.',
       ),
       assert(
         retryLabel != '',
         'AccessibleErrorView requires a non-empty retryLabel.',
       );

  /// 錯誤訊息文字（不可為空字串）。
  final String message;

  /// 點擊重試按鈕時的回呼。
  final VoidCallback onRetry;

  /// 重試按鈕文字，預設為「重試」。
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DecorativeIcon(Icons.cloud_off_outlined, size: 48),
            const SizedBox(height: 12),
            LiveStatusRegion(message: message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}
