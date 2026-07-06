# Google Sign-In Fix Report

Generated from the actual signed APK artifact produced by GitHub Actions run `28001739827`.

## Android application identity

```text
applicationId/package: com.example.videoeditor
Firebase project: capcut-19c29
Firebase Android app id: 1:572886324075:android:44303d51611a9e0646b22e
```

## Actual APK signing certificate

Read from the signed APK artifact `app-release.apk` and GitHub Actions `apk-signature-report.txt`.

```text
Certificate DN: CN=Piyush CapCut, OU=Android, O=CapCut, L=India, ST=India, C=IN
SHA-1:   E9:A9:7B:7C:83:64:B9:25:A2:36:13:2A:FF:E7:86:C8:3F:AD:C7:A7
SHA-256: D0:C9:6F:81:5A:FB:8E:79:74:67:33:B3:2D:27:D4:81:97:91:4E:EF:2B:3F:7E:32:31:0E:68:59:D9:E5:9C:19
```

## Current checked-in google-services.json audit

Current file: `android/app/google-services.json`

```text
package_name: com.example.videoeditor
project_id: capcut-19c29
Android OAuth client present: NO
Web OAuth client present: YES
```

The file currently contains only an OAuth client with:

```text
client_type: 3
```

For Google Sign-In on Android, Firebase must generate/include an Android OAuth client with:

```text
client_type: 1
package_name: com.example.videoeditor
certificate_hash: <SHA-1 above>
```

## Required Firebase Console action

1. Open Firebase Console.
2. Select project `capcut-19c29`.
3. Go to Project settings → General → Your apps → Android app `com.example.videoeditor`.
4. Add both fingerprints:

```text
SHA-1:   E9:A9:7B:7C:83:64:B9:25:A2:36:13:2A:FF:E7:86:C8:3F:AD:C7:A7
SHA-256: D0:C9:6F:81:5A:FB:8E:79:74:67:33:B3:2D:27:D4:81:97:91:4E:EF:2B:3F:7E:32:31:0E:68:59:D9:E5:9C:19
```

5. Ensure Authentication → Sign-in method → Google is enabled.
6. Download the new `google-services.json`.
7. Replace `android/app/google-services.json`.
8. Commit and rebuild the APK using the same GitHub Actions release keystore.

## Important

This cannot be fixed by Dart code alone. `ApiException: 10` is caused by Firebase/Google OAuth configuration rejecting this APK signing certificate.
