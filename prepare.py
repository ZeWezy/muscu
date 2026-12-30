"""Copie la page de ../muscu dans www/, sans aucun appel à internet."""
import re, shutil, pathlib
ici = pathlib.Path(__file__).parent; src = ici.parent / 'muscu'; w = ici / 'www'
for d in ('produits', 'mvt', 'photos'): (w / d).mkdir(parents=True, exist_ok=True)
h = (src / 'index.html').read_text()
# le carnet est glissé ici par l'app, avant tout autre script
h = h.replace('<title>', '<!--CARNET--><title>', 1)
assert 'https://fonts' not in h and h.count('<!--CARNET-->') == 1
(w / 'index.html').write_text(h)
(w / 'archivo.woff2').unlink(missing_ok=True)
fichiers = ['lecteur.js', 'lecteur2.js'] + [f'{d}/{p.name}' for d, m in (('mvt', '*.webp'), ('photos', '*.webp'), ('produits', '*.json')) for p in (src / d).glob(m)]
for f in fichiers:
    if not (w / f).exists() or (w / f).stat().st_size != (src / f).stat().st_size: shutil.copyfile(src / f, w / f)
