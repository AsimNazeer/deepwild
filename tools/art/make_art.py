from PIL import Image, ImageDraw, ImageFilter, ImageFont
import math, random
random.seed(7)
S=1024
def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(len(a)))
def icon(size=1024, bg=True):
    im=Image.new("RGBA",(S,S),(0,0,0,0))
    d=ImageDraw.Draw(im)
    if bg:
        # rounded square with vertical gradient (night sky to deep teal)
        grad=Image.new("RGBA",(S,S))
        gd=ImageDraw.Draw(grad)
        for y in range(S):
            gd.line([(0,y),(S,y)],fill=lerp((20,40,62,255),(6,14,22,255),y/S))
        mask=Image.new("L",(S,S),0)
        ImageDraw.Draw(mask).rounded_rectangle([24,24,S-24,S-24],radius=200,fill=255)
        im.paste(grad,(0,0),mask)
        # stars
        for i in range(40):
            x,y=random.randint(120,S-120),random.randint(100,420)
            r=random.choice([2,3,3,4])
            d.ellipse([x-r,y-r,x+r,y+r],fill=(220,240,255,random.randint(90,200)))
    # isometric block
    cx,cy=S//2,S//2+40
    w=300; h=170; depth=330
    top=[(cx,cy-h-140),(cx+w,cy-140),(cx,cy+h-140),(cx-w,cy-140)]
    left=[(cx-w,cy-140),(cx,cy+h-140),(cx,cy+h-140+depth),(cx-w,cy-140+depth)]
    right=[(cx+w,cy-140),(cx,cy+h-140),(cx,cy+h-140+depth),(cx+w,cy-140+depth)]
    # glow behind
    glow=Image.new("RGBA",(S,S),(0,0,0,0))
    ImageDraw.Draw(glow).ellipse([cx-380,cy-300,cx+380,cy+420],fill=(63,208,200,90))
    glow=glow.filter(ImageFilter.GaussianBlur(70))
    im.alpha_composite(glow)
    d=ImageDraw.Draw(im)
    d.polygon(left,fill=(58,68,80,255))
    d.polygon(right,fill=(42,50,60,255))
    d.polygon(top,fill=(78,92,106,255))
    # pixel texture on top (grass tufts) and sides (dirt speckles)
    def quad_point(q,u,v):
        a,b,c,dd=q
        p1=(a[0]+(b[0]-a[0])*u, a[1]+(b[1]-a[1])*u)
        p2=(dd[0]+(c[0]-dd[0])*u, dd[1]+(c[1]-dd[1])*u)
        return (p1[0]+(p2[0]-p1[0])*v, p1[1]+(p2[1]-p1[1])*v)
    N=8
    for q,cols in [(top,[(70,82,96),(90,104,118),(64,76,88)]),(left,[(50,60,70),(66,76,88),(46,54,64)]),(right,[(36,44,52),(48,56,66),(32,38,46)])]:
        for i in range(N):
            for j in range(N):
                if random.random()<0.45:
                    pts=[quad_point(q,i/N,j/N),quad_point(q,(i+1)/N,j/N),quad_point(q,(i+1)/N,(j+1)/N),quad_point(q,i/N,(j+1)/N)]
                    d.polygon(pts,fill=random.choice(cols)+(255,))
    # glowing teal crystal vein on the right face
    for face,cells in [(right,[(0.3,0.45),(0.42,0.55),(0.55,0.48),(0.42,0.68),(0.66,0.62),(0.55,0.78)]),(left,[(0.6,0.5),(0.48,0.62),(0.7,0.72)])]:
        for (u,v) in cells:
            pts=[quad_point(face,u,v),quad_point(face,u+0.1,v),quad_point(face,u+0.1,v+0.1),quad_point(face,u,v+0.1)]
            d.polygon(pts,fill=(80,230,220,255))
    g2=Image.new("RGBA",(S,S),(0,0,0,0))
    gd2=ImageDraw.Draw(g2)
    c=quad_point(right,0.55,0.65)
    gd2.ellipse([c[0]-110,c[1]-110,c[0]+110,c[1]+110],fill=(63,230,220,110))
    g2=g2.filter(ImageFilter.GaussianBlur(40))
    im.alpha_composite(g2)
    # edges
    d=ImageDraw.Draw(im)
    for poly in (top,left,right):
        d.line(poly+[poly[0]],fill=(14,18,24,255),width=10,joint="curve")
    # crystal shards growing from the top face
    cg=Image.new("RGBA",(S,S),(0,0,0,0))
    ImageDraw.Draw(cg).ellipse([cx-200,cy-420,cx+200,cy-60],fill=(63,230,220,120))
    cg=cg.filter(ImageFilter.GaussianBlur(50))
    im.alpha_composite(cg)
    d=ImageDraw.Draw(im)
    base_y=cy-140
    for (dx,hh,ww,col) in [(-90,260,70,(60,200,196)),(70,210,60,(52,180,176)),(0,360,90,(96,240,232)),(-170,150,46,(52,180,176)),(150,140,44,(60,200,196))]:
        bx=cx+dx; by=base_y+abs(dx)*0.15
        pts=[(bx-ww/2,by),(bx-ww/2*0.8,by-hh*0.75),(bx,by-hh),(bx+ww/2*0.8,by-hh*0.75),(bx+ww/2,by)]
        d.polygon(pts,fill=col+(255,))
        d.polygon([(bx,by),(bx,by-hh),(bx+ww/2*0.8,by-hh*0.75),(bx+ww/2,by)],fill=tuple(int(c*0.75) for c in col)+(255,))
        d.line(pts+[pts[0]],fill=(14,40,44,255),width=6)
        d.line([(bx-ww*0.15,by-hh*0.2),(bx-ww*0.15,by-hh*0.7)],fill=(210,255,250,200),width=5)
    return im.resize((size,size),Image.LANCZOS)

base=icon()
base.resize((512,512),Image.LANCZOS).save("/tmp/art/icon.png")
base.resize((192,192),Image.LANCZOS).save("/tmp/art/icon_192.png")
# adaptive: foreground (block, no bg) and background
fg=icon(bg=False)
fgc=Image.new("RGBA",(1024,1024),(0,0,0,0))
small=fg.resize((640,640),Image.LANCZOS)
fgc.alpha_composite(small,(192,192))
fgc.resize((432,432),Image.LANCZOS).save("/tmp/art/icon_fg_432.png")
bgim=Image.new("RGBA",(432,432))
bd=ImageDraw.Draw(bgim)
for y in range(432):
    bd.line([(0,y),(432,y)],fill=lerp((20,40,62,255),(6,14,22,255),y/432))
bgim.save("/tmp/art/icon_bg_432.png")
# windows ico
base.save("/tmp/art/icon.ico",sizes=[(256,256),(128,128),(64,64),(48,48),(32,32),(16,16)])
# splash 1280x720
W,H=1280,720
sp=Image.new("RGBA",(W,H))
sd=ImageDraw.Draw(sp)
for y in range(H):
    sd.line([(0,y),(W,y)],fill=lerp((14,30,46,255),(4,9,14,255),y/H))
ic=icon(bg=False).resize((330,330),Image.LANCZOS)
sp.alpha_composite(ic,(W//2-165,110))
font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",88)
txt="DEEPWILD"
tw=sd.textlength(txt,font=font)
sd.text(((W-tw)/2+3,470+4),txt,font=font,fill=(0,0,0,160))
sd.text(((W-tw)/2,470),txt,font=font,fill=(63,208,200,255))
f2=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",28)
t2="Explore. Dig. Build. Survive."
tw2=sd.textlength(t2,font=f2)
sd.text(((W-tw2)/2,585),t2,font=f2,fill=(160,174,188,255))
sp.convert("RGB").save("/tmp/art/splash.png")
print("ok")
