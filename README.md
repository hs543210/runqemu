QEMU/KVM virtual machine launcher for local use. Supports Linux (amd64) and macOS (arm64) hosts.

---

## macOS ARM64 Setup

### Requirements

- macOS on Apple Silicon
- Homebrew

### 1. Build QEMU with required features

The stock Homebrew QEMU is missing SPICE, vmnet, and usbredir. Install dependencies and build from source:

    brew install spice-protocol spice-server usbredir

Edit the Homebrew formula:

    HOMEBREW_NO_INSTALL_FROM_API=1 brew edit qemu

In the `depends_on` block add:

    depends_on "spice-server"
    depends_on "usbredir"

In the `def install` block, in the `args = %W[` section add:

    --enable-spice
    --enable-usb-redir
    --enable-vmnet

And change `--disable-guest-agent` to `--disable-guest-agent` (leave disabcp /opt/homebrew/Cellar/socket_vmnet/1.2.2/share/doc/socket_vmnet/launchd/io.github.lima-vm.socket_vmnet.bridged.en0.plist \
        /Library/LaunchDaemons/

    sudo sed -i '' \
        's|/opt/socket_vmnet/bin/socket_vmnet|/opt/homebrew/bin/socket_vmnet|g' \
        /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.bridged.en0.plist

    sudo mkdir -p /var/log/socket_vmnet

    sudo launchctl load -w \
        /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.bridged.en0.plist

Verify the socket is running:

    ls /var/run/socket_vmnet.bridged.en0

This provides bridged networking on en0 (WiFi). The guest receives a DHCP address on your LAN.
socket_vmnet starts automatically at boot.

Note: if you upgrade socket_vmnet via brew, re-run the symlink commands with the new version path.
Note: if you switch to a different network interface (e.g. ethernet), update the plist and
macos-arm64.debian.cfg accordingly.

### 3. EFI vars firmware

On first run, runvm automatically seeds the EFI vars file from the Homebrew QEMU install:

    firmware/macos-arm64/QEMU_VARS.fd

This file is gitignored and lives only on the local machine. Do not commit it.

If the file ends up owned by root (e.g. after a sudo run), fix it:

    sudo chown $USER firmware/macos-arm64/QEMU_VARS.fd
    chmod 644 firmware/macos-arm64/QEMU_VARS.fd

### 4. Disk images

Disk images live outside the repo:

    /Users/hs/disks/macos-arm64/debian.qcow2

To import an existing disk (e.g. from UTM), convert it first:

    qemu-img convert -f qcow2 -O qcow2 input.qcow2 \
        /Users/hs/disks/macos-arm64/debian.qcow2

After import, boot once and fix EFI boot entries inside the guest:

    efibootmgr --create \
      --disk /dev/vda \
      --part 2 \
      --label "debian" \
      --loader "\\EFI\\debian\\grubaa64.efi"

### 5. Running a VM

    ./runvm -t macos-arm64 -g debian

No sudo required. The VM window opens via the native macOS Cocoa display.

To install from ISO:

    ./runvm -t macos-arm64 -g debian -i

### 6. Guest setup (Debian)

After first boot, install guest utilities:

    sudo apt install spice-vdagent qemu-guest-agent xrdp openssh-server
    sudo systemctl enable --now spice-vdagent qemu-guest-agent xrdp ssh

- spice-vdagent: clipboard sync and display resize
- qemu-guest-agent: clean shutdown, guest info
- xrdp: RDP access for a resizable window (connect via Microsoft Remote Desktop on macOS)
- openssh-server: SSH access

### 7. Networking Modes

The setup supports three networking modes. **Note:** Only one `socket_vmnet` service should be loaded at a time.

#### A. Bridged Mode (Default)

Guest gets a real LAN IP on your network (e.g., `10.102.42.x`). Reachable from all devices on your physical network.

- **Config (`macos-arm64.debian.cfg`):**
    ```ini
    [netdev "net0"]
      type = "socket"
      fd = "3"
    ```
- **Enable Service:**
    ```bash
    # 1. Unload any other socket_vmnet service
    sudo launchctl unload /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.plist 2>/dev/null
    
    # 2. Load bridged service
    sudo cp /opt/homebrew/Cellar/socket_vmnet/1.2.2/share/doc/socket_vmnet/launchd/io.github.lima-vm.socket_vmnet.bridged.en0.plist \
        /Library/LaunchDaemons/
    sudo sed -i '' 's|/opt/socket_vmnet/bin/socket_vmnet|/opt/homebrew/bin/socket_vmnet|g' \
        /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.bridged.en0.plist
    sudo launchctl load -w /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.bridged.en0.plist
    ```

#### B. Shared Mode

Guest gets a private IP (e.g., `192.168.2.x`). Not directly visible to your LAN, but isolated and faster for local dev work.

- **Config (`macos-arm64.debian.cfg`):**
    ```ini
    [netdev "net0"]
      type = "socket"
      fd = "3"
    ```
- **Enable Service:**
    ```bash
    # 1. Unload bridged service
    sudo launchctl unload /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.bridged.en0.plist 2>/dev/null
    
    # 2. Load shared service
    sudo cp /opt/homebrew/Cellar/socket_vmnet/1.2.2/share/doc/socket_vmnet/launchd/io.github.lima-vm.socket_vmnet.plist \
        /Library/LaunchDaemons/
    sudo sed -i '' 's|/opt/socket_vmnet/bin/socket_vmnet|/opt/homebrew/bin/socket_vmnet|g' \
        /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.plist
    sudo launchctl load -w /Library/LaunchDaemons/io.github.lima-vm.socket_vmnet.plist
    ```

#### C. User Mode (No socket_vmnet)

Simplest option. No external services required. Guest is behind QEMU NAT.

- **Config (`macos-arm64.debian.cfg`):**
    ```ini
    [netdev "net0"]
      type = "user"
      hostfwd = "tcp::2222-:22"
      hostfwd = "tcp::3389-:3389"
    ```
- **Usage:**
    Simply stop the `socket_vmnet` service (`sudo launchctl unload ...`) and run the VM normally. Connect to services via `localhost`.

*Note: `host-macos-arm64.sh` must use the socket path matching the active `socket_vmnet` mode:*
- *bridged:* `/var/run/socket_vmnet.bridged.en0`
- *shared:* `/var/run/socket_vmnet`

*If switching modes, update the socket path in `host-macos-arm64.sh` accordingly.*

Examples:

    ./runvm -t macos-arm64 -g debian
    SOCKET_VMNET_SOCK=/var/run/socket_vmnet ./runvm -t macos-arm64 -g debian
    SOCKET_VMNET_SOCK=/var/run/socket_vmnet.bridged.en0 ./runvm -t macos-arm64 -g debian
---

Note: socket_vmnet_client in host-macos-arm64.sh automatically detects whether shared or bridged is running by checking which socket exists.

### 8. Connecting to the guest

The guest gets a real LAN IP via bridged networking. Find it:

    # From inside the guest
    ip addr show

    # From macOS
    arp -an

Then connect:

    ssh hs@<guest-ip>

Or use RoyalTSX (resizes best) or MS Windows App (free, AppStore) at <guest-ip>:3389 for a full desktop w' clipboard and basic window resize.

---

## QEMU monitor

When the VM is running, the terminal shows the QEMU monitor prompt:

    (qemu)

Useful commands:

    (qemu) info network        # show network info and guest IP
    (qemu) system_powerdown    # ACPI clean shutdown
    (qemu) quit                # force quit
    (qemu) screendump out.ppm  # screenshot

---

## QMP socket

A QMP socket is created at /tmp/qemu-macos-arm64-<guest>.qmp.sock for scripted control:

    echo '{"execute":"qmp_capabilities"}{"execute":"query-status"}' | \
        socat - UNIX-CONNECT:/tmp/qemu-macos-arm64-debian.qmp.sock

---

## Linux AMD64 Setup

The Linux host path uses KVM and SPICE. See host-linux-amd64.sh and linux-amd64.base.cfg.
The original workflow used runwin11 for Windows 11 with hugepages, tap networking, and cgroup
pinning. See legacy/runwin11 for reference.

---

## Repository layout

    runvm                        # main launcher
    common.sh                    # shared shell helpers
    host-macos-arm64.sh          # macOS ARM64 host logic
    host-linux-amd64.sh          # Linux AMD64 host logic
    macos-arm64.base.cfg         # base devices for all macOS guests
    macos-arm64.base.inst.cfg    # install-mode overrides for macOS
    macos-arm64.debian.cfg       # Debian guest config (macOS)
    macos-arm64.debian.inst.cfg  # Debian install media config (macOS)
    linux-amd64.base.cfg         # base devices for all Linux guests
    linux-amd64.base.inst.cfg    # install-mode overrides for Linux
    linux-amd64.win11.cfg        # Windows 11 guest config (Linux)
    linux-amd64.win11.inst.cfg   # Windows 11 install config (Linux)
    firmware/macos-arm64/        # EFI vars (gitignored, seeded on first run)
    firmware/linux-amd64/        # OVMF firmware for Linux guests (gitignored)
    disks/                       # disk images (gitignored)
    iso/                         # install ISOs (gitignored)
    legacy/                      # old scripts kept for reference



