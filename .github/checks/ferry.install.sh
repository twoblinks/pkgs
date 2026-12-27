#!/bin/sh
# Installs Ferry 0.2.3 on Linux, or updates it to this version:
# the program in ~/.local/opt/ferry, a link to it in ~/.local/bin, its menu
# entry and icons in ~/.local/share (or $XDG_DATA_HOME).
# It needs no root. Remove it again with: sh ~/.local/opt/ferry/uninstall.sh
#
# Everything is in functions, which the last line starts: when the download
# of this script is cut off, nothing happens.
set -eu

program=ferry
title=Ferry
version=0.2.3
url=https://github.com/twoblinks/pkgs/releases/download/ferry-0.2.3/ferry-0.2.3-x86_64-linux.tar.gz
sha256=74c0cd363a7564d202367e0eed944c66ff0010a8ff9a79be56785e4445d2f757
size='44 MB'
archive=ferry-0.2.3-x86_64-linux
min_glibc=2.39
page=https://dl.two-blinks.net/ferry/
nix='nix profile add github:twoblinks/pkgs#ferry'

# Ends without having changed anything installed.
refuse() {
  printf '%s\n' "$@" "Nothing was changed." >&2
  exit 1
}

# Whether version $1 is at least $2, both as 2.39.
at_least() {
  minor=${1#*.}
  minor=${minor%%[!0-9]*}
  [ "${1%%.*}" -gt "${2%%.*}" ] ||
    { [ "${1%%.*}" -eq "${2%%.*}" ] && [ "$minor" -ge "${2#*.}" ]; }
}

check_system() {
  system=$(uname -s)
  [ "$system" = Linux ] ||
    refuse "This script installs $title on Linux, and this is $system. Other ways: $page"
  machine=$(uname -m)
  [ "$machine" = x86_64 ] ||
    refuse "$title for Linux needs an x86_64 processor, and this one is $machine."
  [ ! -e /etc/NIXOS ] || refuse "On NixOS, install $title with: $nix"
  libc=$(getconf GNU_LIBC_VERSION 2>/dev/null) || libc=
  case $libc in
    "glibc "[0-9]*.[0-9]*) ;;
    *) refuse "$title needs glibc $min_glibc or newer, and this system has another C library." ;;
  esac
  at_least "${libc#glibc }" "$min_glibc" ||
    refuse "$title needs glibc $min_glibc or newer, and this system has ${libc#glibc }." \
      "Ubuntu 24.04, Debian 13 and Fedora 40 have it, and newer ones."
  for tool in find flock grep gzip readlink sed sha256sum tar; do
    command -v "$tool" >/dev/null || refuse "This script needs the command $tool."
  done
}

# Only what this script installed is replaced.
check_places() {
  if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target/version" ]; }; then
    refuse "$target is there, but not from this script. Move it away."
  fi
  if [ -e "$link" ] || [ -L "$link" ]; then
    [ "$(readlink "$link")" = "$target/bin/$program" ] ||
      refuse "$link is there, but not from this script. Move it away."
  fi
}

# Through a pipe, not into the file: the curl of Ubuntu's snap store may not
# write below a directory whose name starts with a dot.
download() {
  if command -v curl >/dev/null; then
    set -- curl -fsSL --retry 3 "$url"
  elif command -v wget >/dev/null; then
    set -- wget -q -O - "$url"
  else
    refuse "This script needs the command curl or wget."
  fi
  { "$@" || touch "$work/failed"; } | cat >"$work/archive" ||
    refuse "The download cannot be written to $work. Is the disk full?"
  [ ! -e "$work/failed" ] || refuse "The download failed: $url"
}

# Gives the menu entry $1 the program's full path, which works without the
# PATH, quoted as the Desktop Entry Specification says.
full_path() {
  path=$(printf '%s' "$target/bin/$program" |
    sed -e 's/["`$\\]/\\&/g' -e 's/\\/\\\\/g' -e 's/%/%%/g')
  while IFS= read -r line; do
    case $line in
      "Exec=$program" | "Exec=$program "*) printf 'Exec="%s"%s\n' "$path" "${line#"Exec=$program"}" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done <"$1" >"$work/entry"
  mv "$work/entry" "$1"
}

# Lists where the new version's menu entries and icons go, in its file
# `menu-files`. A file there that this script did not write stays.
list_menu() {
  { find "$new/share/applications" "$new/share/icons" -type f 2>/dev/null || :; } |
    while IFS= read -r file; do
      path=$data/${file#"$new/share/"}
      if { [ -e "$path" ] || [ -L "$path" ]; } &&
        ! grep -Fqx -e "$path" "$target/menu-files" 2>/dev/null; then
        echo "$path stays: it is not from this script." >&2
      else
        printf '%s\n' "$path"
      fi
    done >"$new/menu-files"
}

write_menu() {
  while IFS= read -r path; do
    if ! { mkdir -p "$(dirname "$path")" &&
      cp "$target/share/${path#"$data/"}" "$path.new" &&
      mv "$path.new" "$path"; }; then
      rm -f "$path.new"
      return 1
    fi
  done <"$target/menu-files"
  # Desktops look for new icons when this directory's time changes.
  if [ -d "$data/icons/hicolor" ]; then touch "$data/icons/hicolor"; fi
}

# At every end, and at the start for a run that was killed. Without the new
# version in its place, the old one comes back; with it, the old one's menu
# files go that the new one does not have.
finish() {
  if [ -d "$work/old" ]; then
    if [ ! -e "$target" ]; then
      mv "$work/old" "$target" || exit 1
    elif [ -f "$work/old/menu-files" ]; then
      while IFS= read -r path; do
        grep -Fqx -e "$path" "$target/menu-files" || rm -f "$path" || :
      done <"$work/old/menu-files"
    fi
  fi
  rm -rf "$work"
}

uninstaller() {
  cat <<'UNINSTALLER'
#!/bin/sh
# Removes Ferry as install.sh put it there. Its settings and data stay.
set -eu

program=ferry
title=Ferry

main() {
  home=${HOME%/}
  target=$home/.local/opt/$program
  work=$home/.local/opt/.$program.install
  link=$home/.local/bin/$program
  if [ ! -f "$target/version" ]; then
    echo "$title is not installed in $target." >&2
    exit 1
  fi
  # The empty lock file stays: if it were deleted, a run that has just opened
  # it and one that makes it anew could both have a lock.
  lock=$home/.local/opt/.$program.lock
  exec 9>"$lock"
  locked=0
  flock -n 9 || locked=$?
  case $locked in
    0) ;;
    1)
      echo "$title is being installed at the moment. Try again when it is done." >&2
      exit 1
      ;;
    *)
      echo "$lock cannot be locked. Nothing was changed." >&2
      exit 1
      ;;
  esac
  # The first list is there when an update was killed.
  for list in "$work/old/menu-files" "$target/menu-files"; do
    [ -f "$list" ] || continue
    while IFS= read -r path; do
      rm -f "$path"
      # Desktops notice that an icon is gone when this directory's time changes.
      case $path in
        */icons/hicolor/*)
          icons=${path%/icons/hicolor/*}/icons/hicolor
          if [ -d "$icons" ]; then touch "$icons"; fi
          ;;
      esac
    done <"$list"
  done
  if [ "$(readlink "$link")" = "$target/bin/$program" ]; then rm -f "$link"; fi
  rm -rf "$work" "$target"
  echo "$title is removed. Its settings and data are still there."
}

main
UNINSTALLER
}

main() {
  case ${HOME:-} in
    /*) home=${HOME%/} ;;
    *) refuse "HOME is not set to the full path of your home directory." ;;
  esac
  [ -d "$HOME" ] || refuse "Your home directory $HOME does not exist."
  [ "$(id -u)" != 0 ] || [ -z "${SUDO_USER:-}" ] ||
    refuse "Run this without sudo: it installs $title for you alone, and needs no root."
  opt=$home/.local/opt
  target=$opt/$program
  link=$home/.local/bin/$program
  # Only a full path counts (XDG Base Directory Specification).
  case ${XDG_DATA_HOME:-} in
    /*) data=${XDG_DATA_HOME%/} ;;
    *) data=$home/.local/share ;;
  esac
  check_system

  # One run at a time: the lock ends with this script, however that ends.
  # The empty file stays.
  lock=$opt/.$program.lock
  mkdir -p "$opt" "$home/.local/bin" || refuse "Cannot write to $home/.local."
  touch "$lock" || refuse "Cannot write $lock."
  exec 9>"$lock"
  locked=0
  flock -n 9 || locked=$?
  case $locked in
    0) ;;
    1) refuse "Another installation is running. Try again when it is done." ;;
    *) refuse "$lock cannot be locked." ;;
  esac
  work=$opt/.$program.install
  finish
  check_places
  trap finish EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  mkdir "$work" || refuse "Cannot write $work."

  echo "Downloading $title $version ($size)..."
  download
  sum=$(sha256sum <"$work/archive")
  [ "${sum%% *}" = "$sha256" ] ||
    refuse "The download is not the released file: its SHA-256 is" \
      "${sum%% *} instead of" "$sha256."
  tar -xzf "$work/archive" -C "$work" || refuse "The download cannot be unpacked."
  new=$work/$archive
  "$new/bin/$program" --version </dev/null >"$work/log" 2>&1 || {
    cat "$work/log" >&2
    refuse "$title $version does not start on this system."
  }
  echo "$version" >"$new/version"
  uninstaller >"$new/uninstall.sh"
  for entry in "$new"/share/applications/*.desktop; do
    if [ -f "$entry" ]; then full_path "$entry"; fi
  done
  list_menu

  ln -sf "$target/bin/$program" "$link" || refuse "Cannot write $link."
  if [ -e "$target" ]; then mv "$target" "$work/old"; fi
  mv "$new" "$target"
  start="Start it with:"
  if ! write_menu; then
    echo "$title is installed, but its menu entry could not be written to $data." >&2
  elif grep -q '\.desktop$' "$target/menu-files"; then
    start="Start it from the menu, or with:"
  fi

  echo
  echo "$title $version is installed in ~/.local/opt/$program."
  echo "$start $program"
  # shellcheck disable=SC2016,SC2088 # The PATH line is to be pasted as it is.
  case ":${PATH:-}:" in
    *":$home/.local/bin:"*) ;;
    *) echo '~/.local/bin is not on your PATH. Add it: export PATH="$HOME/.local/bin:$PATH"' ;;
  esac
  echo "Licence: ~/.local/opt/$program/LICENSE.txt"
  echo "Update: run this again.   Remove: sh ~/.local/opt/$program/uninstall.sh"
}

main
