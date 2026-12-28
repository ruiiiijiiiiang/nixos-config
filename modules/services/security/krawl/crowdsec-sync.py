"""Import the Krawl feed and publish active CrowdSec bans to Nginx."""

import json
import re
import subprocess
import sys
from http.client import HTTPConnection, HTTPException
from ipaddress import IPv6Address, ip_address
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.parse import urlencode, urlsplit


REASON = "krawl-attacker"


def public_ip(value):
    if not isinstance(value, str) or "%" in value:
        raise ValueError("Expected an IP literal without a zone identifier")
    address = ip_address(value)
    if isinstance(address, IPv6Address) and address.ipv4_mapped is not None:
        address = address.ipv4_mapped
    if address.is_global and not address.is_multicast:
        return str(address)
    return None


def fetch_attackers(url):
    endpoint = urlsplit(url)
    query = urlencode(
        {
            "categories": "attacker",
            "fwtype": "crowdsec",
            "merge_banlists": "false",
            "exclude_cdn": "cloudflare",
        }
    )
    connection = HTTPConnection(endpoint.hostname, endpoint.port, timeout=25)
    try:
        connection.request("GET", f"{endpoint.path}?{query}")
        response = connection.getresponse()
        if response.status != 200:
            raise ValueError(f"Krawl returned HTTP {response.status}")
        body = response.read()
    finally:
        connection.close()

    decisions = json.loads(body) if body.strip() else []
    if not isinstance(decisions, list):
        raise ValueError("Krawl did not return a decision list")

    addresses = set()
    for decision in decisions:
        if decision["scope"] != "ip" or decision["type"] != "ban":
            raise ValueError("Krawl returned a decision other than an IP ban")
        address = public_ip(decision["value"])
        if address is not None:
            addresses.add(address)
    return addresses


def active_decisions():
    output = subprocess.check_output(
        [
            "cscli", "decisions", "list",
            "--origin", "cscli-import",
            "--type", "ban", "--no-simu",
            "--limit", "0", "--output", "json",
        ],
        text=True,
    )
    stable = set()
    active = set()
    for alert in json.loads(output):
        for decision in alert["decisions"]:
            # Imported alerts have no source scope; each decision has its own.
            if (
                decision["origin"] != "cscli-import"
                or decision["scenario"] != REASON
                or decision["type"] != "ban"
                or decision["scope"].lower() != "ip"
            ):
                continue
            duration = decision["duration"]
            if duration == "0s" or duration.startswith("-"):
                continue
            address = public_ip(decision["value"])
            if address is None:
                continue
            active.add(address)
            # CrowdSec reports the remaining lifetime as a Go duration string.
            if re.match(r"[1-9][0-9]*h", duration):
                stable.add(address)
    return active, stable


def publish(destination, addresses):
    content = "".join(f"{address} 1;\n" for address in sorted(addresses))
    previous = destination.read_text()
    pending = destination.with_suffix(".pending")
    if content == previous and not pending.exists():
        return

    # Nginx's systemd reload checks the config before signaling the master.
    def replace(value):
        with NamedTemporaryFile(dir=destination.parent, mode="w", delete=False) as temporary:
            path = Path(temporary.name)
            try:
                temporary.write(value)
                temporary.close()
                path.chmod(0o644)
                path.replace(destination)
            finally:
                path.unlink(missing_ok=True)

    pending.touch()
    replace(content)
    try:
        subprocess.run(
            ["systemctl", "try-reload-or-restart", "nginx.service"], check=True
        )
    except (OSError, subprocess.CalledProcessError):
        replace(previous)
        raise
    pending.unlink()


def main(feed_url, decisions_path):
    destination = Path(decisions_path)
    active, stable = active_decisions()
    try:
        eligible = fetch_attackers(feed_url)
    except (OSError, HTTPException, ValueError, KeyError, TypeError):
        # A failed fetch can expire existing bans, but cannot add any.
        previous = {line.split()[0] for line in destination.read_text().splitlines()}
        publish(destination, active & previous)
        raise

    renew = eligible - stable
    if renew:
        try:
            subprocess.run(
                [
                    "cscli", "decisions", "import", "--input", "-",
                    "--format", "values", "--batch", "500",
                    "--reason", REASON, "--duration", "4h",
                ],
                input="\n".join(sorted(renew)) + "\n",
                text=True,
                check=True,
            )
        finally:
            active, _ = active_decisions()
            publish(destination, active & eligible)
    else:
        publish(destination, active & eligible)

    print(f"Enforcing {len(active & eligible)} active Krawl decisions from {len(eligible)} eligible IPs")


if __name__ == "__main__":
    main(*sys.argv[1:])
