#!/usr/bin/env bash
set -euo pipefail

activation=$1
copy_script=$2
fonts=$3
wrapped=$4
unwrapped=$5
branch=$6
export HOME="$PWD/home"
export XDG_CACHE_HOME="$PWD/cache"
mkdir "$HOME"
export FONTCONFIG_FILE="$PWD/fonts.conf"
cat > "$FONTCONFIG_FILE" <<'XML'
<?xml version="1.0"?>
<fontconfig>
  <dir prefix="xdg">fonts</dir>
  <cachedir prefix="xdg">fontconfig</cachedir>
</fontconfig>
XML

launcher=bin/onlyoffice-desktopeditors
test "$("$wrapped/$launcher" "file with spaces.docx")" = $'1\nfile with spaces.docx'
test "$("$unwrapped/$launcher")" = unset
grep -Fx "Exec=$wrapped/$launcher %U" "$wrapped/share/applications/onlyoffice-desktopeditors.desktop"
if [[ "$branch" == upstream ]]; then
  test "$(cat "$wrapped/bundled-fonts")" = "$fonts"
  test "$(cat "$unwrapped/bundled-fonts")" = "$fonts"
else
  test -z "$(cat "$wrapped/bundled-fonts")"
fi

"$activation"
target="$HOME/.local/share/fonts/nix-onlyoffice"
font="$target/${fonts##*/}/nested/font.TTF"
test -f "$font"
test ! -e "$target/${fonts##*/}/ignored.txt"
rm "$HOME/later-fragment-ran"
inode=$(stat -c %i "$font")
"$activation"
test -f "$HOME/later-fragment-ran"
test "$(stat -c %i "$font")" = "$inode"

# Simulate a changed configuration and fail the copy before publication.
printf '%064d' 0 > "$target/.hash"
printf 'old installation\n' > "$target/old-font"
install() { return 42; }
export -f install
if "$activation"; then
  echo "A failed font copy succeeded" >&2
  exit 1
fi
unset -f install
test "$(cat "$target/old-font")" = "old installation"
test "$(stat -c %i "$font")" = "$inode"
test -z "$(find "$(dirname "$target")" -name '.nix-onlyoffice-fonts.*' -print -quit)"

"$activation"
test -f "$font"
test ! -e "$target/old-font"

mkdir "$HOME/unmanaged" "$PWD/outside"
touch "$HOME/unmanaged/keep" "$PWD/outside/keep"
ln -s "$PWD/outside" "$HOME/escape"
ln -s "$fonts/share" "$HOME/store-link"
ln -s "$target" "$HOME/linked-target"
reject() {
  if (
    set -- "$1" "$(printf '%064d' 1)" /nix/store "$fonts"
    source "$copy_script"
  ) 2> "$PWD/refusal.log"; then
    echo "Unsafe destination was accepted: $1" >&2
    exit 1
  fi
  grep -Fq 'refusing font destination' "$PWD/refusal.log"
}
reject ..
reject .
reject ""
reject "$PWD/outside"
reject unmanaged
reject escape/new-directory
reject store-link/fonts
reject linked-target
test -f "$HOME/unmanaged/keep"
test -f "$PWD/outside/keep"
test ! -e "$PWD/outside/new-directory"
test -L "$HOME/linked-target"
