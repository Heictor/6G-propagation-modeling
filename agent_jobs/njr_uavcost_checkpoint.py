import os, glob, csv, datetime
root = r'C:\Users\Heictor\.notion-job-runner\work\uavcost'
p = os.path.join(root, 'uavcost_plans3.csv')
print('checkpoint exists:', os.path.isfile(p))
if os.path.isfile(p):
    print('checkpoint modified:', datetime.datetime.fromtimestamp(os.path.getmtime(p)).isoformat())
    with open(p, newline='', encoding='utf-8-sig') as f:
        rows = list(csv.DictReader(f))
    print('checkpoint rows:', len(rows))
    print('successful rows:', sum(r.get('ok','').lower() == 'true' for r in rows))
    print('last row:', {k: rows[-1].get(k) for k in ('case','pair','ok','b_ratio','inc','saving')} if rows else None)
plans = glob.glob(os.path.join(root, 'plans', '*.npy'))
print('saved plan files:', len(plans))
print('note: files may predate this run; timestamps must be checked')
