#!/usr/bin/env python3
"""YANG 输入法 7.6 引擎自测：解析 Swift 词库/修正表，
复刻 ImeEngine 候选评分与 VoiceCorrector 逻辑验证。
无 Swift 编译器环境下用；与 Swift 同步维护评分常量。"""
import pathlib, re, sys
KB = pathlib.Path(__file__).resolve().parent.parent / "YangKeyboard"
lex = (KB/"PinyinLexicon.swift").read_text()
eng = (KB/"ImeEngine.swift").read_text()
loc = (KB/"LocalAI.swift").read_text()

# ---- parse data ----
syl_sec = lex.split("static let words")[0]
syllables = dict(re.findall(r'"([a-z]+)":\s*"([^"]+)"', syl_sec))
for k,v in re.findall(r'"([a-z]+)":\s*"([^"]+)"', eng.split("extraSyllables")[1].split("]")[0]):
    syllables.setdefault(k,v)
# 7.6 两端共用词表：bigWords 全拼=词@词频
word_dict = {}
def add_word(code,text,freq):
    lst = word_dict.setdefault(code,[])
    for e in lst:
        if e[0]==text:
            if freq>e[1]: e[1]=freq
            return
    lst.append([text,freq])
big_sec = lex.split("static let bigWords")[1].split("englishWords")[0]
for code,text,freq in re.findall(r'([a-z]+)=([^\s@"]+)@(\d+)', big_sec):
    add_word(code,text,int(freq))
for code in word_dict: word_dict[code].sort(key=lambda e:-e[1])
common_words = set(re.findall(r'"([^"]+)"', eng.split("commonWords: Set<String> = [")[1].split("]")[0]))
common_chars = re.search(r'commonChars =\s*\n?\s*"([^"]+)"', eng).group(1)
rank = {}
for i,c in enumerate(common_chars): rank.setdefault(c,i)
def char_rank(c): return rank.get(c,500) if c else 999
initial_chars = dict(re.findall(r'"([a-z])":\s*"(.)"', eng.split("initialChars")[1].split("]")[0]))
tail_chars = dict(re.findall(r'"([a-z])":\s*"(.)"', eng.split("tailChars")[1].split("]")[0]))
assoc_sec = eng.split("static let associations")[1].split("commonChars")[0]
associations = {k: re.findall(r'"([^"]+)"',v) for k,v in re.findall(r'"([^"]+)":\s*\[([^\]]+)\]', assoc_sec)}
bigram_sec = eng.split("static let bigrams")[1].split("commonWords")[0]
bigrams = {k: re.findall(r'"([^"]+)"',v) for k,v in re.findall(r'"([^"]+)":\s*\[([^\]]+)\]', bigram_sec)}
hot_words = dict(re.findall(r'"([^"]+)":\s*"([a-z]+)"', eng.split("static let hotWords")[1].split("= [",1)[1].split("]")[0]))
emoji_by_code = dict(re.findall(r'"([a-z]+)":\s*"([^"]+)"', eng.split("static let emojiByCode")[1].split("= [",1)[1].split("]")[0]))
# 7.4 权重状态（复刻 Swift 分层权重）
import time as _time
NOW = [_time.time()]
user_counts={}; user_ts={}; pinned=set(); demoted=set()
custom_entries=[]; personal_bigrams={}
SETTINGS={"fuzzy":True,"hotwords":False,"offline":False,"online":False,"emoji":True,"learning":True}
def reset_personal():
    user_counts.clear(); user_ts.clear(); pinned.clear(); demoted.clear()
    custom_entries.clear(); personal_bigrams.clear()
    SETTINGS.update({"fuzzy":True,"hotwords":False,"offline":False,"online":False,"emoji":True,"learning":True})
def learn(code,text):
    if not SETTINGS["learning"]: return
    user_counts[f"{code}|{text}"]=user_counts.get(f"{code}|{text}",0)+1
    user_counts[f"|{text}"]=user_counts.get(f"|{text}",0)+1
    user_ts[f"{code}|{text}"]=NOW[0]; user_ts[f"|{text}"]=NOW[0]
    demoted.discard(f"{code}|{text}"); demoted.discard(f"|{text}")
def learn_context(prev,text):
    if not SETTINGS["learning"] or not prev or prev==text: return
    k=f"{prev[-4:]}|{text}"; personal_bigrams[k]=personal_bigrams.get(k,0)+1
def learn_bonus(code,text):
    if not SETTINGS["learning"]: return 0
    exact=user_counts.get(f"{code}|{text}",0); anyc=user_counts.get(f"|{text}",0)
    if not exact and not anyc: return 0
    last=user_ts.get(f"{code}|{text}", user_ts.get(f"|{text}", NOW[0]-14*86400))
    age_days=max(0,(NOW[0]-last)/86400)
    decay=max(0.15, 0.5**(age_days/30))
    bonus=(min(220,exact*45)+min(80,anyc*10))*decay
    if exact and NOW[0]-last<600: bonus+=110*(1-(NOW[0]-last)/600)
    return bonus
def is_pinned(code,text): return f"{code}|{text}" in pinned or f"|{text}" in pinned
def is_demoted(code,text): return f"{code}|{text}" in demoted or f"|{text}" in demoted
def set_pinned(on,code,text):
    (pinned.add if on else pinned.discard)(f"{code}|{text}")
    if on: demoted.discard(f"{code}|{text}")
def demote(code,text):
    user_counts.pop(f"{code}|{text}",None); user_counts.pop(f"|{text}",None)
    pinned.discard(f"{code}|{text}"); demoted.add(f"{code}|{text}"); demoted.add(f"|{text}")
def add_custom(code,text):
    e=f"{code}|{text}"
    if e in custom_entries: custom_entries.remove(e)
    custom_entries.insert(0,e); demoted.discard(e)
def hot_enabled(): return SETTINGS["hotwords"]
def weight_bonus(code,text,context_next=()):
    bonus=0.0
    if is_pinned(code,text): bonus+=1400
    if f"{code}|{text}" in custom_entries: bonus+=1200
    personal=learn_bonus(code,text); bonus+=personal
    if text in context_next: bonus+=190
    elif any(text.startswith(x) or x.startswith(text) for x in context_next): bonus+=90
    if hot_enabled() and personal==0 and text in hot_words: bonus+=35
    return bonus
def next_word_associations(context):
    tail=context[-8:]
    if not tail: return []
    def uniq(lst):
        seen=set(); return [x for x in lst if not (x in seen or seen.add(x))]
    personal=[]
    for ln in range(min(4,len(tail)),0,-1):
        prefix=tail[-ln:]+"|"
        personal=[(k[len(prefix):],c) for k,c in personal_bigrams.items() if k.startswith(prefix)]
        if personal: break
    personal_next=uniq([t for t,_ in sorted(personal,key=lambda x:-x[1])])
    if personal_next:
        for ln in range(min(4,len(tail)),0,-1):
            if tail[-ln:] in bigrams: return uniq(personal_next+bigrams[tail[-ln:]])
        return personal_next
    for ln in range(min(4,len(tail)),0,-1):
        key=tail[-ln:]
        if key in bigrams: return uniq(bigrams[key])
        if ln==1 and key in associations: return uniq(associations[key])
    for word,tails in associations.items():
        if tail.endswith(word): return uniq(tails)
    return []

def segment_syllables(code):
    n=len(code); dp=[None]*(n+1); dp[0]=[]
    for i in range(n):
        if dp[i] is None: continue
        for ln in range(min(6,n-i),0,-1):
            sub=code[i:i+ln]
            if sub not in syllables: continue
            cand=dp[i]+[sub]
            if dp[i+ln] is None or len(cand)<len(dp[i+ln]): dp[i+ln]=cand
    return dp[n]
initials_index={}
for code,entries in word_dict.items():
    parts=segment_syllables(code)
    if not parts or len(parts)<2: continue
    ini=''.join(p[0] for p in parts)
    if len(ini)<2: continue
    for t,f in entries: initials_index.setdefault(ini,[]).append((code,t,f))
for k in initials_index: initials_index[k].sort(key=lambda x:-x[2])
sorted_word_codes=sorted(word_dict); sorted_initials=sorted(initials_index)
def prefix_range(sorted_list,prefix):
    return [c for c in sorted_list if c.startswith(prefix)]

def best_path(n,edges_at):
    dp=[None]*(n+1); dp[0]=("", "", [], 0, 2, 0, 0, 0)
    for i in range(n):
        if dp[i] is None: continue
        base=dp[i]
        for to,text,code,score,quality,*flags in edges_at(i):
            is_word=flags[0] if len(flags)>0 else False
            is_rare=flags[1] if len(flags)>1 else False
            if not (i<to<=n): continue
            cand=(base[0]+text, base[1]+code, base[2]+[code],
                  base[3]+score-15, min(base[4],quality), base[5]+1,
                  base[6]+(1 if is_word else 0), base[7]+(1 if is_rare else 0))
            ex=dp[to]
            if ex is None or cand[3]>ex[3] or (cand[3]==ex[3] and cand[5]<ex[5]):
                dp[to]=cand
    return dp[n]

def pinyin_edges(chars,i):
    n=len(chars); edges=[]
    for ln in range(1,min(14,n-i)+1):
        sub=''.join(chars[i:i+ln])
        for t,f in word_dict.get(sub,[])[:3]:
            edges.append((i+ln,t,sub,40+ln*10+f*0.6+learn_bonus(sub,t),2,True,False))
        if sub in syllables:
            for r,ch in enumerate(syllables[sub][:3]):
                edges.append((i+ln,ch,sub,10+ln*10-r*9-char_rank(ch)*0.15+learn_bonus(sub,ch),2,False,char_rank(ch)>=450))
        if 2<=ln<=6 and sub in initials_index:
            for code,t,f in initials_index[sub][:2]:
                edges.append((i+ln,t,code,ln*10+f*0.4+learn_bonus(code,t),0,True,False))
    rest=''.join(chars[i:n])
    if rest not in syllables and len(rest)<=5:
        tail=None
        if len(rest)==1 and chars[i] in tail_chars: tail=tail_chars[chars[i]]
        else:
            matches=sorted([k for k in syllables if k.startswith(rest)],
                           key=lambda k:(len(k),char_rank(syllables[k][0])))
            if matches: tail=syllables[matches[0]][0]
        if tail: edges.append((n,tail,rest,-10-char_rank(tail)*0.05,1))
    if chars[i] in initial_chars:
        edges.append((i+1,initial_chars[chars[i]],chars[i],-25,0))
    return edges

def finalize(pool):
    best={}
    for cand in pool:  # text,consumed,code,kind,score
        ex=best.get(cand[0])
        if ex is None or cand[4]>ex[4] or (cand[4]==ex[4] and cand[1]>ex[1]):
            best[cand[0]]=cand
    visible=[c for c in best.values() if c[3] in ("raw","custom") or not is_demoted(c[2],c[0])]
    out=sorted(visible,key=lambda c:(-c[4],-c[1],c[0]))
    res=out[:40]
    raw=[c for c in out if c[3]=="raw"]
    if raw and not any(c[3]=="raw" for c in res):
        if len(res)>=40: res[39]=raw[0]
        else: res.append(raw[0])
    return res

CONFUSIONS=[("zh","z"),("ch","c"),("sh","s"),("n","l"),("r","l"),("f","h"),
("an","ang"),("en","eng"),("in","ing"),("ian","iang"),("uan","uang"),
("ai","ei"),("ao","ou"),("ie","ei"),("ui","iu"),("un","uen"),("ong","iong"),
("k","g"),("t","d"),("p","b"),("q","j"),("x","s"),("m","n")]
NEIGHBORS={"q":"wa","w":"qeas","e":"wrsd","r":"etdf","t":"ryfg","y":"tugh","u":"yijh","i":"uojk","o":"ipkl","p":"ol","a":"qwsz","s":"awedxz","d":"serfcx","f":"drtgcv","g":"ftyhvb","h":"gyujnb","j":"huiknm","k":"jiolm","l":"kop","z":"asx","x":"zsdc","c":"xdfv","v":"cfgb","b":"vghn","n":"bhjm","m":"njk"}
def corrections(inp,existing):
    if not (3<=len(inp)<=24): return []
    if inp in word_dict or inp in syllables: return []
    variants={}
    def offer(v,cost):
        if v==inp or len(v)<2: return
        if v in variants and variants[v]<=cost: return
        variants[v]=cost
    for a,b in CONFUSIONS:
        if not SETTINGS["fuzzy"]: break
        for frm,to in [(a,b),(b,a)]:
            start=0
            while True:
                idx=inp.find(frm,start)
                if idx<0: break
                offer(inp[:idx]+to+inp[idx+len(frm):],1); start=idx+len(frm)
    chars=list(inp)
    for i,ch in enumerate(chars):
        for nb in NEIGHBORS.get(ch,""):
            v=chars.copy(); v[i]=nb; offer(''.join(v),2)
    for i in range(1,len(chars)):
        if chars[i]==chars[i-1]: offer(''.join(chars[:i]+chars[i+1:]),1)
    for i in range(len(chars)):
        offer(''.join(chars[:i]+chars[i+1:]),2)
        if i+1<len(chars):
            v=chars.copy(); v[i],v[i+1]=v[i+1],v[i]; offer(''.join(v),2)
    if len(inp)<=12:
        for i in range(len(chars)+1):
            for ch in "aeiounlghr":
                offer(''.join(chars[:i]+[ch]+chars[i:]),3)
    found=[]; seen_text=set(existing)
    for variant,cost in variants.items():
        if variant in word_dict:
            for t,f in word_dict[variant][:2]:
                if t not in seen_text:
                    seen_text.add(t); found.append((t,variant,cost,f))
        elif cost<=2 and len(variant)<=16:
            path=best_path(len(variant),lambda i,v=variant:[e for e in pinyin_edges(list(v),i) if e[4]==2])
            if path and path[5]>1 and (path[0] in common_words or any(len(w)>=2 and w in path[0] for w in common_words)) and path[0] not in seen_text:
                seen_text.add(path[0]); found.append((path[0],variant,cost,50))
    found.sort(key=lambda x:(x[2],-(x[3]+(45 if x[0] in common_words else 0))))
    return [(t,len(inp),code,"correction",900-cost*10+learn_bonus(code,t)) for t,code,cost,f in found[:3]]

def pinyin_candidates(inp,context=''):
    inp=''.join(c for c in inp.lower() if c.isalpha())
    if not inp: return []
    chars=list(inp); n=len(chars); pool=[]
    context_next=set(next_word_associations(context)) if context else set()
    def add(text,consumed,code,kind,score):
        if text and consumed>0:
            pool.append((text,consumed,code,kind,score+weight_bonus(code,text,context_next)+((25 if kind=="prediction" else 0 if kind=="initials" else 45) if text in common_words else 0)))
    for entry in custom_entries:
        code,text=entry.split("|",1)
        if code==inp: add(text,n,code,"custom",800)
        elif code.startswith(inp) and n>=2: add(text,n,code,"custom",660)
        elif inp.startswith(code) and len(code)>=2: add(text,len(code),code,"custom",700)
    if hot_enabled() and n>=2:
        for text,code in hot_words.items():
            if code==inp: add(text,n,code,"hotword",600)
            elif code.startswith(inp): add(text,n,code,"hotword",545)
    if SETTINGS["emoji"] and inp in emoji_by_code:
        add(emoji_by_code[inp],n,inp,"emoji",585)
    path=best_path(n,lambda i:[e for e in pinyin_edges(chars,i) if e[4]==2]) or best_path(n,lambda i:pinyin_edges(chars,i))
    if path:
        solid=path[6]>0 or path[7]==0; bonus=((1000 if solid else 300) if path[4]==2 else 420 if path[4]==1 else 200) if path[5]>1 and n>=4 else 0
        add(path[0],n,path[1],"sentence" if path[5]>1 else "word",bonus+path[3])
        if path[4]==2 and path[0] in associations:
            for i,tail in enumerate(associations[path[0]]):
                add(path[0]+tail,n,path[1],"prediction",460-i*10)
        if path[4]==2:
            for i,nxt in enumerate(next_word_associations(path[0])[:3]):
                add(path[0]+nxt,n,path[1],"prediction",475-i*10)
    for j in range(n,0,-1):
        sub=inp[:j]
        for t,f in word_dict.get(sub,[])[:4]:
            sw = sub in syllables and len(t)>1
            add(t,j,sub,"word",(635+f*0.2) if sw else (720+f if j==n else 520+j*8+f*0.5))
        if sub in syllables:
            for r,ch in enumerate(syllables[sub][:(10 if j==n else 3)]):
                add(ch,j,sub,"char",660-r*10-char_rank(ch)*0.01 if j==n else 470+j*8-r*6-char_rank(ch)*0.05)
    if n>=2:
        exact_done = path is not None and path[4]==2
        for code in prefix_range(sorted_word_codes,inp):
            if code==inp: continue
            extra=len(code)-n
            base=(585-extra*15) if exact_done else (640-extra*20 if extra<=2 else 610-extra*10)
            for t,f in word_dict[code][:2]:
                add(t,n,code,"prediction",base+f*0.3)
    if n>=2:
        pinyin_like = inp in syllables or any(k.startswith(inp) and k!=inp for k in syllables)
        ini_base = 565 if pinyin_like else 615
        for code,t,f in initials_index.get(inp,[])[:6]:
            add(t,n,code,"initials",ini_base+f*0.3)
        if inp not in initials_index:
            for key in prefix_range(sorted_initials,inp):
                if key==inp: continue
                for code,t,f in initials_index[key][:2]:
                    add(t,n,code,"initials",600-(len(key)-n)*15+f*0.3)
    if inp not in syllables and n>=2:
        seen=set(); matches=sorted([k for k in syllables if k.startswith(inp)],key=lambda k:char_rank(syllables[k][0]))
        order=0
        for syl in matches[:8]:
            for idx,ch in enumerate(syllables[syl][:2]):
                if ch in seen: continue
                seen.add(ch); add(ch,n,syl,"char",650-order*8 if idx==0 else 590-order*5)
            order+=1
    if n==1 and chars[0] in initial_chars:
        add(initial_chars[chars[0]],1,inp,"char",680)
    if inp=="ok": add("OK",2,"ok","english",695)
    add(inp,n,inp,"raw",-100)
    base=finalize(pool)
    exact_high = any(f>=88 for t,f in word_dict.get(inp,[]))
    if SETTINGS["fuzzy"] and not exact_high:
        existing={c[0] for c in base}; fuzzy=[]
        variants=set()
        for a,b in CONFUSIONS:
            for frm,to in [(a,b),(b,a)]:
                start=0
                while True:
                    idx=inp.find(frm,start)
                    if idx<0: break
                    variants.add(inp[:idx]+to+inp[idx+len(frm):]); start=idx+len(frm)
        for variant in variants:
            if variant==inp: continue
            if variant in syllables:
                for rank,ch in enumerate(syllables[variant][:3]):
                    if ch not in existing and not is_demoted(variant,ch):
                        fuzzy.append((ch,n,variant,"correction",595-rank*8+weight_bonus(variant,ch,context_next)))
            for t,f in word_dict.get(variant,[])[:2]:
                if t not in existing and not is_demoted(variant,t):
                    fuzzy.append((t,n,variant,"correction",600+f*0.3+weight_bonus(variant,t,context_next)))
        if fuzzy: base=finalize(base+fuzzy)
    corr=corrections(inp,{c[0] for c in base if c[3]!='correction'})
    merged=base.copy()
    if corr:
        at=0 if corr[0][0] in common_words else min(1,len(merged))
        ct={c[0] for c in corr}
        merged=[c for c in merged if c[0] not in ct]
        merged[min(at,len(merged)):min(at,len(merged))]=corr
    return merged[:40]

def t9_encode(p):
    m={}
    for letters,d in [("abc","2"),("def","3"),("ghi","4"),("jkl","5"),("mno","6"),("pqrs","7"),("tuv","8"),("wxyz","9")]:
        for c in letters: m[c]=d
    return ''.join(m[c] for c in p if c in m)
t9_word_index={}; t9_syl_index={}
for code,entries in word_dict.items():
    for t,f in entries: t9_word_index.setdefault(t9_encode(code),[]).append((code,t,f))
for k in t9_word_index: t9_word_index[k].sort(key=lambda x:-x[2])
for syl in syllables: t9_syl_index.setdefault(t9_encode(syl),[]).append(syl)
for k in t9_syl_index: t9_syl_index[k].sort(key=lambda s:char_rank(syllables[s][0]))
sorted_t9=sorted(t9_word_index)
t9_initials_index={}
for ini,items in initials_index.items():
    for code,t,f in items:
        t9_initials_index.setdefault(t9_encode(ini),[]).append((code,t,f))
for k in t9_initials_index: t9_initials_index[k].sort(key=lambda x:-x[2])
def t9_edges(chars,i):
    n=len(chars); edges=[]
    for ln in range(1,min(16,n-i)+1):
        sub=''.join(chars[i:i+ln])
        for code,t,f in t9_word_index.get(sub,[])[:3]:
            edges.append((i+ln,t,code,40+ln*10+f*0.6+learn_bonus(code,t),2,True,False))
        for syl in t9_syl_index.get(sub,[])[:3]:
            ch=syllables[syl][0]
            edges.append((i+ln,ch,syl,10+ln*10-char_rank(ch)*0.15+learn_bonus(syl,ch),2,False,char_rank(ch)>=450))
    rest=''.join(chars[i:n])
    if rest not in t9_syl_index and len(rest)<=5:
        best=None; best_rank=10**9
        for code,syls in t9_syl_index.items():
            if code.startswith(rest):
                for syl in syls:
                    r=char_rank(syllables[syl][0])
                    if r<best_rank: best_rank=r; best=syl
        if best: edges.append((n,syllables[best][0],best,-10-best_rank*0.05,1))
    return edges
def t9_candidates(digits):
    digits=''.join(c for c in digits if c in "23456789")
    if not digits: return []
    chars=list(digits); n=len(chars); pool=[]
    def add(text,consumed,code,kind,score):
        if text and consumed>0:
            pool.append((text,consumed,code,kind,score+learn_bonus(code,text)+((25 if kind=="prediction" else 0 if kind=="initials" else 45) if text in common_words else 0)))
    path=best_path(n,lambda i:[e for e in t9_edges(chars,i) if e[4]==2]) or best_path(n,lambda i:t9_edges(chars,i))
    if path:
        solid=path[6]>0 or path[7]==0; bonus=((1000 if solid else 300) if path[4]==2 else 420) if path[5]>1 and n>=4 else 0
        add(path[0],n,path[1],"sentence" if path[5]>1 else "word",bonus+path[3])
        if path[4]==2 and path[0] in associations:
            for i,tail in enumerate(associations[path[0]]):
                add(path[0]+tail,n,path[1],"prediction",460-i*10)
    for j in range(n,0,-1):
        sub=digits[:j]
        for code,t,f in t9_word_index.get(sub,[])[:5]:
            add(t,j,code,"word",720+f if j==n else 520+j*8+f*0.5)
        for syl in t9_syl_index.get(sub,[])[:4]:
            for r,ch in enumerate(syllables[syl][:(6 if j==n else 2)]):
                add(ch,j,syl,"char",660-r*10-char_rank(ch)*0.01 if j==n else 470+j*8-r*6-char_rank(ch)*0.05)
    if n>=2:
        for dc in prefix_range(sorted_t9,digits):
            if dc==digits: continue
            extra=len(dc)-n
            base=640-extra*20 if extra<=2 else 450-extra*8
            for code,t,f in t9_word_index[dc][:2]:
                add(t,n,code,"prediction",base+f*0.3)
    if n>=2:
        for code,t,f in [x for x in t9_initials_index.get(digits,[]) if x[2]>=75][:6]:
            add(t,n,code,"initials",655+f*0.35)
    if n==1:
        first={"2":"啊","3":"的","4":"个","5":"了","6":"你","7":"是","8":"他","9":"我"}
        if digits in first: add(first[digits],1,digits,"char",680)
    if digits=="65": add("OK",2,"ok","english",695)
    add(digits,n,digits,"raw",-100)
    return finalize(pool)

# ---- voice corrector replica ----
fixes=[(a,b) for a,b in re.findall(r'\("([^"]+)",\s*"([^"]+)"\)', loc.split("static let fixes")[1].split("homophones")[0])]
KEEP={"谢谢","看看","听听","想想","试试","等等","慢慢","好好","天天","人人","妈妈","爸爸","哥哥","姐姐","弟弟","妹妹","宝宝","爷爷","奶奶"}
def dedupe(s):
    for w in ["手机","荣耀","微信","优惠","库存","现货","分期","国补","价格","时间","明天","今天","可以","没有","知道","喜欢","需要","麻烦","稍等","马上"]:
        s=s.replace(w+w,w)
    for ln in range(4,1,-1):
        chars=list(s); i=0
        while i+ln*2<=len(chars):
            a=''.join(chars[i:i+ln]); b=''.join(chars[i+ln:i+ln*2])
            if a==b and not any(c in "，。？！" or c.isdigit() or (c.isascii() and c.isalpha()) for c in a):
                del chars[i+ln:i+ln*2]
            else: i+=1
        s=''.join(chars)
    chars=list(s); i=1
    while i<len(chars):
        if chars[i]==chars[i-1] and chars[i] not in "，。？！…" and not chars[i].isdigit() and not (chars[i].isascii() and chars[i].isalpha()):
            if ''.join(chars[i-1:i+1]) not in KEEP:
                del chars[i]; continue
        i+=1
    return ''.join(chars)
DIGITS={"零":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9}
def parse_amount(text):
    total=section=0; pending=None; last_unit=1; saw=False
    for ch in text:
        if ch in DIGITS: pending=DIGITS[ch]; saw=True
        elif ch in "十百千":
            unit={"十":10,"百":100,"千":1000}[ch]
            section+=(pending if pending is not None else 1)*unit; pending=None; last_unit=unit; saw=True
        elif ch=="万":
            section+=pending or 0; total+=(section or 1)*10000; section=0; pending=None; last_unit=10000; saw=True
        else: return None
    if pending is not None:
        section+=pending*(last_unit//10) if last_unit>=100 else pending
    v=total+section
    return v if saw and v>0 else None
def format_money(s):
    amount=set("零一二两三四五六七八九十百千万"); chars=list(s); out=""; i=0
    while i<len(chars):
        if chars[i] in amount:
            j=i
            while j<len(chars) and chars[j] in amount: j+=1
            phrase=''.join(chars[i:j]); nxt=chars[j] if j<len(chars) else None
            whole=(i==0 and j==len(chars)); money_next=nxt in "块元钱" if nxt else False
            money_prev=out.endswith(("价格","售价","到手","优惠后")) or (out.endswith("是") and len(phrase)>=3)
            if len(phrase)>=2 and (money_next or whole or money_prev):
                v=parse_amount(phrase)
                if v:
                    out+=str(v)
                    if money_next:
                        out+="元"; i=j+1
                        if nxt=="块" and i<len(chars) and chars[i]=="钱": i+=1
                    else: i=j
                    continue
            out+=phrase; i=j
        else:
            out+=chars[i]; i+=1
    s=out; result=""; rc=list(s); k=0
    while k<len(rc):
        if rc[k].isdigit():
            j=k
            while j<len(rc) and rc[j].isdigit(): j+=1
            if j<len(rc) and rc[j]=="块":
                result+=''.join(rc[k:j])+"元"; k=j+1
                if k<len(rc) and rc[k]=="钱": k+=1
                continue
            result+=''.join(rc[k:j]); k=j
        else:
            result+=rc[k]; k+=1
    return result
def voice_correct(raw,add_punct=True):
    s=raw.strip()
    if not s: return s
    for f in ["嗯嗯嗯","嗯嗯","呃呃","啊啊啊"]: s=s.replace(f,"")
    for f in ["嗯","呃","额"]:
        s=s.replace("，"+f+"，","，").replace("。"+f+"，","。")
        if s.startswith(f+"，") or s.startswith(f+"、"): s=s[2:]
        elif s.startswith(f) and len(s)>1 and s[1] not in "，。？！":
            if s[1] not in "度外定名": s=s[1:]
    for f in ["就是说","然后然后","那个那个"]: s=s.replace(f,"")
    while s.startswith("那个"): s=s[2:]
    if s.endswith("啊") or s.endswith("呀啊"): s=s[:-1]
    s=s.replace(" ","")
    for word,mark in [("感叹号","！"),("逗号","，"),("句号","。"),("问号","？"),("冒号","："),("顿号","、")]:
        s=s.replace(word,mark)
    for half,full in [(",","，"),("?","？"),("!","！"),(";","；")]:
        s=s.replace(half,full)
    while "。。" in s: s=s.replace("。。","。")
    s=s.replace("，。","。").replace("，，","，")
    for wrong,right in sorted(fixes,key=lambda x:-len(x[0])):
        if wrong!=right: s=s.replace(wrong,right)
    s=dedupe(s); s=format_money(s)
    if add_punct and s and s[-1] not in "。？！…，、；：,.?!":
        q=any(w in s for w in ["吗","呢","么","多少","怎么","什么","哪里","哪","谁","为什么","几","有没有","是不是","好不好"])
        s+="？" if q else "。"
    return s

if __name__=="__main__" and len(sys.argv)>1 and sys.argv[1]=="explore":
    for inp in ["65","64426","nihao","wo","xie","ni","w","ok","nh","rongy","niha","hon","nihaoma","rongyaoshouji","woxiangmai","6442662","6442","xiexie","hao","zh","nihai","nihaoo","rongyaoshoujiduoshaoqian","woxiangmairongyaoshouji"]:
        fn=t9_candidates if inp.isdigit() else pinyin_candidates
        print(inp,[c[0] for c in fn(inp)[:8]])
    for t in ["嗯那个容耀手机多少钱","金额是三千五百块钱","我们我们明天见","谢谢谢谢","这款过补后多少钱","价格是3500块","嗯，我想买个手鸡壳","稍等我查一下库纯"]:
        print(t,"->",voice_correct(t))

def run_tests():
    passed=0; failed=[]
    def check(name,cond,detail=""):
        nonlocal passed
        if cond: passed+=1; print(f"PASS {name}")
        else: failed.append(name); print(f"FAIL {name} {detail}")
    def texts(cands): return [c[0] for c in cands]
    # 短输入首选
    check("65九宫格OK第一", texts(t9_candidates("65"))[0]=="OK", texts(t9_candidates("65")))
    check("64426你好第一", texts(t9_candidates("64426"))[0]=="你好")
    check("6442662你好吗第一", texts(t9_candidates("6442662"))[0]=="你好吗")
    check("6442联想你好第一", texts(t9_candidates("6442"))[0]=="你好", texts(t9_candidates("6442"))[:4])
    check("nihao你好第一", texts(pinyin_candidates("nihao"))[0]=="你好")
    check("wo我第一非我们", texts(pinyin_candidates("wo"))[0]=="我")
    check("xie谢写前二", texts(pinyin_candidates("xie"))[:2]==["谢","写"], texts(pinyin_candidates("xie"))[:4])
    check("ni你第一", texts(pinyin_candidates("ni"))[0]=="你")
    check("w我第一", texts(pinyin_candidates("w"))[0]=="我")
    check("ok OK第一", texts(pinyin_candidates("ok"))[0]=="OK")
    check("nh简拼你好第一", texts(pinyin_candidates("nh"))[0]=="你好")
    check("rongy荣耀第一", texts(pinyin_candidates("rongy"))[0]=="荣耀", texts(pinyin_candidates("rongy"))[:3])
    check("niha联想你好第一", texts(pinyin_candidates("niha"))[0]=="你好", texts(pinyin_candidates("niha"))[:3])
    check("hon红第一", texts(pinyin_candidates("hon"))[0]=="红")
    check("zh这中靠前", texts(pinyin_candidates("zh"))[:2]==["这","中"], texts(pinyin_candidates("zh"))[:4])
    check("hao好第一非好的", texts(pinyin_candidates("hao"))[0]=="好")
    # 长句/分段/剩余
    check("长句荣耀手机多少钱", texts(pinyin_candidates("rongyaoshoujiduoshaoqian"))[0]=="荣耀手机多少钱")
    check("长句我想买荣耀手机", texts(pinyin_candidates("woxiangmairongyaoshouji"))[0]=="我想买荣耀手机")
    seg=pinyin_candidates("nihaoma")
    check("nihaoma整句第一", texts(seg)[0]=="你好吗")
    part=[c for c in seg if c[0]=="你好"]
    check("分段候选你好消耗5", bool(part) and part[0][1]==5, seg[:5])
    rest=pinyin_candidates("nihaoma"[5:])
    check("选段后剩余ma有候选", bool(rest) and texts(rest)[0]=="吗", texts(rest)[:3])
    check("任意长串有候选", len(pinyin_candidates("asdfghjkl"))>0)
    # 纠错
    corr=pinyin_candidates("nihaoo")
    check("纠错nihaoo你好靠前", "你好" in texts(corr)[:2], texts(corr)[:4])
    check("正常nihao无纠错噪声", all(c[3]!="correction" for c in pinyin_candidates("nihao")))
    check("正常xie无纠错噪声", all(c[3]!="correction" for c in pinyin_candidates("xie")))
    # 去重断言：多输入候选无重复
    inputs=["nihao","wo","xie","rongyaoshouji","nihaoma","zh","hon","xiexie","hao","woxiangmai","64426","65","6442662"]
    dup_ok=True
    for inp in inputs:
        fn=t9_candidates if inp.isdigit() else pinyin_candidates
        t=texts(fn(inp))
        if len(t)!=len(set(t)): dup_ok=False; print("dup",inp,t)
    check("候选无重复(13输入)", dup_ok)
    # 学习调频
    before=texts(pinyin_candidates("xie"))
    for _ in range(3): learn("xie","鞋")
    after=texts(pinyin_candidates("xie"))
    check("学习调频鞋提前", after.index("鞋")<before.index("鞋"), f"{before[:5]}->{after[:5]}")
    reset_personal()
    # ---- 7.4 候选权重 ----
    # 自定义短语 > 通用常用；置顶 > 自定义
    add_custom("nihao","您好呀")
    check("自定义短语第一", texts(pinyin_candidates("nihao"))[0]=="您好呀", texts(pinyin_candidates("nihao"))[:3])
    set_pinned(True,"nihao","你好")
    check("置顶压自定义", texts(pinyin_candidates("nihao"))[0]=="你好")
    reset_personal()
    # 长按菜单数据层：删词隐藏、再学恢复、取消置顶
    demote("xie","谢")
    check("删除该词隐藏且有兜底", "谢" not in texts(pinyin_candidates("xie")) and "xie" in texts(pinyin_candidates("xie")))
    learn("xie","谢")
    check("删词后再选恢复", "谢" in texts(pinyin_candidates("xie")))
    set_pinned(True,"xie","鞋")
    check("置顶鞋第一", texts(pinyin_candidates("xie"))[0]=="鞋")
    set_pinned(False,"xie","鞋")
    check("取消置顶回落", texts(pinyin_candidates("xie"))[0]!="鞋" or learn_bonus("xie","鞋")>200)
    reset_personal()
    # 刚选临时上浮 + 长期衰减降权
    learn("xie","鞋")
    fresh=learn_bonus("xie","鞋")
    NOW[0]+=20*60
    check("刚选上浮退场", learn_bonus("xie","鞋")<fresh-80, f"{fresh}->{learn_bonus('xie','鞋')}")
    NOW[0]+=90*86400
    check("长期不用衰减降权", learn_bonus("xie","鞋")<fresh*0.25, f"{fresh}->{learn_bonus('xie','鞋')}")
    NOW[0]-=90*86400+20*60
    reset_personal()
    # 持续加权：多次选后压过默认首选
    for _ in range(6): learn("mai","卖")
    check("高频个人词压默认", texts(pinyin_candidates("mai"))[0]=="卖", texts(pinyin_candidates("mai"))[:3])
    # 个人词 > 上下文（我想→买联想不抢高频卖）
    check("个人词优先于上下文", texts(pinyin_candidates("mai",context="我想"))[0]=="卖")
    reset_personal()
    # 上下文预判加权：我想 + mai → 买提前
    plain=texts(pinyin_candidates("mai")); ctx=texts(pinyin_candidates("mai",context="我想"))
    check("上下文联想买第一", ctx[0]=="买", f"{plain[:3]}->{ctx[:3]}")
    # 个人 bigram 优先于通用搭配
    learn_context("荣耀","手表")
    check("个人bigram优先", next_word_associations("荣耀")[0]=="手表", next_word_associations("荣耀"))
    reset_personal()
    check("通用bigram荣耀手机", next_word_associations("荣耀")[0]=="手机")
    # 整句预测补全：请问→请问多少钱在候选内
    check("整句补全请问多少钱", "请问多少钱" in texts(pinyin_candidates("qingwen")), texts(pinyin_candidates("qingwen"))[:6])
    # 模糊拼音开关：fen 模糊出风，关后不出
    check("模糊音fen出风", "风" in texts(pinyin_candidates("fen")), texts(pinyin_candidates("fen"))[:8])
    SETTINGS["fuzzy"]=False
    check("模糊关fen不出风", "风" not in texts(pinyin_candidates("fen")), texts(pinyin_candidates("fen"))[:8])
    # 纠错容错：邻键/多打不返回空
    check("纠错nihai你好靠前", "你好" in texts(pinyin_candidates("nihai"))[:3], texts(pinyin_candidates("nihai"))[:4])
    check("纠错永不空", len(pinyin_candidates("asdfgh"))>0)
    reset_personal()
    # 热词开关 + 不抢私词 + 完全离线仍可使用内置本地热词
    check("热词关大模型不在", "大模型" not in texts(pinyin_candidates("damoxing")))
    SETTINGS["hotwords"]=True
    check("热词开大模型在", "大模型" in texts(pinyin_candidates("damoxing")))
    add_custom("damoxing","我的模型")
    hot=texts(pinyin_candidates("damoxing"))
    check("热词不抢自定义", hot[0]=="我的模型" and hot.index("大模型")>0, hot[:4])
    SETTINGS["offline"]=True
    check("完全离线本地热词可用", "大模型" in texts(pinyin_candidates("damoxing")))
    reset_personal()
    # 表情联想开关
    check("表情联想nihao", "👋" in texts(pinyin_candidates("nihao")) and texts(pinyin_candidates("nihao"))[0]=="你好")
    SETTINGS["emoji"]=False
    check("表情关不出", "👋" not in texts(pinyin_candidates("nihao")))
    reset_personal()
    # 学习开关关后不加权
    SETTINGS["learning"]=False
    for _ in range(6): learn("mai","卖")
    check("学习关不调频", learn_bonus("mai","卖")==0)
    reset_personal()
    # 短输入验收（权重全默认时不回退）
    check("验收65/64426/nihao/wo/w", texts(t9_candidates("65"))[0]=="OK" and texts(t9_candidates("64426"))[0]=="你好" and texts(pinyin_candidates("nihao"))[0]=="你好" and texts(pinyin_candidates("wo"))[0]=="我" and texts(pinyin_candidates("w"))[0]=="我")
    # 静态接线：菜单/开关/密码/离线语音/版本
    view=(KB/"KeyboardView.swift").read_text(); ctrl=(KB/"KeyboardViewController.swift").read_text()
    voice=(KB/"VoiceInput.swift").read_text(); proj=(KB.parent/"project.yml").read_text()
    check("长按菜单四项", all(x in view for x in ["固定置顶","删除该词","加自定义短语","复制"]))
    check("设置开关齐全", all(x in view for x in ["本地热词","模糊拼音","个人学习","表情联想","按键反馈","完全离线"]))
    check("密码框不记录接线", "isSecureTextEntry" in ctrl and "actions.isSecure()" in view)
    check("完全离线语音端上", "request.requiresOnDeviceRecognition = true" in voice)
    check("无在线语言模型入口", "联网能力" not in view and "voiceModels" not in view and "static var onlineEnabled: Bool { false }" in eng)
    check("润色面板本地处理", "本地词典" in view and "本地规则" in view)
    versions = re.findall(r'MARKETING_VERSION:\s*"([0-9.]+)"', proj)
    builds = re.findall(r'CURRENT_PROJECT_VERSION:\s*"(\d+)"', proj)
    check("版本号三端同步", len(versions) == 5 and len(set(versions[:1] + versions[2:])) == 1 and len(builds) == 5 and len(set(builds[:1] + builds[2:])) == 1)
    check("扩展plist路径有效", "path: YangKeyboard/Info.plist" in proj and (KB/"Info.plist").exists())
    check("五笔双拼先删组字", "settings.layout != .t9,\n                  settings.layout != .english" in view)
    check("空格取消不补空格", "@State private var cancelled" in view and "if cancelled {" in view)
    check("连删手势互斥", "guard !swipedUp, !swipedDown" in view)
    # 7.6 微信式候选验收（首选表）
    acc = {
        "rongyao":"荣耀","shouji":"手机","duoshaoqian":"多少钱",
        "woxiangmai":"我想买","xiexie":"谢谢","haode":"好的",
        "zhidaole":"知道了","mingtian":"明天","jintian":"今天",
        "chifan":"吃饭","huijia":"回家","shangban":"上班",
        "youhui":"优惠","xianhuo":"现货","zhongguo":"中国",
        "dianhua":"电话","weixin":"微信","dizhi":"地址",
        "kucun":"库存","fenqi":"分期","guobu":"国补",
        "baoxiu":"保修","shouhou":"售后","zaima":"在吗",
        "meiwenti":"没问题","keyi":"可以","mashang":"马上",
        "shaodeng":"稍等","zuotian":"昨天","xianzai":"现在",
        "shenme":"什么","zenme":"怎么","weishenme":"为什么",
        "duoshao":"多少","nali":"哪里","women":"我们",
        "pengyou":"朋友","gongzuo":"工作","xiaban":"下班",
        "shuijiao":"睡觉","zhidao":"知道","xihuan":"喜欢",
        "kaixin":"开心","anquan":"安全","jiankang":"健康",
        "yiyuan":"医院","xuexiao":"学校","gongsi":"公司",
        "laoban":"老板","tianqi":"天气","xiayu":"下雨",
        "zhifubao":"支付宝","hongbao":"红包","fapiao":"发票",
        "shenfenzheng":"身份证","huoche":"火车","feiji":"飞机",
        "ditie":"地铁","chaoshi":"超市","zuijin":"最近",
        "yihou":"以后","gangcai":"刚才","suoyi":"所以",
        "yinwei":"因为","danshi":"但是","ruguo":"如果",
        "haishi":"还是","ranhou":"然后","yiding":"一定",
        "keneng":"可能","yinggai":"应该","xuyao":"需要",
        "zhunbei":"准备","kaishi":"开始","jieshu":"结束",
        "wancheng":"完成","jixu":"继续","quxiao":"取消",
        "queding":"确定","beijing":"北京","shanghai":"上海",
        "hangzhou":"杭州","chengdu":"成都","shenzhen":"深圳",
        "guangzhou":"广州","qingwen":"请问","zhekuan":"这款",
        "youmeiyou":"有没有","shibushi":"是不是",
        "kebukeyi":"可不可以","nengbuneng":"能不能",
        "yaobuyao":"要不要","maibumai":"买不买",
        "rongyaoshouji":"荣耀手机",
        "rongyaoshoujiduoshaoqian":"荣耀手机多少钱",
        "woxiangmairongyaoshouji":"我想买荣耀手机",
        "rysj":"荣耀手机","zongguo":"中国",
    }
    for inp, want in acc.items():
        got = texts(pinyin_candidates(inp))
        check(f"7.6首选{inp}={want}", bool(got) and got[0]==want,
              got[:4])
    check("7.6词表规模", sum(len(v) for v in word_dict.values())>=9000,
          sum(len(v) for v in word_dict.values()))
    # 语音修正
    check("语音同音+口头禅", voice_correct("嗯那个容耀手机多少钱")=="荣耀手机多少钱？", voice_correct("嗯那个容耀手机多少钱"))
    check("语音金额不误删额", voice_correct("金额是三千五百块钱")=="金额是3500元。", voice_correct("金额是三千五百块钱"))
    check("语音重复去重", voice_correct("我们我们明天见")=="我们明天见。")
    check("语音谢谢去重", voice_correct("谢谢谢谢")=="谢谢。")
    check("语音国补同音", voice_correct("这款过补后多少钱")=="这款国补后多少钱？")
    check("语音数字金额", voice_correct("价格是3500块")=="价格是3500元。")
    check("语音手机壳同音", voice_correct("嗯，我想买个手鸡壳")=="我想买个手机壳。")
    check("语音库存同音", voice_correct("稍等我查一下库纯")=="稍等我查一下库存。")
    check("语音口述标点", voice_correct("好的逗号收到句号")=="好的，收到。", voice_correct("好的逗号收到句号"))
    check("语音叠词保留", voice_correct("谢谢你")=="谢谢你。")
    print(f"\n{passed} passed, {len(failed)} failed")
    return 1 if failed else 0

if __name__=="__main__" and len(sys.argv)<=1:
    sys.exit(run_tests())
