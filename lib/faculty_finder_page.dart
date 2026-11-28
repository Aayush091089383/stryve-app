import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'config/environment.dart';
import 'role_selection_page.dart';
import 'services/auth_service.dart';
import 'services/feed_events.dart';
import 'student.dart';
import 'utils/glass_container.dart';
import 'utils/teacher_api.dart';

/// A faculty row exactly as the backend has it.
///
/// The finder shows the printed faculty code and only the optional details the
/// teacher actually saved. The full name, department and login e-mail are never
/// displayed, so they are not parsed here at all.
class FacultyRecord {
  const FacultyRecord({
    required this.id,
    required this.facultyCode,
    this.displaySubject,
    this.location,
    this.phone,
    this.gmail,
    this.cabinNumber,
    this.roleNote,
    this.isVerified = false,
  });

  final int id;
  final String facultyCode;

  /// The single short badge ("BEE"), never the long course code.
  final String? displaySubject;

  /// "In Class: M308", "Cabin: B-204" or "Not in cabin", resolved server-side.
  final String? location;

  final String? phone;
  final String? gmail;
  final String? cabinNumber;
  final String? roleNote;
  final bool isVerified;

  factory FacultyRecord.fromJson(Map<String, dynamic> json) {
    String? text(Object? value) {
      final trimmed = value?.toString().trim() ?? '';
      return trimmed.isEmpty ? null : trimmed;
    }

    return FacultyRecord(
      id: json['id'] as int,
      facultyCode: text(json['faculty_code']) ?? text(json['short_code']) ?? '',
      displaySubject: text(json['display_subject']),
      location: text(json['location']),
      phone: text(json['phone']),
      gmail: text(json['gmail']),
      cabinNumber: text(json['cabin_number']),
      roleNote: text(json['role_note']),
      isVerified: json['is_verified'] as bool? ?? false,
    );
  }
}

/// Faculty Finder: search the official faculty records by name, code or subject.
///
/// Nothing here is generated: records come from `GET /faculty`, and a field the
/// official document does not contain is shown as "Not available".
class FacultyFinderPage extends StatefulWidget {
  const FacultyFinderPage({super.key, required this.student, this.client});

  final Student student;
  final http.Client? client;

  @override
  State<FacultyFinderPage> createState() => _FacultyFinderPageState();
}

class _FacultyFinderPageState extends State<FacultyFinderPage>
    with WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  http.Client? _ownedClient;
  http.Client get _client => widget.client ?? (_ownedClient ??= http.Client());

  List<FacultyRecord> _faculty = const [];
  bool _isLoading = true;
  bool _isFetching = false;
  String? _errorMessage;
  String _query = '';

  /// What the last successful load rendered, so a silent refresh (returning to
  /// the app, a feed event) only rebuilds when something actually changed.
  String _signature = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FeedEvents.assignmentsChanged.addListener(_onFeedEvent);
    _fetchFaculty();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FeedEvents.assignmentsChanged.removeListener(_onFeedEvent);
    _ownedClient?.close();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back to the app is the moment a teacher's saved room is most
    // likely to have changed: re-read, but never blank the list for it.
    if (state == AppLifecycleState.resumed) _refreshSilently();
  }

  void _onFeedEvent() => _refreshSilently();

  /// Re-reads the directory without a spinner and without touching the list
  /// unless a value the screen shows has changed.
  Future<void> _refreshSilently() async {
    if (!mounted || _isLoading || _isFetching) return;
    await _fetchFaculty(silent: true);
  }

  String _signatureOf(List<FacultyRecord> records) => records
      .map(
        (record) =>
            '${record.id}|${record.location}|${record.phone}|'
            '${record.gmail}|${record.roleNote}|${record.displaySubject}',
      )
      .join(';');

  Future<void> _fetchFaculty({String? query, bool silent = false}) async {
    if (_isFetching) return;

    final effectiveQuery = query ?? _query;
    if (!silent) {
      _isFetching = true;
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        _query = effectiveQuery;
      });
    } else {
      _isFetching = true;
    }

    try {
      final response = await _client
          .get(
            Uri.parse(
              '${Environment.backendUrl}/faculty'
              '${effectiveQuery.trim().isEmpty ? '' : '?q=${Uri.encodeQueryComponent(effectiveQuery.trim())}'}',
            ),
            headers: {'Authorization': 'Bearer ${widget.student.token}'},
          )
          .timeout(kTeacherRequestTimeout);

      if (!mounted) return;

      if (response.statusCode == 401) {
        await AuthService().clearAuthData();
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const RoleSelectionPage()),
          (route) => false,
        );
        return;
      }

      if (response.statusCode != 200) {
        // A silent refresh keeps what is on screen: a refusal is no reason to
        // remove a directory the student is reading.
        if (!silent) {
          setState(() {
            _errorMessage = teacherMessageFromBody(response);
            _isLoading = false;
          });
        }
        return;
      }

      final decoded = jsonDecode(response.body);
      final records = decoded is List
          ? decoded
                .whereType<Map<String, dynamic>>()
                .map(FacultyRecord.fromJson)
                .toList()
          : <FacultyRecord>[];

      final signature = _signatureOf(records);
      if (silent && signature == _signature) return;

      setState(() {
        _faculty = records;
        _signature = signature;
        _errorMessage = null;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _errorMessage = kTeacherUnreachableMessage;
        _isLoading = false;
      });
    } finally {
      _isFetching = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const Text('Faculty Finder'),
        actions: [
          IconButton(
            key: const Key('faculty_refresh'),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : () => _fetchFaculty(),
          ),
        ],
      ),
      body: GlassBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: GlassCard(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (value) => _fetchFaculty(query: value),
                    onChanged: (value) {
                      if (value.trim().isEmpty && _query.isNotEmpty) {
                        _fetchFaculty(query: '');
                      }
                    },
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Search by name, code or subject',
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: GlassColors.secondaryTextOf(context),
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _searchController.clear();
                                _fetchFaculty(query: '');
                              },
                            ),
                    ),
                  ),
                ),
              ),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: GlassColors.primaryBlue),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: GlassCard(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 40,
                  color: GlassColors.warning,
                ),
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: GlassColors.secondaryTextOf(context),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: 160,
                  child: GlassButton(
                    onPressed: _fetchFaculty,
                    height: 44,
                    borderRadius: 12,
                    child: const Text('Try Again'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_faculty.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: GlassCard(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.person_search_rounded,
                  size: 44,
                  color: GlassColors.disabledOf(context),
                ),
                const SizedBox(height: 14),
                Text(
                  _query.trim().isEmpty
                      ? 'No faculty records available yet'
                      : 'No faculty member matches "$_query"',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: GlassColors.headingOf(context),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Only official records are shown. If the directory is empty, '
                  'the faculty source data still has to be provided.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: GlassColors.secondaryTextOf(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _fetchFaculty(),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
        itemCount: _faculty.length,
        itemBuilder: (context, index) => _buildCard(_faculty[index]),
      ),
    );
  }

  Widget _buildCard(FacultyRecord record) {
    final subject = record.displaySubject;
    final location = record.location;
    final phone = record.phone;
    final gmail = record.gmail;
    final roleNote = record.roleNote;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The printed code IS the heading; there is no name and no
            // "Faculty code X" line repeating it.
            Row(
              children: [
                Expanded(
                  child: Text(
                    record.facultyCode.isEmpty ? '?' : record.facultyCode,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: GlassColors.headingOf(context),
                    ),
                  ),
                ),
                if (record.isVerified)
                  const Icon(
                    Icons.verified_rounded,
                    size: 18,
                    color: GlassColors.success,
                  ),
              ],
            ),
            if (roleNote != null) ...[
              const SizedBox(height: 2),
              Text(
                roleNote,
                style: TextStyle(
                  fontSize: 12,
                  color: GlassColors.secondaryTextOf(context),
                ),
              ),
            ],
            if (location != null) ...[
              const SizedBox(height: 10),
              _buildRow(
                Icons.place_outlined,
                'Location',
                location,
                emphasise: true,
              ),
            ],
            // Phone and Gmail are only rows when the teacher saved a value.
            if (phone != null) _buildRow(Icons.phone_outlined, 'Phone', phone),
            if (gmail != null)
              _buildRow(Icons.mail_outline_rounded, 'Gmail', gmail),
            if (subject != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: GlassColors.primaryBlue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: GlassColors.borderOf(context).withValues(alpha: 0.6),
                  ),
                ),
                child: Text(
                  subject,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: GlassColors.headingOf(context),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRow(
    IconData icon,
    String label,
    String value, {
    bool emphasise = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: GlassColors.secondaryTextOf(context)),
          const SizedBox(width: 6),
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: GlassColors.secondaryTextOf(context),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: emphasise ? FontWeight.w600 : FontWeight.w500,
                color: GlassColors.headingOf(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
