#!/bin/zsh
# Builds "AI CLI Launcher.app" in this folder. `./build.sh --install` also copies it to ~/Applications.
set -eu
cd -- "${0:A:h}"

install=false
for arg in "$@"; do
  case $arg in
    --install) install=true ;;
    *) print -u2 "usage: ./build.sh [--install]"; exit 64 ;;
  esac
done

app="AI CLI Launcher.app"
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
xcrun swiftc -swift-version 6 -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$scratch/AICLILauncher"

rm -rf -- "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/aiuse"
cp Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns aiuse/AIUsage.html "$app/Contents/Resources/"
# The AI Usage window runs this bundled dashboard unless ~/.local/bin/ai-usage-dashboard exists.
cp aiuse/ai-usage-dashboard aiuse/claude-pick aiuse/codex-pick aiuse/aiuse_config.py "$app/Contents/Resources/aiuse/"
mv -f "$scratch/AICLILauncher" "$app/Contents/MacOS/AICLILauncher"
codesign --force --sign - "$app"
print "Built $PWD/$app"

if $install; then
  mkdir -p "$HOME/Applications"
  rm -rf -- "$HOME/Applications/$app"
  ditto "$app" "$HOME/Applications/$app"
  print "Installed to ~/Applications/$app. Quit a running copy, then open it again."
fi
