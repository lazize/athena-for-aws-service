-- SPDX-License-Identifier: GPL-3.0-only
--
-- For LICENSE information, please check the source repository:
-- https://github.com/lazize/athena-for-aws-service
--
-- The opinions expressed in this repository and code are my own and not necessarily those of my employer (past, present and future).
--------------------------------------------------------------------------------------
-- Create table for WAF v2 log structure.
-- Partition on date, based on format yyyy/MM/dd/HH/mm, so you can query by minute.
--
-- The columns follow the table of the AWS documentation:
-- https://docs.aws.amazon.com/athena/latest/ug/create-waf-table-partition-projection.html
--
-- INSTRUCTIONS
--
-- On LOCATION line, replace <YOUR-BUCKET-NAME>, <YOUR-ACCOUNT-ID>, <YOUR-REGION> and <YOUR-WEBACL-NAME> with your bucket name, account ID, region name and WebACL name, respectively.
-- On 'storage.location.template' line, replace <YOUR-BUCKET-NAME>, <YOUR-ACCOUNT-ID>, <YOUR-REGION> and <YOUR-WEBACL-NAME> with your bucket name, account ID, region name and WebACL name, respectively.
-- On 'projection.date.range' line, replace '2024/01/01/00/00' with the date and time of your oldest log. Attention, it must be in format yyyy/MM/dd/HH/mm. Do not remove NOW.
--   Logs older than this date are invisible to the table.
-- For a WebACL of CloudFront, <YOUR-REGION> is 'cloudfront'.
CREATE EXTERNAL TABLE IF NOT EXISTS waf_logs (
  `timestamp` bigint,
  `formatversion` int,
  `webaclid` string,
  `terminatingruleid` string,
  `terminatingruletype` string,
  `action` string,
  `terminatingrulematchdetails` array<
    struct<
      conditiontype: string,
      sensitivitylevel: string,
      location: string,
      matcheddata: array<string>
    >
  >,
  `httpsourcename` string,
  `httpsourceid` string,
  `rulegrouplist` array<
    struct<
      rulegroupid: string,
      terminatingrule: struct<
        ruleid: string,
        action: string,
        rulematchdetails: array<
          struct<
            conditiontype: string,
            sensitivitylevel: string,
            location: string,
            matcheddata: array<string>
          >
        >
      >,
      nonterminatingmatchingrules: array<
        struct<
          ruleid: string,
          action: string,
          overriddenaction: string,
          rulematchdetails: array<
            struct<
              conditiontype: string,
              sensitivitylevel: string,
              location: string,
              matcheddata: array<string>
            >
          >,
          challengeresponse: struct<
            responsecode: string,
            solvetimestamp: string
          >,
          captcharesponse: struct<
            responsecode: string,
            solvetimestamp: string
          >
        >
      >,
      excludedrules: string
    >
  >,
  `ratebasedrulelist` array<
    struct<
      ratebasedruleid: string,
      limitkey: string,
      maxrateallowed: int
    >
  >,
  `nonterminatingmatchingrules` array<
    struct<
      ruleid: string,
      action: string,
      rulematchdetails: array<
        struct<
          conditiontype: string,
          sensitivitylevel: string,
          location: string,
          matcheddata: array<string>
        >
      >,
      challengeresponse: struct<
        responsecode: string,
        solvetimestamp: string
      >,
      captcharesponse: struct<
        responsecode: string,
        solvetimestamp: string
      >
    >
  >,
  `requestheadersinserted` array<
    struct<
      name: string,
      value: string
    >
  >,
  `responsecodesent` string,
  `httprequest` struct<
    clientip: string,
    country: string,
    headers: array<
      struct<
        name: string,
        value: string
      >
    >,
    uri: string,
    args: string,
    httpversion: string,
    httpmethod: string,
    requestid: string,
    fragment: string,
    scheme: string,
    host: string
  >,
  `labels` array<
    struct<
      name: string
    >
  >,
  `captcharesponse` struct<
    responsecode: string,
    solvetimestamp: string,
    failurereason: string
  >,
  `challengeresponse` struct<
    responsecode: string,
    solvetimestamp: string,
    failurereason: string
  >,
  `ja3fingerprint` string,
  `ja4fingerprint` string,
  `oversizefields` string,
  `requestbodysize` int,
  `requestbodysizeinspectedbywaf` int
)
PARTITIONED BY (
  `date` string
)
ROW FORMAT SERDE      'org.openx.data.jsonserde.JsonSerDe'
STORED AS INPUTFORMAT 'org.apache.hadoop.mapred.TextInputFormat'
OUTPUTFORMAT          'org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat'
LOCATION              's3://<YOUR-BUCKET-NAME>/AWSLogs/<YOUR-ACCOUNT-ID>/WAFLogs/<YOUR-REGION>/<YOUR-WEBACL-NAME>/'
TBLPROPERTIES (
  'projection.enabled' = 'true',
  'projection.date.type' = 'date',
  'projection.date.range' = '2024/01/01/00/00,NOW',
  'projection.date.format' = 'yyyy/MM/dd/HH/mm',
  'projection.date.interval' = '1',
  'projection.date.interval.unit' = 'MINUTES',
  'storage.location.template' = 's3://<YOUR-BUCKET-NAME>/AWSLogs/<YOUR-ACCOUNT-ID>/WAFLogs/<YOUR-REGION>/<YOUR-WEBACL-NAME>/${date}/'
);
