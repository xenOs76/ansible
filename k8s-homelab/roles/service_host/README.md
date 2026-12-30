# Role: `service_host`

Configures an external non-Kubernetes host (`[service_hosts]`) on the secondary `service` subnet (`192.168.58.0/24`) for Multus multi-interface connectivity testing.

## Responsibilities

1. Installs `nginx`, `iperf3`, and network diagnostic utilities (`tcpdump`, `curl`, `socat`).
1. Configures `nginx` bound exclusively to `service_host_listen_ip` (`192.168.58.30:80`) returning a plain-text
   response with `service-host`, `server_ip`, `client_ip`, and `uri`.
1. Configures an `iperf3-server` systemd unit bound exclusively to `192.168.58.30:5201` for throughput and
   `bandwidth` CNI shaping measurements from multi-interface pods.
1. Allows multi-interface pods to `curl http://192.168.58.30` and run `iperf3 -c 192.168.58.30` to verify secondary
   interface routing and rate limits.
