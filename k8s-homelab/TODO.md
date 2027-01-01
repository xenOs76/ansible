# TODO

## Homelab Kubernetes administration

* [x] install Caddy on control plane to serve requests to Gateways from port 443. Caddy has to be built with support for PowerDNS. It has to reverse proxy requests on port 443 for the domain *.k8s.os76.xyz to port 30443 of the cluster nodes. Manage TLS installing Let's Encrypt certificates via DNS challenge.
* [ ] integrate cluster with AWS OIDC for IAM permissions on Pods
* [x] add Ceph/Rook to provide block storage from the Control node
* [x] implement Kubernetes User Namespaces (`hostUsers: false`) and `supplementalGroupsPolicy: Strict` prerequisites across preprod (CKS lab) and production clusters (see [docs/plans/plan_user_namespaces.md](./docs/plans/plan_user_namespaces.md) and validation samples in [docs/validation/user-namespaces/](./docs/validation/user-namespaces/))
* [ ] **Before deploying production**: implement a dedicated cluster feature verification test suite playbook (e.g., `playbooks/verify.yml`) runnable against both `preprod` and `prod` inventories to verify that all required cluster features are present and functional (User Namespaces & `supplementalGroupsPolicy: Strict`, Cilium Ingress/Gateway/NetworkPolicies/WireGuard/SPIRE, Caddy TLS, storage classes, and control plane health)
