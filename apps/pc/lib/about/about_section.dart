import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/about/legal_documents.dart';
import 'package:personal_music_pc/app_info.dart';
import 'package:personal_music_pc/update/external_opener.dart';
import 'package:pm_update/pm_update.dart';

const Color _cardBorder = Color(0xFFD7E2DC);
const Color _mutedText = Color(0xFF71807A);

/// Settings → About group: app identity, repository link, update card and the
/// four offline declarations. It is a section inside Settings (no new
/// top-level navigation) and never initiates network requests or opens URLs by
/// itself; every action requires a user click.
class AboutSection extends StatefulWidget {
  const AboutSection({
    super.key,
    this.updateController,
    this.appInfo = AppInfo.current,
    this.openUrl,
    this.clock,
  });

  /// Update core controller; null means update checking is not wired in this
  /// build/test (the card explains that updates are unavailable).
  final UpdateController? updateController;

  /// Build-time app identity (injectable for tests).
  final AppInfo appInfo;

  /// Injectable external opener; production defaults to the Windows shell
  /// handler. Only fixed allowlisted URLs are ever passed to it.
  final ExternalUrlOpener? openUrl;

  /// Injectable clock for the manual cooldown display.
  final UpdateClock? clock;

  @override
  State<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<AboutSection> {
  final FocusNode _repositoryFocus = FocusNode(debugLabel: 'about-repository');
  final Map<String, FocusNode> _legalFocus = <String, FocusNode>{
    for (final document in legalDocuments)
      document.id: FocusNode(debugLabel: 'legal-${document.id}'),
  };

  @override
  void dispose() {
    _repositoryFocus.dispose();
    for (final node in _legalFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _openLegal(LegalDocument document) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => LegalDocumentPage(
          document: document,
          relatedDocument: document.id == licensesDocument.id
              ? thirdPartyNoticesDocument
              : null,
        ),
      ),
    );
    if (!mounted) return;
    // Focus returns to the triggering row after Esc/close.
    final node = _legalFocus[document.id];
    if (node != null && node.context != null) node.requestFocus();
  }

  Widget _card({required Key key, required Widget child}) {
    return Container(
      key: key,
      decoration: BoxDecoration(
        border: Border.all(color: _cardBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }

  Widget _buildAppCard(BuildContext context) {
    final appInfo = widget.appInfo;
    final theme = Theme.of(context);
    return _card(
      key: const Key('about-app-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.info_outline, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'personal-music',
                  key: const Key('about-app-name'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (appInfo.isDevBuild)
                Container(
                  key: const Key('about-dev-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    '开发构建',
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFF8A5A00),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '版本 ${appInfo.versionLabel}${appInfo.isDevBuild ? '（开发构建）' : ''}',
            key: const Key('about-version'),
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            '构建 ${appInfo.build} · ${AppInfo.platformLabel}',
            key: const Key('about-build-platform'),
            style: const TextStyle(fontSize: 13, color: _mutedText),
          ),
          const SizedBox(height: 8),
          const Text(
            '本地优先的 Windows 音乐播放器。不设账号、无云同步、无遥测。',
            style: TextStyle(fontSize: 12, color: _mutedText),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('about-open-repository'),
              focusNode: _repositoryFocus,
              onPressed: () => unawaited(
                _openTrustedUrl(
                  context,
                  widget.openUrl,
                  Uri.parse(AppInfo.repositoryUrl),
                ),
              ),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('源代码仓库（GitHub）'),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            AppInfo.repositoryUrl,
            key: Key('about-repository-url'),
            style: TextStyle(fontSize: 11, color: _mutedText),
          ),
        ],
      ),
    );
  }

  Widget _buildLegalCard(BuildContext context) {
    final theme = Theme.of(context);
    return _card(
      key: const Key('about-legal-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.description_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '声明与许可',
                  key: const Key('about-legal-title'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '以下文档全部离线内置，长文可滚动阅读；按 Esc 或关闭按钮返回。',
            style: TextStyle(fontSize: 12, color: _mutedText),
          ),
          const SizedBox(height: 8),
          for (final document in legalDocuments) ...<Widget>[
            OutlinedButton(
              key: Key('legal-open-${document.id}'),
              focusNode: _legalFocus[document.id],
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              onPressed: () => unawaited(_openLegal(document)),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(document.title),
                        const SizedBox(height: 2),
                        Text(
                          document.description,
                          style: const TextStyle(
                            fontSize: 11,
                            color: _mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('about-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '关于',
          key: const Key('about-title'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        _buildAppCard(context),
        const SizedBox(height: 12),
        _UpdateCard(
          controller: widget.updateController,
          appInfo: widget.appInfo,
          openUrl: widget.openUrl,
          clock: widget.clock,
        ),
        const SizedBox(height: 12),
        _buildLegalCard(context),
      ],
    );
  }
}

Future<void> _openTrustedUrl(
  BuildContext context,
  ExternalUrlOpener? opener,
  Uri url,
) async {
  // Defense in depth: never hand anything but the two fixed allowlisted URLs
  // to the browser, regardless of what the caller passes.
  if (!isAllowedExternalUrl(url)) return;
  final open = opener ?? openExternalUrl;
  bool opened;
  try {
    opened = await open(url);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('无法打开系统浏览器，请稍后重试。')));
  }
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _formatLocal(DateTime utc) {
  final local = utc.toLocal();
  return '${local.year}-${_twoDigits(local.month)}-${_twoDigits(local.day)} '
      '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
}

String _failedDetail(UpdateReason reason) {
  switch (reason) {
    case UpdateReason.none:
      return '检查更新失败，请稍后重试。';
    case UpdateReason.notFound:
      return 'GitHub 上还没有正式发布（404）。';
    case UpdateReason.draftRelease:
    case UpdateReason.prereleaseRelease:
      return '最新发布不是正式稳定版。';
    case UpdateReason.invalidTag:
      return 'GitHub 返回的发布标签无效（需要 vMAJOR.MINOR.PATCH）。';
    case UpdateReason.assetMissing:
    case UpdateReason.assetDuplicate:
      return '发布资产不满足当前平台要求。';
    case UpdateReason.rateLimited:
      return 'GitHub 限制了请求（403/429）。';
    case UpdateReason.timeout:
      return '连接 GitHub 超时（约 8 秒），请检查网络后重试。';
    case UpdateReason.networkError:
      return '无法连接 GitHub，请检查网络后重试。';
    case UpdateReason.serverError:
      return 'GitHub 服务暂时不可用（5xx），请稍后重试。';
    case UpdateReason.unexpectedHttpStatus:
      return 'GitHub 返回了非预期响应，请稍后重试。';
    case UpdateReason.invalidJson:
      return '更新响应不是有效的发布数据，请稍后重试。';
    case UpdateReason.invalidLocalVersion:
      return '当前版本号无法解析，无法比较版本。';
    case UpdateReason.internalError:
      return '检查更新时发生内部错误，请稍后重试。';
  }
}

class _StatusView {
  const _StatusView({
    required this.title,
    required this.detail,
    this.notes,
    this.releaseName,
    this.downloadAction = false,
    this.releasesAction = false,
  });

  final String title;
  final String detail;
  final String? notes;
  final String? releaseName;
  final bool downloadAction;
  final bool releasesAction;
}

_StatusView _statusView(UpdateState state, AppInfo appInfo) {
  final release = state.release;
  switch (state.status) {
    case UpdateStatus.notChecked:
      return const _StatusView(
        title: '尚未检查',
        detail: '启动稳定运行约 15 秒后会自动检查一次，也可以现在手动检查。',
      );
    case UpdateStatus.autoCheckDisabled:
      if (state.isDevBuild) {
        return const _StatusView(
          title: '开发构建',
          detail: '开发构建不会自动检查或提醒更新，仍可手动检查。',
        );
      }
      return const _StatusView(
        title: '自动检查已关闭',
        detail: '仍可手动检查更新；可在上方重新开启自动检查。',
      );
    case UpdateStatus.checking:
      return const _StatusView(title: '正在检查更新…', detail: '检查在后台进行，不影响播放与本地使用。');
    case UpdateStatus.upToDate:
      return _StatusView(
        title: '已是最新版本',
        detail: '当前版本 ${appInfo.versionLabel} 已是最新稳定版。',
      );
    case UpdateStatus.updateAvailable:
      final version = release?.versionText ?? '';
      final notes = release?.notes.trim() ?? '';
      return _StatusView(
        title: '发现新版本 v$version',
        detail:
            '新版本已在 GitHub 发布。点击“前往 GitHub 下载”打开固定的 '
            'Releases 页面；应用不会自动下载或安装。',
        releaseName: release?.releaseName,
        notes: notes.isEmpty ? null : notes,
        downloadAction: true,
      );
    case UpdateStatus.currentNewer:
      return _StatusView(
        title: '当前版本较新',
        detail: '未发现比当前版本 ${appInfo.versionLabel} 更新的稳定发布，不会提示降级。',
      );
    case UpdateStatus.noRelease:
      return const _StatusView(
        title: '暂无正式发布',
        detail: 'GitHub 上还没有已发布的正式版本，可稍后重试或打开 Releases 页面查看。',
        releasesAction: true,
      );
    case UpdateStatus.noAsset:
      final version = release?.versionText;
      return _StatusView(
        title: '本平台暂无安装包',
        detail: version == null
            ? '新版本暂未提供 ${AppInfo.platformLabel} 安装包；不会提示下载或更新。'
            : '新版本 v$version 暂未提供 ${AppInfo.platformLabel} 安装包；不会提示下载或更新。',
        releasesAction: true,
      );
    case UpdateStatus.failed:
      return _StatusView(
        title: '上次检查失败',
        detail: _failedDetail(state.reason),
        releasesAction: true,
      );
    case UpdateStatus.rateLimited:
      final until = state.rateLimitedUntil;
      final pause = until == null ? '' : '至 ${_formatLocal(until)}';
      return _StatusView(
        title: '被 GitHub 限流',
        detail:
            'GitHub 返回 403/429（请求受限）：自动检查已暂停$pause'
            '（按 Retry-After / x-ratelimit-reset，缺省 60 秒）；'
            '手动检查在约 30 秒冷却后仍可重试。',
        releasesAction: true,
      );
  }
}

class _UpdateCard extends StatefulWidget {
  const _UpdateCard({
    required this.controller,
    required this.appInfo,
    this.openUrl,
    this.clock,
  });

  final UpdateController? controller;
  final AppInfo appInfo;
  final ExternalUrlOpener? openUrl;
  final UpdateClock? clock;

  @override
  State<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<_UpdateCard> {
  bool _manualBusy = false;
  DateTime? _cooldownUntil;
  Timer? _cooldownTimer;
  _UpdateControllerListenable? _listenable;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _bindController();
  }

  @override
  void didUpdateWidget(covariant _UpdateCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _listenable?.dispose();
      _listenable = null;
      _bindController();
    }
  }

  void _bindController() {
    final controller = widget.controller;
    if (controller != null) {
      _listenable = _UpdateControllerListenable(controller);
    }
  }

  Duration _cooldownRemaining() {
    final until = _cooldownUntil;
    if (until == null) return Duration.zero;
    final remaining = until.difference(_now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _listenable?.dispose();
    super.dispose();
  }

  void _startCooldownTicker() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    if (_cooldownRemaining() <= Duration.zero) return;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        _cooldownTimer?.cancel();
        return;
      }
      if (_cooldownRemaining() <= Duration.zero) {
        _cooldownTimer?.cancel();
        _cooldownTimer = null;
        setState(() => _cooldownUntil = null);
      } else {
        setState(() {});
      }
    });
  }

  Future<void> _runManualCheck() async {
    final controller = widget.controller;
    if (controller == null || _manualBusy) return;
    final startedAt = _now();
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    setState(() {
      _manualBusy = true;
      _cooldownUntil = null;
    });
    try {
      final result = await controller.checkNow();
      if (!mounted) return;
      final current = _now();
      DateTime? until;
      if (result.skippedReason == CheckSkipReason.cooldown) {
        final remaining = result.cooldownRemaining ?? Duration.zero;
        if (remaining > Duration.zero) until = current.add(remaining);
      } else if (result.requestSent) {
        // The core's manual cooldown starts when the request starts and lasts
        // about 30 seconds. Reflect it locally so the button is disabled and
        // the remaining wait is visible; the core remains authoritative.
        final deadline = startedAt.add(UpdatePolicy.manualCooldown);
        if (current.isBefore(deadline)) until = deadline;
      }
      setState(() {
        _manualBusy = false;
        _cooldownUntil = until;
      });
      _startCooldownTicker();
    } catch (_) {
      if (mounted) {
        setState(() => _manualBusy = false);
      }
    }
  }

  Widget _card({required Key key, required Widget child}) {
    return Container(
      key: key,
      decoration: BoxDecoration(
        border: Border.all(color: _cardBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }

  Widget _buildDisabledCard(BuildContext context) {
    return _card(
      key: const Key('about-update-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.system_update_alt, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '更新检查',
                  key: const Key('update-card-title'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '更新检查未启用：此构建没有接入更新检查，仍可在设置 → 关于查看声明与许可。',
            key: Key('update-disabled-notice'),
            style: TextStyle(fontSize: 12, color: _mutedText),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveCard(BuildContext context, UpdateController controller) {
    final state = controller.state;
    final theme = Theme.of(context);
    final isDev = state.isDevBuild;
    final busy = state.checking || _manualBusy;
    final remaining = _cooldownRemaining();
    final locked = busy || remaining > Duration.zero;
    final view = _statusView(state, widget.appInfo);
    final lastChecked = state.lastCheckedAt == null
        ? '上次检查：尚未检查'
        : '上次检查：${_formatLocal(state.lastCheckedAt!)}';
    final cooldownSeconds = math.max(
      1,
      (remaining.inMilliseconds / 1000).ceil(),
    );
    return _card(
      key: const Key('about-update-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.system_update_alt, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '更新检查',
                  key: const Key('update-card-title'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (isDev)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    '开发构建',
                    key: Key('update-dev-badge'),
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFF8A5A00),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isDev
                ? '开发构建不会自动检查或提醒更新；仍可手动检查。'
                : '通过 HTTPS 访问固定 GitHub Releases API；发现新版本只提示，不自动下载或安装。',
            key: const Key('update-card-description'),
            style: const TextStyle(fontSize: 12, color: _mutedText),
          ),
          const SizedBox(height: 4),
          Text(
            '当前 ${widget.appInfo.versionLabel} · 构建 ${widget.appInfo.build}'
            ' · ${AppInfo.platformLabel}',
            key: const Key('update-current-version'),
            style: const TextStyle(fontSize: 11, color: _mutedText),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              const Expanded(
                child: Text('启动后自动检查更新', style: TextStyle(fontSize: 13)),
              ),
              MergeSemantics(
                child: Semantics(
                  label: '启动后自动检查更新',
                  child: Switch(
                    key: const Key('update-auto-switch'),
                    value: state.autoCheckEnabled,
                    onChanged: isDev
                        ? null
                        : (value) =>
                              unawaited(controller.setAutoCheckEnabled(value)),
                  ),
                ),
              ),
            ],
          ),
          const Text(
            '自动检查：启动后约 15 秒一次，至少间隔 24 小时；手动检查约 30 秒冷却。',
            style: TextStyle(fontSize: 11, color: _mutedText),
          ),
          if (!isDev && !state.autoCheckEnabled)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                '自动检查已关闭（仍可手动检查）',
                key: Key('update-auto-off-note'),
                style: TextStyle(fontSize: 11, color: _mutedText),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            lastChecked,
            key: const Key('update-last-checked'),
            style: const TextStyle(fontSize: 12, color: _mutedText),
          ),
          if (state.lastAutoCheckFailed) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '上次自动检查未成功',
              key: const Key('update-auto-failed'),
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            view.title,
            key: const Key('update-status'),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 2),
          Text(
            view.detail,
            key: const Key('update-status-detail'),
            style: const TextStyle(fontSize: 12, color: _mutedText),
          ),
          if (view.releaseName != null &&
              view.releaseName!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              view.releaseName!,
              key: const Key('update-release-name'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
          if (view.notes != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              view.notes!,
              key: const Key('update-release-notes'),
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              OutlinedButton(
                key: const Key('update-check-now'),
                onPressed: locked ? null : () => unawaited(_runManualCheck()),
                child: Text(busy ? '检查中…' : '检查更新'),
              ),
              if (view.downloadAction)
                FilledButton(
                  key: const Key('update-download'),
                  onPressed: () => unawaited(
                    _openTrustedUrl(
                      context,
                      widget.openUrl,
                      Uri.parse(UpdatePolicy.releasesPageUrl),
                    ),
                  ),
                  child: const Text('前往 GitHub 下载'),
                ),
              if (view.releasesAction)
                OutlinedButton(
                  key: const Key('update-open-releases'),
                  onPressed: () => unawaited(
                    _openTrustedUrl(
                      context,
                      widget.openUrl,
                      Uri.parse(UpdatePolicy.releasesPageUrl),
                    ),
                  ),
                  child: const Text('打开 Releases'),
                ),
            ],
          ),
          if (!busy && remaining > Duration.zero) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              '请稍候 $cooldownSeconds 秒后再试',
              key: const Key('update-cooldown-hint'),
              style: const TextStyle(fontSize: 12, color: Color(0xFF8A5A00)),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final listenable = _listenable;
    if (controller == null || listenable == null) {
      return _buildDisabledCard(context);
    }
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) => _buildActiveCard(context, controller),
    );
  }
}

/// Bridges the pure-Dart [UpdateController] listener API to [Listenable] so
/// the update card can refresh locally without rebuilding all of Settings.
class _UpdateControllerListenable extends ChangeNotifier {
  _UpdateControllerListenable(this._controller) {
    _controller.addListener(_onChanged);
  }

  final UpdateController _controller;

  void _onChanged() => notifyListeners();

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    super.dispose();
  }
}
