#!/bin/sh
# Installs $PROGRAM with the install.sh of $VERSION beside this file, as
# `curl ... | sh` does, updates it with the same and removes it again.
set -eu

script=$(dirname "$0")/$PROGRAM.install.sh
sh <"$script"
have=$("$HOME/.local/bin/$PROGRAM" --version)
echo "$have"
echo "$have" | grep -Fw -e "$VERSION"
sh <"$script"
sh "$HOME/.local/opt/$PROGRAM/uninstall.sh"
test ! -e "$HOME/.local/bin/$PROGRAM"
test ! -e "$HOME/.local/opt/$PROGRAM"
