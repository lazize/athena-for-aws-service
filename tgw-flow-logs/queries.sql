-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- More examples on link below
-- https://docs.aws.amazon.com/vpc/latest/tgw/tgw-flow-logs.html
--
-- Trino SELECT documentation
-- https://trino.io/docs/current/sql/select.html
--
-- Trino functions
-- https://trino.io/docs/current/functions.html
--
-- MUST use the table created by 'create-table.sql'.
--
-- ATTENTION: Always filter the partition columns 'accid', 'region', 'date' and 'hour'.
-- Without 'date' Athena projects one partition per day, Region and account since 'projection.date.range',
-- and a table with a long history is slow and expensive to query.
--
-- ATTENTION: A flow that crosses the transit gateway is logged twice: once as 'ingress', by the attachment where
-- it enters, and once as 'egress', by the attachment where it leaves. To sum bytes or packets, filter only one
-- direction (the queries below use 'ingress'), otherwise the volume is doubled.
--
-- The examples use the account 123412341234, the Region sa-east-1 and the day 2024/08/21.
-- Replace them with yours. Other values that are only examples (IP address, VPC, port) are marked with
-- "Replace" in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- Number of records per 'log_status' in one day.
-- OK is a record with traffic, NODATA means there was no traffic in the aggregation interval,
-- and SKIPDATA means some records were skipped by AWS during the interval.
SELECT log_status,
       count(*) AS count
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
GROUP BY log_status
ORDER BY log_status;

-- Days that have records with traffic in a range of days. Replace the two dates (yyyy/MM/dd) with your period.
-- Use it to find the days to analyze, and to check that the logs are being delivered.
SELECT date,
       count(*) AS records
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date BETWEEN '2024/08/01' AND '2024/08/31'
  AND log_status = 'OK'
GROUP BY date
ORDER BY date;

-- Flows of one hour with the codes translated to text (first 1000 records):
-- protocol name, start and end time in ISO 8601 (UTC) and TCP flags.
-- 'tcp_flags' is the sum of the flags seen in the aggregation interval: FIN (1), SYN (2), RST (4), PSH (8), ACK (16) and URG (32).
-- A record that has only ACK packets has the value 0, not 16.
SELECT protocol,
       CASE protocol
           WHEN 1 THEN 'ICMP'
           WHEN 6 THEN 'TCP'
           WHEN 17 THEN 'UDP'
           WHEN 41 THEN 'IPv6'
           WHEN 47 THEN 'GRE'
           WHEN 58 THEN 'ICMPv6'
           ELSE CAST(protocol AS varchar)
       END AS protocol_description,
       *,
       to_iso8601(from_unixtime(start)) AS start_time,
       to_iso8601(from_unixtime("end")) AS end_time,
       CASE
           WHEN tcp_flags = 0 THEN 'none'
           ELSE array_join(
                  filter(
                    ARRAY[
                      IF(bitwise_and(tcp_flags, 1) > 0, 'FIN'),
                      IF(bitwise_and(tcp_flags, 2) > 0, 'SYN'),
                      IF(bitwise_and(tcp_flags, 4) > 0, 'RST'),
                      IF(bitwise_and(tcp_flags, 8) > 0, 'PSH'),
                      IF(bitwise_and(tcp_flags, 16) > 0, 'ACK'),
                      IF(bitwise_and(tcp_flags, 32) > 0, 'URG')
                    ],
                    x -> x IS NOT NULL
                  ),
                  ', '
                )
       END AS tcp_flags_description
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND hour = '22'
  AND log_status = 'OK'
LIMIT 1000;

-- Volume of traffic per hour of one day, with the number of flows. Only 'ingress' records, so each flow is counted once.
-- 'gigabytes' is in GiB (bytes divided by 1024 three times).
SELECT hour,
       count(*) AS flows,
       sum(packets) AS packets,
       sum(bytes) AS bytes,
       round(sum(bytes) / power(1024e0, 3), 3) AS gigabytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
  AND flow_direction = 'ingress'
GROUP BY hour
ORDER BY hour;

-- Traffic between VPCs in one day: from the source VPC to the destination VPC, most bytes first.
-- Only 'ingress' records, so each flow is counted once.
SELECT tgw_src_vpc_id,
       tgw_dst_vpc_id,
       count(*) AS flows,
       sum(packets) AS packets,
       sum(bytes) AS bytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
  AND flow_direction = 'ingress'
GROUP BY tgw_src_vpc_id, tgw_dst_vpc_id
ORDER BY bytes DESC;

-- Traffic per attachment and direction in one day, most bytes first.
-- 'tgw_attachment_id' is the attachment that logged the flow and 'tgw_pair_attachment_id' is the other attachment of the flow.
SELECT tgw_attachment_id,
       tgw_pair_attachment_id,
       flow_direction,
       count(*) AS flows,
       sum(packets) AS packets,
       sum(bytes) AS bytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
GROUP BY tgw_attachment_id, tgw_pair_attachment_id, flow_direction
ORDER BY bytes DESC;

-- Top 20 pairs of source and destination address by bytes in one day.
-- Only 'ingress' records, so each flow is counted once.
SELECT srcaddr,
       dstaddr,
       count(*) AS flows,
       sum(packets) AS packets,
       sum(bytes) AS bytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
  AND flow_direction = 'ingress'
GROUP BY srcaddr, dstaddr
ORDER BY bytes DESC
LIMIT 20;

-- Top 20 destination ports by bytes in one day. Only 'ingress' records, so each flow is counted once.
-- 'protocol' is the IANA protocol number (6 is TCP and 17 is UDP). The ports of ICMP are 0.
SELECT dstport,
       protocol,
       count(*) AS flows,
       sum(bytes) AS bytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
  AND flow_direction = 'ingress'
GROUP BY dstport, protocol
ORDER BY bytes DESC
LIMIT 20;

-- Number of flows and bytes per protocol in one day, with the protocol name. Only 'ingress' records.
SELECT protocol,
       CASE protocol
           WHEN 1 THEN 'ICMP'
           WHEN 6 THEN 'TCP'
           WHEN 17 THEN 'UDP'
           WHEN 41 THEN 'IPv6'
           WHEN 47 THEN 'GRE'
           WHEN 58 THEN 'ICMPv6'
           ELSE CAST(protocol AS varchar)
       END AS protocol_description,
       count(*) AS flows,
       sum(bytes) AS bytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
  AND flow_direction = 'ingress'
GROUP BY protocol
ORDER BY bytes DESC;

-- Flows that lost packets in one day, most lost packets first.
-- no_route: the transit gateway had no route to the destination. blackhole: the route is a blackhole.
-- mtu_exceeded: the packet was bigger than the MTU. ttl_expired: the time to live of the packet reached zero.
SELECT flow_direction,
       tgw_attachment_id,
       tgw_src_vpc_id,
       tgw_dst_vpc_id,
       srcaddr,
       dstaddr,
       dstport,
       protocol,
       packets,
       packets_lost_no_route,
       packets_lost_blackhole,
       packets_lost_mtu_exceeded,
       packets_lost_ttl_expired
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
  AND (packets_lost_no_route > 0
       OR packets_lost_blackhole > 0
       OR packets_lost_mtu_exceeded > 0
       OR packets_lost_ttl_expired > 0)
ORDER BY packets_lost_no_route + packets_lost_blackhole + packets_lost_mtu_exceeded + packets_lost_ttl_expired DESC
LIMIT 100;

-- Total of lost packets per attachment and reason in one day.
SELECT tgw_attachment_id,
       flow_direction,
       sum(packets_lost_no_route) AS lost_no_route,
       sum(packets_lost_blackhole) AS lost_blackhole,
       sum(packets_lost_mtu_exceeded) AS lost_mtu_exceeded,
       sum(packets_lost_ttl_expired) AS lost_ttl_expired
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
GROUP BY tgw_attachment_id, flow_direction
ORDER BY tgw_attachment_id, flow_direction;

-- Traffic that crosses Availability Zones through the transit gateway in one day (source AZ is different from destination AZ).
-- Only 'ingress' records, so each flow is counted once. Flows without a known AZ ('-'), such as the ones lost for no route, are ignored.
-- An empty result means that all the traffic stayed in the AZ of the source.
SELECT tgw_src_az_id,
       tgw_dst_az_id,
       count(*) AS flows,
       sum(bytes) AS bytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/20'
  AND log_status = 'OK'
  AND flow_direction = 'ingress'
  AND tgw_src_az_id <> '-'
  AND tgw_dst_az_id <> '-'
  AND tgw_src_az_id <> tgw_dst_az_id
GROUP BY tgw_src_az_id, tgw_dst_az_id
ORDER BY bytes DESC;

-- Flows of one IP address (as source or as destination) in one hour, oldest first.
-- Replace '10.1.0.165' with the IP address you are investigating.
SELECT from_unixtime(start) AS start_time,
       flow_direction,
       tgw_src_vpc_id,
       tgw_dst_vpc_id,
       srcaddr,
       srcport,
       dstaddr,
       dstport,
       protocol,
       packets,
       bytes,
       tcp_flags
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND hour = '22'
  AND log_status = 'OK'
  AND '10.1.0.165' IN (srcaddr, dstaddr)
ORDER BY start;

-- Traffic from and to AWS services in one day. 'pkt_src_aws_service' and 'pkt_dst_aws_service' have the service of the
-- address when it is in the IP ranges of AWS (for example S3 or EC2), and '-' otherwise. Only 'ingress' records.
SELECT pkt_src_aws_service,
       pkt_dst_aws_service,
       count(*) AS flows,
       sum(bytes) AS bytes
FROM tgw_flow_logs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/08/21'
  AND log_status = 'OK'
  AND flow_direction = 'ingress'
  AND (pkt_src_aws_service <> '-' OR pkt_dst_aws_service <> '-')
GROUP BY pkt_src_aws_service, pkt_dst_aws_service
ORDER BY bytes DESC;
