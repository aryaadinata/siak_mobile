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

class TeacherLibraryManageScreen extends StatefulWidget {
  final int initialTab;

  const TeacherLibraryManageScreen({super.key, this.initialTab = 0});

  @override
  State<TeacherLibraryManageScreen> createState() => _TeacherLibraryManageScreenState();
}

class _TeacherLibraryManageScreenState extends State<TeacherLibraryManageScreen>
    with SingleTickerProviderStateMixin {
  static const Color _amberPrimary = Color(0xFFB45309);
  static const Color _amberDark = Color(0xFF92400E);
  static const Color _amberSoft = Color(0xFFFFFBEB);
  static const Color _amberBorder = Color(0xFFFDE68A);

  late TabController _tabController;
  UserModel? _user;

  // Tab 1: Cari Buku (OPAC)
  final TextEditingController _bookSearchCtrl = TextEditingController();
  bool _isLoadingBooks = true;
  String? _booksError;
  List<Map<String, dynamic>> _books = [];
  int _totalBooks = 0;
  List<Map<String, dynamic>> _categories = [];
  int? _selectedCategoryId;
  String _availabilityFilter = 'all'; // 'all', 'available', 'digital'

  // Tab 2: Buku Bahan Ajar Saya (Sedang Dipinjam)
  final TextEditingController _activeSearchCtrl = TextEditingController();
  bool _isLoadingActive = true;
  bool _isSyncingReminder = false;
  String? _activeError;
  List<Map<String, dynamic>> _activeLoans = [];
  LibraryReminderState _reminderState = const LibraryReminderState();

  // Tab 3: Riwayat Pinjaman
  final TextEditingController _historySearchCtrl = TextEditingController();
  bool _isLoadingHistory = true;
  String? _historyError;
  String _historyStatus = 'returned'; // 'returned', 'all'
  List<Map<String, dynamic>> _historyLoans = [];

  @override
  void initState() {
    super.initState();
    final safeInitial = widget.initialTab.clamp(0, 2);
    _tabController = TabController(length: 3, vsync: this, initialIndex: safeInitial);
    _initData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _bookSearchCtrl.dispose();
    _activeSearchCtrl.dispose();
    _historySearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final userData = await StorageService.getUser();
    if (userData != null && mounted) {
      setState(() => _user = UserModel.fromJson(userData));
    }
    final rem = await LibraryLoanNotificationService.loadState();
    if (mounted) setState(() => _reminderState = rem);
    await Future.wait([
      _fetchCategories(),
      _fetchBooks(),
      _fetchActiveLoans(),
      _fetchHistoryLoans(),
    ]);
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _fetchCategories(),
      _fetchBooks(),
      _fetchActiveLoans(),
      _fetchHistoryLoans(),
    ]);
  }

  Future<void> _fetchCategories() async {
    try {
      final res = await ApiService.get(ApiEndpoints.libraryCategories);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && mounted) {
          setState(() {
            _categories = decoded
                .whereType<Map<String, dynamic>>()
                .toList();
          });
        }
      }
    } catch (_) {
      // Kategori opsional; katalog tetap dapat dimuat
    }
  }

  Future<void> _fetchBooks() async {
    if (mounted) {
      setState(() {
        _isLoadingBooks = true;
        _booksError = null;
      });
    }
    try {
      final isDigitalFilter = _availabilityFilter == 'digital';
      final url = ApiEndpoints.libraryBooks(
        search: _bookSearchCtrl.text,
        categoryId: _selectedCategoryId,
        type: isDigitalFilter ? 'digital' : null,
        availability: _availabilityFilter == 'available' ? 'available' : null,
        limit: 40,
      );
      final res = await ApiService.get(url);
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
        if (mounted) {
          setState(() => _booksError = 'Gagal memuat katalog buku (Status: ${res.statusCode}).');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _booksError = 'Tidak dapat terhubung ke server perpustakaan ($e).');
      }
    } finally {
      if (mounted) setState(() => _isLoadingBooks = false);
    }
  }

  Future<void> _fetchActiveLoans() async {
    if (mounted) {
      setState(() {
        _isLoadingActive = true;
        _activeError = null;
      });
    }
    try {
      final url = ApiEndpoints.libraryLoans(
        status: 'active',
        teacherId: _user?.id,
        borrowerIdentifier: _user?.nip ?? _user?.identifier,
        search: _activeSearchCtrl.text,
        limit: 40,
      );
      final res = await ApiService.get(url);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded is Map<String, dynamic> && decoded['data'] is List)
            ? (decoded['data'] as List).whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        if (mounted) setState(() => _activeLoans = list);
        final updatedRem = await LibraryLoanNotificationService.syncWithLoans(list);
        if (mounted) setState(() => _reminderState = updatedRem);
      } else {
        if (mounted) {
          setState(() => _activeError = 'Gagal memuat buku bahan ajar aktif (Status: ${res.statusCode}).');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _activeError = 'Tidak dapat memuat peminjaman aktif ($e).');
      }
    } finally {
      if (mounted) setState(() => _isLoadingActive = false);
    }
  }

  Future<void> _fetchHistoryLoans() async {
    if (mounted) {
      setState(() {
        _isLoadingHistory = true;
        _historyError = null;
      });
    }
    try {
      final url = ApiEndpoints.libraryLoans(
        status: _historyStatus,
        teacherId: _user?.id,
        borrowerIdentifier: _user?.nip ?? _user?.identifier,
        search: _historySearchCtrl.text,
        limit: 50,
      );
      final res = await ApiService.get(url);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded is Map<String, dynamic> && decoded['data'] is List)
            ? (decoded['data'] as List).whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        if (mounted) setState(() => _historyLoans = list);
      } else {
        if (mounted) {
          setState(() => _historyError = 'Gagal memuat riwayat pinjaman (Status: ${res.statusCode}).');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _historyError = 'Tidak dapat memuat riwayat pinjaman ($e).');
      }
    } finally {
      if (mounted) setState(() => _isLoadingHistory = false);
    }
  }

  String _formatDateId(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return '-';
    final parts = isoDate.split('T').first.split('-');
    if (parts.length != 3) return isoDate;
    const months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final m = int.tryParse(parts[1]) ?? 0;
    final monthName = (m >= 1 && m <= 12) ? months[m] : parts[1];
    return '${parts[2]} $monthName ${parts[0]}';
  }

  String _formatBookTypeLabel(String? type) {
    switch ((type ?? 'fisik').toLowerCase()) {
      case 'digital':
        return 'E-Book';
      case 'keduanya':
        return 'Fisik & E-Book';
      default:
        return 'Buku Fisik';
    }
  }

  Future<void> _showBookDetailDialog(Map<String, dynamic> initialBook) async {
    final bookId = int.tryParse('${initialBook['id']}');
    Map<String, dynamic> detail = Map<String, dynamic>.from(initialBook);
    bool isFetchingDetail = bookId != null;

    await showDialog(
      context: context,
      builder: (ctx) {
        bool startedFetch = false;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!startedFetch && bookId != null) {
              startedFetch = true;
              ApiService.get(ApiEndpoints.libraryBookDetail(bookId)).then((res) {
                if (res.statusCode == 200) {
                  final parsed = jsonDecode(res.body);
                  if (parsed is Map<String, dynamic> && ctx.mounted) {
                    setModalState(() {
                      detail = parsed;
                      isFetchingDetail = false;
                    });
                  }
                } else if (ctx.mounted) {
                  setModalState(() => isFetchingDetail = false);
                }
              }).catchError((_) {
                if (ctx.mounted) setModalState(() => isFetchingDetail = false);
              });
            }

            final coverUrl = ApiEndpoints.resolveMediaUrl(detail['cover_image']?.toString());
            final title = detail['title']?.toString() ?? 'Tanpa Judul';
            final subtitle = detail['subtitle']?.toString() ?? '';
            final author = detail['author']?.toString() ?? '-';
            final publisher = detail['publisher']?.toString() ?? '-';
            final publishYear = detail['publish_year']?.toString() ?? '-';
            final isbn = detail['isbn']?.toString() ?? '-';
            final callNumber = detail['call_number']?.toString() ?? '-';
            final categoryName = detail['category_name']?.toString() ?? '-';
            final shelfName = detail['shelf_name']?.toString() ?? '-';
            final shelfLoc = detail['shelf_location']?.toString() ?? '';
            final pages = detail['pages']?.toString();
            final language = detail['language']?.toString() ?? 'Indonesia';
            final description = detail['description']?.toString() ?? '';
            final avail = int.tryParse('${detail['available_stock'] ?? 0}') ?? 0;
            final total = int.tryParse('${detail['total_stock'] ?? 0}') ?? 0;
            final pdfFile = detail['pdf_file']?.toString() ?? '';
            final copies = (detail['copies'] is List)
                ? (detail['copies'] as List).whereType<Map<String, dynamic>>().toList()
                : <Map<String, dynamic>>[];

            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 480,
                  maxHeight: MediaQuery.of(ctx).size.height * 0.84,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header Modal
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [_amberDark, _amberPrimary],
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.menu_book_rounded, color: Colors.white, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Detail Koleksi Buku',
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => Navigator.pop(ctx),
                            borderRadius: BorderRadius.circular(20),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.close_rounded, color: Colors.white, size: 20),
                            ),
                          ),
                        ],
                      ),
                    ),

                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Cover + Info Utama
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    width: 84,
                                    height: 118,
                                    color: _amberSoft,
                                    child: coverUrl.isNotEmpty
                                        ? Image.network(
                                            coverUrl,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => const Icon(
                                              Icons.auto_stories_rounded,
                                              color: _amberPrimary,
                                              size: 34,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.auto_stories_rounded,
                                            color: _amberPrimary,
                                            size: 34,
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          _buildBadge(
                                            avail > 0 ? 'Tersedia ($avail/$total)' : 'Stok Dipinjam (0/$total)',
                                            avail > 0 ? const Color(0xFF047857) : AppColors.danger,
                                            avail > 0 ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                                          ),
                                          _buildBadge(
                                            _formatBookTypeLabel(detail['type']?.toString()),
                                            _amberPrimary,
                                            _amberSoft,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        title,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      if (subtitle.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          subtitle,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 12,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 6),
                                      Text(
                                        'Pengarang: $author',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // Info Metadata Bibliografi
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F5F9),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Column(
                                children: [
                                  _buildDetailRow('Nomor Panggil', callNumber),
                                  _buildDetailRow('ISBN', isbn),
                                  _buildDetailRow('Kategori DDC', categoryName),
                                  _buildDetailRow('Lokasi Rak', shelfLoc.isNotEmpty ? '$shelfName ($shelfLoc)' : shelfName),
                                  _buildDetailRow('Penerbit / Tahun', '$publisher ($publishYear)'),
                                  if (pages != null && pages.isNotEmpty) _buildDetailRow('Halaman / Bahasa', '$pages hlm • $language'),
                                  if (pdfFile.isNotEmpty)
                                    _buildDetailRow('Versi E-Book', 'Tersedia PDF Digital'),
                                ],
                              ),
                            ),

                            if (description.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                'Sinopsis / Deskripsi',
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                description,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  color: AppColors.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                            ],

                            const SizedBox(height: 14),
                            Text(
                              'Ketersediaan Eksemplar Fisik',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (isFetchingDetail)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 10),
                                child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                              )
                            else if (copies.isEmpty)
                              Text(
                                'Belum ada daftar barcode eksemplar tercatat.',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                              )
                            else
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: copies.take(16).map((c) {
                                  final st = (c['status']?.toString() ?? 'tersedia').toLowerCase();
                                  final isAvail = st == 'tersedia';
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: isAvail ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isAvail ? const Color(0xFFA7F3D0) : const Color(0xFFFED7AA),
                                      ),
                                    ),
                                    child: Text(
                                      '${c['barcode'] ?? '-'} • ${isAvail ? 'Tersedia' : 'Dipinjam'}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isAvail ? const Color(0xFF047857) : _amberPrimary,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),

                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: _amberSoft,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: _amberBorder),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.info_outline_rounded, size: 17, color: _amberPrimary),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Tunjukkan nomor panggil atau kode buku ini ke petugas perpustakaan untuk peminjaman bahan ajar guru.',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        color: _amberDark,
                                        height: 1.35,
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

                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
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

  void _showLoanDetailDialog(Map<String, dynamic> loan) {
    final status = (loan['status']?.toString() ?? 'dipinjam').toLowerCase();
    final isReturned = status == 'kembali';

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: isReturned ? const Color(0xFFECFDF5) : _amberSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isReturned ? Icons.check_circle_rounded : Icons.auto_stories_rounded,
                        color: isReturned ? const Color(0xFF047857) : _amberPrimary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Detail Transaksi Pinjam',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          Text(
                            loan['loan_code']?.toString() ?? '-',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 12),
                _buildDetailRow('Judul Buku', loan['book_title']?.toString() ?? '-'),
                _buildDetailRow('Kode Eksemplar', loan['barcode']?.toString() ?? '-'),
                if ((loan['call_number']?.toString() ?? '').isNotEmpty)
                  _buildDetailRow('Nomor Panggil', loan['call_number'].toString()),
                if ((loan['publisher']?.toString() ?? '').isNotEmpty)
                  _buildDetailRow('Penerbit', loan['publisher'].toString()),
                _buildDetailRow('Tanggal Pinjam', _formatDateId(loan['loan_date']?.toString())),
                _buildDetailRow(
                  'Batas Waktu',
                  isReturned
                      ? 'Selesai Dikembalikan'
                      : 'Fleksibel (Bahan Ajar Guru • Bebas Denda)',
                ),
                if (isReturned)
                  _buildDetailRow('Tanggal Kembali', _formatDateId(loan['return_date']?.toString())),
                _buildDetailRow('Petugas Loket', loan['operator_name']?.toString() ?? 'Petugas Perpustakaan'),
                if ((loan['notes']?.toString() ?? '').isNotEmpty)
                  _buildDetailRow('Catatan', loan['notes'].toString()),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const Text(': ', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          Expanded(
            child: Text(
              value,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBadge(String text, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: GoogleFonts.plusJakartaSans(
          color: fg,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildOpacTab() {
    return RefreshIndicator(
      onRefresh: _fetchBooks,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Search Bar
          TextField(
            controller: _bookSearchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _fetchBooks(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Cari judul buku, pengarang, ISBN, atau rak...',
              hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
              prefixIcon: const Icon(Icons.search_rounded, color: _amberPrimary, size: 20),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_bookSearchCtrl.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _bookSearchCtrl.clear();
                        _fetchBooks();
                      },
                    ),
                  IconButton(
                    icon: const Icon(Icons.arrow_forward_rounded, size: 19, color: _amberPrimary),
                    onPressed: _fetchBooks,
                  ),
                ],
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _amberPrimary, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Filter Kategori DDC
          DropdownButtonFormField<int?>(
            key: ValueKey('cat_$_selectedCategoryId'),
            initialValue: _selectedCategoryId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Kategori Buku (DDC)',
              labelStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
            ),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('Semua Kategori Koleksi', style: TextStyle(fontSize: 13)),
              ),
              ..._categories.map((cat) {
                final id = int.tryParse('${cat['id']}');
                final code = cat['code']?.toString() ?? '';
                final name = cat['name']?.toString() ?? '-';
                return DropdownMenuItem<int?>(
                  value: id,
                  child: Text(
                    code.isNotEmpty ? '[$code] $name' : name,
                    style: const TextStyle(fontSize: 12.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }),
            ],
            onChanged: (val) {
              setState(() => _selectedCategoryId = val);
              _fetchBooks();
            },
          ),
          const SizedBox(height: 10),

          // Chip Filter Ketersediaan
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip('Semua', _availabilityFilter == 'all', () {
                  setState(() => _availabilityFilter = 'all');
                  _fetchBooks();
                }),
                const SizedBox(width: 8),
                _buildFilterChip('Tersedia di Rak', _availabilityFilter == 'available', () {
                  setState(() => _availabilityFilter = 'available');
                  _fetchBooks();
                }),
                const SizedBox(width: 8),
                _buildFilterChip('E-Book Digital', _availabilityFilter == 'digital', () {
                  setState(() => _availabilityFilter = 'digital');
                  _fetchBooks();
                }),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Ringkasan Total Buku
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Menampilkan ${_books.length} dari $_totalBooks koleksi',
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
              ),
              if (_selectedCategoryId != null || _availabilityFilter != 'all' || _bookSearchCtrl.text.isNotEmpty)
                TextButton(
                  onPressed: () {
                    _bookSearchCtrl.clear();
                    setState(() {
                      _selectedCategoryId = null;
                      _availabilityFilter = 'all';
                    });
                    _fetchBooks();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: _amberPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Reset Filter', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
            ],
          ),
          const SizedBox(height: 10),

          if (_isLoadingBooks)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(color: _amberPrimary)),
            )
          else if (_booksError != null)
            _buildErrorCard(_booksError!, _fetchBooks)
          else if (_books.isEmpty)
            _buildEmptyState(
              icon: Icons.search_off_rounded,
              title: 'Koleksi Buku Tidak Ditemukan',
              subtitle: 'Coba ubah kata kunci pencarian atau pilih kategori koleksi lainnya.',
            )
          else
            ..._books.map(_buildBookCard),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(
        label,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: selected ? Colors.white : AppColors.textPrimary,
        ),
      ),
      selected: selected,
      selectedColor: _amberPrimary,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? _amberPrimary : AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildBookCard(Map<String, dynamic> book) {
    final coverUrl = ApiEndpoints.resolveMediaUrl(book['cover_image']?.toString());
    final title = book['title']?.toString() ?? 'Tanpa Judul';
    final author = book['author']?.toString() ?? '-';
    final category = book['category_name']?.toString() ?? '-';
    final shelf = book['shelf_name']?.toString() ?? '-';
    final callNumber = book['call_number']?.toString() ?? '';
    final avail = int.tryParse('${book['available_stock'] ?? 0}') ?? 0;
    final total = int.tryParse('${book['total_stock'] ?? 0}') ?? 0;
    final isRecommended = book['is_recommended'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _showBookDetailDialog(book),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cover Buku
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 66,
                  height: 92,
                  color: _amberSoft,
                  child: coverUrl.isNotEmpty
                      ? Image.network(
                          coverUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.auto_stories_rounded,
                            color: _amberPrimary,
                            size: 28,
                          ),
                        )
                      : const Icon(Icons.auto_stories_rounded, color: _amberPrimary, size: 28),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildBadge(
                          avail > 0 ? 'Tersedia ($avail/$total)' : 'Habis (0/$total)',
                          avail > 0 ? const Color(0xFF047857) : AppColors.danger,
                          avail > 0 ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                        ),
                        if (isRecommended)
                          _buildBadge('Rekomendasi', _amberDark, _amberSoft),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      author,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.folder_outlined, size: 13, color: AppColors.textMuted),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            category,
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 13, color: _amberPrimary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            callNumber.isNotEmpty ? '$shelf • $callNumber' : shelf,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _amberDark,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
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
              content: Text('Izin notifikasi belum aktif di Pengaturan HP.'),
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
                ? 'Pengingat pengembalian buku aktif (${updated.scheduledCount} alarm terjadwal).'
                : 'Pengingat pengembalian buku dinonaktifkan.',
          ),
        ),
      );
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
              ? 'Notifikasi uji coba perpustakaan dikirim!'
              : 'Gagal mengirim notifikasi. Pastikan izin notifikasi aktif.',
        ),
      ),
    );
  }

  Widget _buildLibraryReminderCard() {
    if (kIsWeb) return const SizedBox.shrink();
    final enabled = _reminderState.enabled;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: enabled ? _amberPrimary.withValues(alpha: 0.35) : AppColors.border,
        ),
      ),
      child: Row(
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
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
                Text(
                  enabled
                      ? '${_reminderState.scheduledCount} alarm aktif (H-1 & Hari-H)'
                      : 'Nonaktif',
                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          if (enabled)
            TextButton(
              onPressed: _testLibraryNotification,
              style: TextButton.styleFrom(
                foregroundColor: _amberPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Tes', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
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
    );
  }

  Widget _buildActiveLoansTab() {
    return RefreshIndicator(
      onRefresh: _fetchActiveLoans,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildLibraryReminderCard(),
          // Banner Kebijakan Bahan Ajar Guru
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _amberSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _amberBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.verified_rounded, color: _amberPrimary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Buku Bahan Ajar Guru',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: _amberDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Peminjaman buku referensi & bahan ajar guru bersifat fleksibel tanpa batas jatuh tempo dan bebas denda keterlambatan.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          color: _amberDark,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          TextField(
            controller: _activeSearchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _fetchActiveLoans(),
            decoration: InputDecoration(
              hintText: 'Cari buku bahan ajar atau kode transaksi...',
              hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
              prefixIcon: const Icon(Icons.search_rounded, color: _amberPrimary, size: 20),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (_isLoadingActive)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(color: _amberPrimary)),
            )
          else if (_activeError != null)
            _buildErrorCard(_activeError!, _fetchActiveLoans)
          else if (_activeLoans.isEmpty)
            _buildEmptyState(
              icon: Icons.menu_book_outlined,
              title: 'Belum Ada Buku Bahan Ajar Dipinjam',
              subtitle: 'Anda belum memiliki buku yang sedang dipinjam saat ini. Jelajahi OPAC untuk melihat koleksi perpustakaan.',
              actionLabel: 'Cari Buku di OPAC',
              onAction: () => _tabController.animateTo(0),
            )
          else
            ..._activeLoans.map((loan) => _buildLoanCard(loan, isHistory: false)),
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
          TextField(
            controller: _historySearchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _fetchHistoryLoans(),
            decoration: InputDecoration(
              hintText: 'Cari riwayat judul buku, barcode, atau kode...',
              hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
              prefixIcon: const Icon(Icons.search_rounded, color: _amberPrimary, size: 20),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildFilterChip('Selesai Dikembalikan', _historyStatus == 'returned', () {
                setState(() => _historyStatus = 'returned');
                _fetchHistoryLoans();
              }),
              const SizedBox(width: 8),
              _buildFilterChip('Semua Transaksi', _historyStatus == 'all', () {
                setState(() => _historyStatus = 'all');
                _fetchHistoryLoans();
              }),
            ],
          ),
          const SizedBox(height: 14),

          if (_isLoadingHistory)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(color: _amberPrimary)),
            )
          else if (_historyError != null)
            _buildErrorCard(_historyError!, _fetchHistoryLoans)
          else if (_historyLoans.isEmpty)
            _buildEmptyState(
              icon: Icons.history_rounded,
              title: 'Belum Ada Riwayat Peminjaman',
              subtitle: _historyStatus == 'returned'
                  ? 'Belum ada buku yang telah selesai dikembalikan pada arsip Anda.'
                  : 'Belum ada riwayat transaksi peminjaman buku tercatat.',
            )
          else
            ..._historyLoans.map((loan) => _buildLoanCard(loan, isHistory: true)),
        ],
      ),
    );
  }

  Widget _buildLoanCard(Map<String, dynamic> loan, {required bool isHistory}) {
    final coverUrl = ApiEndpoints.resolveMediaUrl(loan['cover_image']?.toString());
    final title = loan['book_title']?.toString() ?? 'Buku Perpustakaan';
    final loanCode = loan['loan_code']?.toString() ?? '-';
    final barcode = loan['barcode']?.toString() ?? '-';
    final loanDate = _formatDateId(loan['loan_date']?.toString());
    final returnDate = _formatDateId(loan['return_date']?.toString());
    final notes = loan['notes']?.toString() ?? '';
    final status = (loan['status']?.toString() ?? 'dipinjam').toLowerCase();
    final isReturned = status == 'kembali';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: InkWell(
        onTap: () => _showLoanDetailDialog(loan),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 54,
                  height: 74,
                  color: _amberSoft,
                  child: coverUrl.isNotEmpty
                      ? Image.network(
                          coverUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.book_rounded,
                            color: _amberPrimary,
                            size: 24,
                          ),
                        )
                      : const Icon(Icons.book_rounded, color: _amberPrimary, size: 24),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          loanCode,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        _buildBadge(
                          isReturned ? 'Dikembalikan' : 'Sedang Dipinjam',
                          isReturned ? const Color(0xFF047857) : _amberPrimary,
                          isReturned ? const Color(0xFFECFDF5) : _amberSoft,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Kode Eksemplar: $barcode',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.calendar_today_rounded, size: 12, color: AppColors.textMuted),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            isReturned
                                ? 'Pinjam: $loanDate • Kembali: $returnDate'
                                : 'Pinjam: $loanDate • Tempo: Fleksibel',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (notes.isNotEmpty && !isHistory) ...[
                      const SizedBox(height: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F5F9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Catatan: $notes',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorCard(String message, VoidCallback onRetry) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.danger),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Coba Lagi'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(color: _amberSoft, shape: BoxShape.circle),
            child: Icon(icon, color: _amberPrimary, size: 30),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: onAction,
              child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ],
      ),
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
            Text(
              'Pustaloka • Portal Guru',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            Text(
              'OPAC, Buku Bahan Ajar & Riwayat Pinjaman',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: 11,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _refreshAll,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFFFDE68A),
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.72),
          labelStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
          tabs: [
            const Tab(text: 'Cari Buku (OPAC)'),
            Tab(text: 'Bahan Ajar (${_activeLoans.length})'),
            const Tab(text: 'Riwayat'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOpacTab(),
          _buildActiveLoansTab(),
          _buildHistoryTab(),
        ],
      ),
    );
  }
}
