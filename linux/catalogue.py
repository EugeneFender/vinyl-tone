"""On-demand MusicBrainz client shared by both desktop front ends."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import time
import urllib.parse
import urllib.request

BASE = 'https://musicbrainz.org/ws/2/release/'
AGENT = 'VinylTone/0.6.0 (https://github.com/EugeneFender/vinyl-tone)'
CACHE = Path(os.environ.get('XDG_CACHE_HOME') or Path.home()/'.cache')/'vinyl-tone'/'musicbrainz'

class Direct(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None

def fetch(url):
    CACHE.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = CACHE/hashlib.sha256(url.encode()).hexdigest()
    with (CACHE/'lock').open('a+') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        old = None
        try:
            old = json.loads(path.read_bytes())
            if time.time()-path.stat().st_mtime < 7*86400:
                return old
        except (ValueError, OSError):
            pass
        lock.seek(0)
        time.sleep(max(0, min(1.1, float(lock.read() or 0)+1.1-time.time())))
        lock.seek(0)
        lock.truncate()
        lock.write(str(time.time()))
        lock.flush()
        try:
            request = urllib.request.Request(url, headers={'User-Agent': AGENT})
            with urllib.request.build_opener(Direct()).open(request, timeout=12) as response:
                raw = response.read(4*1024*1024)
            result = json.loads(raw)
            if not isinstance(result, dict) or not ('media' in result or 'releases' in result):
                raise ValueError()
        except (OSError, ValueError):
            if old is not None:
                return old
            raise
        with tempfile.NamedTemporaryFile(dir=CACHE, delete=False) as f:
            f.write(raw)
        os.replace(f.name, path)
        return result

def split(m):
    n = m.get('track-count',0)
    marks = [re.match(r'([A-Za-z])(?:[ .-]*\d+)?$',t.get('number','')) for t in m.get('tracks',[])]
    if n and len(marks)==n and all(marks):
        letters = ''.join(x[1].upper() for x in marks)
        a = len(letters)-len(letters.lstrip(letters[0]))
        if a==n:
            return f'{n}+0'
        if letters[a:]==letters[a]*(n-a):
            return f'{a}+{n-a}'
    return str(n)

def edition(r,count):
    media = r.get('media',[])
    formats = [m.get('format') or '' for m in media]
    if not media or not all('vinyl' in f.lower() for f in formats):
        return
    sizes = {s for f in formats for s in (7,10,12) if f.startswith(str(s)+'"')}
    if len(sizes)>1 or any(not m.get('track-count') for m in media) or sum(m['track-count'] for m in media)!=count:
        return
    kind = {'Album':'LP','Single':'Single','EP':'EP'}.get((r.get('release-group') or {}).get('primary-type'),'-')
    note = r.get('disambiguation') or ''
    speed = re.search(r'\b(33|45|78)(?:[ ⅓./13]*)\s*rpm\b',' '.join(formats)+' '+note,re.I)
    artist = ''.join((a.get('name','')+a.get('joinphrase','')) for a in r.get('artist-credit',[]))
    parts = [artist,r.get('title'),r.get('date'),r.get('country'),str(len(media))+' × '+formats[0],note,r['id'][:8]]
    label = ' · '.join(' '.join(v.split()) for v in parts if v)
    return [r['id'],kind,str(next(iter(sizes),0)),speed[1] if speed else '0',','.join(map(split,media)),label]

def main(mode,number,term,artist=''):
    count = int(number)
    if mode=='search':
        def quote(s):
            return json.dumps(s,ensure_ascii=False)
        query = f'release:{quote(term)} AND tracks:{count}'
        if artist:
            query += ' AND artist:'+quote(artist)
        releases = fetch(BASE+'?'+urllib.parse.urlencode(dict(query=query,fmt='json',limit=100)))['releases']
    else:
        if not re.fullmatch('[a-f0-9-]{36}',term):
            raise ValueError()
        releases = [fetch(BASE+term+'?fmt=json&inc=recordings')]
    for r in releases:
        row = edition(r,count)
        if row:
            print('\t'.join(row))

if __name__=='__main__':
    main(*sys.argv[1:])
