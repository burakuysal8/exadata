-- smart-scan-report-awr.sql
-- Acilistan beri (AWR retention kadar) Smart Scan ve storage index raporu (HTML).
-- LISANS     : AWR icin Diagnostics Pack, 6. bolum (SQL Monitor) icin ayrica Tuning Pack gerekir.
-- Calistirma : sqlplus / as sysdba @smart-scan-report-awr.sql   -> smart_scan_report_awr.html
-- Karakter   : SQL metinlerindeki Turkce harfler icin once NLS_LANG ayarlayin:
--              Linux  : export NLS_LANG=AMERICAN_AMERICA.AL32UTF8
--              Windows: set NLS_LANG=AMERICAN_AMERICA.AL32UTF8
-- Not        : AWR her snapshot'ta yalnizca top SQL'leri saklar. 12.1+ gerekir.
SET DEFINE OFF
SET ECHO OFF FEEDBACK OFF VERIFY OFF TIMING OFF PAGESIZE 50000 LINESIZE 32000 TRIMSPOOL ON NUMWIDTH 15 LONG 4000
SET MARKUP HTML ON SPOOL ON ENTMAP OFF HEAD "<meta charset='utf-8'><title>Smart Scan raporu (AWR)</title><style>body{font:14px Arial;margin:24px;color:#14213D}h1{font-size:24px}h2{font-size:18px;margin:28px 0 4px;border-left:5px solid #E09A00;padding-left:8px}table{border-collapse:collapse;margin:8px 0}th{background:#14213D;color:#fff;padding:5px 8px;text-align:left}td{border:1px solid #ddd;padding:4px 8px;vertical-align:top}</style>"
COLUMN sql_text ENTMAP ON
COLUMN storage_predicate ENTMAP ON
COLUMN program ENTMAP ON
SPOOL smart_scan_report_awr.html
PROMPT <h1>Smart Scan ve storage index raporu (AWR)</h1>
PROMPT <h2>1. Storage index ve Smart Scan: gun gun</h2>
PROMPT <p>Acilistan beri, tum instance toplami.</p>
WITH v AS (
  SELECT h.instance_number, h.end_interval_time, t.stat_name,
         t.value - LAG(t.value) OVER (PARTITION BY h.instance_number, h.startup_time, t.stat_name ORDER BY h.snap_id) AS d
  FROM   dba_hist_sysstat t
         JOIN dba_hist_snapshot h ON h.snap_id = t.snap_id AND h.dbid = t.dbid AND h.instance_number = t.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  t.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    t.stat_name IN ('cell physical IO bytes eligible for predicate offload', 'cell physical IO bytes saved by storage index', 'cell physical IO interconnect bytes returned by smart scan')
)
SELECT TO_CHAR(TRUNC(CAST(end_interval_time AS DATE)),'YYYY-MM-DD') AS day,
       ROUND(SUM(CASE WHEN stat_name = 'cell physical IO bytes eligible for predicate offload' THEN d END)/POWER(1024,3),1) AS eligible_gb,
       ROUND(SUM(CASE WHEN stat_name = 'cell physical IO bytes saved by storage index' THEN d END)/POWER(1024,3),1) AS si_saved_gb,
       ROUND(SUM(CASE WHEN stat_name = 'cell physical IO interconnect bytes returned by smart scan' THEN d END)/POWER(1024,3),1) AS returned_gb
FROM   v GROUP BY TRUNC(CAST(end_interval_time AS DATE)) ORDER BY 1;
PROMPT <h2>2. Smart Scan'den en cok faydalanan 25 SQL</h2>
WITH s AS (
  SELECT q.sql_id, MAX(q.parsing_schema_name) AS parsing_schema, SUM(q.executions_delta) AS execs,
         SUM(q.elapsed_time_delta)/1e6 AS ela_s, SUM(q.buffer_gets_delta) AS gets,
         SUM(q.physical_read_bytes_delta)/POWER(1024,3) AS read_gb,
         SUM(q.io_offload_elig_bytes_delta)/POWER(1024,3) AS elig_gb,
         SUM(q.io_offload_return_bytes_delta)/POWER(1024,3) AS ret_gb
  FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    q.parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY q.sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index
  FROM   dba_hist_sql_plan
  WHERE  dbid = (SELECT dbid FROM v$database) AND sql_id IN (SELECT sql_id FROM s)
  GROUP  BY sql_id
),
x AS (
  SELECT sql_id, DBMS_LOB.SUBSTR(sql_text,150,1) AS sql_text
  FROM   dba_hist_sqltext WHERE dbid = (SELECT dbid FROM v$database)
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, ROUND(s.elig_gb,2) AS eligible_gb, ROUND(s.ret_gb,2) AS returned_gb,
       ROUND(s.elig_gb - s.ret_gb,2) AS saved_gb, ROUND(100*(1 - s.ret_gb/NULLIF(s.elig_gb,0)),1) AS saved_pct, x.sql_text
FROM   s LEFT JOIN p ON p.sql_id = s.sql_id LEFT JOIN x ON x.sql_id = s.sql_id
WHERE  s.elig_gb > 0 AND s.ret_gb < 0.9 * s.elig_gb
ORDER BY s.elig_gb - s.ret_gb DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>3. Smart Scan yapip kazanc saglamayan 25 SQL</h2>
PROMPT <p>Kazanci %10'un altinda kalanlar.</p>
WITH s AS (
  SELECT q.sql_id, MAX(q.parsing_schema_name) AS parsing_schema, SUM(q.executions_delta) AS execs,
         SUM(q.elapsed_time_delta)/1e6 AS ela_s, SUM(q.buffer_gets_delta) AS gets,
         SUM(q.physical_read_bytes_delta)/POWER(1024,3) AS read_gb,
         SUM(q.io_offload_elig_bytes_delta)/POWER(1024,3) AS elig_gb,
         SUM(q.io_offload_return_bytes_delta)/POWER(1024,3) AS ret_gb
  FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    q.parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY q.sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index
  FROM   dba_hist_sql_plan
  WHERE  dbid = (SELECT dbid FROM v$database) AND sql_id IN (SELECT sql_id FROM s)
  GROUP  BY sql_id
),
x AS (
  SELECT sql_id, DBMS_LOB.SUBSTR(sql_text,150,1) AS sql_text
  FROM   dba_hist_sqltext WHERE dbid = (SELECT dbid FROM v$database)
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, ROUND(s.elig_gb,2) AS eligible_gb, ROUND(s.ret_gb,2) AS returned_gb,
       ROUND(100*(1 - s.ret_gb/NULLIF(s.elig_gb,0)),1) AS saved_pct, x.sql_text
FROM   s LEFT JOIN p ON p.sql_id = s.sql_id LEFT JOIN x ON x.sql_id = s.sql_id
WHERE  s.elig_gb > 0 AND s.ret_gb >= 0.9 * s.elig_gb
ORDER BY s.elig_gb DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>4. Index kullandigi icin Smart Scan yapmayan 25 SQL</h2>
WITH s AS (
  SELECT q.sql_id, MAX(q.parsing_schema_name) AS parsing_schema, SUM(q.executions_delta) AS execs,
         SUM(q.elapsed_time_delta)/1e6 AS ela_s, SUM(q.buffer_gets_delta) AS gets,
         SUM(q.physical_read_bytes_delta)/POWER(1024,3) AS read_gb,
         SUM(q.io_offload_elig_bytes_delta)/POWER(1024,3) AS elig_gb,
         SUM(q.io_offload_return_bytes_delta)/POWER(1024,3) AS ret_gb
  FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    q.parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY q.sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index
  FROM   dba_hist_sql_plan
  WHERE  dbid = (SELECT dbid FROM v$database) AND sql_id IN (SELECT sql_id FROM s)
  GROUP  BY sql_id
),
x AS (
  SELECT sql_id, DBMS_LOB.SUBSTR(sql_text,150,1) AS sql_text
  FROM   dba_hist_sqltext WHERE dbid = (SELECT dbid FROM v$database)
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, s.gets AS buffer_gets, ROUND(s.gets/NULLIF(s.execs,0)) AS gets_per_exec,
       ROUND(s.read_gb,2) AS read_gb, p.sample_index, x.sql_text
FROM   s LEFT JOIN p ON p.sql_id = s.sql_id LEFT JOIN x ON x.sql_id = s.sql_id
WHERE  s.elig_gb = 0 AND p.ix = 1 AND p.fs = 0
ORDER BY s.gets DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>5. Full scan yapip Smart Scan kullanmayan 25 SQL</h2>
WITH s AS (
  SELECT q.sql_id, MAX(q.parsing_schema_name) AS parsing_schema, SUM(q.executions_delta) AS execs,
         SUM(q.elapsed_time_delta)/1e6 AS ela_s, SUM(q.buffer_gets_delta) AS gets,
         SUM(q.physical_read_bytes_delta)/POWER(1024,3) AS read_gb,
         SUM(q.io_offload_elig_bytes_delta)/POWER(1024,3) AS elig_gb,
         SUM(q.io_offload_return_bytes_delta)/POWER(1024,3) AS ret_gb
  FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    q.parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY q.sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index
  FROM   dba_hist_sql_plan
  WHERE  dbid = (SELECT dbid FROM v$database) AND sql_id IN (SELECT sql_id FROM s)
  GROUP  BY sql_id
),
x AS (
  SELECT sql_id, DBMS_LOB.SUBSTR(sql_text,150,1) AS sql_text
  FROM   dba_hist_sqltext WHERE dbid = (SELECT dbid FROM v$database)
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, ROUND(s.read_gb,2) AS read_gb, s.gets AS buffer_gets,
       p.ix AS also_uses_index, x.sql_text
FROM   s LEFT JOIN p ON p.sql_id = s.sql_id LEFT JOIN x ON x.sql_id = s.sql_id
WHERE  s.elig_gb = 0 AND p.fs = 1
ORDER BY s.read_gb DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>6. SQL bazinda storage index (SQL Monitor)</h2>
PROMPT <p>Yalnizca SQL Monitor belleginde duran, uzun suren ya da parallel calisan SQL'ler. Bos gelirse surumunuz bu istatistigi farkli adla tutuyor ya da hic tutmuyor olabilir.</p>
SELECT * FROM (
SELECT m.sql_id, n.name AS stat_name, ROUND(SUM(m.val)/POWER(1024,3),2) AS gb
FROM  (SELECT sql_id, id, val FROM (SELECT sql_id, otherstat_1_id, otherstat_1_value, otherstat_2_id, otherstat_2_value, otherstat_3_id, otherstat_3_value, otherstat_4_id, otherstat_4_value, otherstat_5_id, otherstat_5_value, otherstat_6_id, otherstat_6_value, otherstat_7_id, otherstat_7_value, otherstat_8_id, otherstat_8_value, otherstat_9_id, otherstat_9_value, otherstat_10_id, otherstat_10_value FROM gv$sql_plan_monitor)
  UNPIVOT ((id, val) FOR slot IN (
    (otherstat_1_id, otherstat_1_value) AS 1,
    (otherstat_2_id, otherstat_2_value) AS 2,
    (otherstat_3_id, otherstat_3_value) AS 3,
    (otherstat_4_id, otherstat_4_value) AS 4,
    (otherstat_5_id, otherstat_5_value) AS 5,
    (otherstat_6_id, otherstat_6_value) AS 6,
    (otherstat_7_id, otherstat_7_value) AS 7,
    (otherstat_8_id, otherstat_8_value) AS 8,
    (otherstat_9_id, otherstat_9_value) AS 9,
    (otherstat_10_id, otherstat_10_value) AS 10))) m
  JOIN v$sql_monitor_statname n ON n.id = m.id
WHERE  UPPER(n.name) LIKE 'SI %' OR UPPER(n.name) LIKE '%STORAGE INDEX%'
GROUP  BY m.sql_id, n.name
ORDER BY SUM(m.val) DESC
) WHERE ROWNUM <= 25;
SPOOL OFF
SET MARKUP HTML OFF
EXIT
