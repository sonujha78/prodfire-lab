#!/usr/bin/env bash
D=/mnt/prodfire-disk
# never write unless the small test disk is really mounted
mountpoint -q "$D" || { echo "test disk not mounted"; exit 1; }
yes "ERROR debug log flood from a noisy service" | head -c 90M > "$D/app.log"
df -h "$D"
