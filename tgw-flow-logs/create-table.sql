-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Create table for Transit Gateway Flow Logs delivered to S3 in Parquet format.
-- Partition on account ID, Region, date (yyyy/MM/dd) and hour (HH).
--
-- Expected S3 layout (Parquet, hourly partitions enabled, Hive-compatible partitions disabled):
-- s3://<YOUR-BUCKET-NAME>/AWSLogs/<ACCOUNT-ID>/vpcflowlogs/<REGION>/yyyy/MM/dd/HH/<file>.log.parquet
--
-- ATTENTION: Transit Gateway Flow Logs and VPC Flow Logs use the same folder name ('vpcflowlogs').
-- Deliver them to different buckets, or to different prefixes of the same bucket, otherwise
-- the files of both are read by the same table.
--
-- INSTRUCTIONS
--
-- On LOCATION line, replace <YOUR-BUCKET-NAME> with your bucket name (and prefix, if you use one).
-- On 'storage.location.template' line, replace <YOUR-BUCKET-NAME> with your bucket name (and prefix, if you use one).
-- On 'projection.accid.values' line, replace the account IDs with yours, separated by a comma.
-- On 'projection.region.values' line, replace the Regions with yours, separated by a comma.
-- On 'projection.date.range' line, replace '2024/06/01' with the date of your oldest log. Attention, it must be in format yyyy/MM/dd. Do not remove NOW.
--   Logs older than this date are invisible to the table.
--
-- The columns below are the fields of the flow log record of a transit gateway, in the order of the default format
-- plus the fields of versions 3 to 6. The field 'region' is the partition column 'region'.
-- Parquet columns are matched by name. Name the columns as the fields, replacing '-' with '_'.
-- https://docs.aws.amazon.com/vpc/latest/tgw/tgw-flow-logs.html
CREATE EXTERNAL TABLE IF NOT EXISTS tgw_flow_logs_parquet (
  version int,
  resource_type string,
  account_id string,
  tgw_id string,
  tgw_attachment_id string,
  tgw_src_vpc_account_id string,
  tgw_dst_vpc_account_id string,
  tgw_src_vpc_id string,
  tgw_dst_vpc_id string,
  tgw_src_subnet_id string,
  tgw_dst_subnet_id string,
  tgw_src_eni string,
  tgw_dst_eni string,
  tgw_src_az_id string,
  tgw_dst_az_id string,
  tgw_pair_attachment_id string,
  srcaddr string,
  dstaddr string,
  srcport int,
  dstport int,
  protocol bigint,
  packets bigint,
  bytes bigint,
  start bigint,
  `end` bigint,
  log_status string,
  type string,
  packets_lost_no_route bigint,
  packets_lost_blackhole bigint,
  packets_lost_mtu_exceeded bigint,
  packets_lost_ttl_expired bigint,
  tcp_flags int,
  flow_direction string,
  pkt_src_aws_service string,
  pkt_dst_aws_service string
)
PARTITIONED BY (
  accid string,
  region string,
  `date` string,
  hour string
)
ROW FORMAT SERDE      'org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe'
STORED AS INPUTFORMAT 'org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat'
OUTPUTFORMAT          'org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat'
LOCATION              's3://<YOUR-BUCKET-NAME>/AWSLogs/'
TBLPROPERTIES (
  'EXTERNAL' = 'true',
  'projection.enabled' = 'true',
  'projection.accid.type' = 'enum',
  'projection.accid.values' = '123412341234,123456123456',
  'projection.region.type' = 'enum',
  'projection.region.values' = 'sa-east-1,us-east-1,us-west-2,ap-south-1,eu-west-1',
  'projection.date.type' = 'date',
  'projection.date.range' = '2024/06/01,NOW',
  'projection.date.format' = 'yyyy/MM/dd',
  'projection.date.interval' = '1',
  'projection.date.interval.unit' = 'DAYS',
  'projection.hour.type' = 'integer',
  'projection.hour.range' = '0,23',
  'projection.hour.digits' = '2',
  'storage.location.template' = 's3://<YOUR-BUCKET-NAME>/AWSLogs/${accid}/vpcflowlogs/${region}/${date}/${hour}/'
);
