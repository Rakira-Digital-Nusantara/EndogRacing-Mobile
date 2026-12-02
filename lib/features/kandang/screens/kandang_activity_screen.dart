import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../home/providers/dashboard_provider.dart';
import '../data/models/setor_telur_model.dart';
import '../data/repositories/kandang_telur_repository.dart';

class KandangActivityScreen extends StatefulWidget {
  const KandangActivityScreen({super.key});

  @override
  State<KandangActivityScreen> createState() => _KandangActivityScreenState();
}

class _KandangActivityScreenState extends State<KandangActivityScreen> {
  DateTime _selectedDate = DateTime.now();
  List<RiwayatSetorItem> _setorList = [];
  bool _isLoadingSetor = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchData();
    });
  }

  Future<void> _fetchData() async {
    final String dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    await Future.wait([
      context.read<DashboardProvider>().fetchAktivitasHarian(dateStr),
      _fetchSetorHarian(dateStr),
    ]);
  }

  Future<void> _fetchSetorHarian(String dateStr) async {
    final kdgCode = context.read<AuthProvider>().kandang?.kdgCode ?? '';
    if (kdgCode.isEmpty) {
      if (mounted) {
        setState(() {
          _setorList = [];
          _isLoadingSetor = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() => _isLoadingSetor = true);
    }

    try {
      final repo = context.read<KandangTelurRepository>();
      final items = await repo.getRiwayatSetorTelur(
        kdgCode: kdgCode,
        startDate: dateStr,
        endDate: dateStr,
      );

      final filtered = items.where((item) {
        final tgl = item.tanggal.trim();
        if (tgl.isEmpty) return true;
        final isoMatch = RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(tgl);
        if (isoMatch != null) {
          return isoMatch.group(0) == dateStr;
        }
        return true;
      }).toList();

      if (mounted) {
        setState(() => _setorList = filtered);
      }
    } catch (e) {
      debugPrint('Error fetchSetorHarian: $e');
      if (mounted) {
        setState(() => _setorList = []);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingSetor = false);
      }
    }
  }

  String _formatKg(double kg) {
    if (kg == kg.truncateToDouble()) {
      return kg.truncate().toString();
    }
    return kg.toStringAsFixed(1).replaceAll('.', ',');
  }

  String _extractSetorTimeLabel(RiwayatSetorItem item) {
    final candidates = [item.createdAt, item.tanggal];
    for (final raw in candidates) {
      if (raw == null || raw.trim().isEmpty) continue;
      final str = raw.trim();
      final parsed = DateTime.tryParse(str);
      if (parsed != null && (str.contains(':') || str.contains('T'))) {
        final local = str.endsWith('Z') ? parsed.toLocal() : parsed;
        return '${DateFormat('HH:mm').format(local)} WIB';
      }
      final hhmm = RegExp(r'(\d{1,2})[:.](\d{2})').firstMatch(str);
      if (hhmm != null) {
        final h = hhmm.group(1)!.padLeft(2, '0');
        final m = hhmm.group(2)!;
        return '$h:$m WIB';
      }
    }
    return item.tanggal.isNotEmpty ? item.tanggal : 'Setoran Harian';
  }

  int? _extractMinutes(String? timeText) {
    if (timeText == null || timeText.isEmpty) return null;
    final match = RegExp(r'(\d{1,2})[:.](\d{2})').firstMatch(timeText);
    if (match == null) return null;
    final h = int.tryParse(match.group(1)!);
    final m = int.tryParse(match.group(2)!);
    if (h == null || m == null || h > 23 || m > 59) return null;
    return h * 60 + m;
  }

  bool _isAbsenPulang(Map<String, dynamic> act) {
    final type = act['type']?.toString().toLowerCase() ?? '';
    final title = act['title']?.toString().toLowerCase() ?? '';
    final desc =
        act['description']?.toString().toLowerCase() ??
        act['subtitle']?.toString().toLowerCase() ??
        '';
    return type == 'absensi' &&
        (title.contains('pulang') || desc.contains('pulang'));
  }

  List<Map<String, dynamic>> _buildCombinedActivities(
    List<Map<String, dynamic>> rawActivities,
  ) {
    final combined = <Map<String, dynamic>>[...rawActivities];
    final setorItemsWithTime = <Map<String, dynamic>>[];
    final setorItemsWithoutTime = <Map<String, dynamic>>[];

    for (final setor in _setorList) {
      final alreadyExists = rawActivities.any((act) {
        final title = act['title']?.toString() ?? '';
        final desc = act['description']?.toString() ?? act['subtitle']?.toString() ?? '';
        return setor.setorCode.isNotEmpty &&
            (title.contains(setor.setorCode) || desc.contains(setor.setorCode));
      });
      if (alreadyExists) continue;

      final kgText = _formatKg(setor.totalKg);
      final desc = '${setor.totalKas} Kas ($kgText Kg) ke ${setor.gudangNama}';

      final timeLabel = _extractSetorTimeLabel(setor);
      final map = <String, dynamic>{
        'type': 'setor_telur',
        'time': timeLabel,
        'title': 'Setor Telur ke Gudang',
        'description': desc,
        'setor_code': setor.setorCode,
      };

      if (_extractMinutes(timeLabel) != null) {
        setorItemsWithTime.add(map);
      } else {
        setorItemsWithoutTime.add(map);
      }
    }

    // Ikuti arah urutan (terbaru-dulu atau terlama-dulu) dari data aktivitas backend
    final rawMinutes = rawActivities
        .map((e) => _extractMinutes(e['time']?.toString()))
        .whereType<int>()
        .toList();
    final isDescending =
        rawMinutes.length >= 2 && rawMinutes.first > rawMinutes.last;

    // 1. Gabungkan & urutkan item yang memiliki jam (HH:mm)
    combined.addAll(setorItemsWithTime);
    if (combined.length > 1 && setorItemsWithTime.isNotEmpty) {
      combined.sort((a, b) {
        final ma = _extractMinutes(a['time']?.toString());
        final mb = _extractMinutes(b['time']?.toString());
        if (ma == null && mb == null) return 0;
        if (ma == null) return 1;
        if (mb == null) return -1;
        return isDescending ? mb.compareTo(ma) : ma.compareTo(mb);
      });
    }

    // 2. Jika ada setoran tanpa data jam dari backend, sisipkan setelah Produksi Telur
    //    atau sebelum Absen Pulang (tidak pernah setelah Absen Pulang).
    if (setorItemsWithoutTime.isNotEmpty) {
      final produksiIdx = combined.lastIndexWhere(
        (act) => (act['type']?.toString().toLowerCase() ?? '') == 'telur',
      );
      final pulangIdx = combined.indexWhere(_isAbsenPulang);

      if (produksiIdx != -1) {
        final insertIdx = isDescending ? produksiIdx : produksiIdx + 1;
        combined.insertAll(insertIdx, setorItemsWithoutTime);
      } else if (pulangIdx != -1) {
        final insertIdx = isDescending ? pulangIdx + 1 : pulangIdx;
        combined.insertAll(insertIdx, setorItemsWithoutTime);
      } else {
        combined.addAll(setorItemsWithoutTime);
      }
    }

    return combined;
  }

  @override
  Widget build(BuildContext context) {
    final dashboard = context.watch<DashboardProvider>();
    final activities = _buildCombinedActivities(dashboard.aktivitasHarian);
    final isLoading = dashboard.isLoadingAktivitas || _isLoadingSetor;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        title: const Text(
          'Kegiatan Input Harian',
          style: TextStyle(color: Color(0xFF1E293B), fontWeight: FontWeight.bold, fontSize: 16),
        ),
        iconTheme: const IconThemeData(color: Color(0xFF1E293B)),
        actions: [
          IconButton(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _selectedDate,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
                builder: (context, child) {
                  return Theme(
                    data: Theme.of(context).copyWith(
                      colorScheme: const ColorScheme.light(
                        primary: AppColors.primary,
                        onPrimary: Colors.white,
                        onSurface: Color(0xFF1E293B),
                      ),
                    ),
                    child: child!,
                  );
                },
              );
              if (picked != null && picked != _selectedDate) {
                setState(() {
                  _selectedDate = picked;
                });
                _fetchData();
              }
            },
            icon: const Icon(Icons.edit_calendar_rounded, color: AppColors.primary),
            tooltip: 'Ubah Tanggal',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // Filter Date Header
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.calendar_month_rounded, color: AppColors.primary, size: 24),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tanggal Kegiatan',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        DateFormat('EEEE, dd MMMM yyyy', 'id_ID').format(_selectedDate),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF1E293B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          
          const SizedBox(height: 16),
          
          // Activity Timeline
          Expanded(
            child: isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                : activities.isEmpty
                    ? RefreshIndicator(
                        onRefresh: _fetchData,
                        color: AppColors.primary,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            SizedBox(
                              height: MediaQuery.of(context).size.height * 0.55,
                              child: _buildEmptyState(),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _fetchData,
                        color: AppColors.primary,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                          itemCount: activities.length,
                          itemBuilder: (context, index) {
                            final item = activities[index];
                            final isLast = index == activities.length - 1;
                        
                        Color typeColor;
                        IconData typeIcon;
                        
                        switch (item['type']) {
                          case 'absensi':
                            typeColor = Colors.purple.shade500;
                            typeIcon = Icons.fingerprint_rounded;
                            break;
                          case 'penerimaan':
                            typeColor = Colors.blue.shade600;
                            typeIcon = Icons.inventory_2_rounded;
                            break;
                          case 'stok':
                            typeColor = Colors.orange.shade500;
                            typeIcon = Icons.sync_alt_rounded;
                            break;
                          case 'pakan':
                            typeColor = Colors.amber.shade700;
                            typeIcon = Icons.agriculture_rounded;
                            break;
                          case 'telur':
                            typeColor = Colors.orange.shade300;
                            typeIcon = Icons.egg_rounded;
                            break;
                          case 'setor_telur':
                            typeColor = const Color(0xFF16A34A);
                            typeIcon = Icons.local_shipping_rounded;
                            break;
                          case 'kebersihan':
                            typeColor = Colors.teal.shade500;
                            typeIcon = Icons.cleaning_services_rounded;
                            break;
                          case 'populasi':
                            typeColor = Colors.indigo.shade500;
                            typeIcon = Icons.monitor_weight_rounded;
                            break;
                          case 'obat':
                            typeColor = Colors.red.shade500;
                            typeIcon = Icons.medical_services_rounded;
                            break;
                          case 'pencatatan':
                          default:
                            typeColor = Colors.green.shade500;
                            typeIcon = Icons.edit_document;
                            break;
                        }

                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Timeline Column
                              Column(
                                children: [
                                  // Dot/Icon
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: typeColor.withValues(alpha: 0.15),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: typeColor.withValues(alpha: 0.3), width: 2),
                                    ),
                                    child: Icon(typeIcon, color: typeColor, size: 20),
                                  ),
                                  // Vertical Line
                                  if (!isLast)
                                    Expanded(
                                      child: Container(
                                        width: 2,
                                        color: Colors.grey.shade300,
                                        margin: const EdgeInsets.symmetric(vertical: 4),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(width: 16),
                              // Content Card
                              Expanded(
                                child: Container(
                                  margin: EdgeInsets.only(bottom: isLast ? 0 : 24),
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: Colors.grey.shade100),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.03),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      )
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.access_time_filled_rounded, size: 14, color: Colors.grey.shade400),
                                          const SizedBox(width: 6),
                                          Text(
                                            item['time']?.toString() ?? '',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.grey.shade500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        item['title']?.toString() ?? 'Kegiatan',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF1E293B),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item['description']?.toString() ?? item['subtitle']?.toString() ?? '',
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.5,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                )
              ]
            ),
            child: Icon(Icons.history_toggle_off_rounded, size: 64, color: Colors.grey.shade300),
          ),
          const SizedBox(height: 24),
          const Text(
            'Belum Ada Aktivitas',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tidak ada kegiatan input yang tercatat\npada tanggal ini.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
