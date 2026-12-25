import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../components/alarm_sound_picker.dart';
import '../models/activity_timer.dart';
import '../models/alarm_sound.dart';
import '../models/interval_phase.dart';
import '../theme/app_theme.dart';
import '../utils/time_format.dart';

class EditTimerScreen extends StatefulWidget {
  const EditTimerScreen({super.key, required this.timer, this.isNew = false});

  final ActivityTimer timer;
  final bool isNew;

  @override
  State<EditTimerScreen> createState() => _EditTimerScreenState();
}

class _EditTimerScreenState extends State<EditTimerScreen> {
  late TextEditingController _nameController;
  late TextEditingController _descriptionController;
  late int _hours;
  late int _minutes;
  late int _seconds;
  late IntervalPhase _phase;
  // Gene - Dec, 6, 2026: track optional custom icon key ('none' hides icon, null uses phase default)
  String? _iconName;
  AlarmSound? _selectedAlarmSound;
  // Gene - Nov, 14, 2026: Track inline name validation error so cleared/blank timer names show clear feedback instead of silently overwriting.
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.timer.name);
    _descriptionController = TextEditingController(
      text: widget.timer.description ?? '',
    );
    _selectedAlarmSound = widget.timer.alarmSound;
    _phase = widget.timer.phase;
    _iconName = widget.timer.iconName;

    final int totalSeconds = widget.timer.durationInSeconds;
    _hours = totalSeconds ~/ 3600;
    _minutes = (totalSeconds % 3600) ~/ 60;
    _seconds = totalSeconds % 60;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  String _formatDuration() {
    final parts = [
      if (_hours > 0) '$_hours hr',
      if (_minutes > 0 || (_hours > 0 && _seconds > 0)) '$_minutes min',
    ];

    if (_seconds > 0 || parts.isEmpty) {
      parts.add('$_seconds sec');
    }

    return parts.join(' ');
  }

  void _showTimePickerDialog() {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        int hours = _hours;
        int minutes = _minutes;
        int seconds = _seconds;

        // Gene - Nov, 14, 2026: Replace fixed height 250 with scrollable Responsive Column and isExpanded dropdowns so SetDurationDialog never overflows on 320pt or 1.5x/2.0x text scales.
        // return AlertDialog(
        //   shape: RoundedRectangleBorder(
        //     borderRadius: BorderRadius.circular(18),
        //   ),
        //   title: const Text('Set Duration'),
        //   content: StatefulBuilder(
        //     builder: (BuildContext context, StateSetter setState) {
        //       return SizedBox(
        //         height: 250,
        //         child: Column(
        //           children: [
        //             Row(
        //               children: [
        //                 Expanded(
        //                   child: Column(
        //                     crossAxisAlignment: CrossAxisAlignment.center,
        //                     children: [
        //                       const Text('Hours'),
        //                       const SizedBox(height: 8),
        //                       DropdownButtonFormField<int>(
        //                         initialValue: hours,
        //                         decoration: InputDecoration(
        //                           border: OutlineInputBorder(
        //                             borderRadius: BorderRadius.circular(10),
        //                           ),
        //                           contentPadding: const EdgeInsets.symmetric(
        //                             horizontal: 10,
        //                             vertical: 8,
        //                           ),
        //                         ),
        //                         items:
        //                             List.generate(24, (index) => index)
        //                                 .map(
        //                                   (hour) => DropdownMenuItem<int>(
        //                                     value: hour,
        //                                     child: Text(hour.toString()),
        //                                   ),
        //                                 )
        //                                 .toList(),
        //                         onChanged: (value) {
        //                           if (value != null) {
        //                             setState(() => hours = value);
        //                           }
        //                         },
        //                       ),
        //                     ],
        //                   ),
        //                 ),
        //                 const SizedBox(width: 8),
        //                 Expanded(
        //                   child: Column(
        //                     crossAxisAlignment: CrossAxisAlignment.center,
        //                     children: [
        //                       const Text('Minutes'),
        //                       const SizedBox(height: 8),
        //                       DropdownButtonFormField<int>(
        //                         initialValue: minutes,
        //                         decoration: InputDecoration(
        //                           border: OutlineInputBorder(
        //                             borderRadius: BorderRadius.circular(10),
        //                           ),
        //                           contentPadding: const EdgeInsets.symmetric(
        //                             horizontal: 10,
        //                             vertical: 8,
        //                           ),
        //                         ),
        //                         items:
        //                             List.generate(60, (index) => index)
        //                                 .map(
        //                                   (minute) => DropdownMenuItem<int>(
        //                                     value: minute,
        //                                     child: Text(minute.toString()),
        //                                   ),
        //                                 )
        //                                 .toList(),
        //                         onChanged: (value) {
        //                           if (value != null) {
        //                             setState(() => minutes = value);
        //                           }
        //                         },
        //                       ),
        //                     ],
        //                   ),
        //                 ),
        //                 const SizedBox(width: 8),
        //                 Expanded(
        //                   child: Column(
        //                     crossAxisAlignment: CrossAxisAlignment.center,
        //                     children: [
        //                       const Text('Seconds'),
        //                       const SizedBox(height: 8),
        //                       DropdownButtonFormField<int>(
        //                         initialValue: seconds,
        //                         decoration: InputDecoration(
        //                           border: OutlineInputBorder(
        //                             borderRadius: BorderRadius.circular(10),
        //                           ),
        //                           contentPadding: const EdgeInsets.symmetric(
        //                             horizontal: 10,
        //                             vertical: 8,
        //                           ),
        //                         ),
        //                         items:
        //                             List.generate(60, (index) => index)
        //                                 .map(
        //                                   (second) => DropdownMenuItem<int>(
        //                                     value: second,
        //                                     child: Text(second.toString()),
        //                                   ),
        //                                 )
        //                                 .toList(),
        //                         onChanged: (value) {
        //                           if (value != null) {
        //                             setState(() => seconds = value);
        //                           }
        //                         },
        //                       ),
        //                     ],
        //                   ),
        //                 ),
        //               ],
        //             ),
        //             const SizedBox(height: 16),
        //             Text(
        //               'Total: ${_formatTimeValue(hours)}:${_formatTimeValue(minutes)}:${_formatTimeValue(seconds)}',
        //               style: Theme.of(context).textTheme.titleMedium?.copyWith(
        //                 fontWeight: FontWeight.w700,
        //               ),
        //             ),
        //           ],
        //         ),
        //       );
        //     },
        //   ),
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text('Set Duration'),
          content: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const Text(
                                'Hours',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<int>(
                                initialValue: hours,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                ),
                                items:
                                    List.generate(24, (index) => index)
                                        .map(
                                          (hour) => DropdownMenuItem<int>(
                                            value: hour,
                                            child: Text(
                                              hour.toString(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => hours = value);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const Text(
                                'Minutes',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<int>(
                                initialValue: minutes,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                ),
                                items:
                                    List.generate(60, (index) => index)
                                        .map(
                                          (minute) => DropdownMenuItem<int>(
                                            value: minute,
                                            child: Text(
                                              minute.toString(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => minutes = value);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const Text(
                                'Seconds',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<int>(
                                initialValue: seconds,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                ),
                                items:
                                    List.generate(60, (index) => index)
                                        .map(
                                          (second) => DropdownMenuItem<int>(
                                            value: second,
                                            child: Text(
                                              second.toString(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => seconds = value);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Total: ${_formatTimeValue(hours)}:${_formatTimeValue(minutes)}:${_formatTimeValue(seconds)}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _hours = hours;
                  _minutes = minutes;
                  _seconds = seconds;
                });
                Navigator.pop(context);
              },
              child: const Text(
                'Set',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  // Gene - Dec, 6, 2026: resolve active icon and show icon picker sheet with No Icon + custom choices
  IconData? get _resolvedIcon {
    if (_iconName == TimerIcons.noneKey) return null;
    if (_iconName != null) {
      return TimerIcons.byKey(_iconName)?.icon ?? _phase.icon;
    }
    return _phase.icon;
  }

  String get _resolvedIconLabel {
    if (_iconName == TimerIcons.noneKey) return 'No Icon';
    if (_iconName != null) {
      final match = TimerIcons.byKey(_iconName);
      if (match != null) return match.label;
    }
    return _phase.icon == null ? 'No Icon' : '${_phase.displayName} (Default)';
  }

  Future<void> _showIconPickerSheet() async {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = _phase.isNone ? colorScheme.primary : _phase.defaultColor;
    final readableAccent = AppTheme.readableAccent(accent, isDark: isDark);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.cardBackground(isDark: isDark),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.72;
        final isNoIconSelected = _resolvedIcon == null;

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Select Icon',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close icon picker',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: Icon(
                          CupertinoIcons.xmark,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Explicit No Icon option so users can keep steps blank.
                  // Gene - Dec, 25, 2026: expose selected state semantics on No Icon option
                  Semantics(
                    button: true,
                    selected: isNoIconSelected,
                    child: InkWell(
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          _iconName = _phase.isNone ? null : TimerIcons.noneKey;
                        });
                        Navigator.pop(sheetContext);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color:
                              isNoIconSelected
                                  ? accent.withValues(alpha: 0.14)
                                  : theme.scaffoldBackgroundColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color:
                                isNoIconSelected
                                    ? accent
                                    : AppTheme.separator(isDark: isDark),
                            width: isNoIconSelected ? 1.4 : 0.8,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.hide_source,
                              size: 18,
                              color:
                                  isNoIconSelected
                                      ? readableAccent
                                      : colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'No Icon',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color:
                                      isNoIconSelected
                                          ? readableAccent
                                          : colorScheme.onSurface,
                                ),
                              ),
                            ),
                            if (isNoIconSelected)
                              Icon(
                                CupertinoIcons.checkmark_alt,
                                size: 18,
                                color: readableAccent,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!_phase.isNone && _iconName != null) ...[
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() => _iconName = null);
                        Navigator.pop(sheetContext);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: theme.scaffoldBackgroundColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.separator(isDark: isDark),
                            width: 0.8,
                          ),
                        ),
                        child: Row(
                          children: [
                            if (_phase.icon != null) ...[
                              Icon(
                                _phase.icon,
                                size: 18,
                                color: readableAccent,
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: Text(
                                'Use ${_phase.displayName} Default',
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Flexible(
                    child: GridView.builder(
                      shrinkWrap: true,
                      itemCount: TimerIcons.all.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 1.0,
                          ),
                      itemBuilder: (context, index) {
                        final option = TimerIcons.all[index];
                        final isSelected =
                            _iconName == option.key ||
                            (_iconName == null &&
                                !_phase.isNone &&
                                _phase.icon == option.icon);
                        // Gene - Dec, 25, 2026: keep InkWell in semantics tree so screen readers can activate icon tiles
                        // return Semantics(
                        //   button: true,
                        //   selected: isSelected,
                        //   label: option.label,
                        //   excludeSemantics: true,
                        //   child: Tooltip(
                        //     message: option.label,
                        //     child: InkWell(
                        //       onTap: () {
                        //         unawaited(HapticFeedback.selectionClick());
                        //         setState(() => _iconName = option.key);
                        //         Navigator.pop(sheetContext);
                        //       },
                        //       borderRadius: BorderRadius.circular(12),
                        //       child: Container(
                        return Semantics(
                          button: true,
                          selected: isSelected,
                          label: option.label,
                          child: Tooltip(
                            message: option.label,
                            excludeFromSemantics: true,
                            child: InkWell(
                              onTap: () {
                                unawaited(HapticFeedback.selectionClick());
                                setState(() => _iconName = option.key);
                                Navigator.pop(sheetContext);
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: ExcludeSemantics(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        isSelected
                                            ? accent.withValues(alpha: 0.16)
                                            : theme.scaffoldBackgroundColor,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color:
                                          isSelected
                                              ? accent
                                              : AppTheme.separator(
                                                isDark: isDark,
                                              ),
                                      width: isSelected ? 1.4 : 0.8,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        option.icon,
                                        size: 22,
                                        color:
                                            isSelected
                                                ? readableAccent
                                                : colorScheme.onSurface,
                                      ),
                                      const SizedBox(height: 4),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          option.label,
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight:
                                                isSelected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                            color:
                                                isSelected
                                                    ? readableAccent
                                                    : colorScheme
                                                        .onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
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

  Future<void> _selectAlarmSound() async {
    final choice = await showAlarmSoundPicker(
      context,
      selected: _selectedAlarmSound,
      allowDefault: true,
      title: 'Select Alarm Sound',
    );
    if (choice != null) {
      setState(() => _selectedAlarmSound = choice.sound);
    }
  }

  String _formatTimeValue(int value) {
    return value.toString().padLeft(2, '0');
  }

  // Gene - Nov, 14, 2026: Reject blank/whitespace Timer Name on Save and surface inline validation feedback instead of silently reverting to 'Timer'.
  // void _saveTimer() {
  //   final totalSeconds = (_hours * 3600) + (_minutes * 60) + _seconds;
  //   if (totalSeconds <= 0) {
  //     ScaffoldMessenger.of(context).showSnackBar(
  //       const SnackBar(
  //         content: Text('Timer duration must be greater than 0 seconds'),
  //       ),
  //     );
  //     return;
  //   }
  //
  //   final updatedTimer = widget.timer.copyWith(
  //     name: _nameController.text.isNotEmpty ? _nameController.text : 'Timer',
  //     durationInSeconds: totalSeconds,
  //     description:
  //         _descriptionController.text.isEmpty
  //             ? null
  //             : _descriptionController.text,
  //     alarmSoundName: _selectedAlarmSound?.name,
  //     phase: _phase,
  //   );
  //
  //   Navigator.pop(context, updatedTimer);
  // }
  void _saveTimer() {
    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      setState(() => _nameError = 'Please enter a timer name');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a timer name')),
      );
      return;
    }

    final totalSeconds = (_hours * 3600) + (_minutes * 60) + _seconds;
    if (totalSeconds <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Timer duration must be greater than 0 seconds'),
        ),
      );
      return;
    }

    final trimmedDesc = _descriptionController.text.trim();
    // Gene - Dec, 6, 2026: persist custom iconName (or clear to null) alongside phase
    // final updatedTimer = widget.timer.copyWith(
    //   name: trimmedName,
    //   durationInSeconds: totalSeconds,
    //   description: trimmedDesc.isEmpty ? null : trimmedDesc,
    //   alarmSoundName: _selectedAlarmSound?.name,
    //   phase: _phase,
    // );
    final updatedTimer = widget.timer.copyWith(
      name: trimmedName,
      durationInSeconds: totalSeconds,
      description: trimmedDesc.isEmpty ? null : trimmedDesc,
      alarmSoundName: _selectedAlarmSound?.name,
      phase: _phase,
      iconName: _iconName,
      clearIconName: _iconName == null,
    );

    Navigator.pop(context, updatedTimer);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        // Gene - Nov, 14, 2026: Added Back tooltip for WCAG labeledTapTargetGuideline compliance.
        // leading: IconButton(
        //   icon: Icon(
        //     CupertinoIcons.chevron_back,
        //     color: colorScheme.onSurface,
        //     size: 22,
        //   ),
        //   onPressed: () => Navigator.pop(context),
        // ),
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(
            CupertinoIcons.chevron_back,
            color: colorScheme.onSurface,
            size: 22,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.isNew ? 'Add Timer' : 'Edit Timer',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: () {
              unawaited(HapticFeedback.selectionClick());
              _saveTimer();
            },
            child: Text(
              'SAVE',
              style: TextStyle(
                // Gene - Dec, 25, 2026: keep SAVE label contrast-safe on light and dark themes
                // color: colorScheme.primary,
                color: AppTheme.readableAccent(
                  colorScheme.primary,
                  isDark: isDark,
                ),
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(
            left: 20,
            right: 20,
            top: 14,
            bottom: 32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Phase Selector
              Text(
                'Interval Phase',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                // Gene - Dec, 6, 2026: include empty None option first in phase selector and add custom Icon picker below it
                // child: Row(
                //   children:
                //       IntervalPhase.values.map((phase) {
                //         final isSelected = _phase == phase;
                //         return Expanded(
                //           child: InkWell(
                //             onTap: () {
                //               unawaited(HapticFeedback.selectionClick());
                //               setState(() => _phase = phase);
                //             },
                //             borderRadius: BorderRadius.circular(10),
                //             child: Container(
                //               padding: const EdgeInsets.symmetric(
                //                 horizontal: 2,
                //                 vertical: 10,
                //               ),
                //               decoration: BoxDecoration(
                //                 color:
                //                     isSelected
                //                         ? phase.defaultColor.withValues(
                //                           alpha: 0.18,
                //                         )
                //                         : Colors.transparent,
                //                 borderRadius: BorderRadius.circular(10),
                //                 border:
                //                     isSelected
                //                         ? Border.all(
                //                           color: phase.defaultColor,
                //                           width: 1.2,
                //                         )
                //                         : null,
                //               ),
                //               child: Builder(
                //                 builder: (context) {
                //                   final accentFg = AppTheme.readableAccent(
                //                     phase.defaultColor,
                //                     isDark: isDark,
                //                   );
                //                   return Column(
                //                     children: [
                //                       Icon(
                //                         phase.icon,
                //                         size: 18,
                //                         color:
                //                             isSelected
                //                                 ? accentFg
                //                                 : colorScheme.onSurfaceVariant,
                //                       ),
                //                       const SizedBox(height: 4),
                //                       FittedBox(
                //                         fit: BoxFit.scaleDown,
                //                         child: Text(
                //                           phase.displayName,
                //                           maxLines: 1,
                //                           softWrap: false,
                //                           overflow: TextOverflow.ellipsis,
                //                           style: TextStyle(
                //                             fontSize: 11,
                //                             fontWeight:
                //                                 isSelected
                //                                     ? FontWeight.w700
                //                                     : FontWeight.normal,
                //                             color:
                //                                 isSelected
                //                                     ? accentFg
                //                                     : colorScheme
                //                                         .onSurfaceVariant,
                //                           ),
                //                         ),
                //                       ),
                //                     ],
                //                   );
                //                 },
                //               ),
                //             ),
                //           ),
                //         );
                //       }).toList(),
                // ),
                child: Row(
                  children:
                      IntervalPhase.editorOrder.map((phase) {
                        final isSelected = _phase == phase;
                        final chipColor =
                            phase.isNone
                                ? colorScheme.primary
                                : phase.defaultColor;
                        return Expanded(
                          // Gene - Dec, 25, 2026: expose selected state semantics on phase selector chips
                          child: Semantics(
                            button: true,
                            selected: isSelected,
                            child: InkWell(
                              onTap: () {
                                unawaited(HapticFeedback.selectionClick());
                                setState(() => _phase = phase);
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      isSelected
                                          ? chipColor.withValues(alpha: 0.18)
                                          : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  border:
                                      isSelected
                                          ? Border.all(
                                            color: chipColor,
                                            width: 1.2,
                                          )
                                          : null,
                                ),
                                child: Builder(
                                  builder: (context) {
                                    final accentFg = AppTheme.readableAccent(
                                      chipColor,
                                      isDark: isDark,
                                    );
                                    return Column(
                                      children: [
                                        Icon(
                                          phase.icon ??
                                              Icons.remove_circle_outline,
                                          size: 18,
                                          color:
                                              isSelected
                                                  ? accentFg
                                                  : colorScheme
                                                      .onSurfaceVariant,
                                        ),
                                        const SizedBox(height: 4),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            phase.displayName,
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight:
                                                  isSelected
                                                      ? FontWeight.w700
                                                      : FontWeight.normal,
                                              color:
                                                  isSelected
                                                      ? accentFg
                                                      : colorScheme
                                                          .onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                ),
              ),
              const SizedBox(height: 20),

              // Optional Icon Selector
              Text(
                'Icon',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  unawaited(_showIconPickerSheet());
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBackground(isDark: isDark),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.separator(isDark: isDark),
                      width: 0.8,
                    ),
                  ),
                  child: Builder(
                    builder: (context) {
                      final activeIcon = _resolvedIcon;
                      final iconAccent =
                          _phase.isNone
                              ? colorScheme.primary
                              : _phase.defaultColor;
                      return Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color:
                                  activeIcon != null
                                      ? iconAccent.withValues(alpha: 0.15)
                                      : theme.scaffoldBackgroundColor,
                              shape: BoxShape.circle,
                              border:
                                  activeIcon == null
                                      ? Border.all(
                                        color: AppTheme.separator(
                                          isDark: isDark,
                                        ),
                                        width: 0.8,
                                      )
                                      : null,
                            ),
                            child: Icon(
                              activeIcon ?? Icons.hide_source,
                              size: 16,
                              color:
                                  activeIcon != null
                                      ? AppTheme.readableAccent(
                                        iconAccent,
                                        isDark: isDark,
                                      )
                                      : colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _resolvedIconLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            CupertinoIcons.chevron_right,
                            color: colorScheme.onSurfaceVariant,
                            size: 16,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 22),

              Text(
                'Timer Name',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              // Gene - Nov, 14, 2026: Clear inline name error on typing and display inline validation error text below Timer Name field.
              // DecoratedBox(
              //   decoration: BoxDecoration(
              //     color: AppTheme.cardBackground(isDark: isDark),
              //     borderRadius: BorderRadius.circular(12),
              //     border: Border.all(
              //       color: AppTheme.separator(isDark: isDark),
              //       width: 0.8,
              //     ),
              //   ),
              //   child: TextField(
              //     controller: _nameController,
              //     decoration: const InputDecoration(
              //       hintText: 'e.g. Sprint, Rest, Work Block',
              //       filled: false,
              //       border: InputBorder.none,
              //       contentPadding: EdgeInsets.symmetric(
              //         horizontal: 14,
              //         vertical: 14,
              //       ),
              //     ),
              //   ),
              // ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color:
                        _nameError != null
                            ? colorScheme.error
                            : AppTheme.separator(isDark: isDark),
                    width: _nameError != null ? 1.2 : 0.8,
                  ),
                ),
                child: TextField(
                  controller: _nameController,
                  onChanged: (value) {
                    if (_nameError != null && value.trim().isNotEmpty) {
                      setState(() => _nameError = null);
                    }
                  },
                  decoration: const InputDecoration(
                    hintText: 'e.g. Sprint, Rest, Work Block',
                    filled: false,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              if (_nameError != null) ...[
                const SizedBox(height: 6),
                // Gene - Dec, 25, 2026: announce inline name validation error to screen readers
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Text(
                    _nameError!,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),

              Text(
                'Duration',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  _showTimePickerDialog();
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBackground(isDark: isDark),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.separator(isDark: isDark),
                      width: 0.8,
                    ),
                  ),
                  // Gene - Nov, 14, 2026: Wrap duration text in Expanded so wide text scales never overflow horizontally.
                  // child: Row(
                  //   mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  //   children: [
                  //     Text(
                  //       _formatDuration(),
                  //       style: textTheme.titleMedium?.copyWith(
                  //         fontWeight: FontWeight.w700,
                  //       ),
                  //     ),
                  //     Icon(
                  //       CupertinoIcons.clock,
                  //       color: colorScheme.primary,
                  //       size: 20,
                  //     ),
                  //   ],
                  // ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Gene - Dec, 25, 2026: allow 2 lines so long durations don't clip at 2.0x text scale
                      Expanded(
                        child: Text(
                          _formatDuration(),
                          // maxLines: 1,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        CupertinoIcons.clock,
                        color: AppTheme.readableAccent(
                          colorScheme.primary,
                          isDark: isDark,
                        ),
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              Text(
                'Quick Presets',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),

              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildQuickDurationButton(15, colorScheme, textTheme, isDark),
                  _buildQuickDurationButton(20, colorScheme, textTheme, isDark),
                  _buildQuickDurationButton(30, colorScheme, textTheme, isDark),
                  _buildQuickDurationButton(45, colorScheme, textTheme, isDark),
                  _buildQuickDurationButton(60, colorScheme, textTheme, isDark),
                  _buildQuickDurationButton(
                    120,
                    colorScheme,
                    textTheme,
                    isDark,
                  ),
                  _buildQuickDurationButton(
                    300,
                    colorScheme,
                    textTheme,
                    isDark,
                  ),
                  _buildQuickDurationButton(
                    1500,
                    colorScheme,
                    textTheme,
                    isDark,
                  ),
                ],
              ),
              const SizedBox(height: 22),

              Text(
                'Custom Alarm Sound',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  _selectAlarmSound();
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBackground(isDark: isDark),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.separator(isDark: isDark),
                      width: 0.8,
                    ),
                  ),
                  // Gene - Nov, 14, 2026: Wrap alarm sound label in Expanded so wide text scales never overflow horizontally.
                  // child: Row(
                  //   mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  //   children: [
                  //     Text(
                  //       _selectedAlarmSound != null
                  //           ? _selectedAlarmSound!.displayName
                  //           : 'Default App Sound',
                  //       style: textTheme.titleMedium?.copyWith(
                  //         fontWeight: FontWeight.w600,
                  //       ),
                  //     ),
                  //     Icon(
                  //       CupertinoIcons.music_note,
                  //       color: colorScheme.primary,
                  //       size: 20,
                  //     ),
                  //   ],
                  // ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Gene - Dec, 25, 2026: allow 2 lines so sound names don't clip at 2.0x text scale
                      Expanded(
                        child: Text(
                          _selectedAlarmSound != null
                              ? _selectedAlarmSound!.displayName
                              : 'Default App Sound',
                          // maxLines: 1,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        CupertinoIcons.music_note,
                        color: AppTheme.readableAccent(
                          colorScheme.primary,
                          isDark: isDark,
                        ),
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),

              Text(
                'Description (optional)',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: TextField(
                  controller: _descriptionController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Burpees, Hydrate, Deep focus',
                    filled: false,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 32),

              // Gene - Dec, 25, 2026: allow Save button to grow with large text and use contrast-safe text color
              // SizedBox(
              //   width: double.infinity,
              //   height: 50,
              //   child: ElevatedButton(
              //     onPressed: () {
              //       unawaited(HapticFeedback.selectionClick());
              //       _saveTimer();
              //     },
              //     style: ElevatedButton.styleFrom(
              //       backgroundColor: colorScheme.primary,
              //       foregroundColor: Colors.white,
              //       shape: RoundedRectangleBorder(
              //         borderRadius: BorderRadius.circular(12),
              //       ),
              //     ),
              //     child: const Text(
              //       'Save Timer',
              //       style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              //     ),
              //   ),
              // ),
              SizedBox(
                width: double.infinity,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: ElevatedButton(
                    onPressed: () {
                      unawaited(HapticFeedback.selectionClick());
                      _saveTimer();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: AppTheme.onColor(colorScheme.primary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Save Timer',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickDurationButton(
    int seconds,
    ColorScheme colorScheme,
    TextTheme textTheme,
    bool isDark,
  ) {
    final hours = seconds ~/ Duration.secondsPerHour;
    final minutes =
        (seconds % Duration.secondsPerHour) ~/ Duration.secondsPerMinute;
    final remainingSeconds = seconds % Duration.secondsPerMinute;

    // Under a minute reads better spelled out than as a 0:ss clock.
    final label =
        seconds < Duration.secondsPerMinute
            ? '$seconds sec'
            : TimeFormat.clock(seconds);

    return OutlinedButton(
      onPressed: () {
        unawaited(HapticFeedback.selectionClick());
        setState(() {
          _hours = hours;
          _minutes = minutes;
          _seconds = remainingSeconds;
        });
      },
      style: OutlinedButton.styleFrom(
        backgroundColor: AppTheme.cardBackground(isDark: isDark),
        side: BorderSide(color: AppTheme.separator(isDark: isDark), width: 0.8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      ),
      child: Text(
        label,
        style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}
