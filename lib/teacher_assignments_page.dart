import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'config/environment.dart';
import 'services/feed_events.dart';
import 'services/teacher_auth_service.dart';
import 'teacher_models.dart';
import 'utils/glass_container.dart';
import 'utils/official_subjects.dart';
import 'utils/teacher_api.dart';

/// A PDF the teacher picked from the device.
class PickedAssignmentFile {
  const PickedAssignmentFile({required this.name, required this.bytes});

  final String name;
  final List<int> bytes;

  int get sizeBytes => bytes.length;
}

/// How a PDF is chosen. Injectable so widget tests can supply bytes without an
/// OS file dialog; production uses the platform file chooser.
typedef AssignmentFilePicker = Future<PickedAssignmentFile?> Function();

/// How one or more files are chosen. The single-file [AssignmentFilePicker]
/// above stays for callers (and tests) that predate multiple attachments.
typedef AssignmentFilesPicker = Future<List<PickedAssignmentFile>> Function();

/// The seven official subjects. Kept as an alias of [kOfficialSubjects] so the
/// upload form and the announcement screens can never drift apart. The backend
/// replaces a subject's text-only row with the upload, so the label a teacher
/// picks is the label stored on the assignment.
const List<String> kAssignmentSubjects = kOfficialSubjects;

/// The attachment kinds a teacher may pick, and the type sent for each.
///
/// The backend sniffs the bytes and is the authority; this only makes the
/// multipart part honest about what it carries, so a phone video is not
/// announced as `application/pdf`.
const Map<String, String> kAssignmentFileTypes = <String, String>{
  'pdf': 'application/pdf',
  'mp4': 'video/mp4',
  'mov': 'video/quicktime',
  'mkv': 'video/x-matroska',
};

/// The content type for a picked file, from its extension.
String assignmentContentType(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0) return 'application/octet-stream';
  return kAssignmentFileTypes[name.substring(dot + 1).toLowerCase()] ??
      'application/octet-stream';
}

/// The filename the upload actually carries.
///
/// The picked name is used, never a path: `file_selector` returns a display
/// name, and the basename is taken defensively anyway. Android's document
/// picker can also hand back a cached copy whose name has no extension at all,
/// so `.pdf` is appended when it is missing - a name without an extension would
/// make the upload look like the wrong kind of file, and the backend decides by
/// the bytes anyway.
String uploadFileName(String pickedName) {
  final base = pickedName.split(RegExp(r'[\\/]')).last.trim();
  if (base.isEmpty) return 'assignment.pdf';
  final dot = base.lastIndexOf('.');
  final extension = dot < 0 ? '' : base.substring(dot + 1).toLowerCase();
  return kAssignmentFileTypes.containsKey(extension)
      ? base
      : '$base.pdf';
}

/// Pick a PDF or a video (MP4/MOV/MKV) from the device.
Future<PickedAssignmentFile?> defaultPickAssignmentFile() async {
  final typeGroup = XTypeGroup(
    label: 'PDF or video',
    extensions: kAssignmentFileTypes.keys.toList(),
    mimeTypes: <String>[
      'application/pdf',
      'video/mp4',
      'video/quicktime',
      'video/x-matroska',
    ],
  );
  final file = await openFile(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return PickedAssignmentFile(name: file.name, bytes: bytes);
}

/// Backwards-compatible name for the picker: a PDF is still one of the kinds
/// it offers, and existing callers keep working.
Future<PickedAssignmentFile?> defaultPickPdf() => defaultPickAssignmentFile();

/// Pick one or more PDFs/videos from the device.
Future<List<PickedAssignmentFile>> defaultPickAssignmentFiles() async {
  final typeGroup = XTypeGroup(
    label: 'PDFs and videos',
    extensions: kAssignmentFileTypes.keys.toList(),
    mimeTypes: <String>[
      'application/pdf',
      'video/mp4',
      'video/quicktime',
      'video/x-matroska',
    ],
  );
  final files = await openFiles(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
  final picked = <PickedAssignmentFile>[];
  for (final file in files) {
    picked.add(
      PickedAssignmentFile(name: file.name, bytes: await file.readAsBytes()),
    );
  }
  return picked;
}

/// Assignments tab: upload a PDF or video assignment and manage the ones you
/// uploaded.
///
/// The backend decides what may be uploaded (`POST
/// /teacher/assignments/upload` validates the file type, the size, the metadata
/// and the caller) and what a student may later download.
class TeacherAssignmentsView extends StatefulWidget {
  const TeacherAssignmentsView({
    super.key,
    required this.authService,
    required this.client,
    this.pickFile,
    this.pickFiles,
    this.onSessionExpired,
  });

  final TeacherAuthService authService;
  final http.Client client;
  final AssignmentFilePicker? pickFile;

  /// Multi-file picker seam. When null, [pickFile] is used if it was supplied
  /// (existing tests), otherwise the real multi-select dialog.
  final AssignmentFilesPicker? pickFiles;
  final Future<void> Function()? onSessionExpired;

  @override
  State<TeacherAssignmentsView> createState() => _TeacherAssignmentsViewState();
}

class _TeacherAssignmentsViewState extends State<TeacherAssignmentsView> {
  List<AssignmentRecord> _assignments = const [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isUploading = false;
  String? _loadError;
  int? _deletingId;
  int? _editingId;

  @override
  void initState() {
    super.initState();
    _fetchMine();
  }

  Future<void> _fetchMine({bool isRefresh = false}) async {
    if (isRefresh) {
      setState(() => _isRefreshing = true);
    } else {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final token = await widget.authService.getToken();
      if (!mounted) return;
      if (token == null) {
        await _sessionLost();
        return;
      }

      final response = await widget.client
          .get(
            Uri.parse('${Environment.backendUrl}/teacher/assignments/mine'),
            headers: teacherHeaders(token),
          )
          .timeout(kTeacherRequestTimeout);

      if (!mounted) return;

      if (response.statusCode == 200) {
        setState(() {
          _assignments = teacherJsonList(response.body)
              .map(AssignmentRecord.fromJson)
              .toList();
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
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _sessionLost() async {
    if (widget.onSessionExpired != null) {
      await widget.onSessionExpired!();
      return;
    }
    await widget.authService.clearAuthData();
  }

  void _showSnackBar(String message, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  Future<void> _startUpload() async {
    final injectedSingle = widget.pickFile;
    final AssignmentFilesPicker picker = widget.pickFiles ??
        (injectedSingle == null
            ? defaultPickAssignmentFiles
            : () async {
                final one = await injectedSingle();
                return one == null
                    ? const <PickedAssignmentFile>[]
                    : <PickedAssignmentFile>[one];
              });

    final payload = await showModalBottomSheet<_UploadPayload>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AssignmentUploadSheet(pickFiles: picker),
    );

    if (payload == null || !mounted) return;
    await _upload(payload);
  }

  Future<void> _upload(_UploadPayload payload) async {
    if (_isUploading) return;

    final token = await widget.authService.getToken();
    if (!mounted) return;
    if (token == null) {
      await _sessionLost();
      return;
    }

    setState(() => _isUploading = true);

    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${Environment.backendUrl}/teacher/assignments/upload'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['title'] = payload.title;
      request.fields['subject'] = payload.subject;
      request.fields['description'] = payload.instructions;
      request.fields['due_date'] = payload.dueDate;
      request.fields['year'] = '${payload.year}';
      request.fields['division'] = payload.division;
      request.fields['batch'] = payload.batch;
      // One part per file, all under the backend's multi-file field. Each
      // part's type follows the name actually being sent, not the raw pick:
      // Android's picker can hand back a cache name with no extension, which
      // `uploadFileName` fixes to .pdf. A video announced as a PDF would be
      // refused by the backend's content check.
      for (final picked in payload.files) {
        final name = uploadFileName(picked.name);
        request.files.add(
          http.MultipartFile.fromBytes(
            'files',
            picked.bytes,
            filename: name,
            contentType: MediaType.parse(assignmentContentType(name)),
          ),
        );
      }

      // Sent through the view's client (not request.send()) so widget tests can
      // inspect the multipart body without a live backend.
      final streamed = await widget.client
          .send(request)
          .timeout(const Duration(seconds: 60));
      final response = await http.Response.fromStream(streamed);

      if (!mounted) return;

      if (response.statusCode == 201) {
        _showSnackBar(
          'Assignment uploaded successfully',
          color: GlassColors.success,
        );
        // The assignment exists now: tell the in-app feed (bell badge and any
        // mounted Assignments list) so it re-reads instead of waiting for the
        // next push or poll.
        FeedEvents.notifyChanged();
        await _fetchMine(isRefresh: true);
      } else if (response.statusCode == 401) {
        await _sessionLost();
      } else {
        _showSnackBar(teacherMessageFromBody(response));
      }
    } catch (_) {
      if (!mounted) return;
      _showSnackBar(kTeacherUnreachableMessage);
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _delete(AssignmentRecord assignment) async {
    if (_deletingId != null) return;

    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Text('Remove assignment'),
            content: Text(
              'Remove "${assignment.title}" and its uploaded file? Students '
              'will no longer see it.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(foregroundColor: GlassColors.error),
                child: const Text('Remove'),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed || !mounted) return;

    final token = await widget.authService.getToken();
    if (!mounted) return;
    if (token == null) {
      await _sessionLost();
      return;
    }

    setState(() => _deletingId = assignment.id);

    try {
      final response = await widget.client
          .delete(
            Uri.parse(
              '${Environment.backendUrl}/teacher/assignments/${assignment.id}',
            ),
            headers: teacherHeaders(token),
          )
          .timeout(kTeacherRequestTimeout);

      if (!mounted) return;

      if (response.statusCode == 200) {
        _showSnackBar('Assignment removed', color: GlassColors.success);
        await _fetchMine(isRefresh: true);
      } else if (response.statusCode == 401) {
        await _sessionLost();
      } else {
        _showSnackBar(teacherMessageFromBody(response));
      }
    } catch (_) {
      if (!mounted) return;
      _showSnackBar(kTeacherUnreachableMessage);
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  /// Change the title, instructions or due date of one of this teacher's
  /// uploads. The backend enforces the same ownership rule as Remove; the
  /// sheet only collects the three editable fields, so subject/year/division
  /// (and therefore who can see the assignment) can never be changed here.
  Future<void> _edit(AssignmentRecord assignment) async {
    if (_editingId != null) return;

    final payload = await showModalBottomSheet<_EditPayload>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AssignmentEditSheet(assignment: assignment),
    );

    if (payload == null || !mounted) return;

    final token = await widget.authService.getToken();
    if (!mounted) return;
    if (token == null) {
      await _sessionLost();
      return;
    }

    setState(() => _editingId = assignment.id);

    try {
      final response = await widget.client
          .patch(
            Uri.parse(
              '${Environment.backendUrl}/teacher/assignments/${assignment.id}',
            ),
            headers: teacherHeaders(token),
            body: jsonEncode({
              'title': payload.title,
              'description': payload.description,
              'due_date': payload.dueDate,
            }),
          )
          .timeout(kTeacherRequestTimeout);

      if (!mounted) return;

      if (response.statusCode == 200) {
        _showSnackBar('Assignment updated', color: GlassColors.success);
        await _fetchMine(isRefresh: true);
      } else if (response.statusCode == 401) {
        await _sessionLost();
      } else {
        _showSnackBar(teacherMessageFromBody(response));
      }
    } catch (_) {
      if (!mounted) return;
      _showSnackBar(kTeacherUnreachableMessage);
    } finally {
      if (mounted) setState(() => _editingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kTeacherMaxContentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'My Assignments',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: GlassColors.headingOf(context),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: IconButton(
                      icon: _isRefreshing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                      onPressed: _isRefreshing
                          ? null
                          : () => _fetchMine(isRefresh: true),
                      tooltip: 'Refresh',
                    ),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: GlassColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: GlassColors.borderOf(context)),
                    ),
                    child: Text(
                      '${_assignments.length} uploaded',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: GlassColors.primaryBlue,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GlassButton(
                onPressed: _isUploading ? null : _startUpload,
                height: 52,
                borderRadius: 14,
                isLoading: _isUploading,
                disabled: _isUploading,
                child: Text(
                  _isUploading ? 'UPLOADING...' : 'UPLOAD ASSIGNMENT',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              if (_isLoading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(
                        GlassColors.primaryBlue,
                      ),
                    ),
                  ),
                )
              else if (_loadError != null)
                _buildErrorCard()
              else if (_assignments.isEmpty)
                _buildEmptyState()
              else
                ..._assignments.map(_buildCard),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorCard() {
    return GlassContainer(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      borderRadius: 16,
      blurStrength: 15,
      opacity: 0.7,
      borderOpacity: 0.4,
      child: Column(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 44,
            color: GlassColors.warning,
          ),
          const SizedBox(height: 12),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: GlassColors.headingOf(context),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: 180,
            child: GlassOutlinedButton(
              onPressed: () => _fetchMine(isRefresh: true),
              height: 44,
              borderRadius: 12,
              child: const Text('Retry'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return GlassContainer(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      borderRadius: 16,
      blurStrength: 15,
      opacity: 0.6,
      borderOpacity: 0.3,
      child: Column(
        children: [
          Icon(
            Icons.upload_file_rounded,
            size: 48,
            color: GlassColors.disabledOf(context),
          ),
          SizedBox(height: 16),
          Text(
            'No assignments uploaded yet',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: GlassColors.headingOf(context),
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Upload a PDF or a video to share it with your class. Students only '
            'see the assignments for their own course, division and batch.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: GlassColors.secondaryTextOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(AssignmentRecord assignment) {
    final isDeleting = _deletingId == assignment.id;
    final isEditing = _editingId == assignment.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassContainer(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        borderRadius: 16,
        blurStrength: 15,
        opacity: 0.7,
        borderOpacity: 0.4,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    assignment.title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: GlassColors.headingOf(context),
                    ),
                  ),
                ),
                if (assignment.hasAttachment)
                  IconButton(
                    onPressed: isEditing ? null : () => _edit(assignment),
                    tooltip: 'Edit assignment',
                    visualDensity: VisualDensity.compact,
                    icon: isEditing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.edit_outlined, size: 20),
                  ),
                if (assignment.hasAttachment)
                  Icon(
                    // Same rule as the student screen: the file's extension
                    // decides whether this is a document or a video.
                    (assignment.originalName ?? '').toLowerCase().endsWith(
                          '.pdf',
                        )
                        ? Icons.picture_as_pdf_rounded
                        : Icons.videocam_rounded,
                    size: 20,
                    color: GlassColors.primaryBlue,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${assignment.subject} • Year ${assignment.year} • '
              'Division ${assignment.division} • ${assignment.batchLabel}',
              style: TextStyle(
                fontSize: 13,
                color: GlassColors.secondaryTextOf(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Due ${assignment.dueDate}'
              '${assignment.originalName != null ? ' • ${assignment.originalName}' : ''}',
              style: TextStyle(
                fontSize: 13,
                color: GlassColors.secondaryTextOf(context),
              ),
            ),
            if (assignment.description != null &&
                assignment.description!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                assignment.description!,
                style: TextStyle(
                  fontSize: 13,
                  color: GlassColors.headingOf(context),
                ),
              ),
            ],
            const SizedBox(height: 12),
            // Only a real upload can be removed. A text-only row is the subject
            // placeholder the backend refuses to delete (400), so the button is
            // not offered for it - it is replaced by uploading that subject.
            if (assignment.hasAttachment)
              SizedBox(
                width: 140,
                child: GlassOutlinedButton(
                  onPressed: isDeleting ? null : () => _delete(assignment),
                  height: 40,
                  borderRadius: 12,
                  borderColor: isDeleting
                      ? GlassColors.disabledOf(context)
                      : GlassColors.error,
                  textColor: isDeleting
                      ? GlassColors.disabledOf(context)
                      : GlassColors.error,
                  child: isDeleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Remove', style: TextStyle(fontSize: 13)),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: GlassColors.surfaceOf(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: GlassColors.borderOf(context)),
                ),
                child: Text(
                  'Placeholder - upload a file to replace it',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: GlassColors.secondaryTextOf(context),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _UploadPayload {
  const _UploadPayload({
    required this.title,
    required this.subject,
    required this.instructions,
    required this.dueDate,
    required this.year,
    required this.division,
    required this.batch,
    required this.files,
  });

  final String title;
  final String subject;
  final String instructions;
  final String dueDate;
  final int year;
  final String division;
  final String batch;
  final List<PickedAssignmentFile> files;
}

/// The upload form. Returns the filled-in payload, or null when cancelled.
class _AssignmentUploadSheet extends StatefulWidget {
  const _AssignmentUploadSheet({required this.pickFiles});

  final AssignmentFilesPicker pickFiles;

  @override
  State<_AssignmentUploadSheet> createState() => _AssignmentUploadSheetState();
}

class _AssignmentUploadSheetState extends State<_AssignmentUploadSheet> {
  final _titleController = TextEditingController();
  final _instructionsController = TextEditingController();

  static const List<String> _batches = ['', 'D-1', 'D-2', 'D-3'];
  static const List<int> _years = [1, 2, 3, 4];

  final String _division = 'D';
  String? _subject;
  String _batch = '';
  int _year = 1;
  DateTime _dueDate = DateTime.now().add(const Duration(days: 7));
  List<PickedAssignmentFile> _files = const [];
  String? _error;

  @override
  void dispose() {
    _titleController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  Future<void> _pickFiles() async {
    try {
      final picked = await widget.pickFiles();
      if (!mounted || picked.isEmpty) return;
      setState(() {
        _files = picked;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not read that file. Please try again.');
    }
  }

  /// "Choose PDFs or videos", "lecture.mp4 (8 MB)", "3 files (12 MB)".
  String get _fileLabel {
    if (_files.isEmpty) return 'CHOOSE PDFS OR VIDEOS';
    if (_files.length == 1) {
      final file = _files.single;
      return '${file.name} (${(file.sizeBytes / 1024).toStringAsFixed(0)} KB)';
    }
    final totalKb =
        _files.fold<int>(0, (sum, file) => sum + file.sizeBytes) / 1024;
    return '${_files.length} FILES (${totalKb.toStringAsFixed(0)} KB)';
  }

  Future<void> _pickDate() async {
    // A due date is a fact about the work, not about when it is typed in: a
    // teacher back-filling last week's assignment must be able to record the
    // date it was actually due, so the picker opens at the start of 2000
    // instead of at today. `initialDate` still defaults to a point inside the
    // range, which the picker requires.
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() => _dueDate = picked);
  }

  String get _dueDateIso =>
      '${_dueDate.year.toString().padLeft(4, '0')}-'
      '${_dueDate.month.toString().padLeft(2, '0')}-'
      '${_dueDate.day.toString().padLeft(2, '0')}';

  void _submit() {
    final title = _titleController.text.trim();
    final subject = _subject;

    if (title.isEmpty) {
      setState(() => _error = 'Please enter an assignment title.');
      return;
    }
    if (subject == null) {
      setState(() => _error = 'Please choose the subject.');
      return;
    }
    if (_files.isEmpty) {
      setState(() => _error = 'Please choose a PDF or video file to upload.');
      return;
    }

    Navigator.pop(
      context,
      _UploadPayload(
        title: title,
        subject: subject,
        instructions: _instructionsController.text.trim(),
        dueDate: _dueDateIso,
        year: _year,
        division: _division,
        batch: _batch,
        files: _files,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Upload Assignment',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: GlassColors.headingOf(context),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(labelText: 'Assignment title'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _subject,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Subject'),
              hint: const Text('Choose the subject'),
              items: kAssignmentSubjects
                  .map(
                    (subject) => DropdownMenuItem<String>(
                      value: subject,
                      child: Text(subject, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() {
                _subject = value;
                _error = null;
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _instructionsController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Instructions (optional)',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _year,
                    decoration: const InputDecoration(labelText: 'Year'),
                    items: _years
                        .map(
                          (year) => DropdownMenuItem<int>(
                            value: year,
                            child: Text('Year $year'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setState(() => _year = value ?? _year),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _batch,
                    decoration: const InputDecoration(labelText: 'Batch'),
                    items: _batches
                        .map(
                          (batch) => DropdownMenuItem<String>(
                            value: batch,
                            child: Text(
                              batch.isEmpty ? 'Whole division' : batch,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _batch = value ?? ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: TextEditingController(text: _division),
                    readOnly: true,
                    decoration: const InputDecoration(labelText: 'Division'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassOutlinedButton(
                    onPressed: _pickDate,
                    height: 56,
                    borderRadius: 14,
                    child: Text(
                      'Due $_dueDateIso',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GlassOutlinedButton(
              onPressed: _pickFiles,
              height: 52,
              borderRadius: 14,
              child: Text(
                _fileLabel,
                style: const TextStyle(fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_files.length > 1) ...[
              const SizedBox(height: 8),
              for (final file in _files)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Icon(
                        assignmentContentType(file.name).startsWith('video/')
                            ? Icons.play_circle_outline_rounded
                            : Icons.picture_as_pdf_outlined,
                        size: 14,
                        color: GlassColors.primaryBlue,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: GlassColors.secondaryTextOf(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(fontSize: 13, color: GlassColors.error),
              ),
            ],
            const SizedBox(height: 16),
            GlassButton(
              onPressed: _submit,
              height: 50,
              borderRadius: 14,
              child: const Text(
                'UPLOAD',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The three editable fields, returned by the edit sheet.
class _EditPayload {
  const _EditPayload({
    required this.title,
    required this.description,
    required this.dueDate,
  });

  final String title;
  final String description;
  final String dueDate;
}

/// Edit form for one uploaded assignment. Returns the new values, or null when
/// cancelled.
///
/// Everything is pre-filled from the assignment. The subject, year, division,
/// batch and files are shown read-only: they decide who can see the assignment,
/// and the backend deliberately does not accept them on PATCH.
class _AssignmentEditSheet extends StatefulWidget {
  const _AssignmentEditSheet({required this.assignment});

  final AssignmentRecord assignment;

  @override
  State<_AssignmentEditSheet> createState() => _AssignmentEditSheetState();
}

class _AssignmentEditSheetState extends State<_AssignmentEditSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _instructionsController;
  late DateTime _dueDate;
  String? _error;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.assignment.title);
    _instructionsController = TextEditingController(
      text: widget.assignment.description ?? '',
    );
    final parsed = DateTime.tryParse(widget.assignment.dueDate);
    _dueDate = parsed == null
        ? DateTime.now()
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  DateTime get _lastAllowedDate {
    final now = DateTime.now();
    return DateTime(now.year + 1, now.month, now.day);
  }

  Future<void> _pickDate() async {
    // Same range as the upload form: historical dates are the point of editing
    // a due date, and the picker asserts if `initialDate` falls outside it.
    final last = _lastAllowedDate;
    var initial = _dueDate;
    if (initial.isBefore(DateTime(2000))) initial = DateTime(2000);
    if (initial.isAfter(last)) initial = last;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    setState(() => _dueDate = picked);
  }

  String get _dueDateIso =>
      '${_dueDate.year.toString().padLeft(4, '0')}-'
      '${_dueDate.month.toString().padLeft(2, '0')}-'
      '${_dueDate.day.toString().padLeft(2, '0')}';

  void _submit() {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Please enter an assignment title.');
      return;
    }

    Navigator.pop(
      context,
      _EditPayload(
        title: title,
        description: _instructionsController.text.trim(),
        dueDate: _dueDateIso,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assignment = widget.assignment;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Edit Assignment',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: GlassColors.headingOf(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${assignment.subject} • Year ${assignment.year} • '
              'Division ${assignment.division} • ${assignment.batchLabel}',
              style: TextStyle(
                fontSize: 12,
                color: GlassColors.secondaryTextOf(context),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _titleController,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Assignment title'),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _instructionsController,
              maxLines: 4,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'Instructions (optional)',
              ),
            ),
            const SizedBox(height: 4),
            GlassOutlinedButton(
              onPressed: _pickDate,
              height: 56,
              borderRadius: 14,
              child: Text(
                'Due $_dueDateIso',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(fontSize: 13, color: GlassColors.error),
              ),
            ],
            const SizedBox(height: 16),
            GlassButton(
              onPressed: _submit,
              height: 50,
              borderRadius: 14,
              child: const Text(
                'SAVE CHANGES',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
