import 'package:material_ui/material_ui.dart';

/// Purely decorative icon hidden from the semantics tree (WCAG 2.2 SC 1.1.1 / F38).
class DecorativeIcon extends StatelessWidget {
  const DecorativeIcon(this.icon, {super.key, this.size, this.color});

  final IconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Icon(icon, size: size, color: color),
    );
  }
}

/// Redundant network image whose meaning is already conveyed by adjacent text.
///
/// Sets `excludeFromSemantics: true` on [Image.network] and wraps the fallback
/// icon in [DecorativeIcon] so neither the image nor the error placeholder
/// produces an unlabeled semantics node.
class DecorativeNetworkImage extends StatelessWidget {
  const DecorativeNetworkImage({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    this.fit = BoxFit.cover,
    required this.fallbackIcon,
  });

  final String url;
  final double width;
  final double height;
  final BoxFit fit;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    return Image.network(
      url,
      width: width,
      height: height,
      fit: fit,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => SizedBox(
        width: width,
        height: height,
        child: DecorativeIcon(fallbackIcon),
      ),
    );
  }
}

/// Redundant avatar hidden from the semantics tree when adjacent text already
/// identifies the entity.
class DecorativeAvatar extends StatelessWidget {
  const DecorativeAvatar({
    super.key,
    required this.imageUrl,
    required this.fallbackIcon,
  });

  final String imageUrl;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CircleAvatar(
        backgroundImage: imageUrl.isEmpty ? null : NetworkImage(imageUrl),
        onBackgroundImageError: imageUrl.isEmpty ? null : (_, _) {},
        child: imageUrl.isEmpty ? Icon(fallbackIcon) : null,
      ),
    );
  }
}
