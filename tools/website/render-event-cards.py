#!/usr/bin/env python3
"""Render the public DB snapshot into crawlable, script-free event cards."""
from pathlib import Path
import html,json,re
from datetime import datetime
root=Path(__file__).resolve().parents[2]
data=json.loads((root/'web/official/events-preview.json').read_text())
e=html.escape
cards=[]
for row in data['events']:
    ident=int(row['id']);date=row['startDate'] if row['endDate']==row['startDate'] else row['startDate']+' — '+row['endDate']
    cards.append(f'''<a class="event-preview-row" href="/app/#/events/{ident}"><img src="{e(row['imageUrl'],quote=True)}" width="80" height="80" loading="lazy" alt="{e(row['name'],quote=True)}活動圖片"><span><small>{e(date)}</small><strong>{e(row['name'])}</strong><span>{e(row['venue'])}</span></span><span aria-hidden="true">↗</span></a>''')
content='<div class="event-list" aria-label="近期公開活動">'+''.join(cards)+'</div><p class="scene-footnote">正式活動資料 · 更新於 '+e(data['updatedAt'][:10])+' · 資料來源：同人誌中心<br>點選場次可在 App 查看詳情。</p><p class="scene-footnote event-source-notice">活動消息來源為<a href="https://www.doujin.com.tw/" target="_blank" rel="noopener noreferrer">同人誌中心</a>；相關活動資訊、圖片與文字之權利歸同人誌中心及各原權利人所有。CosCircle 僅作整理與來源引介，實際內容請以來源網站及主辦單位公告為準。</p>'
p=root/'web/official/index.html';s=p.read_text();s,n=re.subn(r'<!--event-cards:start-->.*?<!--event-cards:end-->',lambda _: '<!--event-cards:start-->'+content+'<!--event-cards:end-->',s,flags=re.S);assert n==1;p.write_text(s)
