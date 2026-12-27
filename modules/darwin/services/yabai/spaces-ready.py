"""Check Dock's yabai scripting addition without changing the focused Space."""

import socket
import sys


def spaces_ready(path):
    try:
        with socket.socket(socket.AF_UNIX) as client:
            client.settimeout(1)
            client.connect(path)
            # yabai's SA_OPCODE_HANDSHAKE returns version, NUL, then a uint32 mask.
            client.sendall(b"\x01\x00\x01")
            reply = bytearray()
            while len(reply) < 256:
                chunk = client.recv(256)
                if not chunk:
                    break
                reply.extend(chunk)
                version, _, mask = reply.partition(b"\0")
                if len(mask) >= 4:
                    return bool(version and mask[0] & 1)
    except OSError:
        return False
    return False


if __name__ == "__main__":
    sys.exit(0 if spaces_ready(sys.argv[1]) else 1)
