import 'package:flutter/material.dart';
import '../models/note.dart';

class RichTextEditingController extends TextEditingController {
  List<NoteStyleSpan> spans;
  NoteStyleSpan typingStyle;
  bool _internalUpdate = false;

  RichTextEditingController({
    super.text,
    List<NoteStyleSpan>? spans,
  })  : spans = spans?.map((s) => s.copyWith()).toList() ?? [],
        typingStyle = NoteStyleSpan(start: 0, end: 0);

  static final RegExp _numberedPrefixRegex = RegExp(r'^(\d+)\.\s');
  static const String uncheckedPrefix = '☐ ';
  static const String checkedPrefix = '☑ ';

  @override
  set value(TextEditingValue newValue) {
    if (_internalUpdate) {
      super.value = newValue;
      return;
    }

    final oldText = value.text;
    final newText = newValue.text;

    if (oldText != newText) {
      // Find common prefix & suffix to compute exact edit range
      int prefix = 0;
      final minLen = oldText.length < newText.length ? oldText.length : newText.length;
      while (prefix < minLen && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
        prefix++;
      }
      int oldSuffix = oldText.length;
      int newSuffix = newText.length;
      while (oldSuffix > prefix &&
          newSuffix > prefix &&
          oldText.codeUnitAt(oldSuffix - 1) == newText.codeUnitAt(newSuffix - 1)) {
        oldSuffix--;
        newSuffix--;
      }

      final deletedLen = oldSuffix - prefix;
      final insertedLen = newSuffix - prefix;
      final insertedText = newText.substring(prefix, prefix + insertedLen);

      _adjustSpansForEdit(prefix, deletedLen, insertedLen);

      // Handle Enter key for bullet & numbered list continuation
      if (deletedLen == 0 && insertedText == '\n') {
        final newlinePos = (newValue.selection.isValid && newValue.selection.baseOffset > 0)
            ? newValue.selection.baseOffset - 1
            : prefix;
        final handled = _handleListNewline(newValue, newlinePos);
        if (handled != null) {
          _internalUpdate = true;
          super.value = handled;
          _internalUpdate = false;
          return;
        }
      }

      // Handle Backspace on empty bullet ("• ") or numbered ("1. ") prefix
      if (deletedLen == 1 && insertedLen == 0) {
        final handled = _handleListBackspace(newValue, prefix);
        if (handled != null) {
          _internalUpdate = true;
          super.value = handled;
          _internalUpdate = false;
          return;
        }
      }
    } else if (newValue.selection != value.selection &&
        newValue.selection.isValid &&
        newValue.selection.isCollapsed) {
      final oldPos = value.selection.isValid ? value.selection.baseOffset : 0;
      final newPos = newValue.selection.baseOffset;
      final cleaned = _clearEmptyListPrefixIfLineChanged(
        newValue.text,
        oldPos,
        newPos,
      );
      if (cleaned != null) {
        _internalUpdate = true;
        super.value = cleaned;
        _internalUpdate = false;
        typingStyle = _styleAtOffset(cleaned.selection.baseOffset);
        return;
      }
      // Sync typingStyle with character just before cursor
      typingStyle = _styleAtOffset(newPos);
    }

    super.value = newValue;
  }

  void _adjustSpansForEdit(int editStart, int deletedLen, int insertedLen) {
    final editEnd = editStart + deletedLen;
    final delta = insertedLen - deletedLen;
    final updated = <NoteStyleSpan>[];

    for (final s in spans) {
      if (s.end <= editStart) {
        updated.add(s);
      } else if (s.start >= editEnd) {
        updated.add(s.copyWith(start: s.start + delta, end: s.end + delta));
      } else {
        // Overlaps edit
        final newStart = s.start < editStart ? s.start : editStart;
        final newEnd = s.end > editEnd ? s.end + delta : editStart + insertedLen;
        if (newEnd > newStart) {
          updated.add(s.copyWith(start: newStart, end: newEnd));
        }
      }
    }

    if (insertedLen > 0 && !typingStyle.isEmpty) {
      updated.add(typingStyle.copyWith(start: editStart, end: editStart + insertedLen));
    }

    spans = _normalizeSpans(updated);
  }

  TextEditingValue? _handleListNewline(TextEditingValue newValue, int newlinePos) {
    final text = newValue.text;
    final prevLineStart = newlinePos == 0
        ? 0
        : text.lastIndexOf('\n', newlinePos - 1) + 1;
    final prevLine = text.substring(prevLineStart, newlinePos);

    if (prevLine.startsWith(uncheckedPrefix) || prevLine.startsWith(checkedPrefix)) {
      final body = prevLine.substring(2);
      if (body.trim().isEmpty) {
        final updatedText = text.replaceRange(prevLineStart, newlinePos + 1, '');
        _adjustSpansForEdit(prevLineStart, (newlinePos + 1) - prevLineStart, 0);
        return TextEditingValue(
          text: updatedText,
          selection: TextSelection.collapsed(offset: prevLineStart),
        );
      } else {
        final insertAt = newlinePos + 1;
        final updatedText = text.replaceRange(insertAt, insertAt, uncheckedPrefix);
        _adjustSpansForEdit(insertAt, 0, uncheckedPrefix.length);
        return TextEditingValue(
          text: updatedText,
          selection: TextSelection.collapsed(offset: insertAt + uncheckedPrefix.length),
        );
      }
    }

    if (prevLine.startsWith('• ')) {
      final body = prevLine.substring(2);
      if (body.trim().isEmpty) {
        // Empty bullet line -> remove bullet & newline
        final updatedText = text.replaceRange(prevLineStart, newlinePos + 1, '');
        _adjustSpansForEdit(prevLineStart, (newlinePos + 1) - prevLineStart, 0);
        return TextEditingValue(
          text: updatedText,
          selection: TextSelection.collapsed(offset: prevLineStart),
        );
      } else {
        const prefix = '• ';
        final insertAt = newlinePos + 1;
        final updatedText = text.replaceRange(insertAt, insertAt, prefix);
        _adjustSpansForEdit(insertAt, 0, prefix.length);
        return TextEditingValue(
          text: updatedText,
          selection: TextSelection.collapsed(offset: insertAt + prefix.length),
        );
      }
    }

    final match = _numberedPrefixRegex.firstMatch(prevLine);
    if (match != null) {
      final currentNum = int.tryParse(match.group(1)!) ?? 1;
      final prefixLen = match.group(0)!.length;
      final body = prevLine.substring(prefixLen);
      if (body.trim().isEmpty) {
        // Empty numbered line -> remove number prefix & newline
        final updatedText = text.replaceRange(prevLineStart, newlinePos + 1, '');
        _adjustSpansForEdit(prevLineStart, (newlinePos + 1) - prevLineStart, 0);
        return _renumberLists(updatedText, prevLineStart);
      } else {
        final nextPrefix = '${currentNum + 1}. ';
        final insertAt = newlinePos + 1;
        final updatedText = text.replaceRange(insertAt, insertAt, nextPrefix);
        _adjustSpansForEdit(insertAt, 0, nextPrefix.length);
        return _renumberLists(updatedText, insertAt + nextPrefix.length);
      }
    }

    return null;
  }

  TextEditingValue? _handleListBackspace(TextEditingValue newValue, int deletePos) {
    final text = newValue.text;
    final lineStart = deletePos == 0
        ? 0
        : text.lastIndexOf('\n', deletePos - 1) + 1;
    final lineEndIdx = text.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
    final line = text.substring(lineStart, lineEnd);

    // If backspacing the space after "•", remove "•" completely
    if (line == '•') {
      final updatedText = text.replaceRange(lineStart, lineEnd, '');
      _adjustSpansForEdit(lineStart, lineEnd - lineStart, 0);
      return TextEditingValue(
        text: updatedText,
        selection: TextSelection.collapsed(offset: lineStart),
      );
    }

    // If backspacing the space after "1.", "2.", etc., remove "N." completely
    if (RegExp(r'^\d+\.$').hasMatch(line)) {
      final updatedText = text.replaceRange(lineStart, lineEnd, '');
      _adjustSpansForEdit(lineStart, lineEnd - lineStart, 0);
      return _renumberLists(updatedText, lineStart);
    }

    return null;
  }

  TextEditingValue _renumberLists(String text, int cursorOffset) {
    final lines = text.split('\n');
    final buf = StringBuffer();
    int offset = 0;
    int newCursor = cursorOffset;
    int expectedNum = 1;
    bool inList = false;

    for (int i = 0; i < lines.length; i++) {
      if (i > 0) {
        buf.write('\n');
        offset += 1;
      }
      final line = lines[i];
      final match = _numberedPrefixRegex.firstMatch(line);
      if (match != null) {
        final oldPrefix = match.group(0)!;
        final newPrefix = '${inList ? expectedNum : 1}. ';
        expectedNum = (inList ? expectedNum : 1) + 1;
        inList = true;

        if (oldPrefix != newPrefix) {
          final delta = newPrefix.length - oldPrefix.length;
          _adjustSpansForEdit(offset, oldPrefix.length, newPrefix.length);
          if (newCursor > offset) {
            newCursor = (newCursor + delta).clamp(0, text.length + delta);
          }
          final updatedLine = '$newPrefix${line.substring(oldPrefix.length)}';
          buf.write(updatedLine);
          offset += updatedLine.length;
          continue;
        }
      } else {
        inList = false;
        expectedNum = 1;
      }
      buf.write(line);
      offset += line.length;
    }

    final resultText = buf.toString();
    return TextEditingValue(
      text: resultText,
      selection: TextSelection.collapsed(
        offset: newCursor.clamp(0, resultText.length),
      ),
    );
  }

  TextEditingValue? _clearEmptyListPrefixIfLineChanged(
    String text,
    int oldPos,
    int newPos,
  ) {
    if (text.isEmpty) return null;
    final clampedOld = oldPos.clamp(0, text.length);
    final oldLineStart = clampedOld == 0
        ? 0
        : text.lastIndexOf('\n', clampedOld - 1) + 1;
    final oldLineEndIdx = text.indexOf('\n', oldLineStart);
    final oldLineEnd = oldLineEndIdx == -1 ? text.length : oldLineEndIdx;

    final clampedNew = newPos.clamp(0, text.length);
    final newLineStart = clampedNew == 0
        ? 0
        : text.lastIndexOf('\n', clampedNew - 1) + 1;

    if (oldLineStart == newLineStart) return null;

    final oldLine = text.substring(oldLineStart, oldLineEnd);
    final isEmptyBullet = oldLine == '• ';
    final isEmptyNumber = RegExp(r'^\d+\.\s$').hasMatch(oldLine);
    if (!isEmptyBullet && !isEmptyNumber) return null;

    final removeStart = (oldLineEnd < text.length)
        ? oldLineStart
        : (oldLineStart > 0 ? oldLineStart - 1 : 0);
    final removeEnd = (oldLineEnd < text.length)
        ? oldLineEnd + 1
        : oldLineEnd;

    final updatedText = text.replaceRange(removeStart, removeEnd, '');
    final removedLen = removeEnd - removeStart;
    _adjustSpansForEdit(removeStart, removedLen, 0);
    final adjustedCursor = newPos > removeStart
        ? (newPos - removedLen).clamp(0, updatedText.length)
        : newPos.clamp(0, updatedText.length);

    if (isEmptyNumber) {
      return _renumberLists(updatedText, adjustedCursor);
    }
    return TextEditingValue(
      text: updatedText,
      selection: TextSelection.collapsed(offset: adjustedCursor),
    );
  }

  /// Removes any empty "• " or "1. " lines when the field loses focus.
  void clearEmptyListLines() {
    final text = value.text;
    if (text.isEmpty) return;
    final lines = text.split('\n');
    bool changed = false;
    for (int i = lines.length - 1; i >= 0; i--) {
      if (lines[i] == '• ' || RegExp(r'^\d+\.\s$').hasMatch(lines[i])) {
        lines.removeAt(i);
        changed = true;
      }
    }
    if (!changed) return;
    final renumbered = _renumberLists(lines.join('\n'), value.selection.baseOffset);
    _internalUpdate = true;
    super.value = renumbered;
    _internalUpdate = false;
  }

  void toggleChecklist() {
    final text = value.text;
    final pos = value.selection.isValid ? value.selection.baseOffset : text.length;
    final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
    final lineEndIdx = text.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
    final line = text.substring(lineStart, lineEnd);

    String newText;
    int newCursor = pos;

    if (line.startsWith(uncheckedPrefix) || line.startsWith(checkedPrefix)) {
      newText = text.replaceRange(lineStart, lineStart + 2, '');
      _adjustSpansForEdit(lineStart, 2, 0);
      newCursor = (pos - 2).clamp(lineStart, newText.length);
    } else if (line.startsWith('• ')) {
      newText = text.replaceRange(lineStart, lineStart + 2, uncheckedPrefix);
      _adjustSpansForEdit(lineStart, 2, 2);
      newCursor = pos.clamp(lineStart, newText.length);
    } else {
      final match = _numberedPrefixRegex.firstMatch(line);
      if (match != null) {
        final oldLen = match.group(0)!.length;
        newText = text.replaceRange(lineStart, lineStart + oldLen, uncheckedPrefix);
        _adjustSpansForEdit(lineStart, oldLen, 2);
        newCursor = (pos - oldLen + 2).clamp(lineStart, newText.length);
      } else {
        newText = text.replaceRange(lineStart, lineStart, uncheckedPrefix);
        _adjustSpansForEdit(lineStart, 0, 2);
        newCursor = (pos + 2).clamp(lineStart, newText.length);
      }
    }

    final renumbered = _renumberLists(newText, newCursor);
    _internalUpdate = true;
    super.value = renumbered;
    _internalUpdate = false;
  }

  /// Toggles ☐ <-> ☑ if the cursor was tapped on the checkbox prefix of a line.
  bool toggleCheckboxAtTap() {
    final sel = value.selection;
    if (!sel.isValid || !sel.isCollapsed) return false;
    final text = value.text;
    final pos = sel.baseOffset;
    final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
    if (pos > lineStart + 2) return false;

    final line = text.substring(lineStart);
    if (line.startsWith(uncheckedPrefix)) {
      final newText = text.replaceRange(lineStart, lineStart + 1, '☑');
      _internalUpdate = true;
      super.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: lineStart + 2),
      );
      _internalUpdate = false;
      return true;
    } else if (line.startsWith(checkedPrefix)) {
      final newText = text.replaceRange(lineStart, lineStart + 1, '☐');
      _internalUpdate = true;
      super.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: lineStart + 2),
      );
      _internalUpdate = false;
      return true;
    }
    return false;
  }

  void toggleBulletList() {
    final text = value.text;
    final pos = value.selection.isValid ? value.selection.baseOffset : text.length;
    final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
    final lineEndIdx = text.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
    final line = text.substring(lineStart, lineEnd);

    String newText;
    int newCursor = pos;

    if (line.startsWith('• ')) {
      newText = text.replaceRange(lineStart, lineStart + 2, '');
      _adjustSpansForEdit(lineStart, 2, 0);
      newCursor = (pos - 2).clamp(lineStart, newText.length);
    } else if (line.startsWith(uncheckedPrefix) || line.startsWith(checkedPrefix)) {
      newText = text.replaceRange(lineStart, lineStart + 2, '• ');
      _adjustSpansForEdit(lineStart, 2, 2);
      newCursor = pos.clamp(lineStart, newText.length);
    } else {
      final match = _numberedPrefixRegex.firstMatch(line);
      if (match != null) {
        final oldLen = match.group(0)!.length;
        newText = text.replaceRange(lineStart, lineStart + oldLen, '• ');
        _adjustSpansForEdit(lineStart, oldLen, 2);
        newCursor = (pos - oldLen + 2).clamp(lineStart, newText.length);
      } else {
        newText = text.replaceRange(lineStart, lineStart, '• ');
        _adjustSpansForEdit(lineStart, 0, 2);
        newCursor = (pos + 2).clamp(lineStart, newText.length);
      }
    }

    final renumbered = _renumberLists(newText, newCursor);
    _internalUpdate = true;
    super.value = renumbered;
    _internalUpdate = false;
  }

  void toggleNumberedList() {
    final text = value.text;
    final pos = value.selection.isValid ? value.selection.baseOffset : text.length;
    final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
    final lineEndIdx = text.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
    final line = text.substring(lineStart, lineEnd);

    String newText;
    int newCursor = pos;

    final match = _numberedPrefixRegex.firstMatch(line);
    if (match != null) {
      final oldLen = match.group(0)!.length;
      newText = text.replaceRange(lineStart, lineStart + oldLen, '');
      _adjustSpansForEdit(lineStart, oldLen, 0);
      newCursor = (pos - oldLen).clamp(lineStart, newText.length);
    } else {
      // Determine next number from previous line if it is numbered
      int nextNum = 1;
      if (lineStart > 1) {
        final prevLineStart = text.lastIndexOf('\n', lineStart - 2) + 1;
        final prevLine = text.substring(prevLineStart, lineStart - 1);
        final prevMatch = _numberedPrefixRegex.firstMatch(prevLine);
        if (prevMatch != null) {
          nextNum = (int.tryParse(prevMatch.group(1)!) ?? 0) + 1;
        }
      }
      final prefix = '$nextNum. ';

      if (line.startsWith('• ') ||
          line.startsWith(uncheckedPrefix) ||
          line.startsWith(checkedPrefix)) {
        newText = text.replaceRange(lineStart, lineStart + 2, prefix);
        _adjustSpansForEdit(lineStart, 2, prefix.length);
        newCursor = (pos - 2 + prefix.length).clamp(lineStart, newText.length);
      } else {
        newText = text.replaceRange(lineStart, lineStart, prefix);
        _adjustSpansForEdit(lineStart, 0, prefix.length);
        newCursor = (pos + prefix.length).clamp(lineStart, newText.length);
      }
    }

    final renumbered = _renumberLists(newText, newCursor);
    _internalUpdate = true;
    super.value = renumbered;
    _internalUpdate = false;
  }

  NoteStyleSpan _styleAtOffset(int offset) {
    final probe = offset > 0 ? offset - 1 : 0;
    for (final s in spans) {
      if (probe >= s.start && probe < s.end) {
        return s.copyWith(start: 0, end: 0);
      }
    }
    return NoteStyleSpan(start: 0, end: 0);
  }

  NoteStyleSpan get currentStyle {
    final sel = value.selection;
    if (!sel.isValid) return typingStyle;
    if (sel.isCollapsed) {
      final text = value.text;
      final pos = sel.baseOffset.clamp(0, text.length);
      final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
      final lineEndIdx = text.indexOf('\n', lineStart);
      final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
      if (lineEnd > lineStart) {
        for (final s in spans) {
          if (s.start < lineEnd && s.end > lineStart) {
            return s.copyWith(start: 0, end: 0);
          }
        }
      }
      return typingStyle;
    }
    for (final s in spans) {
      if (s.start < sel.end && s.end > sel.start) {
        return s.copyWith(start: 0, end: 0);
      }
    }
    return NoteStyleSpan(start: 0, end: 0);
  }

  void applyStyle({
    bool toggleBold = false,
    bool toggleItalic = false,
    bool toggleUnderline = false,
    bool toggleStrike = false,
    bool toggleHighlight = false,
    double? fontSize,
  }) {
    final sel = value.selection;
    final text = value.text;
    int selStart;
    int selEnd;

    if (!sel.isValid || sel.isCollapsed) {
      // Apply to the current line/paragraph if it has text
      final pos = sel.isValid ? sel.baseOffset.clamp(0, text.length) : text.length;
      final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
      final lineEndIdx = text.indexOf('\n', lineStart);
      final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;

      if (lineEnd <= lineStart) {
        typingStyle = typingStyle.copyWith(
          bold: toggleBold ? !typingStyle.bold : typingStyle.bold,
          italic: toggleItalic ? !typingStyle.italic : typingStyle.italic,
          underline: toggleUnderline ? !typingStyle.underline : typingStyle.underline,
          strike: toggleStrike ? !typingStyle.strike : typingStyle.strike,
          highlight: toggleHighlight ? !typingStyle.highlight : typingStyle.highlight,
          fontSize: fontSize ?? typingStyle.fontSize,
        );
        notifyListeners();
        return;
      }
      selStart = lineStart;
      selEnd = lineEnd;
    } else {
      selStart = sel.start;
      selEnd = sel.end;
    }

    final base = currentStyle;
    final targetBold = toggleBold ? !base.bold : null;
    final targetItalic = toggleItalic ? !base.italic : null;
    final targetUnderline = toggleUnderline ? !base.underline : null;
    final targetStrike = toggleStrike ? !base.strike : null;
    final targetHighlight = toggleHighlight ? !base.highlight : null;

    typingStyle = base.copyWith(
      bold: targetBold ?? base.bold,
      italic: targetItalic ?? base.italic,
      underline: targetUnderline ?? base.underline,
      strike: targetStrike ?? base.strike,
      highlight: targetHighlight ?? base.highlight,
      fontSize: fontSize ?? base.fontSize,
    );

    // Collect split points
    final points = <int>{selStart, selEnd};
    for (final s in spans) {
      points.add(s.start);
      points.add(s.end);
    }
    final sorted = points.toList()..sort();

    final rebuilt = <NoteStyleSpan>[];
    for (int i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (a >= b) continue;

      NoteStyleSpan? existing;
      for (final s in spans) {
        if (s.start <= a && s.end >= b) {
          existing = s;
          break;
        }
      }

      final insideSel = a >= selStart && b <= selEnd;
      if (insideSel) {
        final s = (existing ?? NoteStyleSpan(start: a, end: b)).copyWith(
          start: a,
          end: b,
          bold: targetBold,
          italic: targetItalic,
          underline: targetUnderline,
          strike: targetStrike,
          highlight: targetHighlight,
          fontSize: fontSize,
        );
        if (!s.isEmpty) rebuilt.add(s);
      } else if (existing != null) {
        rebuilt.add(existing.copyWith(start: a, end: b));
      }
    }

    spans = _normalizeSpans(rebuilt);
    notifyListeners();
  }

  List<NoteStyleSpan> _normalizeSpans(List<NoteStyleSpan> input) {
    final filtered = input.where((s) => s.end > s.start && !s.isEmpty).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    if (filtered.isEmpty) return [];

    final merged = <NoteStyleSpan>[filtered.first];
    for (int i = 1; i < filtered.length; i++) {
      final prev = merged.last;
      final curr = filtered[i];
      if (prev.end == curr.start && prev.sameStyle(curr)) {
        merged[merged.length - 1] = prev.copyWith(end: curr.end);
      } else {
        merged.add(curr);
      }
    }
    return merged;
  }

  void restoreState(String newText, List<NoteStyleSpan> newSpans) {
    _internalUpdate = true;
    spans = newSpans.map((s) => s.copyWith()).toList();
    super.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
    _internalUpdate = false;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = value.text;
    if (text.isEmpty || spans.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final points = <int>{0, text.length};
    for (final s in spans) {
      final start = s.start.clamp(0, text.length);
      final end = s.end.clamp(0, text.length);
      if (end > start) {
        points.add(start);
        points.add(end);
      }
    }
    final sorted = points.toList()..sort();

    final children = <InlineSpan>[];
    for (int i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (a >= b) continue;

      NoteStyleSpan? matched;
      for (final s in spans) {
        if (s.start <= a && s.end >= b) {
          matched = s;
          break;
        }
      }

      TextStyle segmentStyle = style ?? const TextStyle();
      if (matched != null) {
        segmentStyle = segmentStyle.copyWith(
          fontSize: matched.fontSize ?? segmentStyle.fontSize,
          fontWeight: matched.bold ? FontWeight.bold : segmentStyle.fontWeight,
          fontStyle: matched.italic ? FontStyle.italic : segmentStyle.fontStyle,
          decoration: TextDecoration.combine([
            if (matched.underline) TextDecoration.underline,
            if (matched.strike) TextDecoration.lineThrough,
          ]),
          backgroundColor: matched.highlight
              ? const Color(0xFFF5B041).withValues(alpha: 0.35)
              : segmentStyle.backgroundColor,
        );
      }

      children.add(TextSpan(text: text.substring(a, b), style: segmentStyle));
    }

    return TextSpan(style: style, children: children);
  }
}
