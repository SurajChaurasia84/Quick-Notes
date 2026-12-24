import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/note.dart';
import '../utils/date_helper.dart';
import '../utils/note_share_helper.dart';
import '../utils/note_skins.dart';
import '../utils/notification_service.dart';
import 'note_editor_screen.dart';

class NotesScreen extends StatefulWidget {
  final VoidCallback onShowSettings;
  final bool isDarkMode;
  final VoidCallback? onStateChanged;

  const NotesScreen({
    super.key,
    required this.onShowSettings,
    required this.isDarkMode,
    this.onStateChanged,
  });

  @override
  State<NotesScreen> createState() => NotesScreenState();
}

class NotesScreenState extends State<NotesScreen> {
  String _searchQuery = '';
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};
  final List<Note> _notes = [];

  bool get isSelectionMode => _isSelectionMode;
  int get selectedCount => _selectedIds.length;
  bool get isAllSelected {
    final visible = _filteredNotes;
    return visible.isNotEmpty && _selectedIds.length == visible.length;
  }

  void setSearchQuery(String query) {
    setState(() {
      _searchQuery = query;
    });
  }

  void setSelectionMode(bool active) {
    setState(() {
      _isSelectionMode = active;
      if (!active) {
        _selectedIds.clear();
      }
    });
    widget.onStateChanged?.call();
  }

  void toggleSelectAll() => _toggleSelectAll(_filteredNotes);
  void pinSelected() => _pinSelectedNotes();
  void deleteSelected() => _confirmDeleteSelectedNotes();
  void openCreate() => _navigateToCreateNote();

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final notesString = prefs.getString('saved_notes');
    if (notesString != null) {
      try {
        final List<dynamic> decoded = jsonDecode(notesString) as List<dynamic>;
        setState(() {
          _notes.clear();
          _notes.addAll(decoded.map((item) => Note.fromJson(item as Map<String, dynamic>)));
        });
      } catch (e) {
        debugPrint('Error loading notes: $e');
      }
    }
  }

  Future<void> _saveNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final notesString = jsonEncode(_notes.map((note) => note.toJson()).toList());
    await prefs.setString('saved_notes', notesString);
  }

  @override
  void dispose() {
    super.dispose();
  }

  List<Note> get _filteredNotes {
    final query = _searchQuery.trim().toLowerCase();
    final notes = query.isEmpty
        ? List<Note>.from(_notes)
        : _notes.where((note) {
            final inTitle = note.title.toLowerCase().contains(query);
            final inContent = note.content.toLowerCase().contains(query);
            final inChecklists = note.checklists.any(
              (item) => item.text.toLowerCase().contains(query),
            );
            final inTable = note.tableRows.any(
              (row) => row.any((cell) => cell.toLowerCase().contains(query)),
            );
            return inTitle || inContent || inChecklists || inTable;
          }).toList();

    notes.sort((a, b) {
      if (a.isPinned == b.isPinned) return 0;
      return a.isPinned ? -1 : 1;
    });
    return notes;
  }

  Future<void> _navigateToCreateNote() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const NoteEditorScreen(),
      ),
    );
    _loadNotes();
  }

  Future<void> _navigateToEditNote(Note note) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => NoteEditorScreen(note: note),
      ),
    );
    _loadNotes();
  }

  void _togglePinNote(Note note) {
    setState(() {
      note.isPinned = !note.isPinned;
    });
    _saveNotes();
  }

  void _showNoteActionsSheet(Note note) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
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
                    leading: Icon(Icons.open_in_new, color: itemColor),
                    title: Text(
                      'Open',
                      style: TextStyle(color: itemColor),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _navigateToEditNote(note);
                    },
                  ),
                  ListTile(
                    leading: Icon(
                      note.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                      color: itemColor,
                    ),
                    title: Text(
                      note.isPinned ? 'Unpin' : 'Pin',
                      style: TextStyle(color: itemColor),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _togglePinNote(note);
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.share_outlined, color: itemColor),
                    title: Text(
                      'Share',
                      style: TextStyle(color: itemColor),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      NoteShareHelper.showNoteShareOptionsSheet(context, note);
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_outline, color: itemColor),
                    title: Text(
                      'Delete',
                      style: TextStyle(color: itemColor),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _confirmDeleteNote(note);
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

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
    widget.onStateChanged?.call();
  }

  void _toggleSelectAll(List<Note> visibleNotes) {
    setState(() {
      if (_selectedIds.length == visibleNotes.length && visibleNotes.isNotEmpty) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(visibleNotes.map((n) => n.id));
      }
    });
    widget.onStateChanged?.call();
  }

  void _pinSelectedNotes() {
    if (_selectedIds.isEmpty) return;
    final selected = _notes.where((n) => _selectedIds.contains(n.id)).toList();
    final allPinned = selected.every((n) => n.isPinned);
    setState(() {
      for (final note in selected) {
        note.isPinned = !allPinned;
      }
      _isSelectionMode = false;
      _selectedIds.clear();
    });
    _saveNotes();
    widget.onStateChanged?.call();
  }

  void _confirmDeleteSelectedNotes() {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Delete $count ${count == 1 ? 'Note' : 'Notes'}?'),
          content: Text('Are you sure you want to delete $count selected ${count == 1 ? 'note' : 'notes'}?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                for (final id in _selectedIds) {
                  NotificationService.instance.cancelNoteReminder(id);
                }
                setState(() {
                  _notes.removeWhere((item) => _selectedIds.contains(item.id));
                  _isSelectionMode = false;
                  _selectedIds.clear();
                });
                _saveNotes();
                widget.onStateChanged?.call();
                Navigator.pop(context);
              },
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  void _confirmDeleteNote(Note note) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Delete Note?'),
          content: const Text('Are you sure you want to delete this note?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                NotificationService.instance.cancelNoteReminder(note.id);
                setState(() {
                  _notes.removeWhere((item) => item.id == note.id);
                });
                _saveNotes();
                Navigator.pop(context);
              },
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _buildNotesList();
  }

  Widget _buildNotesList() {
    final notes = _filteredNotes;
    if (notes.isEmpty) {
      return Center(
        child: Text(
          _searchQuery.isEmpty ? 'No notes yet' : 'No matching notes found',
          style: const TextStyle(color: Colors.grey, fontSize: 16),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      itemCount: notes.length,
      itemBuilder: (context, index) {
        final note = notes[index];
        return _buildNoteCard(note);
      },
    );
  }

  Widget _buildNoteCard(Note note) {
    final isDark = widget.isDarkMode;
    final isSelected = _selectedIds.contains(note.id);
    final skin = NoteSkins.getById(note.skinId);
    final previewText = note.content.isNotEmpty
        ? note.content
        : (note.checklists.isNotEmpty
            ? '${note.checklists.first.isChecked ? "☑" : "☐"} ${note.checklists.first.text}'
            : '');

    return Padding(
      key: ValueKey(note.id),
      padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
      child: Row(
        children: [
          if (_isSelectionMode)
            Checkbox(
              value: isSelected,
              activeColor: const Color(0xFFF5B041),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
              onChanged: (_) => _toggleSelection(note.id),
            ),
          Expanded(
            child: Container(
              decoration: skin.decoration(
                isDark: isDark,
                borderRadius: BorderRadius.circular(12),
              ).copyWith(
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    if (_isSelectionMode) {
                      _toggleSelection(note.id);
                    } else {
                      _navigateToEditNote(note);
                    }
                  },
                  onLongPress: () {
                    if (_isSelectionMode) {
                      _toggleSelection(note.id);
                    } else {
                      _showNoteActionsSheet(note);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                note.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                            ),
                            if (note.isPinned) ...[
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.push_pin,
                                size: 16,
                                color: Color(0xFFF5B041),
                              ),
                            ],
                          ],
                        ),
                        if (previewText.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            previewText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              formatTimestamp(note.timestamp),
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? Colors.grey[500] : Colors.grey[500],
                              ),
                            ),
                            if (note.isBookmarked) ...[
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.bookmark,
                                size: 13,
                                color: Color(0xFFF5B041),
                              ),
                            ],
                            if (note.reminderAt != null) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.alarm,
                                size: 13,
                                color: note.reminderAt!.isBefore(DateTime.now())
                                    ? Colors.grey
                                    : const Color(0xFFF5B041),
                              ),
                            ],
                            if (note.checklists.isNotEmpty ||
                              note.content.contains('☐ ') ||
                              note.content.contains('☑ ')) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.check_circle_outline,
                                size: 13,
                                color: isDark ? Colors.grey[400] : Colors.grey[600],
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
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
