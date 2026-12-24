-- smart-scan-report.sql
-- Smart Scan ve storage index kullanım raporu (HTML).
-- Çalıştırma : sqlplus / as sysdba @smart-scan-report.sql   -> smart_scan_report.html
-- Yetki      : v$ view'larına SELECT. AWR / ASH / SQL Monitor kullanmaz, ek lisans gerekmez.
-- Kapsam     : v$sysstat instance açılışından beri; v$sql yalnızca shared pool'da duran SQL'ler.
-- Not        : Yalnızca SELECT çalıştırır. gv$sql_plan'ı baştan sona okur; büyük shared pool'da yoğun saat dışında çalıştırın.
SET DEFINE OFF
SET ECHO OFF FEEDBACK OFF VERIFY OFF TIMING OFF PAGESIZE 50000 LINESIZE 32000 TRIMSPOOL ON NUMWIDTH 15 LONG 4000
SET MARKUP HTML ON SPOOL ON ENTMAP OFF HEAD "<meta charset='utf-8'><title>Smart Scan raporu</title><style>body{font:14px Arial;margin:24px;color:#14213D}h1{font-size:24px}h2{font-size:18px;margin:28px 0 4px;border-left:5px solid #E09A00;padding-left:8px}table{border-collapse:collapse;margin:8px 0}th{background:#14213D;color:#fff;padding:5px 8px;text-align:left}td{border:1px solid #ddd;padding:4px 8px;vertical-align:top}</style>"
COLUMN sql_text ENTMAP ON
COLUMN storage_predicate ENTMAP ON
COLUMN program ENTMAP ON
SPOOL smart_scan_report.html
PROMPT <h1>Smart Scan ve storage index raporu</h1>
PROMPT <h2>1. Instance açılışından beri toplam</h2>
PROMPT <p>offload_pct: okunan verinin Smart Scan için uygun kısmı. si_saved_pct: o kısımdan storage index sayesinde hiç okunmayan.</p>
SELECT i.instance_name, TO_CHAR(i.startup_time,'YYYY-MM-DD HH24:MI') AS startup_time,
       ROUND(x.phy/POWER(1024,3),1) AS read_gb, ROUND(x.elig/POWER(1024,3),1) AS eligible_gb,
       ROUND(x.si/POWER(1024,3),1) AS si_saved_gb, ROUND(x.ret/POWER(1024,3),1) AS returned_gb,
       ROUND(100*x.elig/NULLIF(x.phy,0),1) AS offload_pct, ROUND(100*x.si/NULLIF(x.elig,0),1) AS si_saved_pct
FROM   gv$instance i JOIN (
  SELECT inst_id, SUM(CASE WHEN name = 'physical read total bytes' THEN value END) AS phy,
         SUM(CASE WHEN name = 'cell physical IO bytes eligible for predicate offload' THEN value END) AS elig,
         SUM(CASE WHEN name = 'cell physical IO bytes saved by storage index' THEN value END) AS si,
         SUM(CASE WHEN name = 'cell physical IO interconnect bytes returned by smart scan' THEN value END) AS ret
  FROM   gv$sysstat GROUP BY inst_id) x ON x.inst_id = i.inst_id
ORDER BY i.inst_id;
PROMPT <h2>2. Aşağıdaki SQL listeleri ne kadarını kapsıyor?</h2>
PROMPT <p>coverage_pct düşükse Smart Scan yapan SQL'lerin çoğu shared pool'dan çıkmıştır; listeler açılıştan beri olanı temsil etmez, smart-scan-report-awr.sql daha iyi sonuç verir.</p>
SELECT ROUND(a.b/POWER(1024,3),1) AS eligible_in_vsql_gb, ROUND(t.b/POWER(1024,3),1) AS eligible_since_startup_gb,
       ROUND(100*a.b/NULLIF(t.b,0),1) AS coverage_pct
FROM   (SELECT SUM(io_cell_offload_eligible_bytes) AS b FROM gv$sql) a
       CROSS JOIN (SELECT SUM(value) AS b FROM gv$sysstat WHERE name = 'cell physical IO bytes eligible for predicate offload') t;
PROMPT <h2>3. SQL'lerin erişim yoluna göre dağılımı</h2>
PROMPT <p>SMART SCAN: offload oldu. INDEX ACCESS: optimizer index seçti, full scan yok. FULL SCAN, no offload: full scan var ama Smart Scan olmadı.</p>
WITH s AS (
  SELECT sql_id, MAX(parsing_schema_name) AS parsing_schema, MAX(SUBSTR(sql_text,1,150)) AS sql_text,
         SUM(executions) AS execs, SUM(elapsed_time)/1e6 AS ela_s, SUM(buffer_gets) AS gets,
         SUM(physical_read_bytes)/POWER(1024,3) AS read_gb,
         SUM(io_cell_offload_eligible_bytes)/POWER(1024,3) AS elig_gb,
         SUM(io_cell_offload_returned_bytes)/POWER(1024,3) AS ret_gb
  FROM   gv$sql
  WHERE  parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index,
         MAX(CASE WHEN options LIKE '%STORAGE%' THEN SUBSTR(access_predicates,1,200) END) AS storage_predicate
  FROM   gv$sql_plan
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
PROMPT <h2>4. Smart Scan'den en çok faydalanan 25 SQL</h2>
PROMPT <p>Yalnızca en az %10 kazanç sağlayanlar. Liste boşsa Smart Scan yapılıyor ama veri azalmıyor demektir. saved_gb: DB server'a gönderilmeyen veri. Storage index'in payı burada ayrılamaz.</p>
WITH s AS (
  SELECT sql_id, MAX(parsing_schema_name) AS parsing_schema, MAX(SUBSTR(sql_text,1,150)) AS sql_text,
         SUM(executions) AS execs, SUM(elapsed_time)/1e6 AS ela_s, SUM(buffer_gets) AS gets,
         SUM(physical_read_bytes)/POWER(1024,3) AS read_gb,
         SUM(io_cell_offload_eligible_bytes)/POWER(1024,3) AS elig_gb,
         SUM(io_cell_offload_returned_bytes)/POWER(1024,3) AS ret_gb
  FROM   gv$sql
  WHERE  parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index,
         MAX(CASE WHEN options LIKE '%STORAGE%' THEN SUBSTR(access_predicates,1,200) END) AS storage_predicate
  FROM   gv$sql_plan
  GROUP  BY sql_id
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, ROUND(s.elig_gb,2) AS eligible_gb, ROUND(s.ret_gb,2) AS returned_gb,
       ROUND(s.elig_gb - s.ret_gb,2) AS saved_gb, ROUND(100*(1 - s.ret_gb/NULLIF(s.elig_gb,0)),1) AS saved_pct,
       ROUND(s.ela_s/NULLIF(s.execs,0),2) AS s_per_exec, p.storage_predicate, s.sql_text
FROM   s LEFT JOIN p ON p.sql_id = s.sql_id
WHERE  s.elig_gb > 0 AND s.ret_gb < 0.9 * s.elig_gb
ORDER BY s.elig_gb - s.ret_gb DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>5. Smart Scan yapıp kazanç sağlamayan 25 SQL</h2>
PROMPT <p>Kazancı %10'un altında kalanlar. storage_predicate boşsa cell'e gönderilen filtre yoktur, satırların hepsi döner. Doluysa ya filtre az satır eliyordur ya da cell filtrelemeden gönderiyordur (6. bölüm).</p>
WITH s AS (
  SELECT sql_id, MAX(parsing_schema_name) AS parsing_schema, MAX(SUBSTR(sql_text,1,150)) AS sql_text,
         SUM(executions) AS execs, SUM(elapsed_time)/1e6 AS ela_s, SUM(buffer_gets) AS gets,
         SUM(physical_read_bytes)/POWER(1024,3) AS read_gb,
         SUM(io_cell_offload_eligible_bytes)/POWER(1024,3) AS elig_gb,
         SUM(io_cell_offload_returned_bytes)/POWER(1024,3) AS ret_gb
  FROM   gv$sql
  WHERE  parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index,
         MAX(CASE WHEN options LIKE '%STORAGE%' THEN SUBSTR(access_predicates,1,200) END) AS storage_predicate
  FROM   gv$sql_plan
  GROUP  BY sql_id
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, ROUND(s.elig_gb,2) AS eligible_gb, ROUND(s.ret_gb,2) AS returned_gb,
       ROUND(100*(1 - s.ret_gb/NULLIF(s.elig_gb,0)),1) AS saved_pct,
       CASE WHEN p.storage_predicate IS NULL THEN 'NO' ELSE 'YES' END AS has_filter, p.storage_predicate, s.sql_text
FROM   s LEFT JOIN p ON p.sql_id = s.sql_id
WHERE  s.elig_gb > 0 AND s.ret_gb >= 0.9 * s.elig_gb
ORDER BY s.elig_gb DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>6. Cell filtrelemeden mi gönderiyor?</h2>
PROMPT <p>passthru: cell veriyi filtrelemeden yolladı. block IO: Smart Scan klasik block okumaya döndü. Değerler açılıştan beri birikir; sıfır olanlar listelenmez.</p>
SELECT inst_id, name, value
FROM   gv$sysstat
WHERE  value > 0 AND (name LIKE 'cell num%' OR name LIKE '%passthru%' OR name LIKE 'chained rows%cell%')
ORDER BY inst_id, value DESC;
PROMPT <h2>7. Storage index: bağlı session'lar</h2>
PROMPT <p>v$sql storage index kazancını tutmaz. Session bazında tutulur; değer session açıldığından beri birikir, last_sql_id yalnızca ipucudur.</p>
SELECT * FROM (
SELECT e.inst_id, e.sid, e.username, e.program, NVL(e.sql_id, e.prev_sql_id) AS last_sql_id,
       ROUND(x.elig/POWER(1024,3),2) AS eligible_gb, ROUND(x.si/POWER(1024,3),2) AS si_saved_gb,
       ROUND(100*x.si/NULLIF(x.elig,0),1) AS si_saved_pct
FROM   gv$session e JOIN (
  SELECT t.inst_id, t.sid, SUM(CASE WHEN n.name = 'cell physical IO bytes eligible for predicate offload' THEN t.value END) AS elig,
         SUM(CASE WHEN n.name = 'cell physical IO bytes saved by storage index' THEN t.value END) AS si
  FROM   gv$sesstat t JOIN v$statname n ON n.statistic# = t.statistic#
  WHERE  n.name IN ('cell physical IO bytes eligible for predicate offload', 'cell physical IO bytes saved by storage index')
  GROUP  BY t.inst_id, t.sid) x ON x.inst_id = e.inst_id AND x.sid = e.sid
WHERE  x.elig > 0
ORDER BY x.si DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>8. Index kullandığı için Smart Scan yapmayan 25 SQL</h2>
PROMPT <p>Planda full scan yok. sample_index: planda geçen index'lerden biri. Az satır okuyan sorguda bu doğru davranıştır. gets_per_exec çok yüksekse full scan ile karşılaştırmaya değer.</p>
WITH s AS (
  SELECT sql_id, MAX(parsing_schema_name) AS parsing_schema, MAX(SUBSTR(sql_text,1,150)) AS sql_text,
         SUM(executions) AS execs, SUM(elapsed_time)/1e6 AS ela_s, SUM(buffer_gets) AS gets,
         SUM(physical_read_bytes)/POWER(1024,3) AS read_gb,
         SUM(io_cell_offload_eligible_bytes)/POWER(1024,3) AS elig_gb,
         SUM(io_cell_offload_returned_bytes)/POWER(1024,3) AS ret_gb
  FROM   gv$sql
  WHERE  parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index,
         MAX(CASE WHEN options LIKE '%STORAGE%' THEN SUBSTR(access_predicates,1,200) END) AS storage_predicate
  FROM   gv$sql_plan
  GROUP  BY sql_id
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, s.gets AS buffer_gets, ROUND(s.gets/NULLIF(s.execs,0)) AS gets_per_exec,
       ROUND(s.read_gb,2) AS read_gb, ROUND(s.ela_s/NULLIF(s.execs,0),3) AS s_per_exec, p.sample_index, s.sql_text
FROM   s JOIN p ON p.sql_id = s.sql_id
WHERE  s.elig_gb = 0 AND p.ix = 1 AND p.fs = 0
ORDER BY s.gets DESC
) WHERE ROWNUM <= 25;
PROMPT <h2>9. Full scan yapıp Smart Scan kullanmayan 25 SQL</h2>
PROMPT <p>İncelenmesi gereken liste. Olası nedenler: küçük tablo, buffer cache'ten okuma, direct path seçilmemesi, cell_offload_processing = FALSE.</p>
WITH s AS (
  SELECT sql_id, MAX(parsing_schema_name) AS parsing_schema, MAX(SUBSTR(sql_text,1,150)) AS sql_text,
         SUM(executions) AS execs, SUM(elapsed_time)/1e6 AS ela_s, SUM(buffer_gets) AS gets,
         SUM(physical_read_bytes)/POWER(1024,3) AS read_gb,
         SUM(io_cell_offload_eligible_bytes)/POWER(1024,3) AS elig_gb,
         SUM(io_cell_offload_returned_bytes)/POWER(1024,3) AS ret_gb
  FROM   gv$sql
  WHERE  parsing_schema_name NOT IN ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  GROUP  BY sql_id
),
p AS (
  SELECT sql_id,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS ix,
         MAX(CASE WHEN (operation LIKE '%TABLE ACCESS' OR operation LIKE 'MAT_VIEW%ACCESS') AND options LIKE '%FULL%' THEN 1
                  WHEN operation = 'INDEX' AND options LIKE '%FAST FULL%' THEN 1 ELSE 0 END) AS fs,
         MAX(CASE WHEN operation = 'INDEX' AND options NOT LIKE '%FAST FULL%' THEN object_name END) AS sample_index,
         MAX(CASE WHEN options LIKE '%STORAGE%' THEN SUBSTR(access_predicates,1,200) END) AS storage_predicate
  FROM   gv$sql_plan
  GROUP  BY sql_id
)
SELECT * FROM (
SELECT s.sql_id, s.parsing_schema, s.execs, ROUND(s.read_gb,2) AS read_gb, s.gets AS buffer_gets,
       ROUND(s.ela_s/NULLIF(s.execs,0),2) AS s_per_exec, p.ix AS also_uses_index, s.sql_text
FROM   s JOIN p ON p.sql_id = s.sql_id
WHERE  s.elig_gb = 0 AND p.fs = 1
ORDER BY s.read_gb DESC
) WHERE ROWNUM <= 25;
SPOOL OFF
SET MARKUP HTML OFF
EXIT
