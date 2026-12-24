import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/note.dart';
import '../screens/image_preview_screen.dart';
import 'note_skins.dart';

class NoteShareHelper {
  static String buildPlainText(String title, String content) {
    final buf = StringBuffer();
    if (title.trim().isNotEmpty) {
      buf.writeln(title.trim());
      buf.writeln();
    }
    if (content.trim().isNotEmpty) {
      buf.writeln(content.trim());
    }
    return buf.toString().trim();
  }

  static String formatDateOnly(DateTime dt) {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  static void showShareTextSheet(
    BuildContext context, {
    required String title,
    required String content,
  }) {
    final text = buildPlainText(title, content);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        final textColor = isDark ? Colors.white : Colors.black87;
        return Material(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Sharing text',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 160),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2C2C2C)
                          : const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: Text(
                              text.isEmpty ? '(Empty note)' : text,
                              style: TextStyle(color: textColor, fontSize: 14),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.copy, size: 20, color: textColor),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: text));
                            Navigator.pop(sheetCtx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Copied to clipboard'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      SharePlus.instance.share(ShareParams(text: text));
                    },
                    icon: const Icon(Icons.share),
                    label: const Text('Share'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF5B041),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static Future<void> saveAsTextFile(
    BuildContext context, {
    required String noteId,
    required String title,
    required String content,
  }) async {
    final text = buildPlainText(title, content);
    final dir = await getApplicationDocumentsDirectory();
    final safeName = (title.trim().isEmpty ? 'note_$noteId' : title.trim())
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/$safeName.txt');
    await file.writeAsString(text);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved text to ${file.path}')),
      );
    }
  }

  static void openImagePreviewScreen(
    BuildContext context, {
    required String noteId,
    required String title,
    required String content,
    required List<NoteStyleSpan> styleSpans,
    required List<List<String>> tableRows,
    required String? skinId,
    required bool saveOnly,
  }) {
    final skin = NoteSkins.getById(skinId);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ImagePreviewScreen(
          noteId: noteId,
          title: title.trim(),
          content: content,
          styleSpans: styleSpans,
          tableRows: tableRows,
          skin: skin,
          dateLabel: formatDateOnly(DateTime.now()),
          saveOnly: saveOnly,
        ),
      ),
    );
  }

  static void showNoteShareOptionsSheet(BuildContext context, Note note) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        final itemColor = isDark ? Colors.white : Colors.black87;
        return Material(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.grey[700] : Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.text_fields, color: itemColor),
                    title: Text('Share as text', style: TextStyle(color: itemColor)),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      showShareTextSheet(
                        context,
                        title: note.title,
                        content: note.content,
                      );
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.description_outlined, color: itemColor),
                    title: Text('Save as text', style: TextStyle(color: itemColor)),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      saveAsTextFile(
                        context,
                        noteId: note.id,
                        title: note.title,
                        content: note.content,
                      );
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.image_outlined, color: itemColor),
                    title: Text('Share as image', style: TextStyle(color: itemColor)),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      openImagePreviewScreen(
                        context,
                        noteId: note.id,
                        title: note.title,
                        content: note.content,
                        styleSpans: note.styleSpans,
                        tableRows: note.tableRows,
                        skinId: note.skinId,
                        saveOnly: false,
                      );
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.download_outlined, color: itemColor),
                    title: Text('Save as image', style: TextStyle(color: itemColor)),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      openImagePreviewScreen(
                        context,
                        noteId: note.id,
                        title: note.title,
                        content: note.content,
                        styleSpans: note.styleSpans,
                        tableRows: note.tableRows,
                        skinId: note.skinId,
                        saveOnly: true,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
