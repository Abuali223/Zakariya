#!/usr/bin/env python3
# =====================================================================
# server-1215-compose.py — server-1215.sh yordamchisi (audit 2026-12-15, A10-F2): Supabase GoTrue xizmatiga
#   GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For ni docker-compose.override.yml orqali qo'shish.
#
#   insert --file <override> --service <auth> --out <yangi>
#         Mavjud override'ga MATN darajasida bitta qator qo'shadi (izohlar va tartib o'zgarmaydi): «services: → <xizmat>: →
#         environment:» (map yoki ro'yxat ko'rinishi); bo'limlar bo'lmasa — qo'shiladi.
#         Chiqish kodi: 0 — yozildi; 3 — kalit faylda allaqachon bor (yozilmadi); 4 — tuzilma tanilmadi (qo'lda).
#   verify --c0 <asos.json> --c1 <joriy.json> --c2 <yangi.json> --service <auth>
#         «docker compose config --format json» natijalarini solishtiradi (c0 — faqat docker-compose.yml, konteyner shu bilan
#         yaratilgan; c1 — + joriy override; c2 — + yangi override):
#           * joriy override xizmatni sarlavhadan boshqa jihatdan o'zgartirmaydi (aks holda qayta yaratish kutilmagan
#             o'zgarishlarni ham qo'llardi);
#           * yangi natija joriydan FAQAT bitta kalit bilan farq qiladi: services.<xizmat>.environment.GOTRUE_RATE_LIMIT_HEADER =
#             X-Forwarded-For; boshqa xizmatlar va bo'limlar o'zgarmagan.
#         Chiqish kodi: 0 — to'g'ri (PENDING=… — override o'zgartiradigan, hali qo'llanmagan boshqa xizmatlar); 5 — farq bor
#         (faqat kalit NOMLARI chiqariladi — qiymatlar maxfiy bo'lishi mumkin).
# =====================================================================
import argparse, json, re, shlex, sys

KEY = 'GOTRUE_RATE_LIMIT_HEADER'
VAL = 'X-Forwarded-For'


def indent(line):
    return line[:len(line) - len(line.lstrip(' '))]


def meaningful(line):
    s = line.strip()
    return bool(s) and not s.startswith('#')


def block_end(lines, start, end, ind_len):
    """start dan keyin indent'i ind_len dan katta bo'lmagan birinchi ma'noli satr (yoki end)."""
    for i in range(start + 1, end):
        if meaningful(lines[i]) and len(indent(lines[i])) <= ind_len:
            return i
    return end


def cmd_insert(a):
    text = open(a.file, encoding='utf-8').read()
    if '\t' in ''.join(l[:len(l) - len(l.lstrip())] for l in text.split('\n')):
        print('tab bilan surilgan satrlar')
        return 4
    lines = text.split('\n')
    svc = a.service
    unit = '  '
    si = next((i for i, l in enumerate(lines) if re.match(r'^services:\s*(#.*)?$', l)), None)
    if si is None:
        if any(re.match(r'^services\s*:', l) for l in lines):
            print("«services:» bir satrda (inline) — tanilmadi")
            return 4
        body = lines[:]
        while body and not body[-1].strip():
            body.pop()
        body += ['services:', unit + svc + ':', unit * 2 + 'environment:', unit * 3 + KEY + ': ' + VAL, '']
        open(a.out, 'w', encoding='utf-8').write('\n'.join(body))
        return 0
    end = block_end(lines, si, len(lines), 0)
    first = next((l for l in lines[si + 1:end] if meaningful(l)), None)
    ind1 = indent(first) if first else unit
    if not ind1:
        print("«services:» ichi tanilmadi")
        return 4
    key_re = re.compile(r'^' + re.escape(ind1) + r'(["\']?)' + re.escape(svc) + r'\1\s*:\s*(.*)$')
    ki = None
    for i in range(si + 1, end):
        m = key_re.match(lines[i])
        if m and len(indent(lines[i])) == len(ind1):
            if m.group(2).strip() and not m.group(2).strip().startswith('#'):
                print("«%s:» qiymati bir satrda (inline) — tanilmadi" % svc)
                return 4
            ki = i
            break
    if ki is None:
        lines[si + 1:si + 1] = [ind1 + svc + ':', ind1 * 2 + 'environment:', ind1 * 3 + KEY + ': ' + VAL]
        open(a.out, 'w', encoding='utf-8').write('\n'.join(lines))
        return 0
    send = block_end(lines, ki, end, len(ind1))
    sfirst = next((l for l in lines[ki + 1:send] if meaningful(l)), None)
    ind2 = indent(sfirst) if sfirst else ind1 * 2
    if len(ind2) <= len(ind1):
        print("«%s:» ichi tanilmadi" % svc)
        return 4
    step = ind2[len(ind1):]
    ei = None
    for i in range(ki + 1, send):
        m = re.match(r'^' + re.escape(ind2) + r'environment\s*:\s*(.*)$', lines[i])
        if m and len(indent(lines[i])) == len(ind2):
            rest = m.group(1).strip()
            if rest and not rest.startswith('#'):
                print("«environment:» qiymati bir satrda (inline / anchor) — tanilmadi")
                return 4
            ei = i
            break
    if ei is None:
        lines[ki + 1:ki + 1] = [ind2 + 'environment:', ind2 + step + KEY + ': ' + VAL]
        open(a.out, 'w', encoding='utf-8').write('\n'.join(lines))
        return 0
    # bolalar: indent'i ind2 dan katta satrlar yoki ind2 bilan bir xil «- …» (YAML ro'yxati kalit bilan bir xil surilishi mumkin)
    eend = send
    for i in range(ei + 1, send):
        if not meaningful(lines[i]):
            continue
        n = len(indent(lines[i]))
        if n < len(ind2) or (n == len(ind2) and not lines[i].lstrip().startswith('-')):
            eend = i
            break
    children = [l for l in lines[ei + 1:eend] if meaningful(l)]
    ind3 = indent(children[0]) if children else ind2 + step
    is_list = bool(children) and children[0].lstrip().startswith('-')
    if len(ind3) < len(ind2) or (len(ind3) == len(ind2) and not is_list):
        print("«environment:» ichi tanilmadi")
        return 4
    for c in children:
        body = c.strip()
        if is_list:
            if re.match(r'^-\s*["\']?' + KEY + r'(=|["\']?\s*$)', body):
                return 3
        elif re.match(r'^["\']?' + KEY + r'["\']?\s*:', body):
            return 3
    lines[ei + 1:ei + 1] = [ind3 + ('- ' + KEY + '=' + VAL if is_list else KEY + ': ' + VAL)]
    open(a.out, 'w', encoding='utf-8').write('\n'.join(lines))
    return 0


def norm_env(svc):
    """environment — har doim lug'at (compose JSON'da map; ehtiyot uchun ro'yxat ham)."""
    e = svc.get('environment')
    if isinstance(e, list):
        d = {}
        for x in e:
            k, _, v = str(x).partition('=')
            d[k] = v
        return d
    return dict(e or {})


def diff_keys(a, b, prefix=''):
    """Ikki lug'at orasidagi farqli kalitlar NOMLARI (qiymatlar chiqarilmaydi)."""
    out = []
    for k in sorted(set(a) | set(b)):
        if a.get(k) != b.get(k):
            out.append(prefix + str(k))
    return out


def cmd_verify(a):
    c0, c1, c2 = (json.load(open(x, encoding='utf-8')) for x in (a.c0, a.c1, a.c2))
    S = a.service
    sv = [((c.get('services') or {}).get(S)) for c in (c0, c1, c2)]
    if any(x is None for x in sv):
        print("«%s» xizmati compose natijasida topilmadi" % S)
        return 5
    s0, s1, s2 = (json.loads(json.dumps(x)) for x in sv)
    e0, e1, e2 = norm_env(s0), norm_env(s1), norm_env(s2)
    for s in (s0, s1, s2):
        s.pop('environment', None)
    # 1) joriy override xizmatni (sarlavhadan tashqari) o'zgartirmaydi
    e1x = {k: v for k, v in e1.items() if k != KEY}
    e0x = {k: v for k, v in e0.items() if k != KEY}
    bad = diff_keys(s0, s1) + diff_keys(e0x, e1x, 'environment.')
    if bad:
        print("mavjud override «%s» ni boshqa jihatdan ham o'zgartiradi: %s" % (S, ', '.join(bad)))
        return 5
    # 2) yangi = joriy + aynan bitta kalit
    want = dict(e1)
    want[KEY] = VAL
    bad = diff_keys(s1, s2) + diff_keys(want, e2, 'environment.')
    if bad:
        print("yangi override kutilganidan farq qiladi: %s" % ', '.join(bad))
        return 5
    # 3) boshqa xizmatlar va bo'limlar o'zgarmagan
    def rest(c):
        d = dict(c)
        d['services'] = {k: v for k, v in (c.get('services') or {}).items() if k != S}
        return d
    r1, r2 = rest(c1), rest(c2)
    bad = diff_keys(r1, r2)
    if bad:
        print("boshqa bo'limlar o'zgaradi: %s" % ', '.join(bad + diff_keys(r1.get('services', {}), r2.get('services', {}), 'services.')))
        return 5
    sv0, sv1 = c0.get('services') or {}, c1.get('services') or {}
    pending = [k for k in sorted(set(sv0) | set(sv1)) if k != S and sv0.get(k) != sv1.get(k)]
    print('PENDING=%s' % shlex.quote(' '.join(pending)))
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest='cmd', required=True)
    i = sub.add_parser('insert')
    i.add_argument('--file', required=True)
    i.add_argument('--service', required=True)
    i.add_argument('--out', required=True)
    v = sub.add_parser('verify')
    for k in ('--c0', '--c1', '--c2', '--service'):
        v.add_argument(k, required=True)
    a = ap.parse_args()
    return cmd_insert(a) if a.cmd == 'insert' else cmd_verify(a)


if __name__ == '__main__':
    sys.exit(main())
