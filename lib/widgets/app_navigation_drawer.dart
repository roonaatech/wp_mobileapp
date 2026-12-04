import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';
import '../services/theme_provider.dart';
import '../theme/app_theme.dart';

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
    final themeProvider = Provider.of<ThemeProvider>(context);
    final bool isDark = AppTheme.isDark(context);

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

    final Color bgColor = isDark ? AppTheme.darkBgMid : Colors.white;
    final Color headerBg = isDark ? AppTheme.darkBgTop : Colors.white;
    final Color dividerColor = isDark ? AppTheme.darkBorder : AppTheme.hairline;
    final Color textPrimary = isDark ? Colors.white : AppTheme.obsidian;
    final Color textSecondary = isDark ? AppTheme.darkTextMuted : AppTheme.mutedSlate;

    return Drawer(
      width: drawerWidth,
      backgroundColor: bgColor,
      elevation: 16,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topRight: Radius.circular(16),
          bottomRight: Radius.circular(16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.of(context).padding.top + 16,
              12,
              18,
            ),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(
                bottom: BorderSide(color: dividerColor, width: 1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Brand Row + Close Button
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        gradient: AppTheme.brandGradient,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: const Icon(
                        Icons.work_outline_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'WorkPulse',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: textPrimary, size: 21),
                      tooltip: 'Close menu',
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Greeting
                Text(
                  'Hey, $firstName',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  subtitleText,
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 12.5,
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
                _sectionHeader(context, 'General'),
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
                  _sectionDivider(context),
                  _sectionHeader(context, 'Management'),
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

                // Section: Preferences (Appearance Theme Toggle)
                _sectionDivider(context),
                _sectionHeader(context, 'Preferences'),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark ? AppTheme.darkSurface : AppTheme.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: dividerColor),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                          color: isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            isDark ? 'Dark Theme' : 'Light Theme',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Switch.adaptive(
                          value: themeProvider.isDarkMode,
                          activeTrackColor: AppTheme.brandIndigo,
                          onChanged: (_) => themeProvider.toggleTheme(),
                        ),
                      ],
                    ),
                  ),
                ),

                // Section: Profile (WorkPulse-only account actions)
                if (hasProfileItems) ...[
                  _sectionDivider(context),
                  _sectionHeader(context, 'Profile'),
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
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: dividerColor, width: 1),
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

  Widget _sectionHeader(BuildContext context, String title) {
    final bool isDark = AppTheme.isDark(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Text(
        title,
        style: TextStyle(
          color: isDark ? AppTheme.brandIndigoSoft : const Color(0xFF475569),
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    );
  }

  Widget _sectionDivider(BuildContext context) {
    final bool isDark = AppTheme.isDark(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Divider(
        height: 1,
        thickness: 0.9,
        color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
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
    final bool isDark = AppTheme.isDark(context);
    final Color activeBg = isDark ? AppTheme.darkIndigoBg : const Color(0xFFEEF2FF);
    final Color activeColor = isDark ? Colors.white : AppTheme.brandIndigo;
    final Color inactiveText = isDark ? const Color(0xFFE2E8F0) : AppTheme.obsidian;
    final Color inactiveIcon = isDark ? AppTheme.darkTextMuted : AppTheme.mutedSlate;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: isSelected ? activeBg : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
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
                  color: isSelected ? (isDark ? AppTheme.brandIndigoLight : AppTheme.brandIndigo) : inactiveIcon,
                  size: 21,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isSelected ? activeColor : inactiveText,
                      fontSize: 14.5,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2),
                    decoration: BoxDecoration(
                      gradient: AppTheme.brandGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : badgeCount.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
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
