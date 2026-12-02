import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/router.dart';
import '../../absensi/providers/absensi_provider.dart';
import '../providers/sales_provider.dart';
import '../screens/profile/sales_absensi_screen.dart';

/// Status absensi harian Sales untuk menentukan apakah aksi input/mutasi dikunci.
class SalesAbsensiStatus {
  final bool isAbsenMasuk;
  final bool isAbsenPulang;

  const SalesAbsensiStatus({
    required this.isAbsenMasuk,
    required this.isAbsenPulang,
  });

  /// Terkunci jika belum Absen Masuk hari ini atau sudah Absen Pulang hari ini.
  bool get isLocked => !isAbsenMasuk || isAbsenPulang;

  String get snackbarMessage => isAbsenPulang
      ? 'Anda sudah Absen Pulang hari ini. Tidak dapat melakukan aksi ini.'
      : 'Silakan Absen Masuk terlebih dahulu untuk melakukan aksi ini.';

  String get bannerMessage => isAbsenPulang
      ? 'Aksi transaksi & input data terkunci karena Anda sudah Absen Pulang hari ini.'
      : 'Aksi transaksi & input data terkunci karena Anda belum Absen Masuk hari ini.';

  static SalesAbsensiStatus watch(BuildContext context) {
    final absensi = context.watch<AbsensiProvider>();
    final sales = context.watch<SalesProvider>();
    final absensiMasuk = absensi.isSales && absensi.isSudahAbsenMasukHariIni;
    final absensiPulang = absensi.isSales && absensi.isSudahAbsenPulangHariIni;
    return SalesAbsensiStatus(
      isAbsenMasuk: absensiMasuk || sales.isSudahAbsenMasukHariIni,
      isAbsenPulang: absensiPulang || sales.isSudahAbsenPulangHariIni,
    );
  }

  static SalesAbsensiStatus read(BuildContext context) {
    final absensi = context.read<AbsensiProvider>();
    final sales = context.read<SalesProvider>();
    final absensiMasuk = absensi.isSales && absensi.isSudahAbsenMasukHariIni;
    final absensiPulang = absensi.isSales && absensi.isSudahAbsenPulangHariIni;
    return SalesAbsensiStatus(
      isAbsenMasuk: absensiMasuk || sales.isSudahAbsenMasukHariIni,
      isAbsenPulang: absensiPulang || sales.isSudahAbsenPulangHariIni,
    );
  }
}

class SalesAbsensiGuard {
  SalesAbsensiGuard._();

  /// Membuka halaman Absensi Sales dan menyegarkan status absensi + dashboard saat kembali.
  static Future<void> openAbsensi(BuildContext context, {String? type}) async {
    final status = SalesAbsensiStatus.read(context);
    final resolvedType =
        type ?? ((status.isAbsenMasuk && !status.isAbsenPulang) ? 'pulang' : 'masuk');

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SalesAbsensiScreen(type: resolvedType),
      ),
    );

    if (context.mounted) {
      final absensi = context.read<AbsensiProvider>();
      absensi.setRole(true);
      await Future.wait([
        absensi.fetchHistory(),
        context.read<SalesProvider>().fetchSalesDashboard(),
      ]);
    }
  }

  /// Menampilkan SnackBar peringatan jika terkunci, seragam dengan fitur Kandang.
  static void showLockedSnackBar(BuildContext context, SalesAbsensiStatus status) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(status.snackbarMessage),
        backgroundColor: Colors.red.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        action: status.isAbsenPulang
            ? null
            : SnackBarAction(
                label: 'ABSEN',
                textColor: Colors.white,
                onPressed: () {
                  final navContext =
                      context.mounted ? context : rootNavigatorKey.currentContext;
                  if (navContext != null && navContext.mounted) {
                    openAbsensi(navContext, type: 'masuk');
                  }
                },
              ),
      ),
    );
  }

  /// Menjalankan [onAllowed] jika sudah Absen Masuk & belum Absen Pulang;
  /// jika terkunci, menampilkan SnackBar peringatan dengan pintasan Absen.
  static void runOrShowLocked(BuildContext context, VoidCallback onAllowed) {
    final status = SalesAbsensiStatus.read(context);
    if (status.isLocked) {
      showLockedSnackBar(context, status);
      return;
    }
    onAllowed();
  }
}

/// Banner peringatan merah yang muncul di bagian atas halaman saat aksi Sales terkunci.
class SalesAbsensiLockBanner extends StatelessWidget {
  final EdgeInsetsGeometry margin;

  const SalesAbsensiLockBanner({
    super.key,
    this.margin = const EdgeInsets.only(bottom: 16),
  });

  @override
  Widget build(BuildContext context) {
    final status = SalesAbsensiStatus.watch(context);
    if (!status.isLocked) return const SizedBox.shrink();

    return Container(
      margin: margin,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, color: Colors.red.shade700, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              status.bannerMessage,
              style: TextStyle(
                color: Colors.red.shade700,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (!status.isAbsenPulang) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => SalesAbsensiGuard.openAbsensi(context, type: 'masuk'),
              style: TextButton.styleFrom(
                backgroundColor: Colors.red.shade600,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                'ABSEN',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
