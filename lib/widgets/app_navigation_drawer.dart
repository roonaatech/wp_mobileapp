import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';

class AppNavigationDrawer extends StatelessWidget {
  final String activeItem; // 'home' | 'badge' | 'leave' | 'timeoff' | 'onduty' | 'approvals' | 'shift_roster'
  final int pendingApprovalsCount;
  final ValueChanged<String> onSelectItem;
  final VoidCallback onSignOut;

  const AppNavigationDrawer({
    super.key,
    required this.activeItem,
    required this.pendingApprovalsCount,
    required this.onSelectItem,
    required this.onSignOut,
  });

  String _firstName(String? fullName) {
    final trimmed = (fullName ?? '').trim();
    if (trimmed.isEmpty) return 'there';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);
    final bool attendanceEnabled = auth.isAttendanceModuleEnabled;
    final bool isWfhDay = auth.isWfhToday;
    final bool hasManagementItems = auth.canApproveAny || auth.canManageSchedule;
    final bool hasProfileItems = auth.isWorkPulseOnlyUser;

    final firstName = _firstName(auth.userName);
    final roleLabel = (auth.roleName != null && auth.roleName!.trim().isNotEmpty)
        ? auth.roleName!.trim()
        : 'WorkPulse Member';
    final subtitleText = '$roleLabel • ${auth.workMode}';

    final double drawerWidth =
        MediaQuery.of(context).size.width > 360 ? 296 : MediaQuery.of(context).size.width * 0.82;

    return Drawer(
      width: drawerWidth,
      backgroundColor: Colors.white,
      elevation: 16,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topRight: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Curved Blue Header matching reference design
          Container(
            padding: EdgeInsets.fromLTRB(
              22,
              MediaQuery.of(context).padding.top + 18,
              14,
              26,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1D61E7), Color(0xFF2563EB)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.only(
                topRight: Radius.circular(28),
                bottomRight: Radius.circular(32),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Brand Row + Close Button
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.work_outline_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'WorkPulse',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                      tooltip: 'Close menu',
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // Greeting
                Text(
                  'Hey, $firstName! 👋',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Text(
                  subtitleText,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),

          // Scrollable Categorized Menu Items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
              children: [
                // Section: General
                _sectionHeader('General'),
                _menuItem(
                  context: context,
                  icon: Icons.home_outlined,
                  label: 'Home',
                  itemKey: 'home',
                ),
                if (attendanceEnabled)
                  _menuItem(
                    context: context,
                    icon: isWfhDay ? Icons.home_work_outlined : Icons.qr_code_2_rounded,
                    label: isWfhDay ? 'WFH Punch' : 'My Badge',
                    itemKey: 'badge',
                  ),
                _menuItem(
                  context: context,
                  icon: Icons.calendar_today_outlined,
                  label: 'Apply Leave',
                  itemKey: 'leave',
                ),
                _menuItem(
                  context: context,
                  icon: Icons.access_time_rounded,
                  label: 'Apply Time-Off',
                  itemKey: 'timeoff',
                ),
                _menuItem(
                  context: context,
                  icon: Icons.business_center_outlined,
                  label: 'On-Duty',
                  itemKey: 'onduty',
                ),

                // Section: Management (permission-gated)
                if (hasManagementItems) ...[
                  _sectionDivider(),
                  _sectionHeader('Management'),
                  if (auth.canApproveAny)
                    _menuItem(
                      context: context,
                      icon: Icons.fact_check_outlined,
                      label: 'Approvals',
                      itemKey: 'approvals',
                      badgeCount: pendingApprovalsCount,
                    ),
                  if (auth.canManageSchedule)
                    _menuItem(
                      context: context,
                      icon: Icons.calendar_month_outlined,
                      label: 'Shift Roster',
                      itemKey: 'shift_roster',
                    ),
                ],

                // Section: Profile (WorkPulse-only account actions)
                if (hasProfileItems) ...[
                  _sectionDivider(),
                  _sectionHeader('Profile'),
                  _menuItem(
                    context: context,
                    icon: Icons.lock_outline_rounded,
                    label: 'Change Password',
                    itemKey: 'change_password',
                  ),
                ],
              ],
            ),
          ),

          // Pinned Bottom Sign Out Section
          Container(
            padding: EdgeInsets.fromLTRB(
              14,
              6,
              14,
              MediaQuery.of(context).padding.bottom + 14,
            ),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: Color(0xFFF1F5F9), width: 1),
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                Navigator.of(context).pop();
                onSignOut();
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.logout_rounded,
                      color: Color(0xFFE11D48),
                      size: 21,
                    ),
                    SizedBox(width: 14),
                    Text(
                      'Sign Out',
                      style: TextStyle(
                        color: Color(0xFFE11D48),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF475569),
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    );
  }

  Widget _sectionDivider() {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Divider(
        height: 1,
        thickness: 0.9,
        color: Color(0xFFE2E8F0),
      ),
    );
  }

  Widget _menuItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String itemKey,
    int badgeCount = 0,
  }) {
    final bool isSelected = activeItem == itemKey;
    const Color primaryBlue = Color(0xFF1D61E7);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: isSelected ? const Color(0xFFEFF6FF) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            Navigator.of(context).pop();
            onSelectItem(itemKey);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: primaryBlue,
                  size: 22,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isSelected ? primaryBlue : const Color(0xFF0F172A),
                      fontSize: 14.5,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : badgeCount.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
