# arch-redeploy

`arch-redeploy` guides an x86_64 Linux server through a remotely recoverable
redeploy to official Arch Linux. Its `arch-redeploy` command is the single
state-aware entrypoint: it verifies the network, packages, and recovery path
before disk erasure, then keeps a persistent recovery environment until the new
Arch system passes its first-boot checks.

> [!CAUTION]
> The recovery installer eventually erases the selected disk and every
> partition on it. Keep provider-console access available and use a disposable
> machine for the first end-to-end tests.

## Before you begin

Make an external backup of anything you need to keep. This tool does not create
or restore backups.

The source system must:

- run x86_64 Linux with systemd or OpenRC;
- have Secure Boot disabled;
- run from a normal disk-backed root, not a container or live tmpfs system;
- have exactly one physical disk behind `/`, with `/boot` and the mounted EFI
  system partition on that same disk; and
- have at least 8 GiB of disk and 512 MiB of RAM. The prepared payload may
  require more, and the review shows the calculated requirements.

BIOS and writable UEFI firmware are supported. The target must already have a
readable DOS or GPT partition table with at least one partition so its identity
can be captured and checked before erasure.

Source distributions using `apt-get`, `dnf` or `yum`, `zypper`, `apk`, or
`pacman` are recognized. Preparation reports distro-specific commands for
missing dependencies but never invokes the source package manager itself.
Copy the complete checkout, including `scripts/source-rollback.sh` and `assets/`.
Preparation requires permission to create a private mount namespace with
util-linux `unshare`. It refuses to archive or remove a workspace containing
live mounts.

Windows, ARM, encrypted target layouts, RAID or multipath roots, custom or
preserved partitions, bonds, bridges, VLAN default routes, and full-disk backup
or restoration are out of scope.

## Run the guided redeploy

Run the same command to start or resume:

```bash
sudo ./arch-redeploy
# On doas-based systems such as Alpine:
doas ./arch-redeploy
```

There are no stage-named commands to remember. Each invocation returns to the
current item:

```text
Arch redeploy progress - stage 2 of 9

   1. Inspect system and capture plan
 > 2. Build and verify installer
   3. Review redeploy plan
   4. Arm one-shot boot and reboot
      -------- reboot boundary --------
   5. Revalidate disk, network, and payload
      ---- disk erasure begins here ----
   6. Create Arch layout and persistent recovery
   7. Install and configure Arch
   8. Validate target and reboot
   9. Verify first boot and remove recovery
```

Before scheduling a reboot, the tool checks the host and target disk, captures
the administrator and network settings, verifies its installer and Arch
payload, and shows the complete plan for review. It prefers a complete offline
payload so package downloads are not required after erasure. If this build fails, inspect the workspace from another terminal,
retry with the same package cache, or stop and resume later. Choosing online
fallback asks for consent before checking every package and signature on
two mirrors. The review identifies this mode explicitly. A source that needs a proxy or custom CA must use the offline payload.

Declining the review pauses safely. Run the bare command again to return to the
same review. Continuing requires both an ordinary confirmation and an exact
`REDEPLOY /dev/...` confirmation before the one-shot recovery boot is armed.

## Prepare from a configuration file

For repeatable preparation, use `sudo ./arch-redeploy --config server.toml`.
This optional mode needs Python 3.11 or newer with `tomllib` on the source.
It requires a fresh operation, a disk that resolves to the current root disk,
and an SSH key from the invoking administrator. It chooses the ranked mirrors,
uses the current system values for omitted settings and stops at review.
Run `sudo ./arch-redeploy` to resume and confirm the exact disk before reboot.

```toml
hostname = "host.example"
timezone = "America/Los_Angeles"

[admin]
user = "root"
port = 22
preserve_authorized_keys = true

[installation]
disk = "/dev/vda"
payload = "offline"
profile = "server"
```

Only `installation.disk` is mandatory. The `admin.user` field names the target
account. It receives the existing keys of the source user who invoked sudo,
doas, or the command directly as root. The port is for recovery.
Configured preparation always requires keys. It accepts no credentials or
erase confirmation in the file.

The default `offline` policy stops if the archive cannot be built or staged.
Choose `auto` to allow an operator to consider online fallback during a
subsequent interactive resume. The default `minimal` package profile keeps
the base system small. The `server` profile adds `inetutils` (including
`hostname`), `less`, `nano` and `jq`.

## Check, cancel, or recover

Operational commands are deliberately limited to:

```bash
sudo ./arch-redeploy status
sudo ./arch-redeploy status --json
sudo ./arch-redeploy cancel
./arch-redeploy help
```

The `status --json` command reads an atomic progress snapshot even while the
builder holds the lock. The source and recovery report `stage`, `step` and
`total`. After the final reboot read `/var/lib/arch-redeploy/result.json`.

After pausing at review, save the two **public** keys over the trusted source
SSH connection. Replace `host.example` with the target hostname shown at review.

```bash
ssh root@host.example 'cd arch-redeploy && ./arch-redeploy status --known-hosts recovery' > recovery.hosts
ssh root@host.example 'cd arch-redeploy && ./arch-redeploy status --known-hosts arch' > arch.hosts
```

Use the matching file for each connection, with the recovery port shown during
review, then port 22 for Arch. Check the fingerprint against the review.
For a target accessed by IP, use `-o HostKeyAlias=host.example` on port 22.
The recovery and target private keys are staged inside the protected installer
image. Treat the image and offline archive as secrets.

```bash
ssh -o StrictHostKeyChecking=yes -o UserKnownHostsFile=arch.hosts root@host.example
```

Before reboot, `cancel` restores the prior boot selection and removes the files
created for this redeploy. It is safe to run again after cleanup.

After reboot, recovery restores the captured network and starts SSH on the
preserved port. The recovery login is `root`, using the captured administrator
key or password:

```bash
ssh -p <port> root@<server-address>
```

For an offline payload, the one-shot loader starts a compact Alpine image. The
recovery environment mounts the still-intact source boot filesystem read-only,
verifies the separately staged Arch root archive, and copies it into RAM before
the erase boundary. Installation remains independent of the network after
erasure without requiring firmware or GRUB to load the full archive.

Use `arch-redeploy status` to show the current stage. Follow detailed progress
with:

```bash
tail -f /arch-redeploy.log
```

Recovery repeats its disk, network, and payload checks while the source
partitions are still untouched, then provides a fixed 60-second cancellation
window. Type `cancel` on the console or run:

```bash
arch-redeploy cancel
```

An accepted cancellation reboots the untouched source OS and cleans up the
temporary boot changes.

Once erasure begins, returning to the former distro is impossible without an
external backup. Failures stop in an accessible recovery shell rather than
rebooting automatically. After the persistent recovery environment has been
installed, rebooting or running
`/usr/local/lib/arch-redeploy/install.sh` resumes the matching installation.

A power loss between the initial partition-table write and completion of the
persistent recovery bootloader still requires provider rescue media; no design
can make that small destructive interval bootable without independent storage.

## The resulting Arch system

The installer carries the selected administrator, SSH keys or password hash,
hostname, timezone, IPv4/IPv6 configuration, link MTU, routes, and DNS settings
into the new system. Arch listens for SSH on port 22. The installer uses official
signed Arch packages, enables SSH and systemd-networkd, and creates a
UUID-based `fstab`.

The final Arch layout is fixed ext4:

- UEFI: GPT, 100 MiB FAT32 ESP mounted at `/efi`, and one ext4 root.
- BIOS up to 2 TiB: MBR and one bootable ext4 root.
- BIOS above 2 TiB: GPT, a BIOS-boot partition, and one ext4 root.

Arch preserves the detected NTP preference with systemd-timesyncd.
Before removing recovery, Arch checks the root UUID and boot files, SSH
configuration and credentials, every captured network family, and DNS lookup
of `archlinux.org`. If these checks fail, recovery stays available and the
service retries every minute. Inspect `journalctl -u arch-redeploy-finalize`. The result is recorded in
`/var/lib/arch-redeploy/result.json`.

## Project documentation

- [DESIGN.md](DESIGN.md) explains the state machine, boot transaction, payload
  verification, disk ownership, and resume model.
- [TESTING.md](TESTING.md) contains non-destructive checks and the disposable
  machine protocol for firmware, disk, rollback, and recovery testing.

## License

This project is GPL-3.0-or-later.

## Acknowledgments

This project was inspired by
[`bin456789/reinstall`](https://github.com/bin456789/reinstall), particularly
its work on disk discovery, network capture, Alpine transitions, and bootloader
handling. We are grateful to its author and contributors.
