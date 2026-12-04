import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';
import '../services/attendance_service.dart';
import '../services/auth_service.dart';
import '../utils/dialogs.dart';
import '../utils/ist_helper.dart';
import '../theme/app_theme.dart';

class ApplyLeaveScreen extends StatefulWidget {
  final VoidCallback? onSuccess;
  final Map<String, dynamic>? existingLeave;

  const ApplyLeaveScreen({super.key, this.onSuccess, this.existingLeave});

  @override
  State<ApplyLeaveScreen> createState() => _ApplyLeaveScreenState();
}

class _ApplyLeaveScreenState extends State<ApplyLeaveScreen> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();
  DateTime? _startDate;
  DateTime? _endDate;
  String? _leaveType;
  bool _isLoading = false;
  List<dynamic> _leaveTypes = [];
  bool _fetchingTypes = true;
  int? _selectedLeaveAllowedDays;
  int _leavePastDaysAllowed = 0;
  DateTime? _minLeaveDate;
  Map<String, dynamic> _userLeaveBalance = {};
  int? _selectedLeaveBalance = 0;
  Map<DateTime, String> _existingLeavesStatus = {};
  Map<DateTime, String> _holidaysMap = {};
  Set<DateTime> _attendedDates = {};
  bool _hasLoadedData = false;
  bool _isHalfDay = false;
  String? _todayAttendanceStatus;

  bool get _isTodayHoliday {
    final now = ISTHelper.now();
    final today = DateTime(now.year, now.month, now.day);
    return _holidaysMap.containsKey(today);
  }

  String? get _todayHolidayName {
    final now = ISTHelper.now();
    final today = DateTime(now.year, now.month, now.day);
    return _holidaysMap[today];
  }

  // Calculate leave days excluding Sundays, company holidays, and any dates in excludeStatusMap (Approved/Pending)
  int _calculateLeaveDays(DateTime startDate, DateTime endDate, {Map<DateTime, String>? excludeStatusMap}) {
    if (startDate.isAfter(endDate)) return 0;
    int count = 0;
    DateTime current = startDate;
    while (!current.isAfter(endDate)) {
      final dateKey = DateTime(current.year, current.month, current.day);
      if (current.weekday != DateTime.sunday && !_holidaysMap.containsKey(dateKey)) {
        if (excludeStatusMap == null || !excludeStatusMap.containsKey(dateKey)) {
          count++;
        }
      }
      current = current.add(const Duration(days: 1));
    }
    return count;
  }

  DateTime _computeMinLeaveDate(int pastDaysAllowed) {
    final today = ISTHelper.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    if (pastDaysAllowed <= 0) return todayOnly;
    DateTime cursor = todayOnly;
    int workingDaysBack = 0;
    while (workingDaysBack < pastDaysAllowed) {
      cursor = cursor.subtract(const Duration(days: 1));
      final cursorKey = DateTime(cursor.year, cursor.month, cursor.day);
      if (cursor.weekday != DateTime.sunday && !_holidaysMap.containsKey(cursorKey)) {
        workingDaysBack++;
      }
    }
    return cursor;
  }

  @override
  void initState() {
    super.initState();
    if (widget.existingLeave != null) {
      _initializeForEdit();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Always fetch fresh data from database when screen appears
    if (!_hasLoadedData) {
      print('[ApplyLeave] Loading fresh data from database...');
      _loadAllData();
      _hasLoadedData = true;
    }
  }

  // Method to load all data from database
  Future<void> _loadAllData() async {
    print('[ApplyLeave] Fetching leave types, balance, existing leaves, holidays, and attended dates...');
    final authService = Provider.of<AuthService>(context, listen: false);
    final attendanceEnabled = authService.isAttendanceModuleEnabled;
    await Future.wait([
      _fetchLeaveTypes(),
      _fetchUserLeaveBalance(),
      _fetchMyLeaves(),
      _fetchHolidays(),
      _fetchLeavePastDaysAllowed(),
      if (attendanceEnabled) _fetchTodayAttendanceStatus(),
      if (attendanceEnabled) _fetchAttendedDates(),
    ]);
    print('[ApplyLeave] Data loaded. Leave types count: ${_leaveTypes.length}, holidays count: ${_holidaysMap.length}');
  }

  Future<void> _fetchHolidays() async {
    try {
      final service = Provider.of<AttendanceService>(context, listen: false);
      final map = await service.getHolidaysMap();
      final Map<DateTime, String> dtMap = {};
      map.forEach((k, v) {
        try {
          final p = k.split('-');
          if (p.length == 3) {
            dtMap[DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]))] = v;
          }
        } catch (_) {}
      });
      if (mounted) {
        setState(() {
          _holidaysMap = dtMap;
          _minLeaveDate = _computeMinLeaveDate(_leavePastDaysAllowed);
        });
      }
    } catch (e) {
      print('[ApplyLeave] Error fetching holidays: $e');
    }
  }

  bool _hasTodayCheckIn = false;

  Future<void> _fetchTodayAttendanceStatus() async {
    try {
      final service = Provider.of<AttendanceService>(context, listen: false);
      final todayData = await service.getMyTodayAttendance();
      if (mounted) {
        setState(() {
          _todayAttendanceStatus = todayData['status'];
          _hasTodayCheckIn = todayData['hasCheckIn'] == true;
        });
      }
    } catch (e) {
      print('[ApplyLeave] Error fetching today attendance status: $e');
      try {
        final authService = Provider.of<AuthService>(context, listen: false);
        final email = authService.userEmail;
        if (email != null && email.isNotEmpty) {
          final service = Provider.of<AttendanceService>(context, listen: false);
          final statusRes = await service.getTodayAttendanceStatus(email);
          if (mounted) {
            setState(() {
              _todayAttendanceStatus = statusRes['status'];
              _hasTodayCheckIn = statusRes['status'] == 'CHECKED_IN' || statusRes['status'] == 'CHECKED_OUT' || statusRes['status'] == 'COMPLETED';
            });
          }
        }
      } catch (e2) {
        print('[ApplyLeave] Error in fallback today attendance: $e2');
      }
    }
  }

  Future<void> _fetchAttendedDates() async {
    try {
      final service = Provider.of<AttendanceService>(context, listen: false);
      final dateStrings = await service.getMyAttendedDates();
      final Set<DateTime> dates = {};
      for (var dStr in dateStrings) {
        try {
          final p = dStr.split('-');
          if (p.length == 3) {
            dates.add(DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2])));
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _attendedDates = dates;
        });
      }
    } catch (e) {
      print('[ApplyLeave] Error fetching attended dates: $e');
    }
  }

  bool get _hasCheckedInToday {
    final authService = Provider.of<AuthService>(context, listen: false);
    if (!authService.isAttendanceModuleEnabled) return false;
    return _hasTodayCheckIn || _todayAttendanceStatus == 'CHECKED_IN' || _todayAttendanceStatus == 'COMPLETED' || _todayAttendanceStatus == 'CHECKED_OUT';
  }

  DateTime? _findAttendedDateInRange(DateTime start, DateTime end) {
    final now = ISTHelper.now();
    final todayOnly = DateTime(now.year, now.month, now.day);
    DateTime cur = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    while (!cur.isAfter(last)) {
      if (_attendedDates.contains(cur)) return cur;
      if (_hasCheckedInToday && cur.isAtSameMomentAs(todayOnly)) return cur;
      cur = cur.add(const Duration(days: 1));
    }
    return null;
  }

  Future<void> _fetchLeavePastDaysAllowed() async {
    try {
      // Fetch fresh from API so admin setting changes take effect immediately
      final authService = Provider.of<AuthService>(context, listen: false);
      final settings = await AuthService.fetchGlobalSettings(token: authService.token);
      int val = 0;
      if (settings != null) {
        val = int.tryParse(settings['leave_past_days_allowed'] ?? '0') ?? 0;
        // Keep SharedPreferences in sync with the latest value
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('leave_past_days_allowed', val.toString());
      } else {
        // Fallback to cached value if API is unreachable
        final prefs = await SharedPreferences.getInstance();
        val = int.tryParse(prefs.getString('leave_past_days_allowed') ?? '0') ?? 0;
      }
      if (mounted) {
        setState(() {
          _leavePastDaysAllowed = val;
          _minLeaveDate = _computeMinLeaveDate(val);
        });
      }
    } catch (e) {
      print('Failed to load leave_past_days_allowed: $e');
      // Fallback to cached value
      try {
        final prefs = await SharedPreferences.getInstance();
        final val = int.tryParse(prefs.getString('leave_past_days_allowed') ?? '0') ?? 0;
        if (mounted) {
          setState(() {
            _leavePastDaysAllowed = val;
            _minLeaveDate = _computeMinLeaveDate(val);
          });
        }
      } catch (_) {}
    }
  }

  Future<void> _fetchMyLeaves() async {
    try {
      final leaves = await Provider.of<AttendanceService>(context, listen: false).getMyLeaves();
      if (mounted) {
        final Map<DateTime, String> statusMap = {};
        for (var leave in leaves) {
          // Process only standard leaves for the block-out calendar
          if (leave['type'] != null && leave['type'] != 'leave') continue;
          
          if (leave['status'] == 'Rejected') continue;
          if (leave['start'] == null || leave['end'] == null) continue;

          try {
            // Ensure we handle dates as application timezone to match calendar logic
            final start = ISTHelper.parseUTCtoIST(leave['start'].toString());
            final end = ISTHelper.parseUTCtoIST(leave['end'].toString());
            
            final status = leave['status'];

            // Loop through dates
            DateTime current = start;
            while (!current.isAfter(end)) {
              // Normalize date (remove time, ensure local)
              final dateKey = DateTime(current.year, current.month, current.day);
              statusMap[dateKey] = status;
              current = current.add(const Duration(days: 1));
            }
          } catch (e) {
            print('Error parsing leave date: $e');
          }
        }
        setState(() {
          _existingLeavesStatus = statusMap;
        });
      }
    } catch (e) {
      print('Failed to fetch existing leaves: $e');
    }
  }

  Future<void> _fetchUserLeaveBalance() async {
    try {
      final balance = await Provider.of<AttendanceService>(context, listen: false).getUserLeaveBalance();
      if (mounted) {
        print('[DEBUG] User balance fetched: $balance');
        setState(() {
          _userLeaveBalance = balance;
        });
      }
    } catch (e) {
      if (mounted) {
        print('Failed to load user leave balance: $e');
      }
    }
  }

  void _initializeForEdit() {
    final leave = widget.existingLeave!;
    _leaveType = leave['title'];
    _reasonController.text = leave['subtitle'] ?? '';
    _isHalfDay = leave['is_half_day'] == 1 || leave['is_half_day'] == true;
    
    // Parse dates (assuming 'days' or direct date strings)
    // The list items from getMyLeaves have 'start' and 'end' as yyyy-MM-dd strings
    try {
      _startDate = ISTHelper.parseUTCtoIST(leave['start']?.toString() ?? '');
      _endDate = ISTHelper.parseUTCtoIST(leave['end']?.toString() ?? '');
    } catch (e) {
      print('Error parsing dates for edit: $e');
    }
  }

  Future<void> _fetchLeaveTypes() async {
    try {
      print('[ApplyLeave] Calling API to get leave types...');
      final types = await Provider.of<AttendanceService>(context, listen: false).getLeaveTypesForUser();
      print('[ApplyLeave] Received ${types.length} leave types from API');
      if (types.isNotEmpty) {
        print('[ApplyLeave] First leave type: ${types[0]}');
      }
      if (mounted) {
        setState(() {
          _leaveTypes = types;
          _fetchingTypes = false;
        });
      }
    } catch (e) {
      print('[ApplyLeave] Error fetching leave types: $e');
      if (mounted) {
        setState(() => _fetchingTypes = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load leave types: $e')),
        );
      }
    }
  }

  void _showLeaveTypeDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select Leave Type'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _leaveTypes.length,
            itemBuilder: (context, index) {
              final type = _leaveTypes[index];
              final isSelected = _leaveType == type['name'];
              return ListTile(
                title: Text(type['name']),
                selected: isSelected,
                selectedTileColor: const Color(0xFF3B82F6).withOpacity(0.2),
                onTap: () {
                  setState(() {
                    _leaveType = type['name'];
                    _selectedLeaveAllowedDays = type['days_allowed'] ?? 0;
                    _selectedLeaveBalance = _userLeaveBalance[type['name']] ?? 0;
                    print('[DEBUG] Selected leave type: ${type['name']}');
                    print('[DEBUG] Balance: $_selectedLeaveBalance');
                  });
                  Navigator.pop(context);
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = AppTheme.isDark(context);
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: Text(
          widget.existingLeave != null ? 'Edit Leave' : 'Apply Leave',
          style: TextStyle(
            color: AppTheme.textPrimary(context),
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        backgroundColor: isDark ? AppTheme.darkBgTop : Colors.white,
        foregroundColor: AppTheme.textPrimary(context),
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: AppTheme.border(context)),
        ),
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary(context)),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else if (widget.onSuccess != null) {
              widget.onSuccess!();
            }
          },
        ),
      ),
      body: Container(
        decoration: AppTheme.pageBackground(context),
        height: double.infinity,
        child: _fetchingTypes
            ? Center(child: CircularProgressIndicator(color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo))
            : SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_isTodayHoliday && widget.existingLeave == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16.0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFF59E0B)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.celebration, color: Color(0xFFB45309), size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Today is a company holiday ($_todayHolidayName). Leave requests cannot be submitted today.',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              TextFormField(
                readOnly: true,
                controller: TextEditingController(text: _leaveType ?? ''),
                decoration: const InputDecoration(
                  labelText: 'Leave Type',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.category),
                  suffixIcon: Icon(Icons.arrow_drop_down),
                ),
                onTap: () async {
                  print('[ApplyLeave] Leave Type field tapped - refreshing from DB');
                  await _fetchLeaveTypes();
                  if (mounted) {
                    _showLeaveTypeDialog();
                  }
                },
                validator: (value) => value?.isEmpty ?? true ? 'Please select a leave type' : null,
              ),
              // Balance Available display disabled
              // if (_leaveType != null && _selectedLeaveBalance != null)
              //   Padding(
              //     padding: const EdgeInsets.only(top: 8.0),
              //     child: Container(
              //       padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              //       decoration: BoxDecoration(
              //         color: const Color(0xFFFFF8E1),
              //         border: Border.all(color: const Color(0xFFFBC02D)),
              //         borderRadius: BorderRadius.circular(4),
              //       ),
              //       child: Row(
              //         mainAxisAlignment: MainAxisAlignment.spaceBetween,
              //         children: [
              //           Text(
              //             'Balance Available:',
              //             style: const TextStyle(
              //               fontSize: 11,
              //               color: Color(0xFF666666),
              //               fontWeight: FontWeight.w500,
              //             ),
              //           ),
              //           Text(
              //             '$_selectedLeaveBalance day(s)',
              //             style: const TextStyle(
              //               fontSize: 13,
              //               color: Color(0xFFF57F17),
              //               fontWeight: FontWeight.bold,
              //             ),
              //           ),
              //         ],
              //       ),
              //     ),
              //   ),
              const SizedBox(height: 16),
              InkWell(
                onTap: _selectDateRange,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Select Leave Period',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.calendar_month),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _startDate != null && _endDate != null
                            ? (_startDate!.year == _endDate!.year && _startDate!.month == _endDate!.month && _startDate!.day == _endDate!.day
                                ? ISTHelper.formatDate(_startDate!)
                                : '${ISTHelper.formatDate(_startDate!)} - ${ISTHelper.formatDate(_endDate!)}')
                            : 'Select date range',
                        style: const TextStyle(fontSize: 14),
                      ),
                      if (_startDate != null && _endDate != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Total: ${_calculateLeaveDays(_startDate!, _endDate!, excludeStatusMap: _existingLeavesStatus) - (_isHalfDay ? 0.5 : 0)} day(s) (Sundays & holidays excluded)',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF3B82F6),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (_startDate != null && _endDate != null) ...[
                                if (_holidaysMap.containsKey(DateTime(_startDate!.year, _startDate!.month, _startDate!.day)) || _holidaysMap.containsKey(DateTime(_endDate!.year, _endDate!.month, _endDate!.day)))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8.0),
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEEBEE),
                                        border: Border.all(color: const Color(0xFFC1272D)),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.error_outline, color: Color(0xFFC1272D), size: 16),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Selected start/end date falls on a company holiday (${_holidaysMap[DateTime(_startDate!.year, _startDate!.month, _startDate!.day)] ?? _holidaysMap[DateTime(_endDate!.year, _endDate!.month, _endDate!.day)]}). Leave cannot start or end on a holiday.',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFFC1272D),
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else if ((_calculateLeaveDays(_startDate!, _endDate!, excludeStatusMap: _existingLeavesStatus) - (_isHalfDay ? 0.5 : 0)) <= 0)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8.0),
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEEBEE),
                                        border: Border.all(color: const Color(0xFFC1272D)),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Row(
                                        children: [
                                          Icon(Icons.error_outline, color: Color(0xFFC1272D), size: 16),
                                          SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Selected leave period consists only of holidays and/or Sundays.',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFFC1272D),
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                              // Removed "Allowed: xx days" display
                              if (_selectedLeaveAllowedDays != null && (_calculateLeaveDays(_startDate!, _endDate!, excludeStatusMap: _existingLeavesStatus) - (_isHalfDay ? 0.5 : 0)) > _selectedLeaveAllowedDays! && !(_leaveType?.toLowerCase().contains('loss of pay') ?? false))
                                Padding(
                                  padding: const EdgeInsets.only(top: 8.0),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEEBEE),
                                      border: Border.all(color: const Color(0xFFC1272D)),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '⚠️ Your leave request exceeds the available balance. Please contact your manager to discuss this leave request.',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFFC1272D),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              if (_startDate != null && _endDate != null && _findAttendedDateInRange(_startDate!, _endDate!) != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8.0),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEEBEE),
                                      border: Border.all(color: const Color(0xFFC1272D)),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.error_outline, color: Color(0xFFC1272D), size: 16),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Attendance check-in has already been recorded on ${ISTHelper.formatDate(_findAttendedDateInRange(_startDate!, _endDate!)!)}. Leave cannot be applied for days on which attendance has been recorded.',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFFC1272D),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_startDate != null && _endDate != null) ...[
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('Half Day Leave', style: TextStyle(fontSize: 14)),
                  subtitle: const Text('Reduces total leave duration by 0.5 days', style: TextStyle(fontSize: 12)),
                  value: _isHalfDay,
                  onChanged: (bool value) {
                    setState(() {
                      _isHalfDay = value;
                    });
                  },
                  contentPadding: EdgeInsets.zero,
                  activeColor: const Color(0xFF3B82F6),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _reasonController,
                decoration: const InputDecoration(
                  labelText: 'Reason',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.description),
                ),
                maxLines: 3,
                validator: (value) => value == null || value.isEmpty ? 'Please enter a reason' : null,
              ),
              const SizedBox(height: 24),
              AppTheme.gradientButton(
                onPressed: (_isLoading || (_isTodayHoliday && widget.existingLeave == null) || _isExceedingLimit() || _isHolidayRestricted() || (_startDate != null && _endDate != null && _findAttendedDateInRange(_startDate!, _endDate!) != null)) ? null : _submitLeave,
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : Text(widget.existingLeave != null ? 'Update Application' : 'Submit Application'),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Future<void> _selectDateRange() async {
    // Refresh pending and approved leaves from database when calendar opens
    print('[ApplyLeave] Calendar opened - refreshing leaves from DB');
    await _fetchMyLeaves();
    
    // Debug prints
    print('Opening calendar. Existing leaves status map: ${_existingLeavesStatus.length} entries');
    _existingLeavesStatus.forEach((k, v) => print('Date: $k, Status: $v'));

    // Custom calendar picker with highligting
    DateTime? tempStart = _startDate;
    DateTime? tempEnd = _endDate;
    DateTime focusedDay = _startDate ?? ISTHelper.now();

    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(8),
            child: StatefulBuilder(
              builder: (context, setModalState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                     Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Select Leave Dates', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(ctx),
                          )
                        ],
                      ),
                    ),
                    TableCalendar(
                      firstDay: _minLeaveDate ?? ISTHelper.now(),
                      lastDay: ISTHelper.now().add(const Duration(days: 365)),
                      focusedDay: focusedDay,
                      selectedDayPredicate: (day) => false, // We use range selection
                      rangeStartDay: tempStart,
                      rangeEndDay: tempEnd,
                      calendarFormat: CalendarFormat.month,
                      rangeSelectionMode: RangeSelectionMode.toggledOn,
                      enabledDayPredicate: (day) {
                        final minDate = _minLeaveDate ?? DateTime(ISTHelper.now().year, ISTHelper.now().month, ISTHelper.now().day);
                        final dayOnly = DateTime(day.year, day.month, day.day);
                        if (dayOnly.isBefore(minDate)) return false;
                        if (day.weekday == DateTime.sunday) return false;
                        if (_holidaysMap.containsKey(dayOnly)) return false;
                        if (_attendedDates.contains(dayOnly)) {
                          return false; // Cannot apply leave on days with recorded attendance check-in
                        }
                        final todayOnly = DateTime(ISTHelper.now().year, ISTHelper.now().month, ISTHelper.now().day);
                        if (_hasCheckedInToday && dayOnly.isAtSameMomentAs(todayOnly)) {
                          return false; // Cannot apply leave on days with recorded attendance check-in
                        }
                        return true;
                      },
                      headerStyle: const HeaderStyle(
                        formatButtonVisible: false,
                        titleCentered: true,
                      ),
                      availableGestures: AvailableGestures.horizontalSwipe,
                      onDaySelected: (selectedDay, focused) {
                         // Switch to range mode logic handled by onRangeSelected usually
                         setModalState(() {
                           focusedDay = focused;
                         });
                      },
                      onRangeSelected: (start, end, focused) {
                        setModalState(() {
                          tempStart = start;
                          tempEnd = end;
                          focusedDay = focused;
                        });
                      },
                      onPageChanged: (focused) {
                        focusedDay = focused;
                      },
                      calendarBuilders: CalendarBuilders(
                        disabledBuilder: (context, day, focusedDay) {
                          final todayOnly = DateTime(ISTHelper.now().year, ISTHelper.now().month, ISTHelper.now().day);
                          final dayOnly = DateTime(day.year, day.month, day.day);
                          if (_holidaysMap.containsKey(dayOnly)) {
                            return Container(
                              margin: const EdgeInsets.all(4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFF14B8A6).withOpacity(0.15),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF14B8A6).withOpacity(0.4),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                '${day.day}',
                                style: const TextStyle(
                                  color: Color(0xFF0F766E),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          }
                          if (_attendedDates.contains(dayOnly) || (_hasCheckedInToday && dayOnly.isAtSameMomentAs(todayOnly))) {
                            return Container(
                              margin: const EdgeInsets.all(4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.blue.withOpacity(0.08),
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${day.day}',
                                style: TextStyle(
                                  color: Colors.blue.withOpacity(0.4),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          }
                          // Style Sundays distinctly among disabled days
                          if (day.weekday == DateTime.sunday) {
                            return Container(
                              margin: const EdgeInsets.all(4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.red.withOpacity(0.08),
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${day.day}',
                                style: TextStyle(
                                  color: Colors.red.withOpacity(0.4),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            );
                          }
                          return null; // Use default disabled style for past dates
                        },
                        defaultBuilder: (context, day, focusedDay) {
                          // Check if day matches existing leave
                          final dateKey = DateTime(day.year, day.month, day.day);
                          final status = _existingLeavesStatus[dateKey];
                          
                          if (status != null) {
                            Color color = Colors.grey;
                            if (status == 'Approved') color = Colors.green.withOpacity(0.3);
                            if (status == 'Pending') color = Colors.orange.withOpacity(0.3);
                            
                            return Container(
                              margin: const EdgeInsets.all(4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${day.day}',
                                style: TextStyle(color: AppTheme.textPrimary(context)),
                              ),
                            );
                          }
                          return null; // Use default
                        },
                      ),
                    ),
                    // Legend
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildLegendItem('Approved', Colors.green.withOpacity(0.3)),
                        _buildLegendItem('Pending', Colors.orange.withOpacity(0.3)),
                        _buildLegendItem('Sunday', Colors.red.withOpacity(0.15)),
                        _buildLegendItem('Holiday', const Color(0xFF14B8A6).withOpacity(0.3)),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          if (tempStart != null) {
                            final sOnly = DateTime(tempStart!.year, tempStart!.month, tempStart!.day);
                            final eOnly = DateTime((tempEnd ?? tempStart!).year, (tempEnd ?? tempStart!).month, (tempEnd ?? tempStart!).day);
                            if (_holidaysMap.containsKey(sOnly)) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Start date falls on a company holiday (${_holidaysMap[sOnly]}).')),
                              );
                              return;
                            }
                            if (_holidaysMap.containsKey(eOnly)) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('End date falls on a company holiday (${_holidaysMap[eOnly]}).')),
                              );
                              return;
                            }
                            final eff = _calculateLeaveDays(tempStart!, tempEnd ?? tempStart!, excludeStatusMap: _existingLeavesStatus) - (_isHalfDay ? 0.5 : 0);
                            if (eff <= 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Selected leave period consists only of holidays and/or Sundays.')),
                              );
                              return;
                            }
                            Navigator.pop(ctx, DateTimeRange(start: tempStart!, end: tempEnd ?? tempStart!));
                          } else {
                            Navigator.pop(ctx);
                          }
                        },
                        style: ElevatedButton.styleFrom(
                           backgroundColor: const Color(0xFF3B82F6),
                           foregroundColor: Colors.white,
                        ),
                        child: const Text('Confirm Selection'),
                      ),
                    ),
                  )
                ],
              );
            }
          ),
        ),
      ),
      ),
    ).then((pickedRange) {
      if (pickedRange is DateTimeRange) {
        setState(() {
          _startDate = pickedRange.start;
          _endDate = pickedRange.end;
        });
      }
    });
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      children: [
        Container(
          width: 12, height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  bool _isExceedingLimit() {
    if (_startDate == null || _endDate == null || _selectedLeaveAllowedDays == null) {
      return false;
    }
    // Skip validation for "Loss of Pay" - it can be any number of days
    if (_leaveType?.toLowerCase().contains('loss of pay') ?? false) {
      return false;
    }
    // Treat 0 or negative as unlimited (no restriction)
    if (_selectedLeaveAllowedDays! <= 0) return false;
    final selectedDays = _calculateLeaveDays(_startDate!, _endDate!, excludeStatusMap: _existingLeavesStatus) - (_isHalfDay ? 0.5 : 0);
    return selectedDays > _selectedLeaveAllowedDays!;
  }

  bool _isHolidayRestricted() {
    if (_startDate == null || _endDate == null) return false;
    final s = DateTime(_startDate!.year, _startDate!.month, _startDate!.day);
    final e = DateTime(_endDate!.year, _endDate!.month, _endDate!.day);
    if (_holidaysMap.containsKey(s) || _holidaysMap.containsKey(e)) return true;
    final eff = _calculateLeaveDays(_startDate!, _endDate!, excludeStatusMap: _existingLeavesStatus) - (_isHalfDay ? 0.5 : 0);
    return eff <= 0;
  }

  Future<void> _submitLeave() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isTodayHoliday && widget.existingLeave == null) {
      showErrorDialog(context, 'Today is a company holiday ($_todayHolidayName). Leave requests cannot be submitted today.');
      return;
    }
    if (_startDate == null || _endDate == null) {
      showErrorDialog(context, 'Please select dates');
      return;
    }
    final startOnly = DateTime(_startDate!.year, _startDate!.month, _startDate!.day);
    final endOnly = DateTime(_endDate!.year, _endDate!.month, _endDate!.day);
    if (_holidaysMap.containsKey(startOnly)) {
      showErrorDialog(context, 'Start date falls on a company holiday (${_holidaysMap[startOnly]}).');
      return;
    }
    if (_holidaysMap.containsKey(endOnly)) {
      showErrorDialog(context, 'End date falls on a company holiday (${_holidaysMap[endOnly]}).');
      return;
    }
    final effectiveDays = _calculateLeaveDays(_startDate!, _endDate!, excludeStatusMap: _existingLeavesStatus) - (_isHalfDay ? 0.5 : 0);
    if (effectiveDays <= 0) {
      showErrorDialog(context, 'Selected leave period consists only of holidays and/or Sundays.');
      return;
    }
    final attended = _findAttendedDateInRange(_startDate!, _endDate!);
    if (attended != null) {
      showErrorDialog(
        context,
        'Attendance check-in has already been recorded on ${ISTHelper.formatDate(attended)}. Leave cannot be applied for days on which attendance has been recorded.',
      );
      return;
    }
    if (_isExceedingLimit()) {
      showErrorDialog(context, 'Your leave request exceeds the available balance. Please contact your manager to discuss this leave request.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      if (widget.existingLeave != null) {
        await Provider.of<AttendanceService>(context, listen: false).updateLeave(
          widget.existingLeave!['id'],
          _leaveType!,
          _startDate!,
          _endDate!,
          _reasonController.text,
          isHalfDay: _isHalfDay,
        );
      } else {
        await Provider.of<AttendanceService>(context, listen: false).applyLeave(
          _leaveType!,
          _startDate!,
          _endDate!,
          _reasonController.text,
          isHalfDay: _isHalfDay,
        );
      }
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.existingLeave != null ? 'Leave updated successfully!' : 'Leave applied successfully!')),
        );
        
        // Refresh data to show new pending leave and updated balance
        await _fetchMyLeaves();
        await _fetchUserLeaveBalance();

        // Clear form
        _reasonController.clear();
        setState(() {
          _startDate = null;
          _endDate = null;
          _leaveType = null;
          _isHalfDay = false;
        });
        // Notify parent
        widget.onSuccess?.call();
      }
    } catch (e) {
      if (mounted) {
        var msg = e.toString();
        msg = msg.replaceFirst(RegExp(r'^Exception:\s*'), '');
        showErrorDialog(context, msg);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}
