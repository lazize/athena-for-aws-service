-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Create table for AWS Network Firewall alert logs delivered to S3.
-- Partition on Region, firewall name and date with hour (yyyy/MM/dd/HH), so you can query by hour.
--
-- Expected S3 layout (the prefix is optional):
-- s3://<YOUR-BUCKET-NAME>/<PREFIX>/AWSLogs/<ACCOUNT-ID>/network-firewall/alert/<REGION>/<FIREWALL-NAME>/yyyy/MM/dd/HH/<file>.log.gz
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
-- Each record is a Suricata EVE JSON 'alert' event with AWS fields. Only the fields that Network Firewall logs are declared.
-- 'tls' and 'http' are filled only when the application protocol of the flow is TLS or HTTP.
-- 'verdict' and 'aws_category' are filled by the current versions of Network Firewall.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/firewall-logging-contents.html
--
-- The same table works for a firewall attached to a VPC (VPC endpoints) and for a firewall attached to a transit gateway.
-- Create one table for each S3 prefix where your firewalls deliver logs.
--
-- Context-aware rules (only transit gateway-attached firewalls): 'context.matched' has the context IDs (VPC, subnet,
-- transit gateway attachment or security group) that the rule matched. It is missing for the rules that do not use context.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/context-aware-rules-logging.html
--
-- Resolved IP validation (firewall policy with Route53ResolvedIPValidation):
-- 'route53_resolved_ip' is true when the Route 53 Resolver resolved the destination IP address for a domain, false when it
-- did not, and missing when the connection was not validated (for example a source outside the configured ranges).
-- 'route53_domain_validated' and 'route53_domain' are filled by the rules that use 'aws_route_53_resolved_domain'.
-- https://docs.aws.amazon.com/network-firewall/latest/developerguide/firewall-logging-resolved-domain.html
CREATE EXTERNAL TABLE IF NOT EXISTS nfw_alert_logs (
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
    ip_v: int,
    direction: string,
    tx_id: int,
    icmp_type: int,
    icmp_code: int,
    pkt_src: string,
    aws_category: string,
    tls_inspected: boolean,
    alert: struct<
      action: string,
      signature_id: bigint,
      rev: int,
      signature: string,
      category: string,
      severity: int
    >,
    verdict: struct<
      action: string
    >,
    tls: struct<
      sni: string,
      version: string,
      ja3: struct<
        hash: string
      >,
      ja4: string,
      client_alpns: array<string>
    >,
    http: struct<
      hostname: string,
      http_port: int,
      url: string,
      http_user_agent: string,
      http_method: string,
      protocol: string,
      status: int,
      length: bigint
    >,
    aws_metadata: struct<
      resource_arn: string
    >,
    context: struct<
      matched: array<string>
    >,
    route53_resolved_ip: boolean,
    route53_ttl_expiry_triggered: boolean,
    route53_domain_validated: boolean,
    route53_domain: string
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
LOCATION              's3://<YOUR-BUCKET-NAME>/<PREFIX>/AWSLogs/<YOUR-ACCOUNT-ID>/network-firewall/alert/'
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
  'storage.location.template' = 's3://<YOUR-BUCKET-NAME>/<PREFIX>/AWSLogs/<YOUR-ACCOUNT-ID>/network-firewall/alert/${region}/${firewall}/${date}/'
);
