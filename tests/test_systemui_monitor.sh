#!/system/bin/sh
# Offline unit tests for systemui_monitor() and select_primary_pid() (Issue #10)
set -e

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

awk '
/^(pid_in_list|select_primary_pid|systemui_monitor)\(\)/ { p=1 }
p { print }
/^}/ && p && fn=="systemui_monitor" { p=0 }
/^systemui_monitor\(\)/ { fn="systemui_monitor" }
' "$REPO_DIR/service.sh" > "$TMP_DIR/funcs.sh"

run_case() {
	name="$1"
	expect="$2"
	proc_root="$3"
	shift 3
	echo 0 > "$TMP_DIR/idx"
	/system/bin/sh -c '
		PACKAGE=com.android.systemui
		PROC_ROOT="'"$proc_root"'"
		lock_file="'"$TMP_DIR"'/test.lock"
		RECOVERY=0
		T=0
		log_event() { :; }
		touch() { :; }
		rm() { :; }
		disable_magisk_modules() { RECOVERY=1; }
		reboot() { RECOVERY=1; }
		sleep() { T=$((T + $1)); }
		date() { echo "$T"; }
		pidof() {
			idx=$(cat "'"$TMP_DIR"'/idx")
			idx=$((idx + 1))
			echo "$idx" > "'"$TMP_DIR"'/idx"
			eval "echo \"\${S_$idx:-}\""
		}
		'"$(i=1; for s in "$@"; do echo "S_$i='$s'"; i=$((i+1)); done)"'
		. "'"$TMP_DIR"'/funcs.sh"
		systemui_monitor
		if [ "$RECOVERY" -ne '"$expect"' ]; then
			echo "FAIL '"$name"': got RECOVERY=$RECOVERY expected '"$expect"'"
			exit 1
		fi
		echo "PASS '"$name"' (RECOVERY=$RECOVERY)"
	'
}

# Mock /proc with user-0 (10411) and clone-user (1010411) PIDs
mkdir -p "$TMP_DIR/proc/5082" "$TMP_DIR/proc/23643"
printf 'Uid:\t10411\t10411\t10411\t10411\n' > "$TMP_DIR/proc/5082/status"
printf 'Uid:\t1010411\t1010411\t1010411\t1010411\n' > "$TMP_DIR/proc/23643/status"

run_case "stable" 0 "$TMP_DIR/proc_none" "5082" "5082" "5082" "5082"
run_case "clone_added_removed" 0 "$TMP_DIR/proc" "5082" "23643 5082" "5082" "5082"
run_case "reordered_pids" 0 "$TMP_DIR/proc_none" "23643 5082" "5082 23643" "23643"
run_case "transient_empty" 0 "$TMP_DIR/proc" "5082" "" "5082" "5082"
run_case "clone_only_ignored" 0 "$TMP_DIR/proc" "23643" "23643 5082" "5082" "23643"
run_case "two_replacements" 0 "$TMP_DIR/proc_none" "5082" "6000" "7000" "7000"
run_case "three_replacements" 1 "$TMP_DIR/proc_none" "5082" "6000" "7000" "8000"
