import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/notes_screen.dart';
import 'screens/tasks_screen.dart';
import 'screens/settings_screen.dart';
import 'utils/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.init();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  ThemeMode _themeMode = ThemeMode.light;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool('is_dark_theme') ?? false;
    setState(() {
      _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    });
  }

  Future<void> toggleTheme(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_dark_theme', isDark);
    setState(() {
      _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quick Notes',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF6F6F6),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF6F6F6),
          elevation: 0,
          scrolledUnderElevation: 0,
          iconTheme: IconThemeData(color: Colors.black87),
          titleTextStyle: TextStyle(
            color: Colors.black87,
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121212),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF121212),
          elevation: 0,
          scrolledUnderElevation: 0,
          iconTheme: IconThemeData(color: Colors.white),
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      home: HomeScreen(
        isDarkMode: _themeMode == ThemeMode.dark,
        onThemeChanged: toggleTheme,
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final bool isDarkMode;
  final ValueChanged<bool> onThemeChanged;

  const HomeScreen({
    super.key,
    required this.isDarkMode,
    required this.onThemeChanged,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  bool _isSearching = false;
  late final PageController _pageController;
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey<NotesScreenState> _notesKey = GlobalKey<NotesScreenState>();
  final GlobalKey<TasksScreenState> _tasksKey = GlobalKey<TasksScreenState>();

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _showSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          isDarkMode: widget.isDarkMode,
          onThemeChanged: widget.onThemeChanged,
        ),
      ),
    );
  }

  void _onTabChanged(int index) {
    _notesKey.currentState?.setSelectionMode(false);
    _tasksKey.currentState?.setSelectionMode(false);
    if (_isSearching) {
      _searchController.clear();
      _notesKey.currentState?.setSearchQuery('');
      _tasksKey.currentState?.setSearchQuery('');
    }
    setState(() {
      _currentIndex = index;
      _isSearching = false;
    });
  }

  void _updateSearch(String query) {
    if (_currentIndex == 0) {
      _notesKey.currentState?.setSearchQuery(query);
    } else {
      _tasksKey.currentState?.setSearchQuery(query);
    }
    setState(() {});
  }

  void _enterSelectionMode() {
    setState(() {
      _isSearching = false;
      _searchController.clear();
    });
    if (_currentIndex == 0) {
      _notesKey.currentState?.setSearchQuery('');
      _notesKey.currentState?.setSelectionMode(true);
    } else {
      _tasksKey.currentState?.setSearchQuery('');
      _tasksKey.currentState?.setSelectionMode(true);
    }
  }

  void _exitSelectionMode() {
    _notesKey.currentState?.setSelectionMode(false);
    _tasksKey.currentState?.setSelectionMode(false);
    setState(() {});
  }

  bool get _isSelectionMode => _currentIndex == 0
      ? (_notesKey.currentState?.isSelectionMode ?? false)
      : (_tasksKey.currentState?.isSelectionMode ?? false);

  int get _selectedCount => _currentIndex == 0
      ? (_notesKey.currentState?.selectedCount ?? 0)
      : (_tasksKey.currentState?.selectedCount ?? 0);

  bool get _isAllSelected => _currentIndex == 0
      ? (_notesKey.currentState?.isAllSelected ?? false)
      : (_tasksKey.currentState?.isAllSelected ?? false);

  PreferredSizeWidget _buildSharedAppBar(bool isDark) {
    final iconColor = isDark ? Colors.white : Colors.black87;

    if (_isSelectionMode) {
      final count = _selectedCount;
      return AppBar(
        leading: IconButton(
          icon: Icon(Icons.close, color: iconColor),
          onPressed: _exitSelectionMode,
        ),
        title: Text(
          '$count',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: iconColor,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              _isAllSelected ? Icons.deselect : Icons.select_all,
              color: iconColor,
            ),
            tooltip: 'Select All',
            onPressed: () {
              if (_currentIndex == 0) {
                _notesKey.currentState?.toggleSelectAll();
              } else {
                _tasksKey.currentState?.toggleSelectAll();
              }
              setState(() {});
            },
          ),
          IconButton(
            icon: Icon(Icons.push_pin_outlined, color: iconColor),
            tooltip: 'Pin / Unpin',
            onPressed: count == 0
                ? null
                : () {
                    if (_currentIndex == 0) {
                      _notesKey.currentState?.pinSelected();
                    } else {
                      _tasksKey.currentState?.pinSelected();
                    }
                  },
          ),
          IconButton(
            icon: Icon(
              Icons.delete_outline,
              color: count == 0 ? Colors.grey : Colors.red,
            ),
            tooltip: 'Delete',
            onPressed: count == 0
                ? null
                : () {
                    if (_currentIndex == 0) {
                      _notesKey.currentState?.deleteSelected();
                    } else {
                      _tasksKey.currentState?.deleteSelected();
                    }
                  },
          ),
          const SizedBox(width: 4),
        ],
      );
    }

    if (_isSearching) {
      return AppBar(
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: iconColor),
          onPressed: () {
            _searchController.clear();
            _updateSearch('');
            setState(() => _isSearching = false);
            FocusScope.of(context).unfocus();
          },
        ),
        title: TextField(
          controller: _searchController,
          autofocus: true,
          onChanged: _updateSearch,
          style: TextStyle(color: iconColor, fontSize: 18),
          decoration: InputDecoration(
            hintText: _currentIndex == 0 ? 'Search notes...' : 'Search tasks...',
            hintStyle: TextStyle(
              color: isDark ? Colors.grey[500] : Colors.grey[600],
            ),
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              icon: Icon(Icons.clear, color: iconColor),
              onPressed: () {
                _searchController.clear();
                _updateSearch('');
              },
            ),
        ],
      );
    }

    return AppBar(
      title: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: Align(
          key: ValueKey(_currentIndex),
          alignment: Alignment.centerLeft,
          child: Text(_currentIndex == 0 ? 'Notes' : 'Tasks'),
        ),
      ),
      actions: [
        IconButton(
          icon: Icon(Icons.check_box_outlined, color: iconColor),
          tooltip: 'Select',
          onPressed: _enterSelectionMode,
        ),
        IconButton(
          icon: Icon(Icons.search, color: iconColor),
          tooltip: 'Search',
          onPressed: () => setState(() => _isSearching = true),
        ),
        PopupMenuButton<String>(
          icon: Icon(Icons.more_vert, color: iconColor),
          position: PopupMenuPosition.under,
          offset: const Offset(-14, -4),
          menuPadding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          onSelected: (value) {
            if (value == 'settings') {
              _showSettings();
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'settings',
              height: 50,
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('Settings'),
            ),
          ],
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkMode;

    return PopScope(
      canPop: _currentIndex == 0 && !_isSearching && !_isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_isSelectionMode) {
          _exitSelectionMode();
        } else if (_isSearching) {
          _searchController.clear();
          _updateSearch('');
          setState(() => _isSearching = false);
        } else if (_currentIndex != 0) {
          _pageController.animateToPage(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      },
      child: Scaffold(
        appBar: _buildSharedAppBar(isDark),
        body: PageView(
          controller: _pageController,
          onPageChanged: _onTabChanged,
          children: [
            NotesScreen(
              key: _notesKey,
              onShowSettings: _showSettings,
              isDarkMode: isDark,
              onStateChanged: () {
                if (mounted) setState(() {});
              },
            ),
            TasksScreen(
              key: _tasksKey,
              onShowSettings: _showSettings,
              isDarkMode: isDark,
              onStateChanged: () {
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
        floatingActionButton: _isSelectionMode
            ? null
            : FloatingActionButton(
                heroTag: 'home_add_fab',
                onPressed: () {
                  if (_currentIndex == 0) {
                    _notesKey.currentState?.openCreate();
                  } else {
                    _tasksKey.currentState?.openCreate();
                  }
                },
                backgroundColor: const Color(0xFFF5B041),
                shape: const CircleBorder(),
                child: const Icon(Icons.add, color: Colors.white, size: 28),
              ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) {
              _pageController.animateToPage(
                index,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
              );
            },
            backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
            selectedItemColor: const Color(0xFFF5B041),
            unselectedItemColor: isDark ? Colors.grey[600] : Colors.grey[400],
            selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold),
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.description_outlined),
                activeIcon: Icon(Icons.description),
                label: 'Notes',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.task_alt_outlined),
                activeIcon: Icon(Icons.task_alt),
                label: 'Tasks',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
