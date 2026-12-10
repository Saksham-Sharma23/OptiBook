// Security-rule tests against the Firestore emulator.
// Run from app/:
//   firebase emulators:exec --only firestore --project demo-optibook "npm --prefix firebase/rules-test test"
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import {
  arrayUnion, collection, count, deleteDoc, deleteField, doc, getAggregateFromServer, getCountFromServer, getDoc,
  getDocs, query, runTransaction, serverTimestamp, setDoc, sum, Timestamp, updateDoc, where, writeBatch,
} from 'firebase/firestore';

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'optibook-rules-test',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});

after(async () => env?.cleanup());

// ---------------------------------------------------------------- fixtures

const now = Timestamp.fromDate(new Date('2026-11-27T10:00:00Z'));

/** Audit stamps the app adds to every write (see _ShopStore.stamped). */
const stamp = (uid, { create = false } = {}) => ({
  updatedAt: serverTimestamp(),
  updatedBy: uid,
  schema: 1,
  ...(create ? { createdBy: uid } : {}),
});

const customer = (uid, extra = {}) => ({
  name: 'Ramesh Kumar', nameLower: 'ramesh kumar', mobile: '9876543210', altMobile: '', age: 42, gender: 'M',
  city: 'Jaipur', address: '', notes: '', createdAt: now, ...stamp(uid, { create: true }), ...extra,
});

const eye = { sph: -1.25, cyl: -0.5, axis: 90, add: null, va: '6/6' };
const rx = (uid, extra = {}) => ({
  rxNo: 'RX-0001', customerId: 'c1', customerName: 'Ramesh Kumar', customerMobile: '9876543210', date: now,
  type: 'spectacle', source: 'inShop', right: eye, left: eye, ipdDistance: 62, ipdNear: null, checkedBy: '',
  doctorName: '', remarks: '', notes: '', photoPaths: [], numberPending: false, ...stamp(uid, { create: true }), ...extra,
});

const bill = (uid, extra = {}) => ({
  billNo: 'INV-0002', customerId: 'c1', customerName: 'Ramesh Kumar', customerMobile: '9876543210',
  prescriptionId: null, date: now, items: [{ name: 'Frame', category: 'frame', qty: 1, rate: 1500 }],
  discountType: 'flat', discountValue: 0, payments: [], status: 'ordered', deliveryDate: null, terms: [], notes: '',
  total: 1500, balance: 1500, hasDue: true, dateDay: '2026-11-27', paymentDays: [], numberPending: false,
  ...stamp(uid, { create: true }), ...extra,
});

const settings = {
  name: 'Shop A', ownerName: 'Alice', phone: '9999999999', address: '', gstin: '', billPrefix: 'INV', rxPrefix: 'RX',
  terms: ['No returns'], footer: 'Thank you',
};

// Shop A: owner alice, active staff sam, deactivated staff dan. Shop B: owner bob.
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'shops/A'), { ...settings, ownerUid: 'alice', plan: 'free', createdAt: now });
    await setDoc(doc(db, 'shops/A/members/alice'), { role: 'owner', active: true });
    await setDoc(doc(db, 'shops/A/members/sam'), { role: 'staff', active: true });
    await setDoc(doc(db, 'shops/A/members/dan'), { role: 'staff', active: false });
    await setDoc(doc(db, 'shops/A/counters/bill'), { value: 1 });
    await setDoc(doc(db, 'shops/A/counters/rx'), { value: 1 });
    await setDoc(doc(db, 'shops/A/customers/c1'), { ...customer('alice'), updatedAt: now });
    await setDoc(doc(db, 'shops/A/bills/b1'), { ...bill('alice'), billNo: 'INV-0001', updatedAt: now });
    await setDoc(doc(db, 'shops/A/bills/temp'), { ...bill('sam'), billNo: 'INV-T-7F3K', numberPending: true, updatedAt: now });
    await setDoc(doc(db, 'shops/A/prescriptions/r1'), { ...rx('alice'), updatedAt: now });
    await setDoc(doc(db, 'users/alice'), { shopId: 'A', role: 'owner', name: 'Alice', email: 'alice@example.com' });
    await setDoc(doc(db, 'users/sam'), { shopId: 'A', role: 'staff', name: 'Sam', email: 'sam@example.com' });
    await setDoc(doc(db, 'shops/B'), { ...settings, name: 'Shop B', ownerUid: 'bob', plan: 'free', createdAt: now });
    await setDoc(doc(db, 'shops/B/members/bob'), { role: 'owner', active: true });
    await setDoc(doc(db, 'shops/B/customers/x1'), { ...customer('bob'), name: 'Secret', updatedAt: now });
  });
});

const verified = { email_verified: true };
const as = (uid, token = verified) => env.authenticatedContext(uid, token).firestore();
const anon = () => env.unauthenticatedContext().firestore();

/** The batch AuthService.createShop writes. */
function setupBatch(db, uid, shopId, { shop = {}, member = {}, user = {}, skip = [] } = {}) {
  const b = writeBatch(db);
  if (!skip.includes('shop')) {
    b.set(doc(db, `shops/${shopId}`), { ...settings, ownerUid: uid, plan: 'free', createdAt: serverTimestamp(), ...shop });
  }
  if (!skip.includes('member')) {
    b.set(doc(db, `shops/${shopId}/members/${uid}`), { name: 'C', email: 'c@example.com', role: 'owner', active: true, joinedAt: serverTimestamp(), ...member });
  }
  if (!skip.includes('counters')) {
    b.set(doc(db, `shops/${shopId}/counters/bill`), { value: 0 });
    b.set(doc(db, `shops/${shopId}/counters/rx`), { value: 0 });
  }
  if (!skip.includes('user')) {
    b.set(doc(db, `users/${uid}`), { shopId, role: 'owner', name: 'C', email: 'c@example.com', createdAt: serverTimestamp(), ...user });
  }
  return b.commit();
}

// ---------------------------------------------------------------- access

describe('signed-out users', () => {
  test('cannot read or write anything', async () => {
    await assertFails(getDoc(doc(anon(), 'shops/A/customers/c1')));
    await assertFails(getDoc(doc(anon(), 'shops/A')));
    await assertFails(setDoc(doc(anon(), 'shops/Z'), { ...settings, ownerUid: 'x', plan: 'free', createdAt: serverTimestamp() }));
  });
});

describe('shop isolation', () => {
  test('owner of shop B cannot read or write shop A', async () => {
    const bob = as('bob');
    await assertFails(getDoc(doc(bob, 'shops/A/customers/c1')));
    await assertFails(getDocs(collection(bob, 'shops/A/customers')));
    await assertFails(setDoc(doc(bob, 'shops/A/customers/evil'), customer('bob')));
  });

  test('a signed-in stranger cannot join a shop as owner', async () => {
    await assertFails(setDoc(doc(as('mallory'), 'shops/A/members/mallory'), { role: 'owner', active: true }));
  });

  test('a stranger cannot point their profile at another shop', async () => {
    await assertFails(setDoc(doc(as('mallory'), 'users/mallory'), { shopId: 'A', role: 'owner' }));
  });

  test('Home’s totals: members can count their own shop’s bills, nobody else can', async () => {
    const owed = (db) => query(collection(db, 'shops/A/bills'), where('hasDue', '==', true), where('status', '==', 'delivered'));
    await assertSucceeds(getAggregateFromServer(owed(as('alice')), { n: count(), due: sum('balance') }));
    await assertSucceeds(getCountFromServer(query(collection(as('sam'), 'shops/A/bills'), where('status', '==', 'ready'))));
    await assertFails(getAggregateFromServer(owed(as('bob')), { n: count(), due: sum('balance') }));
    await assertFails(getCountFromServer(collection(anon(), 'shops/A/bills')));
  });

  test('unknown collections are denied', async () => {
    await assertFails(setDoc(doc(as('alice'), 'shops/A/anything/z'), { a: 1 }));
    await assertFails(setDoc(doc(as('alice'), 'other/z'), { a: 1 }));
  });
});

describe('deactivated member', () => {
  test('is locked out immediately', async () => {
    const dan = as('dan');
    await assertFails(getDoc(doc(dan, 'shops/A/customers/c1')));
    await assertFails(setDoc(doc(dan, 'shops/A/bills/b9'), bill('dan')));
  });
});

// ---------------------------------------------------------------- owner and staff

describe('owner', () => {
  test('reads and writes valid customers, prescriptions and bills', async () => {
    const alice = as('alice');
    await assertSucceeds(getDoc(doc(alice, 'shops/A/customers/c1')));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/customers/c2'), customer('alice')));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/prescriptions/r2'), rx('alice', { rxNo: 'RX-0002' })));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/bills/b2'), bill('alice')));
  });

  test('can delete records', async () => {
    await assertSucceeds(deleteDoc(doc(as('alice'), 'shops/A/bills/b1')));
  });

  test('can update shop settings with audit stamps', async () => {
    await assertSucceeds(updateDoc(doc(as('alice'), 'shops/A'), { name: 'Shop A Opticals', updatedAt: serverTimestamp(), updatedBy: 'alice' }));
  });

  test('cannot change ownerUid, plan or createdAt', async () => {
    const alice = as('alice');
    const s = { updatedAt: serverTimestamp(), updatedBy: 'alice' };
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, ownerUid: 'bob' }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, plan: 'pro' }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, createdAt: Timestamp.fromDate(new Date('2020-01-01')) }));
  });

  test('cannot save invalid settings', async () => {
    const alice = as('alice');
    const s = { updatedAt: serverTimestamp(), updatedBy: 'alice' };
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, billPrefix: 'INV-T' })); // would look temporary
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, gstin: 'not-a-gstin' }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, name: 'x'.repeat(101) }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, terms: Array(11).fill('t') }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, plan2: 'x' }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { name: 'No stamps' }));
  });

  test('can save the price list, up to 200 entries', async () => {
    const alice = as('alice');
    const s = { updatedAt: serverTimestamp(), updatedBy: 'alice' };
    const item = { name: 'Blue-cut lens', category: 'lens', price: 1200 };
    await assertSucceeds(updateDoc(doc(alice, 'shops/A'), { ...s, priceList: [item] }));
    await assertSucceeds(updateDoc(doc(alice, 'shops/A'), { ...s, priceList: Array(200).fill(item) }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, priceList: Array(201).fill(item) }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { ...s, priceList: 'not a list' }));
    await assertFails(updateDoc(doc(alice, 'shops/A'), { priceList: [item] })); // no audit stamps
  });

  test('can add staff but cannot deactivate themselves', async () => {
    const alice = as('alice');
    await assertSucceeds(setDoc(doc(alice, 'shops/A/members/neha'), { role: 'staff', active: true }));
    await assertFails(updateDoc(doc(alice, 'shops/A/members/alice'), { active: false }));
    await assertFails(setDoc(doc(alice, 'shops/A/members/neha'), { role: 'admin', active: true }));
    await assertFails(setDoc(doc(alice, 'shops/A/members/neha'), { role: 'staff', active: true, extra: 1 }));
  });
});

describe('staff', () => {
  test('can create and edit customers and bills', async () => {
    const sam = as('sam');
    await assertSucceeds(setDoc(doc(sam, 'shops/A/customers/c3'), customer('sam', { name: 'Walk-in' })));
    await assertSucceeds(updateDoc(doc(sam, 'shops/A/bills/b1'), { status: 'ready', version: 1, ...stamp('sam') }));
  });

  test('cannot delete records, change settings or promote themselves', async () => {
    const sam = as('sam');
    await assertFails(deleteDoc(doc(sam, 'shops/A/bills/b1')));
    await assertFails(deleteDoc(doc(sam, 'shops/A/customers/c1')));
    await assertFails(updateDoc(doc(sam, 'shops/A'), { name: 'Hijacked', updatedAt: serverTimestamp(), updatedBy: 'sam' }));
    await assertFails(updateDoc(doc(sam, 'shops/A'), { priceList: [], updatedAt: serverTimestamp(), updatedBy: 'sam' }));
    await assertFails(updateDoc(doc(sam, 'shops/A/members/sam'), { role: 'owner' }));
    await assertFails(updateDoc(doc(sam, 'users/sam'), { role: 'owner' }));
  });
});

// ---------------------------------------------------------------- validation

describe('document validation', () => {
  const sam = () => as('sam');

  test('rejects unknown fields', async () => {
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { isAdmin: true })));
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { junk: 'x' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/prescriptions/r4'), rx('sam', { junk: 'x' })));
  });

  test('rejects oversized strings', async () => {
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { notes: 'x'.repeat(501) })));
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { name: 'x'.repeat(101) })));
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { notes: 'x'.repeat(501) })));
    await assertFails(setDoc(doc(sam(), 'shops/A/prescriptions/r4'), rx('sam', { remarks: 'x'.repeat(501) })));
    await assertSucceeds(setDoc(doc(sam(), 'shops/A/customers/c5'), customer('sam', { notes: 'x'.repeat(500) })));
  });

  test('rejects oversized lists', async () => {
    const item = { name: 'Frame', category: 'frame', qty: 1, rate: 1 };
    const pay = { amount: 1, mode: 'cash', date: now };
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { items: Array(101).fill(item) })));
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { payments: Array(51).fill(pay) })));
    await assertFails(setDoc(doc(sam(), 'shops/A/prescriptions/r4'), rx('sam', { photoPaths: Array(21).fill('p') })));
    await assertSucceeds(setDoc(doc(sam(), 'shops/A/bills/b5'), bill('sam', { items: Array(100).fill(item), payments: Array(50).fill(pay) })));
  });

  test('rejects wrong types and values', async () => {
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { total: '1500' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { status: 'shipped' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { total: -5 })));
    await assertFails(setDoc(doc(sam(), 'shops/A/bills/b4'), bill('sam', { date: '2026-11-27' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { age: 'forty' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { gender: 'X' })));
    await assertSucceeds(setDoc(doc(sam(), 'shops/A/customers/d1'), customer('sam', { dob: '1992-03-14' })));
    await assertSucceeds(setDoc(doc(sam(), 'shops/A/customers/d2'), customer('sam', { dob: '' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { dob: '14/03/1992' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { dob: now })));
    await assertSucceeds(setDoc(doc(sam(), 'shops/A/customers/d3'), customer('sam', { dob: '1992-03-14', birthday: '03-14' })));
    await assertSucceeds(setDoc(doc(sam(), 'shops/A/customers/d4'), customer('sam', { dob: '', birthday: '' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { birthday: '14 March' })));
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), customer('sam', { birthday: 314 })));
    await assertFails(setDoc(doc(sam(), 'shops/A/prescriptions/r4'), rx('sam', { right: { ...eye, sph: 99 } })));
    await assertFails(setDoc(doc(sam(), 'shops/A/prescriptions/r4'), rx('sam', { left: { ...eye, prism: 2 } })));
  });

  test('requires the name and mobile on a customer', async () => {
    const { name, ...noName } = customer('sam');
    await assertFails(setDoc(doc(sam(), 'shops/A/customers/c4'), noName));
  });
});

describe('audit stamps', () => {
  test('rejects a forged updatedBy or createdBy', async () => {
    const sam = as('sam');
    await assertFails(setDoc(doc(sam, 'shops/A/customers/c4'), customer('sam', { updatedBy: 'alice' })));
    await assertFails(setDoc(doc(sam, 'shops/A/customers/c4'), customer('sam', { createdBy: 'alice' })));
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/b1'), { status: 'ready', ...stamp('alice') }));
  });

  test('rejects missing or client-chosen timestamps', async () => {
    const sam = as('sam');
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/b1'), { status: 'ready', updatedBy: 'sam' }));
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/b1'), { status: 'ready', updatedBy: 'sam', updatedAt: now }));
  });

  test('createdBy cannot be changed later', async () => {
    await assertFails(updateDoc(doc(as('sam'), 'shops/A/bills/b1'), { createdBy: 'sam', ...stamp('sam') }));
  });
});

describe('bill and Rx numbers', () => {
  test('a permanent number cannot be changed', async () => {
    await assertFails(updateDoc(doc(as('alice'), 'shops/A/bills/b1'), { billNo: 'INV-0099', ...stamp('alice') }));
    await assertFails(updateDoc(doc(as('alice'), 'shops/A/prescriptions/r1'), { rxNo: 'RX-0099', ...stamp('alice') }));
  });

  test('a temporary number can be replaced once, together with the counter', async () => {
    const sam = as('sam');
    await assertSucceeds(runTransaction(sam, async (tx) => {
      const c = await tx.get(doc(sam, 'shops/A/counters/bill'));
      tx.set(doc(sam, 'shops/A/counters/bill'), { value: c.data().value + 1 });
      tx.update(doc(sam, 'shops/A/bills/temp'), { billNo: 'INV-0002', numberPending: false, ...stamp('sam') });
    }));
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/temp'), { billNo: 'INV-0050', ...stamp('sam') }));
  });

  test('numberPending cannot be switched back on', async () => {
    await assertFails(updateDoc(doc(as('sam'), 'shops/A/bills/b1'), { numberPending: true, ...stamp('sam') }));
  });
});

describe('counters', () => {
  test('go up by exactly one', async () => {
    await assertSucceeds(setDoc(doc(as('sam'), 'shops/A/counters/bill'), { value: 2 }));
  });

  test('staff cannot reset, jump or delete them', async () => {
    const sam = as('sam');
    await assertFails(setDoc(doc(sam, 'shops/A/counters/bill'), { value: 0 }));
    await assertFails(setDoc(doc(sam, 'shops/A/counters/bill'), { value: 6 }));
    await assertFails(setDoc(doc(sam, 'shops/A/counters/bill'), { value: 2, note: 'x' }));
    await assertFails(deleteDoc(doc(sam, 'shops/A/counters/bill')));
  });

  test('the owner cannot set them either', async () => {
    await assertFails(setDoc(doc(as('alice'), 'shops/A/counters/rx'), { value: 0 }));
    await assertFails(setDoc(doc(as('alice'), 'shops/A/counters/rx'), { value: 100 }));
  });

  test('only the bill and rx counters exist', async () => {
    await assertFails(setDoc(doc(as('alice'), 'shops/A/counters/other'), { value: 1 }));
  });
});

// ---------------------------------------------------------------- shop setup

describe('creating a new shop', () => {
  test('a verified user creates shop, owner, counters and profile in one batch', async () => {
    await assertSucceeds(setupBatch(as('carol'), 'carol', 'C'));
  });

  test('an unverified email account cannot create a shop', async () => {
    await assertFails(setupBatch(as('carol', { email_verified: false }), 'carol', 'C'));
  });

  test('the shop cannot be created without its owner membership or profile', async () => {
    await assertFails(setupBatch(as('carol'), 'carol', 'C', { skip: ['member'] }));
    await assertFails(setupBatch(as('carol'), 'carol', 'C', { skip: ['user'] }));
  });

  test('cannot create a shop on someone else’s behalf', async () => {
    await assertFails(setupBatch(as('carol'), 'carol', 'D', { shop: { ownerUid: 'alice' } }));
  });

  test('cannot choose a paid plan or extra fields', async () => {
    await assertFails(setupBatch(as('carol'), 'carol', 'C', { shop: { plan: 'pro' } }));
    await assertFails(setupBatch(as('carol'), 'carol', 'C', { shop: { ownerUid2: 'x' } }));
  });

  test('cannot start counters above zero', async () => {
    const carol = as('carol');
    const b = writeBatch(carol);
    b.set(doc(carol, 'shops/C'), { ...settings, ownerUid: 'carol', plan: 'free', createdAt: serverTimestamp() });
    b.set(doc(carol, 'shops/C/members/carol'), { role: 'owner', active: true });
    b.set(doc(carol, 'shops/C/counters/bill'), { value: 500 });
    b.set(doc(carol, 'users/carol'), { shopId: 'C', role: 'owner' });
    await assertFails(b.commit());
  });

  test('an account can create only one shop', async () => {
    await assertSucceeds(setupBatch(as('carol'), 'carol', 'C'));
    await assertFails(setupBatch(as('carol'), 'carol', 'C2'));
  });

  test('cannot take over an existing shop', async () => {
    await assertFails(setupBatch(as('carol'), 'carol', 'A'));
  });

  test('users can only read and write their own profile', async () => {
    await assertFails(getDoc(doc(as('carol'), 'users/alice')));
    await assertSucceeds(getDoc(doc(as('alice'), 'users/alice')));
  });

  test('a profile must match the membership role', async () => {
    await assertFails(setupBatch(as('carol'), 'carol', 'C', { user: { role: 'staff' } }));
    await assertFails(setDoc(doc(as('alice'), 'users/alice'), { shopId: 'B', role: 'owner' }));
  });
});

// ---------------------------------------------------------------- invites

describe('invites', () => {
  test('only the owner creates invites', async () => {
    await assertSucceeds(setDoc(doc(as('alice'), 'shops/A/invites/neha@example.com'), { role: 'staff', invitedBy: 'alice' }));
    await assertFails(setDoc(doc(as('sam'), 'shops/A/invites/x@example.com'), { role: 'staff' }));
    await assertFails(setDoc(doc(as('alice'), 'shops/A/invites/x@example.com'), { role: 'owner' }));
  });

  test('a verified invitee can read their own invite; an unverified one cannot', async () => {
    await assertSucceeds(setDoc(doc(as('alice'), 'shops/A/invites/neha@example.com'), { role: 'staff' }));
    await assertSucceeds(getDoc(doc(as('neha', { email: 'neha@example.com', email_verified: true }), 'shops/A/invites/neha@example.com')));
    await assertFails(getDoc(doc(as('fake', { email: 'neha@example.com', email_verified: false }), 'shops/A/invites/neha@example.com')));
    await assertFails(getDoc(doc(as('eve', { email: 'eve@example.com', email_verified: true }), 'shops/A/invites/neha@example.com')));
  });
});

// ---------------------------------------------------------------- B4: search, Trash, delete shop

/** What FirestoreXRepository.delete writes for one record: a copy in trash/{id}, and the record removed. */
async function trashWrites(db, uid, path, b, { data, groupId } = {}) {
  const [collection, id] = path.split('/').slice(-2);
  const snap = await getDoc(doc(db, path));
  b.set(doc(db, `shops/A/trash/${id}`), {
    collection, data: data ?? snap.data(), groupId: groupId ?? id, title: id, subtitle: '',
    deletedAt: serverTimestamp(), deletedBy: uid,
  });
  b.delete(doc(db, path));
}

async function trash(db, uid, path, opts) {
  const b = writeBatch(db);
  await trashWrites(db, uid, path, b, opts);
  return b.commit();
}

/** What TrashRepository.restore writes: the record back (re-stamped), and its Trash entry removed. */
async function restore(db, uid, id, extra = {}) {
  let entry;
  await env.withSecurityRulesDisabled(async (ctx) => {
    entry = (await getDoc(doc(ctx.firestore(), `shops/A/trash/${id}`))).data();
  });
  const b = writeBatch(db);
  b.set(doc(db, `shops/A/${entry.collection}/${id}`), { ...entry.data, updatedAt: serverTimestamp(), updatedBy: uid, schema: 2, ...extra });
  b.delete(doc(db, `shops/A/trash/${id}`));
  return b.commit();
}

describe('search keywords', () => {
  test('can be saved on customers, prescriptions and bills', async () => {
    const alice = as('alice');
    await assertSucceeds(setDoc(doc(alice, 'shops/A/customers/k1'), customer('alice', { keywords: ['r', 'ra', '987'] })));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/prescriptions/k1'), rx('alice', { keywords: ['rx-0001', '1'] })));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/bills/k1'), bill('alice', { keywords: ['inv-0002', '2'] })));
  });

  test('are limited to 100 and must be a list', async () => {
    const alice = as('alice');
    await assertFails(setDoc(doc(alice, 'shops/A/customers/k1'), customer('alice', { keywords: Array.from({ length: 101 }, (_, i) => `k${i}`) })));
    await assertFails(setDoc(doc(alice, 'shops/A/customers/k1'), customer('alice', { keywords: 'ramesh' })));
  });
});

describe('Trash', () => {
  test('the owner moves a bill to the Trash and restores it', async () => {
    const alice = as('alice');
    await assertSucceeds(trash(alice, 'alice', 'shops/A/bills/b1'));
    await assertSucceeds(getDoc(doc(alice, 'shops/A/trash/b1')));
    await assertSucceeds(restore(alice, 'alice', 'b1'));
  });

  test('restoring keeps who created the record', async () => {
    const alice = as('alice');
    await assertSucceeds(trash(alice, 'alice', 'shops/A/bills/temp')); // created by sam
    // Writing someone else as the creator is refused (yourself is an ordinary create).
    await assertFails(restore(alice, 'alice', 'temp', { createdBy: 'dan' }));
    await assertSucceeds(restore(alice, 'alice', 'temp'));
  });

  test('the Trash copy must be the real record, removed in the same batch', async () => {
    const alice = as('alice');
    const real = (await getDoc(doc(alice, 'shops/A/bills/b1'))).data();
    await assertFails(trash(alice, 'alice', 'shops/A/bills/b1', { data: { ...real, total: 1 } }));
    await assertFails(trash(alice, 'alice', 'shops/A/bills/b1', { data: {} }));
    await assertFails(setDoc(doc(alice, 'shops/A/trash/b1'), {
      collection: 'bills', data: real, groupId: 'b1', title: 'x', deletedAt: serverTimestamp(), deletedBy: 'alice',
    }));
    await assertFails(trash(as('alice'), 'sam', 'shops/A/bills/b1')); // deletedBy someone else
  });

  test('a whole customer moves in one batch of five records', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'shops/A/bills/b2'), { ...bill('alice'), billNo: 'INV-0003', updatedAt: now });
    });
    const alice = as('alice');
    const b = writeBatch(alice);
    for (const p of ['shops/A/prescriptions/r1', 'shops/A/bills/b1', 'shops/A/bills/b2', 'shops/A/bills/temp', 'shops/A/customers/c1']) {
      await trashWrites(alice, 'alice', p, b, { groupId: 'c1' });
    }
    await assertSucceeds(b.commit());
  });

  test('staff cannot trash, read, restore or purge', async () => {
    const sam = as('sam');
    await assertFails(trash(sam, 'sam', 'shops/A/bills/temp'));
    await assertSucceeds(trash(as('alice'), 'alice', 'shops/A/bills/b1'));
    await assertFails(getDoc(doc(sam, 'shops/A/trash/b1')));
    await assertFails(getDocs(collection(sam, 'shops/A/trash')));
    await assertFails(restore(sam, 'sam', 'b1'));
    await assertFails(deleteDoc(doc(sam, 'shops/A/trash/b1')));
  });

  test('a record created for someone else needs a Trash entry', async () => {
    await assertFails(setDoc(doc(as('alice'), 'shops/A/bills/n1'), bill('alice', { createdBy: 'sam' })));
  });

  test('the owner purges many entries in one batch', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      for (let i = 0; i < 30; i++) {
        await setDoc(doc(db, `shops/A/trash/t${i}`), { collection: 'bills', data: {}, groupId: 'g', title: 't', deletedAt: now, deletedBy: 'alice' });
      }
    });
    const alice = as('alice');
    const b = writeBatch(alice);
    for (let i = 0; i < 30; i++) b.delete(doc(alice, `shops/A/trash/t${i}`));
    await assertSucceeds(b.commit());
  });
});

describe('deleting a shop', () => {
  /** The last batch of ShopEraser.eraseAll. */
  const finalBatch = (db, uid) => writeBatch(db)
    .delete(doc(db, 'shops/A/counters/bill'))
    .delete(doc(db, 'shops/A/counters/rx'))
    .delete(doc(db, `shops/A/members/${uid}`))
    .delete(doc(db, 'shops/A'))
    .delete(doc(db, `users/${uid}`))
    .commit();

  test('the owner deletes everything, the shop last', async () => {
    const alice = as('alice');
    const records = writeBatch(alice);
    for (const p of ['customers/c1', 'bills/b1', 'bills/temp', 'prescriptions/r1', 'members/sam', 'members/dan']) {
      records.delete(doc(alice, `shops/A/${p}`));
    }
    await assertSucceeds(records.commit());
    await assertSucceeds(finalBatch(alice, 'alice'));
  });

  test('counters and the owner’s membership go only with the shop', async () => {
    const alice = as('alice');
    await assertFails(deleteDoc(doc(alice, 'shops/A/counters/bill')));
    await assertFails(deleteDoc(doc(alice, 'shops/A/members/alice')));
  });

  test('staff cannot delete the shop', async () => {
    await assertFails(finalBatch(as('sam'), 'sam'));
    await assertFails(deleteDoc(doc(as('sam'), 'shops/A')));
  });
});

// Payments are stored under their own ids and edits carry a version, so two phones changing
// one bill can't silently undo each other (audit C4).
describe('bill payments and versions', () => {
  const pay = (amount) => ({ amount, mode: 'cash', date: now });
  const totals = (balance) => ({ total: 1500, balance, hasDue: balance > 0 });

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'shops/A/bills/v1'),
        { ...bill('alice'), billNo: 'INV-0005', payments: {}, version: 2, updatedAt: now });
    });
  });

  test('two phones adding payments at once both keep theirs', async () => {
    const sam = as('sam');
    const alice = as('alice');
    // Each phone worked from the same copy (no payments yet) and writes only its own payment.
    await assertSucceeds(updateDoc(doc(sam, 'shops/A/bills/v1'),
      { 'payments.pA': pay(500), paymentDays: arrayUnion('2026-11-27'), ...totals(1000), ...stamp('sam') }));
    await assertSucceeds(updateDoc(doc(alice, 'shops/A/bills/v1'),
      { 'payments.pB': pay(700), paymentDays: arrayUnion('2026-11-27'), ...totals(800), ...stamp('alice') }));
    const saved = (await getDoc(doc(alice, 'shops/A/bills/v1'))).data();
    assert.deepEqual(Object.keys(saved.payments).sort(), ['pA', 'pB']);
    assert.equal(saved.version, 2); // payments don't count as edits
  });

  test('a payment can be removed by its id', async () => {
    const sam = as('sam');
    await assertSucceeds(updateDoc(doc(sam, 'shops/A/bills/v1'), { 'payments.pA': pay(500), ...totals(1000), ...stamp('sam') }));
    await assertSucceeds(updateDoc(doc(sam, 'shops/A/bills/v1'), { 'payments.pA': deleteField(), ...totals(1500), ...stamp('sam') }));
  });

  test('a payment or totals change cannot touch the version', async () => {
    const sam = as('sam');
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/v1'), { 'payments.pA': pay(500), version: 3, ...stamp('sam') }));
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/v1'), { ...totals(0), version: 1, ...stamp('sam') }));
  });

  test('an edit raises the version by exactly one', async () => {
    const sam = as('sam');
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/v1'), { status: 'ready', ...stamp('sam') }));
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/v1'), { status: 'ready', version: 2, ...stamp('sam') }));
    await assertFails(updateDoc(doc(sam, 'shops/A/bills/v1'), { status: 'ready', version: 4, ...stamp('sam') }));
    await assertSucceeds(updateDoc(doc(sam, 'shops/A/bills/v1'), { status: 'ready', version: 3, ...stamp('sam') }));
  });

  test('an edit from an out-of-date copy is refused', async () => {
    // Both phones loaded version 2. Alice saves first; Sam's edit, still based on 2, is refused.
    await assertSucceeds(updateDoc(doc(as('alice'), 'shops/A/bills/v1'), { notes: 'Thin lens', version: 3, ...stamp('alice') }));
    await assertFails(updateDoc(doc(as('sam'), 'shops/A/bills/v1'),
      { items: [{ name: 'Lens', category: 'lens', qty: 2, rate: 900 }], version: 3, ...stamp('sam') }));
  });

  test('a renamed customer or permanent number is not an edit', async () => {
    await assertSucceeds(updateDoc(doc(as('sam'), 'shops/A/bills/v1'),
      { customerName: 'Ramesh K.', keywords: ['ramesh'], ...stamp('sam') }));
  });

  test('bills saved before versions start at zero', async () => {
    // b1 has no version field: its first edit writes version 1.
    await assertFails(updateDoc(doc(as('sam'), 'shops/A/bills/b1'), { notes: 'x', version: 2, ...stamp('sam') }));
    await assertSucceeds(updateDoc(doc(as('sam'), 'shops/A/bills/b1'), { notes: 'x', version: 1, ...stamp('sam') }));
  });

  test('payments are capped at 50 and versions must be whole numbers', async () => {
    const many = Object.fromEntries(Array.from({ length: 51 }, (_, i) => [`p${i}`, pay(1)]));
    await assertFails(setDoc(doc(as('sam'), 'shops/A/bills/b9'), bill('sam', { payments: many })));
    await assertFails(setDoc(doc(as('sam'), 'shops/A/bills/b9'), bill('sam', { version: 1.5 })));
    await assertFails(setDoc(doc(as('sam'), 'shops/A/bills/b9'), bill('sam', { version: -1 })));
    delete many.p50;
    await assertSucceeds(setDoc(doc(as('sam'), 'shops/A/bills/b9'), bill('sam', { payments: many, version: 0 })));
  });
});
