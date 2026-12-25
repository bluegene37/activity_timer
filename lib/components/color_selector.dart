import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

class ColorSelector extends StatefulWidget {
  const ColorSelector({
    super.key,
    required this.selectedColor,
    required this.onColorSelected,
  });

  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  @override
  State<ColorSelector> createState() => _ColorSelectorState();
}

class _ColorSelectorState extends State<ColorSelector> {
  late Color _selectedColor;
  final ScrollController _scrollController = ScrollController();

  // Apple System & Fitness Color Palette
  static const List<Color> _colorOptions = [
    AppTheme.iosOrange,
    AppTheme.iosBlue,
    AppTheme.iosGreen,
    AppTheme.iosMint,
    AppTheme.iosTeal,
    AppTheme.iosIndigo,
    AppTheme.iosPurple,
    AppTheme.iosPink,
    AppTheme.iosRed,
    AppTheme.iosYellow,
    Color(0xFF3333A3), // Classic deep indigo
    Color(0xFF607D8B), // Slate gray
  ];

  // Gene - Nov, 14, 2026: Human-readable accent color names for WCAG screen reader labeling.
  static const List<String> _colorNames = [
    'Orange',
    'Blue',
    'Green',
    'Mint',
    'Teal',
    'Indigo',
    'Purple',
    'Pink',
    'Red',
    'Yellow',
    'Deep Indigo',
    'Slate Gray',
  ];

  @override
  void initState() {
    super.initState();
    _selectedColor = widget.selectedColor;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToSelectedColor();
    });
  }

  void _scrollToSelectedColor() {
    final index = _colorOptions.indexWhere(
      (color) => color.toARGB32() == _selectedColor.toARGB32(),
    );
    if (index != -1 && _scrollController.hasClients) {
      final offset = index * 52.0;
      _scrollController.animateTo(
        offset,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  // Gene - Dec, 25, 2026: replaced by AppTheme.onColor for contrast-safe checkmark ink
  // bool _isLightColor(Color color) {
  //   return color.computeLuminance() > 0.5;
  // }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedBorderColor = isDark ? Colors.white : const Color(0xFF1C1C1E);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Gene - Dec, 25, 2026: bump strip height to 54 so 48dp swatch hit targets fit cleanly
        // SizedBox(
        //   height: 52,
        SizedBox(
          height: 54,
          child: ListView.builder(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            itemCount: _colorOptions.length,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            itemBuilder: (context, index) {
              final color = _colorOptions[index];
              final isSelected = color.toARGB32() == _selectedColor.toARGB32();
              // Gene - Dec, 25, 2026: use AppTheme.onColor so checkmarks pass contrast on mint, green, and orange
              // final iconColor =
              //     _isLightColor(color) ? Colors.black : Colors.white;
              final iconColor = AppTheme.onColor(color);

              // Gene - Nov, 14, 2026: Wrap color swatch in Semantics(button: true, selected, label) so WCAG labeledTapTargetGuideline and screen readers identify each swatch.
              // return GestureDetector(
              //   onTap: () {
              //     HapticFeedback.selectionClick();
              //     setState(() {
              //       _selectedColor = color;
              //     });
              //     widget.onColorSelected(color);
              //   },
              //   child: Container(
              //     width: 44,
              //     height: 44,
              //     margin: const EdgeInsets.symmetric(
              //       horizontal: 5,
              //       vertical: 4,
              //     ),
              //     decoration: BoxDecoration(
              //       color: color,
              //       shape: BoxShape.circle,
              //       border: Border.all(
              //         color: isSelected ? Colors.white : Colors.transparent,
              //         width: 2.5,
              //       ),
              //       boxShadow: [
              //         BoxShadow(
              //           color: color.withValues(alpha: isSelected ? 0.45 : 0.2),
              //           blurRadius: isSelected ? 8 : 4,
              //           offset: const Offset(0, 2),
              //         ),
              //       ],
              //     ),
              //     child:
              //         isSelected
              //             ? Icon(Icons.check, color: iconColor, size: 20)
              //             : null,
              //   ),
              // );
              // Gene - Dec, 25, 2026: keep InkWell in semantics tree for VoiceOver/TalkBack activation, use contrasting selection ring, and keep 48dp touch target
              // return Semantics(
              //   button: true,
              //   selected: isSelected,
              //   label: '${_colorNames[index]} accent color',
              //   excludeSemantics: true,
              //   child: Material(
              //     type: MaterialType.transparency,
              //     child: InkWell(
              //       customBorder: const CircleBorder(),
              //       onTap: () {
              //         HapticFeedback.selectionClick();
              //         setState(() {
              //           _selectedColor = color;
              //         });
              //         widget.onColorSelected(color);
              //       },
              //       child: Container(
              //         width: 44,
              //         height: 44,
              //         margin: const EdgeInsets.symmetric(
              //           horizontal: 5,
              //           vertical: 4,
              //         ),
              //         decoration: BoxDecoration(
              //           color: color,
              //           shape: BoxShape.circle,
              //           border: Border.all(
              //             color: isSelected ? Colors.white : Colors.transparent,
              //             width: 2.5,
              //           ),
              //           boxShadow: [
              //             BoxShadow(
              //               color: color.withValues(
              //                 alpha: isSelected ? 0.45 : 0.2,
              //               ),
              //               blurRadius: isSelected ? 8 : 4,
              //               offset: const Offset(0, 2),
              //             ),
              //           ],
              //         ),
              //         child:
              //             isSelected
              //                 ? Icon(Icons.check, color: iconColor, size: 20)
              //                 : null,
              //       ),
              //     ),
              //   ),
              // );
              return Semantics(
                button: true,
                selected: isSelected,
                label: '${_colorNames[index]} accent color',
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _selectedColor = color;
                      });
                      widget.onColorSelected(color);
                    },
                    child: ExcludeSemantics(
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color:
                                    isSelected
                                        ? selectedBorderColor
                                        : Colors.transparent,
                                width: 2.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: color.withValues(
                                    alpha: isSelected ? 0.45 : 0.2,
                                  ),
                                  blurRadius: isSelected ? 8 : 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child:
                                isSelected
                                    ? Icon(
                                      Icons.check,
                                      color: iconColor,
                                      size: 20,
                                    )
                                    : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Swipe horizontally to choose an accent color',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
