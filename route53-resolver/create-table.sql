-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Create table for Route 53 Resolver query log structure.
-- Partition on date, based on format yyyy/MM/dd, so you can query by day.
--
-- The columns follow the log format of the AWS documentation:
-- https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-query-logs-format.html
--
-- INSTRUCTIONS
--
-- On LOCATION line, replace <YOUR-BUCKET-NAME> and <YOUR-ACCOUNT-ID> with your bucket name and account ID, respectively.
-- On 'storage.location.template' line, replace <YOUR-BUCKET-NAME> and <YOUR-ACCOUNT-ID> with your bucket name and account ID, respectively.
-- On 'projection.vpc.values' line, replace 'vpc-123abc,vpc-456def' with your VPC IDs, separated by a comma.
-- On 'projection.date.range' line, replace '2023/06/01' with the date of your oldest log. Attention, it must be in format yyyy/MM/dd. Do not remove NOW.
--   Logs older than this date are invisible to the table.
CREATE EXTERNAL TABLE IF NOT EXISTS r53_rlogs (
  version string,
  account_id string,
  region string,
  vpc_id string,
  query_timestamp string,
  query_name string,
  query_type string,
  query_class string,
  rcode string,
  answers array<
    struct<
      Rdata: string,
      Type: string,
      Class: string
    >
  >,
  srcaddr string,
  srcport int,
  transport string,
  srcids struct<
    instance: string,
    resolver_endpoint: string,
    resolver_network_interface: string
  >,
  firewall_rule_action string,
  firewall_rule_group_id string,
  firewall_domain_list_id string
)
PARTITIONED BY (
  `date` string,
  `vpc` string
)
ROW FORMAT SERDE      'org.openx.data.jsonserde.JsonSerDe'
STORED AS INPUTFORMAT 'org.apache.hadoop.mapred.TextInputFormat'
OUTPUTFORMAT          'org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat'
LOCATION              's3://<YOUR-BUCKET-NAME>/AWSLogs/<YOUR-ACCOUNT-ID>/vpcdnsquerylogs/'
TBLPROPERTIES (
  'projection.enabled' = 'true',
  'projection.vpc.type' = 'enum',
  'projection.vpc.values' = 'vpc-123abc,vpc-456def',
  'projection.date.type' = 'date',
  'projection.date.range' = '2023/06/01,NOW',
  'projection.date.format' = 'yyyy/MM/dd',
  'projection.date.interval' = '1',
  'projection.date.interval.unit' = 'DAYS',
  'storage.location.template' = 's3://<YOUR-BUCKET-NAME>/AWSLogs/<YOUR-ACCOUNT-ID>/vpcdnsquerylogs/${vpc}/${date}/'
);
