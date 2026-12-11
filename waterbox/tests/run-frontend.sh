#!/bin/bash
# The frontend half of the gate: load the Genesis Plus GX package in Chimera
# (its window, run headless: no display), boot a homebrew cartridge for a
# fixed number of frames with nothing pressed, and require the whole 68K RAM
# domain to be byte-identical to the native reference. Then prove a
# machine-shaping setting arrives (forceVDP=pal builds a different machine
# that still matches ITS native reference), and that the package's keybinds
# are the machine's when nobody changed them.
#
# Usage: ./run-frontend.sh [--chimera-root <path>] [--frames N]
set -u

here="$(cd "$(dirname "$0")" && pwd)"
wb="$(cd "$here/.." && pwd)"
root="$(cd "$wb/.." && pwd)"
frames=300
chimera_root=""
while [ $# -gt 0 ]; do
	case "$1" in
		--chimera-root) chimera_root="$2"; shift ;;
		--frames) frames="$2"; shift ;;
		-*) echo "unknown option: $1" >&2; exit 2 ;;
		*) break ;;
	esac
	shift
done

if [ -z "$chimera_root" ]; then
	for candidate in "$root/../chimera" "$HOME/chimera"; do
		[ -d "$candidate" ] && { chimera_root="$candidate"; break; }
	done
fi
[ -n "$chimera_root" ] && [ -d "$chimera_root" ] || {
	echo "chimera checkout not found; pass --chimera-root <path>" >&2; exit 1; }
chimera_root="$(cd "$chimera_root" && pwd)"

chimera_exe="$chimera_root/build/meson-linux/source/ui/chimera"
package="$chimera_root/build/Cores/gpgx.chimeraCore"
rn="$root/build/meson-native/run-native"
rom="$root/tests/roms/Dino-Runner.bin"
[ -x "$chimera_exe" ] || { echo "Chimera not built: $chimera_exe" >&2; exit 1; }
[ -f "$package" ] || { echo "package not installed: $package (run ../build-package.sh)" >&2; exit 1; }
[ -x "$rn" ] || { echo "native reference not built" >&2; exit 1; }

work="$here/work"
mkdir -p "$work"

# Chimera's window, run headless: the cores installed in the checkout, its
# settings, cache and recovery files the run's own, and nothing carried over
# from a Chimera installed on this machine
export ALSOFT_DRIVERS=null CHIMERA_CORES_DIR="$chimera_root/build/Cores" CHIMERA_QT_CACHE="$work/qt-cache" CHIMERA_QT_RECOVERY="$work/qt-recovery" \
	CHIMERA_QT_HASHES="$work/qt-file-hashes.txt" CHIMERA_QT_CHIMERA_SETTINGS="$work/no-chimera-config.ini"

ok=0
failed=0
report() { printf "%-28s %-9s %s\n" "$1" "$2" "$3"; case "$2" in PASS) ok=$((ok+1)) ;; *) failed=$((failed+1)) ;; esac; }
printf "%-28s %-9s %s\n" "Check" "Result" "Detail"
printf "%-28s %-9s %s\n" "-----" "------" "------"

run_frontend() {
	local tag="$1" cfg="$2" nframes="$3" shot="${4:-}" pkg="${5:-$package}" therom="${6:-$rom}"
	local job="$work/job.$tag.txt"
	{
		echo "frames=$nframes"
		echo "out=$work/$tag.ram.bin"
		echo "meta=$work/$tag.meta.txt"
		echo "shot=$shot"
	} > "$job"
	rm -f "$work/$tag.ram.bin" "$work/$tag.meta.txt"
	[ -n "$shot" ] && rm -f "$shot"
	local project
	project="$(game_project "$tag" "$cfg" "$pkg" "$therom")" || { echo "no project made (see tests/work/project.$tag/make.log)" > "$work/$tag.log"; return 1; }
	( cd "$chimera_root" && MINIHAWK_JOB="$job" timeout -s KILL 900 "$chimera_exe" --headless \
		"--config=$cfg" "--core=$pkg" \
		"--lua=$here/frontend-ram.lua" "--project=$project" ) > "$work/$tag.log" 2>&1
	[ -f "$work/$tag.meta.txt" ] && grep -q "^status=OK" "$work/$tag.meta.txt"
}

# a native reference run: same rom, same idle schedule, settings JSON in $2
native_ram() {
	local tag="$1" settings="$2"
	local wd="$work/native.$tag"
	rm -rf "$wd"
	mkdir -p "$wd"
	cp "$rom" "$wd/"
	printf '{"cart":["%s"]}' "$(basename "$rom")" > "$wd/slots"
	[ -n "$settings" ] && printf '%s' "$settings" > "$wd/settings"
	"$rn" "$wd" --frames "$frames" --dump-domain "68K RAM" "$work/native.$tag.ram.bin" \
		> "$work/native.$tag.txt" 2>&1
}

# A game runs only in a project (Chimera, 2026-10-26): each run opens one made
# of its game with chimera-run --new-project, holding the settings
# settings_config was given for the config it runs with.
declare -A settings_of
settings_config() { python3 "$here/settings-config.py" "$1" "$2"; settings_of["$1"]="$2"; }
crun="$chimera_root/build/dll/chimera-run"
game_project() { # tag, config, package, game: prints the project's path
	local dir="$work/project.$1" settings="${settings_of[$2]:-}"
	local pkg="$3" game="$4"
	local fw=()
	rm -rf "$dir" && mkdir -p "$dir" && cp "$game" "$dir/"
	"$crun" --new-project "$dir/$1.chimeraProject" "$pkg" "$dir/$(basename "$game")" \
		--settings "${settings:-"{}"}" "${fw[@]}" > "$dir/make.log" 2>&1 && echo "$dir/$1.chimeraProject"
}

# The bindings the machine has, written by dump-controls.lua (the window keeps
# only the keys a person changed; fresh settings have none, so these are the
# package's).
run_controls() {
	local tag="$1" cfg="$2" pkg="${3:-$package}" therom="${4:-$rom}"
	local job="$work/job.$tag.txt" project
	printf 'out=%s/%s.controls.json\nmeta=%s/%s.meta.txt\n' "$work" "$tag" "$work" "$tag" > "$job"
	rm -f "$work/$tag.controls.json" "$work/$tag.meta.txt"
	project="$(game_project "$tag" "$cfg" "$pkg" "$therom")" || { echo "no project made (see tests/work/project.$tag/make.log)" > "$work/$tag.log"; return 1; }
	( cd "$chimera_root" && MINIHAWK_JOB="$job" timeout -s KILL 900 "$chimera_exe" --headless \
		"--config=$cfg" "--core=$pkg" \
		"--lua=$here/dump-controls.lua" "--project=$project" ) > "$work/$tag.log" 2>&1
	[ -f "$work/$tag.meta.txt" ] && grep -q "^status=OK" "$work/$tag.meta.txt"
}

# --- the machine the frontend builds must be the one the gate signed off on ---
settings_config "$work/settings.base.json" '{}'
if ! native_ram "base" ""; then
	report "cart:frontend" FAIL "native runner error (see tests/work/native.base.txt)"
elif ! run_frontend "base" "$work/settings.base.json" "$frames" "$work/base.png"; then
	report "cart:frontend" FAIL "no OK meta (see tests/work/base.log)"
elif cmp -s "$work/native.base.ram.bin" "$work/base.ram.bin"; then
	report "cart:frontend" PASS "$frames frames, 68K RAM identical to the native reference"
else
	report "cart:frontend" FAIL "68K RAM differs from the native reference"
fi

# --- a machine-shaping setting must reach the guest through the frontend ---
settings_config "$work/settings.pal.json" '{"forceVDP": "pal"}'
if ! native_ram "pal" '{"forceVDP":"pal"}'; then
	report "settings:forceVDP" FAIL "native runner error (see tests/work/native.pal.txt)"
elif ! run_frontend "pal" "$work/settings.pal.json" "$frames"; then
	report "settings:forceVDP" FAIL "run did not report OK (see tests/work/pal.log)"
elif ! cmp -s "$work/native.pal.ram.bin" "$work/pal.ram.bin"; then
	report "settings:forceVDP" FAIL "PAL 68K RAM differs from its native reference"
elif cmp -s "$work/base.ram.bin" "$work/pal.ram.bin"; then
	report "settings:forceVDP" FAIL "forceVDP=pal built the same machine as the default"
else
	report "settings:forceVDP" PASS "forceVDP=pal arrived and matches its own native reference"
fi

# --- the bindings the package ships are the machine's when nobody changed them ---
if run_controls "keys" "$work/settings.keys.json"; then
	if python3 "$here/check-keybinds.py" "$work/keys.controls.json" \
		"$wb/default_keybinds.json" "Genesis Controller" > "$work/keys.txt" 2>&1; then
		report "keybinds" PASS "$(cat "$work/keys.txt")"
	else
		report "keybinds" FAIL "$(head -1 "$work/keys.txt")"
	fi
else
	report "keybinds" FAIL "run did not report OK (see tests/work/keys.log)"
fi

# --- the 8-bit machines, from the SAME package. One core.wbx is four machines;
# opening a .sms with it must be a Master System, with ITS controller (two
# buttons and Pause, no X/Y/Z) and its own RAM matching native.
smspkg="$chimera_root/build/Cores/gpgx.chimeraCore"
smsrom="$root/tests/roms/mai_nurse_v1.00.sms"
if [ ! -f "$smspkg" ]; then
	report "sms:frontend" SKIP "gpgx.zip not installed"
else
	python3 "$here/settings-config.py" "$work/settings.sms.json" '{}'
	wd="$work/native.sms"
	rm -rf "$wd"; mkdir -p "$wd"
	cp "$smsrom" "$wd/"
	printf '{"cart":["%s"]}' "$(basename "$smsrom")" > "$wd/slots"
	"$rn" "$wd" --sys sms --wire 8bit --frames "$frames" \
		--dump-domain "Main RAM" "$work/native.sms.ram.bin" > "$work/native.sms.txt" 2>&1
	if ! run_frontend "sms" "$work/settings.sms.json" "$frames" "" "$smspkg" "$smsrom"; then
		report "sms:frontend" FAIL "no OK meta (see tests/work/sms.log)"
	elif ! grep -q "^status=OK" "$work/sms.meta.txt"; then
		report "sms:frontend" FAIL "the run did not report OK"
	elif cmp -s "$work/native.sms.ram.bin" "$work/sms.ram.bin"; then
		report "sms:frontend" PASS "a .sms project opened as an SMS machine, RAM identical to native"
	else
		report "sms:frontend" FAIL "SMS Main RAM differs from the native reference"
	fi

		if run_controls "smskeys" "$work/settings.smskeys.json" "$smspkg" "$smsrom"; then
		if python3 "$here/check-keybinds.py" "$work/smskeys.controls.json" \
			"$wb/default_keybinds.json" "SMS Controller" > "$work/smskeys.txt" 2>&1; then
			report "sms:keybinds" PASS "$(cat "$work/smskeys.txt")"
		else
			report "sms:keybinds" FAIL "$(head -1 "$work/smskeys.txt")"
		fi
	else
		report "sms:keybinds" FAIL "run did not report OK (see tests/work/smskeys.log)"
	fi
fi

# --- a Turbo seek runs frames without drawing them and stores states on the
# way: each must be the same bytes as a state stored after the same frames
# drawn (the picture handed out and the drawing switch are in no state) ---
tdir="$work/turbo"
rm -rf "$tdir" && mkdir -p "$tdir" && cp "$rom" "$tdir/"
tgame="$tdir/$(basename "$rom")"
"$crun" --new-project "$tdir/none.chimeraProject" "$package" "$tgame" > "$tdir/make.log" 2>&1 &&
	"$crun" --project "$tdir/none.chimeraProject" "$package" --files "$tdir" --frames 300 --record "$tdir/idle.txt" >> "$tdir/make.log" 2>&1 &&
	"$crun" --new-project "$tdir/idle.chimeraProject" "$package" "$tgame" "$tdir/idle.txt" >> "$tdir/make.log" 2>&1
"$crun" --project "$tdir/idle.chimeraProject" "$package" --files "$tdir" --check-turbo-states 100,200,300 > "$tdir/check.log" 2>&1
if [ $? -eq 0 ] && [ "$(grep -c ': the same' "$tdir/check.log")" = 3 ]; then
	report "engine:turbo-states" PASS "states at frames 100, 200 and 300 are the same bytes drawn or not"
else
	report "engine:turbo-states" FAIL "$(sed -n 's/^turbo-states   0x[0-9a-f]*, //p' "$tdir/check.log" | awk '!seen[$0]++' | head -2 | paste -sd';' -) (see tests/work/turbo/check.log)"
fi

echo
echo "$ok ok, $failed failed"
[ "$failed" -eq 0 ]
