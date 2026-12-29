# exadata

Oracle Exadata Eğitimi için dökümanlar

## İçerik
- `Oracle Exadata donanım ve yazılım sürümleri.pdf`: V1'den X11M'e donanım nesilleri ve 11.2'den 26.2'ye Exadata System Software sürümleri.
- `index.html`: sitenin açılış sayfası, rehber: akışların önerilen sırası, gezinme tuşları, komut dosyaları ve rapor script'lerinin kullanımı. Canlı: https://burakuysal8.github.io/exadata/
- `software-architecture-flow.html`: Exadata yazılım mimarisinin tıkladıkça ilerleyen akışı. Bir SQL sorgusunun DB server'dan (LIBCELL, iDB, RoCE) cell'e (CELLSRV, IORM, Smart Scan) gidip dönüşü; ardından RAC, diskmon/DSKM ve MS/RS/CLI ile yönetim. Canlı: https://burakuysal8.github.io/exadata/software-architecture-flow.html ; her adımın linki var (`#exa-0` … `#exa-9`).
- `iorm.html`: IORM kısa notları: nasıl çalışır, planlar, objective ve komutlar. Düz metin: `iorm-commands.txt`.
- `bulk-data-loading.html`: toplu veri yükleme notları: staging alanları, external table, direct path. Düz metin: `bulk-data-loading-commands.txt`.
- `backup-recovery.html`: backup ve recovery notları: yedek hedefleri, düzen, RMAN komutları. Düz metin: `backup-recovery-commands.txt`.
- `egitim-scriptleri.html`: eğitimde çalıştırılan scriptler, her birinin amacı ve nerede çalıştırılacağı ile. Düz metin: `egitim-scriptleri.txt`.
- `menu.js`: tüm akışların sağ üstündeki ortak menü. Yeni sayfa veya dosya buradaki listeye eklenir.
- `kilit.js`: seçme, kopyalama, sağ tık, kaydetme ve yazdırma kilidi. Yeni sayfanın `<head>` bölümüne eklenir; kopyalama yalnızca Kopyala düğmeleriyle yapılır.
- `dosya-*.html`, `surumler.html`, `slayt/`: `.txt`, `.sql` ve PDF dosyalarının kilitli sayfaları. Elle değiştirilmez; ham dosyayı değiştirip `python dosya-uret.py` çalıştırın.
- `_config.yml`: ham dosyaları siteden yayınlamaz, repoda bırakır.
- Yerelde bakmak için `python -m http.server`; kilit yüzünden sayfalar dosyadan açılınca boş görünür.
- `term-kopyala.js`: akışlardaki terminal panelinin Kopyala düğmesi; o adımın komutlarını yorumlarıyla kopyalar.
- `network-architecture-flow.html`: Exadata network mimarisinin tıkladıkça ilerleyen akışı: client (BONDETH0, NET3/NET4), management (NET0, ILOM, Ethernet switch, PDU) ve RDMA Network Fabric (RE0/RE1, RoCE). Adım linkleri `#net-0` … `#net-8`.
- `storage-entities-flow.html`: Bir physical disk'in ASM disk'e dönüşmesi (PHYSICALDISK → LUN → CELLDISK → GRIDDISK → ASM disk), her adımda CellCLI / SQL komutları ve örnek çıktılarla; hot/cold grid disk, failure group'lar ve disk değişimi dahil. Adım linkleri `#disk-0` … `#disk-9`.
- `storage-entities-commands.txt`: disk katmanları akışındaki komutlar, düz metin.
- `storage-tiers-flow.html`: Storage katmanlarının tıkladıkça ilerleyen akışı: compute server, RoCE, storage server, PMEM / XRMEM ve RDMA, Flash (write-through / write-back modları), Disk. Adım linkleri `#tier-0` … `#tier-16`.
- `storage-tiers-commands.txt`: storage katmanları akışındaki komutlar, düz metin.
- `smart-scan-flow.html`: Bir SQL'in Smart Scan ile adım adım çalışması ve storage index'in etkisi (plan, iDB, region eleme, filtre / projection, ölçüm, veri sırası). Adım linkleri `#scan-0` … `#scan-11`.
- `smart-scan-commands.txt`: Smart Scan akışındaki komutlar, düz metin.
- `smart-scan-report.sql`: hangi SQL'ler Smart Scan'den faydalandı, hangileri index kullandı, hangileri full scan yapıp offload olmadı (HTML rapor, ek lisans gerekmez).
- `smart-scan-report-awr.sql`: aynı 10 bölümlü raporun AWR geçmişiyle olanı (Diagnostics ve Tuning Pack lisansı gerekir).
