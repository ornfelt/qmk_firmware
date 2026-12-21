#!/usr/bin/env bash
# Logs every press / release of one key on the Keychron K8 Pro (USB or Bluetooth) with timings, to find out
# why space sometimes types twice. Run it in the background while typing normally; when you see a double
# space, note the time and look at the log around it. Flagged lines (also printed here) mark:
#   - a press soon after a release: switch chatter (< ~15 ms) or the spacebar bouncing (~20-60 ms)
#   - a hold long enough for X's autorepeat to add a second character
# Needs evtest and read access to /dev/input (the input group). Ctrl+C stops it and prints a summary.
#
# Usage examples:
#   ./space_log.sh                          # log space to ~/space_log.txt
#   ./space_log.sh /tmp/space.txt           # log to another file (positional)
#   ./space_log.sh -o /tmp/space.txt        # same, named
#   ./space_log.sh -k key_enter             # watch another key (case insensitive)
#   ./space_log.sh -g 80 -l 500             # flag presses < 80 ms after a release and holds >= 500 ms
#   ./space_log.sh -d                       # print the equivalent bash command instead of running it

set -euo pipefail

C_RESET=$'\e[0m'; C_CYAN=$'\e[36m'; C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'; C_RED=$'\e[31m'
info() { printf '%s%s%s\n' "$C_CYAN" "$*" "$C_RESET"; }
ok()   { printf '%s%s%s\n' "$C_GREEN" "$*" "$C_RESET"; }
warn() { printf '%s%s%s\n' "$C_YELLOW" "$*" "$C_RESET"; }
err()  { printf '%s%s%s\n' "$C_RED" "$*" "$C_RESET" >&2; }

DEFAULT_LOG="$HOME/space_log.txt"
DEFAULT_KEY="KEY_SPACE"
DEFAULT_GAP_MS=60          # a deliberate second press is rarely this close to the release
FALLBACK_REPEAT_MS=660     # X's default autorepeat delay, used when xset can't be asked
DEVICE_NAME_RE='K8 Pro'    # USB: "Keychron Keychron K8 Pro[ Keyboard]", Bluetooth: "Keychron K8 Pro"
FLAG_MARK='<--'

usage() { sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; }

log_file="$DEFAULT_LOG"; key="$DEFAULT_KEY"; gap_ms="$DEFAULT_GAP_MS"; long_ms=""; debug=0
while (($#)); do
    case "${1,,}" in
        -o|--out)   log_file="$2"; shift 2 ;;
        -k|--key)   key="${2^^}"; shift 2 ;;
        -g|--gap)   gap_ms="$2"; shift 2 ;;
        -l|--long)  long_ms="$2"; shift 2 ;;
        -d|--debug) debug=1; shift ;;
        -h|--help)  usage; exit 0 ;;
        -*)         err "Unknown option: $1"; usage; exit 1 ;;
        *)          log_file="$1"; shift ;;
    esac
done
[[ "$key" == KEY_* ]] || key="KEY_$key"

if [[ -z "$long_ms" ]]; then
    long_ms=$(DISPLAY="${DISPLAY:-:0}" xset q 2>/dev/null | awk '/auto repeat delay/{print $4}') || true
    long_ms="${long_ms:-$FALLBACK_REPEAT_MS}"
fi

# Keyboard interfaces of the K8 Pro (kbd + leds handlers; skips the System / Consumer Control devices).
mapfile -t devices < <(awk -v re="$DEVICE_NAME_RE" '
    /^N: Name=/ { name = $0 }
    /^H: Handlers=/ && name ~ re && / kbd / && / leds / { match($0, /event[0-9]+/); print "/dev/input/" substr($0, RSTART, RLENGTH) }
' /proc/bus/input/devices)
if ((${#devices[@]} == 0)); then
    err "No Keychron K8 Pro keyboard device found in /proc/bus/input/devices (is it connected?)"
    exit 1
fi

# One line per press / release; flagged lines end with FLAG_MARK and also go to stderr (the terminal).
read -r -d '' AWK_PROG <<'EOF' || true
$0 ~ /^Event: time/ && index($0, "(" key ")") {
    t = $3 + 0; v = $NF + 0
    if (v == 2) next   # kernel autorepeat while held: covered by the hold time
    split($3, ts, "[.,]")   # "1766300000.100000," -> seconds, microseconds
    stamp = strftime("%F %T", ts[1]) "." substr(ts[2], 1, 3)
    if (v == 1) {
        line = stamp "  press"
        if (rel) {
            g = (t - rel) * 1000
            line = line sprintf("  %7.1f ms after release", g)
            if (g < gap) line = line "  " mark " press soon after release (chatter / bounce?)"
        }
        down = t
    } else {
        h = (t - down) * 1000
        line = stamp sprintf("  release  held %7.1f ms", h)
        if (down && h >= long) line = line "  " mark " long hold: X autorepeat adds a character after " long " ms"
        rel = t
    }
    print line; fflush()
    if (index(line, mark)) { print line > "/dev/stderr"; fflush("/dev/stderr") }
}
EOF

evtest_part=""
for d in "${devices[@]}"; do evtest_part+="stdbuf -oL evtest $d & "; done
cmd="{ ${evtest_part}wait; } 2>/dev/null | gawk -v key='$key' -v gap='$gap_ms' -v long='$long_ms' -v mark='$FLAG_MARK' '<awk program in $0>' >> '$log_file'"

if ((debug)); then
    printf '%s\n' "$cmd"
    exit 0
fi

info "Watching $key on: ${devices[*]}"
info "Log: $log_file   (flags: press < $gap_ms ms after release, hold >= $long_ms ms)"
ok   "Type normally; flagged events show up here. Ctrl+C to stop."
printf '# started %s, devices %s\n' "$(date '+%F %T')" "${devices[*]}" >> "$log_file"

summary() {
    local presses flagged
    presses=$(grep -c '  press' "$log_file" || true)
    flagged=$(grep -c -- "$FLAG_MARK" "$log_file" || true)
    echo
    info "Log $log_file now holds $presses presses in total, $flagged flagged."
    ((flagged == 0)) && ok "Nothing flagged so far." || warn "Flagged lines: grep -- '$FLAG_MARK' $log_file"
}
trap summary EXIT

{ for d in "${devices[@]}"; do stdbuf -oL evtest "$d" & done; wait; } 2>/dev/null \
    | gawk -v key="$key" -v gap="$gap_ms" -v long="$long_ms" -v mark="$FLAG_MARK" "$AWK_PROG" \
           2> >(while IFS= read -r l; do warn "$l"; done) >> "$log_file" || true
