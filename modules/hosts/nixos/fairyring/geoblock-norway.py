"""Norway's IPv4 ranges from RIPE NCC's registry, one CIDR per line (geoblock.nix).

Usage: geoblock-norway.py <output file>

The VPS runs this daily. Run it by hand to refresh the snapshot in git (no-ipv4.txt), which
the VPS uses until its first fetch. It writes nothing when the download looks wrong, so a
bad day at RIPE can't empty the firewall's list.
"""

import ipaddress
import os
import sys
import tempfile
import urllib.request

URL = "https://ftp.ripe.net/pub/stats/ripencc/delegated-ripencc-latest"
MINIMUM = 500  # Norway has well over a thousand ranges; fewer means a broken download


def main(out):
    nets = []
    with urllib.request.urlopen(URL, timeout=120) as response:
        for raw in response:
            # registry|cc|type|start|count|date|status
            f = raw.decode("ascii", "replace").strip().split("|")
            if len(f) < 7 or f[1] != "NO" or f[2] != "ipv4":
                continue
            if f[6] not in ("allocated", "assigned"):
                continue
            start = ipaddress.IPv4Address(f[3])
            end = start + int(f[4]) - 1
            nets.extend(ipaddress.summarize_address_range(start, end))
    nets = list(ipaddress.collapse_addresses(nets))
    if len(nets) < MINIMUM:
        sys.exit(f"Only {len(nets)} ranges from RIPE, so the old list stays.")

    folder = os.path.dirname(os.path.abspath(out))
    with tempfile.NamedTemporaryFile("w", dir=folder, delete=False) as tmp:
        tmp.write("".join(f"{n}\n" for n in nets))
    os.chmod(tmp.name, 0o644)
    os.replace(tmp.name, out)
    print(f"{len(nets)} Norwegian IPv4 ranges written to {out}")


if __name__ == "__main__":
    main(sys.argv[1])
