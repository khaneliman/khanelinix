# shellcheck shell=bash
mount=$1

# A timer missed during suspend fires before Wi-Fi and Tailscale reconnect.
# Consult fstab without touching the automount until the server answers.
if export_path=$(findmnt --fstab --nocanonicalize --noheadings --output SOURCE --types nfs,nfs4 --mountpoint "$mount"); then
    server=${export_path%:/*}
    until timeout 3 nc -z "$server" 2049 2>/dev/null; do
        if ((SECONDS >= 30)); then
            echo "Skipping game save backup: $server did not answer on the NFS port." >&2
            exit 1
        fi
        sleep 2
    done
fi

# Trigger automount before checking; never back up to its local stub.
if ! timeout 15 stat -- "$mount/." >/dev/null ||
    ! findmnt --noheadings --types nfs,nfs4 --mountpoint "$mount" >/dev/null; then
    echo "Skipping game save backup: NFS mount is unavailable." >&2
    exit 1
fi
