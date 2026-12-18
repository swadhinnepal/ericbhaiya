#!/bin/bash
cd /home/user/sv2
for f in title body; do google-chrome --headless=new --no-sandbox --disable-gpu --no-pdf-header-footer --print-to-pdf=$f.pdf $f.html 2>/dev/null; done
pdfunite title.pdf body.pdf Heme_Standard_MOCK.pdf
pdfinfo body.pdf | grep Pages
python3 - <<'PY'
import subprocess
out=subprocess.run(['pdftotext','-layout','body.pdf','-'],capture_output=True,text=True).stdout
for i,p in enumerate(out.split('\f')[:-1]):
    L=[l for l in p.split('\n') if l.strip()]
    heads=[l.strip() for l in L if l.strip()[:2] in ('1S','2T','3T','4S','5L','6N','7R') or l.strip().startswith(('1 Summary','2 The Obj','3 The Sol','4 Safety','5 Learning','6 Next','7 Ref'))]
    print(i+1,len(L),'lines |',L[0].strip()[:50],'|',heads)
PY
