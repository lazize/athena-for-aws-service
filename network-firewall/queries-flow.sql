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
-- MUST use the table created by 'create-table-flow.sql'.
--
-- ATTENTION: How to filter the partition columns
-- * Filter 'region' and 'firewall' with the values of your firewall.
-- * The partition 'date' has one value per hour and the value is a string in the format 'yyyy/MM/dd/HH'.
--   Use a half-open range with the full format: date >= '2026/12/03/00' AND date < '2026/12/04/00'
-- * Do not use date = '2026/12/03'. It compares with a value that is not a partition, so the result is empty.
--
-- ATTENTION: A flow record is uni-directional. A connection has one record for each direction, with the same 'flow_id':
-- the record of the direction that started the connection (it has 'netflow.state') and the record of the reply.
-- To count connections, use only the records that have 'netflow.state' (event.netflow.state IS NOT NULL).
-- To sum the traffic of both directions, sum all the records.
--
-- The examples use the Region sa-east-1, the firewall 'firewall-1' and the day 2026/12/03.
-- Replace them with yours. Other values that are only examples (IP address, port) are marked with
-- "Replace" in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- The 100 most recent flows of the period, with the main fields and the times converted to timestamps (UTC).
SELECT from_iso8601_timestamp(event.netflow.start) AS flow_start,
       from_iso8601_timestamp(event.netflow."end") AS flow_end,
       event.flow_id AS flow_id,
       event.proto AS proto,
       event.app_proto AS app_proto,
       event.src_ip AS src_ip,
       event.src_port AS src_port,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.netflow.pkts AS pkts,
       event.netflow.bytes AS bytes,
       event.netflow.state AS state
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
ORDER BY flow_start DESC
LIMIT 100;

-- Connections and volume of traffic per hour. 'connections' counts only the record that started each connection,
-- and 'bytes' sums both directions.
-- 'megabytes' is in MiB (bytes divided by 1024 twice).
SELECT date,
       count_if(event.netflow.state IS NOT NULL) AS connections,
       sum(event.netflow.bytes) AS bytes,
       round(sum(event.netflow.bytes) / power(1024e0, 2), 2) AS megabytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY date
ORDER BY date;

-- Top 20 pairs of source and destination address by bytes, in the direction of the record.
SELECT event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       count(*) AS records,
       sum(event.netflow.pkts) AS pkts,
       sum(event.netflow.bytes) AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY event.src_ip, event.dest_ip
ORDER BY bytes DESC
LIMIT 20;

-- Number of connections and bytes per protocol and application protocol detected by the firewall, most bytes first.
-- 'app_proto' is detected from the content of the traffic, not from the port (for example 'tls', 'http', 'dns', 'ntp').
-- 'failed' means that the firewall could not detect the protocol, and 'unknown' that there was no data to inspect.
SELECT event.proto AS proto,
       event.app_proto AS app_proto,
       count_if(event.netflow.state IS NOT NULL) AS connections,
       sum(event.netflow.bytes) AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY event.proto, event.app_proto
ORDER BY bytes DESC;

-- Top 20 destination ports by number of connections, with the number of different sources.
SELECT event.proto AS proto,
       event.dest_port AS dest_port,
       count(*) AS connections,
       count(DISTINCT event.src_ip) AS sources,
       sum(event.netflow.bytes) AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
GROUP BY event.proto, event.dest_port
ORDER BY connections DESC
LIMIT 20;

-- Possible port scans: sources that tried many different destination ports or addresses.
-- Replace 100 with the minimum number of ports to report.
SELECT event.src_ip AS src_ip,
       event.proto AS proto,
       count(*) AS connections,
       count(DISTINCT event.dest_port) AS dest_ports,
       count(DISTINCT event.dest_ip) AS dest_ips,
       min(from_iso8601_timestamp(event.netflow.start)) AS first_seen,
       max(from_iso8601_timestamp(event.netflow.start)) AS last_seen
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
GROUP BY event.src_ip, event.proto
HAVING count(DISTINCT event.dest_port) >= 100
ORDER BY dest_ports DESC;

-- TCP connections that did not complete: the client sent SYN but there was no reply (state 'new').
-- Many of them to one destination can mean that the destination is down, or that the traffic is blocked after the firewall.
-- Many of them from one source to many destinations can mean a scan.
SELECT event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       count(*) AS attempts
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.proto = 'TCP'
  AND event.netflow.state = 'new'
  AND event.tcp.syn
  AND NOT coalesce(event.tcp.ack, false)
GROUP BY event.src_ip, event.dest_ip, event.dest_port
ORDER BY attempts DESC
LIMIT 50;

-- Connections that were reset (RST flag in any direction), per destination.
SELECT event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       count(DISTINCT event.flow_id) AS connections
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.proto = 'TCP'
  AND event.tcp.rst
GROUP BY event.dest_ip, event.dest_port
ORDER BY connections DESC
LIMIT 50;

-- Both directions of each connection in one row, joined by 'flow_id': bytes sent by the client and bytes of the reply.
-- Only TCP and UDP. The 100 connections with the most bytes are listed.
WITH requests AS (
  SELECT event.flow_id AS flow_id,
         event.proto AS proto,
         event.app_proto AS app_proto,
         event.src_ip AS client_ip,
         event.dest_ip AS server_ip,
         event.dest_port AS server_port,
         event.netflow.start AS flow_start,
         event.netflow.state AS state,
         event.netflow.bytes AS client_bytes
  FROM nfw_flow_logs
  WHERE region = 'sa-east-1'
    AND firewall = 'firewall-1'
    AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
    AND event.netflow.state IS NOT NULL
    AND event.proto IN ('TCP', 'UDP')
),
replies AS (
  SELECT event.flow_id AS flow_id,
         event.src_ip AS server_ip,
         event.netflow.bytes AS server_bytes
  FROM nfw_flow_logs
  WHERE region = 'sa-east-1'
    AND firewall = 'firewall-1'
    AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
    AND event.netflow.state IS NULL
)
SELECT from_iso8601_timestamp(q.flow_start) AS flow_start,
       q.proto,
       q.app_proto,
       q.client_ip,
       q.server_ip,
       q.server_port,
       q.state,
       q.client_bytes,
       coalesce(r.server_bytes, 0) AS server_bytes
FROM requests AS q
LEFT JOIN replies AS r ON r.flow_id = q.flow_id AND r.server_ip = q.server_ip
ORDER BY q.client_bytes + coalesce(r.server_bytes, 0) DESC
LIMIT 100;

-- Flows of one IP address, as source or as destination, oldest first.
-- Replace '10.99.2.76' with the IP address you are investigating.
SELECT from_iso8601_timestamp(event.netflow.start) AS flow_start,
       event.flow_id AS flow_id,
       event.proto AS proto,
       event.app_proto AS app_proto,
       event.src_ip AS src_ip,
       event.src_port AS src_port,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.netflow.pkts AS pkts,
       event.netflow.bytes AS bytes,
       event.netflow.state AS state,
       event.tcp.tcp_flags AS tcp_flags
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND '10.99.2.76' IN (event.src_ip, event.dest_ip)
ORDER BY flow_start
LIMIT 1000;

-- Connections that matched an alert rule ('netflow.alerted' is true). Use the 'flow_id' to find the alert in the alert log:
-- SELECT * FROM nfw_alert_logs WHERE ... AND event.flow_id = <flow_id>
SELECT from_iso8601_timestamp(event.netflow.start) AS flow_start,
       event.flow_id AS flow_id,
       event.app_proto AS app_proto,
       event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.netflow.state AS state,
       event.netflow.pkts AS pkts,
       event.netflow.bytes AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.alerted
ORDER BY flow_start;

-- Long connections: connections that lasted more than 60 seconds ('netflow.age' is the duration in seconds), longest first.
-- Replace 60 with the minimum duration to report.
SELECT event.src_ip AS src_ip,
       event.dest_ip AS dest_ip,
       event.dest_port AS dest_port,
       event.app_proto AS app_proto,
       event.netflow.age AS duration_seconds,
       event.netflow.bytes AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
  AND event.netflow.state IS NOT NULL
  AND event.netflow.age > 60
ORDER BY duration_seconds DESC
LIMIT 50;

-- Flows per Availability Zone of the firewall endpoint, to check how the traffic is distributed between the endpoints.
SELECT availability_zone,
       count_if(event.netflow.state IS NOT NULL) AS connections,
       sum(event.netflow.bytes) AS bytes
FROM nfw_flow_logs
WHERE region = 'sa-east-1'
  AND firewall = 'firewall-1'
  AND date >= '2026/12/03/00' AND date < '2026/12/04/00'
GROUP BY availability_zone
ORDER BY availability_zone;
