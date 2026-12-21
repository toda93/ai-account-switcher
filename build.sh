#!/bin/bash
set -e

# AntigravitySwitcher macOS Build Script
DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="AntigravitySwitcher"
APP_BUNDLE="$DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "🔨 Building $APP_NAME for macOS..."

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS"
mkdir -p "$RESOURCES"

EXTRA_CFLAGS=""
if [ -f "$DIR/oauth.local" ]; then
    while IFS='=' read -r key value; do
        key=$(echo "$key" | xargs)
        value=$(echo "$value" | xargs)
        if [ "$key" = "ANTIGRAVITY_OAUTH_CLIENT_ID" ] && [ -n "$value" ]; then
            EXTRA_CFLAGS="$EXTRA_CFLAGS -DCOMPILED_OAUTH_CLIENT_ID=\"\\\"$value\\\"\""
        elif [ "$key" = "ANTIGRAVITY_OAUTH_CLIENT_SECRET" ] && [ -n "$value" ]; then
            EXTRA_CFLAGS="$EXTRA_CFLAGS -DCOMPILED_OAUTH_CLIENT_SECRET=\"\\\"$value\\\"\""
        fi
    done < "$DIR/oauth.local"
fi

ARCH_FLAGS=""
if [ "$1" = "--universal" ] || [ "$2" = "--universal" ] || [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCH_FLAGS="-arch arm64 -arch x86_64"
    echo "🧩 Building Universal Binary (arm64 + x86_64)..."
fi

clang -fobjc-arc \
      $ARCH_FLAGS \
      -Wall -Wextra -Wno-unused-parameter \
      -framework Cocoa \
      -framework WebKit \
      -framework Security \
      -lsqlite3 \
      $EXTRA_CFLAGS \
      -I"$DIR/src" \
      "$DIR/src/main.m" \
      "$DIR/src/AppDelegate.m" \
      "$DIR/src/SwitcherController.m" \
      -o "$MACOS/$APP_NAME"

echo "✅ Native binary compiled: $MACOS/$APP_NAME"

cp "$DIR/Info.plist" "$CONTENTS/Info.plist"

if [ "$1" = "--dev" ]; then
    echo "🔗 Linking web assets for Hot-Reload Dev Mode..."
    ln -s "$DIR/web" "$RESOURCES/web"
else
    echo "📦 Copying web assets into bundle..."
    mkdir -p "$RESOURCES/web"
    cp -R "$DIR/web/"* "$RESOURCES/web/"
fi

chmod +x "$MACOS/$APP_NAME"
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

echo "🚀 Successfully built $APP_BUNDLE!"
echo "👉 Run with: open '$APP_BUNDLE'"
