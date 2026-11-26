# Debian 13 automated installer

Build a custom Debian 13 (Trixie) amd64 installer ISO from a stock netinst or installer DVD image. The builder embeds a Debian Installer preseed and a post-install script, then adds an **Automated install** entry to the BIOS and UEFI menus.

The automated installer uses guided LVM partitioning, creates the configured user, and can connect to a WPA-Personal Wi-Fi network. The post-install script configures NetworkManager Wi-Fi, installs GNOME and desktop applications, and sets up development tools including Node.js, Docker, and VSCodium.
## IMPORTANT:
**The user password and the wifi password will be unencrypted and recoverable from the resulting ISO files, so use at your own risk.**

## Installed packages
The following packages are automatically installed.

### From Debian repo:
- curl, sudo, wget, ca-certificates-gnupg, gnome, chromium, flatpak, gnome-software-plugin-flatpak, git, gimp, inkscape, audacity

### From other repos:
- Proton VPN GUI (from official proton repo)
- NodeJs: latest from nodesource
- Docker Engine (from official docker debian repo)
- VS Codium (from official vscodium apt repo)

### Flatpak:
- Microsoft Edge

### NPM global packages
- yarn
- @openai/codex

## Dependencies

These are required for running build-iso.sh.

- Linux with Bash, Python 3.9 or later, OpenSSL with SHA-512 password hashing support, and `xorriso`.
- A Debian 13 amd64 netinst or installer DVD ISO.
- Enough free disk space for the input and generated ISO.
- Internet access during installation for Debian packages and the additional software fetched by the post-install script. Wi-Fi installation requires an adapter supported by Debian Installer.

On Debian, install the build tools with:

```sh
sudo apt-get update
sudo apt-get install bash python3 openssl xorriso
```

## Configure and build

1. Copy the example credentials file if you do not already have a `secrets.env`:

   ```sh
   cp -n secrets.env.example secrets.env
   chmod 600 secrets.env
   ```

2. Edit `secrets.env` beside `build-iso.sh`. Keep the example's `KEY='value'` format and fill in all five fields.

   | Variable | Value |
   | --- | --- |
   | `MAIN_USER_FULL` | Full name for the installed account |
   | `MAIN_USER` | Lowercase Debian login name |
   | `MAIN_PW` | Login password, embedded in the preseed as a salted hash |
   | `WIFI_SSID` | Wi-Fi network name |
   | `WIFI_PASSWORD` | WPA-Personal passphrase or 64-digit hexadecimal key |

3. Run the builder with the path to your ISO:

   ```sh
   ./build-iso.sh /path/to/debian-13-amd64-netinst.iso
   ```

   The builder writes `debian-13-amd64-netinst-autoinstall.iso` beside the input. To choose a different output path, pass it as the second argument:

   ```sh
   ./build-iso.sh /path/to/debian-13-amd64-netinst.iso ./custom-debian.iso
   ```

   The builder preserves the input ISO and refuses to overwrite an existing output path. The generated ISO contains recoverable Wi-Fi credentials. Keep it private.

## Boot and install

1. Attach the generated ISO to a VM as a virtual optical disc, or write it as a disk image to a USB drive. Writing the image erases the USB drive.
2. Boot from the installation media and select **Automated install**. The standard Debian boot entry remains the default.
3. Use a disposable VM disk for the first run. Guided partitioning can erase the selected installation disk. After installation, remove the installation media and boot the installed system.
