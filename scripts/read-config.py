"""Validate preparation settings without interpreting shell expressions."""

import json
import re
import sys
from pathlib import Path

try:
    import tomllib
except ImportError:
    sys.exit("--config requires Python 3.11 or newer with tomllib")


def table(obj, allowed, name):
    if not isinstance(obj, dict):
        raise ValueError(f"{name} must be a table")
    unknown = obj.keys() - allowed
    if unknown:
        raise ValueError(f"unknown {name} option {sorted(unknown)[0]!r}")
    return obj


def read_settings(path):
    with open(path, "rb") as stream:
        config = table(tomllib.load(stream), {"hostname", "timezone", "admin", "installation"}, "top-level")
    admin = table(config.get("admin", {}), {"user", "port", "preserve_authorized_keys"}, "admin")
    install = table(config.get("installation", {}), {"disk", "payload", "profile"}, "installation")

    if not re.fullmatch(r"/dev/[a-zA-Z0-9._+/-]+", install.get("disk", "")) or ".." in install["disk"]:
        raise ValueError("installation.disk must be a device path")
    if install.setdefault("payload", "offline") not in ("offline", "auto"):
        raise ValueError("installation.payload must be offline or auto")
    if install.setdefault("profile", "minimal") not in ("minimal", "server"):
        raise ValueError("installation.profile must be minimal or server")
    hostname = config.get("hostname")
    if hostname is not None and (
        len(hostname) > 253 or not all(
            re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?", label)
            for label in hostname.split(".")
        )
    ):
        raise ValueError("invalid hostname")
    zone = config.get("timezone")
    if zone is not None and (
        not re.fullmatch(r"[a-zA-Z0-9_+-]+(?:/[a-zA-Z0-9_+-]+)*", zone)
        or not (Path("/usr/share/zoneinfo") / zone).is_file()
    ):
        raise ValueError("invalid timezone")
    if "user" in admin and not re.fullmatch(r"[a-z_][a-z0-9_-]{0,31}", admin["user"]):
        raise ValueError("invalid admin.user")
    if "port" in admin and (type(admin["port"]) is not int or not 1 <= admin["port"] <= 65535):
        raise ValueError("invalid admin.port")
    if admin.get("preserve_authorized_keys", True) is not True:
        raise ValueError("--config requires preserving the current authorized keys")
    return config


if __name__ == "__main__":
    try:
        print(json.dumps(read_settings(sys.argv[1])))
    except (OSError, ValueError, TypeError, AttributeError) as error:
        sys.exit(f"cannot load configuration: {error}")
