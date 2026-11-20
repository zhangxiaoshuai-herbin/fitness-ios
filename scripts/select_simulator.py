"""Choose an available iPhone from the newest installed iOS runtime."""
import json
import re
import sys

devices = json.load(sys.stdin)["devices"]
runtimes = []
for runtime_id, entries in devices.items():
    match = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime_id)
    if match:
        version = tuple(int(part) for part in match.group(1).split("-"))
        runtimes.append((version, entries))

for _, entries in sorted(runtimes, key=lambda item: item[0], reverse=True):
    suitable = [
        device for device in entries
        if device.get("isAvailable") and device.get("name", "").startswith("iPhone")
    ]
    if suitable:
        print(suitable[0]["udid"])
        sys.exit(0)

sys.exit("No available iPhone Simulator was found.")
