#!/bin/bash

# Runs on Arch. Read only the non-secret expectations copied by recovery.
health_network() {
    local family=$1 mac=$2 address=$3 link iface routes addresses
    [[ $mac != none ]] || return 0
    for link in /sys/class/net/*; do
        [[ $(cat "$link/address") == "$mac" ]] || continue
        iface=${link##*/}
        routes=$(ip "-$family" route show default dev "$iface") || return 1
        addresses=$(ip "-$family" -o address show dev "$iface" scope global) || return 1
        [[ -n $routes ]] || return 1
        awk -v expected="$address" '
            !/ tentative | dadfailed / && (expected == "auto" || $4 == expected) {found=1}
            END {exit !found}
        ' <<<"$addresses"
        return
    done
    return 1
}

health_ssh() {
    local user=$1 expected=$2 settings home keyfile
    home=$(getent passwd "$user" | cut -d: -f6) || return 1
    [[ -n $home ]] || return 1
    sshd -t || return 1
    settings=$(sshd -T -C "user=$user,host=localhost,addr=127.0.0.1" |
        tr '[:upper:]' '[:lower:]') || return 1
    grep -qx 'port 22' <<<"$settings" || return 1
    if [[ $user == root ]]; then
        grep -qx 'permitrootlogin yes' <<<"$settings" || return 1
    fi
    if [[ $expected == password ]]; then
        grep -qx 'passwordauthentication yes' <<<"$settings" &&
            [[ $(passwd -S "$user" | awk '{print $2}') == P ]]
    else
        keyfile="$home/.ssh/authorized_keys"
        grep -qx 'pubkeyauthentication yes' <<<"$settings" &&
            grep -qx 'passwordauthentication no' <<<"$settings" &&
            grep -qx 'kbdinteractiveauthentication no' <<<"$settings" &&
            [[ $(sha256sum "$keyfile" | cut -d' ' -f1) == "$expected" ]] &&
            ssh-keygen -lf "$keyfile" >/dev/null
    fi
}

health_boot() {
    local uuid
    uuid=$(findmnt -no UUID /) || return 1
    [[ -n $uuid && $(findmnt -no FSTYPE /) == ext4 &&
        -s /boot/vmlinuz-linux && -s /boot/initramfs-linux.img ]] || return 1
    awk -v uuid="UUID=$uuid" '$1 == uuid && $2 == "/" {ok=1} END {exit !ok}' /etc/fstab || return 1
    grub-script-check /boot/grub/grub.cfg || return 1
    grep -Fq "root=UUID=$uuid" /boot/grub/grub.cfg || return 1
    if [[ -d /sys/firmware/efi ]]; then
        mountpoint -q /efi && [[ -s /efi/EFI/BOOT/BOOTX64.EFI ]] || return 1
    fi
}

health_check() {
    local expectations=$1 user auth ntp family mac address line
    read -r user auth ntp <"$expectations" || return 1
    systemctl -q is-active sshd.service || return 1
    systemctl -q is-active systemd-networkd.service || return 1
    systemctl -q is-active systemd-resolved.service || return 1
    if [[ $ntp == enabled ]]; then
        systemctl -q is-active systemd-timesyncd.service || return 1
    fi
    health_boot || { echo "Root or GRUB check failed" >&2; return 1; }
    health_ssh "$user" "$auth" || { echo "SSH check failed for $user" >&2; return 1; }
    local -a lines
    mapfile -t lines <"$expectations" || return 1
    [[ ${#lines[@]} == 3 && ${lines[1]} == "4 "* && ${lines[2]} == "6 "* ]] || return 1
    for line in "${lines[@]:1}"; do
        read -r family mac address <<<"$line" || return 1
        health_network "$family" "$mac" "$address" ||
            { echo "IPv$family check failed on $mac" >&2; return 1; }
    done
    timeout 15 resolvectl query --cache=no archlinux.org >/dev/null
}
