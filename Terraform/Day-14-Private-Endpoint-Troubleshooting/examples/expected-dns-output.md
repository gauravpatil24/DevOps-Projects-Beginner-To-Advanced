# Example output and interpretation

All values below are illustrative. Replace the hostnames, endpoint names and IPs with values from your own lab.

## DNS resolves to a private address

~~~text
$ nslookup mystorage.blob.core.windows.net
Name:    mystorage.privatelink.blob.core.windows.net
Address: 10.20.3.4
~~~

The CNAME chain can include the public service hostname and privatelink namespace. The final A record used by the workload should be the Private Endpoint private IP.

A public final IP usually indicates the client is not using the expected private DNS path, the zone group or record is missing, or custom DNS forwarding is incomplete.

## TCP 443 is reachable

~~~text
TCP connection to 10.20.3.4:443 succeeded.
~~~

This proves a TCP connection could be established from this machine. It does not prove TLS, application health or authorization.

## Azure connection is approved

~~~json
{
  "provisioningState": "Succeeded",
  "connections": ["Approved"],
  "manualConnections": []
}
~~~

The endpoint should be provisioned and the relevant Private Link connection Approved. Pending, Rejected or Disconnected states need investigation on the target resource.

## Common combinations

| DNS | TCP 443 | Azure connection | Likely area |
|---|---|---|---|
| Public IP | Fails or public path | Approved | Private DNS, VNet link, custom DNS forwarding |
| Private IP | Fails | Approved | Route, NSG, firewall, peering, VPN/ExpressRoute |
| Private IP | Works | Pending/Rejected | Connection approval |
| Private IP | Works | Approved | TLS, service configuration, identity and RBAC |
| No answer | Not tested | Any | DNS resolver, zone record and forwarding |

## Important limits

DNS resolution is not proof of reachability. TCP reachability is not proof of TLS or application health. An Approved Private Link connection does not grant data-plane permissions. A successful check from one VM does not prove all network paths work.
