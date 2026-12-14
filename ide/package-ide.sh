#!/usr/bin/env bash
# ==============================================================================
#  ide/package-ide.sh
#  Packages ready-to-download IDE plugins with zero npm/vsce dependencies:
#    1. dist/asmvel-vscode-<ver>.vsix      (VS Code / Cursor / Windsurf / VSCodium)
#    2. dist/asmvel-neovim-lsp-<ver>.tar.gz (Neovim + universal LSP + 823 symbol docs)
#    3. dist/asmvel-zed-<ver>.tar.gz        (Zed extension + universal LSP)
# ==============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-$ROOT/dist}"
RAW_VER="${2:-$(cat "$ROOT/VERSION" 2>/dev/null || echo '0.6.0')}"
VER="${RAW_VER#v}"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$OUT_DIR"

# 1) Build standard installable VS Code / Cursor .vsix package
VSIX_DIR="$STAGE/vsix"
mkdir -p "$VSIX_DIR/extension"
cp -r "$ROOT/ide/vscode/"* "$VSIX_DIR/extension/"
cp "$ROOT/ide/README.md" "$VSIX_DIR/extension/README.md"
cp "$ROOT/LICENSE" "$VSIX_DIR/extension/LICENSE" 2>/dev/null || true
# Sync package.json version to release version
python3 - "$VSIX_DIR/extension/package.json" "$VER" <<'PY'
import json, sys
p, ver = sys.argv[1], sys.argv[2]
with open(p, "r", encoding="utf-8") as f:
    data = json.load(f)
data["version"] = ver
with open(p, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
# Bundle universal LSP + docs registry inside the VSIX so offline hover/completion works
mkdir -p "$VSIX_DIR/extension/lsp" "$VSIX_DIR/extension/docs/registry/docs"
cp "$ROOT/ide/lsp/asmvel-lsp.js" "$VSIX_DIR/extension/lsp/"
cp "$ROOT/docs/registry/docs/"*.json "$VSIX_DIR/extension/docs/registry/docs/"

cat > "$VSIX_DIR/[Content_Types].xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension=".json" ContentType="application/json"/>
  <Default Extension=".js" ContentType="application/javascript"/>
  <Default Extension=".md" ContentType="text/markdown"/>
  <Default Extension=".vsixmanifest" ContentType="text/xml"/>
</Types>
XML

cat > "$VSIX_DIR/extension.vsixmanifest" <<XML
<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
  <Metadata>
    <Identity Language="en-US" Id="asmvel" Version="${VER}" Publisher="asmvel"/>
    <DisplayName>Asmvel — Pure-Assembly Web Framework</DisplayName>
    <Description xml:space="preserve">Syntax highlighting, live memory/stack/ABI diagnostics (anvil check), hover docs for 823+ macros/symbols, and autocomplete for Asmvel pure-assembly apps.</Description>
    <Categories>Programming Languages,Linters,Snippets</Categories>
    <License>extension/LICENSE</License>
  </Metadata>
  <Installation>
    <InstallationTarget Id="Microsoft.VisualStudio.Code"/>
  </Installation>
  <Dependencies/>
  <Assets>
    <Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/>
    <Asset Type="Microsoft.VisualStudio.Services.Content.Details" Path="extension/README.md" Addressable="true"/>
  </Assets>
</PackageManifest>
XML

VSIX_PATH="$OUT_DIR/asmvel-vscode-${VER}.vsix"
rm -f "$VSIX_PATH"
python3 - "$VSIX_DIR" "$VSIX_PATH" <<'PY'
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(dst, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    for root, _, files in os.walk(src):
        for f in sorted(files):
            full = os.path.join(root, f)
            rel = os.path.relpath(full, src).replace(os.sep, "/")
            zf.write(full, rel)
PY
echo "  Built $VSIX_PATH ($(stat -c '%s' "$VSIX_PATH") bytes)"

# 2) Build Neovim + Universal LSP bundle
NVIM_DIR="$STAGE/asmvel-neovim-lsp-${VER}"
mkdir -p "$NVIM_DIR/ide/lsp" "$NVIM_DIR/ide/neovim" "$NVIM_DIR/docs/registry/docs"
cp "$ROOT/ide/lsp/asmvel-lsp.js" "$NVIM_DIR/ide/lsp/"
cp "$ROOT/ide/neovim/asmvel.lua" "$NVIM_DIR/ide/neovim/"
cp "$ROOT/ide/README.md" "$NVIM_DIR/"
cp "$ROOT/docs/registry/docs/"*.json "$NVIM_DIR/docs/registry/docs/"
NVIM_PATH="$OUT_DIR/asmvel-neovim-lsp-${VER}.tar.gz"
tar -czf "$NVIM_PATH" -C "$STAGE" "asmvel-neovim-lsp-${VER}"
echo "  Built $NVIM_PATH ($(stat -c '%s' "$NVIM_PATH") bytes)"

# 3) Build Zed Extension + Universal LSP bundle
ZED_DIR="$STAGE/asmvel-zed-${VER}"
mkdir -p "$ZED_DIR/ide/lsp" "$ZED_DIR/docs/registry/docs"
sed "s/^version = .*/version = \"${VER}\"/" "$ROOT/ide/zed/extension.toml" > "$ZED_DIR/extension.toml"
cp "$ROOT/ide/lsp/asmvel-lsp.js" "$ZED_DIR/ide/lsp/"
cp "$ROOT/ide/README.md" "$ZED_DIR/"
cp "$ROOT/docs/registry/docs/"*.json "$ZED_DIR/docs/registry/docs/"
ZED_PATH="$OUT_DIR/asmvel-zed-${VER}.tar.gz"
tar -czf "$ZED_PATH" -C "$STAGE" "asmvel-zed-${VER}"
echo "  Built $ZED_PATH ($(stat -c '%s' "$ZED_PATH") bytes)"
