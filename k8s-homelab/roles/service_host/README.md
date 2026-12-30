# Role: `service_host`

Configures an external non-Kubernetes host (`[service_hosts]`) on the secondary `service` subnet (`192.168.58.0/24`)
for Multus multi-interface connectivity and bandwidth testing.

## Responsibilities

1. Installs `iperf3` and network diagnostic utilities (`tcpdump`, `curl`, `socat`), and disables any legacy `nginx` site.
1. Installs pinned `go-httpbin` (`v2.26.0`) and runs a `go-httpbin` systemd unit (`DynamicUser=yes` +
   `CAP_NET_BIND_SERVICE`) bound exclusively to `192.168.58.30:80` for HTTP inspection (`/ip`, `/get`, `/headers`,
   `/status/<code>`, `/bytes/<n>`).
1. Configures an `iperf3-server` systemd unit bound exclusively to `192.168.58.30:5201` for throughput and
   bandwidth-shaping verification.
1. Allows multi-interface pods to `curl http://192.168.58.30/ip` and run `iperf3 -c 192.168.58.30` to verify secondary
   subnet routing (`192.168.58.x` / `192.168.59.x` via `data0`) and `tc` rate limits.
