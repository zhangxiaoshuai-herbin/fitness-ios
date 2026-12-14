import subprocess
import sys

device = sys.argv[1]
boot = ["xcrun", "simctl", "bootstatus", device, "-b"]
print(f"Waiting for iPhone Simulator {device}", flush=True)
try:
    subprocess.run(boot, check=True, timeout=240)
except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
    print("Simulator did not finish starting. Restarting the selected device once.", flush=True)
    subprocess.run(["xcrun", "simctl", "shutdown", device], timeout=30)
    subprocess.run(boot, check=True, timeout=240)
