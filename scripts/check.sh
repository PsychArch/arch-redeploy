#!/usr/bin/env bash

set -Eeuo pipefail

PROJECT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$PROJECT_ROOT"

for file in arch-redeploy lib/*.sh installer/init installer/*.sh tests/*.sh scripts/*.sh; do
    bash -n "$file"
done
sh -n installer/udhcpc.script
shellcheck -x -P . arch-redeploy lib/*.sh installer/init installer/*.sh tests/*.sh scripts/*.sh
tests/run.sh
