#!/usr/bin/env bash
# Exercise real propagation without touching a block device or the host mount table.
set -Eeuo pipefail
export RA_PROJECT_ROOT
RA_PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=lib/build.sh
source "$RA_PROJECT_ROOT/lib/build.sh"

if [[ $# == 0 ]]; then
    ra_private_mounts "$0" shared
    exit
fi

if [[ $1 == shared ]]; then
    [[ $(findmnt -no PROPAGATION /) == private ]]
    base=$(mktemp -d)
    trap 'umount -R "$base" && rmdir "$base"' EXIT
    mount -t tmpfs -o size=2m tmpfs "$base"
    mount --make-shared "$base"
    export ARCH_REDEPLOY_STATE_DIR="$base/arch-redeploy"
    mkdir -p "$ARCH_REDEPLOY_STATE_DIR"
    ra_private_mounts "$0" builder
    ra_require_unmounted "$ARCH_REDEPLOY_STATE_DIR"
    echo "shared-mount builder isolation passed"
    exit
fi

[[ $1 == builder && $(findmnt -no PROPAGATION -T "$RA_STATE_DIR") == private ]]
work=$(ra_tempdir build)
mkdir -p "$work"/{arch-root/sys,alpine/target,fixture}
touch "$work/fixture/marker"
mount --bind "$work/arch-root" "$work/alpine/target"
mount --bind "$work/fixture" "$work/alpine/target/sys"
mount --make-rslave "$work/alpine/target/sys"
umount "$work/alpine/target/sys"
umount "$work/alpine/target"
ra_require_unmounted "$work/arch-root"

# Simulate a missed bind mount on the same device, including a space in its name.
mkdir "$work/arch-root/live data"
mount --bind "$work/fixture" "$work/arch-root/live data"
if ra_remove_workspace "$work"; then exit 1; fi
[[ -f $work/fixture/marker ]]
umount "$work/arch-root/live data"
ra_remove_workspace "$work"
[[ ! -e $work ]]
