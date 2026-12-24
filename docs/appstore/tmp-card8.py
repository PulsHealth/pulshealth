# Usage: build.py <iphone capture> [ipad capture]
# Adds card 8 ("Ask for data with a link") to mac-build/cards-final.html.
import base64,io,os,sys,pathlib
from PIL import Image
R=pathlib.Path('/mnt/project-files/app-store-2.7')
t=pathlib.Path(os.environ.get('CARDS',R/'mac-build/cards-final.html')).read_text()
def uri(p,q=90):
  b=io.BytesIO();Image.open(p).convert('RGB').save(b,'JPEG',quality=q);return 'data:image/jpeg;base64,'+base64.b64encode(b.getvalue()).decode()
def r(a,b):
  global t;assert t.count(a)==1,(a,t.count(a));t=t.replace(a,b)
shot=uri(sys.argv[1]);pad=uri(sys.argv[2] if len(sys.argv)>2 else sys.argv[1]);og=uri(os.environ.get('REPO','/home/user/pulshealth')+'/site/public/og-health-data-request.png',94)
r("const styles = [",f"Object.assign(ASSETS,{{request:'{shot}','ipad-request':'{pad}',og:'{og}'}});\nconst styles = [")
r("short:'Share'}\n","short:'Share'},\n {title:'Ask for data<br>with a link.',sub:'Pick the types and send it.<br>They see everything first.',short:'Ask'}\n")
r("captureCard<=7","captureCard<=8")
r(" return `<div class=\"card ${id} s${n}",""" if(n===8) visual=phone('request')+`<div class="msg">Can you send me your heart rate and steps?</div><div class="lnk"><img src="${ASSETS.og}"><div><b>Health data request</b><span>pulshealth.com</span></div></div>`;
 return `<div class="card ${id} s${n}""")
r("body.capture{margin","""
.a.s8{background:#fff0f3;--accent:#0a7cff}.a.s8 .halo{background:#fbd3dc;top:43%}.a.s8 .orbit{display:none}
.a.s8 .phone{width:72%;left:6%;top:58.5%;transform:rotate(-5deg)}
.msg{position:absolute;z-index:7;right:8%;top:35.5%;width:66%;background:var(--accent);color:#fff;border-radius:6.2cqw;padding:3.8cqw 5cqw;font-size:5cqw;line-height:1.24;font-weight:550;letter-spacing:-.08cqw;box-shadow:0 2cqw 5cqw #8a1f3a26}
.lnk{position:absolute;z-index:7;right:8%;top:45.2%;width:66%;background:#e9e9ee;color:#111;border-radius:6.2cqw;overflow:hidden;box-shadow:0 3cqw 8cqw #8a1f3a33;line-height:1.25}.lnk img{display:block;width:100%}.lnk div{padding:3cqw 5cqw 3.6cqw}.lnk b{display:block;font-size:4.5cqw;font-weight:650}.lnk span{font-size:3.7cqw;color:#6b6b73}
.a.tablet.s8 .halo{top:36%}.a.tablet.s8 .phone{width:72%;left:4%;top:57%;transform:rotate(-5deg)}
.a.tablet .msg{width:50%;right:9%;top:32.5%;font-size:3.7cqw;padding:2.8cqw 3.6cqw;border-radius:4.4cqw}
.a.tablet .lnk{width:50%;right:9%;top:44%;border-radius:4.4cqw}.a.tablet .lnk div{padding:2.2cqw 3.6cqw 2.6cqw}.a.tablet .lnk b{font-size:3.3cqw}.a.tablet .lnk span{font-size:2.7cqw}
body.capture{margin""")
pathlib.Path(os.environ.get('OUT',R/'request-card/card.html')).write_text(t.replace('"captures-final/','"../captures-final/'))
