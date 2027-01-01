import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../config/app_config.dart';
import 'activity_logger.dart';
import '../utils/ist_helper.dart';
import '../utils/device_helper.dart';

/// Creates an HTTP client that can handle self-signed SSL certificates
http.Client _createHttpClient() {
  final httpClient = HttpClient()
    ..badCertificateCallback = (X509Certificate cert, String host, int port) => true;
  return IOClient(httpClient);
}

class AuthConfirmationException implements Exception {
  final String message;
  AuthConfirmationException(this.message);
  @override
  String toString() => message;
}

class AuthSetupRequiredException implements Exception {
  final String message;
  AuthSetupRequiredException(this.message);
  @override
  String toString() => message;
}

class AuthDeclarationRequiredException implements Exception {
  final String message;
  AuthDeclarationRequiredException(this.message);
  @override
  String toString() => message;
}

class AuthPasswordSetupRequiredException implements Exception {
  final String message;
  AuthPasswordSetupRequiredException(this.message);
  @override
  String toString() => message;
}

class AuthDeviceViolationException implements Exception {
  final String message;
  AuthDeviceViolationException(this.message);
  @override
  String toString() => message;
}

class AppUpdateRequiredException implements Exception {
  final String message;
  final String currentVersion;
  final String latestVersion;
  final String? releaseNotes;
  final String downloadUrl;
  
  AppUpdateRequiredException({
    required this.message,
    required this.currentVersion,
    required this.latestVersion,
    this.releaseNotes,
    required this.downloadUrl,
  });
  
  @override
  String toString() => message;
}

class AuthService with ChangeNotifier {
  String? _token;
  String? _userId;
  String? _userName;
  String? _userEmail;
  int? _externalUserId; // userid from backend (null = WorkPulse-only user)
  bool _mustChangePassword = false;
  String? _currentPassword;
  bool _canAccessAttendancePortal = false;
  bool _isAttendanceModuleEnabled = true;
  bool _isServiceAccount = false;
  String? _workMode;
  List<String> _hybridOfficeDays = [];
  int? _roleId;
  String? _roleName;
  int? _hierarchyLevel;
  String _approveLeaveScope = 'none'; // 'none' | 'subordinates' | 'all'
  String _approveOnDutyScope = 'none'; // 'none' | 'subordinates' | 'all'
  String _approveTimeOffScope = 'none'; // 'none' | 'subordinates' | 'all'
  String _manageScheduleScope = 'none'; // 'none' | 'subordinates' | 'all'
  bool _canApproveLeave = false;
  bool _canApproveOnDuty = false;
  bool _canApproveTimeOff = false;
  bool _canManageSchedule = false;
  bool _permissionsSyncedInSession = false;
  Map<int, int> _roleHierarchyMap = {};

  int? get roleId => _roleId;
  String? get roleName => _roleName;
  int? get hierarchyLevel => _hierarchyLevel;
  String get approveLeaveScope => _approveLeaveScope;
  String get approveOnDutyScope => _approveOnDutyScope;
  String get approveTimeOffScope => _approveTimeOffScope;
  String get manageScheduleScope => _manageScheduleScope;
  bool get canApproveLeave => _canApproveLeave;
  bool get canApproveOnDuty => _canApproveOnDuty;
  bool get canApproveTimeOff => _canApproveTimeOff;
  bool get canApproveAny => _canApproveLeave || _canApproveOnDuty || _canApproveTimeOff;
  bool get canManageSchedule => _canManageSchedule;
  bool get permissionsSyncedInSession => _permissionsSyncedInSession;

  int? getHierarchyLevelForRole(dynamic roleVal) {
    if (roleVal == null) return null;
    final id = roleVal is int ? roleVal : int.tryParse(roleVal.toString());
    if (id == null) return null;
    return _roleHierarchyMap[id];
  }

  static String _normalizeScope(dynamic val) {
    if (val == null) return 'none';
    final s = val.toString().trim().toLowerCase();
    if (s == 'all' || s == 'subordinates') return s;
    if (s == 'true') return 'subordinates';
    return 'none';
  }

  static bool _isApprovalEnabled(dynamic val) {
    final scope = _normalizeScope(val);
    return scope == 'subordinates' || scope == 'all';
  }

  String get workMode => _workMode ?? 'Office';
  List<String> get hybridOfficeDays => List.unmodifiable(_hybridOfficeDays);

  bool get isAttendanceModuleEnabled => _isAttendanceModuleEnabled;

  bool get isWfhToday {
    final mode = (_workMode ?? 'Office').trim().toLowerCase();
    if (mode == 'work from home' || mode == 'wfh') return true;
    if (mode == 'office' || mode == 'regular') return false;
    if (mode == 'hybrid') {
      const weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
      final todayWeekday = weekdays[ISTHelper.now().weekday - 1];
      final isOfficeDay = _hybridOfficeDays.any((d) {
        final dayStr = d.trim().toLowerCase();
        return dayStr == todayWeekday ||
            (dayStr.length >= 3 && todayWeekday.startsWith(dayStr)) ||
            (todayWeekday.length >= 3 && dayStr.startsWith(todayWeekday));
      });
      return !isOfficeDay;
    }
    return false;
  }

  void updateWorkMode(String mode, [List<String>? hybridDays]) async {
    _workMode = mode;
    if (hybridDays != null) {
      _hybridOfficeDays = List<String>.from(hybridDays);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey('userData')) {
        final userData = json.decode(prefs.getString('userData')!);
        userData['work_mode'] = _workMode;
        userData['hybrid_office_days'] = _hybridOfficeDays;
        await prefs.setString('userData', json.encode(userData));
      }
    } catch (_) {}
    notifyListeners();
  }

  bool get mustChangePassword {
    return _mustChangePassword;
  }

  String? get currentPassword => _currentPassword;

  void setCurrentPassword(String? password) {
    _currentPassword = password;
  }

  bool _isJwtExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final normalized = base64Url.normalize(parts[1]);
      final payload = json.decode(utf8.decode(base64Url.decode(normalized)));
      if (payload is Map && payload['exp'] != null) {
        final exp = payload['exp'] is int
            ? payload['exp'] as int
            : int.tryParse(payload['exp'].toString());
        if (exp != null) {
          final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          return nowSeconds >= exp;
        }
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  bool get isAuth {
    return _token != null;
  }

  String? get token {
    return _token;
  }

  String? get userId => _userId;

  String? get userName {
    return _userName;
  }

  String? get userEmail => _userEmail;

  bool get canAccessAttendancePortal => _canAccessAttendancePortal;

  bool get isServiceAccount => _isServiceAccount;

  // Check if user is WorkPulse-only (not synced from external system)
  bool get isWorkPulseOnlyUser {
    return _externalUserId == null;
  }

  Future<bool> tryAutoLogin() async {
    final prefs = await SharedPreferences.getInstance();

    // 1. Check for fresh install or new build/version update
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentBuild = '${packageInfo.version}+${packageInfo.buildNumber}';
      final lastInstalledBuild = prefs.getString('last_installed_build');

      // If opening for the first time after install or after updating to a new build,
      // always force the user to see the login screen (do not auto-login).
      if (lastInstalledBuild == null || lastInstalledBuild != currentBuild) {
        print('New install or build change detected (stored: $lastInstalledBuild, current: $currentBuild). Showing login page.');
        await prefs.setString('last_installed_build', currentBuild);
        _token = null;
        _userId = null;
        _userName = null;
        _userEmail = null;
        _externalUserId = null;
        _mustChangePassword = false;
        _canAccessAttendancePortal = false;
        _isServiceAccount = false;
        _workMode = null;
        _hybridOfficeDays = [];
        _roleId = null;
        _roleName = null;
        _hierarchyLevel = null;
        _approveLeaveScope = 'none';
        _approveOnDutyScope = 'none';
        _approveTimeOffScope = 'none';
        _manageScheduleScope = 'none';
        _canApproveLeave = false;
        _canApproveOnDuty = false;
        _canApproveTimeOff = false;
        _canManageSchedule = false;
        _permissionsSyncedInSession = false;
        _roleHierarchyMap = {};
        await prefs.remove('userData');
        await prefs.remove('token');
        await prefs.remove('userId');
        await prefs.remove('userName');
        notifyListeners();
        return false;
      }
    } catch (e) {
      print('Error checking package info during auto-login: $e');
    }

    if (!prefs.containsKey('token')) {
      return false;
    }
    final savedToken = prefs.getString('token');
    if (savedToken == null || savedToken.isEmpty || _isJwtExpired(savedToken)) {
      print('Cached auth token is missing or expired. Clearing session and showing login.');
      await prefs.remove('userData');
      await prefs.remove('token');
      await prefs.remove('userId');
      await prefs.remove('userName');
      _token = null;
      notifyListeners();
      return false;
    }
    _token = savedToken;

    // Load userData
    final userDataString = prefs.getString('userData');
    if (userDataString != null) {
      try {
        final userData = json.decode(userDataString);
        final rawExtId = userData['externalUserId'];
        if (rawExtId != null) {
          if (rawExtId is int) {
            _externalUserId = rawExtId;
          } else {
            _externalUserId = int.tryParse(rawExtId.toString());
          }
        }
        _mustChangePassword = userData['mustChangePassword'] ?? false;
        _canAccessAttendancePortal = userData['can_access_attendance_portal'] ?? false;
        _isServiceAccount = userData['isServiceAccount'] ?? false;
        _roleId = userData['roleId'] is int
            ? userData['roleId'] as int
            : int.tryParse(userData['roleId']?.toString() ?? '');
        _roleName = userData['roleName']?.toString();
        _hierarchyLevel = userData['hierarchy_level'] is int
            ? userData['hierarchy_level'] as int
            : int.tryParse(userData['hierarchy_level']?.toString() ?? '');
        _approveLeaveScope = _normalizeScope(
          userData['approveLeaveScope'] ?? (userData['canApproveLeave'] == true ? 'subordinates' : 'none'),
        );
        _approveOnDutyScope = _normalizeScope(
          userData['approveOnDutyScope'] ?? (userData['canApproveOnDuty'] == true ? 'subordinates' : 'none'),
        );
        _approveTimeOffScope = _normalizeScope(
          userData['approveTimeOffScope'] ?? (userData['canApproveTimeOff'] == true ? 'subordinates' : 'none'),
        );
        _manageScheduleScope = _normalizeScope(
          userData['manageScheduleScope'] ?? (userData['canManageSchedule'] == true ? 'subordinates' : 'none'),
        );
        _canApproveLeave = _isApprovalEnabled(_approveLeaveScope);
        _canApproveOnDuty = _isApprovalEnabled(_approveOnDutyScope);
        _canApproveTimeOff = _isApprovalEnabled(_approveTimeOffScope);
        _canManageSchedule = _isApprovalEnabled(_manageScheduleScope);
        if (userData['roleHierarchyMap'] is Map) {
          final rawMap = userData['roleHierarchyMap'] as Map;
          _roleHierarchyMap = {};
          rawMap.forEach((k, v) {
            final rk = int.tryParse(k.toString());
            final rv = v is int ? v : int.tryParse(v.toString());
            if (rk != null && rv != null) {
              _roleHierarchyMap[rk] = rv;
            }
          });
        }
        _workMode = userData['work_mode']?.toString() ?? 'Office';
        if (userData['hybrid_office_days'] is List) {
          _hybridOfficeDays = (userData['hybrid_office_days'] as List).map((e) => e.toString()).toList();
        } else {
          _hybridOfficeDays = [];
        }
        _userEmail = userData['email'];
        final storedName = userData['userName'] ?? prefs.getString('userName');
        if (storedName != null && storedName.toString().trim().isNotEmpty) {
          _userName = storedName.toString().trim();
        } else {
          _userName = null;
        }
      } catch (e) {
        print('Error decoding userData in tryAutoLogin: $e');
        _userName = prefs.getString('userName');
      }
    } else {
      _userName = prefs.getString('userName');
    }

    _userId = prefs.getString('userId');
    _isAttendanceModuleEnabled = (prefs.getString('module_attendance_enabled') ?? 'true') != 'false';

    notifyListeners();

    // Refresh attendance terminal and approval permissions in background
    if (_token != null) {
      refreshAttendanceTerminalPermission().then((_) {
        refreshRolePermissions();
      });
    }

    // Refresh settings using the token just in case public fetch failed or migration not run
    try {
      final settings = await fetchGlobalSettings(token: _token);
      if (settings != null) {
        await ISTHelper.setTimezone(settings['application_timezone']!);
        await ISTHelper.setFormatSettings(
          settings['application_date_format']!,
          settings['application_time_format']!,
        );
        await prefs.setString('leave_past_days_allowed', settings['leave_past_days_allowed'] ?? '0');
        await prefs.setString('time_off_past_days_allowed', settings['time_off_past_days_allowed'] ?? '0');
        await prefs.setString('office_start_time', settings['office_start_time'] ?? '09:30');
        await prefs.setString('office_end_time', settings['office_end_time'] ?? '18:30');
        final attEnabledStr = settings['module_attendance_enabled'] ?? 'true';
        _isAttendanceModuleEnabled = attEnabledStr != 'false';
        await prefs.setString('module_attendance_enabled', attEnabledStr);
        notifyListeners();
      }
    } catch (e) {
      print('Error refreshing settings during auto-login: $e');
    }

    return true;
  }


  Future<void> login(String email, String password, {bool forceLocal = false}) async {
    final url = AppConfig.authSignIn;
    
    // Check if running in debug/development mode
    // In release mode, dart.vm.product is true
    // USE_LOCALHOST defaults to true for debug, but in release builds it's effectively false
    const bool isReleaseMode = bool.fromEnvironment('dart.vm.product');
    const bool useLocalhost = bool.fromEnvironment('USE_LOCALHOST', defaultValue: true);
    
    // Skip version check only in debug mode when using localhost
    // In release mode (isReleaseMode=true), always perform version check
    const bool skipVersionCheck = !isReleaseMode && useLocalhost;
    
    // Get current app version (only needed for release builds)
    String? appVersion;
    if (!skipVersionCheck) {
      try {
        final packageInfo = await PackageInfo.fromPlatform();
        // Include build number: "1.3.0+7" format
        appVersion = '${packageInfo.version}+${packageInfo.buildNumber}';
      } catch (e) {
        print('Could not get package info: $e');
        // Fallback to config version without build number
        appVersion = AppConfig.appVersion;
      }
    }
    
    print('Attempting login to: $url (Force Local: $forceLocal, App Version: ${appVersion ?? "skipped (dev mode)"}, Release: $isReleaseMode)');
    final client = _createHttpClient();
    try {
      final deviceId = await DeviceHelper.getDeviceId();
      final deviceName = await DeviceHelper.getDeviceName();

      final response = await client.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'X-Client-Type': 'mobile-app',
          'x-is-mobile': 'true',
          'x-is-mobile-app': 'true',
          'x-device-id': deviceId,
          'x-device-name': deviceName,
        },
        body: json.encode({
          'email': email,
          'password': password,
          'forceLocal': forceLocal,
          'is_mobile_app': true,
          'client_type': 'mobile_app',
          'deviceId': deviceId,
          'deviceName': deviceName,
          if (appVersion != null) 'app_version': appVersion,
        }),
      );

      final responseData = json.decode(response.body);
      
      // Handle App Update Required (HTTP 426 Upgrade Required)
      if (response.statusCode == 426 && responseData['updateRequired'] == true) {
        throw AppUpdateRequiredException(
          message: responseData['message']?.toString() ?? 'App update required.',
          currentVersion: (responseData['currentVersion'] ?? appVersion).toString(),
          latestVersion: (responseData['latestVersion'] ?? 'Unknown').toString(),
          releaseNotes: responseData['releaseNotes']?.toString(),
          downloadUrl: '${AppConfig.apiBaseUrl}${responseData['downloadUrl']?.toString() ?? '/api/apk/download/latest'}',
        );
      }
      
      // Handle Confirmation Request from Backend
      if (response.statusCode == 200 && responseData['requiresConfirmation'] == true) {
        throw AuthConfirmationException(responseData['message'] ?? 'External authentication unavailable.');
      }

      if (response.statusCode != 200) {
        if (responseData != null && responseData is Map && responseData['deviceViolation'] == true) {
          throw AuthDeviceViolationException(responseData['message']?.toString() ?? 'Security Violation: Device Conflict');
        }
        if (responseData != null && responseData is Map && responseData['code'] == 'DECLARATION_REQUIRED') {
          throw AuthDeclarationRequiredException(responseData['message'] ?? 'Declaration required');
        }
        if (responseData != null && responseData is Map && responseData['code'] == 'PASSWORD_SETUP_REQUIRED') {
          throw AuthPasswordSetupRequiredException(responseData['message'] ?? 'Password setup required');
        }
        throw Exception(responseData['message'] ?? 'Login failed');
      }

      // Check for Setup Required (Role or Gender missing)
      final role = responseData['role'];
      final gender = responseData['gender'];
      final canAccessAttendance = responseData['can_access_attendance_portal'] == true;

      // Helper to check if role/gender is invalid
      // Role: null or 0 means invalid
      // Gender: null or empty string means invalid (not required for attendance portal users)
      final isRoleInvalid = role == null || role == 0 || role == '0';
      final isGenderInvalid = (gender == null || gender == '') && !canAccessAttendance;

      if (isRoleInvalid || isGenderInvalid) {
         throw AuthSetupRequiredException("Setup Required");
      }

      _currentPassword = password;
      _token = responseData['accessToken'];
      _userId = responseData['id'].toString();
      _userEmail = responseData['email'] ?? email;
      _userName = '${responseData['firstname'] ?? ''} ${responseData['lastname'] ?? ''}'.trim();
      _mustChangePassword = responseData['mustChangePassword'] ?? false;
      _canAccessAttendancePortal = responseData['can_access_attendance_portal'] == true;
      _isServiceAccount = responseData['isServiceAccount'] == true;
      _roleId = role is int ? role : int.tryParse(role?.toString() ?? '');
      _hierarchyLevel = responseData['hierarchy_level'] is int
          ? responseData['hierarchy_level'] as int
          : int.tryParse(responseData['hierarchy_level']?.toString() ?? '');
      _approveLeaveScope = _normalizeScope(responseData['can_approve_leave']);
      _approveOnDutyScope = _normalizeScope(responseData['can_approve_onduty']);
      _approveTimeOffScope = _normalizeScope(responseData['can_approve_timeoff']);
      _manageScheduleScope = _normalizeScope(responseData['can_manage_schedule']);
      _canApproveLeave = _isApprovalEnabled(_approveLeaveScope);
      _canApproveOnDuty = _isApprovalEnabled(_approveOnDutyScope);
      _canApproveTimeOff = _isApprovalEnabled(_approveTimeOffScope);
      _canManageSchedule = _isApprovalEnabled(_manageScheduleScope);
      _workMode = responseData['work_mode']?.toString() ?? 'Office';
      if (responseData['hybrid_office_days'] is List) {
        _hybridOfficeDays = (responseData['hybrid_office_days'] as List).map((e) => e.toString()).toList();
      } else {
        _hybridOfficeDays = [];
      }
      
      final rawExtId = responseData['userid'];
      if (rawExtId != null) {
        if (rawExtId is int) {
          _externalUserId = rawExtId;
        } else {
          _externalUserId = int.tryParse(rawExtId.toString());
        }
      } else {
        _externalUserId = null;
      }

      final prefs = await SharedPreferences.getInstance();
      final userData = json.encode({
        'token': _token,
        'userId': _userId,
        'userName': _userName,
        'email': _userEmail,
        'externalUserId': _externalUserId,
        'mustChangePassword': _mustChangePassword,
        'can_access_attendance_portal': _canAccessAttendancePortal,
        'isServiceAccount': _isServiceAccount,
        'roleId': _roleId,
        'roleName': _roleName,
        'hierarchy_level': _hierarchyLevel,
        'approveLeaveScope': _approveLeaveScope,
        'approveOnDutyScope': _approveOnDutyScope,
        'approveTimeOffScope': _approveTimeOffScope,
        'manageScheduleScope': _manageScheduleScope,
        'canApproveLeave': _canApproveLeave,
        'canApproveOnDuty': _canApproveOnDuty,
        'canApproveTimeOff': _canApproveTimeOff,
        'canManageSchedule': _canManageSchedule,
        'roleHierarchyMap': _roleHierarchyMap.map((k, v) => MapEntry(k.toString(), v)),
        'work_mode': _workMode,
        'hybrid_office_days': _hybridOfficeDays,
      });
      await prefs.setString('userData', userData);
      await prefs.setString('token', _token!);
      await prefs.setString('userId', _userId!);
      if (_userName != null && _userName!.trim().isNotEmpty) {
        await prefs.setString('userName', _userName!.trim());
      }
      try {
        final packageInfo = await PackageInfo.fromPlatform();
        await prefs.setString('last_installed_build', '${packageInfo.version}+${packageInfo.buildNumber}');
      } catch (_) {}

      // Fetch and store global settings immediately after login
      try {
        final settings = await fetchGlobalSettings(token: _token);
        if (settings != null) {
          await ISTHelper.setTimezone(settings['application_timezone']!);
          await ISTHelper.setFormatSettings(
            settings['application_date_format']!,
            settings['application_time_format']!,
          );
          await prefs.setString('leave_past_days_allowed', settings['leave_past_days_allowed'] ?? '0');
          await prefs.setString('time_off_past_days_allowed', settings['time_off_past_days_allowed'] ?? '0');
          await prefs.setString('office_start_time', settings['office_start_time'] ?? '09:30');
          await prefs.setString('office_end_time', settings['office_end_time'] ?? '18:30');
          final attEnabledStr = settings['module_attendance_enabled'] ?? 'true';
          _isAttendanceModuleEnabled = attEnabledStr != 'false';
          await prefs.setString('module_attendance_enabled', attEnabledStr);
        }
      } catch (e) {
        print('Error fetching settings during login: $e');
      }

      // Fetch role permissions (works even if backend signin payload doesn't include approval flags)
      await refreshRolePermissions(notify: false);

      // Log activity
      await ActivityLogger.logLogin(_userName ?? 'User');
      
      notifyListeners();
    } on SocketException catch (error) {
      print('Network Error: $error');
      throw Exception('Unable to connect to server. Please verify that the backend server is running and reachable.');
    } on http.ClientException catch (error) {
      print('HTTP Client Error: $error');
      final msg = error.message.toLowerCase();
      if (msg.contains('connection refused') || error.toString().toLowerCase().contains('connection refused') || error.toString().toLowerCase().contains('socketexception')) {
        throw Exception('Unable to connect to server. Please ensure the backend server is running.');
      }
      throw Exception('Network error: ${error.message}');
    } catch (error) {
      print('Login Error: $error');
      rethrow;
    }
  }

  void logout() async {
    final userName = _userName ?? 'User';
    final token = _token;

    _token = null;
    _currentPassword = null;
    _userId = null;
    _userName = null;
    _userEmail = null;
    _externalUserId = null;
    _mustChangePassword = false;
    _canAccessAttendancePortal = false;
    _isServiceAccount = false;
    _roleId = null;
    _roleName = null;
    _hierarchyLevel = null;
    _approveLeaveScope = 'none';
    _approveOnDutyScope = 'none';
    _approveTimeOffScope = 'none';
    _manageScheduleScope = 'none';
    _canApproveLeave = false;
    _canApproveOnDuty = false;
    _canApproveTimeOff = false;
    _canManageSchedule = false;
    _permissionsSyncedInSession = false;
    _roleHierarchyMap = {};
    
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('userData');
    await prefs.remove('token');
    await prefs.remove('userId');
    await prefs.remove('userName');
    
    // Call backend logout endpoint to log activity server-side
    if (token != null) {
      try {
        final client = _createHttpClient();
        await client.post(
          Uri.parse('${AppConfig.apiBaseUrl}/api/auth/logout'),
          headers: {
            'Content-Type': 'application/json',
            'x-access-token': token,
          },
        );
      } catch (error) {
        print('Logout backend call error: $error');
      }
    }
    
    // Log activity via mobile logger
    await ActivityLogger.logLogout(userName);

    notifyListeners();
  }

  /// Check and refresh Attendance Terminal permission from backend
  Future<bool> refreshAttendanceTerminalPermission() async {
    if (_token == null) return false;
    try {
      final client = _createHttpClient();
      final response = await client.get(
        Uri.parse(AppConfig.terminalStatus),
        headers: {
          'Content-Type': 'application/json',
          'x-access-token': _token!,
        },
      );
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final bool allowed = data['can_access_attendance_portal'] == true;
        bool changed = false;
        if (_canAccessAttendancePortal != allowed) {
          _canAccessAttendancePortal = allowed;
          changed = true;
        }
        if (data['role'] != null) {
          final parsedRole = data['role'] is int ? data['role'] as int : int.tryParse(data['role'].toString());
          if (parsedRole != null && parsedRole != _roleId) {
            _roleId = parsedRole;
            changed = true;
          }
        }
        if (data.containsKey('can_approve_leave')) {
          final scopeL = _normalizeScope(data['can_approve_leave']);
          final scopeOD = _normalizeScope(data['can_approve_onduty']);
          final scopeTO = _normalizeScope(data['can_approve_timeoff']);
          final scopeSched = data.containsKey('can_manage_schedule')
              ? _normalizeScope(data['can_manage_schedule'])
              : _manageScheduleScope;
          final hLevel = data['hierarchy_level'] is int
              ? data['hierarchy_level'] as int
              : int.tryParse(data['hierarchy_level']?.toString() ?? '');
          if (_approveLeaveScope != scopeL ||
              _approveOnDutyScope != scopeOD ||
              _approveTimeOffScope != scopeTO ||
              _manageScheduleScope != scopeSched ||
              _hierarchyLevel != hLevel) {
            _approveLeaveScope = scopeL;
            _approveOnDutyScope = scopeOD;
            _approveTimeOffScope = scopeTO;
            _manageScheduleScope = scopeSched;
            _canApproveLeave = _isApprovalEnabled(scopeL);
            _canApproveOnDuty = _isApprovalEnabled(scopeOD);
            _canApproveTimeOff = _isApprovalEnabled(scopeTO);
            _canManageSchedule = _isApprovalEnabled(scopeSched);
            _hierarchyLevel = hLevel;
            changed = true;
          }
        }
        if (changed) {
          await _persistPermissionFields();
          notifyListeners();
        }
        return allowed;
      }
    } catch (e) {
      print('Error refreshing attendance terminal permission: $e');
    }
    return _canAccessAttendancePortal;
  }

  Future<void> _persistPermissionFields() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userDataString = prefs.getString('userData');
      if (userDataString != null) {
        final userData = json.decode(userDataString) as Map<String, dynamic>;
        userData['can_access_attendance_portal'] = _canAccessAttendancePortal;
        userData['roleId'] = _roleId;
        userData['roleName'] = _roleName;
        userData['hierarchy_level'] = _hierarchyLevel;
        userData['approveLeaveScope'] = _approveLeaveScope;
        userData['approveOnDutyScope'] = _approveOnDutyScope;
        userData['approveTimeOffScope'] = _approveTimeOffScope;
        userData['manageScheduleScope'] = _manageScheduleScope;
        userData['canApproveLeave'] = _canApproveLeave;
        userData['canApproveOnDuty'] = _canApproveOnDuty;
        userData['canApproveTimeOff'] = _canApproveTimeOff;
        userData['canManageSchedule'] = _canManageSchedule;
        userData['roleHierarchyMap'] = _roleHierarchyMap.map((k, v) => MapEntry(k.toString(), v));
        await prefs.setString('userData', json.encode(userData));
      }
    } catch (_) {}
  }

  /// Apply permission payload returned directly by backend endpoints (e.g. `/api/leave/requests`)
  Future<void> applyServerPermissions(Map<String, dynamic> perms, {bool notify = true}) async {
    final scopeL = _normalizeScope(perms['can_approve_leave']);
    final scopeOD = _normalizeScope(perms['can_approve_onduty']);
    final scopeTO = _normalizeScope(perms['can_approve_timeoff']);
    final parsedRole = perms['role'] is int ? perms['role'] as int : int.tryParse(perms['role']?.toString() ?? '');
    final parsedHierarchy = perms['hierarchy_level'] is int
        ? perms['hierarchy_level'] as int
        : int.tryParse(perms['hierarchy_level']?.toString() ?? '');

    final bool changed = _approveLeaveScope != scopeL ||
        _approveOnDutyScope != scopeOD ||
        _approveTimeOffScope != scopeTO ||
        (parsedRole != null && _roleId != parsedRole) ||
        _hierarchyLevel != parsedHierarchy;

    if (parsedRole != null) _roleId = parsedRole;
    _hierarchyLevel = parsedHierarchy;
    _approveLeaveScope = scopeL;
    _approveOnDutyScope = scopeOD;
    _approveTimeOffScope = scopeTO;
    _canApproveLeave = _isApprovalEnabled(scopeL);
    _canApproveOnDuty = _isApprovalEnabled(scopeOD);
    _canApproveTimeOff = _isApprovalEnabled(scopeTO);

    if (changed) {
      await _persistPermissionFields();
      if (notify) notifyListeners();
    }
  }

  /// Sync live role and approval permissions from Settings (`/api/auth/me` + `/api/roles`)
  Future<void> refreshRolePermissions({bool notify = true}) async {
    if (_token == null) return;
    final client = _createHttpClient();
    try {
      bool resolvedViaAuthMe = false;

      // 1. Query `/api/auth/me` to get the logged-in user's live role & permissions from Settings
      try {
        final meRes = await client.get(
          Uri.parse(AppConfig.authMe),
          headers: {
            'Content-Type': 'application/json',
            'x-access-token': _token!,
          },
        );
        if (meRes.statusCode == 200) {
          final meData = json.decode(meRes.body);
          if (meData is Map) {
            _roleId = meData['role'] is int
                ? meData['role'] as int
                : int.tryParse(meData['role']?.toString() ?? '');
            _roleName = meData['role_name']?.toString();
            _hierarchyLevel = meData['hierarchy_level'] is int
                ? meData['hierarchy_level'] as int
                : int.tryParse(meData['hierarchy_level']?.toString() ?? '');
            _approveLeaveScope = _normalizeScope(meData['can_approve_leave']);
            _approveOnDutyScope = _normalizeScope(meData['can_approve_onduty']);
            _approveTimeOffScope = _normalizeScope(meData['can_approve_timeoff']);
            if (meData.containsKey('can_manage_schedule')) {
              _manageScheduleScope = _normalizeScope(meData['can_manage_schedule']);
              _canManageSchedule = _isApprovalEnabled(_manageScheduleScope);
            }
            _canApproveLeave = _isApprovalEnabled(_approveLeaveScope);
            _canApproveOnDuty = _isApprovalEnabled(_approveOnDutyScope);
            _canApproveTimeOff = _isApprovalEnabled(_approveTimeOffScope);
            if (meData.containsKey('can_access_attendance_portal')) {
              _canAccessAttendancePortal = meData['can_access_attendance_portal'] == true;
            }
            resolvedViaAuthMe = true;
          }
        }
      } catch (_) {}

      // 2. Fallback for older servers without `/api/auth/me` when _roleId wasn't stored yet
      String? fallbackRoleName;
      if (!resolvedViaAuthMe && _roleId == null && !_canAccessAttendancePortal) {
        try {
          final badgeRes = await client.get(
            Uri.parse(AppConfig.myAttendanceBadge),
            headers: {
              'Content-Type': 'application/json',
              'x-access-token': _token!,
            },
          );
          if (badgeRes.statusCode == 200) {
            final badgeData = json.decode(badgeRes.body);
            final emp = badgeData['employee'] ?? badgeData['badge']?['employee'];
            if (emp is Map && emp['role'] != null) {
              fallbackRoleName = emp['role'].toString().trim();
            }
          }
        } catch (_) {}
      }

      // 3. Fetch `/api/roles` to populate hierarchy map & resolve role permissions if needed
      final response = await client.get(
        Uri.parse(AppConfig.roles),
        headers: {
          'Content-Type': 'application/json',
          'x-access-token': _token!,
        },
      );

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is List) {
          final Map<int, int> newHierarchyMap = {};
          Map<String, dynamic>? matchedRole;

          for (final item in decoded) {
            if (item is Map) {
              final rMap = Map<String, dynamic>.from(item);
              final int? rId = rMap['id'] is int ? rMap['id'] as int : int.tryParse(rMap['id']?.toString() ?? '');
              final int? hLvl = rMap['hierarchy_level'] is int
                  ? rMap['hierarchy_level'] as int
                  : int.tryParse(rMap['hierarchy_level']?.toString() ?? '');
              if (rId != null && hLvl != null) {
                newHierarchyMap[rId] = hLvl;
              }
              if (_roleId != null && rId == _roleId) {
                matchedRole = rMap;
              } else if (_roleId == null && fallbackRoleName != null && fallbackRoleName.isNotEmpty) {
                final dispName = rMap['display_name']?.toString().trim().toLowerCase();
                final rName = rMap['name']?.toString().trim().toLowerCase();
                if (dispName == fallbackRoleName.toLowerCase() || rName == fallbackRoleName.toLowerCase()) {
                  matchedRole = rMap;
                  if (rId != null) _roleId = rId;
                }
              }
            }
          }

          _roleHierarchyMap = newHierarchyMap;
          if (matchedRole != null && matchedRole['active'] != false) {
            // Always keep manageScheduleScope in sync from `/api/roles` as well (supports older servers too)
            _manageScheduleScope = _normalizeScope(matchedRole['can_manage_schedule']);
            _canManageSchedule = _isApprovalEnabled(_manageScheduleScope);
          } else if (_roleId != null && matchedRole != null && matchedRole['active'] == false) {
            _manageScheduleScope = 'none';
            _canManageSchedule = false;
          }
          if (!resolvedViaAuthMe) {
            if (matchedRole != null && matchedRole['active'] != false) {
              _roleName = (matchedRole['display_name'] ?? matchedRole['name'])?.toString();
              _approveLeaveScope = _normalizeScope(matchedRole['can_approve_leave']);
              _approveOnDutyScope = _normalizeScope(matchedRole['can_approve_onduty']);
              _approveTimeOffScope = _normalizeScope(matchedRole['can_approve_timeoff']);
              _canApproveLeave = _isApprovalEnabled(_approveLeaveScope);
              _canApproveOnDuty = _isApprovalEnabled(_approveOnDutyScope);
              _canApproveTimeOff = _isApprovalEnabled(_approveTimeOffScope);
              final int? hLvl = matchedRole['hierarchy_level'] is int
                  ? matchedRole['hierarchy_level'] as int
                  : int.tryParse(matchedRole['hierarchy_level']?.toString() ?? '');
              _hierarchyLevel = hLvl;
            } else if (_roleId != null && matchedRole != null && matchedRole['active'] == false) {
              _approveLeaveScope = 'none';
              _approveOnDutyScope = 'none';
              _approveTimeOffScope = 'none';
              _canApproveLeave = false;
              _canApproveOnDuty = false;
              _canApproveTimeOff = false;
            }
          }
        }
      }

      _permissionsSyncedInSession = true;
      await _persistPermissionFields();
      if (notify) notifyListeners();
    } catch (e) {
      print('Error refreshing role permissions: $e');
    }
  }

  void setMustChangePassword(bool value) async {
    _mustChangePassword = value;
    final prefs = await SharedPreferences.getInstance();
    final userDataString = prefs.getString('userData');
    if (userDataString != null) {
      try {
        final userData = json.decode(userDataString) as Map<String, dynamic>;
        userData['mustChangePassword'] = value;
        prefs.setString('userData', json.encode(userData));
      } catch (e) {
        print('Error updating mustChangePassword in prefs: $e');
      }
    }
    notifyListeners();
  }

  /// Request temporary password via email
  Future<String> forgotPassword(String email) async {
    final url = AppConfig.authForgotPassword;
    final client = _createHttpClient();

    try {
      final response = await client.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'email': email.trim(),
        }),
      );

      final data = json.decode(response.body);
      if (response.statusCode == 200) {
        return data['message'] ?? 'A temporary password has been sent to your email address.';
      } else {
        throw Exception(data['message'] ?? 'Failed to send temporary password.');
      }
    } on SocketException catch (_) {
      throw Exception('Unable to connect to server. Please verify network connection.');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception(e.toString());
    }
  }

  /// Fetch application global settings from settings endpoint
  /// [token] is optional; if provided, it uses the authenticated settings endpoint 
  /// which may return more settings or work even if public access is restricted.
  static Future<Map<String, String>?> fetchGlobalSettings({String? token}) async {
    try {
      // Use authenticated endpoint if token is provided, otherwise use public
      final url = token != null 
          ? '${AppConfig.apiBaseUrl}/api/settings'
          : AppConfig.settingsPublic;
          
      final client = _createHttpClient();

      final response = await client.get(
        Uri.parse(url),
        headers: token != null ? {'x-access-token': token} : null,
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['map'] != null) {
          return {
            'application_timezone': data['map']['application_timezone']?.toString() ?? 'Asia/Kolkata',
            'application_date_format': data['map']['application_date_format']?.toString() ?? 'MMM DD, YYYY',
            'application_time_format': data['map']['application_time_format']?.toString() ?? '12h',
            'leave_past_days_allowed': data['map']['leave_past_days_allowed']?.toString() ?? '0',
            'time_off_past_days_allowed': data['map']['time_off_past_days_allowed']?.toString() ?? '0',
            'office_start_time': data['map']['office_start_time']?.toString() ?? '09:30',
            'office_end_time': data['map']['office_end_time']?.toString() ?? '18:30',
            'module_attendance_enabled': data['map']['module_attendance_enabled']?.toString() ?? 'true',
          };
        }
      }
    } catch (error) {
      print('Error fetching global settings (authenticated: ${token != null}): $error');
    }
    return null; 
  }

  /// Manually refresh global settings from backend
  Future<void> refreshGlobalSettings() async {
    try {
      final settings = await fetchGlobalSettings(token: _token);
      if (settings != null) {
        if (settings['application_timezone'] != null) {
          await ISTHelper.setTimezone(settings['application_timezone']!);
        }
        if (settings['application_date_format'] != null && settings['application_time_format'] != null) {
          await ISTHelper.setFormatSettings(
            settings['application_date_format']!,
            settings['application_time_format']!,
          );
        }
        final prefs = await SharedPreferences.getInstance();
        if (settings['office_start_time'] != null) {
          await prefs.setString('office_start_time', settings['office_start_time']!);
        }
        if (settings['office_end_time'] != null) {
          await prefs.setString('office_end_time', settings['office_end_time']!);
        }
        if (settings['leave_past_days_allowed'] != null) {
          await prefs.setString('leave_past_days_allowed', settings['leave_past_days_allowed']!);
        }
        if (settings['time_off_past_days_allowed'] != null) {
          await prefs.setString('time_off_past_days_allowed', settings['time_off_past_days_allowed']!);
        }
        final attEnabledStr = settings['module_attendance_enabled'] ?? 'true';
        final bool isEnabled = attEnabledStr != 'false';
        if (_isAttendanceModuleEnabled != isEnabled) {
          _isAttendanceModuleEnabled = isEnabled;
        }
        await prefs.setString('module_attendance_enabled', attEnabledStr);
        notifyListeners();
      }
    } catch (e) {
      print('Error refreshing global settings: $e');
    }
  }
}
