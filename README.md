# Khaata

A shared-expense ledger: keep a book of people, split bills, track who owes whom.

## Run it now (no backend)

```
flutter pub get
dart run build_runner build
flutter run
```

Without Supabase keys the app is a private, on-device ledger. Accounts, invitations,
sync, receipts and push need the setup below.

## Set up the backend

1. Create a project at supabase.com.
2. Apply the schema: `npx supabase link --project-ref <ref>` then `npx supabase db push`.
3. Authentication > Providers: keep Email with "Confirm email" on. For Google, add your OAuth client,
   then set `"GOOGLE_SIGN_IN": true` in `env.json` to show the button.
4. Authentication > URL Configuration: add redirect URL `com.khaata.khaata://login`.
5. Copy `env.example.json` to `env.json`, fill it in, then run
   `flutter run --dart-define-from-file=env.json`.

Only the publishable/anon key belongs in the app. Never put the service role key in `env.json`.

## Push notifications (Firebase)

1. Create a Firebase project and add an Android app with id `com.khaata.khaata`.
2. Put the app's API key, app id, sender id and project id in `env.json`.
3. Create a service account key (Project settings > Service accounts). Keep the file out of the repo.
4. Set function secrets and deploy:
   ```
   npx supabase secrets set WEBHOOK_SECRET=<long random string>
   npx supabase secrets set FCM_SERVICE_ACCOUNT="$(cat service-account.json)"
   npx supabase functions deploy push
   ```
5. Database > Webhooks: on INSERT into `public.notifications`, call the `push` function with
   header `x-webhook-secret: <the same string>`.

## Test

```
flutter test                                  # money, splits, balances, backup, offline queue, UI flow
cd supabase/tests && npm ci && npm test       # real migration + access-control attacks
```

The database tests run the migration in PGlite with a stand-in for Supabase's `auth` schema.
Storage policies, realtime, sign-in and push delivery still need a check against a real project.

## Release

`git tag v1.0.0 && git push origin v1.0.0` builds a signed APK and publishes a GitHub Release.
Repository secrets needed: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`,
`APP_ENV_JSON` (the contents of `env.json`). Keep the keystore safe: without it, installed
apps cannot be updated.

For Google Play, build with `"DISTRIBUTION": "play"` so "Check for updates" opens the store.

## Design decisions

- **Contact vs user.** A contact is an entry in one person's book. It links to an account only when
  that user accepts an invitation; history recorded before then moves with it. Phone or email
  matches never link accounts by themselves.
- **Khaatas** are separate books (a trip, a flat), each with its own people and balances; a person's
  overall balance is the sum across them. Anyone who has
  joined a khaata can add entries and record who paid. Its writer edits an entry; the writer or the
  khaata owner can delete it. Only the owner changes the khaata's name and people.
- **QR codes.** A person's code carries their name (and account code); scanning it adds them. A khaata's
  code carries a secret token; scanning it joins that khaata. Removing a member replaces the token.
- **Logo.** All icons and splash art are drawn from `branding/generate.html`; rerun `python branding/generate.py`
  after editing it. Lettering is Noto Nastaliq Urdu (SIL Open Font License).
- **Money** is integer minor units everywhere. Splits use largest-remainder, so shares always
  add up to the total.
- **Balances are never stored.** They are derived from expenses and confirmed settlements.
- **Writes go through database functions.** Clients cannot insert or edit financial rows.
- **Idempotency.** The client creates record ids, so retries and the offline queue cannot duplicate.
- **Disputes** flag a share but leave it in the balance until the creator edits or deletes the expense.
- **Payments** to a registered person are pending until they confirm; pending ones do not move balances.
- **Deletes are soft** and audited.

## Not built yet

Custom categories, other languages, SMS/email invitations,
iOS. Only 2-decimal currencies are offered, with no conversion between them.
