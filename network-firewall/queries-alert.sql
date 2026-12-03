-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- More examples on link below
-- https://docs.aws.amazon.com/athena/latest/ug/querying-network-firewall-logs.html
--
-- Trino SELECT documentation
-- https://trino.io/docs/current/sql/select.html
--
-- Trino functions
-- https://trino.io/docs/current/functions.html
--
-- MUST use the table created by 'create-table-alert.sql'.
--
-- ATTENTION: How to filter the partition columns
-- * Filter 'region' and 'firewall' with the values of your firewall.
-- * The partition 'date' has one value per hour and the value is a string in the format 'yyyy/MM/dd/HH'.
--   Use a half-open range with the full format: date >= '2026/12/03/00' AND date < '2026/12/04/00'
-- * Do not use date = '2026/12/03'. It compares with a value that is not a partition, so the result is empty.
--
-- An alert record is written when a stateful rule with the action 'alert', or 'drop' / 'reject', matches the traffic.
-- event.alert.action is 'allowed' or 'blocked'. event.verdict.action is the action of the firewall: 'alert', 'drop' or 'reject'.
--
-- The examples use the Region sa-east-1, the firewall 'firewall-1' and the day 2026/12/03.
-- Replace them with yours. Other values that are only examples (signature ID, IP address, domain) are marked with
-- "Replace" in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- The 100 most recent alerts of the period, with the main fields and the time converted to a timestamp (UTC).
SELECT from_iso8601_timestamp(event.timestamp) AS event_time,
       availability_zone,
       event.alert.action AS alert_action,
       event.verdict.action AS verdict_action,
       event.alert.signature_id AS signature_id,
       event.alert.signature AS signature,
       event.proto AS proto,
       event.app_proto AS app_proto,
       event.src_ip AS src_ip,
       event.src_port AS src_port,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       coalesce(event.tls.sni, event.http.hostname) AS domain
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
ORDER BY event_time DESC
LIMIT 100;

-- Number of alerts per hour and per action, to see when the rules matched and how many connections were blocked.
SELECT date,
       event.alert.action AS alert_action,
       count(*) AS alerts
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY date, event.alert.action
ORDER BY date, alert_action;

-- Number of alerts per rule (signature), most frequent first.
-- 'resource_arn' is the rule group of the rule, because the same signature ID can exist in different rule groups.
SELECT event.alert.signature_id AS signature_id,
       event.alert.signature AS signature,
       event.alert.action AS alert_action,
       event.aws_metadata.resource_arn AS resource_arn,
       count(*) AS alerts
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY event.alert.signature_id, event.alert.signature, event.alert.action, event.aws_metadata.resource_arn
ORDER BY alerts DESC;

-- Connections blocked by the firewall (drop or reject), newest first.
SELECT from_iso8601_timestamp(event.timestamp) AS event_time,
       event.verdict.action AS verdict_action,
       event.alert.signature_id AS signature_id,
       event.alert.signature AS signature,
       event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.app_proto AS app_proto,
       coalesce(event.tls.sni, event.http.hostname) AS domain
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.alert.action = 'blocked'
ORDER BY event_time DESC;

-- Domains that matched a rule, from the TLS SNI or the HTTP Host header, per action, most frequent first.
-- Use it to see which domains were blocked and which ones only generated an alert.
SELECT coalesce(event.tls.sni, event.http.hostname) AS domain,
       event.app_proto AS app_proto,
       event.alert.action AS alert_action,
       count(*) AS alerts,
       count(DISTINCT event.src_ip) AS sources
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND coalesce(event.tls.sni, event.http.hostname) IS NOT NULL
GROUP BY coalesce(event.tls.sni, event.http.hostname), event.app_proto, event.alert.action
ORDER BY alerts DESC;

-- Source IP addresses that generated the most alerts, with the number of rules and destinations involved.
-- A source with many blocked alerts or many destinations is a candidate for investigation.
SELECT event.src_ip AS src_ip,
       count(*) AS alerts,
       count_if(event.alert.action = 'blocked') AS blocked,
       count(DISTINCT event.alert.signature_id) AS signatures,
       count(DISTINCT event.dest_ip) AS destinations
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY event.src_ip
ORDER BY alerts DESC
LIMIT 20;

-- Alerts of one rule, newest first.
-- Replace 1000003 with the signature ID (sid) of your rule.
SELECT from_iso8601_timestamp(event.timestamp) AS event_time,
       event.alert.action AS alert_action,
       event.src_ip AS src_ip,
       event.src_port AS src_port,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       coalesce(event.tls.sni, event.http.hostname) AS domain
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.alert.signature_id = 1000003
ORDER BY event_time DESC;

-- Alerts of one IP address, as source or as destination, oldest first.
-- Replace '10.99.2.76' with the IP address you are investigating.
SELECT from_iso8601_timestamp(event.timestamp) AS event_time,
       event.alert.action AS alert_action,
       event.alert.signature AS signature,
       event.src_ip AS src_ip,
       event.src_port AS src_port,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       coalesce(event.tls.sni, event.http.hostname) AS domain
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND '10.99.2.76' IN (event.src_ip, event.dest_ip)
ORDER BY event_time;

-- HTTP requests that matched a rule: host, URL, method and user agent, most frequent first.
-- These fields are only available for HTTP without TLS, or with TLS inspection.
SELECT event.http.hostname AS hostname,
       event.http.url AS url,
       event.http.http_method AS http_method,
       event.http.http_user_agent AS user_agent,
       event.alert.action AS alert_action,
       count(*) AS alerts
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.app_proto = 'http'
GROUP BY event.http.hostname, event.http.url, event.http.http_method, event.http.http_user_agent, event.alert.action
ORDER BY alerts DESC;

-- TLS connections that matched a rule, per SNI, TLS version and JA4 fingerprint of the client, most frequent first.
-- The JA4 fingerprint identifies the TLS client (browser, library, malware) without decrypting the traffic.
SELECT event.tls.sni AS sni,
       event.tls.version AS tls_version,
       event.tls.ja4 AS ja4,
       event.alert.action AS alert_action,
       count(*) AS alerts,
       count(DISTINCT event.src_ip) AS sources
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.app_proto = 'tls'
GROUP BY event.tls.sni, event.tls.version, event.tls.ja4, event.alert.action
ORDER BY alerts DESC;

-- Alerts of the URL and domain category rules, per category (rules with 'aws_domain_category' or 'aws_url_category').
-- 'aws_category' is a JSON array as text, for example ["Search Engines and Portals"]. It is empty for the other rules.
SELECT category,
       event.alert.action AS alert_action,
       count(*) AS alerts
FROM nfw_alert_logs
CROSS JOIN UNNEST(CAST(json_parse(event.aws_category) AS array(varchar))) AS t(category)
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.aws_category LIKE '[%'
GROUP BY category, event.alert.action
ORDER BY alerts DESC;

-- Alerts per Availability Zone of the firewall endpoint, to check how the traffic is distributed between the endpoints.
SELECT availability_zone,
       event.alert.action AS alert_action,
       count(*) AS alerts
FROM nfw_alert_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY availability_zone, event.alert.action
ORDER BY availability_zone, alert_action;
