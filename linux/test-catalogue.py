import catalogue as c
import json
import tempfile
from unittest.mock import patch
import io

record = {'id':'e12f53a3-e912-321d-bdc7-ed17ec525ec0','title':'Test',
          'release-group':{'primary-type':'EP'},'disambiguation':'45 RPM',
          'media':[{'format':'10" Vinyl','track-count':3,'tracks':[{'number':n} for n in ['A1','B1','B2']]}]}
assert c.edition(record,3)[1:5]==['EP','10','45','1+2']
assert not c.edition(record,2)
assert not c.edition(dict(record,media=[{'format':'CD','track-count':3}]),3)
assert c.split({'track-count':3})=='3'
assert c.split({'track-count':3,'tracks':[{'number':n} for n in ['1','2','3']]})=='3'
with tempfile.TemporaryDirectory() as temp, patch.object(c.urllib.request,'build_opener') as client:
    c.CACHE=c.Path(temp)
    client.return_value.open.return_value=io.BytesIO(json.dumps({'releases':[record]}).encode())
    c.main('search',3,'Rock & Roll','Some Artist')
    req=client.return_value.open.call_args.args[0]
    assert '/release/?query=' in req.full_url and '%26' in req.full_url
    client.return_value.open.side_effect=OSError()
    c.main('search',3,'Rock & Roll','Some Artist')
    assert client.return_value.open.call_count==1
