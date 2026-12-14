import 'package:flutter/material.dart';
import 'package:sf6_tracker/core/constants/characters.dart';

class CharacterAvatar extends StatelessWidget {
  final String characterId;
  final double size;
  final bool showBorder;
  final Color? borderColor;

  const CharacterAvatar({
    super.key,
    required this.characterId,
    this.size = 44,
    this.showBorder = true,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final char = Sf6Characters.getById(characterId);
    final color = _getCharacterThemeColor(char.id);
    final assetPath = 'assets/images/characters/${char.id}.png';
    final useFallbackOnly = char.id == 'random' ||
        char.id == 'unknown' ||
        char.id == 'custom' ||
        char.avatarUrl.isEmpty;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        shape: BoxShape.circle,
        border: showBorder
            ? Border.all(
                color: borderColor ?? color.withOpacity(0.85),
                width: size > 40 ? 2.0 : 1.2,
              )
            : null,
        boxShadow: showBorder
            ? [
                BoxShadow(
                  color: color.withOpacity(0.3),
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: ClipOval(
        child: useFallbackOnly
            ? _buildFallbackText(char, color)
            : Image.asset(
                assetPath,
                fit: BoxFit.cover,
                width: size,
                height: size,
                errorBuilder: (context, error, stackTrace) {
                  if (char.avatarUrl.isNotEmpty) {
                    return Image.network(
                      char.avatarUrl,
                      fit: BoxFit.cover,
                      width: size,
                      height: size,
                      errorBuilder: (context, error, stackTrace) {
                        return _buildFallbackText(char, color);
                      },
                    );
                  }
                  return _buildFallbackText(char, color);
                },
              ),
      ),
    );
  }

  Widget _buildFallbackText(Sf6Character char, Color color) {
    if (char.id == 'random') {
      return Center(
        child: Icon(
          Icons.help_outline_rounded,
          color: color,
          size: size * 0.62,
        ),
      );
    }
    if (char.id == 'unknown' || char.shortCode == '?') {
      return Center(
        child: Icon(
          Icons.person_outline,
          color: color,
          size: size * 0.6,
        ),
      );
    }
    return Center(
      child: Text(
        char.shortCode,
        style: TextStyle(
          color: color,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Color _getCharacterThemeColor(String charId) {
    final lower = charId.toLowerCase();
    if (lower == 'random' || lower == 'cha' || lower == '?') return const Color(0xFF00B8D4);
    if (lower == 'unknown' || lower == 'custom') return const Color(0xFF78909C);
    if (lower.contains('ryu')) return const Color(0xFFE53935);
    if (lower.contains('ken')) return const Color(0xFFFF9800);
    if (lower.contains('cammy')) return const Color(0xFF00C853);
    if (lower.contains('luke')) return const Color(0xFF0091EA);
    if (lower.contains('akuma') || lower.contains('gouki')) return const Color(0xFFD50000);
    if (lower == 'ed') return const Color(0xFF7C4DFF);
    if (lower == 'jp') return const Color(0xFF651FFF);
    if (lower.contains('chun')) return const Color(0xFF00ACC1);
    if (lower.contains('zangief')) return const Color(0xFFE53935);
    if (lower.contains('guile')) return const Color(0xFF558B2F);
    if (lower.contains('juri')) return const Color(0xFFD81B60);
    if (lower.contains('rashid')) return const Color(0xFFF9A825);
    if (lower.contains('terry')) return const Color(0xFFFF1744);
    if (lower.contains('mai')) return const Color(0xFFF50057);
    if (lower.contains('elena')) return const Color(0xFF00BFA5);
    if (lower.contains('viper')) return const Color(0xFFFF6D00);
    if (lower.contains('alex')) return const Color(0xFFFF8F00);
    if (lower.contains('yasmine') || lower.contains('yasmin')) return const Color(0xFFAB47BC);
    if (lower.contains('ingrid')) return const Color(0xFFFFB300);
    if (lower.contains('bison') || lower.contains('vega')) return const Color(0xFFB71C1C);
    if (lower.contains('sagat')) return const Color(0xFFEF6C00);
    if (lower == 'aki') return const Color(0xFF8E24AA);
    if (lower == 'arjun') return const Color(0xFFD84315);
    if (lower == 'blanka') return const Color(0xFF43A047);
    if (lower == 'deejay') return const Color(0xFF00897B);
    if (lower == 'dhalsim') return const Color(0xFFFF7043);
    if (lower == 'ehonda') return const Color(0xFF1E88E5);
    if (lower == 'jamie') return const Color(0xFFEC407A);
    if (lower == 'kimberly') return const Color(0xFFFF4081);
    if (lower == 'lily') return const Color(0xFF26A69A);
    if (lower == 'manon') return const Color(0xFF5C6BC0);
    if (lower == 'marisa') return const Color(0xFFD97706);
    return const Color(0xFF78909C);
  }
}
