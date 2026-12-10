# G7 Pro firmware 2.55 extras (opt-in)

Measured on a GameSir G7 Pro Shadow Ember: pad firmware **2.55**, dongle
firmware **1.57** (`3537:109b` cable, `3537:109c` dongle). These files are
installed by the packages but **not enabled**: they change how Linux treats
GameSir controllers, and other GameSir pads (e.g. a G7 SE in Xbox mode) rely on
the default behaviour to play.

## What goes wrong without them

1. **Cable (`109b`) fails to enumerate**: `can't read configurations, error -110`,
   then the pad falls back to its HID game identity `1022`.
   Fix: kernel parameter `usbcore.quirks=3537:109b:r`.
2. **xpad kicks the pad out of configuration**: xpad binds the vendor-class
   interface and its GIP start-up (power on / LED on / auth done, plus
   `SET_INTERFACE(1,0)`) moves the pad to its game identity (`1022`, `6700`,
   `6701`) about 2 ms after it connects. No application can claim it first.
   Fix: `81-gamesir-no-xpad.rules` keeps xpad off **GameSir's** vendor-class
   interfaces only. Other Xbox controllers still load xpad. (The G7's "Xbox 360"
   identity, `109b` with `ff/5d`, is a sleep/transition state on this firmware;
   letting xpad load there kept it loaded and blocked configuration later.)
3. **Without xpad the pad stays in configuration mode**, which games can't use.
   Fix: `71-gamesir-g7-game-mode.rules` runs `g7-game-mode`, which sends the
   same start-up when the pad connects, unless Deadband is configuring it
   (Deadband keeps `$XDG_RUNTIME_DIR/deadband-g7-config.lock`). Deadband also
   does this itself when you release the pad or quit.

## Enable

```sh
# 1. kernel parameter (GRUB example; use your bootloader's equivalent)
sudo sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="/&usbcore.quirks=3537:109b:r /' /etc/default/grub
sudo grub-mkconfig -o /boot/grub/grub.cfg      # Fedora: grub2-mkconfig -o /boot/grub2/grub.cfg

# 2. udev rules
sudo install -Dm644 /usr/share/deadband/extras/g7pro-fw255/71-gamesir-g7-game-mode.rules /etc/udev/rules.d/
sudo install -Dm644 /usr/share/deadband/extras/g7pro-fw255/81-gamesir-no-xpad.rules     /etc/udev/rules.d/
sudo udevadm control --reload
sudo rmmod xpad 2>/dev/null; true
```

Reboot (for the kernel parameter), then:

- **Play**: just turn the controller on (cable or dongle).
- **Configure**: open Deadband **first**, then connect the controller (or turn
  it off and on on the dongle).
- **Keyboard/mouse binds**: only through the **dongle**, only on a profile the
  controller is **not** running (a keyboard bind on the running profile makes
  the dongle go straight to game mode). Deadband writes them one per USB
  session; it reconnects by itself.
- **Back to games** after configuring: quit Deadband (cable), or quit and turn
  the controller off and on (dongle).

If another Xbox controller loaded xpad, the G7 can't be configured until
`sudo rmmod xpad` (playing is unaffected).

### NixOS

```nix
boot.kernelParams = [ "usbcore.quirks=3537:109b:r" ];
services.udev.packages = [
  (pkgs.writeTextDir "lib/udev/rules.d/81-gamesir-no-xpad.rules" ''
    ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", ATTRS{idVendor}=="3537", ATTR{bInterfaceClass}=="ff", RUN="${pkgs.coreutils}/bin/true"
  '')
  # plus 71-gamesir-g7-game-mode.rules pointing at g7-game-mode (needs
  # python3 and libusb1 in the script's environment)
];
```

Do **not** use `boot.blacklistedKernelModules = [ "xpad" ]`: udev's module
autoload ignores the modprobe blacklist on NixOS (tested).
