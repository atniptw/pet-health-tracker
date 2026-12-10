// Allow and deny tests for firestore.rules, path by path as in
// specs/002-shared-households/contracts/firestore.md. Run with `npm test` in
// this directory; it starts the Firestore emulator for the duration of the run.
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  serverTimestamp,
  setDoc,
  setLogLevel,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';

// Denied requests are the point of half these tests; don't log each one.
setLogLevel('silent');

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-pet-health-tracker',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 8180,
    },
  });
});

beforeEach(async () => {
  await env.clearFirestore();
});

after(async () => {
  await env.cleanup();
});

const db = (uid) => env.authenticatedContext(uid).firestore();
const signedOut = () => env.unauthenticatedContext().firestore();

// Writes documents as given, bypassing the rules: { 'path/to/doc': data }.
async function seed(docs) {
  await env.withSecurityRulesDisabled(async (context) => {
    const firestore = context.firestore();
    for (const [path, data] of Object.entries(docs)) {
      await setDoc(doc(firestore, path), data);
    }
  });
}

// Household h1, owned by 'owner', with 'admin' and 'member' in it.
function seedHousehold() {
  return seed({
    'households/h1': { name: 'Home', ownerId: 'owner', createdAt: new Date() },
    'households/h1/members/owner': { role: 'owner', joinedAt: new Date() },
    'households/h1/members/admin': { role: 'admin', joinedAt: new Date(), inviteId: 'i1' },
    'households/h1/members/member': { role: 'member', joinedAt: new Date(), inviteId: 'i2' },
  });
}

// The batch the app writes to start a household.
function createHousehold(firestore, uid, { household = {}, membership = {} } = {}) {
  const batch = writeBatch(firestore);
  batch.set(doc(firestore, 'households/new'), {
    name: 'Ana\'s household',
    ownerId: uid,
    createdAt: new Date(),
    ...household,
  });
  batch.set(doc(firestore, `households/new/members/${uid}`), {
    role: 'owner',
    joinedAt: serverTimestamp(),
    ...membership,
  });
  return batch.commit();
}

describe('people/{uid}', () => {
  const person = { displayName: 'Ana', households: ['h1'] };

  test('a person reads their own document', async () => {
    await seed({ 'people/ana': person });
    await assertSucceeds(getDoc(doc(db('ana'), 'people/ana')));
  });

  test('a person can\'t read someone else\'s document', async () => {
    await seed({ 'people/ana': person });
    await assertFails(getDoc(doc(db('ben'), 'people/ana')));
  });

  test('a signed-out caller can\'t read a person', async () => {
    await seed({ 'people/ana': person });
    await assertFails(getDoc(doc(signedOut(), 'people/ana')));
  });

  test('a person creates their own document with a valid name', async () => {
    await assertSucceeds(setDoc(doc(db('ana'), 'people/ana'), person));
  });

  test('a person can\'t create someone else\'s document', async () => {
    await assertFails(setDoc(doc(db('ben'), 'people/ana'), person));
  });

  test('a name of 400 UTF-16 code units is allowed', async () => {
    const name = '😀'.repeat(200);
    await assertSucceeds(setDoc(doc(db('ana'), 'people/ana'), { ...person, displayName: name }));
  });

  for (const [what, displayName] of [
    ['an empty name', ''],
    ['a name of 401 UTF-16 code units', `${'😀'.repeat(200)}a`],
    ['a name that isn\'t a string', 7],
  ]) {
    test(`a person can't create their document with ${what}`, async () => {
      await assertFails(setDoc(doc(db('ana'), 'people/ana'), { ...person, displayName }));
    });
  }

  test('a person can\'t create their document without a households list', async () => {
    await assertFails(setDoc(doc(db('ana'), 'people/ana'), { displayName: 'Ana', households: 'h1' }));
  });

  test('a person adds a household to their document', async () => {
    await seed({ 'people/ana': person });
    await assertSucceeds(updateDoc(doc(db('ana'), 'people/ana'), { households: ['h1', 'h2'] }));
  });

  test('a person\'s households can\'t lose an entry', async () => {
    await seed({ 'people/ana': { displayName: 'Ana', households: ['h1', 'h2'] } });
    await assertFails(updateDoc(doc(db('ana'), 'people/ana'), { households: ['h2'] }));
  });

  test('a person can\'t update someone else\'s document', async () => {
    await seed({ 'people/ana': person });
    await assertFails(updateDoc(doc(db('ben'), 'people/ana'), { displayName: 'Ben' }));
  });

  test('a person can\'t rename themself to an invalid name', async () => {
    await seed({ 'people/ana': person });
    await assertFails(updateDoc(doc(db('ana'), 'people/ana'), { displayName: '' }));
  });

  test('a person deletes their own document', async () => {
    await seed({ 'people/ana': person });
    await assertSucceeds(deleteDoc(doc(db('ana'), 'people/ana')));
  });

  test('a person can\'t delete someone else\'s document', async () => {
    await seed({ 'people/ana': person });
    await assertFails(deleteDoc(doc(db('ben'), 'people/ana')));
  });
});

describe('households/{h}', () => {
  test('002-FR-017: a member reads their household', async () => {
    await seedHousehold();
    await assertSucceeds(getDoc(doc(db('member'), 'households/h1')));
  });

  test('002-SC-003: a non-member can\'t read a household', async () => {
    await seedHousehold();
    await assertFails(getDoc(doc(db('stranger'), 'households/h1')));
  });

  test('002-SC-003: a signed-out caller can\'t read a household', async () => {
    await seedHousehold();
    await assertFails(getDoc(doc(signedOut(), 'households/h1')));
  });

  test('a person creates a household with their owner membership in the same batch', async () => {
    await assertSucceeds(createHousehold(db('ana'), 'ana'));
  });

  test('creating a household needs its owner membership in the same batch', async () => {
    await assertFails(setDoc(doc(db('ana'), 'households/new'), {
      name: 'Ana\'s household',
      ownerId: 'ana',
      createdAt: new Date(),
    }));
  });

  test('a household\'s creator can\'t make someone else its owner', async () => {
    await assertFails(createHousehold(db('ana'), 'ana', { household: { ownerId: 'ben' } }));
  });

  test('a household\'s creator can\'t join it as anything but its owner', async () => {
    await assertFails(createHousehold(db('ana'), 'ana', { membership: { role: 'admin' } }));
  });

  test('a household\'s creator can\'t date their membership by the phone\'s clock', async () => {
    await assertFails(createHousehold(db('ana'), 'ana', { membership: { joinedAt: new Date() } }));
  });

  test('a household\'s creator can\'t add other fields to their membership', async () => {
    await assertFails(createHousehold(db('ana'), 'ana', { membership: { inviteId: 'i1' } }));
  });

  test('a household can\'t be created with an invalid name', async () => {
    await assertFails(createHousehold(db('ana'), 'ana', { household: { name: '' } }));
  });

  for (const role of ['admin', 'owner']) {
    test(`an ${role} renames the household`, async () => {
      await seedHousehold();
      await assertSucceeds(updateDoc(doc(db(role), 'households/h1'), { name: 'Our home' }));
    });
  }

  test('a member can\'t rename the household', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('member'), 'households/h1'), { name: 'Our home' }));
  });

  test('002-SC-003: a non-member can\'t rename a household', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('stranger'), 'households/h1'), { name: 'Mine' }));
  });

  test('an admin can\'t rename the household to an invalid name', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('admin'), 'households/h1'), { name: 'a'.repeat(401) }));
  });

  test('a rename can\'t change anything but the name', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('admin'), 'households/h1'), {
      name: 'Our home',
      ownerId: 'admin',
    }));
  });
});

describe('households/{h}/members/{uid}', () => {
  test('002-FR-017: a member reads the memberships', async () => {
    await seedHousehold();
    await assertSucceeds(getDoc(doc(db('member'), 'households/h1/members/owner')));
  });

  test('002-SC-003: a non-member can\'t read the memberships', async () => {
    await seedHousehold();
    await assertFails(getDoc(doc(db('stranger'), 'households/h1/members/owner')));
  });

  test('a household\'s creator creates their owner membership with the household', async () => {
    await assertSucceeds(createHousehold(db('ana'), 'ana'));
  });

  test('a person can\'t make themself the owner of an existing household', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('stranger'), 'households/h1/members/stranger'), {
      role: 'owner',
      joinedAt: serverTimestamp(),
    }));
  });

  test('a household\'s owner can\'t create their owner membership outside the creating batch', async () => {
    await seed({ 'households/h1': { name: 'Home', ownerId: 'ana', createdAt: new Date() } });
    await assertFails(setDoc(doc(db('ana'), 'households/h1/members/ana'), {
      role: 'owner',
      joinedAt: serverTimestamp(),
    }));
  });

  test('a household\'s creator can\'t create someone else\'s membership', async () => {
    const firestore = db('ana');
    const batch = writeBatch(firestore);
    batch.set(doc(firestore, 'households/new'), { name: 'Home', ownerId: 'ana', createdAt: new Date() });
    batch.set(doc(firestore, 'households/new/members/ana'), { role: 'owner', joinedAt: serverTimestamp() });
    batch.set(doc(firestore, 'households/new/members/ben'), { role: 'owner', joinedAt: serverTimestamp() });
    await assertFails(batch.commit());
  });
});

const article = (role) => `${role === 'admin' ? 'an' : 'a'} ${role}`;

// The batch the owner writes to hand household h1 to `to`. Fields given for a
// part (`{ ... }`) are added to it or override its defaults; `null` leaves the
// part out.
function handOver(from, to, { household = {}, newOwner = {}, oldOwner = {} } = {}) {
  const firestore = db(from);
  const batch = writeBatch(firestore);
  if (household !== null) {
    batch.update(doc(firestore, 'households/h1'), { ownerId: to, ...household });
  }
  if (newOwner !== null) {
    batch.update(doc(firestore, `households/h1/members/${to}`), { role: 'owner', ...newOwner });
  }
  if (oldOwner !== null) {
    batch.update(doc(firestore, `households/h1/members/${from}`), { role: 'admin', ...oldOwner });
  }
  return batch.commit();
}

describe('changing levels and handing over', () => {
  const member = (uid) => `households/h1/members/${uid}`;

  test('002-FR-009: the owner makes a member an admin', async () => {
    await seedHousehold();
    await assertSucceeds(updateDoc(doc(db('owner'), member('member')), { role: 'admin' }));
  });

  test('002-FR-009: the owner makes an admin a member', async () => {
    await seedHousehold();
    await assertSucceeds(updateDoc(doc(db('owner'), member('admin')), { role: 'member' }));
  });

  test('002-FR-010: an admin can\'t change a member\'s level', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('admin'), member('member')), { role: 'admin' }));
  });

  test('002-FR-010: a member can\'t make themself an admin', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('member'), member('member')), { role: 'admin' }));
  });

  test('002-FR-014: the owner can\'t make a member an owner without handing over', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('owner'), member('member')), { role: 'owner' }));
  });

  test('002-FR-014: the owner can\'t change their own level without handing over', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('owner'), member('owner')), { role: 'admin' }));
  });

  test('a level change can\'t change anything but the level', async () => {
    await seedHousehold();
    await assertFails(updateDoc(doc(db('owner'), member('member')), {
      role: 'admin',
      joinedAt: new Date(0),
    }));
  });

  for (const to of ['admin', 'member']) {
    test(`002-FR-014: the owner hands the household to ${article(to)}, becoming an admin`, async () => {
      await seedHousehold();
      await assertSucceeds(handOver('owner', to));
    });
  }

  for (const part of ['household', 'newOwner', 'oldOwner']) {
    test(`002-FR-014: a handover without its ${part} change is refused`, async () => {
      await seedHousehold();
      await assertFails(handOver('owner', 'member', { [part]: null }));
    });
  }

  test('002-FR-014: a handover leaving the former owner a member is refused', async () => {
    await seedHousehold();
    await assertFails(handOver('owner', 'member', { oldOwner: { role: 'member' } }));
  });

  test('002-FR-014: a handover can\'t name one member owner and make another the owner', async () => {
    await seedHousehold();
    await assertFails(handOver('owner', 'member', { household: { ownerId: 'admin' } }));
  });

  test('002-FR-014: the owner can\'t hand the household to someone outside it', async () => {
    await seedHousehold();
    await assertFails(handOver('owner', 'stranger', { newOwner: null }));
  });

  test('002-FR-010: an admin can\'t take the household over', async () => {
    await seedHousehold();
    const firestore = db('admin');
    const batch = writeBatch(firestore);
    batch.update(doc(firestore, 'households/h1'), { ownerId: 'admin' });
    batch.update(doc(firestore, member('admin')), { role: 'owner' });
    batch.update(doc(firestore, member('owner')), { role: 'admin' });
    await assertFails(batch.commit());
  });

  test('002-FR-014: a handover can\'t make a third member an owner too', async () => {
    await seedHousehold();
    const firestore = db('owner');
    const batch = writeBatch(firestore);
    batch.update(doc(firestore, 'households/h1'), { ownerId: 'member' });
    batch.update(doc(firestore, member('member')), { role: 'owner' });
    batch.update(doc(firestore, member('owner')), { role: 'admin' });
    batch.update(doc(firestore, member('admin')), { role: 'owner' });
    await assertFails(batch.commit());
  });

  test('a handover can\'t also rename the household', async () => {
    await seedHousehold();
    await assertFails(handOver('owner', 'member', { household: { name: 'Mine' } }));
  });
});

describe('leaving and removing', () => {
  const member = (uid) => `households/h1/members/${uid}`;

  for (const uid of ['admin', 'member']) {
    test(`002-FR-013: ${article(uid)} leaves the household`, async () => {
      await seedHousehold();
      await assertSucceeds(deleteDoc(doc(db(uid), member(uid))));
    });
  }

  test('002-FR-014: the owner can\'t leave the household', async () => {
    await seedHousehold();
    await assertFails(deleteDoc(doc(db('owner'), member('owner'))));
  });

  test('002-FR-013: an admin removes a member', async () => {
    await seedHousehold();
    await assertSucceeds(deleteDoc(doc(db('admin'), member('member'))));
  });

  test('002-FR-013: an admin can\'t remove another admin', async () => {
    await seedHousehold();
    await seed({ [member('admin2')]: { role: 'admin', joinedAt: new Date(), inviteId: 'i3' } });
    await assertFails(deleteDoc(doc(db('admin'), member('admin2'))));
  });

  test('002-FR-013: an admin can\'t remove the owner', async () => {
    await seedHousehold();
    await assertFails(deleteDoc(doc(db('admin'), member('owner'))));
  });

  test('002-FR-010: a member can\'t remove another member', async () => {
    await seedHousehold();
    await seed({ [member('member2')]: { role: 'member', joinedAt: new Date(), inviteId: 'i3' } });
    await assertFails(deleteDoc(doc(db('member'), member('member2'))));
  });

  for (const uid of ['admin', 'member']) {
    test(`002-FR-013: the owner removes ${article(uid)}`, async () => {
      await seedHousehold();
      await assertSucceeds(deleteDoc(doc(db('owner'), member(uid))));
    });
  }

  test('002-SC-003: a non-member can\'t remove a member', async () => {
    await seedHousehold();
    await assertFails(deleteDoc(doc(db('stranger'), member('member'))));
  });
});

describe('deleting a household', () => {
  test('002-FR-015: the owner deletes the household, then their own membership', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/member': { displayName: 'Cy' } });
    const firestore = db('owner');
    await assertSucceeds(deleteDoc(doc(firestore, 'households/h1/names/member')));
    await assertSucceeds(deleteDoc(doc(firestore, 'households/h1/members/member')));
    await assertSucceeds(deleteDoc(doc(firestore, 'households/h1/members/admin')));
    await assertSucceeds(deleteDoc(doc(firestore, 'households/h1')));
    await assertSucceeds(deleteDoc(doc(firestore, 'households/h1/members/owner')));
  });

  test('002-FR-015: the owner deletes the household and their membership in one batch', async () => {
    await seedHousehold();
    const firestore = db('owner');
    const batch = writeBatch(firestore);
    batch.delete(doc(firestore, 'households/h1'));
    batch.delete(doc(firestore, 'households/h1/members/owner'));
    await assertSucceeds(batch.commit());
  });

  test('a person can\'t delete someone else\'s membership once the household is gone', async () => {
    await seedHousehold();
    await env.withSecurityRulesDisabled((context) => deleteDoc(doc(context.firestore(), 'households/h1')));
    await assertFails(deleteDoc(doc(db('stranger'), 'households/h1/members/owner')));
  });

  test('002-FR-010: an admin can\'t delete the household', async () => {
    await seedHousehold();
    await assertFails(deleteDoc(doc(db('admin'), 'households/h1')));
  });

  test('002-SC-003: a non-member can\'t delete a household', async () => {
    await seedHousehold();
    await assertFails(deleteDoc(doc(db('stranger'), 'households/h1')));
  });

  test('the owner deletes a member\'s name', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/member': { displayName: 'Cy' } });
    await assertSucceeds(deleteDoc(doc(db('owner'), 'households/h1/names/member')));
  });

  test('an admin can\'t delete a member\'s name', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/member': { displayName: 'Cy' } });
    await assertFails(deleteDoc(doc(db('admin'), 'households/h1/names/member')));
  });

  test('a person deletes their own name in a household they have left', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/stranger': { displayName: 'Di' } });
    await assertSucceeds(deleteDoc(doc(db('stranger'), 'households/h1/names/stranger')));
  });

  test('a person can\'t delete someone else\'s name in a household they have left', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/member': { displayName: 'Cy' } });
    await assertFails(deleteDoc(doc(db('stranger'), 'households/h1/names/member')));
  });
});

describe('households/{h}/names/{uid}', () => {
  test('002-FR-017: a member reads the members\' names', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/owner': { displayName: 'Ana' } });
    await assertSucceeds(getDoc(doc(db('member'), 'households/h1/names/owner')));
  });

  test('002-SC-003: a non-member can\'t read the members\' names', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/owner': { displayName: 'Ana' } });
    await assertFails(getDoc(doc(db('stranger'), 'households/h1/names/owner')));
  });

  test('a household\'s creator writes their name with the household', async () => {
    const firestore = db('ana');
    const batch = writeBatch(firestore);
    batch.set(doc(firestore, 'households/new'), { name: 'Home', ownerId: 'ana', createdAt: new Date() });
    batch.set(doc(firestore, 'households/new/members/ana'), { role: 'owner', joinedAt: serverTimestamp() });
    batch.set(doc(firestore, 'households/new/names/ana'), { displayName: 'Ana' });
    await assertSucceeds(batch.commit());
  });

  test('a member creates their own name', async () => {
    await seedHousehold();
    await assertSucceeds(setDoc(doc(db('member'), 'households/h1/names/member'), { displayName: 'Cy' }));
  });

  test('a non-member can\'t create their name in a household', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('stranger'), 'households/h1/names/stranger'), { displayName: 'Di' }));
  });

  test('a member can\'t create someone else\'s name', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('member'), 'households/h1/names/admin'), { displayName: 'Ed' }));
  });

  test('a member can\'t create their name with an invalid name', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('member'), 'households/h1/names/member'), { displayName: '' }));
  });

  test('a member changes their own name', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/member': { displayName: 'Cy' } });
    await assertSucceeds(updateDoc(doc(db('member'), 'households/h1/names/member'), { displayName: 'Cyd' }));
  });

  test('a member can\'t change someone else\'s name', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/admin': { displayName: 'Ed' } });
    await assertFails(updateDoc(doc(db('member'), 'households/h1/names/admin'), { displayName: 'Ned' }));
  });

  test('a former member can\'t change their name outside joining', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/stranger': { displayName: 'Di' } });
    await assertFails(updateDoc(doc(db('stranger'), 'households/h1/names/stranger'), { displayName: 'Dee' }));
  });

  test('a member can\'t change their name to an invalid one', async () => {
    await seedHousehold();
    await seed({ 'households/h1/names/member': { displayName: 'Cy' } });
    await assertFails(updateDoc(doc(db('member'), 'households/h1/names/member'), { displayName: 7 }));
  });
});

const minutesAgo = (minutes) => new Date(Date.now() - minutes * 60 * 1000);

// Invite t1 in household h1, made by 'admin' a minute ago.
function seedInvite(fields = {}) {
  return seed({
    'households/h1/invites/t1': {
      createdBy: 'admin',
      createdAt: minutesAgo(1),
      status: 'pending',
      ...fields,
    },
  });
}

// The batch the app writes to join household h1 with invite t1. `invite: null`
// leaves the invite unchanged.
function join(uid, { invite = {}, membership = {} } = {}) {
  const firestore = db(uid);
  const batch = writeBatch(firestore);
  if (invite !== null) {
    batch.update(doc(firestore, 'households/h1/invites/t1'), {
      status: 'used',
      usedBy: uid,
      ...invite,
    });
  }
  batch.set(doc(firestore, `households/h1/members/${uid}`), {
    role: 'member',
    joinedAt: serverTimestamp(),
    inviteId: 't1',
    ...membership,
  });
  batch.set(doc(firestore, `households/h1/names/${uid}`), { displayName: 'Di' });
  batch.set(doc(firestore, `people/${uid}`), { displayName: 'Di', households: ['h1'] });
  return batch.commit();
}

describe('households/{h}/invites/{token}', () => {
  const path = 'households/h1/invites/t1';
  const invite = (uid) => ({ createdBy: uid, createdAt: serverTimestamp(), status: 'pending' });

  for (const role of ['admin', 'owner']) {
    test(`002-FR-004: an ${role} creates an invite`, async () => {
      await seedHousehold();
      await assertSucceeds(setDoc(doc(db(role), path), invite(role)));
    });
  }

  test('002-FR-004: a member can\'t create an invite', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('member'), path), invite('member')));
  });

  test('002-SC-003: a non-member can\'t create an invite', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('stranger'), path), invite('stranger')));
  });

  for (const [what, fields] of [
    ['as made by someone else', { createdBy: 'owner' }],
    ['that isn\'t pending', { status: 'used' }],
    ['made at the phone\'s time, not the server\'s', { createdAt: new Date() }],
    ['with a stored expiry', { expiresAt: new Date(Date.now() + 60 * 60 * 1000) }],
  ]) {
    test(`002-FR-004: an admin can't create an invite ${what}`, async () => {
      await seedHousehold();
      await assertFails(setDoc(doc(db('admin'), path), { ...invite('admin'), ...fields }));
    });
  }

  test('anyone signed in gets an invite by its token', async () => {
    await seedInvite();
    await assertSucceeds(getDoc(doc(db('stranger'), path)));
  });

  test('a signed-out caller can\'t get an invite', async () => {
    await seedInvite();
    await assertFails(getDoc(doc(signedOut(), path)));
  });

  for (const role of ['admin', 'owner']) {
    test(`an ${role} lists the household's invites`, async () => {
      await seedHousehold();
      await seedInvite();
      await assertSucceeds(getDocs(collection(db(role), 'households/h1/invites')));
    });
  }

  for (const uid of ['member', 'stranger']) {
    test(`a ${uid} can't list a household's invites`, async () => {
      await seedHousehold();
      await seedInvite();
      await assertFails(getDocs(collection(db(uid), 'households/h1/invites')));
    });
  }

  for (const role of ['admin', 'owner']) {
    test(`002-FR-004: an ${role} cancels a pending invite`, async () => {
      await seedHousehold();
      await seedInvite();
      await assertSucceeds(updateDoc(doc(db(role), path), { status: 'cancelled' }));
    });
  }

  test('002-FR-004: a member can\'t cancel an invite', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(updateDoc(doc(db('member'), path), { status: 'cancelled' }));
  });

  test('002-FR-004: an admin can\'t cancel a used invite', async () => {
    await seedHousehold();
    await seedInvite({ status: 'used', usedBy: 'stranger' });
    await assertFails(updateDoc(doc(db('admin'), path), { status: 'cancelled' }));
  });

  test('002-FR-004: an admin can\'t mark an invite used', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(updateDoc(doc(db('admin'), path), { status: 'used' }));
  });

  test('a cancel can\'t change anything but the status', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(updateDoc(doc(db('admin'), path), { status: 'cancelled', createdBy: 'owner' }));
  });

  test('the owner deletes an invite', async () => {
    await seedHousehold();
    await seedInvite();
    await assertSucceeds(deleteDoc(doc(db('owner'), path)));
  });

  test('an admin can\'t delete an invite', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(deleteDoc(doc(db('admin'), path)));
  });
});

describe('joining a household', () => {
  test('002-FR-004: a person joins with a pending invite as a member', async () => {
    await seedHousehold();
    await seedInvite();
    await assertSucceeds(join('stranger'));
  });

  test('002-FR-004: a person can\'t join with a used invite', async () => {
    await seedHousehold();
    await seedInvite({ status: 'used', usedBy: 'ben' });
    await assertFails(join('stranger'));
  });

  test('002-FR-004: a person can\'t join with a cancelled invite', async () => {
    await seedHousehold();
    await seedInvite({ status: 'cancelled' });
    await assertFails(join('stranger'));
  });

  test('002-FR-004: a person can\'t join with an invite made 15 minutes ago', async () => {
    await seedHousehold();
    await seedInvite({ createdAt: minutesAgo(15) });
    await assertFails(join('stranger'));
  });

  test('a person joins with an invite made 14 minutes ago', async () => {
    await seedHousehold();
    await seedInvite({ createdAt: minutesAgo(14) });
    await assertSucceeds(join('stranger'));
  });

  test('a person can\'t join with a token that is an invite only in another household', async () => {
    await seedHousehold();
    await seed({
      'households/h2/invites/t1': { createdBy: 'x', createdAt: minutesAgo(1), status: 'pending' },
    });
    await assertFails(join('stranger'));
  });

  for (const role of ['admin', 'owner']) {
    test(`002-FR-004: a person can't join as an ${role}`, async () => {
      await seedHousehold();
      await seedInvite();
      await assertFails(join('stranger', { membership: { role } }));
    });
  }

  test('a person can\'t join without marking the invite used', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(join('stranger', { invite: null }));
  });

  test('a person can\'t mark the invite used by someone else', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(join('stranger', { invite: { usedBy: 'ben' } }));
  });

  test('a joiner can\'t change anything else on the invite', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(join('stranger', { invite: { createdAt: new Date() } }));
  });

  test('a person can\'t mark an invite used without joining', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(updateDoc(doc(db('stranger'), 'households/h1/invites/t1'), {
      status: 'used',
      usedBy: 'stranger',
    }));
  });

  test('002-FR-004: a member can\'t use up an invite', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(updateDoc(doc(db('member'), 'households/h1/invites/t1'), {
      status: 'used',
      usedBy: 'member',
    }));
  });

  test('a member\'s join batch can\'t rewrite their existing membership', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(join('member'));
  });

  test('002-FR-004: an invite can\'t add anyone but the person using it', async () => {
    await seedHousehold();
    await seedInvite();
    const firestore = db('stranger');
    const batch = writeBatch(firestore);
    batch.update(doc(firestore, 'households/h1/invites/t1'), { status: 'used', usedBy: 'stranger' });
    for (const uid of ['stranger', 'ben']) {
      batch.set(doc(firestore, `households/h1/members/${uid}`), {
        role: 'member',
        joinedAt: serverTimestamp(),
        inviteId: 't1',
      });
    }
    await assertFails(batch.commit());
  });

  test('a joiner can\'t date their membership by the phone\'s clock', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(join('stranger', { membership: { joinedAt: new Date() } }));
  });

  test('a joiner can\'t add other fields to their membership', async () => {
    await seedHousehold();
    await seedInvite();
    await assertFails(join('stranger', { membership: { nickname: 'Di' } }));
  });

  test('a former member rejoining rewrites their name', async () => {
    await seedHousehold();
    await seedInvite();
    await seed({ 'households/h1/names/stranger': { displayName: 'Dee' } });
    await assertSucceeds(join('stranger'));
  });
});

// The pet, custom type and event each test starts from, in household h1.
const pet = { name: 'Rex', species: 'dog', archived: false, createdAt: new Date() };
const eventType = { name: 'Limping', matchKey: 'limping', removed: false };
const event = {
  petId: 'p1',
  typeId: 'vomiting',
  occurredAt: new Date(),
  details: {},
  note: null,
  createdAt: new Date(),
  updatedAt: new Date(),
  loggedBy: 'member',
};

// Rules shared by pets and custom types: members write, only the owner deletes.
for (const { path, data, change, invalid } of [
  {
    path: 'households/h1/pets/p1',
    data: pet,
    change: { archived: true },
    invalid: [
      ['an invalid name', { name: '' }],
      ['a species other than dog, cat or other', { species: 'bird' }],
      ['archived that isn\'t a bool', { archived: 'yes' }],
    ],
  },
  {
    path: 'households/h1/eventTypes/c_x',
    data: eventType,
    change: { removed: true },
    invalid: [
      ['an invalid name', { name: 'a'.repeat(401) }],
      ['a match key that isn\'t a string', { matchKey: 7 }],
      ['removed that isn\'t a bool', { removed: 'no' }],
    ],
  },
]) {
  const collection = path.split('/')[2];

  describe(`households/{h}/${collection}`, () => {
    test(`002-FR-019: a member reads the household's ${collection}`, async () => {
      await seedHousehold();
      await seed({ [path]: data });
      await assertSucceeds(getDoc(doc(db('member'), path)));
    });

    test(`002-SC-003: a non-member can't read a household's ${collection}`, async () => {
      await seedHousehold();
      await seed({ [path]: data });
      await assertFails(getDoc(doc(db('stranger'), path)));
    });

    test(`002-FR-019: a member creates one of the household's ${collection}`, async () => {
      await seedHousehold();
      await assertSucceeds(setDoc(doc(db('member'), path), data));
    });

    test(`002-SC-003: a non-member can't create one of a household's ${collection}`, async () => {
      await seedHousehold();
      await assertFails(setDoc(doc(db('stranger'), path), data));
    });

    for (const [what, fields] of invalid) {
      test(`a member can't write one of the ${collection} with ${what}`, async () => {
        await seedHousehold();
        await assertFails(setDoc(doc(db('member'), path), { ...data, ...fields }));
      });
    }

    test(`002-FR-019: a member updates one of the household's ${collection}`, async () => {
      await seedHousehold();
      await seed({ [path]: data });
      await assertSucceeds(updateDoc(doc(db('member'), path), change));
    });

    test(`002-SC-003: a non-member can't update one of a household's ${collection}`, async () => {
      await seedHousehold();
      await seed({ [path]: data });
      await assertFails(updateDoc(doc(db('stranger'), path), change));
    });

    test(`the owner deletes one of the ${collection}`, async () => {
      await seedHousehold();
      await seed({ [path]: data });
      await assertSucceeds(deleteDoc(doc(db('owner'), path)));
    });

    for (const uid of ['admin', 'member']) {
      test(`an ${uid} can't delete one of the ${collection}`, async () => {
        await seedHousehold();
        await seed({ [path]: data });
        await assertFails(deleteDoc(doc(db(uid), path)));
      });
    }
  });
}

describe('households/{h}/events', () => {
  const path = 'households/h1/events/e1';
  const edit = (uid, fields = {}) => updateDoc(doc(db(uid), path), {
    note: 'Ate grass',
    updatedAt: new Date(),
    editedBy: uid,
    editedAt: new Date(),
    ...fields,
  });

  test('002-FR-019: a member reads the household\'s events', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertSucceeds(getDoc(doc(db('member'), path)));
  });

  test('002-SC-003: a non-member can\'t read a household\'s events', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(getDoc(doc(db('stranger'), path)));
  });

  test('002-FR-006: a member logs an event marked as logged by them', async () => {
    await seedHousehold();
    await assertSucceeds(setDoc(doc(db('member'), path), event));
  });

  test('002-FR-006: a member can\'t log an event as logged by someone else', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('member'), path), { ...event, loggedBy: 'admin' }));
  });

  test('002-SC-003: a non-member can\'t log an event in a household', async () => {
    await seedHousehold();
    await assertFails(setDoc(doc(db('stranger'), path), { ...event, loggedBy: 'stranger' }));
  });

  test('a note of 10,000 UTF-16 code units is allowed', async () => {
    await seedHousehold();
    await assertSucceeds(setDoc(doc(db('member'), path), { ...event, note: '😀'.repeat(5000) }));
  });

  test('an event without a note is allowed', async () => {
    await seedHousehold();
    const { note, ...withoutNote } = event;
    await assertSucceeds(setDoc(doc(db('member'), path), withoutNote));
  });

  for (const [what, fields] of [
    ['a note of 10,001 UTF-16 code units', { note: `${'😀'.repeat(5000)}a` }],
    ['a note that isn\'t a string', { note: 7 }],
    ['a pet id that isn\'t a string', { petId: 7 }],
    ['a type id that isn\'t a string', { typeId: null }],
    ['a time that isn\'t a timestamp', { occurredAt: '2026-12-09' }],
    ['a created time that isn\'t a timestamp', { createdAt: 0 }],
    ['an updated time that isn\'t a timestamp', { updatedAt: 0 }],
    ['details that aren\'t a map', { details: [] }],
    ['an editor', { editedBy: 'member' }],
    ['an edited time', { editedAt: new Date() }],
  ]) {
    test(`a member can't log an event with ${what}`, async () => {
      await seedHousehold();
      await assertFails(setDoc(doc(db('member'), path), { ...event, ...fields }));
    });
  }

  test('002-FR-006: a member edits another member\'s event, marked as edited by them', async () => {
    await seedHousehold();
    await seed({ [path]: { ...event, loggedBy: 'admin' } });
    await assertSucceeds(edit('member'));
  });

  test('002-FR-006: an edit can\'t be marked as edited by someone else', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(edit('admin', { editedBy: 'member' }));
  });

  test('002-FR-006: an edit must say when it was made', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(edit('admin', { editedAt: null }));
  });

  test('002-FR-006: an edit can\'t be dated after the server\'s time', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(edit('admin', { editedAt: new Date(Date.now() + 60 * 60 * 1000) }));
  });

  test('002-FR-006: an edit can\'t change who logged the event', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(edit('admin', { loggedBy: 'admin' }));
  });

  test('an edit can\'t change when the event was created', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(edit('admin', { createdAt: new Date(0) }));
  });

  test('an edit can\'t make the note longer than 10,000 UTF-16 code units', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(edit('admin', { note: 'a'.repeat(10001) }));
  });

  test('002-SC-003: a non-member can\'t edit a household\'s event', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(edit('stranger'));
  });

  test('a member rewrites an event unchanged, as moving records again does', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertSucceeds(setDoc(doc(db('member'), path), event));
  });

  test('a non-member can\'t rewrite a household\'s event unchanged', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(setDoc(doc(db('stranger'), path), event));
  });

  test('002-FR-019: a member deletes another member\'s event', async () => {
    await seedHousehold();
    await seed({ [path]: { ...event, loggedBy: 'admin' } });
    await assertSucceeds(deleteDoc(doc(db('member'), path)));
  });

  test('002-SC-003: a non-member can\'t delete a household\'s event', async () => {
    await seedHousehold();
    await seed({ [path]: event });
    await assertFails(deleteDoc(doc(db('stranger'), path)));
  });
});

describe('everything else', () => {
  test('a signed-in caller can\'t read or write an unlisted path', async () => {
    await assertFails(getDoc(doc(db('ana'), 'anything/doc')));
    await assertFails(setDoc(doc(db('ana'), 'anything/doc'), { a: 1 }));
  });

  test('a signed-out caller can\'t write an unlisted path', async () => {
    await assertFails(setDoc(doc(signedOut(), 'anything/doc'), { a: 1 }));
  });

  test('a signed-out caller can\'t create a person', async () => {
    await assertFails(setDoc(doc(signedOut(), 'people/ana'), { displayName: 'Ana', households: [] }));
  });
});
