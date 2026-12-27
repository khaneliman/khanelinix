{ pkgs }:
let
  query =
    pkgs.writers.writePython3 "legacy-browse" { libraries = [ pkgs.python3Packages.dnspython ]; }
      ''
        import socket

        import dns.message
        from dns.rdatatype import A, AAAA, PTR, SRV, TXT

        # The gateway requests unicast answers to 27 services, only one local.
        browse = dns.message.make_query("_smb._tcp.local.", PTR, 0x8001, flags=0)
        smb = browse.question[0]
        browse.question[:0] = [
            dns.message.make_query(f"_unseen-{i:02}._tcp.local.", PTR, 0x8001)
            .question[0] for i in range(26)
        ]
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, b"eth1")
            sock.settimeout(3)
            sock.sendto(browse.to_wire(), ("224.0.0.251", 5353))
            data = sock.recv(4096)

        reply = dns.message.from_wire(data)
        assert len(data) <= 512 and reply.id == browse.id
        assert reply.question == [smb], reply
        assert {A, AAAA, PTR, SRV, TXT} <= {rr.rdtype for rr in reply.answer}, reply
        assert all(rr.rdclass == 1 and rr.ttl <= 10 for rr in reply.answer), reply
      '';
in
pkgs.testers.runNixOSTest {
  name = "avahi-legacy-unicast";
  requiredFeatures.kvm = false;
  nodes.machine = {
    imports = [ ../../modules/nixos/services/avahi ];
    khanelinix.services.avahi.enable = true;
    services.samba.enable = true;
  };
  testScript = ''
    machine.wait_for_unit("avahi-daemon.service")
    machine.wait_until_succeeds("journalctl -u avahi-daemon -g 'smb.service.*successfully established'")
    machine.succeed("${query}")
  '';
}
