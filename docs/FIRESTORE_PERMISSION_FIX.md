# Firestore Permission Denied Fix

Google Sign-In can succeed while the app still shows:

```text
[cloud_firestore/permission-denied] The caller does not have permission to execute the specified operation.
```

That means Firebase Authentication is working, but Firestore rules are not deployed or are too restrictive for the Firebase project.

## Current Firebase project

```text
capcut-19c29
```

## Required deploy

From the project root, after logging into Firebase CLI with an account that owns the Firebase project:

```bash
firebase login
firebase use capcut-19c29
firebase deploy --only firestore:rules
```

The rules file is:

```text
firestore.rules
```

The Firebase CLI config is:

```text
.firebaserc
firebase.json
```

## Rules summary

- Users can read/write only their own user document: `/users/{uid}`.
- Projects can be created/read/updated/deleted only by their owner `userId`.

## Important

This is not a Google OAuth SHA problem anymore if the error is `cloud_firestore/permission-denied`.
It means Google Sign-In already authenticated the user and the next Firestore profile read/write was denied.
