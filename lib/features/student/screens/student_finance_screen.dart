import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';
import '../widgets/finance_receipt_dialog.dart';

class StudentFinanceScreen extends StatefulWidget {
  final int initialTab;

  const StudentFinanceScreen({super.key, this.initialTab = 0});

  @override
  State<StudentFinanceScreen> createState() => _StudentFinanceScreenState();
}

class _StudentFinanceScreenState extends State<StudentFinanceScreen>
    with SingleTickerProviderStateMixin {
  static const Color _emeraldPrimary = Color(0xFF059669);
  static const Color _emeraldDark = Color(0xFF047857);
  static const Color _emeraldSoft = Color(0xFFECFDF5);
  static const List<String> _bankOptions = [
    'BCA',
    'BRI',
    'BNI',
    'Mandiri',
    'Bank BPD Bali',
    'BSI',
    'Lainnya',
  ];

  late TabController _tabController;
  UserModel? _user;
  int? _activeYearId;

  // Tagihan state
  bool _loadingBills = true;
  String? _billsError;
  Map<String, dynamic>? _bankSekolah;
  List<Map<String, dynamic>> _sppBills = [];
  List<Map<String, dynamic>> _nonSppBills = [];

  // Konfirmasi transfer state
  final Set<int> _selectedSppIds = {};
  String _bankPengirim = 'BCA';
  final _namaPengirimCtrl = TextEditingController();
  final _noRekCtrl = TextEditingController();
  final _tanggalCtrl = TextEditingController();
  final _catatanCtrl = TextEditingController();
  XFile? _buktiFile;
  bool _isSubmittingTransfer = false;

  // Riwayat state
  bool _loadingHistory = true;
  List<Map<String, dynamic>> _onlineTransfers = [];
  List<Map<String, dynamic>> _kasirTransfers = [];
  Map<String, dynamic>? _schoolProfile;
  String? _loadingReceiptNo;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this, initialIndex: widget.initialTab.clamp(0, 2));
    final now = DateTime.now();
    _tanggalCtrl.text =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    _initAndFetch();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _namaPengirimCtrl.dispose();
    _noRekCtrl.dispose();
    _tanggalCtrl.dispose();
    _catatanCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndFetch() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      _user = UserModel.fromJson(userData);
    }
    try {
      final yrRes = await ApiService.get(ApiEndpoints.activeAcademicYear);
      if (yrRes.statusCode == 200) {
        final yrJson = jsonDecode(yrRes.body);
        if (yrJson is Map<String, dynamic>) {
          _activeYearId = int.tryParse('${yrJson['id'] ?? yrJson['data']?['id'] ?? ''}');
        }
      }
    } catch (_) {}
    await Future.wait([_fetchTagihan(), _fetchRiwayat(), _fetchSchoolProfile()]);
  }

  Future<void> _fetchSchoolProfile() async {
    try {
      final res = await ApiService.get(ApiEndpoints.schoolProfile);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() => _schoolProfile = decoded);
        }
      }
    } catch (_) {}
  }

  String _formatDateId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '-';
    final dt = DateTime.tryParse(raw.trim());
    if (dt == null) return raw;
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
    return '${dt.day} ${months[dt.month]} ${dt.year}';
  }

  Future<void> _openKwitansiPreview(String noTransaksi) async {
    final trimmed = noTransaksi.trim();
    if (trimmed.isEmpty || _loadingReceiptNo != null) return;
    setState(() => _loadingReceiptNo = trimmed);
    try {
      final res = await ApiService.get(ApiEndpoints.studentFinanceKwitansi(trimmed));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true && decoded['data'] is Map<String, dynamic>) {
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: true,
          builder: (_) => FinanceReceiptDialog(
            receiptData: decoded['data'] as Map<String, dynamic>,
            schoolProfile: _schoolProfile,
          ),
        );
      } else {
        final errMsg = (decoded is Map<String, dynamic> ? decoded['error']?.toString() : null) ?? 'Gagal memuat data kwitansi.';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(backgroundColor: AppColors.danger, content: Text(errMsg)),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal memuat kwitansi dari server: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingReceiptNo = null);
    }
  }

  Future<void> _fetchTagihan() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingBills = false);
      return;
    }
    if (mounted) {
      setState(() {
        _loadingBills = true;
        _billsError = null;
      });
    }
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentFinanceTagihan(_user!.id, academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true && decoded['data'] is Map<String, dynamic>) {
          final data = decoded['data'] as Map<String, dynamic>;
          final spp = (data['spp'] is List)
              ? (data['spp'] as List).whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          final nonSpp = (data['non_spp'] is List)
              ? (data['non_spp'] as List).whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          if (mounted) {
            setState(() {
              _bankSekolah = data['bank_sekolah'] as Map<String, dynamic>?;
              _sppBills = spp;
              _nonSppBills = nonSpp;
              _selectedSppIds.clear();
              final firstUnpaid = spp.where(_isPayableSpp).toList();
              if (firstUnpaid.isNotEmpty) {
                final id = int.tryParse('${firstUnpaid.first['id']}');
                if (id != null) _selectedSppIds.add(id);
              }
            });
          }
        } else {
          if (mounted) setState(() => _billsError = decoded['error']?.toString() ?? 'Gagal memuat tagihan.');
        }
      } else {
        if (mounted) setState(() => _billsError = 'Gagal memuat tagihan (Status: ${res.statusCode}).');
      }
    } catch (e) {
      if (mounted) setState(() => _billsError = 'Tidak dapat terhubung ke server keuangan ($e).');
    } finally {
      if (mounted) setState(() => _loadingBills = false);
    }
  }

  Future<void> _fetchRiwayat() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingHistory = false);
      return;
    }
    if (mounted) setState(() => _loadingHistory = true);
    try {
      final res = await ApiService.get(ApiEndpoints.studentFinanceRiwayat(_user!.id));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true && decoded['data'] is Map<String, dynamic>) {
          final d = decoded['data'] as Map<String, dynamic>;
          final online = (d['konfirmasi_transfer'] is List)
              ? (d['konfirmasi_transfer'] as List).whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          final kasir = (d['transaksi_kasir'] is List)
              ? (d['transaksi_kasir'] as List).whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          if (mounted) {
            setState(() {
              _onlineTransfers = online;
              _kasirTransfers = kasir;
            });
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  bool _isPayableSpp(Map<String, dynamic> b) {
    final st = (b['status']?.toString() ?? '').toLowerCase();
    final stLabel = (b['status_label']?.toString() ?? '').toLowerCase();
    final nom = double.tryParse('${b['nominal_akhir'] ?? 0}') ?? 0;
    return st == 'belum_bayar' && stLabel != 'menunggu_verifikasi' && nom > 0;
  }

  String _formatRp(dynamic val) {
    final n = double.tryParse('${val ?? 0}')?.round() ?? 0;
    final str = n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return 'Rp $str';
  }

  Future<void> _copyRekening(String acc) async {
    await Clipboard.setData(ClipboardData(text: acc));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: AppColors.primary, content: Text('Nomor rekening disalin: $acc')),
    );
  }

  Future<void> _pickBukti(ImageSource source) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: source, maxWidth: 1400, imageQuality: 82);
    if (picked != null && mounted) {
      setState(() => _buktiFile = picked);
    }
  }

  Future<void> _submitKonfirmasiTransfer() async {
    if (_user == null) return;
    final selectedItems = _sppBills.where((b) => _selectedSppIds.contains(int.tryParse('${b['id']}'))).toList();
    if (selectedItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: AppColors.warning, content: Text('Pilih minimal 1 bulan tagihan SPP yang ingin dibayarkan.')),
      );
      return;
    }
    if (_namaPengirimCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: AppColors.warning, content: Text('Masukkan nama pemilik rekening pengirim.')),
      );
      return;
    }
    if (_buktiFile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: AppColors.warning, content: Text('Unggah foto struk bukti transfer bank terlebih dahulu.')),
      );
      return;
    }

    final totalBayar = selectedItems.fold<double>(
      0,
      (sum, b) => sum + (double.tryParse('${b['nominal_akhir'] ?? 0}') ?? 0),
    );

    setState(() => _isSubmittingTransfer = true);
    try {
      final token = await StorageService.getToken();
      final req = http.MultipartRequest('POST', Uri.parse(ApiEndpoints.studentFinanceKonfirmasiTransfer));
      if (token != null && token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer $token';
      }
      req.fields['student_id'] = _user!.id;
      if (_activeYearId != null) {
        req.fields['academic_year_id'] = '$_activeYearId';
      }
      req.fields['total_bayar'] = '${totalBayar.round()}';

      final details = selectedItems
          .map((b) => {
                'id': b['id'],
                'nama': 'SPP ${b['nama_bulan']} ${b['tahun_kalender']}',
                'nama_bulan': b['nama_bulan'],
                'tahun_kalender': b['tahun_kalender'],
                'nominal': b['nominal_akhir'],
                'tipe': 'spp',
              })
          .toList();
      req.fields['tagihan_details'] = jsonEncode(details);
      req.fields['bank_pengirim'] = _bankPengirim;
      req.fields['nama_pengirim'] = _namaPengirimCtrl.text.trim();
      req.fields['nomor_rekening_pengirim'] = _noRekCtrl.text.trim();
      req.fields['tanggal_transfer'] = _tanggalCtrl.text.trim();
      req.fields['catatan_siswa'] = _catatanCtrl.text.trim();
      req.files.add(await http.MultipartFile.fromPath('bukti_file', _buktiFile!.path));

      final streamed = await req.send();
      final body = await streamed.stream.bytesToString();
      final jsonRes = jsonDecode(body);
      if (streamed.statusCode >= 200 && streamed.statusCode < 300 && jsonRes['success'] == true) {
        setState(() {
          _buktiFile = null;
          _catatanCtrl.clear();
          _selectedSppIds.clear();
        });
        await Future.wait([_fetchTagihan(), _fetchRiwayat()]);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: AppColors.primary,
              content: Text('Konfirmasi transfer berhasil dikirim! Menunggu verifikasi bendahara.'),
            ),
          );
          _tabController.animateTo(2);
        }
      } else {
        throw Exception(jsonRes['error'] ?? 'Gagal mengirim konfirmasi pembayaran.');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmittingTransfer = false);
    }
  }

  void _previewBuktiImage(String rawUrl, String kode) {
    final resolved = ApiEndpoints.resolveMediaUrl(rawUrl);
    if (resolved.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              color: _emeraldPrimary,
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bukti Transfer • $kode',
                      style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20)),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.65),
              child: InteractiveViewer(
                child: Image.network(
                  resolved,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Gagal memuat gambar bukti transfer.'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTagihanTab() {
    double totalTunggakanSpp = 0;
    double totalLunasSpp = 0;
    double totalMenunggu = 0;
    int lunasCount = 0;
    for (final b in _sppBills) {
      final st = (b['status']?.toString() ?? '').toLowerCase();
      final lbl = (b['status_label']?.toString() ?? '').toLowerCase();
      final nom = double.tryParse('${b['nominal_akhir'] ?? 0}') ?? 0;
      if (lbl == 'menunggu_verifikasi') {
        totalMenunggu += nom;
      } else if (st == 'belum_bayar') {
        totalTunggakanSpp += nom;
      } else if (st == 'lunas' || st == 'bebas') {
        totalLunasSpp += nom;
        lunasCount++;
      }
    }
    final totalTunggakanNonSpp = _nonSppBills.fold<double>(
      0,
      (s, b) => s + (double.tryParse('${b['sisa_tagihan'] ?? 0}') ?? 0),
    );
    final totalTunggakan = totalTunggakanSpp + totalTunggakanNonSpp;

    final ganjil = _sppBills.where((b) => (int.tryParse('${b['bulan_ke'] ?? 0}') ?? 0) <= 6).toList();
    final genap = _sppBills.where((b) => (int.tryParse('${b['bulan_ke'] ?? 0}') ?? 0) > 6).toList();

    return RefreshIndicator(
      onRefresh: _fetchTagihan,
      child: _loadingBills
          ? const Center(child: CircularProgressIndicator(color: _emeraldPrimary))
          : _billsError != null
              ? ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(_billsError!, style: const TextStyle(color: AppColors.danger)),
                    const SizedBox(height: 10),
                    ElevatedButton(onPressed: _fetchTagihan, child: const Text('Coba Lagi')),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Ringkasan Keuangan
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [_emeraldDark, _emeraldPrimary]),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TOTAL TUNGGAKAN AKTIF',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _formatRp(totalTunggakan),
                            style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'SPP Lunas: $lunasCount/${_sppBills.length} bln (${_formatRp(totalLunasSpp)})',
                                  style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.92), fontSize: 11.5),
                                ),
                              ),
                              if (totalMenunggu > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade200,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Verifikasi: ${_formatRp(totalMenunggu)}',
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF78350F)),
                                  ),
                                ),
                            ],
                          ),
                          if (_kasirTransfers.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                                  side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                ),
                                onPressed: () => _tabController.animateTo(2),
                                icon: const Icon(Icons.receipt_long_rounded, size: 17),
                                label: Text(
                                  'Lihat & Unduh Kwitansi Sah (${_kasirTransfers.length})',
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.2),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Info Bank Sekolah
                    if (_bankSekolah != null) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(color: _emeraldSoft, borderRadius: BorderRadius.circular(12)),
                              child: const Icon(Icons.account_balance_rounded, color: _emeraldPrimary, size: 22),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _bankSekolah!['bank_name']?.toString() ?? 'Rekening Sekolah',
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                  Text(
                                    _bankSekolah!['bank_account_number']?.toString() ?? '-',
                                    style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.bold, fontSize: 13.5, color: _emeraldDark),
                                  ),
                                  Text(
                                    'a.n. ${_bankSekolah!['bank_account_holder'] ?? '-'}',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            if ((_bankSekolah!['bank_account_number']?.toString() ?? '').isNotEmpty &&
                                _bankSekolah!['bank_account_number'].toString() != '-')
                              IconButton(
                                tooltip: 'Salin No. Rekening',
                                onPressed: () => _copyRekening(_bankSekolah!['bank_account_number'].toString()),
                                icon: const Icon(Icons.copy_rounded, color: _emeraldPrimary, size: 20),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Kartu SPP Semester Ganjil & Genap
                    if (ganjil.isNotEmpty) _buildSppSection('Kartu SPP • Semester Ganjil (Jul - Des)', ganjil),
                    if (genap.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _buildSppSection('Kartu SPP • Semester Genap (Jan - Jun)', genap),
                    ],

                    if (_nonSppBills.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('Tagihan Non-SPP / Dana Lainnya', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 8),
                      ..._nonSppBills.map((nb) {
                        final sisa = double.tryParse('${nb['sisa_tagihan'] ?? 0}') ?? 0;
                        final isLunas = sisa <= 0;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(nb['nama_pos']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Total: ${_formatRp(nb['total_tagihan'])} • Terbayar: ${_formatRp(nb['total_terbayar'])}',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  _statusBadge(isLunas ? 'Lunas' : 'Sisa ${_formatRp(sisa)}', isLunas ? _emeraldDark : AppColors.danger),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
    );
  }

  Widget _buildSppSection(String title, List<Map<String, dynamic>> bills) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textPrimary)),
          const Divider(height: 16, color: AppColors.border),
          ...bills.map((b) {
            final st = (b['status']?.toString() ?? '').toLowerCase();
            final lbl = (b['status_label']?.toString() ?? '').toLowerCase();
            final pot = double.tryParse('${b['potongan'] ?? 0}') ?? 0;

            String badgeText = 'Belum Bayar';
            Color badgeColor = AppColors.danger;
            if (st == 'lunas') {
              badgeText = 'Lunas';
              badgeColor = _emeraldPrimary;
            } else if (st == 'bebas') {
              badgeText = 'Bebas SPP';
              badgeColor = AppColors.info;
            } else if (lbl == 'menunggu_verifikasi') {
              badgeText = 'Menunggu Verifikasi';
              badgeColor = AppColors.warning;
            }

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${b['nama_bulan']} ${b['tahun_kalender']}',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        Text(
                          pot > 0
                              ? '${_formatRp(b['nominal_akhir'])} (Potongan ${_formatRp(pot)})'
                              : _formatRp(b['nominal_akhir']),
                          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  _statusBadge(badgeText, badgeColor),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildBayarTab() {
    final payable = _sppBills.where(_isPayableSpp).toList();
    final selectedItems = payable.where((b) => _selectedSppIds.contains(int.tryParse('${b['id']}'))).toList();
    final totalSelected = selectedItems.fold<double>(
      0,
      (sum, b) => sum + (double.tryParse('${b['nominal_akhir'] ?? 0}') ?? 0),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (payable.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                const Icon(Icons.check_circle_rounded, color: _emeraldPrimary, size: 42),
                const SizedBox(height: 10),
                Text('Semua SPP Sudah Lunas / Dalam Verifikasi', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5)),
                const SizedBox(height: 4),
                Text(
                  'Tidak ada tagihan SPP yang perlu dibayarkan saat ini.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          )
        else ...[
          // Pilih Bulan SPP
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('1. Pilih Bulan Tagihan SPP', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          if (_selectedSppIds.length == payable.length) {
                            _selectedSppIds.clear();
                          } else {
                            _selectedSppIds
                              ..clear()
                              ..addAll(payable.map((b) => int.parse('${b['id']}')));
                          }
                        });
                      },
                      child: Text(
                        _selectedSppIds.length == payable.length ? 'Batal Semua' : 'Pilih Semua',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _emeraldPrimary),
                      ),
                    ),
                  ],
                ),
                ...payable.map((b) {
                  final id = int.parse('${b['id']}');
                  final checked = _selectedSppIds.contains(id);
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: _emeraldPrimary,
                    value: checked,
                    onChanged: (v) {
                      setState(() {
                        if (v == true) {
                          _selectedSppIds.add(id);
                        } else {
                          _selectedSppIds.remove(id);
                        }
                      });
                    },
                    title: Text('${b['nama_bulan']} ${b['tahun_kalender']}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600, fontSize: 13)),
                    secondary: Text(_formatRp(b['nominal_akhir']), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5, color: _emeraldDark)),
                  );
                }),
                const Divider(height: 16, color: AppColors.border),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total Transfer (${selectedItems.length} bulan)', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text(_formatRp(totalSelected), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w900, fontSize: 15, color: _emeraldDark)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Form Bukti Transfer
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('2. Detail & Bukti Transfer Bank', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('bank_$_bankPengirim'),
                  initialValue: _bankPengirim,
                  decoration: InputDecoration(
                    labelText: 'Bank Pengirim',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: _bankOptions.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _bankPengirim = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _namaPengirimCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nama Pemilik Rekening Pengirim *',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _noRekCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Nomor Rekening Pengirim (opsional)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _tanggalCtrl,
                  readOnly: true,
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(_tanggalCtrl.text) ?? DateTime.now(),
                      firstDate: DateTime(2024),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                    );
                    if (picked != null) {
                      setState(() {
                        _tanggalCtrl.text =
                            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                      });
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Tanggal Transfer',
                    suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _catatanCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Catatan Tambahan (opsional)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Foto Struk / Bukti Transfer *', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600, fontSize: 12.5)),
                const SizedBox(height: 8),
                if (_buktiFile != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(_buktiFile!.path),
                      height: 160,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickBukti(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, size: 17),
                        label: const Text('Pilih Galeri', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickBukti(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined, size: 17),
                        label: const Text('Kamera', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _isSubmittingTransfer ? null : _submitKonfirmasiTransfer,
                    icon: _isSubmittingTransfer
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(Icons.upload_rounded, size: 19),
                    label: Text(
                      _isSubmittingTransfer ? 'Mengirim...' : 'Kirim Konfirmasi Pembayaran',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRiwayatTab() {
    // Map transaksi_id -> no_transaksi agar transfer online yang sudah disetujui bisa langsung buka kwitansi
    final trxNoById = <int, String>{};
    for (final ks in _kasirTransfers) {
      final tid = int.tryParse('${ks['id']}');
      final noTrx = ks['no_transaksi']?.toString().trim() ?? '';
      if (tid != null && noTrx.isNotEmpty) {
        trxNoById[tid] = noTrx;
      }
    }

    return RefreshIndicator(
      onRefresh: _fetchRiwayat,
      child: _loadingHistory
          ? const Center(child: CircularProgressIndicator(color: _emeraldPrimary))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // 1. KWITANSI SAH KASIR SEKOLAH (LIHAT & DOWNLOAD PDF)
                Row(
                  children: [
                    const Icon(Icons.receipt_long_rounded, size: 18, color: _emeraldDark),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Kwitansi Sah Pembayaran (${_kasirTransfers.length})',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_kasirTransfers.isEmpty)
                  _emptyBox('Belum ada transaksi pembayaran resmi yang memiliki kwitansi sah.')
                else
                  ..._kasirTransfers.map((ks) {
                    final noTrx = ks['no_transaksi']?.toString().trim() ?? '';
                    final isLoadingThis = _loadingReceiptNo == noTrx;
                    final metode = ks['metode_bayar']?.toString().trim() ?? 'Tunai';
                    final kasir = ks['kasir_nama']?.toString().trim() ?? 'Bendahara';
                    final catatan = ks['catatan']?.toString().trim() ?? '';

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  noTrx.isNotEmpty ? noTrx : '-',
                                  style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.textPrimary),
                                ),
                              ),
                              _statusBadge('SAH / LUNAS', _emeraldPrimary),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_formatDateId(ks['tanggal_bayar']?.toString())} • $metode',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Kasir: $kasir',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                _formatRp(ks['total_bayar']),
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w900, fontSize: 15, color: _emeraldDark),
                              ),
                            ],
                          ),
                          if (catatan.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              catatan,
                              style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontStyle: FontStyle.italic, color: AppColors.textSecondary),
                            ),
                          ],
                          if (noTrx.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              height: 40,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: _emeraldPrimary.withValues(alpha: 0.55),
                                  disabledForegroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                onPressed: _loadingReceiptNo != null ? null : () => _openKwitansiPreview(noTrx),
                                icon: isLoadingThis
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                      )
                                    : const Icon(Icons.picture_as_pdf_rounded, size: 17),
                                label: Text(
                                  isLoadingThis ? 'Memuat Kwitansi...' : 'Lihat & Unduh Kwitansi (PDF)',
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.2),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),

                const SizedBox(height: 16),

                // 2. KONFIRMASI TRANSFER ONLINE
                Row(
                  children: [
                    const Icon(Icons.swap_horiz_rounded, size: 18, color: _emeraldDark),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Konfirmasi Transfer Online (${_onlineTransfers.length})',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_onlineTransfers.isEmpty)
                  _emptyBox('Belum ada pengajuan konfirmasi transfer online.')
                else
                  ..._onlineTransfers.map((tr) {
                    final st = (tr['status']?.toString() ?? 'menunggu').toLowerCase();
                    final color = st == 'disetujui' || st == 'lunas'
                        ? _emeraldPrimary
                        : st == 'ditolak'
                            ? AppColors.danger
                            : AppColors.warning;
                    final bukti = (tr['bukti_transfer_url'] ?? tr['bukti_transfer'] ?? '').toString().trim();
                    final catatanAdmin = (tr['catatan_verifikasi'] ?? tr['catatan_admin'] ?? '').toString().trim();
                    final details = (tr['tagihan_details'] is List)
                        ? (tr['tagihan_details'] as List).whereType<Map<String, dynamic>>().toList()
                        : <Map<String, dynamic>>[];
                    final linkedTrxId = int.tryParse('${tr['transaksi_id']}');
                    final linkedNoTrx = linkedTrxId != null ? trxNoById[linkedTrxId] : null;
                    final isLoadingLinked = linkedNoTrx != null && _loadingReceiptNo == linkedNoTrx;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  tr['kode_konfirmasi']?.toString() ?? '-',
                                  style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.bold, fontSize: 11.5),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _statusBadge(st.toUpperCase(), color),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _formatRp(tr['total_bayar']),
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 15, color: _emeraldDark),
                          ),
                          Text(
                            'Bank ${tr['bank_pengirim'] ?? '-'} • ${tr['nama_pengirim'] ?? '-'} • ${_formatDateId(tr['tanggal_transfer']?.toString())}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                          ),
                          if (details.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: details.map((d) {
                                final label = (d['nama']?.toString().trim().isNotEmpty == true)
                                    ? d['nama'].toString().trim()
                                    : (d['nama_bulan'] != null
                                        ? 'SPP ${d['nama_bulan']} ${d['tahun_kalender'] ?? ''}'.trim()
                                        : (d['nama_pos']?.toString() ?? 'Tagihan'));
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: _emeraldSoft,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(color: const Color(0xFFA7F3D0)),
                                  ),
                                  child: Text(
                                    label,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.w700, color: _emeraldDark),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          if (catatanAdmin.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('Catatan Bendahara: $catatanAdmin', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textPrimary)),
                          ],
                          if (bukti.isNotEmpty || (st == 'disetujui' && linkedNoTrx != null)) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (bukti.isNotEmpty)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.textPrimary,
                                      side: const BorderSide(color: AppColors.border),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                                    ),
                                    onPressed: () => _previewBuktiImage(bukti, tr['kode_konfirmasi']?.toString() ?? ''),
                                    icon: const Icon(Icons.image_outlined, size: 16),
                                    label: const Text('Lihat Struk', style: TextStyle(fontSize: 12)),
                                  ),
                                if (st == 'disetujui' && linkedNoTrx != null)
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                                    ),
                                    onPressed: _loadingReceiptNo != null ? null : () => _openKwitansiPreview(linkedNoTrx),
                                    icon: isLoadingLinked
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                          )
                                        : const Icon(Icons.receipt_long_rounded, size: 16),
                                    label: Text(
                                      isLoadingLinked ? 'Memuat...' : 'Lihat Kwitansi',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }

  Widget _emptyBox(String msg) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(msg, textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary)),
    );
  }

  Widget _statusBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.bold)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: _emeraldPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sipanda • Keuangan Siswa', style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            Text('Tagihan SPP, Transfer & Riwayat Pembayaran', style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.88), fontSize: 11)),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => Future.wait([_fetchTagihan(), _fetchRiwayat()]),
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.72),
          labelStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
          tabs: const [
            Tab(text: 'Tagihan'),
            Tab(text: 'Bayar / Transfer'),
            Tab(text: 'Riwayat & Kwitansi'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildTagihanTab(),
          _buildBayarTab(),
          _buildRiwayatTab(),
        ],
      ),
    );
  }
}
