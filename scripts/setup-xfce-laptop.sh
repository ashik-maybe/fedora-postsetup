#!/usr/bin/env bash

# setup-xfce-laptop.sh — Generic Fedora Xfce laptop setup (Fedora 45+).
# Applies safe display scaling/fonts, Xfce power settings, touchpad tweaks,
# and an optional power backend (power-profiles-daemon or TLP). No panel
# layout rewrites, no aggressive sysctl/kernel hacks, no user-data deletion.
#
# Usage:
#   ./scripts/setup-xfce-laptop.sh [OPTIONS]
#   ./scripts/setup-xfce-laptop.sh --dry-run --profile balanced --power ppd
#
# Exit codes: 0 ok · 1 error · 2 aborted
# Idempotent: safe to re-run. User-session xfconf settings; sudo only for
# system packages/services.

set -euo pipefail
IFS=$'\n\t'

# 0. Config
DRY_RUN=false
ASSUME_YES=false
PROFILE="auto"
DPI_OVERRIDE=""
POWER_BACKEND="ppd" # ppd|tlp|skip
GESTURES=false
SKIP_DISPLAY=false
SKIP_POWER=false
SKIP_TOUCHPAD=false
SKIP_POLISH=false

# Detected/display state
DETECTED_DISPLAY=""
DETECTED_RES=""
DETECTED_MM=""
DETECTED_DPI=""
EFFECTIVE_PROFILE=""
EFFECTIVE_DPI=""
EFFECTIVE_SCALING=""
UI_FONT=""
MONO_FONT=""
TITLE_FONT=""
PANEL_SIZE=""

XFCONF_OK=false
XRANDR_OK=false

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

run_soft() {
	# Like run, but do not fail the script on error (for best-effort xfconf).
	local IFS=' '
	log "→ $*"
	if $DRY_RUN; then return 0; fi
	if "$@"; then
		return 0
	else
		warn "Command failed (non-fatal): $*"
		return 0
	fi
}

usage() {
	cat <<'EOF'
setup-xfce-laptop.sh — Generic Fedora Xfce laptop setup (Fedora 45+).

Usage:
  ./scripts/setup-xfce-laptop.sh [OPTIONS]

Options:
  --dry-run            Print steps without changing the system
  --yes, -y            Skip confirmation prompts
  --profile PROFILE    Display profile: auto|compact|balanced|large|hidpi (default: auto)
  --dpi N              Override DPI value (positive integer)
  --power MODE         Power backend: ppd|tlp|skip (default: ppd)
  --gestures           Install/enable touchegg (opt-in)
  --skip-display       Skip display/DPI/font/panel-size user settings
  --skip-power         Skip power backend and Xfce power-manager settings
  --skip-touchpad      Skip touchpad xfconf settings
  --skip-polish        Skip low-risk polish (compositing/gestures)
  --help, -h           Show this help

Notes:
  - No TLP+PPD mixing; conflicts are reported, not auto-removed.
  - No panel layout/plugin rewrites. Panel row size is set only when the
    existing xfconf property is present.
  - Xfce user settings require xfconf-query (Xfce session). Missing tools are
    warned and skipped.
EOF
	exit 0
}

confirm() {
	if $ASSUME_YES || $DRY_RUN; then return 0; fi
	local reply
	read -rp "Proceed? (y/N): " -n 1 reply || true
	echo ""
	[[ "$reply" =~ ^[Yy]$ ]] || {
		warn "Cancelled."
		exit 2
	}
}

has_cmd() { command -v "$1" >/dev/null 2>&1; }

# 2. Pre-flight guards
parse_args() {
	while [[ $# -gt 0 ]]; do
		case "$1" in
		--dry-run) DRY_RUN=true ;;
		--yes | -y) ASSUME_YES=true ;;
		--profile)
			[[ $# -ge 2 ]] || die "--profile requires a value"
			PROFILE="$2"
			shift 2
			continue
			;;
		--dpi)
			[[ $# -ge 2 ]] || die "--dpi requires a value"
			DPI_OVERRIDE="$2"
			shift 2
			continue
			;;
		--power)
			[[ $# -ge 2 ]] || die "--power requires a value"
			POWER_BACKEND="$2"
			shift 2
			continue
			;;
		--gestures) GESTURES=true ;;
		--skip-display) SKIP_DISPLAY=true ;;
		--skip-power) SKIP_POWER=true ;;
		--skip-touchpad) SKIP_TOUCHPAD=true ;;
		--skip-polish) SKIP_POLISH=true ;;
		--help | -h) usage ;;
		*) die "Unknown argument: $1 (try --help)" ;;
		esac
		shift
	done

	case "$PROFILE" in
	auto | compact | balanced | large | hidpi) ;;
	*) die "Invalid --profile: $PROFILE (use auto|compact|balanced|large|hidpi)" ;;
	esac

	case "$POWER_BACKEND" in
	ppd | tlp | skip) ;;
	*) die "Invalid --power: $POWER_BACKEND (use ppd|tlp|skip)" ;;
	esac

	if [[ -n "$DPI_OVERRIDE" ]]; then
		[[ "$DPI_OVERRIDE" =~ ^[0-9]+$ ]] || die "--dpi must be a positive integer"
		((DPI_OVERRIDE >= 72 && DPI_OVERRIDE <= 384)) || die "--dpi out of sane range (72-384)"
	fi
}

require_sudo() {
	if $DRY_RUN; then
		warn "Dry-run: skip sudo check"
		return 0
	fi
	sudo -v || die "Sudo required."
}

needs_sudo() {
	local need_power=false
	local need_gestures=false
	if ! $SKIP_POWER && [[ "$POWER_BACKEND" != "skip" ]]; then
		need_power=true
	fi
	if $GESTURES && ! $SKIP_POLISH; then
		need_gestures=true
	fi
	$need_power || $need_gestures
}

# 3. Detection / xfconf helpers
step_detect_display() {
	XRANDR_OK=false
	XFCONF_OK=false
	if has_cmd xrandr; then
		XRANDR_OK=true
	else
		warn "xrandr not found; display auto-detection limited"
	fi
	if has_cmd xfconf-query; then
		XFCONF_OK=true
	else
		warn "xfconf-query not found; Xfce user settings will be skipped"
	fi

	local xout=""
	if $XRANDR_OK; then
		xout="$(xrandr --current 2>/dev/null || true)"
	fi

	if [[ -n "$xout" ]]; then
		local primary_line=""
		primary_line="$(printf '%s\n' "$xout" | grep -E ' connected primary ' | head -n1 || true)"
		if [[ -z "$primary_line" ]]; then
			primary_line="$(printf '%s\n' "$xout" | grep -E ' connected ' | head -n1 || true)"
		fi
		if [[ -n "$primary_line" ]]; then
			DETECTED_DISPLAY="$(awk '{print $1}' <<<"$primary_line")"
			DETECTED_RES="$(grep -oE '[0-9]+x[0-9]+' <<<"$primary_line" | head -n1 || true)"
			local mm=""
			mm="$(grep -oE '[0-9]+mm x [0-9]+mm' <<<"$primary_line" | head -n1 || true)"
			if [[ -n "$mm" ]]; then
				DETECTED_MM="$mm"
				local w_mm h_mm w_px h_px
				w_mm="$(awk '{print $1}' <<<"$mm")"
				w_mm="${w_mm%mm}"
				h_mm="$(awk '{print $3}' <<<"$mm")"
				h_mm="${h_mm%mm}"
				w_px="${DETECTED_RES%x*}"
				h_px="${DETECTED_RES#*x}"
				if [[ "$w_mm" =~ ^[0-9]+$ && "$h_mm" =~ ^[0-9]+$ && "$w_px" =~ ^[0-9]+$ && "$h_px" =~ ^[0-9]+$ ]] &&
					((w_mm > 0 && h_mm > 0)); then
					local dpi_x dpi_y
					dpi_x=$(((w_px * 254 + (w_mm * 5)) / (w_mm * 10)))
					dpi_y=$(((h_px * 254 + (h_mm * 5)) / (h_mm * 10)))
					DETECTED_DPI=$(((dpi_x + dpi_y) / 2))
				fi
			fi
		fi
	fi

	log "Display: ${DETECTED_DISPLAY:-unknown} res=${DETECTED_RES:-unknown} size=${DETECTED_MM:-unknown} dpi=${DETECTED_DPI:-unknown}"
}

choose_profile_from_auto() {
	local profile="balanced"
	local h=0 w=0
	if [[ "$DETECTED_RES" =~ ^([0-9]+)x([0-9]+)$ ]]; then
		w="${BASH_REMATCH[1]}"
		h="${BASH_REMATCH[2]}"
	fi

	if [[ -n "$DETECTED_DPI" ]]; then
		if ((DETECTED_DPI >= 170)); then
			profile="hidpi"
		elif ((DETECTED_DPI >= 135)); then
			profile="large"
		elif ((DETECTED_DPI >= 110)); then
			profile="balanced"
		else
			profile="compact"
		fi
	else
		if ((h >= 2160 || w >= 3840)); then
			profile="hidpi"
		elif ((h >= 1440)); then
			profile="large"
		elif ((h >= 1080)); then
			profile="balanced"
		elif ((h > 0)); then
			profile="compact"
		else
			profile="balanced"
		fi
	fi
	printf '%s\n' "$profile"
}

apply_profile_defaults() {
	local profile="$1"
	case "$profile" in
	compact)
		EFFECTIVE_DPI=96
		UI_FONT="Sans 10"
		MONO_FONT="Monospace 10"
		TITLE_FONT="Sans Bold 9"
		PANEL_SIZE=26
		;;
	balanced)
		EFFECTIVE_DPI=112
		UI_FONT="Sans 11"
		MONO_FONT="Monospace 10"
		TITLE_FONT="Sans Bold 10"
		PANEL_SIZE=30
		;;
	large)
		EFFECTIVE_DPI=125
		UI_FONT="Sans 12"
		MONO_FONT="Monospace 11"
		TITLE_FONT="Sans Bold 11"
		PANEL_SIZE=34
		;;
	hidpi)
		EFFECTIVE_DPI=192
		UI_FONT="Sans 11"
		MONO_FONT="Monospace 10"
		TITLE_FONT="Sans Bold 10"
		PANEL_SIZE=34
		;;
	*)
		die "Internal: unknown profile $profile"
		;;
	esac
}

xfconf_has_channel() {
	local channel="$1"
	xfconf-query -c "$channel" -l >/dev/null 2>&1
}

xfconf_set() {
	# xfconf_set <channel> <property> <type> <value> [value...]
	local channel="$1" prop="$2" type="$3"
	shift 3
	local -a values=("$@")

	if ! $XFCONF_OK; then
		warn "xfconf-query missing; skip $channel $prop"
		return 0
	fi
	if ! xfconf_has_channel "$channel"; then
		warn "xfconf channel '$channel' not available; skip $prop"
		return 0
	fi

	if xfconf-query -c "$channel" -p "$prop" >/dev/null 2>&1; then
		run_soft xfconf-query -c "$channel" -p "$prop" -s "${values[@]}"
	else
		run_soft xfconf-query -c "$channel" -p "$prop" -n -t "$type" -s "${values[@]}"
	fi
}

xfconf_set_bool() { xfconf_set "$1" "$2" bool "$3"; }
xfconf_set_int() { xfconf_set "$1" "$2" int "$3"; }
xfconf_set_string() { xfconf_set "$1" "$2" string "$3"; }

pkg_installed() {
	rpm -q "$1" >/dev/null 2>&1
}

service_active() {
	systemctl is-active --quiet "$1" 2>/dev/null
}

service_enabled() {
	systemctl is-enabled --quiet "$1" 2>/dev/null
}

# 4. Steps
step_display_profile() {
	if $SKIP_DISPLAY; then
		log "Display step skipped (--skip-display)"
		return 0
	fi

	if [[ "$PROFILE" == "auto" ]]; then
		EFFECTIVE_PROFILE="$(choose_profile_from_auto)"
	else
		EFFECTIVE_PROFILE="$PROFILE"
	fi
	apply_profile_defaults "$EFFECTIVE_PROFILE"

	if [[ -n "$DPI_OVERRIDE" ]]; then
		EFFECTIVE_DPI="$DPI_OVERRIDE"
	fi

	EFFECTIVE_SCALING=1
	if [[ "$PROFILE" == "hidpi" ]] || ((EFFECTIVE_DPI >= 180)); then
		EFFECTIVE_SCALING=2
	fi

	log "Profile: $EFFECTIVE_PROFILE (requested: $PROFILE), DPI: $EFFECTIVE_DPI, window scaling: $EFFECTIVE_SCALING"

	if ! $XFCONF_OK; then
		warn "No xfconf-query; skipping display/font/panel Xfce settings"
		return 0
	fi

	# xsettings (appearance/fonts/rendering)
	xfconf_set_int xsettings /Xft/DPI "$EFFECTIVE_DPI"
	xfconf_set_string xsettings /Gtk/FontName "$UI_FONT"
	xfconf_set_string xsettings /Gtk/MonospaceFontName "$MONO_FONT"
	xfconf_set_int xsettings /Xft/Antialias 1
	xfconf_set_int xsettings /Xft/Hinting 1
	xfconf_set_string xsettings /Xft/HintStyle "hintslight"
	xfconf_set_string xsettings /Xft/RGBA "rgb"

	# Window scaling only for explicit HiDPI/very high DPI.
	if ((EFFECTIVE_SCALING == 2)); then
		xfconf_set_int xsettings /Gdk/WindowScalingFactor 2
		xfconf_set_int xsettings /Gdk/UnscaledDPI $((EFFECTIVE_DPI * 1024 / 2))
		warn "HiDPI scaling enabled (WindowScalingFactor=2). Log out/in may be needed."
	else
		log "Window scaling left at 1x (not a HiDPI selection)"
	fi

	# xfwm4 fonts
	xfconf_set_string xfwm4 /general/title_font "$TITLE_FONT"

	# Panel row size: only when existing property is present (no layout rewrites).
	if xfconf_has_channel xfce4-panel; then
		local panel_props=""
		panel_props="$(xfconf-query -c xfce4-panel -l 2>/dev/null || true)"
		if grep -qx '/panels/panel-1/size' <<<"$panel_props"; then
			xfconf_set_int xfce4-panel /panels/panel-1/size "$PANEL_SIZE"
		elif grep -qx '/panels/panel-1/row-size' <<<"$panel_props"; then
			xfconf_set_int xfce4-panel /panels/panel-1/row-size "$PANEL_SIZE"
		else
			warn "xfce4-panel panel-1 size property not found; skipping panel size (no layout rewrite)"
		fi
	else
		warn "xfce4-panel channel not available; skipping panel size"
	fi

	ok "Display/Xfce appearance settings applied (best effort)"
}

step_power_backend() {
	if $SKIP_POWER; then
		log "Power step skipped (--skip-power)"
		return 0
	fi
	if [[ "$POWER_BACKEND" == "skip" ]]; then
		log "Power backend skipped (--power skip)"
		return 0
	fi

	case "$POWER_BACKEND" in
	ppd)
		log "Configuring power-profiles-daemon (PPD)..."
		if pkg_installed tlp || service_active tlp.service; then
			warn "TLP is installed/active. Not mixing TLP and PPD. Choose one backend; skipping PPD changes."
			warn "To use PPD: disable/mask TLP manually, then re-run with --power ppd."
			return 0
		fi
		if service_active tuned.service || service_active tuned; then
			warn "tuned is active; it may conflict with PPD. Not removing automatically."
			warn "Consider disabling tuned manually before using PPD, then re-run."
		fi
		run sudo dnf install -y power-profiles-daemon
		run sudo systemctl enable --now power-profiles-daemon.service
		ok "power-profiles-daemon enabled"
		;;
	tlp)
		log "Configuring TLP (explicit opt-in)..."
		if pkg_installed power-profiles-daemon || service_active power-profiles-daemon.service; then
			warn "power-profiles-daemon is installed/active. Not mixing PPD and TLP. Skipping TLP enable."
			warn "To use TLP: disable/mask power-profiles-daemon manually, then re-run with --power tlp."
			return 0
		fi
		if service_active tuned.service || service_active tuned; then
			warn "tuned is active; it may conflict with TLP. Not removing automatically. Skipping TLP enable."
			warn "Disable/mask tuned manually, then re-run with --power tlp."
			return 0
		fi
		run sudo dnf install -y tlp tlp-pd
		run sudo systemctl enable --now tlp.service
		if systemctl list-unit-files tlp-pd.service >/dev/null 2>&1; then
			run sudo systemctl enable --now tlp-pd.service
		else
			warn "tlp-pd.service not present; skipping"
		fi
		# Mask rfkill units as recommended by TLP docs when using TLP radio switching.
		run sudo systemctl mask systemd-rfkill.service systemd-rfkill.socket
		ok "TLP enabled (rfkill units masked)"
		;;
	esac
}

step_xfce_power() {
	if $SKIP_POWER; then
		log "Xfce power-manager settings skipped (--skip-power)"
		return 0
	fi
	if ! $XFCONF_OK; then
		warn "No xfconf-query; skipping Xfce power-manager settings"
		return 0
	fi
	if ! xfconf_has_channel xfce4-power-manager; then
		warn "xfce4-power-manager channel not available; skipping Xfce power settings"
		return 0
	fi

	log "Applying safe Xfce power-manager settings..."
	# Safe/common settings only. Do not guess lid-action numeric values across versions.
	xfconf_set_bool xfce4-power-manager /xfce4-power-manager/handle-brightness-keys true
	xfconf_set_bool xfce4-power-manager /xfce4-power-manager/lock-screen-suspend-hibernate true
	xfconf_set_bool xfce4-power-manager /xfce4-power-manager/general-notification true
	# show-tray-icon is historically bool; create as bool.
	xfconf_set_bool xfce4-power-manager /xfce4-power-manager/show-tray-icon true

	warn "Lid-close actions were not forced (values vary by Xfce version). Set them in Xfce Power Manager > System if needed."
	ok "Xfce power-manager settings applied (best effort)"
}

step_touchpad() {
	if $SKIP_TOUCHPAD; then
		log "Touchpad step skipped (--skip-touchpad)"
		return 0
	fi
	if ! $XFCONF_OK; then
		warn "No xfconf-query; skipping touchpad settings"
		return 0
	fi
	if ! xfconf_has_channel pointers; then
		warn "xfconf pointers channel not available; skipping touchpad settings"
		warn "Manual: Xfce Settings > Mouse and Touchpad > Touchpad"
		return 0
	fi

	local pointer_props=""
	pointer_props="$(xfconf-query -c pointers -l 2>/dev/null || true)"
	if [[ -z "$pointer_props" ]]; then
		warn "No pointer devices found via xfconf; skipping touchpad settings"
		return 0
	fi

	local device=""
	device="$(printf '%s\n' "$pointer_props" | grep -i 'touchpad' | head -n1 | sed 's#^/##; s#/Properties/.*##' || true)"
	if [[ -z "$device" ]]; then
		warn "No touchpad device detected in xfconf pointers; skipping"
		warn "Manual: Xfce Settings > Mouse and Touchpad > Touchpad"
		return 0
	fi

	log "Touchpad device: $device"

	# Only set properties that already exist or are common libinput properties.
	# Use best-effort; do not fail if a property is unsupported.
	local base="/${device}/Properties"
	local prop

	prop="${base}/libinput_Tapping_Enabled"
	if xfconf-query -c pointers -p "$prop" >/dev/null 2>&1; then
		run_soft xfconf-query -c pointers -p "$prop" -s 1
	else
		run_soft xfconf-query -c pointers -p "$prop" -n -t int -s 1
	fi

	prop="${base}/libinput_Tapping_Drag_Enabled"
	if xfconf-query -c pointers -p "$prop" >/dev/null 2>&1; then
		run_soft xfconf-query -c pointers -p "$prop" -s 1
	else
		log "Touchpad property not present (skipping): $prop"
	fi

	prop="${base}/libinput_Natural_Scrolling_Enabled"
	if xfconf-query -c pointers -p "$prop" >/dev/null 2>&1; then
		run_soft xfconf-query -c pointers -p "$prop" -s 0
	fi

	prop="${base}/libinput_Disable_While_Typing_Enabled"
	if xfconf-query -c pointers -p "$prop" >/dev/null 2>&1; then
		run_soft xfconf-query -c pointers -p "$prop" -s 1
	fi

	prop="${base}/libinput_Accel_Profile_Enabled"
	if xfconf-query -c pointers -p "$prop" >/dev/null 2>&1; then
		# Leave as-is if present; profiles are device-specific arrays.
		log "Touchpad accel profile present; leaving unchanged"
	fi

	ok "Touchpad settings applied (best effort)"
	warn "If values do not stick, adjust in Xfce Settings > Mouse and Touchpad."
}

step_polish() {
	if $SKIP_POLISH; then
		log "Polish step skipped (--skip-polish)"
		return 0
	fi

	if $XFCONF_OK && xfconf_has_channel xfwm4; then
		log "Ensuring Xfwm compositing is enabled..."
		xfconf_set_bool xfwm4 /general/use_compositing true
		ok "Xfwm compositing setting applied (best effort)"
	else
		warn "xfwm4/xfconf not available; skipping compositing setting"
	fi

	if $GESTURES; then
		log "Installing touchegg (opt-in gestures)..."
		run sudo dnf install -y touchegg
		run sudo systemctl enable --now touchegg.service
		ok "touchegg installed/enabled"
		warn "Configure gestures in Touché (GUI) or /etc/touchegg/touchegg.conf."
	else
		log "Gestures not requested (use --gestures to install/enable touchegg)"
	fi
}

step_summary() {
	echo ""
	ok "Xfce laptop setup complete (or dry-run)."
	echo "  Profile requested: $PROFILE"
	echo "  Profile applied:   ${EFFECTIVE_PROFILE:-skipped}"
	echo "  DPI:               ${EFFECTIVE_DPI:-unchanged}"
	echo "  Window scaling:    ${EFFECTIVE_SCALING:-unchanged}"
	echo "  Power backend:     $POWER_BACKEND (skip-power=$SKIP_POWER)"
	echo "  Gestures:          $GESTURES"
	echo "  Display detected:  ${DETECTED_DISPLAY:-unknown} ${DETECTED_RES:-} ${DETECTED_MM:-}"
	echo ""
	echo "Notes:"
	echo "  - Xfce user settings apply to the current user session."
	echo "  - If fonts/panel look off, log out and back in."
	echo "  - No panel layout/plugins were rewritten."
}

# 5. Main
main() {
	parse_args "$@"
	if $DRY_RUN; then
		warn "Dry-run mode: commands will be printed, not executed"
	fi

	# Determine if we need confirmation/sudo before doing system changes.
	if needs_sudo; then
		warn "This may install/enable system packages or services (power/gestures)."
		confirm
		require_sudo
	fi

	step_detect_display
	step_display_profile
	step_power_backend
	step_xfce_power
	step_touchpad
	step_polish
	step_summary
}

main "$@"
