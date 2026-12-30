"""Copie la page de ../muscu dans www/, sans aucun appel à internet."""
import re, shutil, pathlib
ici = pathlib.Path(__file__).parent; src = ici.parent / 'muscu'; w = ici / 'www'
(w / 'produits').mkdir(parents=True, exist_ok=True); (w / 'mvt').mkdir(exist_ok=True)
h = (src / 'index.html').read_text()
lien = re.search(r'<link rel="stylesheet" href="https://fonts[^>]*>', h).group(0)
police = '<style>@font-face{font-family:Archivo;font-weight:400 900;font-stretch:100% 125%;src:url(archivo.woff2) format("woff2")}</style>'
h = h.replace(lien, '<!--CARNET-->' + police)
h = re.sub(r'<link[^>]*fonts\.g[^>]*>', '', h)
assert 'https://fonts' not in h and h.count('<!--CARNET-->') == 1
(w / 'index.html').write_text(h)
for f in ['lecteur.js', 'lecteur2.js', *[f'mvt/{p.name}' for p in (src / 'mvt').glob('*.webp')], *[f'produits/{p.name}' for p in (src / 'produits').glob('*.json')]]:
    if not (w / f).exists() or (w / f).stat().st_size != (src / f).stat().st_size: shutil.copyfile(src / f, w / f)
