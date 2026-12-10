import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

const CloudSession kTestOwnerSession = CloudSession(
  serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
  token: 'tok_test_owner_v0317',
  userId: 'u_test_owner',
  email: 'admin@akkaraphon.local',
  displayName: 'เจ้าของร้าน (Test)',
  role: 'OWNER',
  canViewPayroll: true,
  expiresAt: '2099-12-31T00:00:00.000Z',
);

/// Authenticates the active test database & [CloudSyncService] as an `OWNER`
/// account for legacy test suites that verify `OWNER / OFFICE` pricing,
/// Formula Studio, quotations, and financial ERP workflows.
Future<void> signInTestOwner() async {
  await AppDatabase.instance.setCloudSessionExpired(false);
  await AppDatabase.instance.saveCloudSession(kTestOwnerSession);
  await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
}
