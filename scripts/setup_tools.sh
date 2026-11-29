#!/usr/bin/env bash
# Prerequisite check / installer for the open-source RTL flow.
#
#   scripts/setup_tools.sh               check tools, print versions
#   scripts/setup_tools.sh --install     install missing required tools
#   scripts/setup_tools.sh --sim ghdl    check for GHDL instead of nvc
#
# Required: make, bash, and the VHDL simulator selected by --sim (nvc default).
# Optional: a waveform viewer (surfer or gtkwave).

set -euo pipefail

SIM=nvc
INSTALL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --install) INSTALL=1 ;;
    --sim)     SIM="$2"; shift ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)         echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

case "$SIM" in
  nvc|ghdl) ;;
  *) echo "error: --sim must be nvc or ghdl, got '$SIM'" >&2; exit 2 ;;
esac

install_cmd() {
  local tool=$1
  if command -v brew >/dev/null 2>&1; then
    case "$tool" in
      nvc)     echo "brew install nvc" ;;
      ghdl)    echo "" ;;  # Homebrew's GHDL cask is disabled (Gatekeeper)
      gtkwave) echo "brew install --cask gtkwave" ;;
      surfer)  echo "brew install surfer" ;;
    esac
  elif command -v apt-get >/dev/null 2>&1; then
    echo "sudo apt-get install -y $tool"
  elif command -v dnf >/dev/null 2>&1; then
    echo "sudo dnf install -y $tool"
  fi
}

missing=0
check() {
  local tool=$1 required=$2
  if command -v "$tool" >/dev/null 2>&1; then
    printf '  %-8s ok       %s\n' "$tool" "$("$tool" --version 2>&1 | head -1)"
    return
  fi
  local cmd; cmd=$(install_cmd "$tool")
  if [[ $required == 1 ]]; then
    if [[ $INSTALL == 1 && -n $cmd ]]; then
      printf '  %-8s missing  installing: %s\n' "$tool" "$cmd"
      eval "$cmd"
      return
    fi
    printf '  %-8s MISSING  %s\n' "$tool" "${cmd:-see https://github.com/ghdl/ghdl/releases}"
    missing=1
  else
    printf '  %-8s optional %s\n' "$tool" "${cmd:+install with: $cmd}"
  fi
}

echo "Required:"
check make 1
check bash 1
check "$SIM" 1
echo "Optional (waveform viewer):"
check surfer 0
check gtkwave 0

if [[ $missing == 1 ]]; then
  echo "Missing required tools. Re-run with --install, or install them manually." >&2
  exit 1
fi
