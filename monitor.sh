#!/bin/zsh
# xbox-mac: screen modes for a Philips 499P9H shared by a Mac and an Xbox, over DDC/CI.
#   mac | split | xbox   set the screen mode      status   print the current mode
#   swap                 swap the two halves      sides    print xbox-mac or mac-xbox (left-right)
#   console              print on|off             wake     turn the Xbox on
#   find                 list the consoles that are on: IP, name, Live ID
# VCP codes: A5 = window mode (write 512 for PBP, 0 for one screen; it reads back 256 / 0),
#            60 = input of the left window, or of the whole screen,
#            E0 = that same input, read-only, numbered 1-4 in the order HDMI 1, HDMI 2, DisplayPort, USB-C,
#            F6 = write 1 to swap the two windows (PBP only).
# The right window has no code and cannot be read: the monitor remembers it, and so does this script,
# in the state file (mac at first, as picked once in the monitor's PBP menu; flipped by every swap).
D="${0:A:h}/ddc"
XBOX_ID= XBOX_IP= XBOX_INPUT=17 MAC_INPUT=16
CONF="${XBOX_MAC_CONFIG:-$HOME/.config/xbox-mac/config.sh}"
[[ -f "$CONF" ]] && source "$CONF"
STATE="${XBOX_MAC_STATE:-$HOME/.config/xbox-mac/state}"
RIGHT=mac; [[ -f "$STATE" ]] && RIGHT=$(<"$STATE")   # what the right half shows: mac | xbox

a5() { # the monitor does not answer while it re-syncs: retry
  for i in {1..10}; do v=$("$D" get A5 2>/dev/null | awk '{print $1}'); [[ "$v" == <-> ]] && { echo $v; return; }; sleep 0.5; done
}
wait_a5() { for i in {1..12}; do [[ "$(a5)" == "$1" ]] && return 0; sleep 0.5; done; return 1; }
setv() { for i in 1 2 3; do "$D" set $1 $2 2>/dev/null && return 0; sleep 1; done; return 1; }
pbp() { [[ "$(a5)" == "$1" ]] && return 1; setv A5 $2; wait_a5 $1 || { setv A5 $2; wait_a5 $1; }; return 0; }
e0() { case $1 in 17) echo 1 ;; 18) echo 2 ;; 15) echo 3 ;; *) echo 4 ;; esac; }
left() { "$D" get E0 2>/dev/null | awk '{print $1}'; }
sides() { [[ $RIGHT == mac ]] && echo xbox-mac || echo mac-xbox; }
remember() { RIGHT=$1; mkdir -p "${STATE:h}" && echo $RIGHT > "$STATE"; }

wake() { [[ -n "$XBOX_ID" ]] || { echo no-id; return 1; }; "$D" xboxon "$XBOX_ID" $XBOX_IP; }
split() {
  wake >/dev/null
  pbp 256 512 && sleep 2
  [[ $RIGHT == mac ]] && setv 60 $XBOX_INPUT || setv 60 $MAC_INPUT
}
swap() {
  [[ "$(a5)" == 256 ]] || { echo not-split; return 1; }
  local before=$(left) now
  for try in 1 2; do
    setv F6 1
    for i in {1..8}; do   # the left input changes when the swap has happened
      sleep 1; now=$(left)
      [[ -n "$now" && "$now" != "$before" ]] && { [[ $RIGHT == mac ]] && remember xbox || remember mac; sides; return 0; }
    done
  done
  echo failed; return 1
}
mac() {
  setv 60 $MAC_INPUT; sleep 4   # the Mac goes on the left first, or one screen would show the Xbox
  pbp 0 0
}
xbox() {
  wake >/dev/null
  pbp 0 0 && sleep 2
  setv 60 $XBOX_INPUT
}
stato() {
  case "$(a5)" in
    256) echo split ;;
    0) [[ "$(left)" == "$(e0 $XBOX_INPUT)" ]] && echo xbox || echo mac ;;
    *) echo unknown ;;
  esac
}

case "${1:-status}" in
  mac|split|xbox|wake|swap|sides) $1 ;;
  right) [[ "$2" == (mac|xbox) ]] && remember $2 && sides ;;   # after changing PBP Input in the monitor's menu
  status) stato ;;
  console) "$D" xboxstatus $XBOX_IP && echo on || echo off ;;
  find) "$D" xboxfind || echo "no console answered: is it on, and on the same network?" ;;
  *) echo "usage: monitor.sh [mac|split|xbox|swap|status|sides|console|wake|find|right mac|xbox]"; exit 1 ;;
esac
