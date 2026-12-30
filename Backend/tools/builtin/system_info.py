import platform
import subprocess
import sys


def get_system_info() -> dict:
    info = {
        "platform": platform.system(),
        "kernel_version": platform.version(),
        "architecture": platform.machine(),
        "python_version": sys.version.split()[0],
    }

    if platform.system() == "Darwin":
        version = subprocess.run(
            ["sw_vers", "-productVersion"],
            capture_output=True,
            text=True,
            check=True,
        )
        build = subprocess.run(
            ["sw_vers", "-buildVersion"],
            capture_output=True,
            text=True,
            check=True,
        )
        info["os_version"] = version.stdout.strip()
        info["build_version"] = build.stdout.strip()

    return info
