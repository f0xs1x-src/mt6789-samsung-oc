#!/system/bin/sh
# Derive a GPU voltage for a target clock on MT6789 (Helio G99).
#
# The vendor-signed table in mtk_gpufreq_mt6789.ko is worst-case silicon:
#   1003000 kHz -> 85625 raw
#   1100000 kHz -> 90000 raw
# The runtime working table of a given chip is AVS-trimmed (1003000 -> 76250
# on the test unit). The gap between the signed value and the runtime value is
# that chip's silicon margin, so:
#
#   base_1.1GHz = 90000 - margin
#   V(target)   = base_1.1GHz + step per 100 MHz above 1.1 GHz
#
# The slope is 5000 raw (50 mV) per 100 MHz, a little above the vendor table's
# own slope (~44.6 mV). It is applied proportionally to the exact target kHz,
# then rounded UP to the 625 raw PMIC step; custom frequencies are not snapped
# to 100 MHz buckets.
#
# More chip data, when it can be read:
#   * margin: measured on the top 3 stock OPPs against the signed table; the
#     smallest margin wins, so one lucky OPP cannot under-volt the result.
#   * slope: if the chip's own working table rises faster than 50 mV per
#     100 MHz between its top two OPPs, that slope is used (capped at 75 mV).
#   * GPU_VOLT_OFFSET_RAW in config/config.prop is a manual trim, clamped to
#     -2500..+6250 and rounded to 625 raw.
# Without the extra data it falls back to the two fixed anchors above.
#
# Above ~1.45 GHz the linear model passes the vendor driver's hard 100000 raw
# (1.0 V) limit. Clocks up to 1650000 kHz run at that limit; they were stable
# on the test unit but depend on the chip tolerating 1.0 V. Anything beyond
# that is refused.
#
# The stock anchor is captured once, while the working table is still stock,
# and stored in state/ (gpu_stock_anchor, gpu_stock_table). If no
# anchor exists the helper refuses to guess and the caller falls back to the
# voltage set in config.prop.
#
# Usage: gpu_auto_volt.sh <target_khz> [explain]
# Prints the raw voltage on success, or "ERR: ..." and exits 1.

# This script lives in scripts/; the module root is one level up.
case "$0" in */*) _here=${0%/*} ;; *) _here=. ;; esac
MODDIR="$(cd "$_here/.." 2>/dev/null && pwd)"
mkdir -p "$MODDIR/state" 2>/dev/null
ANCHOR="$MODDIR/state/gpu_stock_anchor"
TABLE="$MODDIR/state/gpu_stock_table"
CONF="$MODDIR/config/config.prop"
PARAMS=/sys/module/overclock_mt6789/parameters

# Vendor signed-table anchors from mtk_gpufreq_mt6789.ko.
REF_FREQ=1003000
REF_SIGNED_VOLT=85625
ANCHOR_1100_VOLT=90000

STEP_VOLT=5000
MIN_VOLT=80000
MAX_VOLT=100000
MAX_CLAMP_KHZ=1650000
MAX_CHIP_STEP=5625
# The stock table may lower the AVS margin measured at the anchor, but only by
# this much. One odd OPP row (margin 0) used to pull the base up to 900 mV and
# push 1.3 GHz straight to the 1.0 V limit.
MAX_MARGIN_DROP=3750
OFFSET_MIN=-2500
OFFSET_MAX=6250

parse_rows() {
    while IFS= read -r l; do
        f="$(echo "$l" | sed -n 's/.*freq: *\([0-9][0-9]*\).*/\1/p')"
        v="$(echo "$l" | sed -n 's/.*volt: *\([0-9][0-9]*\).*/\1/p')"
        if [ -z "$f" ]; then
            f="$(echo "$l" | sed -n 's/^\[ *[0-9]*\][^0-9]*\([0-9][0-9]*\) KHz.*/\1/p')"
            v="$(echo "$l" | sed -n 's/.* \([0-9][0-9]*\) mV\*100.*/\1/p')"
        fi
        [ -n "$f" ] && [ -n "$v" ] && echo "$f $v"
    done
}

snapshot_table() {
    work="$(parse_rows < /proc/gpufreqv2/gpu_working_opp_table 2>/dev/null)"
    [ -n "$work" ] || return 1
    signed=""
    if [ -r "$PARAMS/gpu_signed_opp_table" ]; then
        signed="$(parse_rows < "$PARAMS/gpu_signed_opp_table" 2>/dev/null)"
    fi
    if [ -z "$signed" ] && [ -r /proc/gpufreqv2/gpu_signed_opp_table ]; then
        signed="$(parse_rows < /proc/gpufreqv2/gpu_signed_opp_table 2>/dev/null)"
    fi
    tmp="$TABLE.tmp"
    : > "$tmp" || return 1
    echo "$work" | while read -r wf wv; do
        sv=0
        if [ -n "$signed" ]; then
            m="$(echo "$signed" | while read -r sf sw; do
                    [ "$sf" = "$wf" ] && { echo "$sw"; break; }
                 done)"
            case "$m" in ''|*[!0-9]*) ;; *) sv="$m" ;; esac
        fi
        echo "$wf $wv $sv" >> "$tmp"
    done
    mv -f "$tmp" "$TABLE"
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

anchor_ok=0
if [ -f "$ANCHOR" ]; then
    read -r af av < "$ANCHOR" 2>/dev/null
    case "${af}${av}" in
        ''|*[!0-9]*) ;;
        *)
            if [ "$af" = "$REF_FREQ" ] && [ "$av" -gt 0 ] && [ "$av" -le "$REF_SIGNED_VOLT" ]; then
                anchor_ok=1
            fi
            ;;
    esac
fi

if [ "$anchor_ok" != "1" ]; then
    line="$(head -n 1 /proc/gpufreqv2/gpu_working_opp_table 2>/dev/null)"
    f="$(echo "$line" | sed -n 's/.*freq: *\([0-9][0-9]*\).*/\1/p')"
    v="$(echo "$line" | sed -n 's/.*volt: *\([0-9][0-9]*\).*/\1/p')"
    if [ "$f" = "$REF_FREQ" ] && [ -n "$v" ] && [ "$v" -gt 0 ] && [ "$v" -le "$REF_SIGNED_VOLT" ]; then
        printf '%s %s\n' "$f" "$v" > "$ANCHOR"
        snapshot_table
        af="$f"
        av="$v"
        anchor_ok=1
    fi
fi

if [ "$anchor_ok" != "1" ]; then
    echo "ERR: no stock GPU anchor; apply once at boot or set GPU_VOLT_AUTO=0"
    exit 1
fi

avs_delta=$((REF_SIGNED_VOLT - av))
anchor_delta="$avs_delta"
chip_step="$STEP_VOLT"
if [ -f "$TABLE" ]; then
    n=0
    f0=0; v0=0; f1=0; v1=0
    while read -r tf tv tsv; do
        case "${tf}${tv}${tsv}" in ''|*[!0-9]*) continue ;; esac
        n=$((n + 1))
        if [ "$n" -le 3 ] && [ "$tsv" -gt 0 ] && [ "$tsv" -ge "$tv" ]; then
            m=$((tsv - tv))
            [ "$m" -lt "$avs_delta" ] && avs_delta="$m"
        fi
        if [ "$n" -eq 1 ]; then f0="$tf"; v0="$tv"; fi
        if [ "$n" -eq 2 ]; then f1="$tf"; v1="$tv"; fi
    done < "$TABLE"
    floor_delta=$(( anchor_delta - MAX_MARGIN_DROP ))
    [ "$floor_delta" -lt 0 ] && floor_delta=0
    [ "$avs_delta" -lt "$floor_delta" ] && avs_delta="$floor_delta"
    if [ "$f0" -gt "$f1" ] && [ "$v0" -gt "$v1" ] && [ "$f1" -gt 0 ]; then
        cs=$(( ((v0 - v1) * 100000 + (f0 - f1) - 1) / (f0 - f1) ))
        [ "$cs" -gt "$chip_step" ] && chip_step="$cs"
        [ "$chip_step" -gt "$MAX_CHIP_STEP" ] && chip_step="$MAX_CHIP_STEP"
    fi
fi

base=$((ANCHOR_1100_VOLT - avs_delta))
if [ "$target" -le 1100000 ]; then
    out="$base"
else
    delta_khz=$((target - 1100000))
    extra_raw=$(( (delta_khz * chip_step + 99999) / 100000 ))
    out=$(( base + extra_raw ))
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

if [ "${2:-}" = "explain" ]; then
    echo "explain: avs_margin=$avs_delta base_1.1GHz=$base step_per_100MHz=$chip_step anchor_margin=$anchor_delta offset=$offset table=$([ -f "$TABLE" ] && echo yes || echo no)" >&2
fi

echo "$out"
