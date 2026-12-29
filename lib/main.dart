import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'app.dart';
import 'data/household/account_repository.dart';
import 'data/household/household_log.dart';
import 'data/household/household_repository.dart';
import 'data/household/invite_repository.dart';
import 'data/local/database.dart';
import 'data/local/local_event_repository.dart';
import 'data/local/local_event_type_repository.dart';
import 'data/local/local_pet_repository.dart';
import 'data/local/local_settings.dart';
import 'data/local/phone_records.dart';
import 'data/repositories.dart';
import 'firebase_options.dart';
import 'ui/invite/device_camera.dart';
import 'ui/session/session.dart';

/// The name of the app's database file in the platform's databases folder.
const databaseFileName = 'pet_health_tracker.db';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Crash reports come from release builds only. Debug builds keep Flutter's
  // default error handlers, which print to the console.
  final crashlytics = FirebaseCrashlytics.instance;
  await crashlytics.setCrashlyticsCollectionEnabled(kReleaseMode);
  if (kReleaseMode) {
    FlutterError.onError = crashlytics.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(crashlytics.recordError(error, stack, fatal: true));
      return true;
    };
  }

  final db = await openAppDatabase(
    databaseFactory,
    join(await getDatabasesPath(), databaseFileName),
  );
  final eventTypes = await LocalEventTypeRepository.open(db, _ids);
  runApp(_session(db, eventTypes));
}

final _ids = const Uuid().v4;

/// The app on the phone's records in [db], and on Firestore once signed in.
Session _session(Database db, LocalEventTypeRepository eventTypes) {
  final auth = FirebaseAuth.instance;
  final firestore = FirebaseFirestore.instance;
  final settings = LocalSettings(db);
  final records = PhoneRecords(db, eventTypes);
  return Session(
    phone: LogRepositories(
      pets: LocalPetRepository(db, DateTime.now, _ids),
      eventTypes: eventTypes,
      events: LocalEventRepository(db, eventTypes, DateTime.now, _ids),
    ),
    accounts: FirestoreAccountRepository(
      auth,
      firestore,
      google: _signInWithGoogle,
      apple: _signInWithApple,
      signOutOfGoogle: _signOutOfGoogle,
      clearCache: _clearFirestoreCache,
    ),
    households: FirestoreHouseholdRepository(auth, firestore, records, settings, _ids),
    invites: FirestoreInviteRepository(auth, firestore, DateTime.now),
    camera: DeviceCamera.new,
    settings: settings,
    openHousehold: (householdId, uid) => openHouseholdLog(
      firestore,
      settings,
      DateTime.now,
      _ids,
      householdId: householdId,
      uid: uid,
    ),
    phoneHasRecords: records.any,
    loadFailed: App.loadFailed,
    child: const App(clock: DateTime.now),
  );
}

/// Google sign-in, set up when first used: `initialize` may run only once.
final _googleReady = GoogleSignIn.instance.initialize();

Future<UserCredential?> _signInWithGoogle() async {
  await _googleReady;
  try {
    final account = await GoogleSignIn.instance.authenticate();
    final credential = GoogleAuthProvider.credential(idToken: account.authentication.idToken);
    return await FirebaseAuth.instance.signInWithCredential(credential);
  } on GoogleSignInException catch (error) {
    if (error.code == GoogleSignInExceptionCode.canceled) return null;
    rethrow;
  }
}

Future<void> _signOutOfGoogle() async {
  await _googleReady;
  await GoogleSignIn.instance.signOut();
}

/// Asks Apple for the name only, which fills in Your name.
Future<UserCredential?> _signInWithApple() async {
  try {
    return await FirebaseAuth.instance.signInWithProvider(AppleAuthProvider()..addScope('name'));
  } on FirebaseAuthException catch (error) {
    if (error.code == 'canceled') return null;
    rethrow;
  }
}

/// Firestore works again without a restart: the plugin drops its native
/// instance when terminated, and starts a new one at the next call.
Future<void> _clearFirestoreCache() async {
  await FirebaseFirestore.instance.terminate();
  await FirebaseFirestore.instance.clearPersistence();
}
