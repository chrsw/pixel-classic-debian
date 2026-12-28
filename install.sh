#!/bin/bash
# Install the 2016 Raspberry Pi PIXEL desktop on Debian 13. See README.md.
set -euo pipefail

ARCHIVE=https://archive.raspberrypi.org/debian
PKG_VERSION=1.0+$(date -u +%Y%m%d%H%M%S)  # always newer, so re-running upgrades
REPO=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
STATE=/var/lib/pixel-classic

usage() {
  cat <<EOF
Usage: ./install.sh [options]

  --greeter      also replace the login screen with the PIXEL one (LightDM)
  --no-apps      skip the extra applications in packaging/apps.list
  --no-default   do not make PIXEL Classic your default session
  --build-only   download and build the packages, but install nothing
  -y, --yes      do not ask for confirmation
  -h, --help     show this help
EOF
}

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# --- Root stage ------------------------------------------------------------
# Everything that needs root happens here, after all downloads and builds.

has_display_manager() {
  [ -e /etc/systemd/system/display-manager.service ]
}

installed() { [ "$(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null)" = installed ]; }

set_default_session() {
  local user=$1 file=/var/lib/AccountsService/users/$1
  mkdir -p "$(dirname "$file")"
  if [ -f "$file" ]; then
    [ -e "$STATE/session.$user" ] || cp -a "$file" "$STATE/session.$user"
    sed -i '/^\(Session\|XSession\)=/d' "$file"
    grep -q '^\[User\]' "$file" || printf '[User]\n' >> "$file"
    sed -i '/^\[User\]/a Session=pixel-classic\nXSession=pixel-classic' "$file"
  else
    printf '[User]\nSession=pixel-classic\nXSession=pixel-classic\nSystemAccount=false\n' > "$file"
  fi
}

root_stage() {
  local debs=$1 user=$2 greeter=$3 apps=$4 default=$5
  local list=() extra=()
  export DEBIAN_FRONTEND=noninteractive
  mkdir -p "$STATE"
  # Lets uninstall.sh put Debian's Openbox back instead of removing it.
  if [ ! -e "$STATE/installed" ] && installed openbox; then touch "$STATE/had-openbox"; fi

  # apt's sandbox user cannot read a home directory, so stage the packages.
  stage=$(mktemp -d /var/tmp/pixel-classic.XXXXXX) # global: the EXIT trap needs it
  trap 'rm -rf "$stage"' EXIT
  chmod 755 "$stage"
  cp "$debs"/*.deb "$stage"/
  chmod 644 "$stage"/*.deb

  if ! has_display_manager; then
    say "No login screen found, so LightDM will be installed"
    greeter=1
  fi
  if [ "$greeter" = 1 ]; then extra+=(lightdm lightdm-gtk-greeter accountsservice); else rm -f "$stage"/pi-greeter_*.deb; fi
  if [ "$apps" = 1 ]; then
    mapfile -t list < <(sed 's/#.*//; s/[[:space:]]//g; /^$/d' "$REPO/packaging/apps.list")
  fi

  say "Installing packages"
  apt-get update -q
  # --no-remove: stop rather than take anything away from an existing desktop.
  apt-get install -y -q --no-install-recommends --no-remove --allow-downgrades \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
    "$stage"/*.deb "${list[@]}" "${extra[@]}"
  touch "$STATE/installed"

  if [ "$greeter" = 1 ]; then
    say "Setting up the PIXEL login screen"
    [ -f /usr/share/xgreeters/pi-greeter-x.desktop ] || die "pi-greeter is incomplete; login screen left unchanged"
    mkdir -p /etc/lightdm/lightdm.conf.d
    install -m 644 "$REPO/packaging/lightdm-pixel-classic.conf" /etc/lightdm/lightdm.conf.d/99-pixel-classic.conf
    if [ -f /etc/lightdm/pi-greeter.conf ] && [ ! -e "$STATE/pi-greeter.conf" ]; then
      cp -a /etc/lightdm/pi-greeter.conf "$STATE/pi-greeter.conf"
    fi
    install -m 644 "$REPO/packaging/pi-greeter.conf" /etc/lightdm/pi-greeter.conf
    if [ -f /etc/X11/default-display-manager ] && [ ! -e "$STATE/default-display-manager" ]; then
      cp -a /etc/X11/default-display-manager "$STATE/default-display-manager"
    fi
    echo /usr/sbin/lightdm > /etc/X11/default-display-manager
    ln -sf /usr/lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
    systemctl daemon-reload || true
    systemctl set-default graphical.target >/dev/null 2>&1 || true
  fi

  if [ "$default" = 1 ] && [ -n "$user" ] && [ "$user" != root ]; then
    set_default_session "$user"
  fi
}

if [ "${1:-}" = --root-stage ]; then shift; root_stage "$@"; exit; fi

# --- User stage ------------------------------------------------------------

greeter=0 apps=1 default=1 yes=0 build_only=0
while [ $# -gt 0 ]; do
  case $1 in
    --greeter) greeter=1 ;;
    --no-apps) apps=0 ;;
    --no-default) default=0 ;;
    --build-only) build_only=1 ;;
    -y|--yes) yes=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  shift
done

. /etc/os-release
if [ "${VERSION_CODENAME:-}" != trixie ] && [ "${DEBIAN_CODENAME:-}" != trixie ]; then
  die "this needs Debian 13 (trixie); found ${PRETTY_NAME:-an unknown system}"
fi
ARCH=$(dpkg --print-architecture)
case $ARCH in
  amd64) ;;
  arm64) warn "arm64 is supported but has not been tested" ;;
  *) die "unsupported architecture: $ARCH" ;;
esac
if command -v curl >/dev/null; then fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }
elif command -v wget >/dev/null; then fetch() { wget -q --tries=3 -O "$2" "$1"; }
else die "curl or wget is needed: apt install curl"; fi
command -v xz >/dev/null || die "xz is needed: apt install xz-utils"

target_user=${SUDO_USER:-$(id -un)}

if [ "$yes" = 0 ] && [ "$build_only" = 0 ]; then
  cat <<EOF
This will install the PIXEL Classic desktop on ${PRETTY_NAME}.
  - Your existing desktop, if any, stays installed.
  - Openbox is replaced with Raspberry Pi's build (for the rounded corners).
  - Login screen: $([ $greeter = 1 ] && echo "replaced with the PIXEL one" || echo "kept, or LightDM if there is none").
  - Default session for $target_user: $([ $default = 1 ] && echo "PIXEL Classic" || echo "unchanged").
EOF
  read -r -p "Continue? [y/N] " reply
  case $reply in [yY]*) ;; *) die "cancelled" ;; esac
fi

CACHE=$REPO/cache
OUT=$CACHE/debs-$ARCH
mkdir -p "$CACHE/files"
rm -rf "$OUT"; mkdir -p "$OUT"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

get() { # sha256 path
  local file=$CACHE/files/${2##*/}
  if [ -f "$file" ] && echo "$1  $file" | sha256sum -c --status; then return; fi
  fetch "$ARCHIVE/$2" "$file.part" || die "download failed: $ARCHIVE/$2"
  echo "$1  $file.part" | sha256sum -c --status || { rm -f "$file.part"; die "checksum mismatch: ${2##*/}"; }
  mv "$file.part" "$file"
}

say "Downloading Raspberry Pi packages"
pids=(); names=()
while read -r arch sum path; do
  case $arch in any|"$ARCH") ;; *) continue ;; esac
  get "$sum" "$path" & pids+=($!)
  names+=("${path##*/}")
done < <(grep -v '^#' "$REPO/packaging/archive.list")
for pid in "${pids[@]}"; do wait "$pid" || die "could not fetch every package; run this again to resume"; done

# Rebuild a package with a corrected Depends line, and a version that says so.
repack() { # file sed-expression
  local dir; dir=$work/$(basename "$1" .deb)
  dpkg-deb -R "$1" "$dir"
  sed -i -E -e "/^Depends:/{$2}" -e 's/^(Version: .*)/\1+classic1/' "$dir/DEBIAN/control"
  dpkg-deb --root-owner-group -b "$dir" "$OUT" >/dev/null
}

say "Building local packages"
for name in "${names[@]}"; do
  file=$CACHE/files/$name
  case $name in
    libnma0_*|pix-icons_*|*.tar.xz) ;; # unpacked below
    gtk2-engines-clearlookspix_*)
      # Built before trixie renamed libgdk-pixbuf2.0-0; the library is the same.
      repack "$file" 's/libgdk-pixbuf2\.0-0/libgdk-pixbuf-2.0-0/' ;;
    lpplug-netman_*)
      # Needs one function that only Raspberry Pi's libnma has. Installing that
      # libnma would remove GNOME Settings, so give the plugin a private copy.
      repack "$file" 's/libnma0 \([^)]*\)/libnma0/' ;;
    lpplug-cpu_*|lpplug-batt_*) repack "$file" '' ;;
    *) cp "$file" "$OUT/" ;;
  esac
done

# Replace text inside a repacked plugin with text of the same length.
patch_plugin() { # package plugin old new
  local dir lib
  dir=$(echo "$work/$1"_*); lib=$dir/$libdir/lxpanel-pi/$2.so
  [ "${#3}" = "${#4}" ] || die "patch for $2 changes length"
  LC_ALL=C grep -qF -- "$3" "$lib" || die "could not patch the $2 plugin"
  OLD=$3 NEW=$4 perl -0777 -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' "$lib"
  rebuild "$dir"
}
rebuild() { # unpacked package
  local dir=$1
  (cd "$dir" && find . -type f ! -path './DEBIAN/*' -printf '%P\0' | xargs -0 md5sum > DEBIAN/md5sums)
  dpkg-deb --root-owner-group -b "$dir" "$OUT" >/dev/null
}
case $ARCH in amd64) libdir=usr/lib/x86_64-linux-gnu ;; arm64) libdir=usr/lib/aarch64-linux-gnu ;; esac
patch_plugin lpplug-netman netman libnma.so.0 libnmp.so.0
patch_plugin lpplug-cpu cpu 'C:%3.0f' '%3.0f%%'   # "C:  0" -> "  0%"

# Show "Not charging" (plugged in, battery full) as charged, not discharging.
# The code is compiled from packaging/battery-status.c.
case $ARCH in
  amd64) offset=14848 old=f30f1efa41545553488b6f404885ed74
    new=f30f1efa488b574041b8010000004885d274358a023c4e750cc70246756c6cc6420400eb2383e8433c127711ba0900040041b801000000480fa3c2720b4531c0837f1800410f94c04489c0c3 ;;
  arm64) offset=13248 old=3f2303d5fd7bbda9fd030091f35301a9
    new=5f2403d5092040f9690200b42a014039e80300aa200080525f350171cc0000545f0d0171600000545f19017181010054c0035fd65f550171c0ffff545f390171e1000054c8a88e52888dad72280100b93f11003920008052c0035fd6081940b91f010071e0179f1ac0035fd6 ;;
esac
batt=$(echo "$work"/lpplug-batt_*)
OFFSET=$offset OLD=$old NEW=$new perl -e '
  open my $f, "+<:raw", $ARGV[0] or die; seek $f, $ENV{OFFSET}, 0;
  read $f, my $was, 16; exit 1 if unpack("H*", $was) ne $ENV{OLD};
  seek $f, $ENV{OFFSET}, 0; print $f pack("H*", $ENV{NEW}); close $f or die;
' "$batt/$libdir/lxpanel-pi/batt.so" || die "could not patch the battery plugin"
rebuild "$batt"

root=$work/pixel-classic-desktop
mkdir -p "$root"
cp -a "$REPO/rootfs/." "$root/"
mkdir "$work/ref" "$work/nma"
tar -xJf "$CACHE/files/raspberrypi-ui-mods_1.20161206.tar.xz" -C "$work/ref"
ref=$work/ref/raspberrypi-ui-mods
theme=$root/usr/share/themes/PiX-Classic
cp -a "$ref/usr/share/themes/PiX/gtk-2.0" "$ref/usr/share/themes/PiX/openbox-3" "$theme/"
# Today's patched Openbox takes the corner radius from the theme (2016: rc.xml)
# and looks for the maximised-hover image under a different name.
echo 'border.radius: 2' >> "$theme/openbox-3/themerc"
mv "$theme/openbox-3/max_toggled_hover.xbm" "$theme/openbox-3/max_hover_toggled.xbm"

# The private libnma that the patched network plugin loads.
dpkg-deb -x "$(ls "$CACHE"/files/libnma0_*_"$ARCH".deb)" "$work/nma"
mkdir -p "$root/$libdir"
sed 's/libnma\.so\.0/libnmp.so.0/g' "$work/nma/$libdir/libnma.so.0.0.0" > "$root/$libdir/libnmp.so.0"

# rpd-icons has the 2017 redraw of the icons. Layer the 2016 originals over it
# in a directory that is only searched in the PIXEL session.
icons=$root/usr/share/pixel-classic/icons/PiX
dpkg-deb -x "$CACHE/files/pix-icons_0.4_all.deb" "$work/icons2016"
dpkg-deb -x "$CACHE/files/rpd-icons_0.18_all.deb" "$work/icons2018"
mkdir -p "$icons"
cp -a "$work/icons2016/usr/share/icons/PiX/." "$icons/"
rm -f "$icons/icon-theme.cache"

# The panel asks for some names that did not exist in 2016; map them to the
# matching 2016 artwork.
while read -r new old; do
  found=0
  for base in "$icons" "$work/icons2018/usr/share/icons/PiX"; do
    for png in "$base"/*/"$old.png"; do
      [ -f "$png" ] || continue
      size=${png#"$base/"}; size=${size%%/*}
      mkdir -p "$icons/$size/status"
      [ -e "$icons/$size/status/$new.png" ] || cp -L "$png" "$icons/$size/status/$new.png"
      found=1
    done
  done
  [ "$found" = 1 ] || die "no artwork for icon $new ($old)"
done < <(grep -v '^#' "$REPO/packaging/icon-aliases")

mkdir "$root/DEBIAN"
sed "s/@VERSION@/$PKG_VERSION/; s/@ARCH@/$ARCH/" "$REPO/packaging/control.in" > "$root/DEBIAN/control"
echo 'activate-noawait ldconfig' > "$root/DEBIAN/triggers"
(cd "$root" && find etc -type f -printf '/%p\n' > DEBIAN/conffiles)
find "$root" -type d -exec chmod 755 {} +
find "$root" -type f -exec chmod 644 {} +
chmod 755 "$root"/usr/bin/*
dpkg-deb --root-owner-group -b "$root" "$OUT" >/dev/null

if [ "$build_only" = 1 ]; then say "Packages are in $OUT"; exit 0; fi

set -- "$REPO/install.sh" --root-stage "$OUT" "$target_user" "$greeter" "$apps" "$default"
if [ "$(id -u)" = 0 ]; then "$BASH" "$@"
elif command -v sudo >/dev/null && { sudo -n true 2>/dev/null || id -nG | grep -qw sudo; }; then sudo "$BASH" "$@"
else
  say "Enter the root password to install"
  su - root -c "$(printf '%q ' "$BASH" "$@")"
fi

say "Done. Reboot, or log out and choose \"PIXEL Classic\" on the login screen."
