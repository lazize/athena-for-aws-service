# Amazon Athena for AWS Service

## Welcome

This repository contains instructions on how to use Amazon Athena to query logs from AWS services configured to send logs to S3 bucket.


## Pre-requisites

* [Athena engine version 3](https://docs.aws.amazon.com/athena/latest/ug/engine-versions-reference-0003.html)


## Usage

Each AWS service will have its own folder inside this repository. You will find instructions to create table and some example queries.

When possible it will use Athena partition projection, which can reduce query runtime and automate partition management by using the Athena partition [projection feature](https://docs.aws.amazon.com/athena/latest/ug/partition-projection.html). Partition projection automatically adds new partitions as new data is added. This removes the need for you to manually add partitions by using `ALTER TABLE ADD PARTITION`.

If you have requirement for a different partition, please open an issue and let's talk about it.


> **ATTENTION**  
> You will not find instructions on how to enable log on determined AWS service.  
> To enable it, check AWS service documentation.

* [AWS WAF v2](/wafv2/)
* [Route 53 Resolver](/route53-resolver/)
* [VPC Flow Logs](/vpc-flow-logs/)
* [Transit Gateway Flow Logs](/tgw-flow-logs/)
* [AWS Network Firewall](/network-firewall/)


## Check the partition projection

With partition projection, Athena does not list the bucket. It builds the S3 paths from the values in the table properties, so data in a folder that the projection does not generate is invisible to the table, and the query returns no rows and no error. This happens when a new account, Region, VPC or firewall starts to write logs and its value is not in `projection.<column>.values`, or when the logs are older than the start of `projection.<column>.range`.

[`tools/check-projection.py`](/tools/check-projection.py) compares the projection of your tables with the folders that exist in S3 and reports:

* enum values found in S3 and missing in the table (invisible data), and enum values configured without data;
* values of integer columns outside the range (invisible data);
* data older than the start of the date range (invisible data);
* the values found for injected columns.

It reads the AWS Glue Data Catalog and lists S3 folders only. It does not read objects and does not change anything. It needs Python 3 and the AWS CLI v2 with permissions `glue:GetDatabases`, `glue:GetTables`, `glue:GetTable` and `s3:ListBucket` on the log buckets.

```bash
# All the tables of all the databases
python3 tools/check-projection.py --region sa-east-1

# One database, or one table
python3 tools/check-projection.py --region sa-east-1 network_firewall
python3 tools/check-projection.py --region sa-east-1 default.r53_rlogs
```

Example of output. The table `r53_rlogs` does not see the logs of `vpc-789ghi`, and the table `vpclogs_parquet` projects partitions for an account and Regions without logs:

```text
### default.r53_rlogs
  enum vpc: 2 configured, 3 found in S3
    MISSING (data in S3 invisible to the table): vpc-789ghi
    configured without data: none
  date date: range start 2023/06/01, oldest data 2023/06/26: OK

### vpcflowlogs.vpclogs_parquet
  enum accid: 2 configured, 1 found in S3
    MISSING (data in S3 invisible to the table): none
    configured without data: 123456123456
  enum region: 5 configured, 1 found in S3
    MISSING (data in S3 invisible to the table): none
    configured without data: ap-south-1, eu-west-1, us-east-1, us-west-2
  date date: range start 2024/06/01, oldest data 2024/06/04: OK

### route53_resolver_logs.query_logs
  enum account_id: 1 configured, 1 found in S3
    MISSING (data in S3 invisible to the table): none
    configured without data: none
  injected vpc_id: values found in S3: vpc-123abc
  integer year: range 2026..2030, found 2025..2026
    OUTSIDE THE RANGE (invisible): 2025

2 problem(s) found
```

The exit code is 1 when invisible data is found, so you can run it on a schedule. To fix a missing enum value, add it to the table without recreating it:

```sql
ALTER TABLE r53_rlogs SET TBLPROPERTIES ('projection.vpc.values' = 'vpc-123abc,vpc-456def,vpc-789ghi')
```


## Security

See [CONTRIBUTING](CONTRIBUTING.md) for more information.


## License

This project is licensed under the GNU General Public License v3.0 only (SPDX: `GPL-3.0-only`). See the [LICENSE](LICENSE) file.


## Disclaimer

The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).