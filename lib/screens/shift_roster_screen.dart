import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../services/attendance_service.dart';
import '../services/auth_service.dart';
import '../utils/ist_helper.dart';
import '../theme/app_theme.dart';

class ShiftRosterScreen extends StatefulWidget {
  final VoidCallback? onBack;

  const ShiftRosterScreen({super.key, this.onBack});

  @override
  State<ShiftRosterScreen> createState() => _ShiftRosterScreenState();
}

class _ShiftRosterScreenState extends State<ShiftRosterScreen> {
  late DateTime _currentMonth;
  late int _selectedDay;

  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;

  List<Map<String, dynamic>> _events = [];

  String _selectedEmployee = '';
  String _selectedType = ''; // '' | 'leave' | 'on_duty' | 'time_off' | 'holiday'
  String _selectedStatus = ''; // '' | 'Approved' | 'Pending' | 'Rejected'
  bool _showFilters = false;

  final Set<String> _expandedEmployees = {};

  @override
  void initState() {
    super.initState();
    final now = ISTHelper.now();
    _currentMonth = DateTime(now.year, now.month, 1);
    _selectedDay = now.day;
    _loadRosterEvents();
  }

  Future<void> _loadRosterEvents({bool isManualRefresh = false}) async {
    if (!mounted) return;
    setState(() {
      if (isManualRefresh) {
        _isRefreshing = true;
      } else {
        _isLoading = true;
      }
      _errorMessage = null;
    });

    try {
      final auth = Provider.of<AuthService>(context, listen: false);
      await auth.refreshRolePermissions();

      if (!mounted) return;
      if (!auth.canManageSchedule) {
        setState(() {
          _events = [];
        });
        return;
      }

      final service = Provider.of<AttendanceService>(context, listen: false);
      final fetched = await service.fetchShiftRosterEvents(
        year: _currentMonth.year,
        month: _currentMonth.month,
      );

      if (!mounted) return;
      setState(() {
        _events = fetched;
        // Reset employee filter if selected employee isn't in this month's events
        if (_selectedEmployee.isNotEmpty) {
          final names = _uniqueEmployeesFrom(fetched);
          if (!names.contains(_selectedEmployee)) {
            _selectedEmployee = '';
          }
        }
        _autoExpandIfFew();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  void _autoExpandIfFew() {
    final dayEvents = _eventsForDay(_selectedDay);
    final names = dayEvents
        .map((e) => (e['staff_name'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toSet();
    _expandedEmployees.clear();
    if (names.length <= 3) {
      _expandedEmployees.addAll(names);
    }
  }

  List<String> _uniqueEmployeesFrom(List<Map<String, dynamic>> list) {
    final set = <String>{};
    for (final ev in list) {
      final name = (ev['staff_name'] ?? '').toString().trim();
      if (name.isNotEmpty && ev['type'] != 'holiday') {
        set.add(name);
      }
    }
    final sorted = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted;
  }

  int _daysInMonth(DateTime monthDate) {
    return DateTime(monthDate.year, monthDate.month + 1, 0).day;
  }

  /// Returns 0 for Sunday, 1 for Monday, ..., 6 for Saturday (matching web Calendar grid)
  int _firstWeekdayOffset(DateTime monthDate) {
    final wd = DateTime(monthDate.year, monthDate.month, 1).weekday;
    return wd == DateTime.sunday ? 0 : wd;
  }

  bool _isSunday(int day) {
    return DateTime(_currentMonth.year, _currentMonth.month, day).weekday == DateTime.sunday;
  }

  List<Map<String, dynamic>> _eventsForDay(int day) {
    if (_isSunday(day)) return const [];
    final dateStr =
        '${_currentMonth.year}-${_currentMonth.month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

    return _events.where((ev) {
      if (ev['date'] != dateStr) return false;
      if (_selectedEmployee.isNotEmpty && ev['staff_name'] != _selectedEmployee) {
        return false;
      }
      if (_selectedType.isNotEmpty && ev['type'] != _selectedType) {
        return false;
      }
      if (_selectedStatus.isNotEmpty && ev['status'] != _selectedStatus) {
        return false;
      }
      return true;
    }).toList();
  }

  void _changeMonth(int deltaMonths) {
    final nextMonth = DateTime(_currentMonth.year, _currentMonth.month + deltaMonths, 1);
    final now = ISTHelper.now();
    final int nextSelectedDay =
        (nextMonth.year == now.year && nextMonth.month == now.month) ? now.day : 1;
    setState(() {
      _currentMonth = nextMonth;
      _selectedDay = nextSelectedDay;
    });
    _loadRosterEvents();
  }

  void _goToToday() {
    final now = ISTHelper.now();
    final isSameMonth =
        _currentMonth.year == now.year && _currentMonth.month == now.month;
    setState(() {
      _currentMonth = DateTime(now.year, now.month, 1);
      _selectedDay = now.day;
      _autoExpandIfFew();
    });
    if (!isSameMonth) {
      _loadRosterEvents();
    }
  }

  String _computeOnDutyDuration(dynamic startRaw, dynamic endRaw) {
    if (startRaw == null || endRaw == null) return '';
    try {
      final start = ISTHelper.parseUTCtoIST(startRaw.toString());
      final end = ISTHelper.parseUTCtoIST(endRaw.toString());
      final diffMins = end.difference(start).inMinutes;
      if (diffMins <= 0) return '';
      final hrs = diffMins ~/ 60;
      final mins = diffMins % 60;
      if (hrs > 0 && mins > 0) return '${hrs}h ${mins}m';
      if (hrs > 0) return '${hrs}h';
      return '${mins}m';
    } catch (_) {
      return '';
    }
  }

  int get _activeFilterCount =>
      (_selectedEmployee.isNotEmpty ? 1 : 0) +
      (_selectedType.isNotEmpty ? 1 : 0) +
      (_selectedStatus.isNotEmpty ? 1 : 0);

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);
    final scopeText = auth.manageScheduleScope == 'all'
        ? 'All Staff'
        : (auth.manageScheduleScope == 'subordinates' ? 'Subordinates' : 'Restricted');

    final now = ISTHelper.now();
    final monthLabel = DateFormat('MMMM yyyy').format(_currentMonth);
    final totalDays = _daysInMonth(_currentMonth);
    final leadingBlanks = _firstWeekdayOffset(_currentMonth);
    final selectedDayClamped = _selectedDay > totalDays ? totalDays : _selectedDay;
    final selectedDateObj =
        DateTime(_currentMonth.year, _currentMonth.month, selectedDayClamped);
    final selectedDayEvents = _eventsForDay(selectedDayClamped);
    final uniqueEmployees = _uniqueEmployeesFrom(_events);

    final bool isDark = AppTheme.isDark(context);
    final Color textPrimary = AppTheme.textPrimary(context);
    final Color textSecondary = AppTheme.textSecondary(context);

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      body: Container(
        decoration: AppTheme.pageBackground(context),
        child: Column(
        children: [
          // Header
          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.of(context).padding.top + 12,
              16,
              10,
            ),
            child: Row(
              children: [
                if (widget.onBack != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: GestureDetector(
                      onTap: widget.onBack,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: AppTheme.glassIconButton(radius: 15, dark: isDark),
                        child: Icon(Icons.arrow_back_rounded, color: textPrimary, size: 20),
                      ),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Shift Roster',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        auth.canManageSchedule
                            ? 'Schedule Scope: $scopeText'
                            : 'No schedule permission enabled in Settings',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (auth.canManageSchedule) ...[
                  GestureDetector(
                    onTap: () => setState(() => _showFilters = !_showFilters),
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: _showFilters
                          ? BoxDecoration(
                              gradient: AppTheme.brandGradient,
                              borderRadius: BorderRadius.circular(15),
                            )
                          : AppTheme.glassIconButton(radius: 15, dark: isDark),
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            _showFilters ? Icons.filter_alt_rounded : Icons.filter_alt_outlined,
                            color: _showFilters ? Colors.white : textPrimary,
                            size: 20,
                          ),
                          if (_activeFilterCount > 0)
                            Positioned(
                              right: 4,
                              top: 4,
                              child: Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: AppTheme.accentAmber,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 1.4),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                GestureDetector(
                  onTap: (_isLoading || _isRefreshing)
                      ? null
                      : () => _loadRosterEvents(isManualRefresh: true),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: AppTheme.glassIconButton(radius: 15, dark: isDark),
                    alignment: Alignment.center,
                    child: _isRefreshing
                        ? SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(strokeWidth: 2, color: textPrimary),
                          )
                        : Icon(Icons.refresh_rounded, color: textPrimary, size: 20),
                  ),
                ),
              ],
            ),
          ),

          // Main Content
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : !auth.canManageSchedule
                    ? _buildNoPermissionState()
                    : _errorMessage != null
                        ? _buildErrorState()
                        : RefreshIndicator(
                            onRefresh: () => _loadRosterEvents(isManualRefresh: true),
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                              children: [
                                if (_showFilters) ...[
                                  _buildFiltersCard(uniqueEmployees),
                                  const SizedBox(height: 12),
                                ],
                                _buildCalendarCard(
                                  monthLabel: monthLabel,
                                  totalDays: totalDays,
                                  leadingBlanks: leadingBlanks,
                                  selectedDay: selectedDayClamped,
                                  now: now,
                                ),
                                const SizedBox(height: 14),
                                _buildSelectedDaySection(
                                  selectedDate: selectedDateObj,
                                  selectedDay: selectedDayClamped,
                                  dayEvents: selectedDayEvents,
                                ),
                              ],
                            ),
                          ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildNoPermissionState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline_rounded, size: 52, color: Colors.grey.shade400),
            const SizedBox(height: 14),
            const Text(
              'No Shift Roster Permission',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Your current role does not have "Manage Work Schedules & Shifts" enabled in Settings.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline_rounded, size: 46, color: Color(0xFFEF4444)),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Failed to load Shift Roster',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF475569), fontSize: 14),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadRosterEvents,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF3B82F6),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFiltersCard(List<String> uniqueEmployees) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Filter Roster',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              if (_activeFilterCount > 0)
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedEmployee = '';
                      _selectedType = '';
                      _selectedStatus = '';
                      _autoExpandIfFew();
                    });
                  },
                  child: const Text(
                    'Reset All',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF3B82F6),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Employee Dropdown
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Employee',
              labelStyle: const TextStyle(fontSize: 12),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: uniqueEmployees.contains(_selectedEmployee) ? _selectedEmployee : '',
                isExpanded: true,
                isDense: true,
                items: [
                  const DropdownMenuItem<String>(
                    value: '',
                    child: Text('All Employees', style: TextStyle(fontSize: 13)),
                  ),
                  ...uniqueEmployees.map(
                    (emp) => DropdownMenuItem<String>(
                      value: emp,
                      child: Text(emp, style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedEmployee = val ?? '';
                    _autoExpandIfFew();
                  });
                },
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Type Filter Chips
          const Text(
            'Event Type',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip('', _selectedType, 'All Types', const Color(0xFF3B82F6), (v) {
                  setState(() {
                    _selectedType = v;
                    _autoExpandIfFew();
                  });
                }),
                _filterChip('leave', _selectedType, 'Leave', const Color(0xFF3B82F6), (v) {
                  setState(() {
                    _selectedType = v;
                    _autoExpandIfFew();
                  });
                }),
                _filterChip('on_duty', _selectedType, 'On-Duty', const Color(0xFF16A34A), (v) {
                  setState(() {
                    _selectedType = v;
                    _autoExpandIfFew();
                  });
                }),
                _filterChip('time_off', _selectedType, 'Time-Off', const Color(0xFFEA580C), (v) {
                  setState(() {
                    _selectedType = v;
                    _autoExpandIfFew();
                  });
                }),
                _filterChip('holiday', _selectedType, 'Holiday', const Color(0xFF9333EA), (v) {
                  setState(() {
                    _selectedType = v;
                    _autoExpandIfFew();
                  });
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Status Filter Chips
          const Text(
            'Status',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip('', _selectedStatus, 'All', const Color(0xFF475569), (v) {
                  setState(() {
                    _selectedStatus = v;
                    _autoExpandIfFew();
                  });
                }),
                _filterChip('Approved', _selectedStatus, 'Approved', const Color(0xFF059669), (v) {
                  setState(() {
                    _selectedStatus = v;
                    _autoExpandIfFew();
                  });
                }),
                _filterChip('Pending', _selectedStatus, 'Pending', const Color(0xFFD97706), (v) {
                  setState(() {
                    _selectedStatus = v;
                    _autoExpandIfFew();
                  });
                }),
                _filterChip('Rejected', _selectedStatus, 'Rejected', const Color(0xFFDC2626), (v) {
                  setState(() {
                    _selectedStatus = v;
                    _autoExpandIfFew();
                  });
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(
    String value,
    String current,
    String label,
    Color color,
    ValueChanged<String> onTap,
  ) {
    final isSelected = current == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () => onTap(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: isSelected ? color : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? color : const Color(0xFFCBD5E1),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: isSelected ? Colors.white : const Color(0xFF475569),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCalendarCard({
    required String monthLabel,
    required int totalDays,
    required int leadingBlanks,
    required int selectedDay,
    required DateTime now,
  }) {
    final totalCells = leadingBlanks + totalDays;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          // Month Navigation
          Row(
            children: [
              IconButton(
                onPressed: () => _changeMonth(-1),
                icon: const Icon(Icons.chevron_left_rounded, size: 24),
                visualDensity: VisualDensity.compact,
                tooltip: 'Previous Month',
              ),
              Expanded(
                child: Text(
                  monthLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              TextButton(
                onPressed: _goToToday,
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xFFF1F5F9),
                  foregroundColor: const Color(0xFF1E293B),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                child: const Text(
                  'Today',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                onPressed: () => _changeMonth(1),
                icon: const Icon(Icons.chevron_right_rounded, size: 24),
                visualDensity: VisualDensity.compact,
                tooltip: 'Next Month',
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Weekday Headers
          Row(
            children: const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].map((d) {
              final isSun = d == 'Sun';
              return Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isSun ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),

          // Days Grid
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: totalCells,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              crossAxisSpacing: 5,
              mainAxisSpacing: 5,
              childAspectRatio: 0.86,
            ),
            itemBuilder: (ctx, index) {
              if (index < leadingBlanks) {
                return const SizedBox.shrink();
              }
              final day = index - leadingBlanks + 1;
              final isSun = _isSunday(day);
              final isToday = now.year == _currentMonth.year &&
                  now.month == _currentMonth.month &&
                  now.day == day;
              final isSelected = selectedDay == day;

              final dayEvents = _eventsForDay(day);
              final leaveCount = dayEvents.where((e) => e['type'] == 'leave').length;
              final onDutyCount = dayEvents.where((e) => e['type'] == 'on_duty').length;
              final timeOffCount = dayEvents.where((e) => e['type'] == 'time_off').length;
              final holidayCount = dayEvents.where((e) => e['type'] == 'holiday').length;

              Color bgColor = isSun ? const Color(0xFFF8FAFC) : Colors.white;
              Color borderColor = const Color(0xFFE2E8F0);
              double borderWidth = 1.2;

              if (isToday) {
                bgColor = isSelected ? const Color(0xFF4338CA) : const Color(0xFF4F46E5);
                borderColor = const Color(0xFF3730A3);
                borderWidth = isSelected ? 2.0 : 1.2;
              } else if (isSelected) {
                bgColor = const Color(0xFFEFF6FF);
                borderColor = const Color(0xFF2563EB);
                borderWidth = 2.0;
              } else if (!isSun) {
                final typeKinds = [
                  leaveCount > 0,
                  onDutyCount > 0,
                  timeOffCount > 0,
                ].where((b) => b).length;

                if (holidayCount > 0 || typeKinds > 1) {
                  bgColor = const Color(0xFFFAF5FF);
                  borderColor = const Color(0xFFD8B4FE);
                } else if (leaveCount > 0) {
                  bgColor = const Color(0xFFEFF6FF);
                  borderColor = const Color(0xFF93C5FD);
                } else if (onDutyCount > 0) {
                  bgColor = const Color(0xFFF0FDF4);
                  borderColor = const Color(0xFF86EFAC);
                } else if (timeOffCount > 0) {
                  bgColor = const Color(0xFFFFF7ED);
                  borderColor = const Color(0xFFFDBA74);
                }
              }

              return GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedDay = day;
                    _autoExpandIfFew();
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor, width: borderWidth),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        day.toString(),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: isToday
                              ? Colors.white
                              : (isSun ? const Color(0xFF94A3B8) : const Color(0xFF0F172A)),
                        ),
                      ),
                      if (dayEvents.isNotEmpty)
                        Wrap(
                          spacing: 3,
                          runSpacing: 2,
                          children: [
                            if (leaveCount > 0)
                              _dayDotBadge(
                                count: leaveCount,
                                color: isToday ? Colors.white : const Color(0xFF3B82F6),
                                isToday: isToday,
                              ),
                            if (onDutyCount > 0)
                              _dayDotBadge(
                                count: onDutyCount,
                                color: isToday ? Colors.white : const Color(0xFF16A34A),
                                isToday: isToday,
                              ),
                            if (timeOffCount > 0)
                              _dayDotBadge(
                                count: timeOffCount,
                                color: isToday ? Colors.white : const Color(0xFFEA580C),
                                isToday: isToday,
                              ),
                            if (holidayCount > 0)
                              _dayDotBadge(
                                count: holidayCount,
                                color: isToday ? Colors.white : const Color(0xFF9333EA),
                                isToday: isToday,
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),

          // Legend
          Wrap(
            spacing: 16,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _legendItem('Leave', const Color(0xFF3B82F6)),
              _legendItem('On-Duty', const Color(0xFF16A34A)),
              _legendItem('Time-Off', const Color(0xFFEA580C)),
              _legendItem('Holiday', const Color(0xFF9333EA)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayDotBadge({
    required int count,
    required Color color,
    required bool isToday,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 2),
        Text(
          count.toString(),
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            color: isToday ? Colors.white : color,
          ),
        ),
      ],
    );
  }

  Widget _legendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedDaySection({
    required DateTime selectedDate,
    required int selectedDay,
    required List<Map<String, dynamic>> dayEvents,
  }) {
    final isSun = _isSunday(selectedDay);
    final formattedDate = ISTHelper.formatDate(selectedDate);

    // Group events by staff_name matching web Calendar.jsx
    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final ev in dayEvents) {
      final key = (ev['staff_name'] ?? 'Employee').toString();
      grouped.putIfAbsent(key, () => []).add(ev);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.event_available_rounded, size: 18, color: Color(0xFF3B82F6)),
                  const SizedBox(width: 8),
                  Text(
                    formattedDate,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              if (dayEvents.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${dayEvents.length} ${dayEvents.length == 1 ? 'entry' : 'entries'}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          if (grouped.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      isSun ? Icons.weekend_outlined : Icons.event_busy_outlined,
                      size: 36,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isSun ? 'Weekly Off (Sunday)' : 'No roster events for this day.',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...grouped.entries.map((entry) => _buildStaffDayGroup(entry.key, entry.value)),
        ],
      ),
    );
  }

  Widget _buildStaffDayGroup(String staffName, List<Map<String, dynamic>> staffEvents) {
    final bool hasLeave = staffEvents.any((e) => e['type'] == 'leave');
    final bool hasOnDuty = staffEvents.any((e) => e['type'] == 'on_duty');
    final bool hasTimeOff = staffEvents.any((e) => e['type'] == 'time_off');
    final bool hasHoliday = staffEvents.any((e) => e['type'] == 'holiday');
    final bool isExpanded = _expandedEmployees.contains(staffName);

    final int typeCount = [hasLeave, hasOnDuty, hasTimeOff].where((b) => b).length;
    Color accentColor = const Color(0xFF64748B);
    Color cardBg = const Color(0xFFF8FAFC);

    if (typeCount > 1 || hasHoliday) {
      accentColor = const Color(0xFF9333EA);
      cardBg = const Color(0xFFFAF5FF);
    } else if (hasLeave) {
      accentColor = const Color(0xFF3B82F6);
      cardBg = const Color(0xFFEFF6FF);
    } else if (hasOnDuty) {
      accentColor = const Color(0xFF16A34A);
      cardBg = const Color(0xFFF0FDF4);
    } else if (hasTimeOff) {
      accentColor = const Color(0xFFEA580C);
      cardBg = const Color(0xFFFFF7ED);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.22)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: accentColor, width: 4),
            ),
          ),
          child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              setState(() {
                if (isExpanded) {
                  _expandedEmployees.remove(staffName);
                } else {
                  _expandedEmployees.add(staffName);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      staffName,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 5,
                    children: [
                      if (hasHoliday)
                        _smallTag('Holiday', const Color(0xFF7E22CE), const Color(0xFFF3E8FF)),
                      if (hasLeave)
                        _smallTag('Leave', const Color(0xFF1D4ED8), const Color(0xFFDBEAFE)),
                      if (hasOnDuty)
                        _smallTag('On-Duty', const Color(0xFF15803D), const Color(0xFFDCFCE7)),
                      if (hasTimeOff)
                        _smallTag('Time-Off', const Color(0xFFC2410C), const Color(0xFFFFEDD5)),
                    ],
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: const Color(0xFF475569),
                  ),
                ],
              ),
            ),
          ),
          if (isExpanded)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: accentColor.withValues(alpha: 0.18)),
                ),
              ),
              child: Column(
                children: staffEvents.map(_buildEventDetailTile).toList(),
              ),
            ),
        ],
      ),
        ),
      ),
    );
  }

  Widget _smallTag(String text, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }

  Widget _buildEventDetailTile(Map<String, dynamic> event) {
    final type = (event['type'] ?? '').toString();
    final status = (event['status'] ?? 'Approved').toString();
    final isHalfDay = event['is_half_day'] == true || event['is_half_day'] == 1;

    String headline;
    if (type == 'leave') {
      headline = 'Leave: ${event['title'] ?? 'Leave'}';
    } else if (type == 'time_off') {
      headline = 'Time-Off';
    } else if (type == 'holiday') {
      headline = 'Holiday: ${event['title'] ?? 'Holiday'}';
    } else {
      final client = (event['client_name'] ?? '').toString().trim();
      headline = client.isNotEmpty ? 'On-Duty • $client' : 'On-Duty';
    }

    Color statusFg = const Color(0xFF1E293B);
    Color statusBg = const Color(0xFFE2E8F0);
    if (status == 'Approved') {
      if (type == 'leave') {
        statusFg = const Color(0xFF1D4ED8);
        statusBg = const Color(0xFFDBEAFE);
      } else if (type == 'on_duty') {
        statusFg = const Color(0xFF15803D);
        statusBg = const Color(0xFFDCFCE7);
      } else if (type == 'time_off') {
        statusFg = const Color(0xFFC2410C);
        statusBg = const Color(0xFFFFEDD5);
      } else if (type == 'holiday') {
        statusFg = const Color(0xFF7E22CE);
        statusBg = const Color(0xFFF3E8FF);
      }
    } else if (status == 'Pending') {
      statusFg = const Color(0xFFB45309);
      statusBg = const Color(0xFFFEF3C7);
    } else if (status == 'Rejected') {
      statusFg = const Color(0xFFB91C1C);
      statusBg = const Color(0xFFFEE2E2);
    }

    final startTime = event['start_time'];
    final endTime = event['end_time'];
    final reason = (event['reason'] ?? '').toString().trim();
    final onDutyTitle = type == 'on_duty' ? (event['title'] ?? '').toString().trim() : '';
    final duration = type == 'on_duty' ? _computeOnDutyDuration(startTime, endTime) : '';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      headline,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    if (type == 'leave' && isHalfDay)
                      _smallTag('HALF DAY', const Color(0xFFC2410C), const Color(0xFFFFEDD5)),
                  ],
                ),
              ),
              _smallTag(status, statusFg, statusBg),
            ],
          ),
          if (type == 'on_duty' && startTime != null && startTime.toString().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              endTime != null && endTime.toString().isNotEmpty
                  ? 'Time: ${ISTHelper.formatTime(startTime)} – ${ISTHelper.formatTime(endTime)}${duration.isNotEmpty ? ' ($duration)' : ''}'
                  : 'Time: ${ISTHelper.formatTime(startTime)} – In Progress',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: (endTime == null || endTime.toString().isEmpty)
                    ? const Color(0xFF15803D)
                    : const Color(0xFF475569),
              ),
            ),
          ],
          if (type == 'time_off' &&
              startTime != null &&
              endTime != null &&
              startTime.toString().isNotEmpty &&
              endTime.toString().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'Time: ${ISTHelper.formatTime(startTime)} – ${ISTHelper.formatTime(endTime)}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
              ),
            ),
          ],
          if (onDutyTitle.isNotEmpty && onDutyTitle != 'On-Duty') ...[
            const SizedBox(height: 4),
            Text(
              'Purpose: $onDutyTitle',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
            ),
          ],
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              type == 'on_duty' ? 'Location: $reason' : 'Reason: $reason',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
        ],
      ),
    );
  }
}
