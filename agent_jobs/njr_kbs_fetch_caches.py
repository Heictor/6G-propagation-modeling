#!/usr/bin/env python3
"""Fetch only the three checksum-pinned public KBS source caches by HTTP range.
Writes only under NJR_OUT_DIR. Does not download or extract the full archive.
"""
import hashlib, io, os, pathlib, re, urllib.request, zipfile
URL = 'https://zenodo.org/api/records/24851752/files/SWASTAR_Routing_Experiments_v1.0.0.zip/content'
PREFIX = 'Dataset/6G/Results/CPEEE_SWASTAR_B2_Strengthened/Threshold_05dB/Cache/'
HASHES = {
 'SWASTAR_Cache_Chicago_2000.mat':'93a0164501a4d55136b6a24a85dcb1173a07bc57ffe807ac1dacdcd22a65a2fe',
 'SWASTAR_Cache_SaoPaulo_2000.mat':'0c6847a44495121193c3645eab17f29c5d52facf62337df649dfa46c3bd2adc8',
 'SWASTAR_Cache_Tokyo_2000.mat':'e5e5c44c9a869a234cb5178205d82707cb6c5f6922da35c56412629c7dd2442c'}
class RangeFile(io.RawIOBase):
 def __init__(self,url):
  self.url=url;self.pos=0
  req=urllib.request.Request(url,headers={'Range':'bytes=0-0','Accept-Encoding':'identity'})
  with urllib.request.urlopen(req,timeout=90) as r:
   cr=r.headers.get('Content-Range','');match=re.fullmatch(r'bytes 0-0/(\d+)',cr)
   if r.status!=206 or not match: raise RuntimeError('HTTP server did not honor size range: '+cr)
   self.size=int(match.group(1))
 def readable(self):return True
 def seekable(self):return True
 def tell(self):return self.pos
 def seek(self,offset,whence=0):
  target=offset if whence==0 else self.pos+offset if whence==1 else self.size+offset
  if target<0:raise ValueError('negative seek')
  self.pos=target;return self.pos
 def read(self,size=-1):
  if self.pos>=self.size:return b''
  size=self.size-self.pos if size is None or size<0 else min(size,self.size-self.pos)
  if size==0:return b''
  start=self.pos;end=start+size-1
  req=urllib.request.Request(self.url,headers={'Range':f'bytes={start}-{end}','Accept-Encoding':'identity'})
  with urllib.request.urlopen(req,timeout=180) as r:
   cr=r.headers.get('Content-Range',''); expected=f'bytes {start}-{end}/{self.size}'
   if r.status!=206 or cr!=expected:raise RuntimeError('Unexpected range: '+cr+' expected '+expected)
   data=r.read()
  if len(data)!=size:raise IOError('Truncated range')
  self.pos+=len(data);return data
out=os.environ.get('NJR_OUT_DIR')
if not out:raise RuntimeError('NJR_OUT_DIR is required')
out=pathlib.Path(out);out.mkdir(parents=True,exist_ok=True)
with RangeFile(URL) as remote, zipfile.ZipFile(remote) as archive:
 for name,expected in HASHES.items():
  content=archive.read(PREFIX+name)
  actual=hashlib.sha256(content).hexdigest()
  if actual!=expected:raise RuntimeError('SHA-256 mismatch for '+name)
  (out/name).write_bytes(content)
  print(name, len(content), 'SHA256 VERIFIED',actual,flush=True)
print('Verified cache directory:',out)
(out/'kbs_source_cache_verified.txt').write_text('All three public archive caches passed SHA-256 validation.\n',encoding='utf-8')
