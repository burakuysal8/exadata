-- smart-scan-report.sql
-- Smart Scan ve storage index kullanim raporu (HTML).
-- Calistirma : sqlplus / as sysdba @smart-scan-report.sql   -> smart_scan_report.html
-- Yetki      : v$ view'larina ve dba_tables'a SELECT. AWR / ASH / SQL Monitor kullanmaz, ek lisans gerekmez.
-- Kapsam     : v$sysstat instance acilisindan beri; v$sql yalnizca shared pool'da duran SQL'ler.
-- Karakter   : SQL metinlerindeki Turkce harfler icin once NLS_LANG ayarlayin:
--              Linux  : export NLS_LANG=AMERICAN_AMERICA.AL32UTF8
--              Windows: set NLS_LANG=AMERICAN_AMERICA.AL32UTF8
-- Not        : Yalnizca SELECT calistirir. gv$sql_plan'i bastan sona okur; buyuk shared pool'da yogun saat disinda calistirin.
SET DEFINE OFF
SET ECHO OFF FEEDBACK OFF VERIFY OFF TIMING OFF PAGESIZE 50000 LINESIZE 32000 TRIMSPOOL ON NUMWIDTH 15 LONG 4000
SET MARKUP HTML ON SPOOL ON ENTMAP OFF HEAD "<meta charset='utf-8'><title>Smart Scan raporu</title><style>body{font:14px Arial;margin:24px;color:#14213D}h1{font-size:24px}h2{font-size:18px;margin:28px 0 4px;border-left:5px solid #E09A00;padding-left:8px}table{border-collapse:collapse;margin:8px 0}th{background:#14213D;color:#fff;padding:5px 8px;text-align:left}td{border:1px solid #ddd;padding:4px 8px;vertical-align:top}</style>"
COLUMN sql_text ENTMAP ON
COLUMN storage_predicate ENTMAP ON
COLUMN program ENTMAP ON
SPOOL smart_scan_report.html
PROMPT <h1>Smart Scan ve storage index raporu</h1>
PROMPT <h2>1. Instance acilisindan beri toplam</h2>
PROMPT <p>offload_pct: okunan verinin Smart Scan icin uygun kismi. si_saved_pct: o kisimdan storage index sayesinde hic okunmayan.</p>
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
PROMPT <h2>2. Asagidaki SQL listeleri ne kadarini kapsiyor?</h2>
PROMPT <p>coverage_pct dusukse Smart Scan yapan SQL'lerin cogu shared pool'dan cikmistir; listeler acilistan beri olani temsil etmez, smart-scan-report-awr.sql daha iyi sonuc verir.</p>
SELECT ROUND(a.b/POWER(1024,3),1) AS eligible_in_vsql_gb, ROUND(t.b/POWER(1024,3),1) AS eligible_since_startup_gb,
       ROUND(100*a.b/NULLIF(t.b,0),1) AS coverage_pct
FROM   (SELECT SUM(io_cell_offload_eligible_bytes) AS b FROM gv$sql) a
       CROSS JOIN (SELECT SUM(value) AS b FROM gv$sysstat WHERE name = 'cell physical IO bytes eligible for predicate offload') t;
PROMPT <h2>3. SQL'lerin erisim yoluna gore dagilimi</h2>
PROMPT <p>SMART SCAN: offload oldu. INDEX ACCESS: optimizer index secti, full scan yok. FULL SCAN, no offload: full scan var ama Smart Scan olmadi.</p>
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
PROMPT <h2>4. Smart Scan'den en cok faydalanan 25 SQL</h2>
PROMPT <p>Yalnizca en az %10 kazanc saglayanlar. Liste bossa Smart Scan yapiliyor ama veri azalmiyor demektir. saved_gb: DB server'a gonderilmeyen veri. Storage index'in payi burada ayrilamaz.</p>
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
PROMPT <h2>5. Smart Scan yapip kazanc saglamayan 25 SQL</h2>
PROMPT <p>Kazanci %10'un altinda kalanlar. storage_predicate bossa cell'e gonderilen filtre yoktur, satirlarin hepsi doner. Doluysa ya filtre az satir eliyordur ya da cell filtrelemeden gonderiyordur (6. bolum).</p>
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
PROMPT <h2>6. Cell filtrelemeden mi gonderiyor?</h2>
PROMPT <p>passthru: cell veriyi filtrelemeden yolladi. block IO: Smart Scan klasik block okumaya dondu. Degerler acilistan beri birikir; sifir olanlar listelenmez.</p>
SELECT inst_id, name, value
FROM   gv$sysstat
WHERE  value > 0 AND (name LIKE 'cell num%' OR name LIKE '%passthru%' OR name LIKE 'chained rows%cell%')
ORDER BY inst_id, value DESC;
PROMPT <h2>7. Storage index: bagli session'lar</h2>
PROMPT <p>v$sql storage index kazancini tutmaz. Session bazinda tutulur; deger session acildigindan beri birikir, last_sql_id yalnizca ipucudur.</p>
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
PROMPT <h2>8. Index kullandigi icin Smart Scan yapmayan 25 SQL</h2>
PROMPT <p>Planda full scan yok. sample_index: planda gecen index'lerden biri. Az satir okuyan sorguda bu dogru davranistir. gets_per_exec cok yuksekse full scan ile karsilastirmaya deger.</p>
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
PROMPT <h2>9. Full scan yapip Smart Scan kullanmayan 25 SQL</h2>
PROMPT <p>Incelenmesi gereken liste. Olasi nedenler: kucuk tablo, buffer cache'ten okuma, direct path secilmemesi, cell_offload_processing = FALSE.</p>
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
PROMPT <h2>10. Index yerine Smart Scan ile hizlanabilecek 25 aday SQL</h2>
PROMPT <p>On elemedir, kanit degildir. est_scan_s: tabloyu bastan sona taramanin tahmini suresi (tablo boyutu optimizer istatistiklerinden; istatistigi olmayan tablo listeye girmez). gets_pct_of_table yuksekse index ile tablonun buyuk kismi okunuyordur. total_scan_tb cok yuksekse SQL sik calisiyordur, index kalsin.</p>
PROMPT <p>Karar vermeden once SQL'i FULL hint ile test edin. 5. ve 6. bolumde Smart Scan kazanci %0 gorunuyorsa once onun nedenini bulun.</p>
PROMPT <p>Tarama hizi, bu sistemde daha once Smart Scan yapmis SQL'lerin okudugu veri ve suresinden hesaplanir (ortanca). En az 3 ornek yoksa 5 GB/s varsayilir. Sureye join ve sort da girdigi icin olculen hiz genelde gercek hizin altinda kalir, liste temkinli olur.</p>
with r as (
  select case when count(*) >= 3 then median(rate) else 5 end as gbs, count(*) as sample_sql
  from  (select sql_id,
                sum(io_cell_offload_eligible_bytes)/power(1024,3) / nullif(sum(elapsed_time)/1e6,0) as rate
         from   gv$sql
         group  by sql_id
         having sum(io_cell_offload_eligible_bytes) >= power(1024,3) * greatest(sum(executions),1))
)
select round(gbs,2) as scan_gb_per_s, sample_sql,
       case when sample_sql >= 3 then 'MEASURED: median of past Smart Scan SQL' else 'DEFAULT: not enough Smart Scan history' end as source
from   r;
with r as (
  select /*+ materialize */ case when count(*) >= 3 then median(rate) else 5 end as gbs, count(*) as sample_sql
  from  (select sql_id,
                sum(io_cell_offload_eligible_bytes)/power(1024,3) / nullif(sum(elapsed_time)/1e6,0) as rate
         from   gv$sql
         group  by sql_id
         having sum(io_cell_offload_eligible_bytes) >= power(1024,3) * greatest(sum(executions),1))
),
q as (
  select /*+ materialize */ sql_id, plan_hash_value, max(parsing_schema_name) as parsing_schema,
         max(substr(sql_text,1,100)) as sql_text, sum(executions) as execs,
         sum(elapsed_time)/1e6/nullif(sum(executions),0) as s_per_exec,
         sum(buffer_gets)/nullif(sum(executions),0) as gets_per_exec,
         sum(rows_processed)/nullif(sum(executions),0) as rows_per_exec
  from   gv$sql
  where  parsing_schema_name not in ('SYS','SYSTEM','DBSNMP','SYSMAN','GSMADMIN_INTERNAL','SYSRAC','SYSBACKUP','SYSDG','SYSKM','AUDSYS','MDSYS','CTXSYS','XDB','WMSYS','ORDSYS','OLAPSYS','LBACSYS','DVSYS')
  group  by sql_id, plan_hash_value
  having sum(executions) > 0 and sum(io_cell_offload_eligible_bytes) = 0
  and    sum(elapsed_time)/1e6/nullif(sum(executions),0) > (select 2/gbs from r)
),
p as (
  select /*+ materialize */ distinct sql_id, plan_hash_value, object_owner, object_name
  from   gv$sql_plan
  where  operation = 'TABLE ACCESS' and options like 'BY%INDEX ROWID%'
  and    sql_id in (select sql_id from q)
),
seg as (
  select /*+ materialize */ owner, table_name as segment_name, blocks*8192/power(1024,3) as gb
  from   dba_tables
  where  blocks > 0 and (owner, table_name) in (select object_owner, object_name from p)
),
t as (
  select /*+ materialize */ p.sql_id, p.plan_hash_value, sum(seg.gb) as tab_gb,
         max(p.object_name) keep (dense_rank last order by seg.gb) as biggest_table
  from   p join seg on seg.owner = p.object_owner and seg.segment_name = p.object_name
  group  by p.sql_id, p.plan_hash_value
)
select * from (
  select q.sql_id, q.parsing_schema, t.biggest_table, q.execs,
         round(q.s_per_exec,1) as s_per_exec,
         round(t.tab_gb / r.gbs,1) as est_scan_s,
         round(q.gets_per_exec) as gets_per_exec,
         round(100 * q.gets_per_exec * 8192 / (t.tab_gb * power(1024,3)),1) as gets_pct_of_table,
         round(q.rows_per_exec) as rows_per_exec,
         round(q.execs * t.tab_gb / 1024,1) as total_scan_tb,
         q.sql_text
  from   q join t on t.sql_id = q.sql_id and t.plan_hash_value = q.plan_hash_value
         cross join r
  where  t.tab_gb >= 1
  and    q.s_per_exec > 2 * t.tab_gb / r.gbs
  order  by q.execs * (q.s_per_exec - t.tab_gb / r.gbs) desc
) where rownum <= 25;
SPOOL OFF
SET MARKUP HTML OFF
EXIT
