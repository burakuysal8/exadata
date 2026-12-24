-- smart-scan-report-awr.sql
-- Acilistan beri (AWR retention kadar) Smart Scan ve storage index raporu (HTML).
-- LISANS     : AWR icin Diagnostics Pack, 7. bolum (SQL Monitor) icin ayrica Tuning Pack gerekir.
-- Calistirma : sqlplus / as sysdba @smart-scan-report-awr.sql   -> smart_scan_report_awr.html
-- Karakter   : SQL metinlerindeki Turkce harfler icin once NLS_LANG ayarlayin:
--              Linux  : export NLS_LANG=AMERICAN_AMERICA.AL32UTF8
--              Windows: set NLS_LANG=AMERICAN_AMERICA.AL32UTF8
-- Bolumler   : smart-scan-report.sql ile ayni 10 bolum, ayni sirada.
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
PROMPT <h2>2. Asagidaki SQL listeleri ne kadarini kapsiyor?</h2>
PROMPT <p>coverage_pct dusukse Smart Scan yapan SQL'lerin cogu AWR'a girmemistir (AWR yalnizca top SQL'leri saklar); listeler tum yuku temsil etmez. AWR snapshot'lari arasindaki farklardan hesaplanir.</p>
WITH v AS (
  SELECT q.instance_number, q.stat_name,
         q.value - LAG(q.value) OVER (PARTITION BY q.instance_number, h.startup_time, q.stat_name ORDER BY q.snap_id) AS d
  FROM   dba_hist_sysstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    q.stat_name = 'cell physical IO bytes eligible for predicate offload'
),
a AS (
  SELECT SUM(q.io_offload_elig_bytes_delta) AS b
  FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
)
SELECT ROUND(a.b/POWER(1024,3),1) AS eligible_in_awr_sql_gb, ROUND(t.b/POWER(1024,3),1) AS eligible_in_awr_total_gb,
       ROUND(100*a.b/NULLIF(t.b,0),1) AS coverage_pct
FROM   a CROSS JOIN (SELECT SUM(d) AS b FROM v) t;
PROMPT <h2>3. SQL'lerin erisim yoluna gore dagilimi</h2>
PROMPT <p>SMART SCAN: offload oldu. INDEX ACCESS: optimizer index secti, full scan yok. FULL SCAN, no offload: full scan var ama Smart Scan olmadi.</p>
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
)
SELECT category, COUNT(*) AS sql_count, SUM(execs) AS executions, ROUND(SUM(ela_s)) AS elapsed_s,
       ROUND(SUM(read_gb),1) AS read_gb, ROUND(SUM(elig_gb),1) AS eligible_gb, ROUND(SUM(ret_gb),1) AS returned_gb
FROM  (SELECT s.*, CASE WHEN s.elig_gb > 0 THEN '1 SMART SCAN'
            WHEN p.ix = 1 AND p.fs = 0 THEN '2 INDEX ACCESS'
            WHEN p.ix = 1 AND p.fs = 1 THEN '3 INDEX + FULL SCAN, no offload'
            WHEN p.fs = 1 THEN '4 FULL SCAN, no offload'
            ELSE '5 OTHER' END AS category
       FROM s LEFT JOIN p ON p.sql_id = s.sql_id)
GROUP BY category ORDER BY category;
PROMPT <h2>4. Smart Scan'den en cok faydalanan 25 SQL</h2>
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
PROMPT <h2>5. Smart Scan yapip kazanc saglamayan 25 SQL</h2>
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
PROMPT <h2>6. Cell filtrelemeden mi gonderiyor?</h2>
PROMPT <p>passthru: cell veriyi filtrelemeden yolladi. block IO: Smart Scan klasik block okumaya dondu. AWR snapshot'lari arasindaki artis; artmayanlar listelenmez.</p>
WITH v AS (
  SELECT q.instance_number, q.stat_name,
         q.value - LAG(q.value) OVER (PARTITION BY q.instance_number, h.startup_time, q.stat_name ORDER BY q.snap_id) AS d
  FROM   dba_hist_sysstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    (q.stat_name LIKE 'cell num%' OR q.stat_name LIKE '%passthru%' OR q.stat_name LIKE 'chained rows%cell%')
)
SELECT instance_number, stat_name, SUM(d) AS value
FROM   v
GROUP  BY instance_number, stat_name
HAVING SUM(d) > 0
ORDER  BY instance_number, SUM(d) DESC;
PROMPT <h2>7. SQL bazinda storage index (SQL Monitor)</h2>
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
PROMPT <h2>8. Index kullandigi icin Smart Scan yapmayan 25 SQL</h2>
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
PROMPT <h2>9. Full scan yapip Smart Scan kullanmayan 25 SQL</h2>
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
PROMPT <h2>10. Index yerine Smart Scan ile hizlanabilecek 25 aday SQL</h2>
PROMPT <p>On elemedir, kanit degildir. est_scan_s: tabloyu bastan sona taramanin tahmini suresi (tablo boyutu optimizer istatistiklerinden; istatistigi olmayan tablo listeye girmez). gets_pct_of_table yuksekse index ile tablonun buyuk kismi okunuyordur. total_scan_tb cok yuksekse SQL sik calisiyordur, index kalsin.</p>
PROMPT <p>Karar vermeden once SQL'i FULL hint ile test edin. 5. ve 6. bolumde Smart Scan kazanci %0 gorunuyorsa once onun nedenini bulun.</p>
PROMPT <p>Tarama hizi, AWR'da Smart Scan yapmis SQL'lerin okudugu veri ve suresinden hesaplanir (ortanca). En az 3 ornek yoksa 5 GB/s varsayilir.</p>
WITH r AS (
  SELECT CASE WHEN COUNT(*) >= 3 THEN MEDIAN(rate) ELSE 5 END AS gbs, COUNT(*) AS sample_sql
  FROM  (SELECT q.sql_id,
                SUM(q.io_offload_elig_bytes_delta)/POWER(1024,3) / NULLIF(SUM(q.elapsed_time_delta)/1e6,0) AS rate
         FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
         GROUP  BY q.sql_id
         HAVING SUM(q.io_offload_elig_bytes_delta) >= POWER(1024,3) * GREATEST(SUM(q.executions_delta),1))
)
SELECT ROUND(gbs,2) AS scan_gb_per_s, sample_sql,
       CASE WHEN sample_sql >= 3 THEN 'MEASURED: median of past Smart Scan SQL' ELSE 'DEFAULT: not enough Smart Scan history' END AS source
FROM   r;
WITH r AS (
  SELECT /*+ MATERIALIZE */ CASE WHEN COUNT(*) >= 3 THEN MEDIAN(rate) ELSE 5 END AS gbs, COUNT(*) AS sample_sql
  FROM  (SELECT q.sql_id,
                SUM(q.io_offload_elig_bytes_delta)/POWER(1024,3) / NULLIF(SUM(q.elapsed_time_delta)/1e6,0) AS rate
         FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
         GROUP  BY q.sql_id
         HAVING SUM(q.io_offload_elig_bytes_delta) >= POWER(1024,3) * GREATEST(SUM(q.executions_delta),1))
),
q AS (
  SELECT /*+ MATERIALIZE */ q.sql_id, q.plan_hash_value, MAX(q.parsing_schema_name) AS parsing_schema, SUM(q.executions_delta) AS execs,
         SUM(q.elapsed_time_delta)/1e6/NULLIF(SUM(q.executions_delta),0) AS s_per_exec,
         SUM(q.buffer_gets_delta)/NULLIF(SUM(q.executions_delta),0) AS gets_per_exec,
         SUM(q.rows_processed_delta)/NULLIF(SUM(q.executions_delta),0) AS rows_per_exec
  FROM   dba_hist_sqlstat q
         JOIN dba_hist_snapshot h ON h.snap_id = q.snap_id AND h.dbid = q.dbid AND h.instance_number = q.instance_number
         JOIN gv$instance i ON i.instance_number = h.instance_number
  WHERE  q.dbid = (SELECT dbid FROM v$database) AND h.end_interval_time > i.startup_time
  AND    q.parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY q.sql_id, q.plan_hash_value
  HAVING SUM(q.executions_delta) > 0 AND SUM(q.io_offload_elig_bytes_delta) = 0
  AND    SUM(q.elapsed_time_delta)/1e6/NULLIF(SUM(q.executions_delta),0) > (SELECT 2/gbs FROM r)
),
p AS (
  SELECT /*+ MATERIALIZE */ DISTINCT sql_id, plan_hash_value, object_owner, object_name
  FROM   dba_hist_sql_plan
  WHERE  dbid = (SELECT dbid FROM v$database) AND operation = 'TABLE ACCESS' AND options LIKE 'BY%INDEX ROWID%'
  AND    sql_id IN (SELECT sql_id FROM q)
),
seg AS (
  SELECT /*+ MATERIALIZE */ owner, table_name AS segment_name, blocks*8192/POWER(1024,3) AS gb
  FROM   dba_tables
  WHERE  blocks > 0 AND (owner, table_name) IN (SELECT object_owner, object_name FROM p)
),
t AS (
  SELECT /*+ MATERIALIZE */ p.sql_id, p.plan_hash_value, SUM(seg.gb) AS tab_gb,
         MAX(p.object_name) KEEP (DENSE_RANK LAST ORDER BY seg.gb) AS biggest_table
  FROM   p JOIN seg ON seg.owner = p.object_owner AND seg.segment_name = p.object_name
  GROUP  BY p.sql_id, p.plan_hash_value
),
x AS (
  SELECT sql_id, DBMS_LOB.SUBSTR(sql_text,150,1) AS sql_text
  FROM   dba_hist_sqltext WHERE dbid = (SELECT dbid FROM v$database)
)
SELECT * FROM (
SELECT q.sql_id, q.parsing_schema, t.biggest_table, q.execs, ROUND(q.s_per_exec,1) AS s_per_exec,
       ROUND(t.tab_gb / r.gbs,1) AS est_scan_s, ROUND(q.gets_per_exec) AS gets_per_exec,
       ROUND(100 * q.gets_per_exec * 8192 / (t.tab_gb * POWER(1024,3)),1) AS gets_pct_of_table,
       ROUND(q.rows_per_exec) AS rows_per_exec, ROUND(q.execs * t.tab_gb / 1024,1) AS total_scan_tb, x.sql_text
FROM   q JOIN t ON t.sql_id = q.sql_id AND t.plan_hash_value = q.plan_hash_value
       CROSS JOIN r LEFT JOIN x ON x.sql_id = q.sql_id
WHERE  t.tab_gb >= 1 AND q.s_per_exec > 2 * t.tab_gb / r.gbs
ORDER  BY q.execs * (q.s_per_exec - t.tab_gb / r.gbs) DESC
) WHERE ROWNUM <= 25;
SPOOL OFF
SET MARKUP HTML OFF
EXIT
