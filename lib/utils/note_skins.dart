import 'package:flutter/material.dart';

class NoteSkin {
  final String id;
  final String name;
  final Color lightBackground;
  final Color darkBackground;
  final List<Color>? lightGradient;
  final List<Color>? darkGradient;
  final Color? accentColor;

  const NoteSkin({
    required this.id,
    required this.name,
    required this.lightBackground,
    required this.darkBackground,
    this.lightGradient,
    this.darkGradient,
    this.accentColor,
  });

  BoxDecoration decoration({required bool isDark, BorderRadius? borderRadius}) {
    final colors = isDark ? darkGradient : lightGradient;
    if (colors != null && colors.length >= 2) {
      return BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      );
    }
    return BoxDecoration(
      borderRadius: borderRadius,
      color: isDark ? darkBackground : lightBackground,
    );
  }
}

class NoteSkins {
  static const List<NoteSkin> all = [
    NoteSkin(
      id: 'default',
      name: 'Default',
      lightBackground: Colors.white,
      darkBackground: Color(0xFF1E1E1E),
    ),
    NoteSkin(
      id: 'warm_peach',
      name: 'Warm Peach',
      lightBackground: Color(0xFFFFF3E6),
      darkBackground: Color(0xFF2E2219),
      lightGradient: [Color(0xFFFFF6EC), Color(0xFFFFE5CC)],
      darkGradient: [Color(0xFF2E2219), Color(0xFF3A281C)],
      accentColor: Color(0xFFF5B041),
    ),
    NoteSkin(
      id: 'mint_leaf',
      name: 'Mint',
      lightBackground: Color(0xFFEAF7EF),
      darkBackground: Color(0xFF182A20),
      lightGradient: [Color(0xFFF2FBF5), Color(0xFFD8F3E2)],
      darkGradient: [Color(0xFF182A20), Color(0xFF1E3629)],
      accentColor: Color(0xFF4CAF50),
    ),
    NoteSkin(
      id: 'sky_breeze',
      name: 'Sky',
      lightBackground: Color(0xFFE8F4FD),
      darkBackground: Color(0xFF172533),
      lightGradient: [Color(0xFFF1F8FE), Color(0xFFD6ECFC)],
      darkGradient: [Color(0xFF172533), Color(0xFF1D3044)],
      accentColor: Color(0xFF42A5F5),
    ),
    NoteSkin(
      id: 'lavender',
      name: 'Lavender',
      lightBackground: Color(0xFFF3EEFD),
      darkBackground: Color(0xFF251E35),
      lightGradient: [Color(0xFFF8F5FE), Color(0xFFE5DCFB)],
      darkGradient: [Color(0xFF251E35), Color(0xFF302645)],
      accentColor: Color(0xFF9C6ADE),
    ),
    NoteSkin(
      id: 'rose_blush',
      name: 'Blush',
      lightBackground: Color(0xFFFDECEF),
      darkBackground: Color(0xFF331B22),
      lightGradient: [Color(0xFFFEF4F6), Color(0xFFFAD8E0)],
      darkGradient: [Color(0xFF331B22), Color(0xFF40202A)],
      accentColor: Color(0xFFE57373),
    ),
    NoteSkin(
      id: 'lemon_cream',
      name: 'Lemon',
      lightBackground: Color(0xFFFFFBE6),
      darkBackground: Color(0xFF2E2B18),
      lightGradient: [Color(0xFFFFFDF0), Color(0xFFFFF4C2)],
      darkGradient: [Color(0xFF2E2B18), Color(0xFF3B361D)],
      accentColor: Color(0xFFFBC02D),
    ),
  ];

  static NoteSkin getById(String? id) {
    if (id == null) return all.first;
    return all.firstWhere(
      (skin) => skin.id == id,
      orElse: () => all.first,
    );
  }
}
