#!/bin/bash
# Remove PIXEL Classic and put back what install.sh changed.
set -euo pipefail
STATE=/var/lib/pixel-classic

if [ "$(id -u)" != 0 ]; then
  self=$(readlink -f "$0")
  if command -v sudo >/dev/null && id -nG | grep -qw sudo; then exec sudo "$BASH" "$self" "$@"; fi
  echo "Enter the root password to uninstall"
  exec su - root -c "$(printf '%q ' "$BASH" "$self" "$@")"
fi
[ -e "$STATE/installed" ] || { echo "PIXEL Classic is not installed."; exit 1; }

export DEBIAN_FRONTEND=noninteractive
installed() { [ "$(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null)" = installed ]; }

# Login screen first, so there is always a working one.
rm -f /etc/lightdm/lightdm.conf.d/99-pixel-classic.conf
if [ -f "$STATE/default-display-manager" ]; then
  dm=$(cat "$STATE/default-display-manager")
  if [ -x "$dm" ]; then
    echo "$dm" > /etc/X11/default-display-manager
    unit=/usr/lib/systemd/system/${dm##*/}.service
    if [ -f "$unit" ]; then ln -sf "$unit" /etc/systemd/system/display-manager.service; fi
  fi
fi

# Default session of each user it was set for.
for file in /var/lib/AccountsService/users/*; do
  [ -f "$file" ] || continue
  grep -q '^\(X\)\?Session=pixel-classic$' "$file" || continue
  saved=$STATE/session.${file##*/}
  if [ -f "$saved" ]; then cp -a "$saved" "$file"
  else sed -i '/^\(X\)\?Session=pixel-classic$/d' "$file"; fi
done

packages=()
for p in pixel-classic-desktop pi-greeter pishutdown lxpanel-pi lpplug-menu lpplug-netman \
  pplug-netman-schema lp-connection-editor lpplug-volumepulse lpplug-bluetooth lpplug-ejecter \
  pplug-ejecter-data lpplug-cpu lpplug-clock lpplug-batt pix-theme gtk2-engines-clearlookspix rpd-icons \
  rpd-wallpaper fonts-piboto; do
  if installed "$p"; then packages+=("$p"); fi
done
if [ -e "$STATE/had-openbox" ]; then
  # Openbox was here before: go back to Debian's build.
  apt-get update -q
  restore=()
  for p in openbox libobrender32v5 libobt2v5; do
    v=$(apt-cache madison "$p" | awk '{print $3}' | grep -v rpt | head -n 1)
    [ -z "$v" ] || restore+=("$p=$v")
  done
else
  for p in openbox libobrender32v5 libobt2v5; do
    if installed "$p"; then packages+=("$p"); fi
  done
fi
[ ${#packages[@]} = 0 ] || apt-get purge -y -q "${packages[@]}"
if [ -n "${restore[*]:-}" ]; then
  apt-get install -y -q --no-install-recommends --allow-downgrades "${restore[@]}"
fi

rm -rf "$STATE"
systemctl daemon-reload || true
cat <<EOF

PIXEL Classic is removed. Debian packages it pulled in are still here; to
review and remove the ones nothing else needs, run: sudo apt autoremove
Your own settings are still in ~/.config (lxpanel-pi, lxsession, pcmanfm,
lxterminal, openbox).
EOF
