"""Embed the two public links used by the App Store build."""

import os
from pathlib import Path
import plistlib
import sys
from urllib.parse import urlsplit


def public_link(variable):
    value = os.environ.get(variable, "").strip()
    try:
        parts = urlsplit(value)
        port = parts.port
        valid = (
            parts.scheme == "https"
            and parts.hostname
            and parts.username is None
            and parts.password is None
            and (port is None or port > 0)
        )
    except ValueError:
        valid = False
    if not valid or any(char.isspace() for char in value):
        raise SystemExit(f"{variable} requires an HTTPS URL for the published page.")
    return value


def main():
    path = Path(sys.argv[1])
    privacy = public_link("FITNESS_PRIVACY_POLICY_URL")
    support = public_link("FITNESS_SUPPORT_URL")
    data = plistlib.loads(path.read_bytes())
    data["FitnessPrivacyPolicyURL"] = privacy
    data["FitnessSupportURL"] = support
    path.write_bytes(plistlib.dumps(data, sort_keys=False))


if __name__ == "__main__":
    main()
