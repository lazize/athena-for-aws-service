-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Create table for AWS Network Firewall flow logs delivered to S3.
-- Partition on Region, firewall name and date with hour (yyyy/MM/dd/HH), so you can query by hour.
--
-- Expected S3 layout (the prefix is optional):
-- s3://<YOUR-BUCKET-NAME>/<PREFIX>/AWSLogs/<ACCOUNT-ID>/network-firewall/flow/<REGION>/<FIREWALL-NAME>/yyyy/MM/dd/HH/<file>.log.gz
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/logging-s3.html
--
-- INSTRUCTIONS
--
-- On LOCATION line, replace <YOUR-BUCKET-NAME>, <PREFIX> and <YOUR-ACCOUNT-ID> with your bucket name, prefix and account ID.
--   If the logging configuration has no prefix, remove '<PREFIX>/'.
-- On 'storage.location.template' line, make the same replacements.
-- On 'projection.region.values' line, replace the Regions with yours, separated by a comma.
-- On 'projection.firewall.values' line, replace the firewall names with yours, separated by a comma.
-- On 'projection.date.range' line, replace '2025/01/01/00' with the date and hour of your oldest log. Attention, it must be in format yyyy/MM/dd/HH. Do not remove NOW.
--   Logs older than this date are invisible to the table.
--
-- Each record is a Suricata EVE JSON 'netflow' event. A netflow event is uni-directional: a connection has one record
-- for each direction, with the same 'flow_id'. The firewall logs a flow when it ends (or times out), and only the
-- traffic that reaches the stateful engine.
-- 'netflow.state', 'netflow.reason' and 'netflow.alerted' are filled only in the record of the direction that started
-- the connection. 'tcp' is filled only for TCP; 'icmp_type' and 'icmp_code' only for ICMP.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/firewall-logging-contents.html
--
-- The same table works for a firewall attached to a VPC (VPC endpoints) and for a firewall attached to a transit gateway.
-- Create one table for each S3 prefix where your firewalls deliver logs.
--
-- Context (only transit gateway-attached firewalls with a context store): 'context.src' has the IDs of the VPC, subnet,
-- transit gateway attachment and security groups of the client of the connection, and 'context.dst' the ones of the
-- server. Both records of a connection have the same values, so 'context.src' is the client also in the record of the reply.
-- 'context.dst' is missing when the server did not answer. 'context' is missing for the traffic without context.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/context-aware-rules-logging.html
--
-- Resolved IP validation (firewall policy with Route53ResolvedIPValidation): 'netflow.route53_resolved_ip' is filled only in
-- the record of the direction that started the connection. It is true when the Route 53 Resolver resolved the destination
-- IP address for a domain, false when it did not, and missing when the connection was not validated.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/firewall-logging-resolved-domain.html
CREATE EXTERNAL TABLE IF NOT EXISTS nfw_flow_logs (
  firewall_name string,
  availability_zone string,
  event_timestamp string,
  event struct<
    timestamp: string,
    flow_id: bigint,
    event_type: string,
    src_ip: string,
    src_port: int,
    dest_ip: string,
    dest_port: int,
    proto: string,
    app_proto: string,
    icmp_type: int,
    icmp_code: int,
    tls_inspected: boolean,
    netflow: struct<
      pkts: bigint,
      bytes: bigint,
      start: string,
      `end`: string,
      age: int,
      min_ttl: int,
      max_ttl: int,
      state: string,
      reason: string,
      alerted: boolean,
      tx_cnt: int,
      route53_resolved_ip: boolean,
      route53_ttl_expiry_triggered: boolean
    >,
    context: struct<
      src: array<string>,
      dst: array<string>
    >,
    tcp: struct<
      tcp_flags: string,
      syn: boolean,
      fin: boolean,
      rst: boolean,
      psh: boolean,
      ack: boolean,
      urg: boolean,
      ecn: boolean,
      cwr: boolean
    >
  >
)
PARTITIONED BY (
  `region` string,
  `firewall` string,
  `date` string
)
ROW FORMAT SERDE      'org.openx.data.jsonserde.JsonSerDe'
STORED AS INPUTFORMAT 'org.apache.hadoop.mapred.TextInputFormat'
OUTPUTFORMAT          'org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat'
LOCATION              's3://<YOUR-BUCKET-NAME>/<PREFIX>/AWSLogs/<YOUR-ACCOUNT-ID>/network-firewall/flow/'
TBLPROPERTIES (
  'projection.enabled' = 'true',
  'projection.region.type' = 'enum',
  'projection.region.values' = 'sa-east-1,us-east-1',
  'projection.firewall.type' = 'enum',
  'projection.firewall.values' = 'firewall-1,firewall-2',
  'projection.date.type' = 'date',
  'projection.date.range' = '2025/01/01/00,NOW',
  'projection.date.format' = 'yyyy/MM/dd/HH',
  'projection.date.interval' = '1',
  'projection.date.interval.unit' = 'HOURS',
  'storage.location.template' = 's3://<YOUR-BUCKET-NAME>/<PREFIX>/AWSLogs/<YOUR-ACCOUNT-ID>/network-firewall/flow/${region}/${firewall}/${date}/'
);
