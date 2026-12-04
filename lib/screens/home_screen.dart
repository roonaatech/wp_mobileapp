import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../services/auth_service.dart';
import '../services/attendance_service.dart';
import '../utils/dialogs.dart';
import '../utils/ist_helper.dart';
import 'apply_leave_screen.dart';
import 'apply_timeoff_screen.dart';
import 'on_duty_screen.dart';
import 'kiosk_attendance_screen.dart';
import 'my_attendance_badge_screen.dart';
import 'approvals_screen.dart';
import 'shift_roster_screen.dart';
import '../widgets/app_navigation_drawer.dart';
import '../theme/app_theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<_LeaveDashboardState> _dashboardKey = GlobalKey();
  Key _timeOffKey = UniqueKey();

  bool _lastCanApproveAny = false;
  bool _syncingInitialPerms = false;
  int _pendingApprovalsCount = 0;
  int _pendingLeaveApprovals = 0;
  int _pendingTimeOffApprovals = 0;
  int _pendingOnDutyApprovals = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncPermissionsAndPendingCount();
    });
  }

  Future<void> _syncPermissionsAndPendingCount() async {
    if (!mounted) return;
    final authService = Provider.of<AuthService>(context, listen: false);
    if (authService.token != null) {
      await authService.refreshRolePermissions();
    }
    if (mounted) {
      await _refreshPendingApprovalsCount();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final authService = Provider.of<AuthService>(context);
    if (authService.isAuth && !authService.permissionsSyncedInSession && !_syncingInitialPerms) {
      _syncingInitialPerms = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          await _syncPermissionsAndPendingCount();
        } finally {
          _syncingInitialPerms = false;
        }
      });
    }
    if (authService.canApproveAny != _lastCanApproveAny) {
      _lastCanApproveAny = authService.canApproveAny;
      if (_lastCanApproveAny) {
        _refreshPendingApprovalsCount();
      } else {
        _pendingApprovalsCount = 0;
        _pendingLeaveApprovals = 0;
        _pendingTimeOffApprovals = 0;
        _pendingOnDutyApprovals = 0;
      }
    }
  }

  Future<void> _refreshPendingApprovalsCount() async {
    if (!mounted) return;
    final authService = Provider.of<AuthService>(context, listen: false);
    if (!authService.canApproveAny || authService.token == null) {
      if (mounted && _pendingApprovalsCount != 0) {
        setState(() {
          _pendingApprovalsCount = 0;
          _pendingLeaveApprovals = 0;
          _pendingTimeOffApprovals = 0;
          _pendingOnDutyApprovals = 0;
        });
      }
      return;
    }

    try {
      final service = Provider.of<AttendanceService>(context, listen: false);
      final res = await service.fetchManageableRequests(
        status: 'Pending',
        page: 1,
        limit: 100,
      );
      if (res['permissions'] is Map) {
        await authService.applyServerPermissions(
          Map<String, dynamic>.from(res['permissions'] as Map),
        );
      }
      final items = res['items'];
      int lCount = 0;
      int tCount = 0;
      int odCount = 0;
      if (items is List) {
        for (final raw in items) {
          if (raw is Map) {
            final t = (raw['type'] ?? '').toString();
            if (t == 'leave' && authService.canApproveLeave) lCount++;
            if (t == 'time_off' && authService.canApproveTimeOff) tCount++;
            if (t == 'on_duty' && authService.canApproveOnDuty) odCount++;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _pendingLeaveApprovals = lCount;
        _pendingTimeOffApprovals = tCount;
        _pendingOnDutyApprovals = odCount;
        _pendingApprovalsCount = lCount + tCount + odCount;
      });
    } catch (_) {}
  }

  Future<void> _openApprovalsScreen() async {
    final authService = Provider.of<AuthService>(context, listen: false);
    if (!authService.canApproveAny) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => ApprovalsScreen(
          onBack: () => Navigator.of(ctx).pop(),
          onApprovalChanged: _refreshPendingApprovalsCount,
        ),
      ),
    );
    _refreshPendingApprovalsCount();
    _dashboardKey.currentState?._loadLeaves();
  }

  Future<void> _openShiftRosterScreen() async {
    final authService = Provider.of<AuthService>(context, listen: false);
    if (!authService.canManageSchedule) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => ShiftRosterScreen(
          onBack: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  String _activeDrawerKey(AuthService authService) {
    final bool att = authService.isAttendanceModuleEnabled;
    if (_currentIndex == 0) return 'home';
    if (att) {
      if (_currentIndex == 1) return 'badge';
      if (_currentIndex == 2) return 'leave';
      if (_currentIndex == 3) return 'timeoff';
      if (_currentIndex == 4) return 'onduty';
    } else {
      if (_currentIndex == 1) return 'leave';
      if (_currentIndex == 2) return 'timeoff';
      if (_currentIndex == 3) return 'onduty';
    }
    return 'home';
  }

  void _handleDrawerSelect(String key) {
    final authService = Provider.of<AuthService>(context, listen: false);
    final bool att = authService.isAttendanceModuleEnabled;
    switch (key) {
      case 'home':
        _onTabTapped(0);
        break;
      case 'badge':
        if (att) _onTabTapped(1);
        break;
      case 'leave':
        _onTabTapped(att ? 2 : 1);
        break;
      case 'timeoff':
        _onTabTapped(att ? 3 : 2);
        break;
      case 'onduty':
        _onTabTapped(att ? 4 : 3);
        break;
      case 'approvals':
        _openApprovalsScreen();
        break;
      case 'shift_roster':
        _openShiftRosterScreen();
        break;
      case 'change_password':
        Navigator.pushNamed(context, '/change-password');
        break;
    }
  }

  void _onTabTapped(int index) {
    if (index == 0 && _currentIndex == 0) {
      // If tapping Home while on Home, refresh
      _dashboardKey.currentState?._loadLeaves();
      _refreshPendingApprovalsCount();
    } else {
      final authService = Provider.of<AuthService>(context, listen: false);
      final int timeOffIndex = authService.isAttendanceModuleEnabled ? 3 : 2;
      if (index == timeOffIndex) {
        // Reset Time-Off screen when navigating to it
        _timeOffKey = UniqueKey();
      }
      setState(() {
        _currentIndex = index;
      });
      // If coming back to home, refresh
      if (index == 0) {
        _dashboardKey.currentState?._loadLeaves();
        _refreshPendingApprovalsCount();
      }
    }
  }

  void _goToHomeAndRefresh() {
    setState(() => _currentIndex = 0);
    _dashboardKey.currentState?._loadLeaves();
  }

  void _handleEdit(Map<String, dynamic> item) {
    String type = item['type'] ?? 'leave';
    
    if (type == 'time_off') {
       Navigator.of(context).push(
        MaterialPageRoute(
          builder: (ctx) => ApplyTimeOffScreen(
            existingRequest: item,
            onSuccess: () {
              Navigator.pop(ctx);
              _dashboardKey.currentState?._loadLeaves();
            },
          ),
        ),
      );
      return;
    }

    bool isLeave = type == 'leave';
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => isLeave
            ? ApplyLeaveScreen(existingLeave: item, onSuccess: () {
                Navigator.pop(ctx);
                _dashboardKey.currentState?._loadLeaves();
              })
            : OnDutyScreen(existingLog: item, onVisitEnded: () {
                 Navigator.pop(ctx);
                _dashboardKey.currentState?._loadLeaves();
            }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final bool canAccessAttendance = authService.canAccessAttendancePortal;
    final bool attendanceEnabled = authService.isAttendanceModuleEnabled;

    if (canAccessAttendance) {
      if (!attendanceEnabled) {
        return Scaffold(
          backgroundColor: const Color(0xFF0F172A),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(28.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.amber.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.lock_clock_rounded,
                      color: Colors.amber,
                      size: 40,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Attendance Module Disabled',
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'The Attendance & Terminal module is currently disabled by your organization administrator in General Settings.',
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 14,
                      color: Colors.grey.shade400,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  OutlinedButton.icon(
                    onPressed: () => authService.logout(),
                    icon: const Icon(Icons.logout, color: Colors.white70),
                    label: const Text('Sign Out', style: TextStyle(color: Colors.white70)),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: Colors.grey.shade700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      return Scaffold(
        body: const KioskAttendanceScreen(),
        bottomNavigationBar: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Colors.grey.shade200)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 10,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildNavItem(
                icon: Icons.qr_code_scanner_rounded, 
                label: 'QR Terminal', 
                index: 0,
              ),
            ],
          ),
        ),
      );
    }

    final List<Widget> screens = [
      LeaveDashboard(
        key: _dashboardKey,
        pendingApprovalsCount: _pendingApprovalsCount,
        pendingLeaveApprovals: _pendingLeaveApprovals,
        pendingTimeOffApprovals: _pendingTimeOffApprovals,
        pendingOnDutyApprovals: _pendingOnDutyApprovals,
        onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
        onOpenApprovals: _openApprovalsScreen,
        onQuickAction: _handleDrawerSelect,
      ),
      if (attendanceEnabled) MyAttendanceBadgeScreen(onBackToHome: _goToHomeAndRefresh),
      ApplyLeaveScreen(onSuccess: _goToHomeAndRefresh),
      ApplyTimeOffScreen(key: _timeOffKey, onSuccess: _goToHomeAndRefresh),
      OnDutyScreen(onVisitEnded: _goToHomeAndRefresh),
    ];

    final int effectiveIndex = _currentIndex >= screens.length ? 0 : _currentIndex;

    return PopScope(
      canPop: effectiveIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (effectiveIndex != 0) {
          _goToHomeAndRefresh();
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: AppNavigationDrawer(
          activeItem: _activeDrawerKey(authService),
          pendingApprovalsCount: _pendingApprovalsCount,
          onSelectItem: _handleDrawerSelect,
          onSignOut: () => authService.logout(),
        ),
        onDrawerChanged: (isOpened) {
          if (isOpened) {
            _syncPermissionsAndPendingCount();
          }
        },
        body: IndexedStack(
          index: effectiveIndex,
          children: screens,
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon, 
    required String label, 
    required int index,
  }) {
    final isSelected = _currentIndex == index;
    final color = isSelected ? const Color(0xFF3B82F6) : Colors.grey[600];
    
    return Expanded(
      child: InkWell(
        onTap: () => _onTabTapped(index),
        borderRadius: BorderRadius.circular(50),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  color: color, 
                  fontSize: 11, 
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LeaveDashboard extends StatefulWidget {
  final int pendingApprovalsCount;
  final int pendingLeaveApprovals;
  final int pendingTimeOffApprovals;
  final int pendingOnDutyApprovals;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenApprovals;
  final ValueChanged<String>? onQuickAction;

  const LeaveDashboard({
    super.key,
    this.pendingApprovalsCount = 0,
    this.pendingLeaveApprovals = 0,
    this.pendingTimeOffApprovals = 0,
    this.pendingOnDutyApprovals = 0,
    this.onOpenDrawer,
    this.onOpenApprovals,
    this.onQuickAction,
  });

  @override
  State<LeaveDashboard> createState() => _LeaveDashboardState();
}

class _LeaveDashboardState extends State<LeaveDashboard> {
  bool _isLoading = true;
  List<dynamic> _leaves = [];
  String? _selectedFilter;
  List<dynamic> _filteredLeaves = [];
  int _selectedYear = ISTHelper.now().year;
  Set<int> _availableYears = {};
  Map<String, String> _holidaysMap = {};
  bool _isTodayHoliday = false;
  String? _todayHolidayName;
  final ScrollController _statsScrollController = ScrollController();
  Map<String, dynamic> _stats = {
    'totalLeaves': 0,
    'pendingLeaves': 0,
    'approvedLeaves': 0,
    'rejectedLeaves': 0,
    'activeOnDuty': 0,
    'onDutyLeaves': 0
  };

  @override
  void initState() {
    super.initState();
    _loadLeaves();
  }

  @override
  void dispose() {
    _statsScrollController.dispose();
    super.dispose();
  }

  void _scrollStatsLeft() {
    _statsScrollController.animateTo(
      _statsScrollController.offset - 150,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _scrollStatsRight() {
    _statsScrollController.animateTo(
      _statsScrollController.offset + 150,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _loadLeaves() async {
    // Check if mounted before setting state
    if (!mounted) return;
    setState(() => _isLoading = true);
    
    try {
      final service = Provider.of<AttendanceService>(context, listen: false);
      try {
        final authSvc = Provider.of<AuthService>(context, listen: false);
        authSvc.refreshGlobalSettings();
        authSvc.refreshRolePermissions();
      } catch (_) {}
      final leaves = await service.getMyLeaves();
      final stats = await service.getDashboardStats();
      Map<String, String> holidaysMap = {};
      try {
        holidaysMap = await service.getHolidaysMap();
      } catch (_) {}
      final todayStr = DateFormat('yyyy-MM-dd').format(ISTHelper.now());
      final holidayName = holidaysMap[todayStr];
      
      if (mounted) {
        // Extract available years from leaves data
        Set<int> years = {};
        for (var item in leaves) {
          try {
            DateTime? date;
            if (item['type'] == 'leave') {
              date = ISTHelper.parseUTCtoIST(item['start'].toString());
            } else if (item['type'] == 'time_off') {
               // For time_off, backend sends start/end as date.
               date = ISTHelper.parseUTCtoIST(item['date']?.toString() ?? item['start'].toString());
            } else {
              date = ISTHelper.parseUTCtoIST(item['start'].toString());
            }
            if (date != null) {
              years.add(date.year);
            }
          } catch (e) {
            // Skip items with invalid dates
          }
        }
        // Always include current year
        years.add(ISTHelper.now().year);

        setState(() {
          _leaves = leaves;
          _stats = stats;
          _holidaysMap = holidaysMap;
          _isTodayHoliday = holidayName != null;
          _todayHolidayName = holidayName;
          _availableYears = years;
          _selectedYear = ISTHelper.now().year;
          // Always default to Pending filter on home page
          _selectedFilter = 'Pending';
          _applyFilterAndYear('Pending', _selectedYear);
        });
      }
    } catch (error) {
      print('[HomeScreen Error] $error');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyFilter(String? filterName) {
    _applyFilterAndYear(filterName, _selectedYear);
  }

  void _applyFilterAndYear(String? filterName, int year) {
    final filtered = _leaves.where((item) {
      // First filter by year
      // First filter by year
      try {
        DateTime? date;
        if (item['type'] == 'leave') {
          date = ISTHelper.parseUTCtoIST(item['start'].toString());
        } else if (item['type'] == 'time_off') {
          date = ISTHelper.parseUTCtoIST(item['date']?.toString() ?? item['start'].toString());
        } else {
          date = ISTHelper.parseUTCtoIST(item['start'].toString());
        }
        if (date == null || date.year != year) {
          return false;
        }
      } catch (e) {
        return false;
      }
      
      // Then apply status/type filter
      if (filterName == null) {
        return true;
      }
      
      switch (filterName) {
        case 'Total Leaves':
          return item['type'] == 'leave';
        case 'Total On-Duty':
          return item['type'] == 'on-duty' || item['type'] == 'on_duty';
        case 'Approved':
          return item['status']?.toLowerCase() == 'approved';
        case 'Rejected':
          return item['status']?.toLowerCase() == 'rejected';
        case 'Pending':
          return item['status']?.toLowerCase() == 'pending';
        case 'Total Time-Off':
          return item['type'] == 'time_off';
        case 'Active On-Duty':
          return (item['type'] == 'on-duty' || item['type'] == 'on_duty') && item['end'] == null;
        default:
          return true;
      }
    }).toList();
    
    // Calculate stats for the selected year
    final yearLeaves = _leaves.where((item) {
      try {
        DateTime? date = DateTime.tryParse(item['start'].toString());
        return date != null && date.year == year;
      } catch (e) {
        return false;
      }
    }).toList();

    int totalLeaves = 0;
    int onDutyLeaves = 0;
    int timeOffLeaves = 0;
    int pendingLeaves = 0;
    int approvedLeaves = 0;
    int rejectedLeaves = 0;
    int activeOnDuty = 0;

    for (var item in yearLeaves) {
      final status = item['status']?.toLowerCase() ?? '';
      final type = item['type'];

      if (type == 'leave') {
        totalLeaves++;
        if (status == 'pending') pendingLeaves++;
        if (status == 'approved') approvedLeaves++;
        if (status == 'rejected') rejectedLeaves++;
      } else if (type == 'time_off') {
        timeOffLeaves++;
        if (status == 'pending') pendingLeaves++;
        if (status == 'approved') approvedLeaves++;
        if (status == 'rejected') rejectedLeaves++;
      } else if (type == 'on-duty' || type == 'on_duty') {
        onDutyLeaves++;
        if (status == 'pending') pendingLeaves++;
        if (status == 'approved') approvedLeaves++;
        if (status == 'rejected') rejectedLeaves++;
        if (item['end'] == null) activeOnDuty++;
      }
    }

    // Update both filtered leaves and stats together
    _filteredLeaves = filtered;
    _stats = {
      'totalLeaves': totalLeaves,
      'pendingLeaves': pendingLeaves,
      'approvedLeaves': approvedLeaves,
      'rejectedLeaves': rejectedLeaves,
      'activeOnDuty': activeOnDuty,
      'onDutyLeaves': onDutyLeaves,
      'timeOffLeaves': timeOffLeaves,
    };
  }

  List<dynamic> _getUpcomingLeaves() {
    final now = ISTHelper.now();
    final today = DateTime(now.year, now.month, now.day);
    final ninetyDaysFromNow = today.add(const Duration(days: 90));
    
    return _leaves.where((item) {
      if (item['status']?.toLowerCase() != 'approved' && item['status']?.toLowerCase() != 'pending') return false;
      try {
        DateTime? startDate;
        if (item['type'] == 'time_off') {
          startDate = DateTime.tryParse(item['date']?.toString() ?? item['start'].toString());
        } else {
           startDate = DateTime.tryParse(item['start'].toString());
        }
        
        if (startDate == null) return false;
        return (startDate.isAtSameMomentAs(today) || startDate.isAfter(today)) && 
               startDate.isBefore(ninetyDaysFromNow);
      } catch (e) {
        return false;
      }
    }).toList()..sort((a, b) {
       final dateA = ISTHelper.parseUTCtoIST(a['start']?.toString() ?? a['date']?.toString() ?? '');
       final dateB = ISTHelper.parseUTCtoIST(b['start']?.toString() ?? b['date']?.toString() ?? '');
       return dateA.compareTo(dateB);
    });
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved': return const Color(0xFF4CAF50);
      case 'rejected': return const Color(0xFFC1272D);
      case 'pending': return const Color(0xFFFFA000);
      case 'active': return const Color(0xFF8FA3D1);
      case 'completed': return Colors.grey;
      default: return const Color(0xFFC1272D);
    }
  }

  Color _getStatusBackgroundColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved': return const Color(0xFFE8F5E9);
      case 'rejected': return const Color(0xFFFFEBEE);
      case 'pending': return const Color(0xFFFFF8E1);
      case 'active': return const Color(0xFFE3F2FD);
      case 'completed': return const Color(0xFFF5F5F5);
      default: return Colors.grey[50]!;
    }
  }

  String _formatDateRange(dynamic item) {
    if (item['type'] == 'time_off') {
      try {
        final date = ISTHelper.parseUTCtoIST(item['date'] ?? item['start'].toString());
        final dateStr = ISTHelper.formatDate(date);
        
        final startF = item['start_time'] != null ? ISTHelper.formatTime(item['start_time']) : '';
        final endF = item['end_time'] != null ? ISTHelper.formatTime(item['end_time']) : '';
        
        return '$dateStr ($startF - $endF)';
      } catch (e) {
        return item['start'].toString();
      }
    } else if (item['type'] == 'leave') {
      try {
        final start = ISTHelper.parseUTCtoIST(item['start'].toString());
        final end = ISTHelper.parseUTCtoIST(item['end'].toString());
        final startStr = ISTHelper.formatDate(start);
        final endStr = ISTHelper.formatDate(end);
        if (startStr == endStr) {
          return startStr;
        }
        return '$startStr  -  $endStr';
      } catch (e) {
        return '${item['start']}  -  ${item['end']}';
      }
    } else {
      // On-Duty
      try {
        final start = ISTHelper.parseUTCtoIST(item['start'].toString());
        final end = item['end'] != null ? ISTHelper.parseUTCtoIST(item['end'].toString()) : null;

        String dateRange = '${ISTHelper.formatDate(start)} ${ISTHelper.formatTime(start)}';

        if (end != null) {
          dateRange += ' - ${ISTHelper.formatTime(end)}';
        } else {
          dateRange += ' (Active)';
        }
        return dateRange;
      } catch (e) {
        return item['start'].toString();
      }
    }
  }

  TimeOfDay? _parseTimeString(String? timeStr) {
    if (timeStr == null) return null;
    try {
      final parts = timeStr.split(':');
      return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    } catch (e) {
      return null;
    }
  }

  Widget _buildStatCard(String label, String count, Color color) {
    final isSelected = _selectedFilter == label;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedFilter = label;
          _applyFilterAndYear(label, _selectedYear);
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
          border: isSelected ? Border.all(color: Colors.white, width: 2) : null,
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.3),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(count, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteRequest(int id, {bool isOnDuty = false, bool isTimeOff = false}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Deletion'),
        content: const Text('Are you sure you want to delete this request? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final service = Provider.of<AttendanceService>(context, listen: false);
        await service.deleteLeaveOrOnDuty(id, isOnDuty: isOnDuty, isTimeOff: isTimeOff);
        
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Request deleted successfully!')),
        );
        
        _loadLeaves();
      } catch (error) {
        showErrorDialog(context, 'Failed to delete request: $error');
      }
    }
  }

  void _showDetailsModal(Map<String, dynamic> item, bool isLeave, String dateRange) {
    final status = item['status'];
    final statusColor = _getStatusColor(status);
    
    // Custom Title Logic for Time-Off
    String title = isLeave ? item['title'] : 'On-Duty: ${item['title'].toString().replaceAll('On-Duty: ', '')}';
    if (item['type'] == 'time_off') {
       try {
         final date = ISTHelper.parseUTCtoIST(item['date'] ?? item['start'].toString());
         final formattedDate = ISTHelper.formatDate(date);
         
         // Extract duration from subtitle (e.g., "3hrs : reason")
         // Backend returns subtitle as "3hrs : reason" or "duration : reason"
         final subtitle = item['subtitle'] ?? '';
         final parts = subtitle.toString().split(' : ');
         final duration = parts.isNotEmpty ? parts[0] : '';
         
         title = '$duration on $formattedDate';
       } catch (e) {
         title = 'Time-Off';
       }
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle bar
              Center(
                child: Container(
                  width: 60,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              
              // Title and Status
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF3B82F6),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: statusColor),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              
              // Request ID
              if (item['id'] != null) ...[
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.tag, size: 14, color: Colors.grey[600]),
                      const SizedBox(width: 8),
                      Text(
                        'Request ID: ${item['id']}',
                        style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Date Range
              Row(
                children: [
                  const Icon(Icons.calendar_today, size: 16, color: Color(0xFF3B82F6)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      dateRange,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              
              // Days/Hours (if leave)
              if (isLeave && item['type'] != 'time_off' && item['days_requested'] != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.access_time, size: 16, color: Colors.blue.shade700),
                          const SizedBox(width: 10),
                          Text(
                            'Duration: ${item['days_requested']} day(s)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: Colors.blue.shade700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Requester Info
              if (item['requester'] != null) ...[
                Text(
                  'Requester Information',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item['requester']['firstname']} ${item['requester']['lastname']}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (item['requester']['email'] != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          item['requester']['email'],
                          style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                        ),
                      ],
                      if (item['requester']['department'] != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Dept: ${item['requester']['department']}',
                          style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Manager Info
              if (item['manager'] != null) ...[
                Text(
                  'Manager',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${item['manager']['firstname']} ${item['manager']['lastname']}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Subtitle/Location (Hide if Time-Off since it's in title/date)
              if (item['type'] != 'time_off' && item['subtitle'] != null) ...[
                if (item['type'] == 'on_duty' || item['type'] == 'on-duty') ...[
                  Text(
                    'Start Location',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item['location'] ?? 'N/A',
                    style: TextStyle(color: Colors.grey[700], fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  if (item['end_location'] != null && item['end_location'].toString().isNotEmpty) ...[
                    Text(
                      'End Location',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[700],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item['end_location'],
                      style: TextStyle(color: Colors.grey[700], fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    'Purpose',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item['purpose'] ?? 'N/A',
                    style: TextStyle(color: Colors.grey[700], fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                ] else ...[
                  Text(
                    'Details',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item['subtitle'],
                    style: TextStyle(color: Colors.grey[700], fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
              
              // Reason/Notes
              if (item['reason'] != null && item['reason'].toString().isNotEmpty) ...[
                Text(
                  'Reason',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.grey[300]!),
                  ),
                  child: Text(
                    item['reason'],
                    style: TextStyle(color: Colors.grey[700], fontSize: 12),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Comments/Notes
              if (item['comment'] != null && item['comment'].toString().isNotEmpty) ...[
                Text(
                  'Notes',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.grey[300]!),
                  ),
                  child: Text(
                    item['comment'],
                    style: TextStyle(color: Colors.grey[700], fontSize: 12),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Rejection Reason
              if (item['rejection_reason'] != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade300),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline, size: 16, color: Colors.red.shade700),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Rejection Reason',
                              style: TextStyle(
                                color: Colors.red.shade700,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item['rejection_reason'],
                              style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Approver Info
              if (item['approver'] != null && status != 'Pending') ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: status == 'Rejected' ? Colors.red.shade50 : Colors.green.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: status == 'Rejected' ? Colors.red.shade300 : Colors.green.shade300,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        status == 'Rejected' ? Icons.cancel : Icons.check_circle,
                        size: 16,
                        color: status == 'Rejected' ? Colors.red.shade700 : Colors.green.shade700,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${status == 'Rejected' ? 'Rejected' : 'Approved'} by',
                              style: TextStyle(
                                color: status == 'Rejected' ? Colors.red.shade700 : Colors.green.shade700,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${item['approver']['firstname']} ${item['approver']['lastname']}',
                              style: TextStyle(
                                color: status == 'Rejected' ? Colors.red.shade700 : Colors.green.shade700,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Timestamps
              if (item['createdAt'] != null || item['updatedAt'] != null) ...[
                Text(
                  'Activity Timeline',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey[200]!),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item['createdAt'] != null) ...[
                        Row(
                          children: [
                            Icon(Icons.add_circle_outline, size: 14, color: Colors.blue[600]),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Created',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey[600]),
                                  ),
                                  Text(
                                    ISTHelper.formatDateTime(ISTHelper.parseUTCtoIST(item['createdAt'])),
                                    style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (item['createdAt'] != null && (item['updatedAt'] != null || status != 'Pending')) ...[
                        const SizedBox(height: 10),
                      ],
                      if (item['updatedAt'] != null && item['updatedAt'] != item['createdAt']) ...[
                        Row(
                          children: [
                            Icon(Icons.update, size: 14, color: Colors.orange[600]),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Last Updated',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey[600]),
                                  ),
                                  Text(
                                    ISTHelper.formatDateTime(ISTHelper.parseUTCtoIST(item['updatedAt'])),
                                    style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (status != 'Pending' && item['approver'] != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(
                              status == 'Rejected' ? Icons.cancel : Icons.check_circle_outline,
                              size: 14,
                              color: status == 'Rejected' ? Colors.red[600] : Colors.green[600],
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    status == 'Rejected' ? 'Rejected' : 'Approved',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                  Text(
                                    'By ${item['approver']['firstname']} ${item['approver']['lastname']}',
                                    style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              // Close Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text(
                    'Close',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
      isScrollControlled: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final bool isWfhDay = authService.isWfhToday;
    final String userName = (authService.userName ?? 'User').trim();
    final String userInitial = userName.isNotEmpty ? userName[0].toUpperCase() : 'U';

    final int totalLeavesCount = (_stats['totalLeaves'] as num?)?.toInt() ?? 0;
    final int totalOnDutyCount = (_stats['onDutyLeaves'] as num?)?.toInt() ?? 0;
    final int totalTimeOffCount = (_stats['timeOffLeaves'] as num?)?.toInt() ?? 0;
    final int pendingCount = (_stats['pendingLeaves'] as num?)?.toInt() ?? 0;
    final int approvedCount = (_stats['approvedLeaves'] as num?)?.toInt() ?? 0;
    final int rejectedCount = (_stats['rejectedLeaves'] as num?)?.toInt() ?? 0;
    final int activeOnDutyCount = (_stats['activeOnDuty'] as num?)?.toInt() ?? 0;
    final int totalRequests = totalLeavesCount + totalOnDutyCount + totalTimeOffCount;

    final sortedYears = _availableYears.toList()..sort((a, b) => b.compareTo(a));
    if (sortedYears.isEmpty) sortedYears.add(_selectedYear);

    final bool isDark = AppTheme.isDark(context);
    final Color textPrimary = AppTheme.textPrimary(context);
    final Color textSecondary = AppTheme.textSecondary(context);
    final Color borderColor = AppTheme.border(context);
    final Color surfaceCard = AppTheme.cardBg(context);
    final Color accentColor = AppTheme.accentText(context);

    return Container(
      decoration: AppTheme.pageBackground(context),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top Bar (Theme-aware)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: widget.onOpenDrawer,
                    icon: Icon(Icons.menu_rounded, color: textPrimary, size: 24),
                    tooltip: 'Menu',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                  ),
                  const Spacer(),
                  if (authService.isAttendanceModuleEnabled)
                    IconButton(
                      onPressed: () => widget.onQuickAction?.call('badge'),
                      tooltip: isWfhDay ? 'WFH Punch' : 'My Badge',
                      icon: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            Icons.qr_code_2_rounded,
                            color: textPrimary,
                            size: 22,
                          ),
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (authService.canApproveAny && widget.onOpenApprovals != null)
                    IconButton(
                      onPressed: widget.onOpenApprovals,
                      tooltip: 'Approvals',
                      icon: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            Icons.notifications_none_rounded,
                            color: textPrimary,
                            size: 23,
                          ),
                          if (widget.pendingApprovalsCount > 0)
                            Positioned(
                              right: -1,
                              top: -1,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Container(
                    width: 1,
                    height: 22,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    color: isDark ? AppTheme.darkBorderStrong : AppTheme.hairline,
                  ),
                  GestureDetector(
                    onTap: () => _showUserProfileSheet(context, authService),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppTheme.brandGradient,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        userInitial,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Title Row: Eyebrow + Large Title + Year Selector + Gradient '+' Button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              _isTodayHoliday
                                  ? 'Holiday • $_todayHolidayName'
                                  : 'WorkPulse',
                              style: TextStyle(
                                color: accentColor,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text('  •  ', style: TextStyle(color: textSecondary, fontSize: 12)),
                            DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                value: sortedYears.contains(_selectedYear) ? _selectedYear : sortedYears.first,
                                isDense: true,
                                dropdownColor: surfaceCard,
                                icon: Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: accentColor),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: accentColor,
                                ),
                                items: sortedYears
                                    .map((y) => DropdownMenuItem<int>(value: y, child: Text(y.toString())))
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() {
                                      _selectedYear = val;
                                      _applyFilterAndYear(_selectedFilter, val);
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'My Requests',
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Signature Gradient '+' Quick Action Button
                  PopupMenuButton<String>(
                    tooltip: 'New Request',
                    offset: const Offset(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: isDark ? AppTheme.darkBorderStrong : AppTheme.hairline),
                    ),
                    color: surfaceCard,
                    elevation: 6,
                    onSelected: (val) => widget.onQuickAction?.call(val),
                    itemBuilder: (ctx) => [
                      PopupMenuItem(
                        value: 'leave',
                        child: Row(
                          children: [
                            Icon(Icons.calendar_today_outlined, size: 18, color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo),
                            const SizedBox(width: 10),
                            Text('Apply Leave', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: textPrimary)),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'timeoff',
                        child: Row(
                          children: [
                            Icon(Icons.access_time_rounded, size: 18, color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo),
                            const SizedBox(width: 10),
                            Text('Apply Time-Off', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: textPrimary)),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'onduty',
                        child: Row(
                          children: [
                            Icon(Icons.business_center_outlined, size: 18, color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo),
                            const SizedBox(width: 10),
                            Text('Start On-Duty', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: textPrimary)),
                          ],
                        ),
                      ),
                    ],
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: AppTheme.brandGradient,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x554F46E5),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
                    ),
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: borderColor),

            // Segmented Bar: All | Pending | Approved
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkSurface : AppTheme.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    _buildEditorialSegment(
                      label: 'All',
                      count: totalRequests,
                      isSelected: _selectedFilter == null,
                      onTap: () {
                        setState(() {
                          _selectedFilter = null;
                          _applyFilterAndYear(null, _selectedYear);
                        });
                      },
                    ),
                    _buildEditorialSegment(
                      label: 'Pending',
                      count: pendingCount,
                      isSelected: _selectedFilter == 'Pending',
                      onTap: () {
                        setState(() {
                          _selectedFilter = 'Pending';
                          _applyFilterAndYear('Pending', _selectedYear);
                        });
                      },
                    ),
                    _buildEditorialSegment(
                      label: 'Approved',
                      count: approvedCount,
                      isSelected: _selectedFilter == 'Approved',
                      onTap: () {
                        setState(() {
                          _selectedFilter = 'Approved';
                          _applyFilterAndYear('Approved', _selectedYear);
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),

            // Compact Type Filter Row (Leave / Time-Off / On-Duty / Rejected)
            SizedBox(
              height: 32,
              child: ListView(
                controller: _statsScrollController,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  _buildCompactFilterPill('Total Leaves', 'Leave ($totalLeavesCount)'),
                  _buildCompactFilterPill('Total Time-Off', 'Time-Off ($totalTimeOffCount)'),
                  _buildCompactFilterPill('Total On-Duty', 'On-Duty ($totalOnDutyCount)'),
                  _buildCompactFilterPill('Rejected', 'Rejected ($rejectedCount)'),
                  if (activeOnDutyCount > 0)
                    _buildCompactFilterPill('Active On-Duty', 'Active ($activeOnDutyCount)'),
                ],
              ),
            ),
            const SizedBox(height: 10),

            Divider(height: 1, color: borderColor),

            // Requests List
            Expanded(
              child: _isLoading
                  ? Center(child: CircularProgressIndicator(color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo))
                  : _filteredLeaves.isEmpty
                      ? _buildEmptyStateWithUpcoming()
                      : RefreshIndicator(
                          color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo,
                          backgroundColor: surfaceCard,
                          onRefresh: _loadLeaves,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
                            itemCount: _filteredLeaves.length,
                            itemBuilder: (context, index) => _buildLeaveItem(_filteredLeaves[index]),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  void _showUserProfileSheet(BuildContext context, AuthService authService) {
    final String name = (authService.userName ?? 'User').trim();
    final String initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';
    final String email = (authService.userEmail ?? '').trim();
    final String role = (authService.roleName ?? 'Employee').trim();
    final String staffId = (authService.userId ?? '').trim();
    final String workMode = authService.isWfhToday ? 'Work From Home' : 'In Office';

    final bool isDark = AppTheme.isDark(context);
    final Color sheetBg = isDark ? AppTheme.darkBgMid : Colors.white;
    final Color cardBg = isDark ? AppTheme.darkSurface : const Color(0xFFF8FAFC);
    final Color borderCol = isDark ? AppTheme.darkBorder : AppTheme.hairline;
    final Color textPrimary = AppTheme.textPrimary(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: isDark ? AppTheme.darkBorderStrong : AppTheme.hairline, width: 1),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkBorderStrong : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              // Avatar + Name + Role Badge
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppTheme.brandGradient,
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                name,
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkIndigoBg : const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: isDark ? AppTheme.darkIndigoBorder : const Color(0xFFC7D2FE)),
                ),
                child: Text(
                  role,
                  style: TextStyle(
                    color: isDark ? AppTheme.brandIndigoSoft : AppTheme.brandIndigo,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // Details Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderCol),
                ),
                child: Column(
                  children: [
                    if (email.isNotEmpty)
                      _buildProfileDetailRow(ctx, Icons.email_outlined, 'Email', email),
                    if (email.isNotEmpty && staffId.isNotEmpty)
                      Divider(height: 20, color: borderCol),
                    if (staffId.isNotEmpty)
                      _buildProfileDetailRow(ctx, Icons.badge_outlined, 'Staff ID', '#$staffId'),
                    Divider(height: 20, color: borderCol),
                    _buildProfileDetailRow(ctx, Icons.work_outline_rounded, 'Today\'s Mode', workMode),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? AppTheme.darkBorder : AppTheme.surfaceMuted,
                    foregroundColor: textPrimary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: isDark ? AppTheme.darkBorderStrong : AppTheme.hairline),
                    ),
                  ),
                  child: const Text(
                    'Close',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileDetailRow(BuildContext context, IconData icon, String label, String value) {
    final bool isDark = AppTheme.isDark(context);
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkIndigoBg : const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            icon,
            size: 17,
            color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: AppTheme.textSecondary(context),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  color: AppTheme.textPrimary(context),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEditorialSegment({
    required String label,
    required int count,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final bool isDark = AppTheme.isDark(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppTheme.darkIndigoBg : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: isSelected
                ? Border.all(
                    color: isDark ? AppTheme.darkIndigoBorder : AppTheme.hairline,
                    width: 1,
                  )
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? AppTheme.textPrimary(context)
                      : AppTheme.textSecondary(context),
                ),
              ),
              if (isSelected && count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
                  decoration: BoxDecoration(
                    gradient: AppTheme.brandGradient,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    count.toString(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactFilterPill(String filterKey, String label) {
    final bool isSelected = _selectedFilter == filterKey;
    final bool isDark = AppTheme.isDark(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedFilter = isSelected ? null : filterKey;
            _applyFilterAndYear(_selectedFilter, _selectedYear);
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            gradient: isSelected ? AppTheme.brandGradient : null,
            color: isSelected ? null : (isDark ? AppTheme.darkSurface : Colors.white),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF6366F1)
                  : AppTheme.border(context),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isSelected
                  ? Colors.white
                  : (isDark ? const Color(0xFFCBD5E1) : AppTheme.mutedSlate),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyStateWithUpcoming() {
    final upcoming = _getUpcomingLeaves();
    
    if (upcoming.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.info_outline, size: 48, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              _selectedFilter == null ? 'No leave history found' : 'No items found for this filter',
              style: TextStyle(color: Colors.grey[600], fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: Text(
              _selectedFilter == null ? 'No leave history found' : 'No items found for this filter',
              style: TextStyle(color: Colors.grey[600], fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.event, size: 18, color: Color(0xFF3B82F6)),
              SizedBox(width: 8),
              Text(
                'Upcoming Leaves (Next 90 Days)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF3B82F6),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: upcoming.length,
            itemBuilder: (context, index) => _buildLeaveItem(upcoming[index]),
          ),
        ),
      ],
    );
  }

  Widget _buildLeaveItem(Map<String, dynamic> item) {
    final isLeave = item['type'] == 'leave';
    final dateRange = _formatDateRange(item);

    return GestureDetector(
      onTap: () => _showDetailsModal(item, isLeave, dateRange),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: AppTheme.isDark(context)
                ? const [Color(0xFF111827), Color(0xFF0F172A)]
                : [Colors.white, const Color(0xFFF8FAFC)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppTheme.border(context),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.brandIndigo.withOpacity(AppTheme.isDark(context) ? 0.10 : 0.05),
              blurRadius: 14,
              offset: const Offset(0, 4),
              spreadRadius: 0,
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          isLeave ? const Color(0xFF3B82F6) : (item['type'] == 'time_off' ? Colors.teal : const Color(0xFFC1272D)),
                          isLeave ? const Color(0xFF8B5CF6) : (item['type'] == 'time_off' ? Colors.tealAccent.shade700 : const Color(0xFFD63A44)),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: (isLeave ? const Color(0xFF3B82F6) : const Color(0xFFC1272D)).withOpacity(0.2),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Text(
                      isLeave ? item['title'] : (item['type'] == 'time_off' ? 'Time Off' : 'On-Duty'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _getStatusColor(item['status']).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _getStatusColor(item['status']).withOpacity(0.4),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      item['status'],
                      style: TextStyle(
                        color: _getStatusColor(item['status']),
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isLeave && item['type'] != 'time_off') ...[
                          Text(
                            item['title'].toString().replaceAll('On-Duty: ', ''),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: AppTheme.textPrimary(context),
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        if (item['type'] == 'time_off') ...[
                           Text(
                            item['subtitle'] ?? 'Time Off',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: AppTheme.textPrimary(context),
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: AppTheme.isDark(context)
                                    ? AppTheme.darkIndigoBg
                                    : const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                Icons.calendar_today,
                                size: 13,
                                color: AppTheme.isDark(context)
                                    ? AppTheme.brandIndigoLight
                                    : AppTheme.brandIndigo,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              dateRange,
                              style: TextStyle(
                                fontWeight: FontWeight.w500,
                                fontSize: 12,
                                color: AppTheme.textSecondary(context),
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (item['status']?.toLowerCase() == 'pending') ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Colors.blue[50]!, Colors.blue[100]!],
                          ),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.blue[200]!),
                        ),
                        child: IconButton(
                          icon: Icon(Icons.edit, color: Colors.blue[700], size: 16),
                          onPressed: () => (context.findAncestorStateOfType<_HomeScreenState>()?._handleEdit(item)),
                          tooltip: 'Edit',
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Colors.red[50]!, Colors.red[100]!],
                          ),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red[200]!),
                        ),
                        child: IconButton(
                          icon: Icon(Icons.delete, color: Colors.red[700], size: 16),
                          onPressed: () {
                            try {
                              int id;
                              if (item['id'] is int) {
                                id = item['id'];
                              } else {
                                id = int.parse(item['id'].toString().trim());
                              }
                              final itemType = item['type']?.toString() ?? '';
                              final isOnDuty = itemType == 'on-duty' || itemType == 'on_duty';
                              final isTimeOff = itemType == 'time_off';
                              _deleteRequest(id, isOnDuty: isOnDuty, isTimeOff: isTimeOff);
                            } catch (e) {
                              showErrorDialog(context, 'Error: Invalid request ID format');
                            }
                          },
                          tooltip: 'Delete',
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

