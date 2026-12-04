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
  deleteDoc,
  doc,
  getDoc,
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
    joinedAt: new Date(),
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
      joinedAt: new Date(),
    }));
  });

  test('a household\'s owner can\'t create their owner membership outside the creating batch', async () => {
    await seed({ 'households/h1': { name: 'Home', ownerId: 'ana', createdAt: new Date() } });
    await assertFails(setDoc(doc(db('ana'), 'households/h1/members/ana'), {
      role: 'owner',
      joinedAt: new Date(),
    }));
  });

  test('a household\'s creator can\'t create someone else\'s membership', async () => {
    const firestore = db('ana');
    const batch = writeBatch(firestore);
    batch.set(doc(firestore, 'households/new'), { name: 'Home', ownerId: 'ana', createdAt: new Date() });
    batch.set(doc(firestore, 'households/new/members/ana'), { role: 'owner', joinedAt: new Date() });
    batch.set(doc(firestore, 'households/new/members/ben'), { role: 'owner', joinedAt: new Date() });
    await assertFails(batch.commit());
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
    batch.set(doc(firestore, 'households/new/members/ana'), { role: 'owner', joinedAt: new Date() });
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
