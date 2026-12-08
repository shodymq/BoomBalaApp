#!/bin/sh

# NSAllowsLocalNetworking exists in Info.plist only so Debug builds can reach a
# local development API. Release and Profile builds must not carry it.
if [ "$CONFIGURATION" = "Debug" ]; then
  exit 0
fi

PLIST="$TARGET_BUILD_DIR/$INFOPLIST_PATH"
if [ ! -f "$PLIST" ]; then
  echo "error: built Info.plist not found at $PLIST" >&2
  exit 1
fi

/usr/libexec/PlistBuddy -c "Delete :NSAppTransportSecurity:NSAllowsLocalNetworking" "$PLIST" 2>/dev/null || true
# Remove the dictionary when nothing else is left in it.
if [ "$(/usr/libexec/PlistBuddy -c "Print :NSAppTransportSecurity" "$PLIST" 2>/dev/null | grep -c '=')" = "0" ]; then
  /usr/libexec/PlistBuddy -c "Delete :NSAppTransportSecurity" "$PLIST" 2>/dev/null || true
fi

if /usr/libexec/PlistBuddy -c "Print :NSAppTransportSecurity:NSAllowsLocalNetworking" "$PLIST" >/dev/null 2>&1; then
  echo "error: NSAllowsLocalNetworking is still present in a $CONFIGURATION build" >&2
  exit 1
fi
