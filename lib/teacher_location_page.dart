import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'config/environment.dart';
import 'services/feed_events.dart';
import 'services/teacher_auth_service.dart';
import 'teacher_login_page.dart';
import 'utils/glass_container.dart';
import 'utils/teacher_api.dart';

/// "My Location": the room/block a teacher is in right now, and whether
/// students may see it in the Faculty Finder.
///
/// The location is free text on purpose - the app never guesses a room, the
/// teacher states it. Turning [showLocation] off (or clearing the text) makes
/// `GET /faculty` return no location for this teacher on the very next request,
/// so students stop seeing where they are immediately.
class TeacherLocationPage extends StatefulWidget {
  const TeacherLocationPage({super.key, this.authService, this.client});

  final TeacherAuthService? authService;
  final http.Client? client;

  @override
  State<TeacherLocationPage> createState() => _TeacherLocationPageState();
}

class _TeacherLocationPageState extends State<TeacherLocationPage> {
  late final TeacherAuthService _authService =
      widget.authService ?? TeacherAuthService();
  http.Client? _ownedClient;
  http.Client get _client => widget.client ?? (_ownedClient ??= http.Client());

  final TextEditingController _controller = TextEditingController();

  bool _showLocation = true;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ownedClient?.close();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _sessionLost() async {
    await _authService.clearAuthData();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const TeacherLoginPage()),
      (route) => false,
    );
  }

  void _showSnackBar(String message, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final token = await _authService.getToken();
      if (!mounted) return;
      if (token == null) {
        await _sessionLost();
        return;
      }

      final response = await _client
          .get(
            Uri.parse('${Environment.backendUrl}/teacher/location'),
            headers: teacherHeaders(token),
          )
          .timeout(kTeacherRequestTimeout);

      if (!mounted) return;

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() {
          _controller.text = ((json['location'] as String?) ?? '').trim();
          _showLocation = json['show_location'] as bool? ?? true;
          _loadError = null;
        });
      } else if (response.statusCode == 401) {
        await _sessionLost();
      } else {
        setState(() => _loadError = teacherMessageFromBody(response));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadError = kTeacherUnreachableMessage);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;

    final token = await _authService.getToken();
    if (!mounted) return;
    if (token == null) {
      await _sessionLost();
      return;
    }

    setState(() => _isSaving = true);

    try {
      final response = await _client
          .put(
            Uri.parse('${Environment.backendUrl}/teacher/location'),
            headers: teacherHeaders(token),
            body: jsonEncode({
              'location': _controller.text.trim(),
              'show_location': _showLocation,
            }),
          )
          .timeout(kTeacherRequestTimeout);

      if (!mounted) return;

      if (response.statusCode == 200) {
        // The Faculty Finder (and the teacher panel) may have a stale copy of
        // the directory in memory on this device: say it changed.
        FeedEvents.notifyChanged();
        Navigator.of(context).pop(true);
      } else if (response.statusCode == 401) {
        await _sessionLost();
      } else {
        _showSnackBar(teacherMessageFromBody(response));
      }
    } catch (_) {
      if (!mounted) return;
      _showSnackBar(kTeacherUnreachableMessage);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('My Location')),
      body: GlassBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: kTeacherMaxContentWidth,
                ),
                child: _isLoading
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: GlassColors.primaryBlue,
                          ),
                        ),
                      )
                    : _buildForm(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Where are you?',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: GlassColors.headingOf(context),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Students see this on the Faculty Finder. Type a room or block, for '
          'example "B-204" or "Block-11, M308".',
          style: TextStyle(
            fontSize: 13,
            color: GlassColors.secondaryTextOf(context),
          ),
        ),
        const SizedBox(height: 18),
        GlassCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: TextField(
            key: const Key('teacher_location_field'),
            controller: _controller,
            maxLength: 60,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: 'Room or block',
              prefixIcon: Icon(
                Icons.place_outlined,
                color: GlassColors.secondaryTextOf(context),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        GlassCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: SwitchListTile(
            key: const Key('teacher_location_show'),
            value: _showLocation,
            onChanged: (value) => setState(() => _showLocation = value),
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Show location to students',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: GlassColors.headingOf(context),
              ),
            ),
            subtitle: Text(
              _showLocation
                  ? 'The Faculty Finder shows your location.'
                  : 'Your location is hidden from students.',
              style: TextStyle(
                fontSize: 12,
                color: GlassColors.secondaryTextOf(context),
              ),
            ),
          ),
        ),
        if (_loadError != null) ...[
          const SizedBox(height: 12),
          Text(
            _loadError!,
            style: const TextStyle(fontSize: 13, color: GlassColors.warning),
          ),
        ],
        const SizedBox(height: 24),
        GlassButton(
          key: const Key('teacher_location_save'),
          onPressed: _isSaving ? null : _save,
          height: 52,
          borderRadius: 14,
          isLoading: _isSaving,
          disabled: _isSaving,
          child: const Text(
            'SAVE',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
