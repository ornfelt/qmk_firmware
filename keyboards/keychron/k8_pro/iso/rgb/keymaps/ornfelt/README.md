# Keychron K8 Pro (ISO, RGB): ornfelt keymap

This keymap is Keychron's `via` keymap with two fixes:

1. Esc and Caps Lock are swapped.
2. A space press that comes right after a space release is ignored, so space no longer types twice.

All custom files are in this folder, `keyboards/keychron/k8_pro/iso/rgb/keymaps/ornfelt/`. Keychron's own
files are not changed, so merging Keychron's updates does not cause conflicts.

| File | What it is |
| --- | --- |
| `keymap.c` | The layout (with the Esc / Caps Lock swap) and the space filter |
| `rules.mk` | Turns on VIA, the protocol Keychron Launcher uses to change the layout |
| `tools/space_log.sh` | Logs the timing of every space press and release (Linux), to find double presses |
| `README.md` | This file |

## Quick reference

Run these in the repo root, `$code_root_dir/dev/c/qmk_firmware`:

```bash
qmk compile    # build the firmware
qmk flash      # build, wait until the keyboard is in flash mode, then flash it
keyboards/keychron/k8_pro/iso/rgb/keymaps/ornfelt/tools/space_log.sh    # log space timings
```

`qmk compile` and `qmk flash` without arguments only work after the one-time setup below (step 5, `qmk config`).

## Fix 1: Esc and Caps Lock swapped

- The key in the Caps Lock position sends Esc.
- The top-left key (the Esc keycap) sends Caps Lock.
- Both base layers have the swap: `MAC_BASE` and `WIN_BASE` (the Mac / Windows switch on the keyboard picks one).
  The Fn layers are unchanged.

Why in the firmware: before, the swap was set in Keychron Launcher. Launcher saves the layout on the keyboard, not
in the firmware, so a factory reset loses it, and so does flashing a firmware built on another day (see "After
flashing"). In `keymap.c` the swap is the default that the keyboard always comes back to.

Flash mode is not affected: it checks the top-left key's position, not what the key sends.

## Fix 2: space typed twice

### What happened

Space sometimes typed two spaces for one press. `tools/space_log.sh` caught one on 2026-12-21 (USB cable):

```
07:38:57.319  press    223.0 ms after release
07:38:57.442  release  held   123.0 ms
07:38:57.454  press     12.0 ms after release  <-- press soon after release (chatter / bounce?)
07:38:57.462  release  held     8.0 ms
```

Space was let go after a normal 123 ms press. 12 ms later the spacebar's contacts closed again for 8 ms, and the
keyboard sent that as a second space. This is a release bounce, a kind of key chatter. The cause is mechanical:
the switch or the spacebar.

### The fix

`process_record_user` in `keymap.c` ignores a space press that comes less than `SPACE_CHATTER_MS` (40 ms) after
the last space release. It ignores that press's release too. Every release starts the 40 ms again, so a bounce
that closes the contacts several times is ignored as a whole.

- 40 ms is more than 3 times the 12 ms bounce. In a test of about 100 fast real taps, the shortest time from a
  release to the next press was 84 ms, so real presses are not dropped.
- Only space is filtered. All other keys keep the stock debounce, QMK's default of 5 ms (`sym_defer_g`).
- It works on the cable and over Bluetooth. Keychron's Bluetooth code (`keyboards/keychron/bluetooth/bluetooth.c`)
  calls `process_record_user` first in both modes.

### Why not a longer debounce

Debounce is the time the keyboard waits for a key's contacts to settle before it trusts a change. QMK's `DEBOUNCE`
setting is one value for every key.

- A 10 ms debounce with `asym_eager_defer_pk` (a press is sent at once, a release only after the key stayed up for
  10 ms) would not catch this bounce: the key stayed up for 12 ms before it closed again.
- A 20 ms debounce would catch it, but then every key release is sent 20 ms late. If you let go of Shift and press
  the next letter within those 20 ms, the computer still sees Shift held and types "HEllo".

### If space still types twice

1. Run `tools/space_log.sh` while you type, and note the time when it happens.
2. If the flagged press is 40 ms or more after the release, raise `SPACE_CHATTER_MS` in `keymap.c` (for example to
   60), then build and flash again. Keep it well under 84 ms, the fastest real double tap measured.
3. If nothing is flagged at that time, the extra space did not come from the keyboard.
4. If the bounce gets worse over time, replace the space switch (the switches are hot-swap).

## Logging space timings: tools/space_log.sh

The script logs every press and release of one key on the K8 Pro, with times, to `~/space_log.txt`. Run it in a
spare terminal while you type normally. Ctrl+C stops it and prints a summary.

It marks two kinds of event with `<--` and also prints them in its terminal:

- A press less than 60 ms after a release. A real second press is slower, so this is the key bouncing.
- A press held as long as X's key repeat delay (660 ms by default, read from `xset q`). X then types a second
  character on its own.

```bash
tools/space_log.sh                    # log space to ~/space_log.txt
tools/space_log.sh /tmp/space.txt     # log to another file (also: -o /tmp/space.txt)
tools/space_log.sh -k key_enter       # watch another key
tools/space_log.sh -g 80 -l 500       # flag presses < 80 ms after a release and holds >= 500 ms
tools/space_log.sh -d                 # print the shell command instead of running it
```

- It needs Linux, `evtest`, and read access to `/dev/input`: your user must be in the `input` group (check with
  `id -nG`).
- It finds the keyboard by its name ("K8 Pro"). On the cable the keyboard shows up as two keyboard devices; the
  script watches both, so it does not matter which one sends the key.
- Over Bluetooth it should find the keyboard the same way (not tested yet).
- Restart it after switching between cable and Bluetooth, because the device numbers change.
- On Windows it does not work: `evtest` is Linux only.

## One-time setup (Linux)

This was done on this PC on 2026-12-21 (Debian 13). On another PC:

```bash
# 1. Tools: ARM compiler and C library, flash tool, key event tool, pipx
sudo apt install gcc-arm-none-eabi libnewlib-arm-none-eabi dfu-util evtest pipx
pipx install qmk

# 2. Clone the fork (only Keychron's wireless branch) and add Keychron as upstream
git clone --branch bluetooth_playground --single-branch https://github.com/ornfelt/qmk_firmware.git "$code_root_dir/dev/c/qmk_firmware"
cd "$code_root_dir/dev/c/qmk_firmware"
git remote add -t bluetooth_playground upstream https://github.com/Keychron/qmk_firmware.git

# 3. Python packages this branch needs (into qmk's own environment), then the submodules (ChibiOS etc.)
pipx runpip qmk install -r requirements.txt
make git-submodule

# 4. Let your user flash without sudo
sudo cp util/udev/50-qmk.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules && sudo udevadm trigger

# 5. Make plain `qmk compile` / `qmk flash` use this clone, keyboard and keymap
qmk config user.qmk_home="$PWD" user.keyboard=keychron/k8_pro/iso/rgb user.keymap=ornfelt
```

Do step 3 in this order: without the Python packages, `make git-submodule` stops and asks for them.

### What the setup installs and changes

On this PC it was all done on 2026-12-21. `make`, `git` and `python3` were already installed; the setup needs them too.

System packages (step 1, `apt`):

| Package | Needed for |
| --- | --- |
| `gcc-arm-none-eabi` | Compiling: the ARM C compiler for the keyboard's chip (STM32L432) |
| `libnewlib-arm-none-eabi` | Compiling: the C library for that compiler |
| `dfu-util` | Flashing: writes the firmware to the keyboard in flash mode |
| `evtest` | Only `tools/space_log.sh`: reads the key events |
| `pipx` | Installing the `qmk` CLI in its own Python environment |

apt also installs their dependencies by itself. On this PC that was `binutils-arm-none-eabi`,
`libstdc++-arm-none-eabi-dev`, `libstdc++-arm-none-eabi-newlib` and `libnewlib-dev` (compiler), `python3-venv`,
`python3.13-venv`, `python3-pip-whl`, `python3-setuptools-whl`, `python3-userpath` and `python3-click` (pipx), and
`evemu-tools` and `libevemu3t64` (evtest).

Python packages (steps 1 and 3) go into qmk's own environment, `~/.local/share/pipx/venvs/qmk`, not into the
system Python:

- `pipx install qmk` installs the `qmk` CLI (1.2.0 on this PC).
- `pipx runpip qmk install -r requirements.txt` adds the packages this branch needs: `appdirs`, `argcomplete`,
  `colorama`, `dotty-dict`, `hid`, `hjson`, `jsonschema`, `milc`, `pygments`, `pyserial`, `pyusb` and `pillow`
  (plus their own dependencies).

Files changed outside the repo:

| File | Step | What it does |
| --- | --- | --- |
| `/etc/udev/rules.d/50-qmk.rules` | 4 | QMK's rules that let your user flash without sudo |
| `~/.config/qmk/qmk.ini` | 5 | Makes plain `qmk compile` / `qmk flash` use this clone, keyboard and keymap |

Windows (not tested): QMK's Windows setup is QMK MSYS, where the same `qmk` commands should work. You can also
build on Linux and flash the `.bin` file with QMK Toolbox.

## Build

```bash
cd "$code_root_dir/dev/c/qmk_firmware"
qmk compile
```

Without the step 5 defaults: `qmk compile -kb keychron/k8_pro/iso/rgb -km ornfelt`, or
`make keychron/k8_pro/iso/rgb:ornfelt`.

A good build has no warnings and ends like this:

```
Creating binary load file for flashing: .build/keychron_k8_pro_iso_rgb_ornfelt.bin   [OK]
Copying keychron_k8_pro_iso_rgb_ornfelt.bin to qmk_firmware folder                 [OK]
(Firmware size check does not yet support STM32L432; skipping)
```

The firmware file is `keychron_k8_pro_iso_rgb_ornfelt.bin` in the repo root (git ignores it). The last line is
normal.

Keychron's stock firmware, to compare with or to go back to: `qmk compile -km via`.

## Flash

1. Connect the USB cable.
2. Run `qmk flash` in the repo root. It builds, then waits for the keyboard:
   ```
   Bootloader not found. Make sure the board is in bootloader mode. See https://docs.qmk.fm/#/newbs_flashing
    Trying again every 0.5s (Ctrl+C to cancel)......
   ```
3. Put the keyboard in flash mode (also called bootloader mode or DFU mode):
   1. Set the mode switch on the keyboard to Off.
   2. Hold down the top-left key (the Esc keycap).
   3. Set the mode switch to Cable. Keep holding the key for about a second, then let go.
4. `qmk flash` finds the keyboard and writes the firmware with `dfu-util`. When it is done, the keyboard restarts
   and types again. If it does not restart, set the mode switch to Off and back to Cable.

Good to know:

- Holding the top-left key at power-on also erases the keyboard's saved settings (RGB mode, brightness, the
  Launcher layout) before it enters flash mode (`quantum/bootmagic/bootmagic_lite.c`). To keep the RGB settings,
  use the reset button instead: take off the spacebar keycap, and hold the button under it in step 3.2 instead of
  the key. (The layout is reset by the new firmware anyway, see "After flashing".)
- To check that the keyboard is in flash mode: `lsusb | grep -i 0483:df11` shows a line. In normal mode, `lsusb`
  shows `3434:0281 Keychron Keychron K8 Pro` instead.
- To flash a `.bin` file without qmk (for example one built on another PC), put the keyboard in flash mode, then:
  ```bash
  dfu-util -d 0483:DF11 -a 0 -s 0x08000000:leave -D keychron_k8_pro_iso_rgb_ornfelt.bin
  ```
  These are the arguments `qmk flash` uses for this chip (`platforms/chibios/bootloader.mk`).
- If a flash goes wrong, flash again. The reset button under the spacebar starts the chip's built-in flash mode, so
  it should work even when the firmware does not run (not tried yet).

## After flashing: test checklist

- The layout from Keychron Launcher is replaced by the one in `keymap.c`. VIA keeps the saved layout only while the
  firmware's build date stays the same (`quantum/via.c`): a firmware built on another day resets it to `keymap.c`.
  Redo any other changes you had made in Launcher.
- The Caps Lock position types Esc, and the top-left key turns Caps Lock on and off. Check with the Mac / Windows
  switch in both positions.
- Run `tools/space_log.sh` while you type normally. The bounce should not reach the computer any more, so nothing
  should be flagged.
- Do the same over Bluetooth.
- Check that Keychron Launcher still connects (not tested yet).

## Getting Keychron's updates

```bash
git fetch upstream
git merge upstream/bluetooth_playground
make git-submodule    # in case the merge moved the submodules
qmk compile
```

`/fork-upstream-merge` with this repo's dir does the same. This keymap only adds files in its own folder, so the
merges should not conflict.

## Factory reset and going back to stock

- Factory reset: hold Fn + J + Z for 3 seconds. It resets all saved settings to the firmware's defaults, so the
  layout goes back to `keymap.c`. It also factory-resets the Bluetooth module (`ckbt51_factory_reset()` in
  `keyboards/keychron/bluetooth/factory_test.c`), so expect to pair your devices again.
- Keychron's stock firmware: `qmk flash -km via` builds and flashes Keychron's `via` keymap from this repo.
