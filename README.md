# pixel-classic-debian

The 2016 Raspberry Pi **PIXEL** desktop on a modern Debian 13 (trixie) PC.

It installs as a separate login session called **PIXEL Classic**. If you
already have GNOME or another desktop, it stays installed and unchanged.

## Installing Debian first

Starting from an empty machine? Use the Debian 13 **netinst** image from
[debian.org](https://www.debian.org/distrib/netinst), with a network cable
plugged in if you can. Most of the installer's defaults are fine, except:

- **Domain name:** leave it blank on a home network.
- **Root password:** leave it blank, so your user gets `sudo`.
- **Partitioning:** "Guided - use entire disk" erases everything on that disk.
- **Software selection:** untick "Debian desktop environment" and every
  desktop. Keep "standard system utilities". "SSH server" is optional.

Debian then starts to a text login. Log in there and carry on below.

## Install

On a Debian 13 system:

```sh
sudo apt install git curl      # with a root password: su -c "apt install git curl"
git clone https://github.com/chrsw/pixel-classic-debian.git
cd pixel-classic-debian
./install.sh
```

Then reboot. PIXEL Classic is preselected; the session picker on the login
screen switches back to anything else you have.

If the machine has no graphical login yet, the installer adds LightDM with the
PIXEL login screen. To get that login screen in place of GDM or another one:

```sh
./install.sh --greeter
```

`./install.sh --help` lists the other options. To update, `git pull` and run
the installer again. `./uninstall.sh` removes it.

## What you get

| Part | Source |
| --- | --- |
| Icons | `pix-icons` 0.4 (Nov 2016), with the 2018 set filling gaps |
| GTK 2 and window border themes, menu button | `raspberrypi-ui-mods`, Dec 2016 |
| GTK 3 theme | Raspberry Pi's `pix-theme`, plus fixes in `PiX-Classic/gtk-3.0/gtk.css` |
| Session, panel, menu, window and desktop settings | Dec 2016 files, adapted, in `rootfs/etc/xdg/pixel-classic` |
| Wallpapers and font | `rpd-wallpaper`, `fonts-piboto` |
| Rounded window corners | Raspberry Pi's patched Openbox |
| Panel | Raspberry Pi's `lxpanel-pi`, which works with NetworkManager, PipeWire and BlueZ |

Applications come from Debian; edit `packaging/apps.list` to change them.

## How it works

`install.sh` downloads the files in `packaging/archive.list` from
archive.raspberrypi.org, checks each against its SHA-256, builds a
`pixel-classic-desktop` package from `rootfs/`, and installs everything with
apt. No package source is added, and apt is told to stop rather than remove
anything. The Raspberry Pi packages therefore do not receive automatic updates;
updating means changing `archive.list`.

Four of the packages are adjusted on the way:

- `gtk2-engines-clearlookspix`: a dependency that Debian has since renamed.
- `lpplug-netman`: uses a private copy of Raspberry Pi's `libnma`. Installing
  that library normally would force GNOME Settings to be removed.
- `lpplug-cpu`: shows `0%` instead of `C: 0`.
- `lpplug-batt`: shows a full battery on mains power as charged, not discharging
  (see `packaging/battery-status.c`).

To customise, copy a file from `/etc/xdg/pixel-classic/` to the same place
under `~/.config/`. LXTerminal and the desktop settings are copied there at
first login.

## Optional: larger window buttons

The minimise, maximise and close buttons are 8 pixels wide, as in 2016.
Raspberry Pi's later theme includes a 14 pixel set that fits the same title
bar. To use it for your account only, run this without `sudo`:

```sh
mkdir -p ~/.themes/PiX-Classic-Large ~/.config/openbox
cp -r /usr/share/themes/PiX-Classic/openbox-3 ~/.themes/PiX-Classic-Large/
for f in /usr/share/themes/PiX/openbox-3/*_l.xbm; do
  cp "$f" ~/.themes/PiX-Classic-Large/openbox-3/"$(basename "$f" _l.xbm)".xbm
done
cp -n /etc/xdg/pixel-classic/openbox/lxde-pi-rc.xml ~/.config/openbox/
sed -i 's|<name>PiX-Classic</name>|<name>PiX-Classic-Large</name>|' ~/.config/openbox/lxde-pi-rc.xml
```

Then log out and back in. You now have your own copy of the window settings and
keyboard shortcuts, so later changes to those in this repository will not reach
your account.

To go back, run this and log in again. It also discards any other changes you
made to that settings file:

```sh
rm -r ~/.themes/PiX-Classic-Large ~/.config/openbox/lxde-pi-rc.xml
```

## Differences from 2016

- The volume control also shows a microphone button when there is a microphone.
- The active window's taskbar button is not drawn pressed in; the current panel
  no longer marks it.
- The menu has no search box, but typing while it is open starts a search.
- Laptops get a battery indicator, working volume and brightness keys, and
  tap-to-click. The 2016 desktop had none of these set up.
- The Wolfram and Mathematica launchers are left out; they are only for the Pi.
- Apps use GTK 3 now, so some spacing differs by a pixel or two.
- GTK 4 / libadwaita apps ignore themes and look like they do in GNOME.

amd64 is tested, including on a ThinkPad T480s. arm64 packages are listed but
have not been tested.

- Chromium draws its own title bar. For the blue PIXEL one, right-click the tab
  strip and choose "Use system title bar and borders".

## Troubleshooting

**The network icon shows red crosses, but the network works.** Debian installed
without a desktop configures the network in `/etc/network/interfaces`, and
NetworkManager leaves those connections alone. Comment out the lines for your
network card there (keep the `lo` ones) and reboot to let the panel manage it.
For Wi-Fi, have the password ready, as you will need to join again.

## Background documents

`docs/screenshots/` has the 2016 screenshots this project is compared against.

`docs/Original Raspbian PIXEL on Debian.md` is the AI-generated research the
project started from. **Do not follow it as instructions:** parts of it are
wrong, and some steps can break the login screen or remove GNOME Settings.
Where it disagrees with the files in this repository, trust the files.

## Licence

The files in `rootfs/` derived from `raspberrypi-ui-mods` are GPL-2+, copyright
2015-2016 Simon Long; see `NOTICE`. Everything else here is under `LICENSE`.
Raspberry Pi is a trademark of Raspberry Pi Ltd, which has no connection with
this project.
