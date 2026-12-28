import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'favorites_controller.dart';

/// One heart button. It rebuilds only itself when favorites change, so tapping
/// a heart never rebuilds the surrounding page, list, or PlayerBar.
class TrackFavoriteButton extends StatefulWidget {
  const TrackFavoriteButton({
    super.key,
    required this.favorites,
    required this.trackId,
    required this.title,
    this.iconSize = 20,
    this.compact = false,
    this.focusNode,
    this.onToggle,
  });

  final FavoritesController favorites;
  final String trackId;
  final String title;
  final double iconSize;
  final bool compact;
  final FocusNode? focusNode;

  /// When set, the caller owns the toggle and its error reporting (for example
  /// a page whose row unmounts on the optimistic state change). The button
  /// still reflects [favorites] through its ListenableBuilder.
  final Future<void> Function()? onToggle;

  @override
  State<TrackFavoriteButton> createState() => _TrackFavoriteButtonState();
}

class _TrackFavoriteButtonState extends State<TrackFavoriteButton> {
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _errorSnack;
  bool _errorOpen = false;

  Future<void> _toggle() async {
    final onToggle = widget.onToggle;
    if (onToggle != null) {
      try {
        await onToggle();
      } catch (_) {
        // The owning surface reports user-facing errors; never leak an
        // unhandled async error from a button tap.
      }
      return;
    }
    final error = await widget.favorites.toggle(widget.trackId);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    if (error != null) {
      messenger.hideCurrentSnackBar();
      final controller = messenger.showSnackBar(
        SnackBar(
          content: Semantics(liveRegion: true, child: Text(error)),
          duration: const Duration(seconds: 3),
        ),
      );
      _errorSnack = controller;
      _errorOpen = true;
      unawaited(
        controller.closed.then((_) {
          if (!mounted) return;
          if (identical(_errorSnack, controller)) {
            _errorSnack = null;
            _errorOpen = false;
          }
        }),
      );
    } else if (_errorOpen) {
      // A successful retry must not leave the previous error on screen, but
      // only clear it while our own error snack is still the current one.
      messenger.hideCurrentSnackBar();
      _errorOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.favorites,
      builder: (context, _) {
        final favorite = widget.favorites.isFavorite(widget.trackId);
        final label = favorite ? '取消收藏 ${widget.title}' : '收藏 ${widget.title}';
        return Semantics(
          button: true,
          toggled: favorite,
          label: label,
          onTap: () => unawaited(_toggle()),
          excludeSemantics: true,
          child: IconButton(
            focusNode: widget.focusNode,
            tooltip: favorite ? '取消收藏' : '收藏',
            iconSize: widget.iconSize,
            padding: widget.compact ? const EdgeInsets.all(6) : null,
            constraints: widget.compact
                ? const BoxConstraints.tightFor(width: 34, height: 34)
                : null,
            onPressed: () => unawaited(_toggle()),
            icon: Icon(
              favorite ? Icons.favorite : Icons.favorite_border,
              color: favorite ? const Color(0xFFC43D3D) : null,
            ),
          ),
        );
      },
    );
  }
}
