-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- More examples on link below
-- https://docs.aws.amazon.com/athena/latest/ug/waf-logs.html#query-examples-waf-logs
--
-- Trino SELECT documentation
-- https://trino.io/docs/current/sql/select.html
--
-- Trino functions
-- https://trino.io/docs/current/functions.html
--
-- MUST use table with partition based on pattern 'yyyy/MM/dd/HH/mm'
--
-- ATTENTION: How to filter the partition column 'date'
-- The partition has one value per minute and the value is a string in the format 'yyyy/MM/dd/HH/mm'.
-- * Always filter 'date'. Without a filter, Athena projects one partition per minute since 'projection.date.range'
--   (more than 500,000 partitions per year) and the query does not finish in a reasonable time.
-- * Use a half-open range with the full format: date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
-- * Do not use date = '2026/01/30' or date <= '2026/01/30'. They compare with a value that is not a partition,
--   so the result is empty.
-- * The wider the range, the more partitions Athena projects and the longer the query takes before it reads any data.
--
-- The examples use the day 2026/01/30. Replace the 'date' range with the period you want to analyze.
-- Values that are only examples (IP address, request ID, rule name, CIDR) are marked with "Replace" in the comment of the query.
--
-- ATTENTION: Please make sure you are using Athena engine version 3
-- #############################################################
-- Number of requests per client IP in the period, most active first.
SELECT COUNT(*) AS count,
       httprequest.clientip
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
GROUP BY httprequest.clientip
ORDER BY count DESC, httprequest.clientip ASC;

-- Requests whose client IP belongs to a CIDR block.
-- Replace '18.68.1.0/24' with your CIDR block.
-- 'contains' is a Trino function. 'try_cast' returns NULL, instead of failing the query, for a value that is not an IP address.
SELECT httprequest.clientip
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
  AND contains('18.68.1.0/24', try_cast(httprequest.clientip AS ipaddress));

-- Every log record of one request, with all the rules that evaluated it.
-- Replace the value with the request ID you are investigating (field 'httprequest.requestid').
SELECT *
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
  AND httprequest.requestid = '1-62d363b0-782fbba84b18907e79a06698'
ORDER BY timestamp DESC;

-- Values of the field 'action' found in the period (for example ALLOW, BLOCK and COUNT).
-- Use it to know which values to use in the filters of the other queries.
SELECT DISTINCT action
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00';

-- Values of the field 'terminatingruletype' found in the period (for example REGULAR, MANAGED_RULE_GROUP and RATE_BASED).
-- The terminating rule is the rule that decided the action of the request.
SELECT DISTINCT terminatingruletype
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00';

-- Complete records of the requests that WAF blocked, newest first.
-- The value of 'action' is case-sensitive.
SELECT *
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
  AND action = 'BLOCK'
ORDER BY timestamp DESC;

-- The 100 most recent records of the period. Change LIMIT to get more or fewer records.
-- 'unixtime' is 'timestamp' (epoch in milliseconds) converted to a date and time in UTC.
SELECT from_unixtime(timestamp / 1000) AS unixtime,
       *
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
ORDER BY timestamp DESC
LIMIT 100;

-- Number of requests per client IP and per day, newest day first.
-- 'day' is the first 10 characters of the partition (yyyy/MM/dd).
-- A wide range takes longer, because Athena projects one partition per minute.
SELECT substr(date, 1, 10) AS day,
       httprequest.clientip,
       COUNT(*) AS count
FROM waf_logs
WHERE date >= '2026/01/24/00/00' AND date < '2026/01/31/00/00'
GROUP BY substr(date, 1, 10), httprequest.clientip
ORDER BY day DESC, count DESC;

-- Number of requests per terminating rule, to see which rules (or managed rule groups) decide most of the requests.
SELECT terminatingruleid,
       COUNT(*) AS count
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
GROUP BY terminatingruleid
ORDER BY count DESC;

-- Requests of one client IP that were blocked, oldest first.
-- Replace '18.68.1.83' with the IP address you are investigating.
SELECT *
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
  AND httprequest.clientip = '18.68.1.83'
  AND action = 'BLOCK'
ORDER BY timestamp;

-- Requests blocked by a managed rule group, with the rule inside the group that matched.
-- 'terminatingruleid' is the rule group, 'ruleid' is the rule of the group that terminated the request.
SELECT from_unixtime(timestamp / 1000) AS timestamp,
       terminatingruletype,
       terminatingruleid,
       element_at(filter(rulegrouplist, x -> x.terminatingrule IS NOT NULL), 1).terminatingrule.ruleid AS ruleid,
       httprequest.clientip AS clientip,
       httprequest.uri AS uri,
       httprequest.args AS args
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
  AND action = 'BLOCK'
  AND terminatingruletype = 'MANAGED_RULE_GROUP'
ORDER BY timestamp;

-- Requests that matched a rule with the action COUNT, grouped by the final action of the request.
-- Replace 'rate-limit-count' with the name of your rule.
-- A rate based rule only matches when the number of requests is higher than the limit of the rule.
SELECT action,
       COUNT(*) AS count
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
  AND any_match(nonterminatingmatchingrules, x -> x.ruleid = 'rate-limit-count' AND x.action = 'COUNT')
GROUP BY action
ORDER BY action;

-- Number of requests per client IP in windows of 5 minutes (UTC), most active first.
-- The window is the timestamp (epoch in milliseconds) divided by 300,000 and truncated, which is the start of the 5 minutes.
SELECT format_datetime(from_unixtime(timestamp / 300000 * 300), 'yyyy-MM-dd HH:mm') AS timerange,
       httprequest.clientip,
       COUNT(*) AS ip_count
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
GROUP BY 1, httprequest.clientip
ORDER BY ip_count DESC;

-- Number of requests per client IP in windows of 1 minute (UTC), most active first.
SELECT date_trunc('minute', from_unixtime(timestamp / 1000)) AS timerange,
       httprequest.clientip,
       COUNT(*) AS ip_count
FROM waf_logs
WHERE date >= '2026/01/30/00/00' AND date < '2026/01/31/00/00'
GROUP BY 1, httprequest.clientip
ORDER BY ip_count DESC;
