import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/note.dart';
import '../utils/note_skins.dart';

class ImagePreviewScreen extends StatefulWidget {
  final String noteId;
  final String title;
  final String content;
  final List<NoteStyleSpan> styleSpans;
  final List<List<String>> tableRows;
  final NoteSkin skin;
  final String dateLabel;
  final bool saveOnly;

  const ImagePreviewScreen({
    super.key,
    required this.noteId,
    required this.title,
    required this.content,
    required this.styleSpans,
    required this.tableRows,
    required this.skin,
    required this.dateLabel,
    required this.saveOnly,
  });

  @override
  State<ImagePreviewScreen> createState() => _ImagePreviewScreenState();
}

class _ImagePreviewScreenState extends State<ImagePreviewScreen> {
  static const _mediaChannel = MethodChannel('com.quicknotes.note.apps/media');
  final GlobalKey _repaintKey = GlobalKey();
  bool _isExporting = false;
  bool _isSaved = false;

  Future<void> _exportImage() async {
    if (_isExporting || _isSaved) return;
    setState(() => _isExporting = true);
    try {
      final boundary = _repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final bytes = byteData.buffer.asUint8List();

      if (widget.saveOnly) {
        if (Platform.isAndroid) {
          await _mediaChannel.invokeMethod('saveImageToGallery', {
            'bytes': bytes,
            'name': 'note_${widget.noteId}_${DateTime.now().millisecondsSinceEpoch}.png',
          });
        } else {
          final dir = await getDownloadsDirectory() ??
              await getApplicationDocumentsDirectory();
          final file = File('${dir.path}/note_${widget.noteId}.png');
          await file.writeAsBytes(bytes);
        }
        if (mounted) {
          setState(() => _isSaved = true);
        }
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/note_${widget.noteId}.png');
        await file.writeAsBytes(bytes);
        if (!mounted) return;
        await SharePlus.instance.share(
          ShareParams(files: [XFile(file.path)]),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  TextSpan _buildRichSpanForRange(
    String fullText,
    int rangeStart,
    int rangeEnd,
    TextStyle baseStyle,
  ) {
    if (rangeEnd <= rangeStart) {
      return TextSpan(text: '', style: baseStyle);
    }
    final points = <int>{rangeStart, rangeEnd};
    for (final s in widget.styleSpans) {
      if (s.end > rangeStart && s.start < rangeEnd) {
        points.add(s.start.clamp(rangeStart, rangeEnd));
        points.add(s.end.clamp(rangeStart, rangeEnd));
      }
    }
    final sorted = points.toList()..sort();
    final children = <InlineSpan>[];

    for (int i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (a >= b) continue;

      NoteStyleSpan? matched;
      for (final s in widget.styleSpans) {
        if (s.start <= a && s.end >= b) {
          matched = s;
          break;
        }
      }

      var style = baseStyle;
      if (matched != null) {
        style = style.copyWith(
          fontSize: matched.fontSize ?? style.fontSize,
          fontWeight: matched.bold ? FontWeight.bold : style.fontWeight,
          fontStyle: matched.italic ? FontStyle.italic : style.fontStyle,
          decoration: TextDecoration.combine([
            if (matched.underline) TextDecoration.underline,
            if (matched.strike) TextDecoration.lineThrough,
          ]),
          backgroundColor: matched.highlight
              ? const Color(0xFFF5B041).withValues(alpha: 0.35)
              : style.backgroundColor,
        );
      }
      children.add(TextSpan(text: fullText.substring(a, b), style: style));
    }

    return TextSpan(style: baseStyle, children: children);
  }

  List<Widget> _buildRenderedBody(bool isDark, Color fgColor) {
    final widgets = <Widget>[];
    final baseStyle = TextStyle(
      fontSize: 15,
      height: 1.5,
      color: isDark ? Colors.grey[200] : Colors.black87,
    );

    if (widget.title.isNotEmpty) {
      widgets.add(
        Text(
          widget.title,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: fgColor,
          ),
        ),
      );
      widgets.add(const SizedBox(height: 8));
      widgets.add(
        Divider(
          height: 1,
          color: isDark ? Colors.grey[700] : Colors.grey[300],
        ),
      );
      widgets.add(const SizedBox(height: 12));
    }

    final text = widget.content;
    if (text.isEmpty && widget.title.isEmpty && widget.tableRows.isEmpty) {
      widgets.add(Text('(Empty note)', style: baseStyle));
      return widgets;
    }

    if (text.isNotEmpty) {
      final lines = text.split('\n');
      int offset = 0;
      int? normalStart;
      int? normalEnd;

      void flushNormal() {
        if (normalStart == null || normalEnd == null) return;
        widgets.add(
          Text.rich(
            _buildRichSpanForRange(text, normalStart!, normalEnd!, baseStyle),
          ),
        );
        normalStart = null;
        normalEnd = null;
      }

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i];
        final isUnchecked = line.startsWith('☐ ');
        final isChecked = line.startsWith('☑ ');

        if (isUnchecked || isChecked) {
          flushNormal();
          final body = line.substring(2);
          widgets.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    isChecked
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    size: 20,
                    color: isChecked
                        ? const Color(0xFFF5B041)
                        : (isDark ? Colors.grey[400] : Colors.grey[600]),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      body,
                      style: TextStyle(
                        fontSize: 15,
                        decoration:
                            isChecked ? TextDecoration.lineThrough : null,
                        color: isChecked
                            ? (isDark ? Colors.grey[600] : Colors.grey[400])
                            : (isDark ? Colors.grey[200] : Colors.black87),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else {
          normalStart ??= offset;
          normalEnd = offset + line.length;
        }
        offset += line.length + 1;
      }
      flushNormal();
    }

    if (widget.tableRows.isNotEmpty) {
      widgets.add(const SizedBox(height: 14));
      widgets.add(
        Table(
          border: TableBorder.all(
            color: isDark ? Colors.grey[700]! : Colors.grey[400]!,
            borderRadius: BorderRadius.circular(6),
          ),
          children: widget.tableRows.map((row) {
            return TableRow(
              children: row.map((cell) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    cell,
                    style: TextStyle(fontSize: 13, color: fgColor),
                  ),
                );
              }).toList(),
            );
          }).toList(),
        ),
      );
    }

    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0E0E0E) : const Color(0xFFF4F4F4);
    final fgColor = isDark ? Colors.white : Colors.black87;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.close, color: fgColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Image preview',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: fgColor,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: RepaintBoundary(
                key: _repaintKey,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: widget.skin.decoration(
                    isDark: isDark,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ..._buildRenderedBody(isDark, fgColor),
                      const SizedBox(height: 28),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${widget.dateLabel}\nFrom Quick Notes',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.grey[500] : Colors.grey[600],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: InkWell(
                onTap: (_isExporting || _isSaved) ? null : _exportImage,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isExporting)
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFFF5B041),
                          ),
                        )
                      else if (_isSaved)
                        const Icon(
                          Icons.check_circle,
                          size: 20,
                          color: Color(0xFFF5B041),
                        )
                      else
                        Icon(
                          widget.saveOnly ? Icons.download : Icons.share_outlined,
                          size: 20,
                          color: fgColor,
                        ),
                      const SizedBox(width: 8),
                      Text(
                        _isSaved
                            ? 'Saved'
                            : (widget.saveOnly ? 'Save' : 'Share'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: _isSaved ? const Color(0xFFF5B041) : fgColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
