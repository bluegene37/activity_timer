// Gene - Dec, 26, 2026: unified cross-mode Share (QR + JSON file + link) and Import bottom sheets
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/file_share_service.dart';
import '../services/launch_action_router.dart';
import '../services/portable_codec.dart';
import '../services/ui_messenger.dart';
import '../theme/app_theme.dart';
import '../utils/qr_encoder.dart';
import 'qr_code_view.dart';

class ShareItemSheet extends StatelessWidget {
  const ShareItemSheet({super.key, required this.item});

  final PortableItem item;

  static Future<void> show(BuildContext context, PortableItem item) {
    final theme = Theme.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ShareItemSheet(item: item),
    );
  }

  String _safeFileName() {
    final slug = item.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final base = slug.isEmpty ? item.kind.name : slug;
    return '${base}_${item.kind.name}.json';
  }

  Future<void> _shareJsonFile() async {
    final jsonText = PortableCodec.encodeSharedItem(item);
    final shared = await FileShareService().shareFile(
      fileName: _safeFileName(),
      content: jsonText,
      subject: '${item.title} (${item.kind.displayName})',
    );
    if (!shared) {
      await Clipboard.setData(ClipboardData(text: jsonText));
      UiMessenger().showMessage(
        '"${item.title}" JSON copied to clipboard.',
        title: 'Copied',
      );
    }
  }

  Future<void> _copyJson() async {
    final jsonText = PortableCodec.encodeSharedItem(item);
    await Clipboard.setData(ClipboardData(text: jsonText));
    UiMessenger().showMessage(
      '"${item.title}" JSON copied to clipboard.',
      title: 'Copied',
    );
  }

  Future<void> _copyDeepLink(String deepLink) async {
    await Clipboard.setData(ClipboardData(text: deepLink));
    UiMessenger().showMessage(
      'Offline share link copied. Paste it into Import on another device.',
      title: 'Link Copied',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppTheme.readableAccent(colorScheme.primary, isDark: isDark);
    final deepLink = PortableCodec.encodeDeepLink(item);
    final qrMatrix = QrEncoder.tryEncode(deepLink);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Share ${item.kind.displayName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        item.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 22),
                  color: colorScheme.onSurfaceVariant,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (qrMatrix != null) ...[
              Center(
                child: QrCodeView(
                  key: const Key('share-item-qr'),
                  matrix: qrMatrix,
                  size: 212,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Scan with a phone camera to import offline',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.separator(isDark: isDark)),
                ),
                child: Text(
                  'This item is too large for a single QR code. Share it as a .json file or copy the JSON below.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              key: const Key('share-item-file-btn'),
              onPressed: _shareJsonFile,
              icon: const Icon(CupertinoIcons.share, size: 18),
              label: const Text('Share .json File'),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: const Key('share-item-copy-json-btn'),
                  onPressed: _copyJson,
                  icon: const Icon(CupertinoIcons.doc_on_doc, size: 16),
                  label: const Text('Copy JSON'),
                ),
                OutlinedButton.icon(
                  key: const Key('share-item-copy-link-btn'),
                  onPressed: () => _copyDeepLink(deepLink),
                  icon: const Icon(CupertinoIcons.link, size: 16),
                  label: const Text('Copy Link'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ImportItemSheet extends StatefulWidget {
  const ImportItemSheet({super.key, this.hintKind});

  final PortableItemKind? hintKind;

  static Future<void> show(BuildContext context, {PortableItemKind? hintKind}) {
    final theme = Theme.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ImportItemSheet(hintKind: hintKind),
    );
  }

  @override
  State<ImportItemSheet> createState() => _ImportItemSheetState();
}

class _ImportItemSheetState extends State<ImportItemSheet> {
  final _textController = TextEditingController();
  String? _errorText;
  bool _busy = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    setState(() {
      _errorText = null;
      _busy = true;
    });
    final raw = await FileShareService().pickJsonFile();
    if (!mounted) return;
    setState(() => _busy = false);
    if (raw == null || raw.trim().isEmpty) return;
    await _decodeAndImport(raw);
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      setState(() => _errorText = 'Clipboard is empty.');
      return;
    }
    _textController.text = text;
    setState(() => _errorText = null);
  }

  Future<void> _decodeAndImport(String raw) async {
    final PortableItem item;
    try {
      item = PortableCodec.decodeSharedItem(raw);
    } on PortableFormatException catch (e) {
      setState(() => _errorText = e.message);
      return;
    }
    setState(() {
      _errorText = null;
      _busy = true;
    });
    await LaunchActionRouter().persistImportedItem(item);
    if (!mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final viewInsets = MediaQuery.of(context).viewInsets;
    final label =
        widget.hintKind != null
            ? 'Import ${widget.hintKind!.displayName}'
            : 'Import Timer or Brew';

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 22),
                  color: colorScheme.onSurfaceVariant,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Import a shared .json file, paste raw JSON, or paste an activitytimer:// share link.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              key: const Key('import-pick-file-btn'),
              onPressed: _busy ? null : _pickFile,
              icon: const Icon(CupertinoIcons.folder, size: 18),
              label: const Text('Choose .json File'),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('import-paste-field'),
              controller: _textController,
              maxLines: 5,
              decoration: InputDecoration(
                hintText: 'Paste JSON or activitytimer://import?d=...',
                border: const OutlineInputBorder(),
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: _busy ? null : _pasteClipboard,
                  icon: const Icon(CupertinoIcons.doc_on_clipboard, size: 16),
                  label: const Text('Paste'),
                ),
                FilledButton(
                  key: const Key('import-submit-btn'),
                  onPressed:
                      _busy
                          ? null
                          : () => _decodeAndImport(_textController.text),
                  child: const Text('Import'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
