import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/task.dart';

class TasksScreen extends StatefulWidget {
  final VoidCallback onShowSettings;
  final bool isDarkMode;
  final VoidCallback? onStateChanged;

  const TasksScreen({
    super.key,
    required this.onShowSettings,
    required this.isDarkMode,
    this.onStateChanged,
  });

  @override
  State<TasksScreen> createState() => TasksScreenState();
}

class TasksScreenState extends State<TasksScreen> {
  String _searchQuery = '';
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};
  final List<Task> _tasks = [];

  bool get isSelectionMode => _isSelectionMode;
  int get selectedCount => _selectedIds.length;
  bool get isAllSelected {
    final visible = _filteredTasks;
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

  void toggleSelectAll() => _toggleSelectAll(_filteredTasks);
  void pinSelected() => _pinSelectedTasks();
  void deleteSelected() => _confirmDeleteSelectedTasks();
  void openCreate() => _showAddTaskSheet();

  @override
  void initState() {
    super.initState();
    _loadTasks();
  }

  Future<void> _loadTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final tasksString = prefs.getString('saved_tasks');
    if (tasksString != null) {
      try {
        final List<dynamic> decoded = jsonDecode(tasksString) as List<dynamic>;
        setState(() {
          _tasks.clear();
          _tasks.addAll(decoded.map((item) => Task.fromJson(item as Map<String, dynamic>)));
        });
      } catch (e) {
        debugPrint('Error loading tasks: $e');
      }
    }
  }

  Future<void> _saveTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final tasksString = jsonEncode(_tasks.map((task) => task.toJson()).toList());
    await prefs.setString('saved_tasks', tasksString);
  }

  @override
  void dispose() {
    super.dispose();
  }

  List<Task> get _filteredTasks {
    final tasks = _searchQuery.isEmpty
        ? List<Task>.from(_tasks)
        : _tasks.where((task) {
            return task.title.toLowerCase().contains(_searchQuery.toLowerCase());
          }).toList();

    tasks.sort((a, b) {
      if (a.isPinned == b.isPinned) return 0;
      return a.isPinned ? -1 : 1;
    });
    return tasks;
  }

  void _showAddTaskSheet() {
    final titleController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'New Task',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'What needs to be done?',
                    border: InputBorder.none,
                    hintStyle: TextStyle(fontSize: 16),
                  ),
                  style: const TextStyle(fontSize: 16),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () {
                    final title = titleController.text.trim();
                    if (title.isNotEmpty) {
                      setState(() {
                        _tasks.insert(
                          0,
                          Task(
                            id: DateTime.now().millisecondsSinceEpoch.toString(),
                            title: title,
                            isCompleted: false,
                            timestamp: DateTime.now(),
                          ),
                        );
                      });
                      _saveTasks();
                    }
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF5B041),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Save Task', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showEditTaskSheet(Task task) {
    final titleController = TextEditingController(text: task.title);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Edit Task',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'What needs to be done?',
                    border: InputBorder.none,
                    hintStyle: TextStyle(fontSize: 16),
                  ),
                  style: const TextStyle(fontSize: 16),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () {
                    final title = titleController.text.trim();
                    if (title.isNotEmpty) {
                      setState(() {
                        task.title = title;
                      });
                      _saveTasks();
                    }
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF5B041),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Save Changes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _togglePinTask(Task task) {
    setState(() {
      task.isPinned = !task.isPinned;
    });
    _saveTasks();
  }

  void _showTaskActionsSheet(Task task) {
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
                      _showEditTaskSheet(task);
                    },
                  ),
                  ListTile(
                    leading: Icon(
                      task.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                      color: itemColor,
                    ),
                    title: Text(
                      task.isPinned ? 'Unpin' : 'Pin',
                      style: TextStyle(color: itemColor),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _togglePinTask(task);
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
                      if (task.title.trim().isNotEmpty) {
                        SharePlus.instance.share(
                          ShareParams(text: task.title.trim()),
                        );
                      }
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
                      _confirmDeleteTask(task);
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

  void _toggleSelectAll(List<Task> visibleTasks) {
    setState(() {
      if (_selectedIds.length == visibleTasks.length && visibleTasks.isNotEmpty) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(visibleTasks.map((t) => t.id));
      }
    });
    widget.onStateChanged?.call();
  }

  void _pinSelectedTasks() {
    if (_selectedIds.isEmpty) return;
    final selected = _tasks.where((t) => _selectedIds.contains(t.id)).toList();
    final allPinned = selected.every((t) => t.isPinned);
    setState(() {
      for (final task in selected) {
        task.isPinned = !allPinned;
      }
      _isSelectionMode = false;
      _selectedIds.clear();
    });
    _saveTasks();
    widget.onStateChanged?.call();
  }

  void _confirmDeleteSelectedTasks() {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Delete $count ${count == 1 ? 'Task' : 'Tasks'}?'),
          content: Text('Are you sure you want to delete $count selected ${count == 1 ? 'task' : 'tasks'}?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _tasks.removeWhere((item) => _selectedIds.contains(item.id));
                  _isSelectionMode = false;
                  _selectedIds.clear();
                });
                _saveTasks();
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

  void _confirmDeleteTask(Task task) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Delete Task?'),
          content: const Text('Are you sure you want to delete this task?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _tasks.removeWhere((item) => item.id == task.id);
                });
                _saveTasks();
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
    return _buildTasksList();
  }

  Widget _buildTasksList() {
    final tasks = _filteredTasks;
    if (tasks.isEmpty) {
      return Center(
        child: Text(
          _searchQuery.isEmpty ? 'No tasks yet' : 'No matching tasks found',
          style: const TextStyle(color: Colors.grey, fontSize: 16),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      itemCount: tasks.length,
      itemBuilder: (context, index) {
        final task = tasks[index];
        return _buildTaskCard(task);
      },
    );
  }

  Widget _buildTaskCard(Task task) {
    final isDark = widget.isDarkMode;
    final isSelected = _selectedIds.contains(task.id);
    return Padding(
      key: ValueKey(task.id),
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
              onChanged: (_) => _toggleSelection(task.id),
            ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                borderRadius: BorderRadius.circular(12),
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
                      _toggleSelection(task.id);
                    } else {
                      setState(() {
                        task.isCompleted = !task.isCompleted;
                      });
                      _saveTasks();
                    }
                  },
                  onLongPress: () {
                    if (_isSelectionMode) {
                      _toggleSelection(task.id);
                    } else {
                      _showTaskActionsSheet(task);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    child: Row(
                      children: [
                        Checkbox(
                          value: task.isCompleted,
                          activeColor: const Color(0xFFF5B041),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                          onChanged: (value) {
                            setState(() {
                              task.isCompleted = value ?? false;
                            });
                            _saveTasks();
                          },
                        ),
                        Expanded(
                          child: Text(
                            task.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              decoration: task.isCompleted ? TextDecoration.lineThrough : null,
                              color: task.isCompleted
                                  ? (isDark ? Colors.grey[600] : Colors.grey[400])
                                  : (isDark ? Colors.white : Colors.black87),
                            ),
                          ),
                        ),
                        if (task.isPinned) ...[
                          const SizedBox(width: 8),
                          const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: Icon(
                              Icons.push_pin,
                              size: 16,
                              color: Color(0xFFF5B041),
                            ),
                          ),
                        ],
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
