#!/bin/sh

# Signed/archive builds must provide the native reversed client ID used by
# google_sign_in_ios. Unsigned Flutter compile checks intentionally remain
# possible without deployment credentials.
if { [ "$CONFIGURATION" = "Release" ] || [ "$CONFIGURATION" = "Profile" ]; }; then
  case "${PRODUCT_BUNDLE_IDENTIFIER:-}" in
    kz.boombala.app)
      ;;
    *)
      echo "error: Set IOS_BUNDLE_IDENTIFIER to the approved production bundle id." >&2
      exit 1
      ;;
  esac
fi

if { [ "$CONFIGURATION" = "Release" ] || [ "$CONFIGURATION" = "Profile" ]; } &&
  { [ "$ACTION" = "install" ] || [ "$CODE_SIGNING_ALLOWED" = "YES" ]; } &&
  [ -z "${GOOGLE_IOS_REVERSED_CLIENT_ID:-}" ]; then
  echo "error: Set GOOGLE_IOS_REVERSED_CLIENT_ID for signed/archive Google Sign-In builds." >&2
  exit 1
fi

# Dev flavor (Debug-dev / Profile-dev / Release-dev): Personal Team device
# builds only. Must never carry the production bundle id or entitlements, and
# a signed dev build still needs the reversed client id for Google's return URL.
case "$CONFIGURATION" in
  *-dev)
    if [ "${PRODUCT_BUNDLE_IDENTIFIER:-}" = "kz.boombala.app" ]; then
      echo "error: -dev configurations must not use the production bundle id." >&2
      exit 1
    fi
    case "${CODE_SIGN_ENTITLEMENTS:-}" in
      Runner/RunnerDev.entitlements) ;;
      *)
        echo "error: -dev configurations must sign with Runner/RunnerDev.entitlements." >&2
        exit 1
        ;;
    esac
    # BB_DEV_LOGIN_BUILD=YES (set only by scripts/release/ios_dev_device.sh
    # with DEV_LOGIN=1): synthetic-login build without Google, so no
    # reversed client id is needed.
    if [ "$CODE_SIGNING_ALLOWED" = "YES" ] && [ "${BB_DEV_LOGIN_BUILD:-NO}" != "YES" ] &&
      [ -z "${GOOGLE_IOS_REVERSED_CLIENT_ID:-}" ]; then
      echo "error: Set GOOGLE_IOS_REVERSED_CLIENT_ID (dev iOS OAuth client) for signed dev builds." >&2
      exit 1
    fi
    ;;
esac
