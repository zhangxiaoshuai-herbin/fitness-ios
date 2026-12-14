import subprocess
import sys

device = sys.argv[1]
boot = ["xcrun", "simctl", "bootstatus", device, "-b"]
print(f"Waiting for iPhone Simulator {device}", flush=True)
try:
    # First boot can spend several minutes migrating data. Let simctl report completion.
    subprocess.run(boot, check=True)
except subprocess.CalledProcessError:
    print("Simulator reported a boot failure. Restarting the selected device once.", flush=True)
    subprocess.run(["xcrun", "simctl", "shutdown", device], timeout=90)
    subprocess.run(boot, check=True)
