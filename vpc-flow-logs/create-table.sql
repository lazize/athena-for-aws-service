-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Create table for VPC Flow Logs delivered to S3 in Parquet format.
-- Partition on account ID, Region, date (yyyy/MM/dd) and hour (HH).
--
-- Expected S3 layout (Parquet, hourly partitions enabled, Hive-compatible partitions disabled):
-- s3://<YOUR-BUCKET-NAME>/AWSLogs/<ACCOUNT-ID>/vpcflowlogs/<REGION>/yyyy/MM/dd/HH/<file>.log.parquet
--
-- INSTRUCTIONS
--
-- On LOCATION line, replace <YOUR-BUCKET-NAME> with your bucket name.
-- On 'storage.location.template' line, replace <YOUR-BUCKET-NAME> with your bucket name.
-- On 'projection.accid.values' line, replace the account IDs with yours, separated by a comma.
-- On 'projection.region.values' line, replace the Regions with yours, separated by a comma.
-- On 'projection.date.range' line, replace '2024/06/01' with the date of your oldest log. Attention, it must be in format yyyy/MM/dd. Do not remove NOW.
--   Logs older than this date are invisible to the table.
--
-- The columns below are all the flow log fields of the documentation (versions 2 to 12), with the name of the field
-- replacing '-' with '_'. Parquet columns are matched by name, so a field that is not in the log format of your
-- flow log returns NULL: the same table works for the default format and for any custom format.
-- The field 'region' is not a column because it is the partition column 'region'.
-- https://docs.aws.amazon.com/vpc/latest/userguide/flow-log-records.html
CREATE EXTERNAL TABLE IF NOT EXISTS vpclogs_parquet (
  version int,
  account_id string,
  interface_id string,
  srcaddr string,
  dstaddr string,
  srcport int,
  dstport int,
  protocol bigint,
  packets bigint,
  bytes bigint,
  start bigint,
  `end` bigint,
  action string,
  log_status string,
  vpc_id string,
  subnet_id string,
  instance_id string,
  tcp_flags int,
  type string,
  pkt_srcaddr string,
  pkt_dstaddr string,
  az_id string,
  sublocation_type string,
  sublocation_id string,
  pkt_src_aws_service string,
  pkt_dst_aws_service string,
  flow_direction string,
  traffic_path int,
  ecs_cluster_arn string,
  ecs_cluster_name string,
  ecs_container_instance_arn string,
  ecs_container_instance_id string,
  ecs_container_id string,
  ecs_second_container_id string,
  ecs_service_name string,
  ecs_task_definition_arn string,
  ecs_task_arn string,
  ecs_task_id string,
  reject_reason string,
  resource_id string,
  encryption_status int,
  instance_tag string,
  instance_tag_2 string,
  interface_tag string,
  interface_tag_2 string,
  asg_tag string,
  asg_tag_2 string,
  interface_type string,
  next_hop_interface_id string,
  next_hop_subnet_id string,
  next_hop_az_id string,
  next_hop_vpc_id string,
  next_hop_interface_type string,
  eks_cluster_arn string,
  eks_pod_name string,
  eks_pod_uid string,
  eks_pod_namespace string,
  eks_node_name string,
  eks_label_app string,
  eks_label_app_kubernetes_io_name string,
  eks_label_app_kubernetes_io_instance string,
  eks_label_app_kubernetes_io_managed_by string,
  eks_label_app_kubernetes_io_version string,
  eks_label_app_kubernetes_io_component string,
  eks_label_1 string,
  eks_label_2 string,
  eks_label_3 string,
  eks_label_4 string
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
