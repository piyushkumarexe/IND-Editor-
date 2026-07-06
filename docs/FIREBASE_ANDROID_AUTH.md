# Firebase Android Authentication Checklist

Google Sign-In error `com.google.android.gms.common.api.ApiException: 10` is a Firebase/OAuth configuration error, not a normal runtime auth failure.

This app is configured locally as:

- Firebase project ID: `capcut-19c29`
- Android package/application ID: `com.example.videoeditor`
- Android app ID: `1:572886324075:android:44303d51611a9e0646b22e`
- Web OAuth client ID: `572886324075-q9uvnevfo4u96ue3nq4gfjc6birjaha2.apps.googleusercontent.com`

## Required Firebase Console settings

1. Firebase Console → Authentication → Sign-in method → enable **Google**.
2. Firebase Console → Project settings → Your apps → Android app:
   - Package name must be exactly `com.example.videoeditor`.
   - Add the SHA-1 and SHA-256 fingerprints for every signing key used to build APKs.
   - For GitHub Actions release APKs, use the fingerprints in `docs/ANDROID_RELEASE_SIGNING_SHA.md`.
3. Download a fresh `google-services.json` after adding SHA fingerprints and replace:
   - `android/app/google-services.json`
4. Rebuild the APK; do not reuse an old APK after changing Firebase settings.

## Get local debug SHA fingerprints

From the project root:

```bash
cd android
./gradlew signingReport
```

Copy the SHA-1 and SHA-256 shown for the `debug` variant into Firebase.

## Get release SHA fingerprints

If using `android/key.properties` and a release/upload keystore:

```bash
keytool -list -v -keystore path/to/upload-keystore.jks -alias upload
```

Copy both SHA-1 and SHA-256 into Firebase.

## Current audit note

The checked-in `android/app/google-services.json` contains the correct package name but only includes a web OAuth client. If Google Sign-In still returns `ApiException: 10`, the Android OAuth client for the signing SHA has not been added in Firebase yet. Add the SHA fingerprints and download a new JSON.
