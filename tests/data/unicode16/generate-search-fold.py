#!/usr/bin/env python3
"""Generate bounded Unicode 16 ordinary Latin/Greek/Cyrillic search folding
from installed ICU 76.1 public Unicode normalization and case-fold APIs.
The generated table has no ICU runtime dependency. Restore with ICU76.1.
"""
from ctypes import CDLL, POINTER, byref, c_int32, c_uint16, c_uint8, c_int8, c_uint32, c_void_p
from pathlib import Path
icu=CDLL("libicuuc.so.76")
u_version=icu.u_getUnicodeVersion_76;u_version.argtypes=[POINTER(c_uint8)]
v=(c_uint8*4)();u_version(v);assert tuple(v)==(16,0,0,0),tuple(v)
ver=icu.u_getVersion_76;ver.argtypes=[POINTER(c_uint8)];ver(v);assert tuple(v)==(76,1,0,0),tuple(v)
instance=icu.unorm2_getNFDInstance_76;instance.argtypes=[POINTER(c_int32)];instance.restype=c_void_p
normalize=icu.unorm2_normalize_76;normalize.argtypes=[c_void_p,POINTER(c_uint16),c_int32,POINTER(c_uint16),c_int32,POINTER(c_int32)];normalize.restype=c_int32
fold=icu.u_strFoldCase_76;fold.argtypes=[POINTER(c_uint16),c_int32,POINTER(c_uint16),c_int32,c_uint32,POINTER(c_int32)];fold.restype=c_int32
category=icu.u_charType_76;category.argtypes=[c_int32];category.restype=c_int8
status=c_int32(0);nfd=instance(byref(status));assert status.value==0
def transform(c):
    raw=chr(c).encode('utf-16-le');n=len(raw)//2
    src=(c_uint16*n).from_buffer_copy(raw)
    dst=(c_uint16*32)();norm=(c_uint16*32)();e=c_int32(0)
    k=fold(dst,32,src,n,0,byref(e));assert e.value<=0
    e=c_int32(0);k=normalize(nfd,dst,k,norm,32,byref(e));assert e.value<=0
    value=bytes(norm)[:2*k].decode('utf-16-le')
    out=tuple(ord(x) for x in value if category(ord(x)) not in (6,7,8))
    return out
ranges=((0x0,0x24f),(0x370,0x52f),(0x1e00,0x1fff),(0x2c60,0x2c7f),(0xa640,0xa69f),(0xa720,0xa7ff),(0xab30,0xab6f),(0x10780,0x107bf),(0x1df00,0x1dfff))
rows=[]
for a,b in ranges:
    for c in range(a,b+1):
        if category(c) in (6,7,8):continue
        result=transform(c)
        if result and result!=(c,):
            assert len(result)<=3,(hex(c),result)
            rows.append((c,result))
rows.sort()
output=['/* Generated bounded Unicode 16.0 case-fold/NFD data using ICU 76.1; see tests/data/unicode16/LICENSE.txt. */',
        'static const MWSearchMapping mw_search_mappings[]={']
for c,value in rows:
    vals=value+(0,)*(3-len(value))
    output.append('{0x%x,%d,{%s}},'%(c,len(value),','.join('0x%x'%x for x in vals)))
output.append('};\n')
root=Path(__file__).resolve().parents[3]
(root/'src/foundation/localizedsearch16_data.h').write_text('\n'.join(output))
print(len(rows),'Unicode search mappings')
