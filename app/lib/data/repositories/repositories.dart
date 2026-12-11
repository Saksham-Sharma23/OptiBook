import '../models/bill.dart';
import '../models/customer.dart';
import '../models/prescription.dart';
import '../models/shop.dart';
import '../models/trash.dart';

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
/// (a page, a search, dues, open orders, today…) so the app never downloads
/// every record.
///
/// "Delete" moves records to the Trash ([TrashRepository]); they can be restored
/// for [kTrashKeep].

/// Records per page in the lists; "Show more" adds another page.
const kPageSize = 50;

/// Most results a search returns.
const kSearchLimit = 50;

/// Records found per call of `upgradeOldRecords`.
const kUpgradeBatch = 400;

/// Records written per batch when upgrading. Small on purpose: every write's security
/// check reads the caller's membership, Firestore allows few such reads per batch, and
/// one record the rules refuse fails its whole batch. One big batch of old records was
/// refused on the dev project, while the same records one by one were accepted.
const kUpgradeWriteBatch = 10;

/// Most open orders listed (see [BillRepository.watchOpenOrders]).
const kMaxOpenOrders = 500;

/// Customers per query for their amounts due (Firestore allows 30 values in `in`).
const kDueChunk = 30;

/// The figures on Home that would otherwise need every open or unpaid bill.
class BillTotals {
  const BillTotals({
    required this.dueBills,
    required this.pendingDues,
    required this.readyOrders,
    required this.inProgressOrders,
  });

  /// Delivered bills not fully paid, and what they still owe.
  final int dueBills;
  final double pendingDues;

  /// Orders ready for pick-up, and ordered or at the lab.
  final int readyOrders;
  final int inProgressOrders;
}

abstract class CustomerRepository {
  /// The first [limit] customers, sorted by name.
  Stream<List<Customer>> watchPage({int limit = kPageSize});

  /// Customers matching every word of [query] (name or city word prefixes, mobile
  /// number), sorted by name. An empty query gives the first page.
  Stream<List<Customer>> search(String query, {int limit = kSearchLimit});

  Stream<Customer?> watch(String id);
  Future<Customer?> get(String id);
  Future<Customer?> findByMobile(String mobile);

  /// Customers whose stored birthday ("MM-dd", see `birthdayKey`) is one of [days]
  /// (at most 30). Only they are read, however many customers the shop has.
  Stream<List<Customer>> watchBirthdays(List<String> days);

  /// Creates when [Customer.id] is empty, otherwise updates. Returns the saved record.
  /// Renaming also updates the copied name/mobile on the customer's bills and prescriptions.
  Future<Customer> save(Customer customer);

  /// Moves the customer, with their prescriptions and bills, to the Trash.
  Future<void> delete(String id);

  /// Number of customers, or null when it can't be counted (e.g. offline).
  Future<int?> count();

  /// Every customer, read from the server (for export). Throws when offline.
  Future<List<Customer>> all();

  /// Adds search keywords to records saved by older versions of the app.
  /// Returns how many were upgraded; 0 means none are left.
  Future<int> upgradeOldRecords();
}

abstract class PrescriptionRepository {
  /// Newest first, optionally only those dated [from] to [to] (whole days, inclusive).
  Stream<List<Prescription>> watchRecent({int limit = kPageSize, DateTime? from, DateTime? to});

  /// Prescriptions matching every word of [query] (customer name, mobile, RX number), newest first.
  Stream<List<Prescription>> search(String query, {int limit = kSearchLimit});

  Stream<List<Prescription>> watchForCustomer(String customerId);
  Stream<Prescription?> watch(String id);
  Future<Prescription?> get(String id);

  /// Creates when id is empty, otherwise updates. Never waits for the network: a new
  /// record may come back with a temporary number (RX-T-XXXX), replaced by the next
  /// permanent one as soon as the server has the record.
  Future<Prescription> save(Prescription rx);

  /// Swaps one photo entry, [from] → [to] (a photo on this phone → its Drive copy),
  /// leaving everything else as stored: an edit made meanwhile, here or on another
  /// phone, is kept. False if the prescription is gone or no longer has [from].
  /// Needs the server (the upload that comes first does too); throws when offline.
  Future<bool> replacePhoto(String id, String from, String to);

  /// Moves the prescription to the Trash.
  Future<void> delete(String id);

  /// Every prescription, read from the server (for export). Throws when offline.
  Future<List<Prescription>> all();

  /// See [CustomerRepository.upgradeOldRecords].
  Future<int> upgradeOldRecords();

  /// Total number of prescriptions, or null when it can't be counted (e.g. offline).
  Future<int?> count();

  /// Replaces temporary offline numbers (RX-T-XXXX) with permanent ones.
  /// Returns how many were fixed; does nothing while offline.
  Future<int> finalizePendingNumbers();

  /// The number the next new record will most likely get (e.g. RX-0008), for the
  /// form header. Null if unknown (offline before the counter was ever read).
  /// Another phone saving first can take it; [save] returns the number actually given.
  Future<String?> previewNextNumber();
}

abstract class BillRepository {
  /// Newest first, optionally only those with [status].
  Stream<List<Bill>> watchRecent({int limit = kPageSize, OrderStatus? status});

  /// Bills matching every word of [query] (customer name, mobile, bill number), newest first.
  Stream<List<Bill>> search(String query, {int limit = kSearchLimit});

  /// Bills owed: delivered and not fully paid ([Bill.isDue]), newest first, the first [limit].
  Stream<List<Bill>> watchDue({int limit = kPageSize});

  /// Bills of these customers with money still to collect (any status), for the
  /// amounts due on the Customers list. Reads only those bills.
  Stream<List<Bill>> watchDueFor(List<String> customerIds);

  /// Orders not yet delivered (ordered, in lab, ready), newest first; at most
  /// [kMaxOpenOrders], the most a shop has on the go at once.
  Stream<List<Bill>> watchOpenOrders();

  /// What Home counts: money owed, orders ready and in progress. Counted by the
  /// server (a few reads, however many bills), or from the phone's copy when offline.
  /// A one-off answer: watch [changes] to know when to ask again.
  Future<BillTotals> totals();

  /// Emits after this phone changes a bill, once the change has reached the cloud
  /// (or after a few seconds if it hasn't: offline), so [totals] can be asked again.
  Stream<void> get changes;

  /// Bills created on [day] or that received a payment on [day].
  Stream<List<Bill>> watchActivityOn(DateTime day);

  Stream<List<Bill>> watchForCustomer(String customerId);
  Stream<Bill?> watch(String id);
  Future<Bill?> get(String id);

  /// Creates when id is empty, otherwise updates. Never waits for the network: a new
  /// bill may come back with a temporary number (INV-T-XXXX), replaced by the next
  /// permanent one as soon as the server has the bill.
  ///
  /// An update needs [original], the copy the change was made from: only what differs
  /// from it is written (see [BillPatch]), so payments and edits made on another phone
  /// meanwhile are kept. If an edit field changed and someone else edited the bill
  /// first, the cloud refuses the write and the user is told (see WriteTracker).
  /// Returns the bill as it will be stored.
  Future<Bill> save(Bill bill, {Bill? original});

  /// Moves the bill to the Trash.
  Future<void> delete(String id);

  /// Every bill, read from the server (for export). Throws when offline.
  Future<List<Bill>> all();

  /// See [CustomerRepository.upgradeOldRecords].
  Future<int> upgradeOldRecords();

  /// Total number of bills, or null when it can't be counted (e.g. offline).
  Future<int?> count();

  /// Replaces temporary offline numbers (INV-T-XXXX) with permanent ones.
  /// Returns how many were fixed; does nothing while offline.
  Future<int> finalizePendingNumbers();

  /// The number the next new record will most likely get (e.g. INV-0042), for the
  /// form header. Null if unknown (offline before the counter was ever read).
  /// Another phone saving first can take it; [save] returns the number actually given.
  Future<String?> previewNextNumber();
}

/// Deleted records (owner only).
abstract class TrashRepository {
  /// Everything in the Trash, newest first.
  Stream<List<TrashEntry>> watch();

  /// Puts the group back where it was. A bill or prescription whose customer is
  /// also in the Trash brings the customer (and their group) back too.
  Future<void> restore(String groupId);

  /// Removes the group for good.
  Future<void> purge(String groupId);

  /// Removes everything in the Trash for good.
  Future<void> empty();

  /// Removes what has been in the Trash longer than [kTrashKeep]. Returns how many.
  Future<int> purgeExpired({DateTime? now});
}

abstract class SettingsRepository {
  Stream<ShopSettings> watch();

  /// One-off read (use instead of `watch().first`).
  Future<ShopSettings> get();
  Future<void> save(ShopSettings settings);

  /// Replaces the shop's price list (owner only). Saved apart from the other
  /// settings, so editing one never overwrites the other.
  Future<void> savePriceList(List<PriceItem> items);
}

/// Where prescription photos are kept. Local files now, the owner's Google Drive in B3.
abstract class PhotoStore {
  /// Takes a picked image path, stores a compressed copy, returns its stored path/URL.
  Future<String> store(String pickedPath);
  Future<void> remove(String storedPath);
}
