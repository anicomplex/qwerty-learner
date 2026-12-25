import struct,zlib,sys,os
b=open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'../data/words.pack'),'rb').read(); n,per,d=struct.unpack('<3I',b[4:16])
def part(i):
  o,l,r=struct.unpack('<3I',b[16+i*12:28+i*12]); return zlib.decompress(b[o:o+l],-15)
c=part(n+d).decode().split('\n'); print(len(c)); print('\n'.join(x[:200] for x in c[:14])); print([x for x in c if x[0]=='T'])
for k in ('\tcet4\t','\tarticle:fox\t'):
  i=[x for x in c if k in x][0]; print(i); r=part(n+int(i.split('\t')[1])); last=0;v=s=0;k=0
  for x in r:
    v|=(x&127)<<s; s+=7
    if x<128:
      last+= v//2 if v%2==0 else -(v+1)//2; v=s=0; k+=1
      if k<4: print(last,part(last//per).decode().split('\n')[last%per].split('\t'))
print(sum(1 for x in c if x[0]=='D'))
