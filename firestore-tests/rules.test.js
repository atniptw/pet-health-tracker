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
