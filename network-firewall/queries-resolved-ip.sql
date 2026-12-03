-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Queries for resolved IP validation: the firewall checks that the destination IP address of a connection was returned
-- by the Route 53 Resolver in a DNS response, in a VPC associated with the DNS Firewall rule group of the policy.
-- It works for firewalls attached to a VPC and to a transit gateway.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/firewall-logging-resolved-domain.html
--
-- MUST use the tables created by 'create-table-flow.sql' (nfw_flow_logs) and 'create-table-alert.sql' (nfw_alert_logs).
--
-- How resolved IP validation is logged:
-- * Flow log: 'event.netflow.route53_resolved_ip' in the record of the direction that started the connection.
--   true: the destination IP address was resolved by the Route 53 Resolver. false: it was not (for example a connection
--   directly to an IP address, or a client that uses another DNS server). Missing: the connection was not validated
--   (for example inbound traffic from the internet, or a source outside 'SourceIPRanges' of the policy).
-- * Alert log: 'event.route53_resolved_ip' with the same meaning. The rules that use 'aws_route_53_resolved_domain' also
--   log 'event.route53_domain_validated' and 'event.route53_domain', the domain that the IP address was resolved for.
-- * 'route53_ttl_expiry_triggered' is true when the DNS resolution expired and the 'DNSExpiryExceptionPolicy' was applied.
-- * With the action ALERT the firewall only logs the result. With DROP or REJECT the connections with false are blocked.
--
-- ATTENTION: How to filter the partition columns
-- * Filter 'region' and 'firewall' with the values of your firewall.
-- * The partition 'date' has one value per hour and the value is a string in the format 'yyyy/MM/dd/HH'.
--   Use a half-open range with the full format: date >= '2026/12/03/00' AND date < '2026/12/04/00'
--
-- The examples use the Region sa-east-1, the firewall 'firewall-1' and the day 2026/12/03.
-- Replace them with yours. Other values that are only examples (domain) are marked with "Replace" in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- Number of connections per result of the validation and per hour.
-- 'not_validated' is the traffic that the validation skipped, such as inbound traffic from the internet.
SELECT date,
       count_if(event.netflow.route53_resolved_ip) AS resolved,
       count_if(NOT event.netflow.route53_resolved_ip) AS not_resolved,
       count_if(event.netflow.route53_resolved_ip IS NULL) AS not_validated
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
GROUP BY date
ORDER BY date;

-- Destinations of the connections that failed the validation (destination IP address not resolved by the Route 53 Resolver),
-- most connections first. These are the connections that DROP or REJECT would block: clients that connect directly to an
-- IP address, use another DNS server, or use a DNS cache older than the resolution.
SELECT event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.proto AS proto,
       event.app_proto AS app_proto,
       count(*) AS connections,
       count(DISTINCT event.src_ip) AS sources
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
  AND NOT event.netflow.route53_resolved_ip
GROUP BY event.dest_ip, event.dest_port, event.proto, event.app_proto
ORDER BY connections DESC;

-- Clients with connections that failed the validation, with the share of their connections that failed.
-- A client with a high share probably does not use the Route 53 Resolver as its DNS server.
SELECT event.src_ip AS src_ip,
       count(*) AS connections,
       count_if(NOT event.netflow.route53_resolved_ip) AS not_resolved,
       round(100e0 * count_if(NOT event.netflow.route53_resolved_ip) / count(*), 1) AS not_resolved_percent
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
  AND event.netflow.route53_resolved_ip IS NOT NULL
GROUP BY event.src_ip
HAVING count_if(NOT event.netflow.route53_resolved_ip) > 0
ORDER BY not_resolved DESC;

-- TLS and HTTP connections that failed the validation, with the domain that the client asked for (SNI or Host).
-- The domain comes from the alert log, joined by 'flow_id', so only the connections that generated an alert have a domain.
SELECT from_iso8601_timestamp(f.event.netflow.start) AS flow_start,
       f.event.src_ip AS src_ip,
       f.event.dest_ip AS dest_ip,
       f.event.dest_port AS dest_port,
       f.event.app_proto AS app_proto,
       coalesce(a.event.tls.sni, a.event.http.hostname) AS domain
FROM nfw_flow_logs AS f
LEFT JOIN nfw_alert_logs AS a
  ON a.event.flow_id = f.event.flow_id
 AND a.region = 'sa-east-1'
 AND a.firewall = 'firewall-1'
 AND a.date >= '2026/12/03/00' AND a.date < '2026/12/04/00'
WHERE f.region = 'sa-east-1'
  AND f.firewall = 'firewall-1'
  AND f.date >= '2026/12/03/00' AND f.date < '2026/12/04/00'
  AND f.event.netflow.state IS NOT NULL
  AND NOT f.event.netflow.route53_resolved_ip
  AND f.event.app_proto IN ('tls', 'http')
ORDER BY flow_start DESC
LIMIT 100;

-- Connections where the DNS resolution of the destination expired and the DNS expiry exception policy was applied.
SELECT from_iso8601_timestamp(event.netflow.start) AS flow_start,
       event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.netflow.age AS duration_seconds
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.route53_ttl_expiry_triggered
ORDER BY flow_start DESC;

-- Alerts of the rules that use 'aws_route_53_resolved_domain', per rule and per domain that the destination IP address
-- was resolved for, most connections first.
-- A rule with the protocol 'ip' or 'tcp' alerts on each packet of the connection, so 'connections' counts the
-- different 'flow_id' values and 'alerts' counts the records.
SELECT event.alert.signature_id AS signature_id,
       event.alert.signature AS signature,
       event.alert.action AS alert_action,
       event.route53_domain AS route53_domain,
       count(DISTINCT event.flow_id) AS connections,
       count(*) AS alerts,
       count(DISTINCT event.dest_ip) AS destinations
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.route53_domain_validated
GROUP BY event.alert.signature_id, event.alert.signature, event.alert.action, event.route53_domain
ORDER BY connections DESC;

-- Connections to one domain resolved by the Route 53 Resolver, compared with the domain that the client sent (SNI or Host),
-- one row per connection, newest first.
-- A difference between 'route53_domain' and 'requested_domain' means that the client asked for one domain and connected
-- to an IP address that was resolved for another one. 'requested_domain' is NULL when the client did not send a domain,
-- for example a connection directly to the IP address, or a protocol other than TLS and HTTP.
-- Replace '%wikipedia.org' with the domain you are investigating ('%' is the wildcard).
SELECT min(from_iso8601_timestamp(event.timestamp)) AS first_alert,
       event.flow_id AS flow_id,
       event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.route53_domain AS route53_domain,
       max(coalesce(event.tls.sni, event.http.hostname)) AS requested_domain,
       count(*) AS alerts
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.route53_domain LIKE '%wikipedia.org'
GROUP BY event.flow_id, event.src_ip, event.dest_ip, event.dest_port, event.route53_domain
ORDER BY first_alert DESC;

-- Alerts of any rule per result of the validation of the destination IP address.
SELECT event.alert.signature_id AS signature_id,
       event.alert.signature AS signature,
       count_if(event.route53_resolved_ip) AS resolved,
       count_if(NOT event.route53_resolved_ip) AS not_resolved,
       count_if(event.route53_resolved_ip IS NULL) AS not_validated
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY event.alert.signature_id, event.alert.signature
ORDER BY signature_id;
