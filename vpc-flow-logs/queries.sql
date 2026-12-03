-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- More examples on link below
-- https://docs.aws.amazon.com/athena/latest/ug/vpc-flow-logs.html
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
-- The examples use the account 123412341234, the Region sa-east-1 and the day 2024/06/05.
-- Replace them with yours. Other values that are only examples (network interface, IP address) are marked with
-- "Replace" in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- Flows that were rejected in one hour (first 100 records).
-- A flow is rejected, for example, when a security group or a network ACL does not allow it.
SELECT *
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05'
  AND hour = '17'
  AND action = 'REJECT'
LIMIT 100;

-- Number of records per 'log_status' in one day.
-- OK is a record with traffic, NODATA means there was no traffic in the aggregation interval,
-- and SKIPDATA means some records were skipped by AWS during the interval.
SELECT log_status,
       count(*) AS count
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05'
GROUP BY log_status
ORDER BY log_status;

-- Time (UTC) of the first and of the last flow of one day.
-- Use it to check that the logs cover the whole day. A flow can start in the minute before the day starts.
SELECT to_iso8601(from_unixtime(min(start))) AS min_start_time,
       to_iso8601(from_unixtime(max(start))) AS max_start_time
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05';

-- Flows with traffic (log_status OK) of a range of days (first 100 records).
-- Replace the two dates (yyyy/MM/dd) with your period.
SELECT *
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date BETWEEN '2024/06/01' AND '2024/06/30'
  AND log_status = 'OK'
LIMIT 100;

-- Flows of one hour with the interface addresses ('srcaddr', 'dstaddr') and the original packet addresses
-- ('pkt_srcaddr', 'pkt_dstaddr') first, to compare them.
-- The two are different when the traffic goes through an intermediate layer, such as a NAT gateway.
SELECT srcaddr,
       dstaddr,
       pkt_srcaddr,
       pkt_dstaddr,
       *
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05'
  AND hour = '17'
  AND log_status = 'OK'
LIMIT 100;

-- Flows of one hour with the codes translated to text (first 1000 records):
-- protocol name, start and end time in ISO 8601 (UTC), TCP flags and the path of the traffic.
-- 'tcp_flags' only records FIN (1), SYN (2), RST (4) and SYN-ACK (18).
-- https://docs.aws.amazon.com/vpc/latest/userguide/flow-log-records.html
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
                      IF(bitwise_and(tcp_flags, 18) = 18, 'SYN-ACK'),
                      IF(bitwise_and(tcp_flags, 18) = 2, 'SYN'),
                      IF(bitwise_and(tcp_flags, 4) = 4, 'RST'),
                      IF(bitwise_and(tcp_flags, 1) = 1, 'FIN')
                    ],
                    x -> x IS NOT NULL
                  ),
                  ', '
                )
       END AS tcp_flags_description,
       CASE traffic_path
           WHEN 1 THEN 'Through another resource in the same VPC, including an AWS-managed network interface or an Outpost local gateway'
           WHEN 2 THEN 'Through an internet gateway or a gateway VPC endpoint'
           WHEN 3 THEN 'Through a virtual private gateway'
           WHEN 4 THEN 'Through an intra-region VPC peering connection'
           WHEN 5 THEN 'Through an inter-region VPC peering connection'
           WHEN 6 THEN 'Through a Local Zone or a Wavelength Zone'
           WHEN 7 THEN 'Through a gateway VPC endpoint'
           WHEN 8 THEN 'Through an internet gateway'
           WHEN 9 THEN 'Through an automated internet firewall'
           ELSE CAST(traffic_path AS varchar)
       END AS traffic_path_description
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05'
  AND hour = '17'
  AND log_status = 'OK'
LIMIT 1000;

-- Protocol numbers found in one day. Use it to know which values to translate in the query above.
SELECT DISTINCT protocol
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05'
  AND log_status = 'OK'
ORDER BY 1;

-- Accepted flows of one network interface that involve one IP address (as interface address or as original packet address),
-- on port 80, oldest first.
-- Replace 'eni-aaaa11111' with your network interface, '8.8.8.8' with the IP address and 80 with the port.
SELECT srcaddr,
       dstaddr,
       pkt_srcaddr,
       pkt_dstaddr,
       *
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05'
  AND hour = '17'
  AND log_status = 'OK'
  AND action = 'ACCEPT'
  AND interface_id = 'eni-aaaa11111'
  AND '8.8.8.8' IN (srcaddr, dstaddr, pkt_srcaddr, pkt_dstaddr)
  AND (srcport = 80 OR dstport = 80)
ORDER BY start;

-- Number of accepted flows per source address, for the same network interface and IP address of the query above, in one day.
-- Replace 'eni-aaaa11111' with your network interface and '8.8.8.8' with the IP address.
SELECT srcaddr,
       count(*) AS count
FROM vpclogs_parquet
WHERE accid = '123412341234'
  AND region = 'sa-east-1'
  AND date = '2024/06/05'
  AND log_status = 'OK'
  AND action = 'ACCEPT'
  AND interface_id = 'eni-aaaa11111'
  AND '8.8.8.8' IN (srcaddr, dstaddr, pkt_srcaddr, pkt_dstaddr)
GROUP BY srcaddr
ORDER BY count DESC;

-- Accepted egress traffic to the internet in one day, split into sent directly from the interface ('Direct')
-- or translated by an intermediate layer, for example a NAT gateway ('Translated (NAT)').
-- When 'pkt_srcaddr' is different from 'srcaddr' the record was captured on an intermediate layer.
-- The destination is the internet when it is an IPv4 address outside the private and special-use ranges.
WITH classified AS (
  SELECT srcaddr,
         pkt_srcaddr,
         CASE
             WHEN pkt_srcaddr = srcaddr THEN 'Direct'
             ELSE 'Translated (NAT)'
         END AS traffic_type
  FROM vpclogs_parquet
  WHERE accid = '123412341234'
    AND region = 'sa-east-1'
    AND date = '2024/06/05'
    AND log_status = 'OK'
    AND action = 'ACCEPT'
    AND flow_direction = 'egress'
    AND type = 'IPv4'
    AND NOT any_match(
          ARRAY['10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '100.64.0.0/10', '169.254.0.0/16', '127.0.0.0/8'],
          cidr -> contains(cidr, try_cast(pkt_dstaddr AS ipaddress))
        )
)
SELECT traffic_type,
       count(*) AS connections,
       count(DISTINCT pkt_srcaddr) AS unique_source_addresses,
       count(DISTINCT srcaddr) AS unique_interface_addresses
FROM classified
GROUP BY traffic_type;

-- Volume of traffic that crosses Availability Zones in a range of days. Replace the two dates (yyyy/MM/dd) with your period.
-- The AZ of an IP address is the 'az_id' of the interface that owns it: the interface that logs the address as
-- the original source on egress, or as the original destination on ingress.
-- Only egress records are summed, so each flow is counted once even when both interfaces log it.
-- IP addresses seen in more than one AZ in the period (reused addresses) are ignored.
-- The result is in bytes, KiB, MiB, GiB and TiB.
WITH t0 AS (
  SELECT *
  FROM vpclogs_parquet
  WHERE accid = '123412341234'
    AND region = 'sa-east-1'
    AND date BETWEEN '2024/06/01' AND '2024/06/30'
    AND log_status = 'OK'
),
ip_az AS (
  SELECT pkt_srcaddr AS pkt_addr, az_id
  FROM t0
  WHERE pkt_srcaddr <> '-'
    AND pkt_srcaddr = srcaddr
    AND flow_direction = 'egress'
  UNION
  SELECT pkt_dstaddr AS pkt_addr, az_id
  FROM t0
  WHERE pkt_dstaddr <> '-'
    AND pkt_dstaddr = dstaddr
    AND flow_direction = 'ingress'
),
ip_az_unique AS (
  SELECT pkt_addr,
         min(az_id) AS az_id
  FROM ip_az
  GROUP BY pkt_addr
  HAVING count(DISTINCT az_id) = 1
)
SELECT sum(t.bytes) AS bytes,
       round(sum(t.bytes) / 1024e0, 2) AS k_bytes,
       round(sum(t.bytes) / power(1024e0, 2), 2) AS m_bytes,
       round(sum(t.bytes) / power(1024e0, 3), 2) AS g_bytes,
       round(sum(t.bytes) / power(1024e0, 4), 4) AS t_bytes
FROM t0 AS t
JOIN ip_az_unique AS s ON s.pkt_addr = t.pkt_srcaddr
JOIN ip_az_unique AS d ON d.pkt_addr = t.pkt_dstaddr
WHERE t.flow_direction = 'egress'
  AND s.az_id <> d.az_id;

-- The flows behind the volume of the query above, for one day (first 1000 records).
-- 'src_az_id' and 'dst_az_id' are the Availability Zones of the source and of the destination.
-- It uses the same rules as the query above to find the AZ of each IP address.
WITH t0 AS (
  SELECT *
  FROM vpclogs_parquet
  WHERE accid = '123412341234'
    AND region = 'sa-east-1'
    AND date = '2024/06/05'
    AND log_status = 'OK'
),
ip_az AS (
  SELECT pkt_srcaddr AS pkt_addr, az_id
  FROM t0
  WHERE pkt_srcaddr <> '-'
    AND pkt_srcaddr = srcaddr
    AND flow_direction = 'egress'
  UNION
  SELECT pkt_dstaddr AS pkt_addr, az_id
  FROM t0
  WHERE pkt_dstaddr <> '-'
    AND pkt_dstaddr = dstaddr
    AND flow_direction = 'ingress'
),
ip_az_unique AS (
  SELECT pkt_addr,
         min(az_id) AS az_id
  FROM ip_az
  GROUP BY pkt_addr
  HAVING count(DISTINCT az_id) = 1
)
SELECT s.az_id AS src_az_id,
       d.az_id AS dst_az_id,
       t.*
FROM t0 AS t
JOIN ip_az_unique AS s ON s.pkt_addr = t.pkt_srcaddr
JOIN ip_az_unique AS d ON d.pkt_addr = t.pkt_dstaddr
WHERE t.flow_direction = 'egress'
  AND s.az_id <> d.az_id
LIMIT 1000;
