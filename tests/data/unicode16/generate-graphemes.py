#!/usr/bin/env python3
"""Generate pinned Unicode 16.0 grapheme property and test tables from UCD files."""
from pathlib import Path
from hashlib import sha256
import sys
ucd=Path(sys.argv[1]);root=Path(__file__).resolve().parents[3]
hashes={
'GraphemeBreakProperty.txt':'c29360bd6f7132811d701d29069541e827eb44bfc4c8fbde8c370d6982689dc1',
'GraphemeBreakTest.txt':'ee2b9354d270ac061b29f09662cafea06341d77e704b8cc6bd72aaeeda363cb5',
'DerivedCoreProperties.txt':'39d35161f2954497f69e08bdb9e701493f476a3d30222de20028feda36c1dabd',
'emoji-data.txt':'f1365a5173eee18e1f98b240cdc492e84a25f1ce7e0c9d1094eb29c41a22696a'}
for n,h in hashes.items():assert sha256((ucd/n).read_bytes()).hexdigest()==h,n
def ranges(file):
 for line in (ucd/file).read_text().splitlines():
  parts=[i.strip() for i in line.split('#')[0].split(';')]
  if len(parts)<2:continue
  lo,_,hi=parts[0].partition('..'); yield int(lo,16),int(hi or lo,16),parts[1:]
def table(name,rows):
 rows=sorted(rows); merged=[]
 for a,b,value in rows:
  if merged and merged[-1][1]+1==a and merged[-1][2]==value:merged[-1]=(merged[-1][0],b,value)
  else:
   assert not merged or a>merged[-1][1]
   merged.append((a,b,value))
 return 'static const MWGripRange '+name+'[]={\n'+''.join(f'{{0x{a:x},0x{b:x},{v}}},\n' for a,b,v in merged)+'};\n'
preamble='/* Generated Unicode 16.0 data; see tests/data/unicode16/LICENSE.txt. */\n'
output=preamble+table('mw_gcb_ranges',[(a,b,'MWG'+p[0]) for a,b,p in ranges('GraphemeBreakProperty.txt')])+table('mw_ep_ranges',[(a,b,'1') for a,b,p in ranges('emoji-data.txt') if p==['Extended_Pictographic']])+table('mw_incb_ranges',[(a,b,'MWI'+p[1]) for a,b,p in ranges('DerivedCoreProperties.txt') if len(p)==2 and p[0]=='InCB'])
(root/'src/foundation/grapheme16_data.h').write_text(output)
rows=[]
for line in (ucd/'GraphemeBreakTest.txt').read_text().splitlines():
 tokens=line.split('#')[0].split()
 if not tokens:continue
 units=[];breaks=[]
 for t in tokens:
  if t=='÷':breaks.append(len(units))
  elif t!='×':
   v=int(t,16)
   if v<0x10000:units.append(v)
   else:v-=0x10000;units.extend([0xd800+(v>>10),0xdc00+(v&1023)])
 rows.append((units,breaks))
cap=max(max(len(a),len(b)) for a,b in rows)
vectors=preamble+f'static const struct {{ unsigned n,nb; uint16_t u[{cap}]; unsigned b[{cap}]; }} vectors[]={{\n'
vectors+=''.join('{%d,%d,{%s},{%s}},\n'%(len(a),len(b),','.join(hex(v) for v in a),','.join(str(v) for v in b)) for a,b in rows)+'};\n'
(root/'tests/data/unicode16/grapheme-vectors.h').write_text(vectors)
print('Generated',len(rows),'official vector rows')
