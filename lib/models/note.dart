class ChecklistItem {
  String text;
  bool isChecked;

  ChecklistItem({
    required this.text,
    this.isChecked = false,
  });

  Map<String, dynamic> toJson() => {
        'text': text,
        'isChecked': isChecked,
      };

  factory ChecklistItem.fromJson(Map<String, dynamic> json) => ChecklistItem(
        text: json['text'] as String? ?? '',
        isChecked: json['isChecked'] as bool? ?? false,
      );
}

class NoteStyleSpan {
  int start;
  int end;
  bool bold;
  bool italic;
  bool underline;
  bool strike;
  bool highlight;
  double? fontSize;

  NoteStyleSpan({
    required this.start,
    required this.end,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.highlight = false,
    this.fontSize,
  });

  bool get isEmpty =>
      !bold && !italic && !underline && !strike && !highlight && fontSize == null;

  NoteStyleSpan copyWith({
    int? start,
    int? end,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    bool? highlight,
    double? fontSize,
    bool clearFontSize = false,
  }) {
    return NoteStyleSpan(
      start: start ?? this.start,
      end: end ?? this.end,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strike: strike ?? this.strike,
      highlight: highlight ?? this.highlight,
      fontSize: clearFontSize ? null : (fontSize ?? this.fontSize),
    );
  }

  bool sameStyle(NoteStyleSpan other) =>
      bold == other.bold &&
      italic == other.italic &&
      underline == other.underline &&
      strike == other.strike &&
      highlight == other.highlight &&
      fontSize == other.fontSize;

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'bold': bold,
        'italic': italic,
        'underline': underline,
        'strike': strike,
        'highlight': highlight,
        'fontSize': fontSize,
      };

  factory NoteStyleSpan.fromJson(Map<String, dynamic> json) => NoteStyleSpan(
        start: json['start'] as int? ?? 0,
        end: json['end'] as int? ?? 0,
        bold: json['bold'] as bool? ?? false,
        italic: json['italic'] as bool? ?? false,
        underline: json['underline'] as bool? ?? false,
        strike: json['strike'] as bool? ?? false,
        highlight: json['highlight'] as bool? ?? false,
        fontSize: (json['fontSize'] as num?)?.toDouble(),
      );
}

class Note {
  final String id;
  String title;
  String content;
  DateTime timestamp;
  bool isPinned;
  bool isBookmarked;
  String? skinId;
  DateTime? reminderAt;
  double fontSize;
  bool isBold;
  bool isItalic;
  bool isUnderline;
  bool isStrikethrough;
  bool isHighlighted;
  List<NoteStyleSpan> styleSpans;
  List<ChecklistItem> checklists;
  List<List<String>> tableRows;

  Note({
    required this.id,
    required this.title,
    required this.content,
    required this.timestamp,
    this.isPinned = false,
    this.isBookmarked = false,
    this.skinId,
    this.reminderAt,
    this.fontSize = 15.0,
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.isStrikethrough = false,
    this.isHighlighted = false,
    List<NoteStyleSpan>? styleSpans,
    List<ChecklistItem>? checklists,
    List<List<String>>? tableRows,
  })  : styleSpans = styleSpans ?? [],
        checklists = checklists ?? [],
        tableRows = tableRows ?? [];

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'timestamp': timestamp.toIso8601String(),
      'isPinned': isPinned,
      'isBookmarked': isBookmarked,
      'skinId': skinId,
      'reminderAt': reminderAt?.toIso8601String(),
      'fontSize': fontSize,
      'isBold': isBold,
      'isItalic': isItalic,
      'isUnderline': isUnderline,
      'isStrikethrough': isStrikethrough,
      'isHighlighted': isHighlighted,
      'styleSpans': styleSpans.map((s) => s.toJson()).toList(),
      'checklists': checklists.map((c) => c.toJson()).toList(),
      'tableRows': tableRows,
    };
  }

  factory Note.fromJson(Map<String, dynamic> json) {
    final rawSpans = json['styleSpans'] as List<dynamic>?;
    final rawChecklists = json['checklists'] as List<dynamic>?;
    final rawTable = json['tableRows'] as List<dynamic>?;

    return Note(
      id: json['id'] as String,
      title: json['title'] as String,
      content: json['content'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      isPinned: json['isPinned'] as bool? ?? false,
      isBookmarked: json['isBookmarked'] as bool? ?? false,
      skinId: json['skinId'] as String?,
      reminderAt: json['reminderAt'] != null
          ? DateTime.tryParse(json['reminderAt'] as String)
          : null,
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 15.0,
      isBold: json['isBold'] as bool? ?? false,
      isItalic: json['isItalic'] as bool? ?? false,
      isUnderline: json['isUnderline'] as bool? ?? false,
      isStrikethrough: json['isStrikethrough'] as bool? ?? false,
      isHighlighted: json['isHighlighted'] as bool? ?? false,
      styleSpans: rawSpans
              ?.map((e) => NoteStyleSpan.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      checklists: rawChecklists
              ?.map((e) => ChecklistItem.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      tableRows: rawTable
              ?.map((row) => (row as List<dynamic>).map((cell) => cell.toString()).toList())
              .toList() ??
          [],
    );
  }
}
