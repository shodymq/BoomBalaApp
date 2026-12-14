# Android upload key: owner instructions (macOS)

Who: the owner only, on their own Mac. Time: about 20 minutes.
Result: a real upload keystore, two backups, and the certificate fingerprints
(SHA-256 for the build, SHA-1 for Google Cloud).

Rules:
- Never send the keystore file or its passwords to chat, email, a ticket, git
  or a shared drive. The engineer needs only: the alias and the SHA-256 /
  SHA-1 fingerprints. Fingerprints are public data, not secrets.
- With Play App Signing (the default), this is the **upload** key; Google holds
  the app-signing key. A lost or leaked upload key can be reset through Play
  Console support, but it takes days and blocks releases. Back it up.
- The throwaway key used in engineering checks (`throwaway`, alias `up`) is
  **not** an upload key and must never be uploaded to Play.

## 1. Tools

Android Studio's bundled JDK has `keytool`:

```bash
export PATH="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin:$PATH"
keytool -help >/dev/null && echo ok
```

## 2. Create the keystore

Use a folder that is not synced (not iCloud Drive, Dropbox or Google Drive):

```bash
mkdir -p ~/BoomBalaKeys && chmod 700 ~/BoomBalaKeys
keytool -genkeypair -v \
  -keystore ~/BoomBalaKeys/boombala-upload.jks \
  -storetype PKCS12 \
  -alias upload \
  -keyalg RSA -keysize 4096 -validity 10000 \
  -dname "CN=Boom Bala, O=<legal entity name>, C=KZ"
chmod 600 ~/BoomBalaKeys/boombala-upload.jks
```

- `keytool` asks for the password interactively; do not put it on the command
  line (it would stay in shell history).
- For PKCS12, the key password equals the store password. Use one strong,
  generated password (24+ characters, from a password manager).
- `O=` is the real legal name of the Play developer account holder. Do not make
  it up; if unsure, leave out `O=`.

## 3. Store the password and back up the file

1. Save the password in a password manager entry "Boom Bala Android upload
   key" with alias `upload` and the file name.
2. Make two backups of `boombala-upload.jks`:
   - an encrypted USB drive kept offline (Disk Utility → APFS (Encrypted));
   - the password manager entry itself (attach the file if it supports
     attachments), or a second encrypted drive in a different place.
3. Check that a backup opens (step 4 with the backup path).

## 4. Read the fingerprints

```bash
keytool -list -v -keystore ~/BoomBalaKeys/boombala-upload.jks -alias upload
```

Copy from the output:
- `SHA256: AA:BB:...`: send to the engineer, used as `ANDROID_UPLOAD_CERT_SHA256`.
- `SHA1: AA:BB:...`: goes into the Google Cloud Android OAuth client for
  internal and sideloaded builds (see `PRODUCTION_AUTH_CONFIG.md`).

After the first upload, Play Console → Test and release → App integrity →
App signing also shows the **app signing key** SHA-1/SHA-256. The app
signing SHA-1 also goes into a second Google Cloud Android client: builds
installed from Play are signed with it, not with the upload key.

## 5. Build the AAB on this Mac

**Easiest way (added 2026-12-14):** `scripts/release/owner_build_android.sh production` does the
steps below for you: hidden password prompt, fingerprint shown from the keystore for you to confirm,
build, verification, evidence file. It never uploads. The manual commands remain for reference.

The secrets are entered into the shell for this one session only, not into
files:

```bash
cd <repository>
read -s "ANDROID_KEYSTORE_PASSWORD?Keystore password: "; echo
export ANDROID_KEYSTORE_PASSWORD
export ANDROID_KEY_PASSWORD="$ANDROID_KEYSTORE_PASSWORD"
export ANDROID_KEYSTORE_PATH=~/BoomBalaKeys/boombala-upload.jks
export ANDROID_KEY_ALIAS=upload
export ANDROID_UPLOAD_CERT_SHA256="<SHA256 from step 4>"
# plus the production config from PRODUCTION_AUTH_CONFIG.md
scripts/release/build_android_release.sh production
unset ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_PASSWORD
```

(`read -s "VAR?prompt"` is zsh syntax, the macOS default shell.)

The script refuses to finish unless the bundle is signed by exactly this
certificate and it is not a debug certificate.

## 6. If the key is lost or leaked

Play Console → App integrity → App signing → "Request upload key reset".
Create a new key with steps 2–4 and export its certificate:

```bash
keytool -export -rfc -keystore ~/BoomBalaKeys/boombala-upload-new.jks \
  -alias upload -file upload_certificate.pem
```

Upload the `.pem` (public certificate only) in the reset request. Then
update `ANDROID_UPLOAD_CERT_SHA256` and the upload-key SHA-1 in Google Cloud.
