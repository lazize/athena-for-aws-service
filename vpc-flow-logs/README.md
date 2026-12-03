# VPC Flow Logs
VPC Flow Logs can be delivered to S3 in Parquet format. Parquet files are smaller and Athena reads only the columns of the query, which reduces cost and runtime.
Example:  
`s3://<YOUR-BUCKET-NAME>/AWSLogs/123412341234/vpcflowlogs/sa-east-1/2024/06/05/17/123412341234_vpcflowlogs_sa-east-1_fl-0123456789abcdef0_20240605T1700Z_97f175e1.log.parquet`
## Requirements
The flow log must be created with these options:
* Destination: Amazon S3
* Log file format: Parquet
* Hive-compatible S3 prefix: disabled
* Partition logs by time: every 1 hour (60 minutes)
Based on this pattern the table is partitioned by account ID, Region, date (`yyyy/MM/dd`) and hour (`HH`).
## Usage
* [Create table](/vpc-flow-logs/create-table.sql)
* [Query](/vpc-flow-logs/queries.sql)
Always filter the partition columns `accid`, `region`, `date` and `hour` in your queries.
## Cross Availability Zone traffic
The queries to measure the traffic between Availability Zones use the `az_id`, `pkt_srcaddr`, `pkt_dstaddr` and `flow_direction` fields. They sum only the `egress` records, because a flow between two network interfaces that both have flow logs is logged by each one of them.
