# Transit Gateway Flow Logs
Transit Gateway Flow Logs can be delivered to S3 in Parquet format. Parquet files are smaller and Athena reads only the columns of the query, which reduces cost and runtime.
Example:  
`s3://<YOUR-BUCKET-NAME>/AWSLogs/123412341234/vpcflowlogs/sa-east-1/2024/08/21/22/123412341234_vpcflowlogs_sa-east-1_fl-0123456789abcdef0_20240821T2200Z_c863bbf5.log.parquet`
## Requirements
The flow log must be created with these options:
* Resource: the transit gateway
* Destination: Amazon S3
* Log file format: Parquet
* Hive-compatible S3 prefix: disabled
* Partition logs by time: every 1 hour (60 minutes)
* Log record format: the default fields, plus the fields of the table (see [Create table](/tgw-flow-logs/create-table.sql))
Based on this pattern the table is partitioned by account ID, Region, date (`yyyy/MM/dd`) and hour (`HH`).
> **ATTENTION**  
> Transit Gateway Flow Logs and VPC Flow Logs use the same folder name (`vpcflowlogs`).
> Deliver them to different buckets, or to different prefixes of the same bucket.
## Usage
* [Create table](/tgw-flow-logs/create-table.sql)
* [Query](/tgw-flow-logs/queries.sql)
Always filter the partition columns `accid`, `region`, `date` and `hour` in your queries.
## Flow direction
A flow that crosses the transit gateway is logged twice: as `ingress` by the attachment where it enters and as `egress` by the attachment where it leaves. The queries that sum bytes or packets filter one direction (`ingress`), otherwise the volume is doubled.
