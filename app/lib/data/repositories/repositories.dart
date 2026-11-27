import '../models/bill.dart';
import '../models/customer.dart';
import '../models/prescription.dart';
import '../models/shop.dart';

/// Backend contract. The UI only talks to these interfaces.
///
/// Implementations:
/// * `memory_repositories.dart`: demo data, used until a shop is signed in.
/// * `firestore_repositories.dart`: Cloud Firestore, scoped to one shop.
///
/// `providers.dart` decides which one is used.
///
/// Streams mirror Firestore snapshot listeners: they emit the current value
/// immediately and again after every change. List queries are targeted
/// (recent, due, open, today…) so the app never downloads every record.

/// Default size of "recent" lists. Older records are reached through a
/// customer's profile; full paging and search arrive in phase B4.
const kRecentLimit = 100;

abstract class CustomerRepository {
  /// All customers, sorted by name.
  Stream<List<Customer>> watchAll();
  Stream<Customer?> watch(String id);
  Future<Customer?> get(String id);
  Future<Customer?> findByMobile(String mobile);

  /// Creates when [Customer.id] is empty, otherwise updates. Returns the saved record.
  /// Renaming also updates the copied name/mobile on the customer's bills and prescriptions.
  Future<Customer> save(Customer customer);

  /// Deletes the customer together with their prescriptions and bills.
  Future<void> delete(String id);
}

abstract class PrescriptionRepository {
  /// Newest first.
  Stream<List<Prescription>> watchRecent({int limit = kRecentLimit});
  Stream<List<Prescription>> watchForCustomer(String customerId);
  Stream<Prescription?> watch(String id);
  Future<Prescription?> get(String id);

  /// Creates when id is empty (assigning the next RX number), otherwise updates.
  Future<Prescription> save(Prescription rx);
  Future<void> delete(String id);

  /// Total number of prescriptions, or null when it can't be counted (e.g. offline).
  Future<int?> count();

  /// Replaces temporary offline numbers (RX-T-XXXX) with permanent ones.
  /// Returns how many were fixed; does nothing while offline.
  Future<int> finalizePendingNumbers();
}

abstract class BillRepository {
  /// Newest first.
  Stream<List<Bill>> watchRecent({int limit = kRecentLimit});

  /// Bills with a balance still to collect, newest first.
  Stream<List<Bill>> watchDue();

  /// Orders not yet delivered (ordered, in lab, ready), newest first.
  Stream<List<Bill>> watchOpenOrders();

  /// Bills created on [day] or that received a payment on [day].
  Stream<List<Bill>> watchActivityOn(DateTime day);

  Stream<List<Bill>> watchForCustomer(String customerId);
  Stream<Bill?> watch(String id);
  Future<Bill?> get(String id);

  /// Creates when id is empty (assigning the next bill number), otherwise updates.
  Future<Bill> save(Bill bill);
  Future<void> delete(String id);

  /// Total number of bills, or null when it can't be counted (e.g. offline).
  Future<int?> count();

  /// Replaces temporary offline numbers (INV-T-XXXX) with permanent ones.
  /// Returns how many were fixed; does nothing while offline.
  Future<int> finalizePendingNumbers();
}

abstract class SettingsRepository {
  Stream<ShopSettings> watch();

  /// One-off read (use instead of `watch().first`).
  Future<ShopSettings> get();
  Future<void> save(ShopSettings settings);
}

/// Where prescription photos are kept. Local files now, the owner's Google Drive in B3.
abstract class PhotoStore {
  /// Takes a picked image path, stores a compressed copy, returns its stored path/URL.
  Future<String> store(String pickedPath);
  Future<void> remove(String storedPath);
}
