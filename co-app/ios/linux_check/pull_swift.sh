#!/bin/bash
# Pull the official swift Docker image layers via the registry HTTP API (no docker daemon needed)
# and extract them into $DEST. Usage: pull_swift.sh <tag> <dest>
set -euo pipefail
TAG=${1:-6.2-noble}; DEST=${2:-/opt/swiftimg}
REPO=library/swift
TOKEN=$(curl -s "https://auth.docker.io/token?service=registry.docker.io&scope=repository:$REPO:pull" | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
H="Authorization: Bearer $TOKEN"
IDX=$(curl -sf -H "$H" -H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json" https://registry-1.docker.io/v2/$REPO/manifests/$TAG)
DIG=$(echo "$IDX" | python3 -c 'import sys,json;d=json.load(sys.stdin);print([m["digest"] for m in d["manifests"] if m.get("platform",{}).get("architecture")=="amd64"][0])')
MAN=$(curl -sf -H "$H" -H "Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json" https://registry-1.docker.io/v2/$REPO/manifests/$DIG)
mkdir -p "$DEST" /tmp/swiftlayers
for L in $(echo "$MAN" | python3 -c 'import sys,json;[print(l["digest"]) for l in json.load(sys.stdin)["layers"]]'); do
  F=/tmp/swiftlayers/${L#sha256:}.tgz
  [ -s "$F" ] || curl -sfL -H "$H" -o "$F" https://registry-1.docker.io/v2/$REPO/blobs/$L
  echo "layer $L $(du -h $F | cut -f1)"
  sudo tar -xzf "$F" -C "$DEST" --exclude='dev/*' 2>/dev/null || true
done
echo done
