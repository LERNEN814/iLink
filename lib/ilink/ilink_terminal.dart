import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';
import 'package:prism_ui/icons/icons.dart' as icons;
import 'package:prism_ui/prism_ui.dart' as p;

/// Full-height shell console: commands run as root on the router through the
/// privileged helper.
class ILinkTerminalPage extends StatefulWidget {
  const ILinkTerminalPage({super.key, required this.service});

  final SystemInfoService service;

  @override
  State<ILinkTerminalPage> createState() => _ILinkTerminalPageState();
}

class _ILinkTerminalPageState extends State<ILinkTerminalPage> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final List<({String command, String output, bool failed})> _history = [];
  bool _truncated = false;
  bool _running = false;

  static const _quickCommands = [
    'uptime',
    'df -h',
    'free -m',
    'logread | tail -n 30',
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run([String? preset]) async {
    final command = (preset ?? _controller.text).trim();
    if (command.isEmpty || _running) return;
    setState(() => _running = true);
    if (preset == null) _controller.clear();
    try {
      final result = await widget.service.exec(command);
      if (!mounted) return;
      setState(() {
        _truncated = result.truncated;
        _history.add((
          command: command,
          output: result.output,
          failed: result.code != 0,
        ));
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _truncated = false;
        _history.add((
          command: command,
          output: error.toString(),
          failed: true,
        ));
      });
    } finally {
      if (mounted) {
        setState(() => _running = false);
        _scrollToEnd();
      }
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _copyAll() {
    if (_history.isEmpty) return;
    final buf = StringBuffer();
    for (final entry in _history) {
      buf.writeln('\$ ${entry.command}');
      buf.writeln(entry.output.isEmpty ? '(无输出)' : entry.output);
      buf.writeln();
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    showILinkToast(context, '已复制全部终端输出', isSuccess: true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12,
      height: 1.45,
      color: scheme.onSurface,
    );
    return ILinkPage(
      title: '终端',
      scroll: false,
      action: _history.isEmpty
          ? null
          : p.AppBarActionButton(
              data: p.IconButtonData(
                glyph: ILinkGlyphs.copy,
                tooltip: '复制全部输出',
                onPressed: _copyAll,
              ),
            ),
      children: [
        ILinkCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            '命令以 root 身份在路由器上执行（30 秒超时，输出截断 64 KB）。请仅运行可控命令。',
            style: p.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _quickCommands.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final cmd = _quickCommands[index];
              return p.Chip(
                label: cmd,
                selected: false,
                onPressed: _running ? null : () => _run(cmd),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ILinkCard(
            padding: const EdgeInsets.all(14),
            child: _history.isEmpty
                ? const ILinkEmpty('还没有执行过命令', glyph: ILinkGlyphs.terminal)
                : ListView.builder(
                    controller: _scroll,
                    itemCount: _history.length,
                    itemBuilder: (context, index) {
                      final entry = _history[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '\$ ${entry.command}',
                              style: mono.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            p.SelectionArea(
                              child: Text(
                                entry.output.isEmpty ? '(无输出)' : entry.output,
                                style: mono.copyWith(
                                  color: entry.failed ? scheme.error : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
        if (_truncated)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '输出超过 64 KB，只显示前面部分',
              style: p.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ILinkGlassSurface(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: p.TextField(
                  controller: _controller,
                  decoration: const p.InputDecoration(hintText: '输入 shell 命令…'),
                  onSubmitted: (_) => _run(),
                  autocorrect: false,
                  enableSuggestions: false,
                ),
              ),
              const SizedBox(width: 8),
              p.FilledButton(
                onPressed: _running ? null : () => _run(),
                child: Text(_running ? '执行中' : '执行'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Entry point shown in the tools list.
class ILinkTerminalTile extends StatelessWidget {
  const ILinkTerminalTile({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    return ILinkSpringPress(
      onTap: onTap,
      child: ILinkCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        radius: 20,
        child: Row(
          children: [
            icons.GlyphIcon(
              ILinkGlyphs.terminal,
              size: 20,
              color: scheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '终端',
                    style: p.AppTextStyle.subheadline.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '以 root 运行路由器命令',
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            icons.GlyphIcon(
              ILinkGlyphs.chevronForward,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> confirmTerminal(BuildContext context) async {
  final confirmed = await p.showFloatingDialog<bool>(
    context: context,
    child: p.AlertDialog(
      title: '打开终端？',
      destructive: true,
      actions: [
        p.TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        p.TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('继续'),
        ),
      ],
      child: const Text(
        '终端里的命令以 root 执行，可以修改或删除路由器上的任何文件。'
        '只运行你理解的命令。',
      ),
    ),
  );
  return confirmed == true;
}
