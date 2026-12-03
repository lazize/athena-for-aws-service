-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Queries for the context of the traffic, logged by a transit gateway-attached firewall whose transit gateway is
-- associated with a context store. A firewall attached to a VPC (VPC endpoints) does not log context.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/context-aware-rules-logging.html
--
-- MUST use the tables created by 'create-table-flow.sql' (nfw_flow_logs) and 'create-table-alert.sql' (nfw_alert_logs).
--
-- How the context is logged:
-- * Flow log: 'event.context.src' has the IDs of the VPC, subnet, transit gateway attachment and security groups of the
--   client of the connection, and 'event.context.dst' the ones of the server. Both records of a connection (request and
--   reply) have the same values. 'dst' is missing when the server did not answer.
-- * Alert log: 'event.context.matched' has only the context IDs that the rule matched. It is missing for the rules that
--   do not use context. Use 'flow_id' to find the full context of the connection in the flow log.
-- * The queries take each kind of ID from the arrays by its prefix ('vpc-', 'subnet-', 'tgw-attach-', 'sg-'),
--   so they do not depend on the order of the array.
--
-- ATTENTION: How to filter the partition columns
-- * Filter 'region' and 'firewall' with the values of your firewall.
-- * The partition 'date' has one value per hour and the value is a string in the format 'yyyy/MM/dd/HH'.
--   Use a half-open range with the full format: date >= '2026/12/03/00' AND date < '2026/12/04/00'
--
-- The examples use the Region sa-east-1, the firewall 'firewall-1' and the day 2026/12/03.
-- Replace them with yours. Other values that are only examples (VPC, security group) are marked with
-- "Replace" in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- Connections and bytes between VPCs, from the VPC of the client to the VPC of the server.
-- Only the record that started each connection is counted as a connection, and 'bytes' sums both directions.
-- Use it to discover which VPCs talk to each other before you write context-aware rules.
SELECT element_at(filter(event.context.src, x -> x LIKE 'vpc-%'), 1) AS src_vpc,
       element_at(filter(event.context.dst, x -> x LIKE 'vpc-%'), 1) AS dst_vpc,
       count_if(event.netflow.state IS NOT NULL) AS connections,
       sum(event.netflow.bytes) AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.context IS NOT NULL
GROUP BY 1, 2
ORDER BY bytes DESC;

-- Connections between subnets, with the destination port and protocol, most connections first.
-- Use it to know which subnets, ports and protocols a rule between subnets must allow.
SELECT element_at(filter(event.context.src, x -> x LIKE 'subnet-%'), 1) AS src_subnet,
       element_at(filter(event.context.dst, x -> x LIKE 'subnet-%'), 1) AS dst_subnet,
       event.proto AS proto,
       event.dest_port AS dest_port,
       count(*) AS connections
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
  AND event.context IS NOT NULL
GROUP BY 1, 2, 3, 4
ORDER BY connections DESC;

-- Connections between security groups. A network interface can have more than one security group,
-- so a connection is counted once for each pair of security groups of the client and of the server.
SELECT src_sg,
       dst_sg,
       event.dest_port AS dest_port,
       count(*) AS connections
FROM nfw_flow_logs
CROSS JOIN UNNEST(filter(event.context.src, x -> x LIKE 'sg-%')) AS s(src_sg)
CROSS JOIN UNNEST(filter(event.context.dst, x -> x LIKE 'sg-%')) AS d(dst_sg)
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
GROUP BY src_sg, dst_sg, event.dest_port
ORDER BY connections DESC;

-- Connections and bytes per transit gateway attachment of the client and of the server.
SELECT element_at(filter(event.context.src, x -> x LIKE 'tgw-attach-%'), 1) AS src_attachment,
       element_at(filter(event.context.dst, x -> x LIKE 'tgw-attach-%'), 1) AS dst_attachment,
       count_if(event.netflow.state IS NOT NULL) AS connections,
       sum(event.netflow.bytes) AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.context IS NOT NULL
GROUP BY 1, 2
ORDER BY bytes DESC;

-- Connections whose client has one context ID (VPC, subnet, attachment or security group), oldest first.
-- Replace 'vpc-0123456789abcdef0' with the context ID you are investigating. To search the server side, use 'event.context.dst'.
SELECT from_iso8601_timestamp(event.netflow.start) AS flow_start,
       event.flow_id AS flow_id,
       event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.app_proto AS app_proto,
       event.netflow.state AS state,
       event.netflow.alerted AS alerted,
       event.context.src AS src_context,
       event.context.dst AS dst_context
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
  AND contains(event.context.src, 'vpc-0123456789abcdef0')
ORDER BY flow_start
LIMIT 1000;

-- Connections with context of the client but without context of the server: the server did not answer.
-- They can be connections blocked by a rule, by a security group of the server, or to a server that is down.
SELECT element_at(filter(event.context.src, x -> x LIKE 'vpc-%'), 1) AS src_vpc,
       element_at(filter(event.context.src, x -> x LIKE 'subnet-%'), 1) AS src_subnet,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.netflow.alerted AS alerted,
       count(*) AS connections
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
  AND event.context.src IS NOT NULL
  AND event.context.dst IS NULL
GROUP BY 1, 2, 3, 4, 5
ORDER BY connections DESC;

-- Connections without any context, per source and destination. Traffic from attachments that do not carry context
-- (for example a VPN or a Direct Connect attachment) is logged without the 'context' object.
SELECT event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       count(*) AS connections
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
  AND event.context IS NULL
GROUP BY event.src_ip, event.dest_ip, event.dest_port
ORDER BY connections DESC;

-- Alerts of the context-aware rules per rule and matched context ID, most frequent first.
-- A rule can match more than one ID, so an alert is counted once for each matched ID.
SELECT event.alert.signature_id AS signature_id,
       event.alert.signature AS signature,
       event.alert.action AS alert_action,
       matched_id,
       count(*) AS alerts
FROM nfw_alert_logs
CROSS JOIN UNNEST(event.context.matched) AS t(matched_id)
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY event.alert.signature_id, event.alert.signature, event.alert.action, matched_id
ORDER BY alerts DESC;

-- Alerts that matched one context ID, newest first.
-- Replace 'sg-0123456789abcdef0' with the context ID you are investigating.
SELECT from_iso8601_timestamp(event.timestamp) AS event_time,
       event.alert.action AS alert_action,
       event.alert.signature AS signature,
       event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.context.matched AS matched
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND contains(event.context.matched, 'sg-0123456789abcdef0')
ORDER BY event_time DESC;

-- Alerts with the full context of the connection: the alert log has only the matched IDs, so the context of the client
-- and of the server comes from the flow log record that started the connection, joined by 'flow_id'.
-- The flow record is written when the connection ends, so it can be in a later hour: the range of the flow log is wider.
SELECT from_iso8601_timestamp(a.event.timestamp) AS event_time,
       a.event.alert.signature AS signature,
       a.event.alert.action AS alert_action,
       a.event.context.matched AS matched,
       a.event.src_ip AS src_ip,
       a.event.dest_ip AS dest_ip,
       a.event.dest_port AS dest_port,
       f.event.context.src AS src_context,
       f.event.context.dst AS dst_context
FROM nfw_alert_logs AS a
LEFT JOIN nfw_flow_logs AS f
  ON f.event.flow_id = a.event.flow_id
 AND f.event.netflow.state IS NOT NULL
 AND f.region = 'sa-east-1'
 AND f.firewall = 'firewall-1'
 AND f.date >= '2026/12/03/00' AND f.date < '2026/12/04/06'
WHERE a.region = 'sa-east-1'
  AND a.firewall = 'firewall-1'
  AND a.date >= '2026/12/03/00' AND a.date < '2026/12/04/00'
ORDER BY event_time DESC
LIMIT 100;

-- Alerts of rules that do not use context (no 'context' object), per rule.
SELECT event.alert.signature_id AS signature_id,
       event.alert.signature AS signature,
       count(*) AS alerts
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.context IS NULL
GROUP BY event.alert.signature_id, event.alert.signature
ORDER BY alerts DESC;
