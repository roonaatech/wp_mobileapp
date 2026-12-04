import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/attendance_service.dart';
import '../services/auth_service.dart';
import '../utils/dialogs.dart';
import '../utils/ist_helper.dart';
import '../theme/app_theme.dart';

class ApprovalsScreen extends StatefulWidget {
  final VoidCallback? onApprovalChanged;
  final VoidCallback? onBack;

  const ApprovalsScreen({
    super.key,
    this.onApprovalChanged,
    this.onBack,
  });

  @override
  State<ApprovalsScreen> createState() => ApprovalsScreenState();
}

class ApprovalsScreenState extends State<ApprovalsScreen> {
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;

  String _statusFilter = 'Pending'; // 'Pending' | 'Approved' | 'Rejected'
  String _typeFilter = 'all'; // 'all' | 'leave' | 'time_off' | 'on_duty'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _allItems = [];
  Map<String, String> _holidaysMap = {};
  String? _processingKey; // e.g. 'leave-12'

  @override
  void initState() {
    super.initState();
    _loadHolidays();
    loadApprovals();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadHolidays() async {
    try {
      final service = Provider.of<AttendanceService>(context, listen: false);
      final map = await service.getHolidaysMap();
      if (mounted) {
        setState(() {
          _holidaysMap = map;
        });
      }
    } catch (_) {}
  }

  Future<void> loadApprovals({bool isManualRefresh = false}) async {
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
      if (!auth.canApproveAny) {
        setState(() {
          _allItems = [];
        });
        return;
      }

      final service = Provider.of<AttendanceService>(context, listen: false);
      final response = await service.fetchManageableRequests(
        status: _statusFilter,
        page: 1,
        limit: 100,
      );

      if (response['permissions'] is Map) {
        await auth.applyServerPermissions(
          Map<String, dynamic>.from(response['permissions'] as Map),
        );
      }

      final rawItems = response['items'];
      final List<Map<String, dynamic>> parsed = [];
      if (rawItems is List) {
        for (final item in rawItems) {
          if (item is Map) {
            parsed.add(Map<String, dynamic>.from(item));
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _allItems = parsed;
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

  /// Filter items strictly to categories the logged-in user has permission to approve
  List<Map<String, dynamic>> _permittedItems(AuthService auth) {
    return _allItems.where((item) {
      final type = (item['type'] ?? '').toString();
      if (type == 'leave') return auth.canApproveLeave;
      if (type == 'time_off') return auth.canApproveTimeOff;
      if (type == 'on_duty') return auth.canApproveOnDuty;
      return false;
    }).toList();
  }

  String _employeeName(Map<String, dynamic> item) {
    final staff = item['tblstaff'];
    if (staff is Map) {
      final first = (staff['firstname'] ?? '').toString().trim();
      final last = (staff['lastname'] ?? '').toString().trim();
      final full = '$first $last'.trim();
      if (full.isNotEmpty) return full;
    }
    return 'Employee #${item['staff_id'] ?? ''}';
  }

  String _employeeInitials(Map<String, dynamic> item) {
    final name = _employeeName(item);
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    if (parts.isNotEmpty && parts[0].isNotEmpty) {
      return parts[0][0].toUpperCase();
    }
    return 'U';
  }

  /// Check if current user is restricted from approving this item (self or higher role)
  Map<String, String>? _getApprovalRestriction(Map<String, dynamic> item, AuthService auth) {
    final currentUserId = int.tryParse(auth.userId ?? '');
    final itemStaffId = item['staff_id'] is int
        ? item['staff_id'] as int
        : int.tryParse(item['staff_id']?.toString() ?? '');

    if (currentUserId != null && itemStaffId != null && currentUserId == itemStaffId) {
      return {
        'label': 'Self Request',
        'message': 'You cannot approve or reject your own request.',
      };
    }

    final staff = item['tblstaff'];
    if (staff is Map && staff['role'] != null && auth.hierarchyLevel != null) {
      final requesterLevel = auth.getHierarchyLevelForRole(staff['role']);
      if (requesterLevel != null && auth.hierarchyLevel! > requesterLevel) {
        return {
          'label': 'Higher Authority',
          'message': 'You cannot approve or reject requests from a higher role member.',
        };
      }
    }
    return null;
  }

  String _cleanTimeOffReason(Map<String, dynamic> item) {
    final raw = (item['reason'] ?? '').toString();
    final start = (item['start_time'] ?? '').toString();
    final end = (item['end_time'] ?? '').toString();
    final prefix = '$start - $end: ';
    if (start.isNotEmpty && end.isNotEmpty && raw.startsWith(prefix)) {
      return raw.substring(prefix.length).trim();
    }
    return raw.trim();
  }

  String _calculateTimeOffDuration(Map<String, dynamic> item) {
    final startStr = (item['start_time'] ?? '').toString();
    final endStr = (item['end_time'] ?? '').toString();
    final sParts = startStr.split(':');
    final eParts = endStr.split(':');
    if (sParts.length < 2 || eParts.length < 2) return '';
    final sMin = (int.tryParse(sParts[0]) ?? 0) * 60 + (int.tryParse(sParts[1]) ?? 0);
    final eMin = (int.tryParse(eParts[0]) ?? 0) * 60 + (int.tryParse(eParts[1]) ?? 0);
    final diff = eMin - sMin;
    if (diff <= 0) return '';
    final hrs = diff ~/ 60;
    final mins = diff % 60;
    if (hrs > 0 && mins > 0) return '${hrs}h ${mins}m';
    if (hrs > 0) return '${hrs}h';
    return '${mins}m';
  }

  String _calculateLeaveDurationText(Map<String, dynamic> item) {
    try {
      final startRaw = (item['start_date'] ?? '').toString().split('T')[0];
      final endRaw = (item['end_date'] ?? '').toString().split('T')[0];
      final start = DateTime.parse(startRaw);
      final end = DateTime.parse(endRaw);
      int workingDays = 0;
      DateTime cursor = DateTime(start.year, start.month, start.day);
      final endDay = DateTime(end.year, end.month, end.day);
      while (!cursor.isAfter(endDay)) {
        final key =
            '${cursor.year}-${cursor.month.toString().padLeft(2, '0')}-${cursor.day.toString().padLeft(2, '0')}';
        if (cursor.weekday != DateTime.sunday && !_holidaysMap.containsKey(key)) {
          workingDays++;
        }
        cursor = cursor.add(const Duration(days: 1));
      }
      final isHalf = item['is_half_day'] == true || item['is_half_day'] == 1;
      final double total = (workingDays > 0 ? workingDays.toDouble() : 1.0) - (isHalf ? 0.5 : 0.0);
      if (total <= 0.5) return '0.5 day';
      if (total == total.roundToDouble()) {
        final intDays = total.toInt();
        return intDays == 1 ? '1 day' : '$intDays days';
      }
      return '$total days';
    } catch (_) {
      return '';
    }
  }

  String _formatPeriodSummary(Map<String, dynamic> item) {
    final type = (item['type'] ?? '').toString();
    if (type == 'time_off') {
      final dateStr = ISTHelper.formatDate(item['date'] ?? item['start_date']);
      final timeRange = ISTHelper.formatTimeRange(item['start_time'], item['end_time']);
      return timeRange.isNotEmpty ? '$dateStr • $timeRange' : dateStr;
    }
    if (type == 'leave') {
      final startStr = ISTHelper.formatDate(item['start_date']);
      final endStr = ISTHelper.formatDate(item['end_date']);
      if (startStr == endStr || endStr.isEmpty) return startStr;
      return '$startStr – $endStr';
    }
    // on_duty
    final startStr = ISTHelper.formatDateTime(item['start_time'] ?? item['start_date']);
    final endRaw = item['end_time'] ?? item['end_date'];
    if (endRaw == null || endRaw.toString().isEmpty) return startStr;
    final endStr = ISTHelper.formatTime(endRaw);
    return '$startStr – $endStr';
  }

  Color _typeColor(String type) {
    switch (type) {
      case 'time_off':
        return const Color(0xFF0D9488);
      case 'on_duty':
        return const Color(0xFFD97706);
      case 'leave':
      default:
        return const Color(0xFF3B82F6);
    }
  }

  String _typeLabel(String type) {
    switch (type) {
      case 'time_off':
        return 'Time-Off';
      case 'on_duty':
        return 'On-Duty';
      case 'leave':
      default:
        return 'Leave';
    }
  }

  IconData _typeIcon(String type) {
    switch (type) {
      case 'time_off':
        return Icons.access_time_filled_rounded;
      case 'on_duty':
        return Icons.business_center_rounded;
      case 'leave':
      default:
        return Icons.event_note_rounded;
    }
  }

  Future<void> _confirmAndApprove(Map<String, dynamic> item) async {
    final type = (item['type'] ?? 'leave').toString();
    final typeLabel = _typeLabel(type);
    final empName = _employeeName(item);
    final period = _formatPeriodSummary(item);

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Approve $typeLabel',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Approve $empName\'s ${typeLabel.toLowerCase()} request?',
              style: const TextStyle(fontSize: 14, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                period,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Approve', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _performStatusUpdate(item, 'Approved');
    }
  }

  Future<void> _promptAndReject(Map<String, dynamic> item) async {
    final type = (item['type'] ?? 'leave').toString();
    final typeLabel = _typeLabel(type);
    final empName = _employeeName(item);
    final reasonController = TextEditingController();
    String? validationError;

    final String? rejectionReason = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.cancel_rounded, color: Color(0xFFDC2626), size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Reject $typeLabel',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Provide a reason for rejecting $empName\'s ${typeLabel.toLowerCase()} request:',
                style: const TextStyle(fontSize: 13.5, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                maxLines: 3,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Enter rejection reason...',
                  errorText: validationError,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
                  ),
                ),
                onChanged: (_) {
                  if (validationError != null) {
                    setDialogState(() => validationError = null);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
            ),
            ElevatedButton(
              onPressed: () {
                final text = reasonController.text.trim();
                if (text.isEmpty) {
                  setDialogState(() => validationError = 'Rejection reason is required');
                  return;
                }
                Navigator.of(ctx).pop(text);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Reject', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );

    if (rejectionReason != null && rejectionReason.isNotEmpty) {
      await _performStatusUpdate(item, 'Rejected', rejectionReason: rejectionReason);
    }
  }

  Future<void> _performStatusUpdate(
    Map<String, dynamic> item,
    String status, {
    String? rejectionReason,
  }) async {
    final type = (item['type'] ?? 'leave').toString();
    final int? id = item['id'] is int ? item['id'] as int : int.tryParse(item['id']?.toString() ?? '');
    if (id == null) return;

    final key = '$type-$id';
    setState(() => _processingKey = key);

    try {
      final service = Provider.of<AttendanceService>(context, listen: false);
      await service.updateRequestApprovalStatus(
        type: type,
        id: id,
        status: status,
        rejectionReason: rejectionReason,
      );

      if (!mounted) return;
      setState(() {
        _allItems.removeWhere((e) => e['type'] == type && e['id'].toString() == id.toString());
        _processingKey = null;
      });

      final empName = _employeeName(item);
      final typeLabel = _typeLabel(type).toLowerCase();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$empName\'s $typeLabel ${status.toLowerCase()} successfully'),
          backgroundColor: status == 'Approved' ? const Color(0xFF059669) : const Color(0xFFDC2626),
        ),
      );

      widget.onApprovalChanged?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() => _processingKey = null);
      showErrorDialog(context, e.toString().replaceAll('Exception: ', ''));
    }
  }

  void _showRequestDetailsSheet(Map<String, dynamic> item, AuthService auth) {
    final type = (item['type'] ?? 'leave').toString();
    final color = _typeColor(type);
    final empName = _employeeName(item);
    final staffEmail = (item['tblstaff'] is Map) ? (item['tblstaff']['email'] ?? '').toString() : '';
    final status = (item['status'] ?? _statusFilter).toString();
    final restriction = _getApprovalRestriction(item, auth);
    final reasonText = type == 'time_off'
        ? _cleanTimeOffReason(item)
        : (type == 'on_duty'
            ? (item['purpose'] ?? item['reason'] ?? '').toString()
            : (item['reason'] ?? '').toString());

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.85,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(ctx).padding.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: color.withValues(alpha: 0.14),
                    child: Text(
                      _employeeInitials(item),
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          empName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        if (staffEmail.isNotEmpty)
                          Text(
                            staffEmail,
                            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _typeLabel(type),
                      style: TextStyle(
                        color: color,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 14),

              if (type == 'leave') ...[
                _detailRow('Leave Type', (item['title'] ?? 'Leave').toString()),
                _detailRow(
                  'Duration',
                  '${_calculateLeaveDurationText(item)}${(item['is_half_day'] == true || item['is_half_day'] == 1) ? ' (Half Day)' : ''}',
                ),
              ] else if (type == 'time_off') ...[
                _detailRow('Duration', _calculateTimeOffDuration(item)),
              ] else if (type == 'on_duty') ...[
                _detailRow(
                  'Client / Organization',
                  (item['client_name'] ?? item['title'] ?? '-').toString().replaceFirst('On-Duty: ', ''),
                ),
                if ((item['location'] ?? '').toString().isNotEmpty)
                  _detailRow('Start Location', item['location'].toString()),
                if ((item['end_location'] ?? '').toString().isNotEmpty)
                  _detailRow('End Location', item['end_location'].toString()),
              ],

              _detailRow('Schedule', _formatPeriodSummary(item)),
              _detailRow('Status', status),

              if (reasonText.isNotEmpty) ...[
                const SizedBox(height: 6),
                const Text(
                  'Reason / Purpose',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Text(
                    reasonText,
                    style: const TextStyle(fontSize: 13.5, color: Color(0xFF1E293B), height: 1.35),
                  ),
                ),
              ],

              if (status == 'Rejected' && (item['rejection_reason'] ?? '').toString().isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Rejection Reason',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item['rejection_reason'].toString(),
                        style: const TextStyle(fontSize: 13, color: Color(0xFF991B1B)),
                      ),
                    ],
                  ),
                ),
              ],

              if (item['approver'] is Map) ...[
                const SizedBox(height: 12),
                _detailRow(
                  status == 'Rejected' ? 'Rejected By' : 'Approved By',
                  '${item['approver']['firstname'] ?? ''} ${item['approver']['lastname'] ?? ''}'.trim(),
                ),
              ],

              if (item['createdAt'] != null)
                _detailRow(
                  'Submitted On',
                  ISTHelper.formatDateTime(item['createdAt']),
                ),

              const SizedBox(height: 18),
              if (status == 'Pending' && restriction == null)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _promptAndReject(item);
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text('Reject', style: TextStyle(fontWeight: FontWeight.w700)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFFCA5A5), width: 1.5),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _confirmAndApprove(item);
                        },
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Approve', style: TextStyle(fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Close', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 125,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _scopeLabel(String scope) {
    if (scope == 'all') return 'All Staff';
    if (scope == 'subordinates') return 'Subordinates';
    return '';
  }

  String _permissionsSummaryText(AuthService auth) {
    final parts = <String>[
      if (auth.canApproveLeave) 'Leave (${_scopeLabel(auth.approveLeaveScope)})',
      if (auth.canApproveTimeOff) 'Time-Off (${_scopeLabel(auth.approveTimeOffScope)})',
      if (auth.canApproveOnDuty) 'On-Duty (${_scopeLabel(auth.approveOnDutyScope)})',
    ];
    if (parts.isEmpty) return 'No approval permissions enabled in Settings';
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);
    final permitted = _permittedItems(auth);

    final permittedCategories = <String>[
      if (auth.canApproveLeave) 'leave',
      if (auth.canApproveTimeOff) 'time_off',
      if (auth.canApproveOnDuty) 'on_duty',
    ];

    // Ensure selected _typeFilter remains valid if permissions changed
    final String activeTypeFilter = (_typeFilter != 'all' && !permittedCategories.contains(_typeFilter))
        ? (permittedCategories.length == 1 ? permittedCategories.first : 'all')
        : (permittedCategories.length == 1 ? permittedCategories.first : _typeFilter);

    final int leaveCount = permitted.where((e) => e['type'] == 'leave').length;
    final int timeOffCount = permitted.where((e) => e['type'] == 'time_off').length;
    final int onDutyCount = permitted.where((e) => e['type'] == 'on_duty').length;

    final filteredItems = permitted.where((item) {
      if (activeTypeFilter != 'all' && item['type'] != activeTypeFilter) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final name = _employeeName(item).toLowerCase();
        final title = (item['title'] ?? '').toString().toLowerCase();
        final reason = (item['reason'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !title.contains(q) && !reason.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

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
              14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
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
                            'Approvals',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _permissionsSummaryText(auth),
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: (_isLoading || _isRefreshing)
                          ? null
                          : () => loadApprovals(isManualRefresh: true),
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: AppTheme.glassIconButton(radius: 15, dark: isDark),
                        alignment: Alignment.center,
                        child: _isRefreshing
                            ? SizedBox(
                                width: 17,
                                height: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: textPrimary,
                                ),
                              )
                            : Icon(Icons.refresh_rounded, color: textPrimary, size: 20),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Status Segmented Toggle (Pending / Approved / Rejected)
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceMuted,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: ['Pending', 'Approved', 'Rejected'].map((status) {
                      final isSelected = _statusFilter == status;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () {
                            if (_statusFilter != status) {
                              setState(() => _statusFilter = status);
                              loadApprovals();
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: isSelected ? AppTheme.surface : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                              border: isSelected ? Border.all(color: AppTheme.hairline, width: 0.8) : null,
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  status,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                    color: isSelected ? AppTheme.obsidian : AppTheme.mutedSlate,
                                  ),
                                ),
                                if (isSelected && permitted.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: AppTheme.obsidian,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      permitted.length.toString(),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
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
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          // Category Filter Chips + Search Bar
          if (auth.canApproveAny)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (permittedCategories.length > 1)
                        _buildCategoryChip(
                          keyValue: 'all',
                          activeFilter: activeTypeFilter,
                          label: 'All',
                          count: permitted.length,
                          color: const Color(0xFF3B82F6),
                        ),
                      if (auth.canApproveLeave)
                        _buildCategoryChip(
                          keyValue: 'leave',
                          activeFilter: activeTypeFilter,
                          label: 'Leave',
                          count: leaveCount,
                          color: const Color(0xFF3B82F6),
                        ),
                      if (auth.canApproveTimeOff)
                        _buildCategoryChip(
                          keyValue: 'time_off',
                          activeFilter: activeTypeFilter,
                          label: 'Time-Off',
                          count: timeOffCount,
                          color: const Color(0xFF0D9488),
                        ),
                      if (auth.canApproveOnDuty)
                        _buildCategoryChip(
                          keyValue: 'on_duty',
                          activeFilter: activeTypeFilter,
                          label: 'On-Duty',
                          count: onDutyCount,
                          color: const Color(0xFFD97706),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  decoration: InputDecoration(
                    hintText: 'Search employee or reason...',
                    hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF64748B)),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF3B82F6), width: 1.4),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Main Request List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : !auth.canApproveAny
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.lock_outline_rounded, size: 52, color: Colors.grey.shade400),
                              const SizedBox(height: 14),
                              const Text(
                                'No Approval Permissions',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Your current role does not have Leave, Time-Off, or On-Duty approval permissions enabled in Settings.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: Colors.grey.shade600, height: 1.4),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _errorMessage != null
                    ? _buildErrorState()
                    : RefreshIndicator(
                        onRefresh: () => loadApprovals(isManualRefresh: true),
                        child: filteredItems.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: [
                                  SizedBox(height: MediaQuery.of(context).size.height * 0.14),
                                  Icon(
                                    _statusFilter == 'Pending'
                                        ? Icons.task_alt_rounded
                                        : Icons.inbox_outlined,
                                    size: 56,
                                    color: Colors.grey.shade400,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _statusFilter == 'Pending'
                                        ? 'All caught up! No pending approvals.'
                                        : 'No ${_statusFilter.toLowerCase()} requests found.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                              )
                            : ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                                itemCount: filteredItems.length,
                                itemBuilder: (ctx, idx) =>
                                    _buildApprovalCard(filteredItems[idx], auth),
                              ),
                      ),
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
              _errorMessage ?? 'Failed to load approvals',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF475569), fontSize: 14),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: loadApprovals,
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

  Widget _buildCategoryChip({
    required String keyValue,
    required String activeFilter,
    required String label,
    required int count,
    required Color color,
  }) {
    final bool isSelected = activeFilter == keyValue;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => setState(() => _typeFilter = keyValue),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: isSelected ? color : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? color : const Color(0xFFCBD5E1),
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? Colors.white : const Color(0xFF334155),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.white.withValues(alpha: 0.24)
                      : color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  count.toString(),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: isSelected ? Colors.white : color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildApprovalCard(Map<String, dynamic> item, AuthService auth) {
    final type = (item['type'] ?? 'leave').toString();
    final color = _typeColor(type);
    final empName = _employeeName(item);
    final restriction = _getApprovalRestriction(item, auth);
    final itemKey = '$type-${item['id']}';
    final isProcessing = _processingKey == itemKey;

    String subtitleHeadline;
    String durationBadge = '';
    if (type == 'leave') {
      subtitleHeadline = (item['title'] ?? 'Leave Request').toString();
      durationBadge = _calculateLeaveDurationText(item);
      if (item['is_half_day'] == true || item['is_half_day'] == 1) {
        durationBadge = durationBadge.isEmpty ? 'Half Day' : '$durationBadge • Half Day';
      }
    } else if (type == 'time_off') {
      subtitleHeadline = 'Time-Off Request';
      durationBadge = _calculateTimeOffDuration(item);
    } else {
      final client = (item['client_name'] ?? item['title'] ?? 'On-Duty')
          .toString()
          .replaceFirst('On-Duty: ', '');
      subtitleHeadline = client;
      final loc = (item['location'] ?? '').toString();
      if (loc.isNotEmpty) durationBadge = loc;
    }

    final reasonPreview = type == 'time_off'
        ? _cleanTimeOffReason(item)
        : (type == 'on_duty'
            ? (item['purpose'] ?? item['reason'] ?? '').toString()
            : (item['reason'] ?? '').toString());

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showRequestDetailsSheet(item, auth),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top row: Employee avatar + name + Type pill
              Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: color.withValues(alpha: 0.14),
                    child: Text(
                      _employeeInitials(item),
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          empName,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitleHeadline,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: color,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_typeIcon(type), size: 13, color: color),
                        const SizedBox(width: 4),
                        Text(
                          _typeLabel(type),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Schedule & Duration Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_today_rounded, size: 13.5, color: Color(0xFF64748B)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        _formatPeriodSummary(item),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                    ),
                    if (durationBadge.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        flex: 0,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 120),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            durationBadge,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: color,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Reason preview
              if (reasonPreview.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  reasonPreview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF475569),
                    height: 1.3,
                  ),
                ),
              ],

              // Action area for Pending items
              if (_statusFilter == 'Pending') ...[
                const SizedBox(height: 12),
                if (restriction != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 15, color: Color(0xFFB45309)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${restriction['label']}: ${restriction['message']}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: isProcessing ? null : () => _promptAndReject(item),
                          icon: const Icon(Icons.close_rounded, size: 17),
                          label: const Text(
                            'Reject',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                            side: const BorderSide(color: Color(0xFFFECACA), width: 1.4),
                            backgroundColor: const Color(0xFFFEF2F2),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: isProcessing ? null : () => _confirmAndApprove(item),
                          icon: isProcessing
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_circle_outline_rounded, size: 17),
                          label: Text(
                            isProcessing ? 'Processing...' : 'Approve',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
              ] else if (_statusFilter == 'Rejected' &&
                  (item['rejection_reason'] ?? '').toString().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Rejected: ${item['rejection_reason']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
