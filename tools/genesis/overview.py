import sys, json, glob, os
from PIL import Image, ImageDraw
src=sys.argv[1]; out=sys.argv[2]
files=sorted(glob.glob(f'{src}/spr_*.png'))
tiles=[]
for f in files:
    im=Image.open(f).convert('RGB')
    # crop to the last (largest) item of the first row: find rightmost non-magenta block
    W,H=im.size
    px=im.load()
    # scan columns from right for non-magenta in first row band
    cols=[x for x in range(W) if any(px[x,y]!=(255,0,255) for y in range(0,H,2))]
    # split into runs
    runs=[];s=cols[0];p=cols[0]
    for c in cols[1:]:
        if c!=p+1: runs.append((s,p)); s=c
        p=c
    runs.append((s,p))
    x0,x1=runs[-1]
    rows=[y for y in range(H) if any(px[x,y]!=(255,0,255) for x in range(x0,x1+1,2))]
    crop=im.crop((x0,rows[0],x1+1,rows[-1]+1))
    tiles.append((os.path.basename(f)[4:8],crop))
cell=300; per=6
n=len(tiles); rowsn=(n+per-1)//per
sheet=Image.new('RGB',(per*cell,rowsn*(cell+20)),(20,20,30))
d=ImageDraw.Draw(sheet)
for i,(name,im) in enumerate(tiles):
    s=min(1,(cell-10)/max(im.size))
    im2=im.resize((max(1,int(im.width*s)),max(1,int(im.height*s))),Image.NEAREST)
    cx=(i%per)*cell; cy=(i//per)*(cell+20)
    sheet.paste(im2,(cx+(cell-im2.width)//2,cy+cell-im2.height))
    d.text((cx+5,cy+cell+3),name,fill=(255,255,0))
sheet.save(out)
print(sheet.size)
