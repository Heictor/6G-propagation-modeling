import os, time
ROOT = os.path.join(r"C:\Users\Heictor\.notion-job-runner\work", "uavcost")
for d, _, fs in os.walk(ROOT):
    for f in sorted(fs):
        if f.lower().endswith('.png'):
            p = os.path.join(d, f)
            st = os.stat(p)
            print("%s | %d bytes | %s" % (p, st.st_size, time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(st.st_mtime))))
