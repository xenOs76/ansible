# Role: `service_host`

Configures an external non-Kubernetes host (`[service_hosts]`) on the secondary `service` subnet (`192.168.58.0/24`) for Multus multi-interface connectivity testing.

## Responsibilities

1. Installs `nginx` and network diagnostic utilities (`tcpdump`, `curl`, `socat`).
1. Configures `nginx` bound exclusively to `service_host_listen_ip` (`192.168.58.30:80`) returning a plain-text response with `service-host`, `server_ip`, `client_ip`, and `uri`.
1. Allows multi-interface pods to `curl http://192.168.58.30` and verify that traffic arrives from their secondary interface (`192.168.58.x`) rather than `eth0` (`10.1.x.x`).
