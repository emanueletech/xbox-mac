#!/bin/zsh
# xbox-mac: screen modes for a Philips 499P9H shared by a Mac and an Xbox, over DDC/CI.
#   mac | split | xbox   set the screen mode      status   print the current mode
#   swap                 swap the two halves      sides    print xbox-mac or mac-xbox (left-right)
#   console              print on|off             wake | off   turn the Xbox on / off, through Xbox Live
#   login                sign in to Xbox Live     signed   print yes|no
#   find                 list the consoles that are on: IP, name, Live ID
#   right mac|xbox       tell the script what the right half shows, after a change made in the monitor's menu
# VCP codes: A5 = window mode (write 512 for PBP, 0 for one screen; it reads back 256 / 0),
#            60 = input of the left window, or of the whole screen,
#            E0 = that same input, read-only, numbered 1-4 in the order HDMI 1, HDMI 2, DisplayPort, USB-C,
#            F6 = write 1 to swap the two windows (PBP only).
#
# How a change is made. PBP always comes up with the current input on the left and, on the right, the
# input the monitor remembers. That one has no code and cannot be read; only a swap changes it. Setting
# the left input after PBP is on shows the same picture on both halves for seconds, so instead the
# script keeps on the right whatever is NOT on the single screen, and swaps when the sides are the
# wrong way round: every picture on the way is a real split. What the right half holds is tracked in
# the state file, next to the side the user wants the Xbox on.
typeset -F SECONDS
D="${0:A:h}/ddc"
X="${0:A:h}/xbl"
XBOX_ID= XBOX_IP= XBOX_INPUT=17 MAC_INPUT=16 XBOX_CHECK=1 XBL_CLIENT_ID= XBL_CLIENT_SECRET= XBL_REDIRECT= BACKGROUND=
CONF="${XBOX_MAC_CONFIG:-$HOME/.config/xbox-mac/config.sh}"
[[ -f "$CONF" ]] && source "$CONF"
export XBL_CLIENT_ID XBL_CLIENT_SECRET XBL_REDIRECT
STATE="${XBOX_MAC_STATE:-$HOME/.config/xbox-mac/state}"
RIGHT=mac XBOX_SIDE=left
[[ -f "$STATE" ]] && source "$STATE"
save() { mkdir -p "${STATE:h}" && print "RIGHT=$RIGHT\nXBOX_SIDE=$XBOX_SIDE" > "$STATE"; }

e0() { case $1 in 17) echo 1 ;; 18) echo 2 ;; 15) echo 3 ;; *) echo 4 ;; esac; }
other() { [[ $1 == mac ]] && echo xbox || echo mac; }
input_of() { [[ $1 == xbox ]] && echo $XBOX_INPUT || echo $MAC_INPUT; }
get() { "$D" get $1 2>/dev/null | awk '{print $1}'; }
name() { [[ "$1" == <-> ]] || return 1; [[ $1 == $(e0 $XBOX_INPUT) ]] && echo xbox || echo mac; }   # E0 value -> mac | xbox
# The monitor does not answer while it, or the Mac's own video link, re-syncs: reads are retried for 8 s.
a5() { local v t=$SECONDS; while (( SECONDS - t < 8 )); do v=$(get A5); [[ "$v" == <-> ]] && { echo $v; return; }; sleep 0.3; done; }
left() { local v t=$SECONDS; while (( SECONDS - t < 8 )); do v=$(get E0); name "$v" && return; sleep 0.3; done; return 1; }
# A write the monitor acknowledges can still be lost while it is busy, so every write is repeated,
# three seconds apart, until the value reads back, for 20 s at most.
# $1 = code, $2 = value, $3 = code to read back, $4 = expected raw value
ensure() {
  local sent=-9 now t=$SECONDS
  while (( SECONDS - t < 20 )); do
    now=$(get $3); [[ "$now" == $4 ]] && return 0
    [[ "$now" == <-> ]] && (( SECONDS - sent >= 3 )) && "$D" set $1 $2 2>/dev/null && sent=$SECONDS
    sleep 0.2
  done
  return 1
}
mode() { ensure A5 $1 A5 $2; }                                         # mode 512 256 | mode 0 0
set_left() { ensure 60 $(input_of $1) E0 $(e0 $(input_of $1)); }        # set_left mac | xbox
do_swap() { # checked on the left input, which must change; the old left is the new right
  local before=$(left) now sent
  [[ -n "$before" ]] || return 1
  for try in 1 2; do
    "$D" set F6 1 2>/dev/null || { sleep 0.5; continue; }
    sent=$SECONDS
    while (( SECONDS - sent < 4 )); do
      sleep 0.3; now=$(name "$(get E0)")
      [[ -n "$now" && "$now" != $before ]] && { RIGHT=$before; save; return 0; }
    done
  done
  return 1
}

wake() { [[ -n "$XBOX_ID" ]] || { echo no-id; return 1; }; "$X" wake "$XBOX_ID"; }   # ok, or why not
off() { # the screen goes back to the Mac first, while the console still gives a signal and can be swapped
  [[ -n "$XBOX_ID" ]] || { echo no-id; return 1; }
  [[ "$(stato)" == mac ]] || mac >/dev/null
  "$X" off "$XBOX_ID"
}
console_on() { "$D" xboxstatus $XBOX_IP; }
# The monitor refuses an input that has no signal, so the modes that show the Xbox need it on:
# this wakes it and waits for it. XBOX_CHECK=0 skips the check, for a console the Mac cannot see on the network.
# When it fails it prints xbox-off, or Xbox Live's reason ("error: ...") if the wake itself failed.
need_xbox() {
  [[ $XBOX_CHECK == 0 ]] && { wake >/dev/null &!; return 0; }
  console_on && return 0
  local why
  why=$(wake) || { [[ "$why" == error:* ]] && echo "$why" || echo xbox-off; return 1; }
  for i in {1..15}; do sleep 1; console_on && { sleep 3; return 0; }; done   # about 35 s
  echo xbox-off; return 1
}
sides() { [[ $XBOX_SIDE == left ]] && echo xbox-mac || echo mac-xbox; }
split() {
  need_xbox || return 1
  local want=mac l early; [[ $XBOX_SIDE == left ]] && want=xbox
  if [[ "$(a5)" != 256 ]]; then
    l=$(left)   # read now: it stays on the left when PBP comes on
    mode 512 256 || return 1
    # Right as PBP comes up the monitor still listens, then the Mac's video link re-syncs and it is
    # out of reach for seconds: the swap goes out in that gap, unchecked, and is checked afterwards.
    if [[ -n "$l" && "$l" != $RIGHT ]]; then
      [[ "$l" == $want ]] && return 0   # already the right way round: no need to wait for the monitor to answer again
      "$D" setnow F6 1 2>/dev/null && early=$l
    fi
  fi
  l=$(left)
  [[ -n "$early" && "$l" != $early ]] && { RIGHT=$early; save; }            # the early swap happened
  if [[ "$l" == $RIGHT ]]; then set_left $(other $RIGHT); l=$(other $RIGHT); fi   # same picture on both halves
  [[ "$l" == $want ]] || do_swap
}
single() { # $1 = mac | xbox. Leaves the other one on the right half, ready for the next split.
  if [[ "$(a5)" == 256 ]]; then
    # with the console off the monitor refuses the swap: go straight to the input
    [[ "$(left)" == $1 ]] || { { [[ $XBOX_CHECK == 0 ]] || console_on; } && do_swap; } || set_left $1
    mode 0 0
  else
    set_left $1
  fi
}
mac() { single mac; }
xbox() { need_xbox || return 1; single xbox; }
swap() {
  [[ "$(a5)" == 256 ]] || { echo not-split; return 1; }
  do_swap || { echo failed; return 1; }
  [[ $XBOX_SIDE == left ]] && XBOX_SIDE=right || XBOX_SIDE=left
  save; sides
}
stato() {
  case "$(a5)" in
    256) echo split ;;
    0) left || echo unknown ;;
    *) echo unknown ;;
  esac
}

case "${1:-status}" in
  mac|split|xbox|wake|off|swap|sides) $1 ;;
  login|signed) "$X" $1 ;;
  background) echo ${BACKGROUND/#\~/$HOME} ;;
  status) stato ;;
  right) [[ "$2" == (mac|xbox) ]] && { RIGHT=$2; save; echo "right: $RIGHT"; } ;;
  console) "$D" xboxstatus $XBOX_IP && echo on || echo off ;;
  find) "$D" xboxfind || echo "no console answered: is it on, and on the same network?" ;;
  *) echo "usage: monitor.sh [mac|split|xbox|swap|status|sides|console|wake|off|login|signed|find|right mac|xbox]"; exit 1 ;;
esac
