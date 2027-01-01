# Sourced inside the font-copy activation subshell.
relative=$1
font_hash=$2
store_dir=$3
shift 3

reject_target() {
  printf 'nix-onlyoffice: refusing font destination %s (%s)\n' "$1" "$2" >&2
  exit 1
}

case "$relative" in
  ''|/*) reject_target "$relative" "expected a path relative to HOME" ;;
esac
case "/$relative/" in
  */../*) reject_target "$relative" "parent directory components are not allowed" ;;
esac

home=$(realpath -e -- "$HOME")
requested=$(realpath -ms -- "$home/$relative")
if [[ -L "$requested" ]]; then
  reject_target "$requested" "the destination is a symlink"
fi
dst=$(realpath -m -- "$requested")
case "$dst" in
  "$store_dir"|"$store_dir"/*) reject_target "$dst" "inside the Nix store" ;;
esac
case "$dst" in
  "$home"/*) ;;
  *) reject_target "$dst" "expected a subdirectory of HOME" ;;
esac

if [[ -e "$dst" ]]; then
  if [[ ! -d "$dst" ]]; then
    reject_target "$dst" "the destination is not a directory"
  fi
  previous_hash=""
  if [[ -f "$dst/.hash" && ! -L "$dst/.hash" ]]; then
    previous_hash=$(<"$dst/.hash")
  fi
  if [[ ! "$previous_hash" =~ ^[0-9a-f]{64}$ ]]; then
    first_entry=$(find "$dst" -mindepth 1 -maxdepth 1 -printf x -quit)
    if [[ -n "$first_entry" ]]; then
      reject_target "$dst" "a nonempty directory without an OnlyOffice font hash"
    fi
  elif [[ "$previous_hash" == "$font_hash" ]]; then
    exit 0
  fi
fi

parent=$(dirname -- "$dst")
mkdir -p -- "$parent"
stage=$(mktemp -d -- "$parent/.nix-onlyoffice-fonts.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 1' HUP INT TERM

for pkg in "$@"; do
  font_dir="$pkg/share/fonts"
  [[ -d "$font_dir" ]] || continue

  find "$font_dir" -type f \
    \( -iname '*.ttf' -o -iname '*.otf' -o -iname '*.ttc' -o -iname '*.otc' \) -print0 |
    while IFS= read -r -d "" font; do
      rel="${font#"$font_dir/"}"
      install -Dm644 -- "$font" "$stage/${pkg##*/}/$rel"
    done
done

printf '%s' "$font_hash" > "$stage/.hash"
chmod -R u+rwX,go+rX -- "$stage"

if [[ -d "$dst" ]]; then
  # After the exchange, the exit trap owns the previous installation.
  mv --exchange --no-copy -T -- "$stage" "$dst"
else
  mv --update=none-fail --no-copy -T -- "$stage" "$dst"
fi

fc-cache -f "$HOME/.local/share/fonts"
