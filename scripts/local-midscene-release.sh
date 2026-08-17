#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="${HOME}/Desktop"
SKIP_BUILD=0
INSTALL_GLOBAL=0
GLOBAL_NPM_DEPS=(
  "puppeteer@24.6.0"
)

PACKAGE_SPECS=(
  "shared|packages/shared|@midscene/shared"
  "core|packages/core|@midscene/core"
  "playground|packages/playground|@midscene/playground"
  "webdriver|packages/webdriver|@midscene/webdriver"
  "web|packages/web-integration|@midscene/web"
  "computer|packages/computer|@midscene/computer"
  "android|packages/android|@midscene/android"
  "harmony|packages/harmony|@midscene/harmony"
  "ios|packages/ios|@midscene/ios"
  "cli|packages/cli|@midscene/cli"
)

usage() {
  cat <<'EOF'
Build and pack the local Midscene CLI deployment set.

Usage:
  pnpm run local:pack -- [options]

Options:
  --output-dir <dir>   Directory for generated tgz files. Defaults to ~/Desktop.
  --skip-build         Pack current dist output without rebuilding packages.
  --install-global     After packing, reinstall the global Midscene packages from
                       the generated tgz files in one npm install command.
  -h, --help           Show this help.

Examples:
  pnpm run local:pack
  pnpm run local:pack -- --output-dir /tmp/midscene-release
  pnpm run local:pack -- --install-global
EOF
}

log() {
  printf '\n==> %s\n' "$*"
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --)
      shift
      ;;
    --output-dir)
      [[ $# -ge 2 ]] || die "--output-dir requires a value"
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --install-global)
      INSTALL_GLOBAL=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

command -v pnpm >/dev/null 2>&1 || die "pnpm is required"
command -v node >/dev/null 2>&1 || die "node is required"
if [[ "$INSTALL_GLOBAL" -eq 1 ]]; then
  command -v npm >/dev/null 2>&1 || die "npm is required for --install-global"
fi

mkdir -p "$OUTPUT_DIR"
TMP_PACK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/midscene-local-pack.XXXXXX")"
trap 'rm -rf "$TMP_PACK_DIR"' EXIT

cd "$ROOT_DIR"

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  log "Building local packages"
  for spec in "${PACKAGE_SPECS[@]}"; do
    IFS='|' read -r alias package_dir package_name <<<"$spec"
    log "Building ${package_name}"
    pnpm --dir "$package_dir" run build
  done

  # The report viewer UI is bundled into @midscene/core/dist as an HTML
  # template. Rebuild it and re-inject so packed core carries the latest
  # report changes (e.g. error rendering) instead of a stale template.
  log "Building @midscene/report"
  pnpm --dir apps/report run build

  log "Injecting report template into @midscene/core"
  node apps/report/scripts/inject-report-template.mjs
else
  log "Skipping package builds"
fi

TGZ_FILES=()
PACKAGE_NAMES=()

log "Packing tgz files into ${OUTPUT_DIR}"
for spec in "${PACKAGE_SPECS[@]}"; do
  IFS='|' read -r alias package_dir package_name <<<"$spec"
  PACKAGE_NAMES+=("$package_name")

  log "Packing ${package_name}"
  pack_output="$(pnpm --dir "$package_dir" pack --pack-destination "$TMP_PACK_DIR")"
  pack_file="$(printf '%s\n' "$pack_output" | awk '/\.tgz$/ { file=$NF } END { print file }')"
  [[ -n "$pack_file" ]] || die "could not find packed tgz path for ${package_name}"

  if [[ "$pack_file" != /* ]]; then
    pack_file="${TMP_PACK_DIR}/${pack_file}"
  fi
  [[ -f "$pack_file" ]] || die "packed file not found: ${pack_file}"

  target_file="${OUTPUT_DIR}/midscene-${alias}.tgz"
  rm -f "$target_file"
  mv "$pack_file" "$target_file"
  TGZ_FILES+=("$target_file")
  printf 'packed %s -> %s\n' "$package_name" "$target_file"
done

CHECKSUM_FILE="${OUTPUT_DIR}/midscene-local-release-shasums.txt"
shasum -a 256 "${TGZ_FILES[@]}" >"$CHECKSUM_FILE"

log "Generated tgz files"
printf '%s\n' "${TGZ_FILES[@]}"
printf 'checksums: %s\n' "$CHECKSUM_FILE"

log "Recommended install command"
printf 'npm install -g'
for tgz in "${TGZ_FILES[@]}"; do
  printf ' \\\n  %q' "$tgz"
done
printf '\n'

if [[ "$INSTALL_GLOBAL" -eq 1 ]]; then
  log "Removing existing global Midscene packages"
  npm uninstall -g "${PACKAGE_NAMES[@]}" "${GLOBAL_NPM_DEPS[@]}" || true

  log "Installing generated tgz files globally"
  npm install -g "${TGZ_FILES[@]}" "${GLOBAL_NPM_DEPS[@]}"

  log "Verifying global Midscene CLI"
  midscene --version
  node <<'NODE'
const { createRequire } = require('node:module');
const { execFileSync } = require('node:child_process');
const path = require('node:path');

const globalRoot = execFileSync('npm', ['root', '-g'], {
  encoding: 'utf8',
}).trim();
const cliEntry = path.join(globalRoot, '@midscene/cli/dist/cli.js');
const cliRequire = createRequire(cliEntry);
const iosEntry = cliRequire.resolve('@midscene/ios');
const ios = cliRequire('@midscene/ios');

console.log(`@midscene/ios resolved by CLI: ${iosEntry}`);
if (typeof ios.agentFromIOSAuto !== 'function') {
  throw new Error('agentFromIOSAuto is not exported from the CLI-resolved @midscene/ios package');
}
console.log('agentFromIOSAuto: function');
NODE
fi
