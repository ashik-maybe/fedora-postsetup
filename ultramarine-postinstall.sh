#!/usr/bin/env bash

# ultramarine-postinstall.sh — Baseline post-install for Ultramarine Linux.
# Tunes DNF, updates the system, and cleans up.
#
# Usage:
#   sudo ./ultramarine-postinstall.sh [--dry-run] [--help]
#
# Exit codes: 0 ok · 1 error · 2 aborted
# Idempotent: safe to re-run. Must run as root (except --dry-run).
#
# Ultramarine Linux (Fedora-based) already includes RPM Fusion, Flathub,
# and multimedia codecs out of the box. This script is a safe, minimal
# baseline: tune DNF, refresh/upgrade, and clean up.

set -euo pipefail
IFS=$'\n\t'

# 0. Config
readonly DNF_CONF="/etc/dnf/dnf.conf"
readonly DNF_KEYS=(
	"max_parallel_downloads=10"
	"fastestmirror=True"
	"max_downloads_per_mirror=5"
)

DRY_RUN=false

# 1. Helpers
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[0;33m'
RED='\033[0;31m'
NC='\033[0m'
log() { echo -e "${BLUE}[INFO]${NC} $1"; }
ok() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
die() {
	echo -e "${RED}[ERROR]${NC} $1" >&2
	exit 1
}

run() {
	local IFS=' '
	log "→ $*"
	if $DRY_RUN; then return 0; fi
	"$@"
}

usage() {
	sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
	echo ""
	echo "Options:"
	echo "  --dry-run   Print steps without changing the system"
	echo "  --help, -h  Show this help"
	exit 0
}

# 2. Pre-flight guards
parse_args() {
	while [[ $# -gt 0 ]]; do
		case "$1" in
		--dry-run) DRY_RUN=true ;;
		--help | -h) usage ;;
		*) die "Unknown argument: $1 (try --help)" ;;
		esac
		shift
	done
}

require_root() {
	if $DRY_RUN; then
		warn "Dry-run: skip root check"
		return 0
	fi
	[[ $EUID -eq 0 ]] || die "Please run with sudo: sudo $0"
}

require_ultramarine() {
	if [[ -f /etc/ultramarine-release ]]; then
		return 0
	fi
	if [[ -r /etc/os-release ]] && grep -Eq '^ID=(ultramarine|"ultramarine")$' /etc/os-release; then
		return 0
	fi
	die "This script is for Ultramarine Linux only (/etc/ultramarine-release missing and /etc/os-release ID is not ultramarine)."
}

# 3. Steps
step_optimise_dnf() {
	log "Configuring DNF for faster downloads..."
	local kv
	for kv in "${DNF_KEYS[@]}"; do
		local key="${kv%%=*}"
		if grep -q "^${key}=" "$DNF_CONF" 2>/dev/null; then
			log "${key} already configured"
		else
			log "→ printf '%s\\n' '$kv' >> '$DNF_CONF'"
			if ! $DRY_RUN; then
				printf '%s\n' "$kv" >>"$DNF_CONF"
			fi
			ok "Added $kv"
		fi
	done
}

step_system_update() {
	log "Refreshing repositories and upgrading packages..."
	run dnf upgrade --refresh -y
}

step_cleanup() {
	log "Removing unused packages and cache..."
	run dnf autoremove -y
	run dnf clean all
}

# 4. Main
main() {
	parse_args "$@"
	require_root
	require_ultramarine
	log "Starting Ultramarine post-install baseline..."
	step_optimise_dnf
	step_system_update
	step_cleanup
	echo ""
	ok "Setup complete."
	echo "DNF: parallel downloads, fastestmirror, 5 per mirror."
	echo "System: updated. Unused packages and cache: cleaned."
	warn "Restart the machine."
}

main "$@"
