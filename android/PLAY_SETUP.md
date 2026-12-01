# Google Play: Premium and push setup

Versely for Android sells Premium through Google Play Billing and gets group
announcements and nudges through Firebase Cloud Messaging. The code is in
place and stays switched off until the steps below are done. Without them,
the Premium screen says Premium isn't available yet and no push token is
sent.

## 0. The app and its first upload

Play only lets you create subscriptions and in-app products once a build
that uses Billing has been uploaded, so this comes first.

1. Play Console › Create app: name "Versely | Bible Study App", default
   language English (United States), App, Free. The app id is
   `com.seventwenty8studio.versely` (android/app/build.gradle.kts); it can
   never change after the first upload.
2. **Upload key** (once, on the Mac; keep the file and passwords safe, for
   example in your password manager):
   ```
   cd ~/Desktop/7Twenty8/Project-Genesis/android
   "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool" -genkeypair -v \
     -keystore ~/versely-upload-key.jks -alias upload -keyalg RSA -keysize 4096 -validity 10000
   ```
   Then add to `android/local.properties` (git-ignored):
   ```
   versely.uploadKeystore=/Users/<you>/versely-upload-key.jks
   versely.uploadKeystorePassword=<the store password>
   versely.uploadKeyAlias=upload
   versely.uploadKeyPassword=<the key password>
   ```
   Play App Signing (on by default) keeps the real signing key at Google;
   this key only proves an upload is yours, and Google can reset it if lost.
3. Build the bundle: `./Scripts/android_release.sh` (from the repository
   folder). It runs the tests and writes `build/Android/Versely-<build>.aab`.
4. Play Console › Test and release › Testing › Internal testing › Create
   new release › upload the .aab, then add yourself (and testers) under
   Testers. Install from the opt-in link on an Android phone.
5. Play Console › App integrity › App signing: copy the **SHA-256** of the
   app signing key. It goes in the sermon App Link file
   (web/src/app/.well-known/assetlinks.json, from `androidSha256` in web/src/config.ts; done 1 December 2026) and, with the SHA-1, in Google
   Cloud for Google Drive (android/GOOGLE_DRIVE_SETUP.md) and Maps.

## 1. Database (once)

Run `supabase/migrations/20261205000000_android_premium_push.sql`. It adds
`premium_entitlements.store` ('app_store' or 'google_play') and the
`android_push_tokens` table (RLS on, each person sees only their own rows).
Run it before deploying the functions below.

## 2. The subscription in the Play Console

1. Monetize › Products › Subscriptions › Create subscription, with the
   product id `com.7twenty8studio.versely.premium` (the same id as iOS;
   `PlayBilling.PREMIUM_PRODUCT`, `PLAY_PRODUCT_IDS` in
   supabase/functions/_shared/play.ts).
2. Two auto-renewing base plans with the ids `monthly` ($7.99) and
   `yearly` ($59.99).
3. Optional: a free-trial offer on each base plan (for example 7 days, new
   customers only). The Premium screen shows it when the Google account can
   still have it.
4. Google Play has no Family Sharing for subscriptions, so Android offers the
   Individual plan only. The server would also accept a
   `com.7twenty8studio.versely.premium.family` product if one is made later.

## 2b. The Founder's pass and tips (Support Versely)

Monetize › Products › One-time products › Create, with the same ids as iOS
(`SupportProduct` in core:domain, `SUPPORT_PRODUCT_IDS` on the server):

| Product id | Name | Price |
| --- | --- | --- |
| `com.7twenty8studio.versely.founder` | Founder's Pass | $19.99 |
| `com.7twenty8studio.versely.tip.small` | Small Tip | $2.99 |
| `com.7twenty8studio.versely.tip.medium` | Generous Tip | $6.99 |
| `com.7twenty8studio.versely.tip.large` | Big Tip | $14.99 |

Play has no consumable/non-consumable switch: the app acknowledges the pass
(kept for good) and consumes tips (so they can be given again). They go to
`supporter-sync` with the account; deploy it after step 3's secrets. A
refund reaches `play-notifications` (voided purchase) and takes the seal
back. Separate from Premium both ways.

## 3. Checking purchases on the server

1. In Google Cloud (the project linked to the Play Console), create a
   service account and a JSON key for it.
2. In the Play Console › Users and permissions, invite the service
   account's email with "View financial data" and "Manage orders and
   subscriptions".
3. Add Supabase Edge Function secrets:
   - `GOOGLE_PLAY_SERVICE_ACCOUNT`: the whole JSON key.
   - `GOOGLE_PLAY_PACKAGE`: only if the app id isn't
     `com.seventwenty8studio.versely`.
   - `PLAY_RTDN_SECRET`: a random string of 24 or more characters.
4. Deploy `premium-sync` and `supporter-sync` (as before) and
   `play-notifications` with `--no-verify-jwt`.

## 4. Real-time developer notifications

1. In Google Cloud › Pub/Sub, create a topic (for example `versely-play`)
   and give `google-play-developer-notifications@system.gserviceaccount.com`
   the Publisher role on it.
2. Add a push subscription to the topic, with this endpoint:
   `https://<project>.supabase.co/functions/v1/play-notifications?secret=<PLAY_RTDN_SECRET>`
3. In the Play Console › Monetization setup, enter the topic name and send a
   test notification. It answers 200.

Renewals, cancellations, refunds and expiries then reach
`premium_entitlements` without the app being opened.

## 5. Push (Firebase Cloud Messaging)

1. Create a Firebase project and add an Android app with the app id.
2. Put its values in `android/local.properties` (no google-services.json is
   needed):
   ```
   versely.firebaseAppId=1:...:android:...
   versely.firebaseApiKey=...
   versely.firebaseProjectId=...
   versely.firebaseSenderId=...
   ```
3. Firebase › Project settings › Service accounts › Generate new private
   key. Save the JSON as the Edge Function secret `FIREBASE_SERVICE_ACCOUNT`.
4. Deploy `group-notify` again. It now sends to iPhones (APNs) and Android
   phones (FCM). Dead Android tokens are removed when FCM reports them.

## Testing

- Add testers as licence testers (Play Console › Settings › License
  testing). Their purchases renew quickly and are never charged.
- The app must be installed from a Play testing track (internal testing is
  enough) for Billing to answer. A build run from Android Studio shows
  "Premium isn't available yet".

## Maps (Explore's Map)

1. Google Cloud (the same project as Play and Drive) › APIs & Services ›
   Library › **Maps SDK for Android** › Enable.
2. Credentials › Create credentials › API key. Restrict it: Android apps,
   package `com.seventwenty8studio.versely` with the SHA-1 of the Play app
   signing key (Play Console › App integrity) and of your upload key
   (`keytool -list -v -keystore ~/versely-upload-key.jks`); API restriction:
   Maps SDK for Android only.
3. Add it to `android/local.properties`: `versely.mapsApiKey=<the key>`.
   Without it the Map shows the journeys as a list.
