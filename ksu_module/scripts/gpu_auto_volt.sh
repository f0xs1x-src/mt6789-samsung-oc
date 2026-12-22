#!/system/bin/sh
# Derive a GPU voltage for a target clock on MT6789 (Helio G99).
#
# The vendor gpufreq driver keeps a per-chip AVS-adjusted signed OPP table
# and copies its working range from that table. Read the runtime signed table
# directly and ignore row 0, because a live GPU OC overwrites row 0. The two
# highest remaining rows are extrapolated to the 1.1 GHz anchor:
#
#   base_1.1GHz = chip AVS voltage at 1.1 GHz
#   V(target)   = base_1.1GHz + step per 100 MHz above 1.1 GHz
#
# The step is 5000 raw (50 mV) per 100 MHz, or the chip's own measured slope
# from its signed table if that is steeper, capped at 75 mV per 100 MHz. The
# exact target kHz is used, then the result is rounded up to the 625 raw
# PMIC step; custom frequencies are not snapped to 100 MHz buckets.
#
# Fallback when the runtime signed table is unavailable: use the captured
# stock working table (or anchor) against the vendor worst-case signed
# anchors 1003000 kHz -> 85625 raw and 1100000 kHz -> 90000 raw.
#
# GPU_VOLT_OFFSET_RAW in config/config.prop is a manual trim, clamped to
# -2500..+6250 and rounded to 625 raw.
#
# Above ~1.45 GHz the linear model reaches the vendor driver's hard 100000
# raw (1.0 V) ceiling. Clocks up to 1650000 kHz run at that limit; anything
# beyond that is refused.
#
# Usage: gpu_auto_volt.sh <target_khz> [explain]
# Prints the raw voltage on success, or "ERR: ..." and exits 1.

# This script lives in scripts/; the module root is one level up.
case "$0" in */*) _here=${0%/*} ;; *) _here=. ;; esac
MODDIR="$(cd "$_here/.." 2>/dev/null && pwd)"
STATE="$MODDIR/state"
mkdir -p "$STATE" 2>/dev/null
ANCHOR="$STATE/gpu_stock_anchor"
TABLE="$STATE/gpu_stock_table"
ANCHOR_OLD="$MODDIR/gpu_stock_anchor"
TABLE_OLD="$MODDIR/gpu_stock_table"
CONF="$MODDIR/config/config.prop"
PARAMS=/sys/module/overclock_mt6789/parameters

# Vendor signed-table fallback anchors from mtk_gpufreq_mt6789.ko.
REF_FREQ=1003000
REF_SIGNED_VOLT=85625
ANCHOR_1100_VOLT=90000
BASE_KHZ=1100000

STEP_VOLT=5000
MIN_VOLT=80000
MAX_VOLT=100000
MAX_CLAMP_KHZ=1650000
MAX_CHIP_STEP=5625
OFFSET_MIN=-2500
OFFSET_MAX=6250

# ceil(a * b / c) without overflowing 32-bit shell arithmetic.
muldiv_ceil() {
    _ma=$1
    _mb=$2
    _mc=$3
    _mq=$((_ma / _mc))
    _mr=$((_ma % _mc))
    echo $(( _mq * _mb + (_mr * _mb + _mc - 1) / _mc ))
}

# Print raw voltage units as millivolts with two decimals.
fmt_mv() {
    _r=$1
    _sign=""
    case "$_r" in
        -*) _sign=-; _r=${_r#-} ;;
    esac
    echo "$_sign$((_r / 100)).$(printf '%02d' $((_r % 100)))"
}

# Print "freq volt" for every row of a GPU OPP dump. Understands both the
# gpufreqv2 proc format ("freq: N, volt: N") and this module's own dump
# ("[ i] N KHz  N mV*100 vsram=...").
parse_opp() {
    sed -n \
        -e 's/.*freq: *\([0-9][0-9]*\).*volt: *\([0-9][0-9]*\).*/\1 \2/p' \
        -e 's/^\[[^]]*\][^0-9]*\([0-9][0-9]*\) KHz[^0-9]*\([0-9][0-9]*\) mV\*100.*/\1 \2/p'
}

# Print "index freq volt" so callers can ignore overwritten row 0.
parse_signed() {
    sed -n \
        -e 's/^\[ *\([0-9][0-9]*\)[* ]*\].*freq: *\([0-9][0-9]*\).*volt: *\([0-9][0-9]*\).*/\1 \2 \3/p' \
        -e 's/^\[ *\([0-9][0-9]*\)\][^0-9]*\([0-9][0-9]*\) KHz[^0-9]*\([0-9][0-9]*\) mV\*100.*/\1 \2 \3/p'
}

# Keep one stock working-table copy for diagnostics and as a fallback. Only
# captured while the working table still starts at the stock 1003000 kHz OPP.
capture_stock() {
    [ -f "$ANCHOR" ] && return 0
    live="$(parse_opp < /proc/gpufreqv2/gpu_working_opp_table 2>/dev/null)"
    [ -n "$live" ] || return 0
    first="$(echo "$live" | head -n 1)"
    f="${first%% *}"
    v="${first#* }"
    [ "$f" = "$REF_FREQ" ] || return 0
    case "$v" in ''|*[!0-9]*) return 0 ;; esac
    [ "$v" -gt 0 ] && [ "$v" -le "$REF_SIGNED_VOLT" ] || return 0
    printf '%s %s\n' "$f" "$v" > "$ANCHOR.tmp" || return 0
    mv -f "$ANCHOR.tmp" "$ANCHOR" 2>/dev/null
    printf '%s\n' "$live" > "$TABLE.tmp" || return 0
    mv -f "$TABLE.tmp" "$TABLE" 2>/dev/null
}

target="${1:-}"
case "$target" in
    ''|*[!0-9]*)
        echo "ERR: target kHz required"
        exit 1
        ;;
esac
if [ "$target" -lt 1000000 ] || [ "$target" -gt 1650000 ]; then
    echo "ERR: target $target outside configured safe range [1000000, 1650000]"
    exit 1
fi

capture_stock

base=0
base_src=""
f1=0; v1=0; f2=0; v2=0

for src in /proc/gpufreqv2/gpu_signed_opp_table "$PARAMS/gpu_signed_opp_table"; do
    [ -r "$src" ] || continue
    rows="$(parse_signed < "$src" 2>/dev/null)"
    [ -n "$rows" ] || continue
    f1=0; v1=0; f2=0; v2=0
    while read -r idx f v; do
        [ -n "$idx" ] || continue
        [ "$idx" -gt 0 ] || continue
        [ "$f" -gt 0 ] && [ "$v" -gt 0 ] || continue
        [ "$f" -le "$BASE_KHZ" ] || continue
        if [ "$f" -gt "$f1" ]; then
            f2="$f1"; v2="$v1"
            f1="$f"; v1="$v"
        elif [ "$f" -gt "$f2" ]; then
            f2="$f"; v2="$v"
        fi
    done <<EOF
$rows
EOF
    if [ "$f1" -gt 0 ] && [ "$f2" -gt 0 ] && [ "$f1" -gt "$f2" ] && [ "$v1" -ge "$v2" ]; then
        if [ "$f1" -eq "$BASE_KHZ" ]; then
            cand="$v1"
        else
            extra="$(muldiv_ceil $((BASE_KHZ - f1)) $((v1 - v2)) $((f1 - f2)))"
            cand=$((v1 + extra))
        fi
        if [ "$cand" -ge 50000 ] && [ "$cand" -le "$ANCHOR_1100_VOLT" ]; then
            base="$cand"
            base_src="signed"
            break
        fi
    fi
done

if [ "$base" -eq 0 ]; then
    av=0
    for t in "$TABLE" "$TABLE_OLD"; do
        [ -r "$t" ] || continue
        av=0; f1=0; v1=0; f2=0; v2=0
        while read -r tf tv _rest; do
            case "${tf}${tv}" in ''|*[!0-9]*) continue ;; esac
            [ "$tf" -gt 0 ] && [ "$tv" -gt 0 ] || continue
            if [ "$tf" = "$REF_FREQ" ]; then
                av="$tv"
            fi
            if [ "$tf" -gt "$f1" ]; then
                f2="$f1"; v2="$v1"
                f1="$tf"; v1="$tv"
            elif [ "$tf" -gt "$f2" ]; then
                f2="$tf"; v2="$tv"
            fi
        done < "$t"
        if [ "$av" -gt 0 ] && [ "$av" -le "$REF_SIGNED_VOLT" ]; then
            base=$((ANCHOR_1100_VOLT - (REF_SIGNED_VOLT - av)))
            base_src="snapshot"
            break
        fi
    done
    if [ "$base" -eq 0 ]; then
        for a in "$ANCHOR" "$ANCHOR_OLD"; do
            [ -r "$a" ] || continue
            read -r af av < "$a" 2>/dev/null
            case "${af}${av}" in ''|*[!0-9]*) continue ;; esac
            if [ "$af" = "$REF_FREQ" ] && [ "$av" -gt 0 ] && [ "$av" -le "$REF_SIGNED_VOLT" ]; then
                base=$((ANCHOR_1100_VOLT - (REF_SIGNED_VOLT - av)))
                base_src="anchor"
                break
            fi
        done
    fi
fi

if [ "$base" -le 0 ]; then
    echo "ERR: no per-chip GPU voltage source; apply once at stock or set GPU_VOLT_AUTO=0"
    exit 1
fi

chip_step="$STEP_VOLT"
if [ "$f1" -gt "$f2" ] && [ "$v1" -gt "$v2" ] && [ "$f2" -gt 0 ]; then
    meas="$(muldiv_ceil 100000 $((v1 - v2)) $((f1 - f2)))"
    [ "$meas" -gt "$chip_step" ] && chip_step="$meas"
    [ "$chip_step" -gt "$MAX_CHIP_STEP" ] && chip_step="$MAX_CHIP_STEP"
fi

if [ "$target" -le "$BASE_KHZ" ]; then
    out="$base"
else
    extra="$(muldiv_ceil $((target - BASE_KHZ)) "$chip_step" 100000)"
    out=$((base + extra))
fi

offset=0
if [ -r "$CONF" ]; then
    o="$(sed -n 's/^GPU_VOLT_OFFSET_RAW=//p' "$CONF" 2>/dev/null | head -n 1)"
    case "$o" in
        ''|-|*[!0-9-]*|*?-*) ;;
        *) offset="$o" ;;
    esac
fi
[ "$offset" -lt "$OFFSET_MIN" ] && offset="$OFFSET_MIN"
[ "$offset" -gt "$OFFSET_MAX" ] && offset="$OFFSET_MAX"
out=$((out + offset))
out=$(( (out + 624) / 625 * 625 ))

if [ "$out" -lt "$MIN_VOLT" ]; then
    out="$MIN_VOLT"
fi

if [ "$out" -gt "$MAX_VOLT" ]; then
    if [ "$target" -le "$MAX_CLAMP_KHZ" ]; then
        out="$MAX_VOLT"
    else
        echo "ERR: $target kHz needs $out raw (> $MAX_VOLT cap)"
        exit 1
    fi
fi

avs_margin=$((ANCHOR_1100_VOLT - base))
if [ "${2:-}" = "explain" ]; then
    echo "explain: avs_margin=$avs_margin base_1.1GHz=$base step_per_100MHz=$chip_step offset=$offset source=$base_src avs_margin_mv=$(fmt_mv $avs_margin) base_1.1GHz_mv=$(fmt_mv $base) step_per_100MHz_mv=$(fmt_mv $chip_step) offset_mv=$(fmt_mv $offset)" >&2
fi

echo "$out"
