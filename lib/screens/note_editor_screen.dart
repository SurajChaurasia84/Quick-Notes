import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/note.dart';
import '../utils/note_skins.dart';
import '../utils/notification_service.dart';
import '../utils/rich_text_controller.dart';

class _EditorSnapshot {
  final String title;
  final String content;
  final List<NoteStyleSpan> spans;
  const _EditorSnapshot(this.title, this.content, this.spans);
}

class _EditorBlock {
  bool isTask;
  bool isChecked;
  RichTextEditingController? textCtrl;
  TextEditingController? taskCtrl;
  final FocusNode focusNode;

  _EditorBlock.text(RichTextEditingController controller)
      : isTask = false,
        isChecked = false,
        textCtrl = controller,
        focusNode = FocusNode();

  static const String _taskSentinel = '\u200B';

  _EditorBlock.task({required String text, this.isChecked = false})
      : isTask = true,
        taskCtrl = TextEditingController(text: '$_taskSentinel$text'),
        focusNode = FocusNode();

  String get cleanTaskText =>
      (taskCtrl?.text ?? '').replaceAll(_taskSentinel, '');

  void dispose() {
    textCtrl?.dispose();
    taskCtrl?.dispose();
    focusNode.dispose();
  }
}

class NoteEditorScreen extends StatefulWidget {
  final Note? note;

  const NoteEditorScreen({
    super.key,
    this.note,
  });

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  late final String _noteId;
  late final TextEditingController _titleController;
  final List<_EditorBlock> _blocks = [];
  int _focusedBlockIndex = 0;

  Timer? _debounceTimer;
  int _charCount = 0;

  late bool _isPinned;
  late bool _isBookmarked;
  String? _skinId;
  DateTime? _reminderAt;

  bool _showFormatBar = false;
  late List<List<String>> _tableRows;

  // Undo / Redo history
  final List<_EditorSnapshot> _undoStack = [];
  final List<_EditorSnapshot> _redoStack = [];
  bool _isRestoringHistory = false;
  late _EditorSnapshot _lastSnapshot;

  @override
  void initState() {
    super.initState();
    final n = widget.note;
    _noteId = n?.id ?? DateTime.now().millisecondsSinceEpoch.toString();
    _titleController = TextEditingController(text: n?.title ?? '');
    _titleController.addListener(_onAnyContentChanged);

    _isPinned = n?.isPinned ?? false;
    _isBookmarked = n?.isBookmarked ?? false;
    _skinId = n?.skinId;
    _reminderAt = n?.reminderAt;
    _tableRows = n?.tableRows.map((row) => List<String>.from(row)).toList() ?? [];

    _loadBlocksFromText(n?.content ?? '', n?.styleSpans ?? []);
    final serialized = _serializeBlocks();
    _charCount = serialized.content.length;
    _lastSnapshot = _EditorSnapshot(
      _titleController.text,
      serialized.content,
      serialized.spans,
    );
  }

  void _attachBlockListeners(_EditorBlock block, int index) {
    block.focusNode.onKeyEvent = (node, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.backspace) {
        final currentIdx = _blocks.indexOf(block);
        if (currentIdx == -1) return KeyEventResult.ignored;

        if (block.isTask &&
            block.taskCtrl != null &&
            block.taskCtrl!.text.isEmpty) {
          _convertTaskToNormalLine(currentIdx);
          return KeyEventResult.handled;
        }

        if (!block.isTask &&
            currentIdx > 0 &&
            block.textCtrl != null &&
            block.textCtrl!.selection.isValid &&
            block.textCtrl!.selection.isCollapsed &&
            block.textCtrl!.selection.baseOffset == 0) {
          _mergeNormalBlockWithPrevious(currentIdx);
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
    block.focusNode.addListener(() {
      if (block.focusNode.hasFocus) {
        final idx = _blocks.indexOf(block);
        if (idx != -1 && mounted) {
          setState(() => _focusedBlockIndex = idx);
        }
      } else {
        // Clear stale selection so no duplicate cursor renders on unfocused fields
        if (!block.isTask && block.textCtrl != null) {
          block.textCtrl!.selection = const TextSelection.collapsed(offset: -1);
          block.textCtrl!.clearEmptyListLines();
        } else if (block.isTask && block.taskCtrl != null) {
          block.taskCtrl!.selection = const TextSelection.collapsed(offset: -1);
          if (block.cleanTaskText.trim().isEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              final currentIdx = _blocks.indexOf(block);
              if (currentIdx != -1 &&
                  !block.focusNode.hasFocus &&
                  block.cleanTaskText.trim().isEmpty) {
                _removeTaskBlock(currentIdx, requestFocus: false);
              }
            });
          }
        }
      }
    });
    block.textCtrl?.addListener(_onAnyContentChanged);
    block.taskCtrl?.addListener(_onAnyContentChanged);
  }

  void _clearBlocks() {
    for (final b in _blocks) {
      b.textCtrl?.removeListener(_onAnyContentChanged);
      b.taskCtrl?.removeListener(_onAnyContentChanged);
      b.dispose();
    }
    _blocks.clear();
  }

  void _loadBlocksFromText(String content, List<NoteStyleSpan> globalSpans) {
    _clearBlocks();
    if (content.isEmpty) {
      final b = _EditorBlock.text(RichTextEditingController());
      _blocks.add(b);
      _attachBlockListeners(b, 0);
      _focusedBlockIndex = 0;
      return;
    }

    final lines = content.split('\n');
    int offset = 0;
    final textBuffer = StringBuffer();
    int? textStartOffset;

    void flushTextBuffer() {
      if (textStartOffset == null) return;
      final str = textBuffer.toString();
      final blockStart = textStartOffset!;
      final blockEnd = blockStart + str.length;
      final localSpans = <NoteStyleSpan>[];
      for (final s in globalSpans) {
        if (s.end > blockStart && s.start < blockEnd) {
          localSpans.add(
            s.copyWith(
              start: (s.start - blockStart).clamp(0, str.length),
              end: (s.end - blockStart).clamp(0, str.length),
            ),
          );
        }
      }
      final b = _EditorBlock.text(
        RichTextEditingController(text: str, spans: localSpans),
      );
      _blocks.add(b);
      _attachBlockListeners(b, _blocks.length - 1);
      textBuffer.clear();
      textStartOffset = null;
    }

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final isUnchecked = line.startsWith('☐ ');
      final isChecked = line.startsWith('☑ ');
      if (isUnchecked || isChecked) {
        flushTextBuffer();
        final b = _EditorBlock.task(
          text: line.substring(2),
          isChecked: isChecked,
        );
        _blocks.add(b);
        _attachBlockListeners(b, _blocks.length - 1);
      } else {
        if (textStartOffset == null) {
          textStartOffset = offset;
        } else {
          textBuffer.write('\n');
        }
        textBuffer.write(line);
      }
      offset += line.length + 1;
    }
    flushTextBuffer();

    if (_blocks.isEmpty) {
      final b = _EditorBlock.text(RichTextEditingController());
      _blocks.add(b);
      _attachBlockListeners(b, 0);
    }
    _focusedBlockIndex = _focusedBlockIndex.clamp(0, _blocks.length - 1);
  }

  ({String content, List<NoteStyleSpan> spans}) _serializeBlocks() {
    final buf = StringBuffer();
    final allSpans = <NoteStyleSpan>[];
    int offset = 0;

    for (int i = 0; i < _blocks.length; i++) {
      if (i > 0) {
        buf.write('\n');
        offset += 1;
      }
      final b = _blocks[i];
      if (b.isTask) {
        final line = '${b.isChecked ? "☑ " : "☐ "}${b.cleanTaskText}';
        buf.write(line);
        offset += line.length;
      } else {
        final ctrl = b.textCtrl!;
        buf.write(ctrl.text);
        for (final s in ctrl.spans) {
          if (s.end > s.start) {
            allSpans.add(s.copyWith(start: s.start + offset, end: s.end + offset));
          }
        }
        offset += ctrl.text.length;
      }
    }
    return (content: buf.toString(), spans: allSpans);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _saveNoteLocally();
    _titleController.removeListener(_onAnyContentChanged);
    _titleController.dispose();
    _clearBlocks();
    super.dispose();
  }

  void _onAnyContentChanged() {
    final serialized = _serializeBlocks();
    if (!_isRestoringHistory) {
      final current = _EditorSnapshot(
        _titleController.text,
        serialized.content,
        serialized.spans,
      );
      if (current.title != _lastSnapshot.title ||
          current.content != _lastSnapshot.content) {
        _undoStack.add(_lastSnapshot);
        if (_undoStack.length > 40) _undoStack.removeAt(0);
        _redoStack.clear();
        _lastSnapshot = current;
      }
    }

    if (mounted) {
      setState(() {
        _charCount = serialized.content.length;
      });
    }
    _scheduleAutoSave();
  }

  void _scheduleAutoSave() {
    if (_debounceTimer?.isActive ?? false) _debounceTimer!.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      _saveNoteLocally();
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final previous = _undoStack.removeLast();
    final serialized = _serializeBlocks();
    _redoStack.add(
      _EditorSnapshot(_titleController.text, serialized.content, serialized.spans),
    );
    _restoreSnapshot(previous);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    final serialized = _serializeBlocks();
    _undoStack.add(
      _EditorSnapshot(_titleController.text, serialized.content, serialized.spans),
    );
    _restoreSnapshot(next);
  }

  void _restoreSnapshot(_EditorSnapshot snapshot) {
    _isRestoringHistory = true;
    _titleController.text = snapshot.title;
    _loadBlocksFromText(snapshot.content, snapshot.spans);
    _lastSnapshot = snapshot;
    _isRestoringHistory = false;
    setState(() {
      _charCount = snapshot.content.length;
    });
    _scheduleAutoSave();
  }

  Future<void> _saveNoteLocally() async {
    final title = _titleController.text.trim();
    final serialized = _serializeBlocks();
    final content = serialized.content.trim();
    final hasTable = _tableRows.isNotEmpty;

    if (title.isEmpty && content.isEmpty && !hasTable) {
      final prefs = await SharedPreferences.getInstance();
      final notesString = prefs.getString('saved_notes');
      if (notesString != null) {
        try {
          final List<dynamic> decoded = jsonDecode(notesString) as List<dynamic>;
          final list = decoded
              .map((item) => Note.fromJson(item as Map<String, dynamic>))
              .toList();
          list.removeWhere((n) => n.id == _noteId);
          await prefs.setString(
            'saved_notes',
            jsonEncode(list.map((n) => n.toJson()).toList()),
          );
        } catch (e) {
          debugPrint('Error removing empty note: $e');
        }
      }
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final notesString = prefs.getString('saved_notes');
    List<Note> list = [];
    if (notesString != null) {
      try {
        final List<dynamic> decoded = jsonDecode(notesString) as List<dynamic>;
        list = decoded
            .map((item) => Note.fromJson(item as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('Error loading notes for auto-save: $e');
      }
    }

    final index = list.indexWhere((n) => n.id == _noteId);
    final noteTitle = title.isEmpty ? 'Untitled' : title;
    final pinned = index >= 0 ? list[index].isPinned : _isPinned;

    final updatedNote = Note(
      id: _noteId,
      title: noteTitle,
      content: content,
      timestamp: DateTime.now(),
      isPinned: pinned,
      isBookmarked: _isBookmarked,
      skinId: _skinId,
      reminderAt: _reminderAt,
      styleSpans: serialized.spans,
      tableRows: _tableRows,
    );

    if (index >= 0) {
      list[index] = updatedNote;
    } else {
      list.insert(0, updatedNote);
    }

    await prefs.setString(
      'saved_notes',
      jsonEncode(list.map((n) => n.toJson()).toList()),
    );
  }

  void _save() {
    _debounceTimer?.cancel();
    _saveNoteLocally().then((_) {
      if (mounted) {
        Navigator.pop(context);
      }
    });
  }

  Future<void> _deleteCurrentNote() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Note?'),
        content: const Text('Are you sure you want to delete this note?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    _debounceTimer?.cancel();
    await NotificationService.instance.cancelNoteReminder(_noteId);
    final prefs = await SharedPreferences.getInstance();
    final notesString = prefs.getString('saved_notes');
    if (notesString != null) {
      final decoded = jsonDecode(notesString) as List<dynamic>;
      final list = decoded
          .map((e) => Note.fromJson(e as Map<String, dynamic>))
          .toList()
        ..removeWhere((n) => n.id == _noteId);
      await prefs.setString(
        'saved_notes',
        jsonEncode(list.map((n) => n.toJson()).toList()),
      );
    }
    if (mounted) {
      Navigator.pop(context);
    }
  }

  // --- Inline Task Line Actions ---
  void _toggleChecklistOnFocusedLine() {
    if (_blocks.isEmpty) return;
    final idx = _focusedBlockIndex.clamp(0, _blocks.length - 1);
    final block = _blocks[idx];

    if (block.isTask) {
      // Convert this task line back to a normal text line
      final text = block.cleanTaskText;
      final serialized = _serializeBlocks();
      final lines = serialized.content.split('\n');
      int lineIdx = 0;
      for (int i = 0; i < idx; i++) {
        if (_blocks[i].isTask) {
          lineIdx += 1;
        } else {
          lineIdx += _blocks[i].textCtrl!.text.split('\n').length;
        }
      }
      if (lineIdx < lines.length) {
        lines[lineIdx] = text;
      }
      _loadBlocksFromText(lines.join('\n'), serialized.spans);
      setState(() {});
      _onAnyContentChanged();
      return;
    }

    // Normal text block: split current line out as a task block right in place
    final ctrl = block.textCtrl!;
    final fullText = ctrl.text;
    final pos = ctrl.selection.isValid ? ctrl.selection.baseOffset : fullText.length;
    final lineStart = pos == 0 ? 0 : fullText.lastIndexOf('\n', pos - 1) + 1;
    final lineEndIdx = fullText.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? fullText.length : lineEndIdx;

    final beforeText = lineStart > 0 ? fullText.substring(0, lineStart - 1) : '';
    final currentLine = fullText.substring(lineStart, lineEnd);
    final afterText = lineEnd < fullText.length ? fullText.substring(lineEnd + 1) : '';

    final newBlocks = <_EditorBlock>[];
    if (beforeText.isNotEmpty) {
      final b = _EditorBlock.text(RichTextEditingController(text: beforeText));
      newBlocks.add(b);
    }
    final taskBlock = _EditorBlock.task(text: currentLine);
    newBlocks.add(taskBlock);
    if (afterText.isNotEmpty) {
      final a = _EditorBlock.text(RichTextEditingController(text: afterText));
      newBlocks.add(a);
    }

    block.textCtrl?.removeListener(_onAnyContentChanged);
    block.dispose();
    _blocks.removeAt(idx);
    _blocks.insertAll(idx, newBlocks);
    for (int i = 0; i < _blocks.length; i++) {
      if (newBlocks.contains(_blocks[i])) {
        _attachBlockListeners(_blocks[i], i);
      }
    }
    _focusedBlockIndex = _blocks.indexOf(taskBlock);
    setState(() {});
    taskBlock.focusNode.requestFocus();
    _onAnyContentChanged();
  }

  void _convertTaskToNormalLine(int idx) {
    if (idx < 0 || idx >= _blocks.length || !_blocks[idx].isTask) return;
    final old = _blocks[idx];
    final text = old.cleanTaskText;
    old.taskCtrl?.removeListener(_onAnyContentChanged);
    old.dispose();

    // If the previous block is a normal text block, merge into it so Backspace works naturally
    if (idx > 0 && !_blocks[idx - 1].isTask && _blocks[idx - 1].textCtrl != null) {
      final prevCtrl = _blocks[idx - 1].textCtrl!;
      final prevLen = prevCtrl.text.length;
      final merged = '${prevCtrl.text}\n$text';
      prevCtrl.value = TextEditingValue(
        text: merged,
        selection: TextSelection.collapsed(offset: prevLen + 1),
      );
      _blocks.removeAt(idx);
      _focusedBlockIndex = idx - 1;
      setState(() {});
      _blocks[idx - 1].focusNode.requestFocus();
      _onAnyContentChanged();
      return;
    }

    final replacement = _EditorBlock.text(RichTextEditingController(text: text));
    _blocks[idx] = replacement;
    _attachBlockListeners(replacement, idx);
    _focusedBlockIndex = idx;
    setState(() {});
    replacement.focusNode.requestFocus();
    _onAnyContentChanged();
  }

  void _mergeNormalBlockWithPrevious(int idx) {
    if (idx <= 0 || idx >= _blocks.length || _blocks[idx].isTask) return;
    final curr = _blocks[idx];
    final currText = curr.textCtrl?.text ?? '';
    final prev = _blocks[idx - 1];

    if (prev.isTask && prev.taskCtrl != null) {
      final prevLen = prev.taskCtrl!.text.length;
      if (currText.isEmpty) {
        curr.textCtrl?.removeListener(_onAnyContentChanged);
        curr.dispose();
        _blocks.removeAt(idx);
        _focusedBlockIndex = idx - 1;
        setState(() {});
        prev.focusNode.requestFocus();
        prev.taskCtrl!.selection = TextSelection.collapsed(offset: prevLen);
        _onAnyContentChanged();
      } else {
        final firstNewline = currText.indexOf('\n');
        final firstLine = firstNewline == -1 ? currText : currText.substring(0, firstNewline);
        final rest = firstNewline == -1 ? '' : currText.substring(firstNewline + 1);
        prev.taskCtrl!.text = '${prev.taskCtrl!.text}$firstLine';
        prev.taskCtrl!.selection = TextSelection.collapsed(offset: prevLen);
        if (rest.isEmpty) {
          curr.textCtrl?.removeListener(_onAnyContentChanged);
          curr.dispose();
          _blocks.removeAt(idx);
        } else {
          curr.textCtrl!.text = rest;
        }
        _focusedBlockIndex = idx - 1;
        setState(() {});
        prev.focusNode.requestFocus();
        _onAnyContentChanged();
      }
      return;
    }

    if (!prev.isTask && prev.textCtrl != null) {
      final prevLen = prev.textCtrl!.text.length;
      prev.textCtrl!.value = TextEditingValue(
        text: '${prev.textCtrl!.text}$currText',
        selection: TextSelection.collapsed(offset: prevLen),
      );
      curr.textCtrl?.removeListener(_onAnyContentChanged);
      curr.dispose();
      _blocks.removeAt(idx);
      _focusedBlockIndex = idx - 1;
      setState(() {});
      prev.focusNode.requestFocus();
      _onAnyContentChanged();
    }
  }

  void _addTaskLineAfter(int idx) {
    final newTask = _EditorBlock.task(text: '');
    _blocks.insert(idx + 1, newTask);
    _attachBlockListeners(newTask, idx + 1);
    _focusedBlockIndex = idx + 1;
    setState(() {});
    newTask.focusNode.requestFocus();
    _onAnyContentChanged();
  }

  void _removeTaskBlock(int idx, {bool requestFocus = true}) {
    if (_blocks.length == 1) {
      // Convert last remaining task block to empty normal text
      final old = _blocks[0];
      old.taskCtrl?.removeListener(_onAnyContentChanged);
      old.dispose();
      final replacement = _EditorBlock.text(RichTextEditingController());
      _blocks[0] = replacement;
      _attachBlockListeners(replacement, 0);
      _focusedBlockIndex = 0;
      setState(() {});
      if (requestFocus) {
        replacement.focusNode.requestFocus();
      }
      _onAnyContentChanged();
      return;
    }

    final old = _blocks[idx];
    old.taskCtrl?.removeListener(_onAnyContentChanged);
    old.dispose();
    _blocks.removeAt(idx);
    _focusedBlockIndex = (idx - 1).clamp(0, _blocks.length - 1);
    setState(() {});
    if (requestFocus) {
      _blocks[_focusedBlockIndex].focusNode.requestFocus();
    }
    _onAnyContentChanged();
  }

  RichTextEditingController? get _activeTextController {
    if (_blocks.isEmpty) return null;
    final idx = _focusedBlockIndex.clamp(0, _blocks.length - 1);
    if (!_blocks[idx].isTask) return _blocks[idx].textCtrl;
    for (final b in _blocks) {
      if (!b.isTask && b.textCtrl != null) return b.textCtrl;
    }
    return null;
  }

  // --- Phase 2: Skins Picker ---
  void _showSkinsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        return Material(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey[700] : Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Text(
                    'Skins',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 84,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: NoteSkins.all.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, index) {
                        final skin = NoteSkins.all[index];
                        final isSelected = (_skinId ?? 'default') == skin.id;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _skinId = skin.id == 'default' ? null : skin.id;
                            });
                            _scheduleAutoSave();
                            Navigator.pop(sheetCtx);
                          },
                          child: Column(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: skin.decoration(
                                  isDark: isDark,
                                  borderRadius: BorderRadius.circular(14),
                                ).copyWith(
                                  border: Border.all(
                                    color: isSelected
                                        ? const Color(0xFFF5B041)
                                        : (isDark
                                            ? Colors.grey[700]!
                                            : Colors.grey[300]!),
                                    width: isSelected ? 2.5 : 1,
                                  ),
                                ),
                                child: isSelected
                                    ? const Icon(
                                        Icons.check,
                                        color: Color(0xFFF5B041),
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                skin.name,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? Colors.grey[300] : Colors.black87,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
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

  // --- Phase 3: Reminder Sheet ---
  void _showReminderSheet() {
    DateTime selected = _reminderAt ?? DateTime.now().add(const Duration(hours: 1));
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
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
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Set reminder',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                          Row(
                            children: [
                              if (_reminderAt != null)
                                TextButton(
                                  onPressed: () async {
                                    await NotificationService.instance
                                        .cancelNoteReminder(_noteId);
                                    setState(() => _reminderAt = null);
                                    _scheduleAutoSave();
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  },
                                  child: const Text(
                                    'Clear',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              IconButton(
                                icon: const Icon(
                                  Icons.check,
                                  color: Color(0xFFF5B041),
                                ),
                                onPressed: () async {
                                  setState(() => _reminderAt = selected);
                                  _scheduleAutoSave();
                                  final serialized = _serializeBlocks();
                                  await NotificationService.instance
                                      .scheduleNoteReminder(
                                    noteId: _noteId,
                                    title: _titleController.text.trim(),
                                    body: serialized.content.trim(),
                                    scheduledTime: selected,
                                  );
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Date', style: TextStyle(color: textColor)),
                        trailing: Text(
                          _formatDateOnly(selected),
                          style: TextStyle(color: Colors.grey[500], fontSize: 15),
                        ),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: selected,
                            firstDate: DateTime.now().subtract(const Duration(days: 1)),
                            lastDate: DateTime.now().add(const Duration(days: 3650)),
                          );
                          if (picked != null) {
                            setSheetState(() {
                              selected = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                selected.hour,
                                selected.minute,
                              );
                            });
                          }
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Time', style: TextStyle(color: textColor)),
                        trailing: Text(
                          _formatTimeOnly(selected),
                          style: TextStyle(color: Colors.grey[500], fontSize: 15),
                        ),
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay.fromDateTime(selected),
                          );
                          if (picked != null) {
                            setSheetState(() {
                              selected = DateTime(
                                selected.year,
                                selected.month,
                                selected.day,
                                picked.hour,
                                picked.minute,
                              );
                            });
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // --- Phase 4: Share & Save as Text / Image ---
  String _buildPlainTextExport() {
    final buf = StringBuffer();
    final title = _titleController.text.trim();
    if (title.isNotEmpty) {
      buf.writeln(title);
      buf.writeln();
    }
    final content = _serializeBlocks().content.trim();
    if (content.isNotEmpty) {
      buf.writeln(content);
    }
    return buf.toString().trim();
  }

  void _showShareTextSheet() {
    final text = _buildPlainTextExport();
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
                      color: isDark ? const Color(0xFF2C2C2C) : const Color(0xFFF5F5F5),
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
                              const SnackBar(content: Text('Copied to clipboard')),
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

  Future<void> _saveAsTextFile() async {
    final text = _buildPlainTextExport();
    final dir = await getApplicationDocumentsDirectory();
    final safeName = (_titleController.text.trim().isEmpty
            ? 'note_$_noteId'
            : _titleController.text.trim())
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/$safeName.txt');
    await file.writeAsString(text);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved text to ${file.path}')),
      );
    }
  }

  void _showImagePreviewDialog({required bool saveOnly}) {
    final repaintKey = GlobalKey();
    final text = _buildPlainTextExport();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skin = NoteSkins.getById(_skinId);

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: isDark ? const Color(0xFF141414) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Image preview',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(dialogCtx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: RepaintBoundary(
                      key: repaintKey,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: skin.decoration(
                          isDark: isDark,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              text.isEmpty ? '(Empty note)' : text,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                '${_formatDateOnly(DateTime.now())}\nQuick Notes',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 10,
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
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final boundary = repaintKey.currentContext?.findRenderObject()
                          as RenderRepaintBoundary?;
                      if (boundary == null) return;
                      final image = await boundary.toImage(pixelRatio: 2.5);
                      final byteData = await image.toByteData(
                        format: ui.ImageByteFormat.png,
                      );
                      if (byteData == null) return;
                      final bytes = byteData.buffer.asUint8List();
                      final dir = await getApplicationDocumentsDirectory();
                      final file = File('${dir.path}/note_$_noteId.png');
                      await file.writeAsBytes(bytes);

                      if (!dialogCtx.mounted) return;
                      Navigator.pop(dialogCtx);
                      if (saveOnly) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Image saved to ${file.path}')),
                          );
                        }
                      } else {
                        await SharePlus.instance.share(
                          ShareParams(files: [XFile(file.path)]),
                        );
                      }
                    },
                    icon: Icon(saveOnly ? Icons.download : Icons.share),
                    label: Text(saveOnly ? 'Save Image' : 'Share Image'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF5B041),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _insertOrAddTableRow() {
    setState(() {
      if (_tableRows.isEmpty) {
        _tableRows = [
          ['', '', ''],
          ['', '', ''],
        ];
      } else {
        final cols = _tableRows.first.length;
        _tableRows.add(List.filled(cols, ''));
      }
    });
    _scheduleAutoSave();
  }

  String _formatDateTime(DateTime dateTime) {
    final months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final month = months[dateTime.month - 1];
    final day = dateTime.day;
    int hour = dateTime.hour;
    final minute = dateTime.minute.toString().padLeft(2, '0');
    final period = hour >= 12 ? 'PM' : 'AM';
    hour = hour % 12;
    if (hour == 0) hour = 12;
    return '$month $day, $hour:$minute $period';
  }

  String _formatDateOnly(DateTime dt) {
    final months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  String _formatTimeOnly(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skin = NoteSkins.getById(_skinId);
    final iconColor = isDark ? Colors.white : Colors.black87;
    final isReminderExpired =
        _reminderAt != null && _reminderAt!.isBefore(DateTime.now());

    return Scaffold(
      body: Container(
        decoration: skin.decoration(isDark: isDark),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back, color: iconColor),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(
                        Icons.undo,
                        color: _undoStack.isEmpty ? Colors.grey : iconColor,
                      ),
                      onPressed: _undoStack.isEmpty ? null : _undo,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.redo,
                        color: _redoStack.isEmpty ? Colors.grey : iconColor,
                      ),
                      onPressed: _redoStack.isEmpty ? null : _redo,
                    ),
                    IconButton(
                      icon: Icon(
                        _isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                        color: _isBookmarked
                            ? const Color(0xFFF5B041)
                            : iconColor,
                      ),
                      onPressed: () {
                        setState(() => _isBookmarked = !_isBookmarked);
                        _scheduleAutoSave();
                      },
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.check,
                        size: 28,
                        color: Color(0xFFF5B041),
                      ),
                      onPressed: _save,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _titleController,
                        decoration: const InputDecoration(
                          hintText: 'Title',
                          border: InputBorder.none,
                          hintStyle: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.grey,
                          ),
                        ),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                        textCapitalization: TextCapitalization.sentences,
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDateTime(widget.note?.timestamp ?? DateTime.now()),
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                          Text(
                            '$_charCount characters',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                      if (_reminderAt != null) ...[
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: _showReminderSheet,
                          borderRadius: BorderRadius.circular(8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.alarm,
                                size: 15,
                                color: isReminderExpired
                                    ? Colors.grey
                                    : const Color(0xFFF5B041),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${_formatDateOnly(_reminderAt!)} ${_formatTimeOnly(_reminderAt!)}${isReminderExpired ? '  Expired' : ''}',
                                style: TextStyle(
                                  fontSize: 12,
                                  decoration: isReminderExpired
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: isReminderExpired
                                      ? Colors.grey
                                      : const Color(0xFFF5B041),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      ...List.generate(_blocks.length, (i) {
                        final block = _blocks[i];
                        if (block.isTask) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 32,
                                height: 36,
                                child: Checkbox(
                                  value: block.isChecked,
                                  activeColor: const Color(0xFFF5B041),
                                  checkColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  onChanged: (val) {
                                    setState(() {
                                      block.isChecked = val ?? false;
                                    });
                                    _onAnyContentChanged();
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 200),
                                  style: TextStyle(
                                    fontSize: 15,
                                    decoration: block.isChecked
                                        ? TextDecoration.lineThrough
                                        : TextDecoration.none,
                                    color: block.isChecked
                                        ? (isDark ? Colors.grey[600] : Colors.grey[400])
                                        : (isDark ? Colors.grey[200] : Colors.black87),
                                  ),
                                  child: TextField(
                                    controller: block.taskCtrl,
                                    focusNode: block.focusNode,
                                    textInputAction: TextInputAction.next,
                                    onChanged: (val) {
                                      // Sentinel deleted via soft-keyboard Backspace -> untask this line
                                      if (!val.startsWith(_EditorBlock._taskSentinel)) {
                                        _convertTaskToNormalLine(i);
                                      }
                                    },
                                    onSubmitted: (_) {
                                      if (block.cleanTaskText.trim().isEmpty) {
                                        _removeTaskBlock(i);
                                      } else {
                                        _addTaskLineAfter(i);
                                      }
                                    },
                                    decoration: InputDecoration(
                                      hintText: block.cleanTaskText.isEmpty ? 'Task...' : null,
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                      hintStyle: const TextStyle(fontSize: 15, color: Colors.grey),
                                    ),
                                    style: TextStyle(
                                      fontSize: 15,
                                      decoration: block.isChecked
                                          ? TextDecoration.lineThrough
                                          : null,
                                      color: block.isChecked
                                          ? (isDark ? Colors.grey[600] : Colors.grey[400])
                                          : (isDark ? Colors.grey[200] : Colors.black87),
                                    ),
                                    textCapitalization: TextCapitalization.sentences,
                                  ),
                                ),
                              ),
                            ],
                          );
                        }

                        return TextField(
                          controller: block.textCtrl,
                          focusNode: block.focusNode,
                          decoration: InputDecoration(
                            hintText: _blocks.length == 1 ? 'Start writing...' : null,
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 4),
                            hintStyle: const TextStyle(fontSize: 15, color: Colors.grey),
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: isDark ? Colors.grey[200] : Colors.black87,
                          ),
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          textCapitalization: TextCapitalization.sentences,
                        );
                      }),
                      if (_tableRows.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Table(
                          border: TableBorder.all(
                            color: isDark ? Colors.grey[700]! : Colors.grey[400]!,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          children: List.generate(_tableRows.length, (r) {
                            return TableRow(
                              children: List.generate(_tableRows[r].length, (c) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  child: TextFormField(
                                    initialValue: _tableRows[r][c],
                                    onChanged: (v) {
                                      _tableRows[r][c] = v;
                                      _scheduleAutoSave();
                                    },
                                    decoration: const InputDecoration(
                                      border: InputBorder.none,
                                      isDense: true,
                                    ),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: isDark ? Colors.white : Colors.black87,
                                    ),
                                  ),
                                );
                              }),
                            );
                          }),
                        ),
                        Row(
                          children: [
                            TextButton(
                              onPressed: _insertOrAddTableRow,
                              child: const Text('+ Row', style: TextStyle(color: Color(0xFFF5B041))),
                            ),
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  for (final row in _tableRows) {
                                    row.add('');
                                  }
                                });
                                _scheduleAutoSave();
                              },
                              child: const Text('+ Col', style: TextStyle(color: Color(0xFFF5B041))),
                            ),
                            TextButton(
                              onPressed: () {
                                setState(() => _tableRows.clear());
                                _scheduleAutoSave();
                              },
                              child: const Text('Remove', style: TextStyle(color: Colors.red)),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_showFormatBar) _buildFormatPanel(isDark),
              _buildBottomToolbars(isDark, iconColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFormatPanel(bool isDark) {
    final textColor = isDark ? Colors.white : Colors.black87;
    final ctrl = _activeTextController;
    final activeStyle = ctrl?.currentStyle ?? NoteStyleSpan(start: 0, end: 0);
    final activeSize = (activeStyle.fontSize ?? 15.0).clamp(12.0, 24.0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.grey[800]! : Colors.grey[300]!,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _formatToggle(
                label: 'B',
                bold: true,
                active: activeStyle.bold,
                onTap: () {
                  ctrl?.applyStyle(toggleBold: true);
                  setState(() {});
                  _scheduleAutoSave();
                },
                textColor: textColor,
              ),
              _formatToggle(
                label: 'I',
                italic: true,
                active: activeStyle.italic,
                onTap: () {
                  ctrl?.applyStyle(toggleItalic: true);
                  setState(() {});
                  _scheduleAutoSave();
                },
                textColor: textColor,
              ),
              _formatToggle(
                label: 'U',
                underline: true,
                active: activeStyle.underline,
                onTap: () {
                  ctrl?.applyStyle(toggleUnderline: true);
                  setState(() {});
                  _scheduleAutoSave();
                },
                textColor: textColor,
              ),
              _formatToggle(
                label: 'S',
                strike: true,
                active: activeStyle.strike,
                onTap: () {
                  ctrl?.applyStyle(toggleStrike: true);
                  setState(() {});
                  _scheduleAutoSave();
                },
                textColor: textColor,
              ),
              IconButton(
                icon: Icon(
                  Icons.border_color,
                  size: 18,
                  color: activeStyle.highlight
                      ? const Color(0xFFF5B041)
                      : textColor,
                ),
                onPressed: () {
                  ctrl?.applyStyle(toggleHighlight: true);
                  setState(() {});
                  _scheduleAutoSave();
                },
              ),
              IconButton(
                icon: Icon(Icons.format_list_bulleted, size: 20, color: textColor),
                onPressed: () {
                  ctrl?.toggleBulletList();
                  _scheduleAutoSave();
                },
              ),
              IconButton(
                icon: Icon(Icons.format_list_numbered, size: 20, color: textColor),
                onPressed: () {
                  ctrl?.toggleNumberedList();
                  _scheduleAutoSave();
                },
              ),
            ],
          ),
          Row(
            children: [
              Text('T', style: TextStyle(fontSize: 12, color: textColor)),
              Expanded(
                child: Slider(
                  value: activeSize,
                  min: 12,
                  max: 24,
                  divisions: 6,
                  activeColor: const Color(0xFFF5B041),
                  onChanged: (v) {
                    ctrl?.applyStyle(fontSize: v);
                    setState(() {});
                    _scheduleAutoSave();
                  },
                ),
              ),
              Text('T', style: TextStyle(fontSize: 18, color: textColor)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _formatToggle({
    required String label,
    required bool active,
    required VoidCallback onTap,
    required Color textColor,
    bool bold = false,
    bool italic = false,
    bool underline = false,
    bool strike = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFF5B041) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: bold ? FontWeight.bold : FontWeight.w500,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            decoration: TextDecoration.combine([
              if (underline) TextDecoration.underline,
              if (strike) TextDecoration.lineThrough,
            ]),
            color: active ? Colors.white : textColor,
          ),
        ),
      ),
    );
  }

  Widget _buildBottomToolbars(bool isDark, Color iconColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A1A1A) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.grey[850]! : Colors.grey[200]!,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          IconButton(
            tooltip: 'Text formatting',
            icon: Text(
              'T',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: _showFormatBar ? const Color(0xFFF5B041) : iconColor,
              ),
            ),
            onPressed: () => setState(() => _showFormatBar = !_showFormatBar),
          ),
          IconButton(
            tooltip: 'Checklist',
            icon: Icon(Icons.check_box_outlined, color: iconColor),
            onPressed: _toggleChecklistOnFocusedLine,
          ),
          IconButton(
            tooltip: 'Table',
            icon: Icon(Icons.table_chart_outlined, color: iconColor),
            onPressed: _insertOrAddTableRow,
          ),
          IconButton(
            tooltip: 'Reminder',
            icon: Icon(
              Icons.alarm,
              color: _reminderAt != null ? const Color(0xFFF5B041) : iconColor,
            ),
            onPressed: _showReminderSheet,
          ),
          IconButton(
            tooltip: 'Skins',
            icon: Icon(
              Icons.palette_outlined,
              color: _skinId != null ? const Color(0xFFF5B041) : iconColor,
            ),
            onPressed: _showSkinsSheet,
          ),
          IconButton(
            tooltip: 'Delete',
            icon: Icon(Icons.delete_outline, color: iconColor),
            onPressed: _deleteCurrentNote,
          ),
          PopupMenuButton<String>(
            tooltip: 'Share & Save',
            icon: Icon(Icons.share_outlined, color: iconColor),
            onSelected: (value) {
              if (value == 'share_text') {
                _showShareTextSheet();
              } else if (value == 'save_text') {
                _saveAsTextFile();
              } else if (value == 'share_image') {
                _showImagePreviewDialog(saveOnly: false);
              } else if (value == 'save_image') {
                _showImagePreviewDialog(saveOnly: true);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'share_text', child: Text('Share as text')),
              PopupMenuItem(value: 'save_text', child: Text('Save as text')),
              PopupMenuItem(value: 'share_image', child: Text('Share as image')),
              PopupMenuItem(value: 'save_image', child: Text('Save as image')),
            ],
          ),
        ],
      ),
    );
  }
}
