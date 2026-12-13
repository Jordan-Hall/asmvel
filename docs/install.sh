#!/bin/sh
# Asmvel Official Installer (Linux x86-64 / ARM64 / RISC-V, macOS Apple Silicon / Intel, Embedded)
# Usage: curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh
set -eu

REPO="Jordan-Hall/asmvel"
INSTALL_DIR="${ASMVEL_HOME:-$HOME/.asmvel}"
BIN_DIR="$INSTALL_DIR/bin"
TARGET_OVERRIDE=""

for arg in "$@"; do
  case "$arg" in
    --target=*) TARGET_OVERRIDE="${arg#--target=}" ;;
  esac
done

OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|amd64) ARCH="x86_64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  riscv64) ARCH="riscv64" ;;
esac
case "$OS" in
  linux)  PLATFORM="linux-${ARCH}" ;;
  darwin) PLATFORM="macos-${ARCH}" ;;
  *)      echo "Unsupported OS: $OS (use install.ps1 on Windows)"; exit 1 ;;
esac
[ "$PLATFORM" = "linux-arm64" ] && PLATFORM="linux-aarch64"

echo ""
echo "  Asmvel Installer — $PLATFORM"
echo "  Destination: $INSTALL_DIR"
echo ""

mkdir -p "$BIN_DIR"

# 1) Try prebuilt GitHub Release tarball first (no git/compiler needed!)
ASSET="anvil-${PLATFORM}.tar.gz"
URL="https://github.com/${REPO}/releases/latest/download/${ASSET}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if command -v curl >/dev/null 2>&1 && curl -fsSL "$URL" -o "$TMP/$ASSET" 2>/dev/null; then
  echo "  -> Downloading prebuilt $ASSET..."
  tar -xzf "$TMP/$ASSET" -C "$INSTALL_DIR"
  chmod +x "$BIN_DIR/anvil"
else
  echo "  -> No prebuilt release for $PLATFORM yet; bootstrapping from source..."
  if [ -d "$INSTALL_DIR/framework/.git" ]; then
    git -C "$INSTALL_DIR/framework" pull --ff-only
  else
    git clone --depth 1 "https://github.com/${REPO}.git" "$INSTALL_DIR/framework"
  fi
  if [ "$PLATFORM" = "linux-x86_64" ] && command -v as >/dev/null 2>&1 && command -v gcc >/dev/null 2>&1; then
    (cd "$INSTALL_DIR/framework" && make anvil && cp anvil "$BIN_DIR/anvil")
  elif [ -f "$INSTALL_DIR/framework/tools/anvil/targets/$PLATFORM/anvil.s" ] && command -v cc >/dev/null 2>&1; then
    cc "$INSTALL_DIR/framework/tools/anvil/targets/$PLATFORM/anvil.s" -o "$BIN_DIR/anvil"
  else
    echo "  ERROR: Need either a prebuilt release binary or an assembler/linker (as/cc/clang)." >&2
    exit 1
  fi
  cp -r "$INSTALL_DIR/framework/packages" "$INSTALL_DIR/packages"
  cp -r "$INSTALL_DIR/framework/skills" "$INSTALL_DIR/skills"
fi

# Update shell profile PATH if missing
add_path() {
  RC="$1"
  if [ -f "$RC" ] && ! grep -q "$BIN_DIR" "$RC" 2>/dev/null; then
    printf '\nexport ASMVEL_HOME="%s"\nexport PATH="$ASMVEL_HOME/bin:$PATH"\n' "$INSTALL_DIR" >> "$RC"
  fi
}
add_path "$HOME/.bashrc"
add_path "$HOME/.zshrc"
add_path "$HOME/.profile"

echo ""
echo "  Installed: $BIN_DIR/anvil"
if [ -n "$TARGET_OVERRIDE" ]; then
  echo "  Target override: ASMVEL_TARGET=$TARGET_OVERRIDE"
fi
echo ""
echo "  Next steps:"
echo "    export PATH=\"$BIN_DIR:\$PATH\""
echo "    anvil --help"
echo "    anvil target:list"
echo "    anvil skill:install        # install AI coding agent skills"
echo ""
