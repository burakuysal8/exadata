"""Ham dosyalardan (.txt, .sql, PDF) kilitli sayfaları üretir. Dosyalardan biri değişince çalıştırın: python dosya-uret.py
Ham dosyalar repoda durur ama siteden yayınlanmaz (_config.yml). PDF için: pip install pymupdf pillow"""
import html, io, re, sys
from pathlib import Path
R = Path(__file__).resolve().parent
rd = lambda p: p.read_text(encoding='utf-8')
def wr(ad, s): (R / ad).write_text(s, encoding='utf-8', newline='\r\n')
METIN = [
    ('storage-entities-commands.txt', 'Disk katmanları komutları'),
    ('storage-tiers-commands.txt', 'PMEM, Flash ve Disk komutları'),
    ('smart-scan-commands.txt', 'Smart Scan komutları'),
    ('iorm-commands.txt', 'IORM komutları'),
    ('bulk-data-loading-commands.txt', 'Veri yükleme komutları'),
    ('backup-recovery-commands.txt', 'Backup ve recovery komutları'),
    ('egitim-scriptleri.txt', 'Eğitimde çalıştırılan scriptler'),
    ('smart-scan-report.sql', 'Smart Scan raporu'),
    ('smart-scan-report-awr.sql', 'Smart Scan raporu (AWR)')]
PDF = 'Oracle Exadata donanım ve yazılım sürümleri.pdf'
iorm = rd(R / 'iorm.html')
BAS = iorm[:iorm.index('<title>')]  # charset, viewport
FONT = ''.join(re.findall(r'<link [^>]+>\n?', iorm[:iorm.index('<style>')]))
STIL = iorm[iorm.index('<style>\n'):iorm.index('</head>')]  # sayfa stili + kilit
KOPYA = iorm[iorm.rindex('<script>'):iorm.rindex('</script>') + 9]
def sayfa(ad, baslik, govde, stil='', script=''):
    s = STIL.replace('</style>', stil + '</style>', 1)
    wr(ad, f'{BAS}<title>{baslik}</title>\n{FONT}{s}</head><body>\n'
           f'<header class="top"><b>{baslik}</b></header>\n<script src="menu.js"></script>\n<main>\n<h1>{baslik}</h1>\n{govde}</main>\n{script}\n</body></html>\n')
for f, baslik in METIN:
    t = rd(R / f).lstrip('﻿').rstrip('\n')
    not_ = (f'Dosyanın tamamını Kopyala ile alıp DB server\'da <code>{f}</code> adıyla kaydedin, SQL*Plus ile çalıştırın.' if f.endswith('.sql')
            else 'Kopyala düğmesi metnin tamamını alır.')
    sayfa(f'dosya-{Path(f).stem}.html', baslik,
          f'<p>{not_}</p>\n<div class="code"><button type="button">Kopyala</button><pre tabindex="0"><code>{html.escape(t, quote=False)}</code></pre></div>\n',
          'main{max-width:1100px}\n', KOPYA)
if '--pdfsiz' not in sys.argv:
    import fitz
    from PIL import Image
    (R / 'slayt').mkdir(exist_ok=True)
    d = fitz.open(R / PDF); sl = []
    for i, p in enumerate(d, 1):
        x = p.get_pixmap(matrix=fitz.Matrix(1600 / p.rect.width, 1600 / p.rect.width))
        Image.frombytes('RGB', (x.width, x.height), x.samples).save(R / 'slayt' / f'{i:02}.webp', quality=82, method=6)
        metin = html.escape(' '.join(p.get_text().split()))
        sl.append(f'<figure><canvas width="{x.width}" height="{x.height}" data-s="slayt/{i:02}.webp" role="img" aria-label="Slayt {i}: {metin}"></canvas><figcaption>{i} / {len(d)}</figcaption></figure>')
    sayfa('surumler.html', 'Donanım ve yazılım sürümleri',
          "<p>V1'den X11M'e donanım nesilleri ve 11.2'den 26.2'ye Exadata System Software sürümleri.</p>\n" + '\n'.join(sl) + '\n',
          'main{max-width:1240px}\nfigure{padding:0;overflow:hidden}\ncanvas{display:block;width:100%;height:auto}\nfigcaption{margin:0;padding:8px 14px}\n',
          """<script>
/* Slaytlar canvas'a çizilir: sayfa kaydedilince resimler dosyaya girmez */
const go=new IntersectionObserver(l=>l.forEach(async e=>{if(!e.isIntersecting)return;const c=e.target;go.unobserve(c);
  try{c.getContext('2d').drawImage(await createImageBitmap(await(await fetch(c.dataset.s)).blob()),0,0);c.dataset.tamam=1}catch(x){go.observe(c)}}),{rootMargin:'800px'});
document.querySelectorAll('canvas').forEach(c=>go.observe(c));
</script>""")
