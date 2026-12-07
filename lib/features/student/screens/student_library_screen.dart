import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/library_loan_notification_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/teacher_schedule_notification_service.dart';
import '../../auth/models/user_model.dart';
import '../widgets/skbp_preview_dialog.dart';

class StudentLibraryScreen extends StatefulWidget {
  final int initialTab;

  const StudentLibraryScreen({super.key, this.initialTab = 0});

  @override
  State<StudentLibraryScreen> createState() => _StudentLibraryScreenState();
}

class _StudentLibraryScreenState extends State<StudentLibraryScreen>
    with SingleTickerProviderStateMixin {
  static const Color _amberPrimary = Color(0xFFB45309);
  static const Color _amberDark = Color(0xFF92400E);
  static const Color _amberSoft = Color(0xFFFFFBEB);
  static const Color _amberBorder = Color(0xFFFDE68A);

  late TabController _tabController;
  UserModel? _user;

  // Tab 0: OPAC
  final _bookSearchCtrl = TextEditingController();
  bool _loadingBooks = true;
  String? _booksError;
  List<Map<String, dynamic>> _books = [];
  int _totalBooks = 0;
  List<Map<String, dynamic>> _categories = [];
  int? _selectedCategoryId;
  String _availabilityFilter = 'all';

  // Tab 1: Dipinjam
  bool _loadingActive = true;
  bool _isSyncingReminder = false;
  List<Map<String, dynamic>> _activeLoans = [];
  LibraryReminderState _reminderState = const LibraryReminderState();

  // Tab 2: Riwayat
  bool _loadingHistory = true;
  String _historyStatus = 'returned';
  List<Map<String, dynamic>> _historyLoans = [];

  // Tab 3: Bebas Perpustakaan (SKBP)
  bool _loadingClearance = true;
  Map<String, dynamic>? _clearanceData;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this, initialIndex: widget.initialTab.clamp(0, 3));
    _initAndFetch();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _bookSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndFetch() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      _user = UserModel.fromJson(userData);
    }
    final rem = await LibraryLoanNotificationService.loadState();
    if (mounted) setState(() => _reminderState = rem);
    await _refreshAll();
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _fetchCategories(),
      _fetchBooks(),
      _fetchActiveLoans(),
      _fetchHistoryLoans(),
      _fetchClearance(),
    ]);
  }

  Future<void> _fetchCategories() async {
    try {
      final res = await ApiService.get(ApiEndpoints.libraryCategories);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && mounted) {
          setState(() => _categories = decoded.whereType<Map<String, dynamic>>().toList());
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchBooks() async {
    if (mounted) {
      setState(() {
        _loadingBooks = true;
        _booksError = null;
      });
    }
    try {
      final res = await ApiService.get(
        ApiEndpoints.libraryBooks(
          search: _bookSearchCtrl.text,
          categoryId: _selectedCategoryId,
          type: _availabilityFilter == 'digital' ? 'digital' : null,
          availability: _availabilityFilter == 'available' ? 'available' : null,
          limit: 40,
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded is Map<String, dynamic> && decoded['data'] is List)
            ? (decoded['data'] as List).whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        final total = (decoded is Map<String, dynamic>)
            ? int.tryParse('${decoded['total'] ?? list.length}') ?? list.length
            : list.length;
        if (mounted) {
          setState(() {
            _books = list;
            _totalBooks = total;
          });
        }
      } else {
        if (mounted) setState(() => _booksError = 'Gagal memuat katalog buku (Status: ${res.statusCode}).');
      }
    } catch (e) {
      if (mounted) setState(() => _booksError = 'Tidak dapat terhubung ke server perpustakaan ($e).');
    } finally {
      if (mounted) setState(() => _loadingBooks = false);
    }
  }

  Future<void> _fetchActiveLoans() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingActive = false);
      return;
    }
    if (mounted) setState(() => _loadingActive = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.libraryLoans(
          status: 'active',
          studentId: _user!.id,
          borrowerIdentifier: _user!.nisn ?? _user!.nis,
          limit: 40,
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded is Map<String, dynamic> && decoded['data'] is List)
            ? (decoded['data'] as List).whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        if (mounted) setState(() => _activeLoans = list);
        final updatedRem = await LibraryLoanNotificationService.syncWithLoans(list);
        if (mounted) setState(() => _reminderState = updatedRem);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingActive = false);
    }
  }

  Future<void> _fetchHistoryLoans() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingHistory = false);
      return;
    }
    if (mounted) setState(() => _loadingHistory = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.libraryLoans(
          status: _historyStatus,
          studentId: _user!.id,
          borrowerIdentifier: _user!.nisn ?? _user!.nis,
          limit: 50,
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded is Map<String, dynamic> && decoded['data'] is List)
            ? (decoded['data'] as List).whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        if (mounted) setState(() => _historyLoans = list);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _fetchClearance() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingClearance = false);
      return;
    }
    if (mounted) setState(() => _loadingClearance = true);
    try {
      final res = await ApiService.get(ApiEndpoints.libraryStudentClearance(_user!.id));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() => _clearanceData = decoded);
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingClearance = false);
    }
  }

  String _formatDateId(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final parts = iso.split('T').first.split('-');
    if (parts.length != 3) return iso;
    const months = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    final m = int.tryParse(parts[1]) ?? 0;
    return '${parts[2]} ${(m >= 1 && m <= 12) ? months[m] : parts[1]} ${parts[0]}';
  }

  String _formatRp(dynamic val) {
    final n = double.tryParse('${val ?? 0}')?.round() ?? 0;
    final str = n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return 'Rp $str';
  }

  Future<void> _showBookDetailDialog(Map<String, dynamic> initialBook) async {
    final bookId = int.tryParse('${initialBook['id']}');
    Map<String, dynamic> detail = Map<String, dynamic>.from(initialBook);
    bool fetching = bookId != null;

    await showDialog(
      context: context,
      builder: (ctx) {
        bool started = false;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!started && bookId != null) {
              started = true;
              ApiService.get(ApiEndpoints.libraryBookDetail(bookId)).then((res) {
                if (res.statusCode == 200) {
                  final parsed = jsonDecode(res.body);
                  if (parsed is Map<String, dynamic> && ctx.mounted) {
                    setModalState(() {
                      detail = parsed;
                      fetching = false;
                    });
                  }
                } else if (ctx.mounted) {
                  setModalState(() => fetching = false);
                }
              }).catchError((_) {
                if (ctx.mounted) setModalState(() => fetching = false);
              });
            }

            final coverUrl = ApiEndpoints.resolveMediaUrl(detail['cover_image']?.toString());
            final avail = int.tryParse('${detail['available_stock'] ?? 0}') ?? 0;
            final total = int.tryParse('${detail['total_stock'] ?? 0}') ?? 0;
            final copies = (detail['copies'] is List)
                ? (detail['copies'] as List).whereType<Map<String, dynamic>>().toList()
                : <Map<String, dynamic>>[];

            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 480, maxHeight: MediaQuery.of(ctx).size.height * 0.84),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      color: _amberPrimary,
                      child: Row(
                        children: [
                          const Icon(Icons.menu_book_rounded, color: Colors.white, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Detail Koleksi Buku',
                              style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                          ),
                          IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20)),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    width: 76,
                                    height: 108,
                                    color: _amberSoft,
                                    child: coverUrl.isNotEmpty
                                        ? Image.network(coverUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.auto_stories_rounded, color: _amberPrimary))
                                        : const Icon(Icons.auto_stories_rounded, color: _amberPrimary, size: 32),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _badge(
                                        avail > 0 ? 'Tersedia ($avail/$total)' : 'Habis (0/$total)',
                                        avail > 0 ? const Color(0xFF047857) : AppColors.danger,
                                        avail > 0 ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(detail['title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5)),
                                      const SizedBox(height: 4),
                                      Text('Pengarang: ${detail['author'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            _kv('Nomor Panggil', detail['call_number']?.toString() ?? '-'),
                            _kv('ISBN', detail['isbn']?.toString() ?? '-'),
                            _kv('Kategori', detail['category_name']?.toString() ?? '-'),
                            _kv('Lokasi Rak', detail['shelf_name']?.toString() ?? '-'),
                            _kv('Penerbit / Tahun', '${detail['publisher'] ?? '-'} (${detail['publish_year'] ?? '-'})'),
                            if ((detail['description']?.toString() ?? '').isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text('Sinopsis', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5)),
                              const SizedBox(height: 4),
                              Text(detail['description'].toString(), style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4)),
                            ],
                            const SizedBox(height: 12),
                            Text('Eksemplar Fisik', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5)),
                            const SizedBox(height: 6),
                            if (fetching)
                              const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                            else if (copies.isEmpty)
                              Text('Tidak ada data barcode eksemplar.', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary))
                            else
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: copies.take(12).map((c) {
                                  final isAvail = (c['status']?.toString() ?? '').toLowerCase() == 'tersedia';
                                  return _badge(
                                    '${c['barcode']} • ${isAvail ? 'Tersedia' : 'Dipinjam'}',
                                    isAvail ? const Color(0xFF047857) : _amberPrimary,
                                    isAvail ? const Color(0xFFECFDF5) : _amberSoft,
                                  );
                                }).toList(),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 108, child: Text(k, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary))),
            const Text(': ', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
            Expanded(child: Text(v, style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600))),
          ],
        ),
      );

  Widget _badge(String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: GoogleFonts.plusJakartaSans(color: fg, fontSize: 10.5, fontWeight: FontWeight.bold)),
      );

  Widget _buildOpacTab() {
    return RefreshIndicator(
      onRefresh: _fetchBooks,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _bookSearchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _fetchBooks(),
            decoration: InputDecoration(
              hintText: 'Cari judul buku, pengarang, ISBN...',
              hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
              prefixIcon: const Icon(Icons.search_rounded, color: _amberPrimary, size: 20),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded, color: _amberPrimary), onPressed: _fetchBooks),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
            ),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<int?>(
            key: ValueKey('stud_cat_$_selectedCategoryId'),
            initialValue: _selectedCategoryId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Kategori Buku (DDC)',
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Semua Kategori', style: TextStyle(fontSize: 13))),
              ..._categories.map((c) => DropdownMenuItem<int?>(
                    value: int.tryParse('${c['id']}'),
                    child: Text('[${c['code'] ?? ''}] ${c['name'] ?? '-'}', style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis),
                  )),
            ],
            onChanged: (v) {
              setState(() => _selectedCategoryId = v);
              _fetchBooks();
            },
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip('Semua', _availabilityFilter == 'all', () {
                  setState(() => _availabilityFilter = 'all');
                  _fetchBooks();
                }),
                const SizedBox(width: 8),
                _chip('Tersedia di Rak', _availabilityFilter == 'available', () {
                  setState(() => _availabilityFilter = 'available');
                  _fetchBooks();
                }),
                const SizedBox(width: 8),
                _chip('E-Book Digital', _availabilityFilter == 'digital', () {
                  setState(() => _availabilityFilter = 'digital');
                  _fetchBooks();
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text('Menampilkan ${_books.length} dari $_totalBooks koleksi', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          if (_loadingBooks)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: _amberPrimary)))
          else if (_booksError != null)
            Text(_booksError!, style: const TextStyle(color: AppColors.danger))
          else if (_books.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Koleksi buku tidak ditemukan.')))
          else
            ..._books.map((book) {
              final coverUrl = ApiEndpoints.resolveMediaUrl(book['cover_image']?.toString());
              final avail = int.tryParse('${book['available_stock'] ?? 0}') ?? 0;
              final total = int.tryParse('${book['total_stock'] ?? 0}') ?? 0;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: InkWell(
                  onTap: () => _showBookDetailDialog(book),
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 58,
                            height: 82,
                            color: _amberSoft,
                            child: coverUrl.isNotEmpty
                                ? Image.network(coverUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.auto_stories_rounded, color: _amberPrimary))
                                : const Icon(Icons.auto_stories_rounded, color: _amberPrimary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _badge(
                                avail > 0 ? 'Tersedia ($avail/$total)' : 'Habis (0/$total)',
                                avail > 0 ? const Color(0xFF047857) : AppColors.danger,
                                avail > 0 ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                              ),
                              const SizedBox(height: 5),
                              Text(book['title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5), maxLines: 2, overflow: TextOverflow.ellipsis),
                              Text(book['author']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 4),
                              Text(book['shelf_name']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: _amberDark), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _toggleLibraryReminder(bool nextVal) async {
    setState(() => _isSyncingReminder = true);
    try {
      if (nextVal) {
        final ok = await TeacherScheduleNotificationService.requestPermission();
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: AppColors.danger,
              content: Text('Izin notifikasi belum diaktifkan di Pengaturan HP.'),
            ),
          );
          return;
        }
      }
      await LibraryLoanNotificationService.savePreferences(enabled: nextVal);
      final updated = await LibraryLoanNotificationService.syncWithLoans(
        _activeLoans,
        requestPermissionIfNeeded: nextVal,
      );
      if (!mounted) return;
      setState(() => _reminderState = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: nextVal ? AppColors.success : AppColors.textSecondary,
          content: Text(
            nextVal
                ? 'Pengingat jatuh tempo buku aktif (${updated.scheduledCount} alarm terjadwal).'
                : 'Pengingat jatuh tempo buku dinonaktifkan.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSyncingReminder = false);
    }
  }

  Future<void> _toggleLibraryTiming({bool? h1, bool? dueDay}) async {
    setState(() => _isSyncingReminder = true);
    try {
      await LibraryLoanNotificationService.savePreferences(
        remindH1: h1,
        remindDueDay: dueDay,
      );
      final updated = await LibraryLoanNotificationService.syncWithLoans(_activeLoans);
      if (mounted) setState(() => _reminderState = updated);
    } finally {
      if (mounted) setState(() => _isSyncingReminder = false);
    }
  }

  Future<void> _testLibraryNotification() async {
    final sample = _activeLoans.isNotEmpty ? _activeLoans.first : null;
    final ok = await LibraryLoanNotificationService.sendTestNotification(
      sampleBookTitle: sample?['book_title']?.toString(),
      sampleDueDate: sample?['due_date']?.toString(),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: ok ? AppColors.success : AppColors.danger,
        content: Text(
          ok
              ? 'Notifikasi uji coba perpustakaan dikirim! Cek bilah notifikasi HP Anda.'
              : 'Gagal mengirim notifikasi. Pastikan izin notifikasi HP aktif.',
        ),
      ),
    );
  }

  Widget _buildLibraryReminderCard() {
    if (kIsWeb) return const SizedBox.shrink();
    final enabled = _reminderState.enabled;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: enabled ? _amberPrimary.withValues(alpha: 0.35) : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: (enabled ? _amberPrimary : AppColors.textMuted).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  enabled ? Icons.notifications_active_rounded : Icons.notifications_off_outlined,
                  size: 18,
                  color: enabled ? _amberPrimary : AppColors.textMuted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pengingat Jatuh Tempo Buku',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      enabled
                          ? '${_reminderState.scheduledCount} alarm aktif untuk ${_reminderState.trackedLoanCount} buku'
                          : 'Nonaktif • Aktifkan agar terhindar dari denda',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (_isSyncingReminder)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _amberPrimary))
              else
                Switch(
                  value: enabled,
                  activeThumbColor: _amberPrimary,
                  onChanged: _toggleLibraryReminder,
                ),
            ],
          ),
          if (enabled) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                FilterChip(
                  label: const Text('H-1 (08:00)'),
                  selected: _reminderState.remindH1,
                  selectedColor: _amberSoft,
                  checkmarkColor: _amberPrimary,
                  labelStyle: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _reminderState.remindH1 ? _amberDark : AppColors.textSecondary,
                  ),
                  side: BorderSide(color: _reminderState.remindH1 ? _amberPrimary : AppColors.border),
                  onSelected: (v) => _toggleLibraryTiming(h1: v),
                ),
                const SizedBox(width: 6),
                FilterChip(
                  label: const Text('Hari-H (07:30)'),
                  selected: _reminderState.remindDueDay,
                  selectedColor: _amberSoft,
                  checkmarkColor: _amberPrimary,
                  labelStyle: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _reminderState.remindDueDay ? _amberDark : AppColors.textSecondary,
                  ),
                  side: BorderSide(color: _reminderState.remindDueDay ? _amberPrimary : AppColors.border),
                  onSelected: (v) => _toggleLibraryTiming(dueDay: v),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _testLibraryNotification,
                  style: TextButton.styleFrom(
                    foregroundColor: _amberPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.send_rounded, size: 13),
                  label: const Text('Tes', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveLoansTab() {
    return RefreshIndicator(
      onRefresh: _fetchActiveLoans,
      child: _loadingActive
          ? const Center(child: CircularProgressIndicator(color: _amberPrimary))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildLibraryReminderCard(),
                if (_activeLoans.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                    child: Column(
                      children: [
                        const Icon(Icons.menu_book_outlined, size: 40, color: _amberPrimary),
                        const SizedBox(height: 10),
                        Text('Tidak Ada Buku Sedang Dipinjam', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5)),
                        const SizedBox(height: 4),
                        Text('Kunjungi tab Cari Buku (OPAC) untuk melihat koleksi perpustakaan sekolah.', textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary)),
                      ],
                    ),
                  )
                else
                  ..._activeLoans.map(_buildLoanCard),
              ],
            ),
    );
  }

  Widget _buildHistoryTab() {
    return RefreshIndicator(
      onRefresh: _fetchHistoryLoans,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              _chip('Dikembalikan', _historyStatus == 'returned', () {
                setState(() => _historyStatus = 'returned');
                _fetchHistoryLoans();
              }),
              const SizedBox(width: 8),
              _chip('Semua Transaksi', _historyStatus == 'all', () {
                setState(() => _historyStatus = 'all');
                _fetchHistoryLoans();
              }),
            ],
          ),
          const SizedBox(height: 12),
          if (_loadingHistory)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: _amberPrimary)))
          else if (_historyLoans.isEmpty)
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
              child: Text('Belum ada riwayat peminjaman buku.', textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary)),
            )
          else
            ..._historyLoans.map(_buildLoanCard),
        ],
      ),
    );
  }

  Widget _buildLoanCard(Map<String, dynamic> loan) {
    final st = (loan['status']?.toString() ?? 'dipinjam').toLowerCase();
    final isLate = st == 'terlambat';
    final isReturned = st == 'kembali';
    final fine = double.tryParse('${loan['fine_amount'] ?? 0}') ?? 0;

    final badgeColor = isReturned
        ? const Color(0xFF047857)
        : isLate
            ? AppColors.danger
            : _amberPrimary;
    final badgeBg = isReturned
        ? const Color(0xFFECFDF5)
        : isLate
            ? const Color(0xFFFEF2F2)
            : _amberSoft;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isLate ? AppColors.danger.withValues(alpha: 0.4) : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(loan['loan_code']?.toString() ?? '-', style: GoogleFonts.jetBrainsMono(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
              _badge(isReturned ? 'Dikembalikan' : isLate ? 'Terlambat' : 'Dipinjam', badgeColor, badgeBg),
            ],
          ),
          const SizedBox(height: 6),
          Text(loan['book_title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
          const SizedBox(height: 3),
          Text('Barcode: ${loan['barcode'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
          Text(
            isReturned
                ? 'Pinjam: ${_formatDateId(loan['loan_date']?.toString())} • Kembali: ${_formatDateId(loan['return_date']?.toString())}'
                : 'Pinjam: ${_formatDateId(loan['loan_date']?.toString())} • Tempo: ${_formatDateId(loan['due_date']?.toString())}',
            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
          ),
          if (fine > 0) ...[
            const SizedBox(height: 4),
            Text('Denda: ${_formatRp(fine)} (${loan['fine_status'] ?? 'belum lunas'})', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.danger)),
          ],
        ],
      ),
    );
  }

  void _showSkbpPreviewDialog() {
    if (_clearanceData == null || _clearanceData!['is_clear'] != true) return;
    showDialog(
      context: context,
      builder: (_) => SkbpPreviewDialog(clearanceData: _clearanceData!),
    );
  }

  Widget _buildClearanceTab() {
    final isClear = _clearanceData?['is_clear'] == true;
    final cert = _clearanceData?['certificate_data'] as Map<String, dynamic>?;
    final activeLoans = (_clearanceData?['active_loans'] is List)
        ? (_clearanceData!['active_loans'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    final unpaidFines = (_clearanceData?['unpaid_fines'] is List)
        ? (_clearanceData!['unpaid_fines'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];

    return RefreshIndicator(
      onRefresh: _fetchClearance,
      child: _loadingClearance
          ? const Center(child: CircularProgressIndicator(color: _amberPrimary))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: isClear ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: isClear ? const Color(0xFFA7F3D0) : const Color(0xFFFECACA)),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        isClear ? Icons.verified_rounded : Icons.warning_amber_rounded,
                        color: isClear ? const Color(0xFF047857) : AppColors.danger,
                        size: 46,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isClear ? 'BEBAS PERPUSTAKAAN' : 'BELUM BEBAS PUSTAKA',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                          color: isClear ? const Color(0xFF047857) : AppColors.danger,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isClear
                            ? (cert?['status_statement']?.toString() ?? 'Siswa tidak memiliki tanggungan buku atau denda perpustakaan.')
                            : 'Masih terdapat buku pinjaman aktif atau denda yang belum diselesaikan di perpustakaan.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textPrimary, height: 1.4),
                      ),
                      if (isClear && cert != null) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF059669),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _showSkbpPreviewDialog,
                            icon: const Icon(Icons.picture_as_pdf_rounded, size: 19),
                            label: Text(
                              'Lihat & Unduh Suket Bebas Perpus (PDF)',
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.8),
                            ),
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.danger),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Selesaikan tanggungan buku/denda untuk membuka SKBP',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.danger),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (isClear && cert != null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Informasi Surat Keterangan Bebas Pustaka (SKBP)', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
                        const Divider(height: 16, color: AppColors.border),
                        _kv('Nomor Surat', cert['letter_number']?.toString() ?? '-'),
                        _kv('Tanggal Terbit', cert['issue_date']?.toString() ?? '-'),
                        _kv('Kepala Pustaka', cert['head_librarian']?.toString() ?? '-'),
                        _kv('Kepala Sekolah', cert['headmaster_name']?.toString() ?? '-'),
                      ],
                    ),
                  )
                else ...[
                  if (activeLoans.isNotEmpty) ...[
                    Text('Buku yang Harus Dikembalikan (${activeLoans.length})', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                    const SizedBox(height: 8),
                    ...activeLoans.map((l) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _amberBorder)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l['book_title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
                              Text('Barcode: ${l['barcode'] ?? '-'} • Jatuh Tempo: ${_formatDateId(l['due_date']?.toString())}', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
                            ],
                          ),
                        )),
                  ],
                  if (unpaidFines.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text('Denda Belum Lunas (${unpaidFines.length})', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                    const SizedBox(height: 8),
                    ...unpaidFines.map((f) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.danger.withValues(alpha: 0.35))),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(child: Text(f['book_title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600, fontSize: 13))),
                              Text(_formatRp(f['fine_amount']), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: AppColors.danger)),
                            ],
                          ),
                        )),
                  ],
                ],
              ],
            ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: selected ? Colors.white : AppColors.textPrimary)),
      selected: selected,
      selectedColor: _amberPrimary,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? _amberPrimary : AppColors.border),
      onSelected: (_) => onTap(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: _amberPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pustaloka • Portal Siswa', style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            Text('OPAC, Peminjaman, Riwayat & Bebas Pustaka', style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.88), fontSize: 11)),
          ],
        ),
        actions: [
          IconButton(onPressed: _refreshAll, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: _amberBorder,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.72),
          labelStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
          tabs: [
            const Tab(text: 'Cari Buku'),
            Tab(text: 'Dipinjam (${_activeLoans.length})'),
            const Tab(text: 'Riwayat'),
            const Tab(text: 'Bebas Pustaka'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOpacTab(),
          _buildActiveLoansTab(),
          _buildHistoryTab(),
          _buildClearanceTab(),
        ],
      ),
    );
  }
}
