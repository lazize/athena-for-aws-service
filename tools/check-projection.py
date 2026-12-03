#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
#
# For LICENSE information, please check the source repository:
# https://github.com/lazize/athena-for-aws-service
"""Check the partition projection of Athena tables against the folders that exist in Amazon S3.

With partition projection, Athena does not list the bucket: it builds the S3 paths from the values in the
table properties. Data in a folder that the projection does not generate is invisible to the table, and the
query returns no error. This tool lists the folders of the bucket and reports, for each table:

* enum columns: values found in S3 that are missing in 'projection.<column>.values' (invisible data), and
  values configured without data (they add projected partitions to queries without a filter);
* injected columns: values found in S3 (informational, a query must filter the column with these values);
* integer columns: values found in S3 outside 'projection.<column>.range' (invisible data);
* date columns: the oldest date found in S3 compared with the start of 'projection.<column>.range'.

It walks the 'storage.location.template' of the table segment by segment, and supports segments with only a
variable ('${region}') and Hive-style segments ('region=${region}'). It descends into each value of the enum
and injected columns, and stops at the first date or integer column, so it lists few folders.

It is read-only: it reads the AWS Glue Data Catalog and lists S3 folders with a delimiter. It does not read
objects. It needs the AWS CLI v2 and permissions glue:GetDatabases, glue:GetTables, glue:GetTable and
s3:ListBucket on the buckets of the tables.

Usage:
  check-projection.py [--region REGION] [--profile PROFILE] [database.table | database ...]
Without arguments it checks all the tables of all the databases. The exit code is 1 when invisible data is
found, so the tool can run on a schedule.
"""
import argparse
import json
import os
import re
import subprocess
import sys

VAR = re.compile(r"^(?P<pre>[^$]*)\$\{(?P<col>\w+)\}(?P<suf>[^$]*)$")


class Aws:
    def __init__(self, region, profile):
        self.base = ["aws", "--output", "json"]
        if region:
            self.base += ["--region", region]
        if profile:
            self.base += ["--profile", profile]
        self.env = {**os.environ, "AWS_PAGER": ""}

    def call(self, *args):
        r = subprocess.run(self.base + list(args), capture_output=True, text=True, env=self.env, timeout=300)
        if r.returncode != 0:
            raise RuntimeError(r.stderr.strip().splitlines()[-1] if r.stderr.strip() else "aws cli error")
        return json.loads(r.stdout) if r.stdout.strip() else {}

    def paginate(self, key, *args):
        items, token = [], None
        while True:
            extra = ["--starting-token", token] if token else []
            d = self.call(*args, *extra)
            items += d.get(key, [])
            token = d.get("NextToken")
            if not token:
                return items

    def subfolders(self, bucket, prefix):
        """Names of the folders directly under prefix."""
        names, token = [], None
        while True:
            args = ["s3api", "list-objects-v2", "--bucket", bucket, "--prefix", prefix, "--delimiter", "/"]
            if token:
                args += ["--continuation-token", token]
            d = self.call(*args)
            names += [p["Prefix"][len(prefix):].rstrip("/") for p in d.get("CommonPrefixes", [])]
            token = d.get("NextContinuationToken")
            if not token:
                return names


def values_at(aws, bucket, prefix, pre, suf):
    """Values of a variable at this level: the folder names without the Hive-style text around the variable."""
    out = []
    for name in aws.subfolders(bucket, prefix):
        if name.startswith(pre) and name.endswith(suf) and len(name) > len(pre) + len(suf):
            out.append(name[len(pre):len(name) - len(suf)] if suf else name[len(pre):])
    return out


def oldest_date(aws, bucket, prefix, pre, suf, levels):
    """Oldest date under prefix. A date format with '/' spans several folders (only without Hive text)."""
    parts = []
    for i in range(levels):
        vals = values_at(aws, bucket, prefix, pre if i == 0 else "", suf if i == levels - 1 else "")
        vals = [v for v in vals if v.isdigit()]
        if not vals:
            return None
        first = min(vals)  # zero-padded numbers: the smallest string is the oldest
        parts.append(first)
        prefix += (pre if i == 0 else "") + first + (suf if i == levels - 1 else "") + "/"
    return "/".join(parts)


def check_table(aws, table):
    p = table.get("Parameters", {})
    name = f'{table["DatabaseName"]}.{table["Name"]}'
    if p.get("projection.enabled", "").lower() != "true":
        return None
    print(f"\n### {name}")
    template = p.get("storage.location.template") or table.get("StorageDescriptor", {}).get("Location", "")
    if "storage.location.template" not in p:
        print("  no storage.location.template: the partitions are expected in the Hive layout of LOCATION")
        cols = [k["Name"] for k in table.get("PartitionKeys", [])]
        template = template.rstrip("/") + "/" + "/".join(f"{c}=${{{c}}}" for c in cols) + "/"
    m = re.match(r"^s3://([^/]+)/?(.*)$", template)
    if not m:
        print(f"  template is not an S3 path: {template}")
        return None
    bucket, path = m.group(1), m.group(2)
    segments = [s for s in path.split("/") if s]
    found = {}       # column -> set of values seen in S3
    dates = {}       # column -> oldest date seen
    problems = 0

    def walk(prefix, i):
        if i == len(segments):
            return
        seg = segments[i]
        if "${" not in seg:
            return walk(prefix + seg + "/", i + 1)
        v = VAR.match(seg)
        if not v:
            print(f"  segment '{seg}' has more than one variable, not checked")
            return
        col, pre, suf = v.group("col"), v.group("pre"), v.group("suf")
        kind = p.get(f"projection.{col}.type", "").lower()
        if kind in ("enum", "injected"):
            vals = values_at(aws, bucket, prefix, pre, suf)
            found.setdefault(col, set()).update(vals)
            for val in vals:
                walk(prefix + pre + val + suf + "/", i + 1)
        elif kind == "date":
            levels = p.get(f"projection.{col}.format", "").count("/") + 1
            o = oldest_date(aws, bucket, prefix, pre, suf, levels)
            if o and (col not in dates or o < dates[col]):
                dates[col] = o
        elif kind == "integer":
            found.setdefault(col, set()).update(values_at(aws, bucket, prefix, pre, suf))
        # other types: stop

    walk("", 0)

    for col in sorted(found):
        kind = p.get(f"projection.{col}.type", "").lower()
        vals = found[col]
        if kind == "enum":
            conf = {x.strip() for x in p.get(f"projection.{col}.values", "").split(",") if x.strip()}
            missing, unused = sorted(vals - conf), sorted(conf - vals)
            problems += len(missing)
            print(f"  enum {col}: {len(conf)} configured, {len(vals)} found in S3")
            print(f"    MISSING (data in S3 invisible to the table): {', '.join(missing) or 'none'}")
            print(f"    configured without data: {', '.join(unused) or 'none'}")
        elif kind == "injected":
            print(f"  injected {col}: values found in S3: {', '.join(sorted(vals)) or 'none'}")
        elif kind == "integer":
            rng = p.get(f"projection.{col}.range", "")
            try:
                lo, hi = (int(x) for x in rng.split(","))
            except ValueError:
                print(f"  integer {col}: range '{rng}' not understood")
                continue
            nums = sorted(int(x) for x in vals if x.isdigit())
            outside = [n for n in nums if n < lo or n > hi]
            problems += len(outside)
            print(f"  integer {col}: range {lo}..{hi}, found {nums[0] if nums else '-'}..{nums[-1] if nums else '-'}")
            print(f"    OUTSIDE THE RANGE (invisible): {', '.join(map(str, outside)) or 'none'}")
    for col, o in dates.items():
        start = p.get(f"projection.{col}.range", "").split(",")[0].strip()
        ok = o[:len(start)] >= start[:len(o)]
        problems += 0 if ok else 1
        state = "OK" if ok else "DATA BEFORE THE RANGE START IS INVISIBLE"
        print(f"  date {col}: range start {start}, oldest data {o}: {state}")
    if not found and not dates:
        print("  no partition folder found under the template")
    return problems


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("targets", nargs="*", help="database.table or database (default: all)")
    ap.add_argument("--region", help="AWS Region of the Glue Data Catalog")
    ap.add_argument("--profile", help="AWS CLI profile")
    args = ap.parse_args()
    aws = Aws(args.region, args.profile)

    tables = []
    targets = args.targets or [d["Name"] for d in aws.paginate("DatabaseList", "glue", "get-databases")]
    for t in targets:
        if "." in t:
            db, name = t.split(".", 1)
            tables.append(aws.call("glue", "get-table", "--database-name", db, "--name", name)["Table"])
        else:
            tables += aws.paginate("TableList", "glue", "get-tables", "--database-name", t)

    problems = 0
    for table in tables:
        try:
            problems += check_table(aws, table) or 0
        except Exception as e:  # report and continue with the other tables
            print(f'\n### {table["DatabaseName"]}.{table["Name"]}: ERROR {e}')
            problems += 1
        sys.stdout.flush()
    print(f"\n{problems} problem(s) found")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
