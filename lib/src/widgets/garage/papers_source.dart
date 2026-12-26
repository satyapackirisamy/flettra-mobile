import '../../services/api_papers.dart';
import '../../services/api_service.dart';

/// Where the Garage reads and writes the rider's papers. A test passes its
/// own; [PapersSource.mine] uses the server.
///
/// There is no read-only kind: papers are only ever shown to their owner.
class PapersSource {
  const PapersSource({
    required this.load,
    required this.setPaper,
    required this.clearPaper,
    required this.setLicence,
    required this.clearLicence,
    required this.setOdometer,
    this.now = DateTime.now,
  });

  factory PapersSource.mine([ApiService? api]) {
    final service = api ?? ApiService();
    return PapersSource(
      load: service.getMyPapers,
      setPaper: service.setVehiclePaper,
      clearPaper: service.clearVehiclePaper,
      setLicence: service.setLicence,
      clearLicence: service.clearLicence,
      setOdometer: service.setOdometer,
    );
  }

  final Future<GaragePapers> Function() load;

  /// [body] comes from [paperPayload]. Answers the paper as saved, or null
  /// when the server's answer could not be read.
  final Future<VehiclePaper?> Function(
      String vehicleId, PaperKind kind, Map<String, dynamic> body) setPaper;
  final Future<void> Function(String vehicleId, PaperKind kind) clearPaper;
  final Future<VehiclePaper?> Function(Map<String, dynamic> body) setLicence;
  final Future<void> Function() clearLicence;
  final Future<void> Function(String vehicleId, int? km) setOdometer;

  /// The clock the chips count from. A test fixes it.
  final DateTime Function() now;

  /// Today in India, the calendar the reminders go by.
  DateTime get today => indiaToday(now());
}
