#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h}"
BUILD="$ROOT/.build"
APP="$BUILD/索引中心.app"
SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"

# macOS 27 的命令行工具 SDK 把 SwiftUI 的 @State 改为宏，但套件未附带
# SwiftUIMacros 插件。这里固定使用本机已有的 26.5 SDK 编译，生成的 App
# 仍然可以在 macOS 27 上原生运行。
if [[ ! -d "$SDK" ]]; then
    SDK="$(xcrun --show-sdk-path)"
fi

mkdir -p "$BUILD"
if [[ -e "$APP" ]]; then
    [[ "$APP" == "$ROOT/.build/索引中心.app" ]] || { echo "构建路径异常" >&2; exit 1; }
    rm -rf "$APP"
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling 索引中心…"
swiftc -swift-version 5 -O -parse-as-library \
    -sdk "$SDK" -target arm64-apple-macos14.0 \
    -framework SwiftUI -framework AppKit -framework QuickLookUI \
    -framework PDFKit -framework CoreSpotlight -framework CoreServices -framework Carbon -framework Combine \
    "$ROOT"/Sources/*.swift \
    -o "$APP/Contents/MacOS/IndexCenter"

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --deep --sign - "$APP" >/dev/null
codesign --verify --deep --strict "$APP"
echo "Built: $APP"

if [[ "${1:-}" == "--install" ]]; then
    TARGET="$HOME/Applications/索引中心.app"
    LINK="$HOME/Desktop/索引中心.app"
    mkdir -p "$HOME/Applications"

    if [[ -e "$TARGET" ]]; then
        if [[ -f "$TARGET/Contents/Resources/AppIcon.icns" ]]; then
            pkill -x IndexCenter 2>/dev/null || true
            sleep 0.4
            rm -rf "$TARGET"
        else
            echo "发现同名但非本应用的项目，未覆盖：$TARGET" >&2
            exit 1
        fi
    fi

    ditto "$APP" "$TARGET"
    codesign --verify --deep --strict "$TARGET"

    if [[ -L "$LINK" ]]; then
        ln -sfn "$TARGET" "$LINK"
    elif [[ ! -e "$LINK" ]]; then
        ln -s "$TARGET" "$LINK"
    else
        echo "桌面已有名为“索引中心.app”的其他项目，未覆盖快捷入口。" >&2
    fi
    echo "Installed: $TARGET"
    echo "Desktop launcher: $LINK"
fi
