# AWS Network Firewall
AWS Network Firewall can deliver three log types to S3: alert, flow and TLS. This folder has the tables and queries for the alert and flow logs.
* **Alert log** - one record each time a stateful rule with the action `alert`, `drop` or `reject` matches the traffic.
* **Flow log** - one record per direction of each connection that reaches the stateful engine, written when the connection ends.

Network Firewall delivers the files every 5 minutes, in a folder per log type, Region, firewall and hour.
Example:  
`s3://<YOUR-BUCKET-NAME>/<PREFIX>/AWSLogs/123412341234/network-firewall/alert/sa-east-1/firewall-1/2026/12/03/04/123412341234_network-firewall_alert_sa-east-1_firewall-1_202612030410_f219ecf3.log.gz`

Based on this pattern the tables are partitioned by Region, firewall name and date with hour (`yyyy/MM/dd/HH`).
## Requirements
* Logging configuration of the firewall with the log type `ALERT` and/or `FLOW` and the destination Amazon S3.
* The prefix of the logging configuration is optional. It must not begin with a slash (`/`).
## Usage
* Alert log: [Create table](/network-firewall/create-table-alert.sql) and [Query](/network-firewall/queries-alert.sql)
* Flow log: [Create table](/network-firewall/create-table-flow.sql) and [Query](/network-firewall/queries-flow.sql)
* Context of the traffic (transit gateway-attached firewall): [Query](/network-firewall/queries-context.sql)
* Resolved IP validation: [Query](/network-firewall/queries-resolved-ip.sql)

Always filter the partition columns `region`, `firewall` and `date` with a half-open range in the full format, for example `date >= '2026/12/03/00' AND date < '2026/12/04/00'`.

Use the same S3 prefix for all your firewalls, attached to a VPC or to a transit gateway: the path already has the name of the firewall, so one alert table and one flow table cover all of them. Add the names of the firewalls to `projection.firewall.values` and filter `firewall` in the queries. If your firewalls use different prefixes, create one table for each prefix.
## Firewall attached to a VPC or to a transit gateway
The log format and the tables are the same for both deployment options:
* **Attached to a VPC** - the firewall has endpoints in subnets of your VPC, and the route tables of the VPC send the traffic to the endpoints.
* **Attached to a transit gateway** - the firewall is an attachment of the transit gateway (type `network-function`), with endpoints in a VPC managed by AWS. The route tables of the transit gateway send the traffic to the firewall.

Only the transit gateway-attached firewall logs the **context** of the traffic, when its transit gateway is associated with a context store of AWS Network Manager.
## Flow direction
A flow record is uni-directional. A connection has one record for each direction, with the same `flow_id`. Only the record of the direction that started the connection has `netflow.state`. The queries that count connections use only those records.
## Alert and flow together
The field `flow_id` is the same in the alert and in the flow records of a connection. The flow record has `netflow.alerted` set to true when the connection generated an alert.

A rule with the protocol `ip` or `tcp` (for example a rule with `aws_route_53_resolved_domain`) can alert on each packet of the connection. Count `DISTINCT flow_id` to count connections.
## Context-aware rules
With a context store, the logs have a `context` object:
* **Flow log** - `context.src` has the IDs of the VPC, subnet, transit gateway attachment and security groups of the client, and `context.dst` the ones of the server. Both records of a connection have the same values. `context.dst` is missing when the server did not answer.
* **Alert log** - `context.matched` has only the IDs that the rule matched. It is missing for the rules that do not use context.

The queries take each kind of ID from the arrays by its prefix (`vpc-`, `subnet-`, `tgw-attach-`, `sg-`).
## Resolved IP validation
When the firewall policy has resolved IP validation, the logs have the result of the validation of the destination IP address:
* **Flow log** - `netflow.route53_resolved_ip` in the record of the direction that started the connection.
* **Alert log** - `route53_resolved_ip`, and for the rules with `aws_route_53_resolved_domain` also `route53_domain_validated` and `route53_domain`.

`true` means that the Route 53 Resolver resolved the IP address for a domain, `false` that it did not, and a missing value that the connection was not validated (for example inbound traffic from the internet).
