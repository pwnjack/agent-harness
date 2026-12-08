#!/usr/bin/env bash
# Claude Code status line — model, effort, context, prompt cache, 5h/7d rate
# limits with the weekly pace. Registered as statusLine in claude/settings.json.
# Adapted from https://github.com/fedddorov/claude-code-status-bar (MIT).
# The session's time locale, kept for naming reset days before LC_ALL=C below.
time_locale=${LC_ALL:-${LC_TIME:-${LANG:-C}}}
export LC_ALL=C   # Use the C locale for numeric formatting.
status_path=${BASH_SOURCE[0]}
case "$status_path" in */*) ;; *) status_path="./$status_path" ;; esac
harness_json_repo="${status_path%/*}/.."
. "$harness_json_repo/lib/json.sh"

IFS=$'\x1f' read -r model effort cwd used total win cache_seen cache_warm cache_at cache_cold_tok \
  fiveh fiveh_at week week_at < <(
  harness_json -r '[
    (.model.display_name // "" | sub(" *\\(.*\\)$"; "")),
    (.effort.level // ""),
    (.workspace.current_dir // .cwd // ""),
    (.context_window.used_percentage // ""),
    (.context_window | if .total_input_tokens == null and .total_output_tokens == null then ""
       else (.total_input_tokens // 0) + (.total_output_tokens // 0) end),
    (.context_window.context_window_size // 0 | if . > 0 then floor else "" end),
    (if .prompt_cache.caching_observed == true then 1 else "" end),
    (if .prompt_cache.warm == true then 1 else "" end),
    (.prompt_cache.expires_at // ""),
    (.prompt_cache.recache_tokens_if_cold // ""),
    (.rate_limits.five_hour.used_percentage // ""),
    (.rate_limits.five_hour.resets_at // ""),
    (.rate_limits.seven_day.used_percentage // ""),
    (.rate_limits.seven_day.resets_at // "")
  ] | map(tostring) | join("\u001f")'
)

# Avoid even starting the reporter outside a Herdr pane.
if [ -n "${HERDR_PANE_ID:-}" ]; then
  bash "$harness_json_repo/herdr/sidebar-report.sh" "$cwd" "$model" "$effort" claude \
    </dev/null >/dev/null 2>&1 || true
fi

# ANSI palette
DIM=$'\033[2;37m'
B=$'\033[1m'
R=$'\033[0m'
GRN=$'\033[38;5;108m'   # soft sage green
YEL=$'\033[38;5;179m'   # muted gold
ORG=$'\033[38;5;173m'   # soft amber
RED=$'\033[38;5;167m'   # soft rose-red
BLU=$'\033[38;5;110m'   # soft steel blue: context's base, apart from the usage bars
MAG=$'\033[38;5;140m'   # muted purple
hue_eff() { case "$1" in low) echo "$GRN";; medium) echo "$YEL";; high) echo "$ORG";; xhigh) echo "$RED";; max) echo "$MAG";; *) echo "$DIM";; esac; }

# FiraCode's own progress bar (U+EE00-EE05): an outlined, round-ended bar
# whose cells fill from the left. Empty left/middle/right, then filled
# left/middle/right, encoded as UTF-8 bytes.
PB=($'\xee\xb8\x80' $'\xee\xb8\x81' $'\xee\xb8\x82'
    $'\xee\xb8\x83' $'\xee\xb8\x84' $'\xee\xb8\x85')
BAR_CELLS=8

# bar <filled-cells> <colour>: the whole bar in one colour with a continuous outline.
bar() {
  local filled=$1 i k out=""
  for ((i = 1; i <= BAR_CELLS; i++)); do
    if [ "$i" -eq 1 ]; then k=0; elif [ "$i" -eq "$BAR_CELLS" ]; then k=2; else k=1; fi
    [ "$i" -le "$filled" ] && k=$((k + 3))
    out+=${PB[$k]}
  done
  printf '%s%s%s' "$2" "$out" "$R"
}

# One circle cell, filled clockwise in eighths (Nerd Font).
PIE=($'\xf3\xb0\x9d\xa6' $'\xf3\xb0\xaa\x9e' $'\xf3\xb0\xaa\x9f'
     $'\xf3\xb0\xaa\xa0' $'\xf3\xb0\xaa\xa1' $'\xf3\xb0\xaa\xa2'
     $'\xf3\xb0\xaa\xa3' $'\xf3\xb0\xaa\xa4' $'\xf3\xb0\xaa\xa5')

# prompt cache: nf-md-fire (U+F0238) while the cached prefix is warm,
# nf-md-snowflake (U+F0717) once it has gone cold, encoded as UTF-8 bytes.
FIRE=$'\xf3\xb0\x88\xb8'
SNOW=$'\xf3\xb0\x9c\x97'

# Only timed segments need the clock. Take one snapshot for remaining time,
# cache warmth, weekly pace and the local day comparison.
now=0 today='' clock=''
if [ -n "$cache_at$fiveh_at$week_at" ]; then
  read -r now today < <(date '+%s %Y-%m-%d')
  if [ -n "$fiveh_at$week_at" ] && [ -r "$HOME/.config/options/clock" ]; then
    clock=$(<"$HOME/.config/options/clock")
  fi
fi

# Do all numeric formatting in one process. Keep the rendering (colours,
# glyphs and separators) in Bash and leave the JSON backend interchangeable.
if [ -n "$used" ] || [ -n "$cache_seen" ] || [ -n "$fiveh$week" ]; then
  IFS=$'\x1f' read -r ctx_colour pie_index total_fmt win_fmt cache_colour cache_left cold_fmt \
    five_colour five_cells five_left week_colour week_cells week_left wp wp_colour < <(
    awk -v n="$BAR_CELLS" -v now="$now" -v ctx="$used" -v total="$total" -v win="$win" \
        -v warm="$cache_warm" -v ca="$cache_at" -v cold="$cache_cold_tok" \
        -v f="$fiveh" -v fa="$fiveh_at" -v w="$week" -v wa="$week_at" \
        -v dim="$DIM" -v g="$GRN" -v y="$YEL" -v o="$ORG" -v r="$RED" -v b="$BLU" '
    function clamp(x, low, high) { return x < low ? low : (x > high ? high : x) }
    function hue(p, low, mid, high) { return p+0 >= high ? r : (p+0 >= mid ? o : (p+0 >= low ? y : g)) }
    function cells(p) { return p <= 0 ? 0 : clamp(int(p/100*(n-0.6)+0.4+0.5), 0, n) }
    function tokens(t) {
      if (t == "") return ""
      if (t >= 1000000) return sprintf("%.1fM",t/1000000)
      if (t >= 1000) return sprintf("%.0fk",t/1000)
      return sprintf("%d",t)
    }
    function left(t,    s,d,h,m) {
      if (t == "") return ""
      s=t-now; if(s<0)s=0
      d=int(s/86400); h=int(s/3600)%24; m=int(s/60)%60
      return d>0 ? sprintf("%dd%dh",d,h) : (h>0 ? sprintf("%dh%dm",h,m) : sprintf("%dm",m))
    }
    BEGIN {
      OFS=sprintf("%c",31)
      cc=ctx+0>=85 ? r : (ctx+0>=70 ? o : (ctx+0>=50 ? y : b))
      if (warm != "" && int(ca)>now) {
        s=ca-now
        cache=s>900 ? g : (s>300 ? y : o)
      } else cache=""
      delta=w-clamp((1-(wa-now)/604800)*100,0,100)
      if(delta>-0.5 && delta<0.5)delta=0
      pace=wa!="" ? sprintf("%+.0f",delta) : ""
      paceh=pace+0>15 ? o : (pace+0>5 ? y : dim)
      print cc, clamp(int(ctx/12.5+0.5),0,8), tokens(total), tokens(win), \
        cache, left(ca), tokens(cold), hue(f,50,80,90), cells(f), left(fa), \
        hue(w,50,80,90), cells(w), left(wa), pace, paceh
    }' </dev/null)
fi

# Linux and BSD date take different epoch arguments. One invocation returns
# the calendar day, localized weekday and time; strip the 12 h leading zero
# ourselves rather than relying on a platform-specific strftime flag.
fmt_at() {
  local stamp=$1 fmt='%H:%M' day weekday time
  local sep=$'\x1f' args=()
  [[ $stamp =~ ^-?[0-9]+([.][0-9]+)?$ ]] || return 0
  [ "$clock" = 12h ] && fmt='%I:%M%p'
  case "$OSTYPE" in darwin*|*bsd*|dragonfly*) args=(-r "${stamp%.*}");;
    *) args=(-d "@$stamp");;
  esac
  IFS=$sep read -r day weekday time < <(LC_ALL=$time_locale date "${args[@]}" "+%Y-%m-%d${sep}%a${sep}$fmt")
  [ -n "$day" ] || return 0
  [ "$clock" = 12h ] && time=${time#0}
  [ "$day" = "$today" ] || printf '%s ' "$weekday"
  printf '%s' "$time"
}

# label, percentage, reset epoch, colour, filled cells, time left, pace
limit() {
  printf '%s%s%s %s %s%.0f%%%s' "$DIM" "$1" "$R" "$(bar "$5" "$4")" "$4" "$2" "$R"
  [ -n "$7" ] && printf ' %s%s%s' "$wp_colour" "$7" "$R"
  [ -n "$3" ] && printf ' %s%s%s · %s%s' "$DIM" "${7:+· }" "$6" "$(fmt_at "$3")" "$R"
}

sep="${DIM} │ ${R}"
parts=()

head=""
[ -n "$model" ] && head="${B}${model}${R}"
if [ -n "$effort" ]; then
  ec=$(hue_eff "$effort")
  head="${head:+$head }${ec}●${R} ${ec}${effort}${R}"
fi
[ -n "$head" ] && parts+=("$head")

if [ -n "$used" ]; then
  ctx="${ctx_colour}${PIE[$pie_index]}${R} ${ctx_colour}$(printf '%.0f' "$used")%${R}"
  [ -n "$total_fmt" ] && ctx="${ctx} ${B}${total_fmt}${R}${win_fmt:+${DIM}/${win_fmt}${R}}"
  parts+=("$ctx")
fi

# Prompt cache, once a response has reported cache tokens: the flame with the
# time until the prefix goes cold, or the snowflake with the tokens the next
# request re-caches. Booleans are compared in jq: its // would drop false. An
# expiry already behind us is cold, whatever the last render's warm said.
if [ -n "$cache_seen" ]; then
  if [ -n "$cache_colour" ]; then
    parts+=("${cache_colour}${FIRE}${R} ${cache_colour}${cache_left}${R}")
  else
    parts+=("${BLU}${SNOW}${R}${cold_fmt:+ ${DIM}${cold_fmt}${R}}")
  fi
fi

[ -n "$fiveh" ] && parts+=("$(limit 5h "$fiveh" "$fiveh_at" "$five_colour" "$five_cells" "$five_left" '')")
[ -n "$week" ] && parts+=("$(limit 7d "$week" "$week_at" "$week_colour" "$week_cells" "$week_left" "$wp")")

out=""
for p in "${parts[@]}"; do out="${out:+$out$sep}$p"; done
printf '%s\n' "$out"
