-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- More examples on link below
-- https://docs.aws.amazon.com/athena/latest/ug/querying-r53-resolver-logs.html
--
-- Trino SELECT documentation
-- https://trino.io/docs/current/sql/select.html
--
-- Trino functions
-- https://trino.io/docs/current/functions.html
--
-- MUST use table with partition based on pattern 'yyyy/MM/dd'
--
-- Always filter the partition column 'date' (and 'vpc' when you know the VPC) to limit the data Athena scans.
-- Example: date = '2023/06/26' or date BETWEEN '2023/06/01' AND '2023/06/30'
--
-- The examples use the day 2023/06/26. Replace the 'date' filter with the period you want to analyze.
-- Values that are only examples (instance ID, domain list ID, IP address, domain pattern) are marked with "Replace"
-- in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- The 100 most recent queries of one day, from all VPCs of the table.
-- To read only one VPC add: AND vpc = 'vpc-123abc'
SELECT *
FROM r53_rlogs
WHERE date = '2023/06/26'
ORDER BY query_timestamp DESC
LIMIT 100;

-- Number of queries that matched a DNS Firewall rule with the action ALERT, per domain list.
-- ALERT only logs the match, the query is answered normally.
SELECT firewall_domain_list_id,
       COUNT(*) AS count
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND firewall_rule_action = 'ALERT'
GROUP BY firewall_domain_list_id
ORDER BY count DESC;

-- Queries that matched a DNS Firewall rule with the action BLOCK, newest first.
SELECT *
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND firewall_rule_action = 'BLOCK'
ORDER BY query_timestamp DESC;

-- Queries that did not match any DNS Firewall rule ('firewall_rule_action' IS NULL), which is most of the queries.
-- The result is limited to 100 records.
SELECT *
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND firewall_rule_action IS NULL
LIMIT 100;

-- Queries that matched one DNS Firewall domain list.
-- Replace 'rslvr-fdl-73a8806427d' with the ID of the domain list (field 'firewall_domain_list_id').
SELECT *
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND firewall_domain_list_id = 'rslvr-fdl-73a8806427d';

-- Number of queries per domain name, most queried first.
SELECT query_name,
       COUNT(*) AS count
FROM r53_rlogs
WHERE date = '2023/06/26'
GROUP BY query_name
ORDER BY count DESC, query_name ASC;

-- Domain names queried by one EC2 instance, most queried first.
-- Replace 'i-a18e488172db' with the ID of your instance (field 'srcids.instance').
SELECT query_name,
       COUNT(*) AS count
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND srcids.instance = 'i-a18e488172db'
GROUP BY query_name
ORDER BY count DESC, query_name ASC;

-- Queries whose domain name matches a pattern, newest first.
-- Replace '%.com.br.' with your pattern. '%' is the wildcard, and the names in the log end with a dot.
SELECT *
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND query_name LIKE '%.com.br.'
ORDER BY query_timestamp DESC;

-- Queries inside a time range (UTC) of one day, newest first.
-- Replace the 'date' and the two times with your period (ISO 8601, as in the field 'query_timestamp').
-- The filter on 'date' limits the data Athena reads, the filter on the time limits the result.
SELECT query_timestamp,
       srcids.instance,
       srcaddr,
       srcport,
       query_name,
       rcode
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND from_iso8601_timestamp(query_timestamp)
        BETWEEN from_iso8601_timestamp('2023-06-26T15:00:00Z')
            AND from_iso8601_timestamp('2023-06-26T15:50:00Z')
ORDER BY query_timestamp DESC;

-- The 1000 most recent queries of a range of days. Replace the two dates (yyyy/MM/dd) with your period.
SELECT query_timestamp,
       srcids.instance,
       srcaddr,
       srcport,
       query_name,
       rcode
FROM r53_rlogs
WHERE date BETWEEN '2023/06/01' AND '2023/06/30'
ORDER BY query_timestamp DESC
LIMIT 1000;

-- Queries that matched any DNS Firewall rule (ALERT or BLOCK), with the name of the domain list that matched.
-- Replace the IDs and the names with the domain lists of your account. The other IDs are shown as they are.
SELECT *,
       CASE firewall_domain_list_id
           WHEN 'rslvr-fdl-73a8806427d' THEN 'BlockedCountries'
           WHEN 'rslvr-fdl-0443f004ad4' THEN 'AWSManagedDomainsAmazonGuardDutyThreatList'
           WHEN 'rslvr-fdl-12cb7624fd5' THEN 'AWSManagedDomainsBotnetCommandandControl'
           WHEN 'rslvr-fdl-2c0855d49ab' THEN 'AWSManagedDomainsMalwareDomainList'
           WHEN 'rslvr-fdl-eb3ed7a4492' THEN 'AWSManagedDomainsAggregateThreatList'
           ELSE firewall_domain_list_id
       END AS domain_list_name
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND firewall_rule_action IS NOT NULL;

-- Queries that returned no answer ('answers' is empty), newest first.
-- Check 'rcode' for the reason: NOERROR means the name exists but has no record of the type asked (for example AAAA), NXDOMAIN means the name does not exist.
SELECT query_timestamp,
       srcids.instance,
       srcaddr,
       srcport,
       query_name,
       rcode,
       answers
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND cardinality(answers) = 0
ORDER BY query_timestamp DESC;

-- Queries that were answered with a specific value. The example is the IP address of ec2messages.
-- Replace '52.94.206.147' with the IP address or name you are looking for (field 'Rdata' of the answers).
-- UNNEST creates one row per answer, so a query with several answers is listed once for each matching answer.
SELECT query_timestamp,
       srcids.instance,
       srcaddr,
       srcport,
       query_name,
       rcode,
       answer.Rdata
FROM r53_rlogs
CROSS JOIN UNNEST(answers) AS t(answer)
WHERE date = '2023/06/26'
  AND answer.Rdata = '52.94.206.147';

-- All queries of one EC2 instance, newest first.
-- Replace 'i-a685127cbc49' with the ID of your instance (field 'srcids.instance').
SELECT *
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND srcids.instance = 'i-a685127cbc49'
ORDER BY query_timestamp DESC;

-- Consistency check: the field 'vpc_id' of the log must be the same as the partition 'vpc' (the folder of the file).
-- It returns a row only when a log file was moved to the folder of another VPC. An empty result is the expected one.
SELECT vpc_id,
       vpc
FROM r53_rlogs
WHERE date = '2023/06/26'
  AND vpc_id <> vpc;
