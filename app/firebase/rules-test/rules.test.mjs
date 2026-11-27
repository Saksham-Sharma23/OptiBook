// Security-rule tests against the Firestore emulator.
// Run from app/:  firebase emulators:exec --only firestore "npm --prefix firebase/rules-test test"
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, getDocs, collection, setDoc, updateDoc } from 'firebase/firestore';

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'optibook-rules-test',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});

after(async () => env?.cleanup());

// Shop A: owner "alice", active staff "sam", deactivated staff "dan".
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'shops/A'), { name: 'Shop A', ownerUid: 'alice' });
    await setDoc(doc(db, 'shops/A/members/alice'), { role: 'owner', active: true });
    await setDoc(doc(db, 'shops/A/members/sam'), { role: 'staff', active: true });
    await setDoc(doc(db, 'shops/A/members/dan'), { role: 'staff', active: false });
    await setDoc(doc(db, 'shops/A/customers/c1'), { name: 'Ramesh', mobile: '9876543210' });
    await setDoc(doc(db, 'shops/A/bills/b1'), { billNo: 'INV-0001', customerId: 'c1' });
    await setDoc(doc(db, 'shops/B'), { name: 'Shop B', ownerUid: 'bob' });
    await setDoc(doc(db, 'shops/B/members/bob'), { role: 'owner', active: true });
    await setDoc(doc(db, 'shops/B/customers/x1'), { name: 'Secret' });
  });
});

const as = (uid, token = {}) => env.authenticatedContext(uid, token).firestore();
const anon = () => env.unauthenticatedContext().firestore();

describe('signed-out users', () => {
  test('cannot read any shop data', async () => {
    await assertFails(getDoc(doc(anon(), 'shops/A/customers/c1')));
    await assertFails(getDoc(doc(anon(), 'shops/A')));
  });
});

describe('shop isolation', () => {
  test('owner of shop B cannot read or write shop A', async () => {
    const bob = as('bob');
    await assertFails(getDoc(doc(bob, 'shops/A/customers/c1')));
    await assertFails(getDocs(collection(bob, 'shops/A/customers')));
    await assertFails(setDoc(doc(bob, 'shops/A/customers/evil'), { name: 'x' }));
  });

  test('a signed-in stranger cannot join a shop as owner', async () => {
    await assertFails(setDoc(doc(as('mallory'), 'shops/A/members/mallory'), { role: 'owner', active: true }));
  });
});

describe('owner', () => {
  test('reads and writes customers, prescriptions, bills and counters', async () => {
    const alice = as('alice');
    await assertSucceeds(getDoc(doc(alice, 'shops/A/customers/c1')));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/customers/c2'), { name: 'New' }));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/prescriptions/r1'), { rxNo: 'RX-0001' }));
    await assertSucceeds(setDoc(doc(alice, 'shops/A/counters/bill'), { value: 2 }));
  });

  test('can delete records and update shop settings', async () => {
    const alice = as('alice');
    await assertSucceeds(deleteDoc(doc(alice, 'shops/A/bills/b1')));
    await assertSucceeds(updateDoc(doc(alice, 'shops/A'), { name: 'Shop A Opticals' }));
  });

  test('can add staff', async () => {
    await assertSucceeds(setDoc(doc(as('alice'), 'shops/A/members/neha'), { role: 'staff', active: true }));
  });
});

describe('staff', () => {
  test('can create and edit customers and bills', async () => {
    const sam = as('sam');
    await assertSucceeds(setDoc(doc(sam, 'shops/A/customers/c3'), { name: 'Walk-in' }));
    await assertSucceeds(updateDoc(doc(sam, 'shops/A/bills/b1'), { status: 'ready' }));
  });

  test('cannot delete records, change settings or promote themselves', async () => {
    const sam = as('sam');
    await assertFails(deleteDoc(doc(sam, 'shops/A/bills/b1')));
    await assertFails(deleteDoc(doc(sam, 'shops/A/customers/c1')));
    await assertFails(updateDoc(doc(sam, 'shops/A'), { name: 'Hijacked' }));
    await assertFails(updateDoc(doc(sam, 'shops/A/members/sam'), { role: 'owner' }));
  });

  test('cannot write to collections outside the allowed list', async () => {
    await assertFails(setDoc(doc(as('sam'), 'shops/A/anything/z'), { a: 1 }));
  });
});

describe('deactivated member', () => {
  test('is locked out immediately', async () => {
    const dan = as('dan');
    await assertFails(getDoc(doc(dan, 'shops/A/customers/c1')));
    await assertFails(setDoc(doc(dan, 'shops/A/bills/b9'), { billNo: 'x' }));
  });
});

describe('creating a new shop', () => {
  test('a user can create their own shop and owner record', async () => {
    const carol = as('carol');
    await assertSucceeds(setDoc(doc(carol, 'shops/C'), { name: 'Shop C', ownerUid: 'carol' }));
    await assertSucceeds(setDoc(doc(carol, 'shops/C/members/carol'), { role: 'owner', active: true }));
    await assertSucceeds(setDoc(doc(carol, 'users/carol'), { shopId: 'C', role: 'owner' }));
  });

  test('cannot create a shop on someone else’s behalf', async () => {
    await assertFails(setDoc(doc(as('carol'), 'shops/D'), { name: 'Shop D', ownerUid: 'alice' }));
  });

  test('users can only read and write their own profile', async () => {
    await assertFails(getDoc(doc(as('carol'), 'users/alice')));
  });
});

describe('invites', () => {
  test('only the owner creates invites; the invitee can read their own', async () => {
    await assertSucceeds(setDoc(doc(as('alice'), 'shops/A/invites/neha@example.com'), { role: 'staff' }));
    await assertFails(setDoc(doc(as('sam'), 'shops/A/invites/x@example.com'), { role: 'owner' }));
    await assertSucceeds(getDoc(doc(as('neha', { email: 'neha@example.com' }), 'shops/A/invites/neha@example.com')));
    await assertFails(getDoc(doc(as('eve', { email: 'eve@example.com' }), 'shops/A/invites/neha@example.com')));
  });
});
