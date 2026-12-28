import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey, rootBundle;
import 'package:material_ui/material_ui.dart';

/// Root directory of the offline legal copies inside the PC app bundle.
const String legalAssetDirectory = 'assets/legal';

/// One offline legal/declaration document copied from `docs/release`.
class LegalDocument {
  const LegalDocument({
    required this.id,
    required this.title,
    required this.description,
    required this.fileName,
  });

  /// Stable identifier used in widget keys (`legal-open-<id>`, `legal-page-<id>`).
  final String id;

  /// User-visible title (same as the source document heading).
  final String title;

  /// One-line summary shown in the About list.
  final String description;

  /// File name inside [legalAssetDirectory].
  final String fileName;

  /// Full Flutter asset key.
  String get assetPath => '$legalAssetDirectory/$fileName';
}

/// 学习声明
const LegalDocument learningDocument = LegalDocument(
  id: 'learning',
  title: '学习声明',
  description: '开发目的说明；不构成许可证的附加限制',
  fileName: 'learning.md',
);

/// 免责声明
const LegalDocument disclaimerDocument = LegalDocument(
  id: 'disclaimer',
  title: '免责声明',
  description: '按现状提供、数据备份、内容授权与听力安全',
  fileName: 'disclaimer.md',
);

/// 隐私说明
const LegalDocument privacyDocument = LegalDocument(
  id: 'privacy',
  title: '隐私说明',
  description: 'V1 的外部接触点、更新检查发送内容与本地存储',
  fileName: 'privacy.md',
);

/// 开源许可与第三方声明（页面内可继续打开完整 THIRD_PARTY_NOTICES）。
const LegalDocument licensesDocument = LegalDocument(
  id: 'licenses',
  title: '开源许可与第三方声明',
  description: 'MIT 许可、第三方组件、SBOM 与 FFmpeg LGPL 材料',
  fileName: 'licenses.md',
);

/// Full generated third-party notices (offline copy).
const LegalDocument thirdPartyNoticesDocument = LegalDocument(
  id: 'third-party',
  title: '第三方组件与开源许可证声明',
  description: 'THIRD_PARTY_NOTICES.md 完整离线副本',
  fileName: 'THIRD_PARTY_NOTICES.md',
);

/// The four entries shown in Settings → About, in PRD order.
const List<LegalDocument> legalDocuments = <LegalDocument>[
  learningDocument,
  disclaimerDocument,
  privacyDocument,
  licensesDocument,
];

/// Full-screen, scrollable offline document reader.
///
/// Opened as a full-screen route from Settings → About. The close button, Esc
/// and the system back gesture all pop the route; callers restore focus to the
/// trigger after the returned Future completes. The licenses page additionally
/// opens the complete THIRD_PARTY_NOTICES document offline.
class LegalDocumentPage extends StatefulWidget {
  const LegalDocumentPage({
    super.key,
    required this.document,
    this.relatedDocument,
  });

  /// Document to render.
  final LegalDocument document;

  /// Optional document reachable from a button inside this page (licenses →
  /// THIRD_PARTY_NOTICES.md).
  final LegalDocument? relatedDocument;

  @override
  State<LegalDocumentPage> createState() => _LegalDocumentPageState();
}

class _LegalDocumentPageState extends State<LegalDocumentPage> {
  final FocusNode _closeFocus = FocusNode(debugLabel: 'legal-close');
  final FocusNode _relatedFocus = FocusNode(debugLabel: 'legal-related');
  late final Future<String> _content;

  @override
  void initState() {
    super.initState();
    // Read the bundled copy (never the network, never docs/release paths).
    _content = rootBundle.loadString(widget.document.assetPath);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _closeFocus.context != null) _closeFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _closeFocus.dispose();
    _relatedFocus.dispose();
    super.dispose();
  }

  Future<void> _openRelated() async {
    final related = widget.relatedDocument;
    if (related == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => LegalDocumentPage(document: related),
      ),
    );
    if (!mounted) return;
    if (_relatedFocus.context != null) _relatedFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final document = widget.document;
    final related = widget.relatedDocument;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          key: Key('legal-page-${document.id}'),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        key: Key('legal-close-${document.id}'),
                        focusNode: _closeFocus,
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          document.title,
                          key: Key('legal-title-${document.id}'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: FutureBuilder<String>(
                    future: _content,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              '无法读取内置文档，请重新安装应用后再试。',
                              key: Key('legal-error-${document.id}'),
                            ),
                          ),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return SelectionArea(
                        child: SingleChildScrollView(
                          key: Key('legal-scroll-${document.id}'),
                          padding: const EdgeInsets.fromLTRB(28, 20, 28, 32),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Text(
                                snapshot.data!,
                                key: Key('legal-content-${document.id}'),
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.6,
                                ),
                              ),
                              if (related != null) ...<Widget>[
                                const SizedBox(height: 20),
                                OutlinedButton.icon(
                                  key: Key('legal-open-${related.id}'),
                                  focusNode: _relatedFocus,
                                  onPressed: () => unawaited(_openRelated()),
                                  icon: const Icon(
                                    Icons.description_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    '查看完整第三方组件声明（THIRD_PARTY_NOTICES.md）',
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
