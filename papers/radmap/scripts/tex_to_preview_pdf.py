#!/usr/bin/env python3
"""Render main_radmap_v1.tex (or any main_radmap_*.tex) to an HTML preview and a PDF via LibreOffice.
NOTE: this is a convenience preview only (no LaTeX distribution was available in the
figure/compile environment). The submission PDF must be produced with pdflatex/bibtex
from main_radmap_v0.tex (elsarticle class)."""
import re, html, subprocess, os, sys

def conv_math(t):
    reps = [(r'\\pm','±'),(r'\\times','×'),(r'\\to','→'),(r'\\tau','τ'),(r'\\rho','ρ'),(r'\\bar\\rho','ρ̄'),
            (r'\\le','≤'),(r'\\ge','≥'),(r'\\approx','≈'),(r'\\Delta','Δ'),(r'\\sum','Σ'),(r'\\infty','∞'),
            (r'\\in','∈'),(r'\\times','×'),(r'\\,',' '),(r'\\;',' '),(r'\\!',''),(r'\\cdot','·'),
            (r'\\text\{([^}]*)\}',r'\1'),(r'\\mathrm\{([^}]*)\}',r'\1'),(r'\\mathbf\{([^}]*)\}',r'\1'),
            (r'\\[a-zA-Z]+\{([^}]*)\}',r'\1'),(r'\\[a-zA-Z]+',''),(r'[{}]',''),(r'\$',''),(r'\\','')]
    for a,b in reps:
        t = re.sub(a,b,t)
    return t

def inline(t):
    t = re.sub(r'\\~\{?a\}?','ã',t); t = re.sub(r'\\~\{?o\}?','õ',t); t = re.sub(r'\\c\{?c\}?','ç',t)
    t = re.sub(r'\\c\{?C\}?','Ç',t); t = re.sub(r'\\\"\{?u\}?','ü',t); t = re.sub(r"\\'\{?u\}?",'ú',t)
    t = re.sub(r"\\'\{?e\}?",'é',t); t = re.sub(r'\\\.\{?I\}?','İ',t)
    t = t.replace('~',' ').replace('---','—').replace('--','–')
    t = re.sub(r'\\textbf\{([^}]*)\}', r'<b>\1</b>', t)
    t = re.sub(r'\\emph\{([^}]*)\}', r'<i>\1</i>', t)
    t = re.sub(r'\\texttt\{([^}]*)\}', lambda m: '<code>'+m.group(1).replace('\\_','_')+'</code>', t)
    t = t.replace('\\%','%').replace('\\_','_').replace('\\&','&amp;')
    t = re.sub(r'\$([^$]*)\$', lambda m: conv_math(m.group(1)), t)
    t = re.sub(r'\\cite\{([^}]*)\}', lambda m: '['+','.join(x for x in m.group(1).split(','))+']', t)
    t = re.sub(r'\\ref\{([^}]*)\}', r'\1', t)
    t = re.sub(r'\\label\{[^}]*\}','',t)
    return t

def table_html(block, caption):
    rows = []
    for m in re.finditer(r'\\\\\s*\n|\\bottomrule|\\midrule|\\toprule', block):
        pass
    body = re.search(r'\\begin\{tabular\}\{[^}]*\}(.*?)\\end\{tabular\}', block, re.S)
    if not body: return ''
    lines = [l.strip() for l in body.group(1).split('\\\\') if l.strip()]
    out = ['<table><caption>'+inline(caption)+'</caption>']
    for l in lines:
        l = l.replace('\\toprule','').replace('\\midrule','').replace('\\bottomrule','').strip()
        if not l: continue
        cells = [c.strip() for c in l.split('&')]
        out.append('<tr>' + ''.join('<td>'+inline(c)+'</td>' for c in cells) + '</tr>')
    out.append('</table>')
    return '\n'.join(out)

def convert(tex_path, html_path):
    s = open(tex_path, encoding='utf-8').read()
    s = s.split('\\begin{document}')[1].split('\\end{document}')[0]
    s = s.split('\\end{frontmatter}')[1] if '\\end{frontmatter}' in s else s
    title = re.search(r'\\title\{([^}]*)\}', open(tex_path).read()).group(1)
    abstract = re.search(r'\\begin\{abstract\}(.*?)\\end\{abstract\}', open(tex_path).read(), re.S).group(1)
    parts = [f'<h1>{inline(title)}</h1><p class="authors">Heictor A. O. Costa, Fernando J. Von Zuben — FEEC, UNICAMP</p>',
             '<h2>Abstract</h2><p class="abstract">'+inline(abstract)+'</p>',
             '<p class="note">Rendered preview generated from main_radmap_v1.tex with a script (LaTeX was not available in the figure/compile environment). Compile the .tex with pdflatex for the submission PDF.</p>']
    bib = []
    envs = {}
    def stash(kind, content):
        k = f"@@ENV{len(envs)}@@"
        envs[k] = (kind, content)
        return k
    s = re.sub(r'\\begin\{table\}.*?\\end\{table\}', lambda m: stash('T', m.group(0)), s, flags=re.S)
    s = re.sub(r'\\begin\{figure\}.*?\\end\{figure\}', lambda m: stash('F', m.group(0)), s, flags=re.S)
    s = re.sub(r'\\begin\{verbatim\}(.*?)\\end\{verbatim\}', lambda m: stash('V', m.group(1)), s, flags=re.S)
    def stashbib(m):
        bib.append(m.group(1)); return '@@BIB@@'
    s = re.sub(r'\\begin\{thebibliography\}\{[^}]*\}(.*?)\\end\{thebibliography\}', stashbib, s, flags=re.S)
    blocks = re.split(r'\n\s*\n', s)
    for b in blocks:
        b = b.strip()
        if not b: continue
        if b in envs:
            tag, content = envs[b]
            if tag == 'T':
                cap = re.search(r'\\caption\{(.*)\}', content, re.S)
                parts.append(table_html(content, cap.group(1) if cap else ''))
            elif tag == 'F':
                g = re.search(r'\\includegraphics(?:\[[^\]]*\])?\{([^}]*)\}', content)
                cap = re.search(r'\\caption\{(.*)\}', content, re.S)
                if g:
                    parts.append('<figure><img src="figures/'+g.group(1)+'" style="width:100%"><figcaption>'+inline(cap.group(1) if cap else '')+'</figcaption></figure>')
            else:
                parts.append('<pre>'+html.escape(content)+'</pre>')
            continue
        if b.startswith('@@BIB@@'):
            continue
        if b.startswith('\\section*{'):
            parts.append('<h2>'+inline(re.search(r'\\section\*\{(.*)\}', b, re.S).group(1))+'</h2>')
        elif b.startswith('\\section{'):
            parts.append('<h2>'+inline(re.search(r'\\section\{(.*)\}', b, re.S).group(1))+'</h2>')
        elif b.startswith('\\subsection{'):
            parts.append('<h3>'+inline(re.search(r'\\subsection\{(.*)\}', b, re.S).group(1))+'</h3>')
        elif b.startswith('\\paragraph{'):
            m = re.match(r'\\paragraph\{(.*?)\}\s*(.*)', b, re.S)
            parts.append('<p><b>'+inline(m.group(1))+'.</b> '+inline(m.group(2))+'</p>')
        else:
            parts.append('<p>'+inline(b)+'</p>')
    if bib:
        parts.append('<h2>References</h2><ol>')
        for item in re.split(r'\\bibitem\{[^}]*\}', bib[0]):
            item = item.strip()
            if item:
                parts.append('<li>'+inline(item)+'</li>')
        parts.append('</ol>')
    css = """<style>body{font-family:'Liberation Serif',Georgia,serif;font-size:11pt;line-height:1.35;margin:2cm}
h1{font-size:18pt}h2{font-size:13pt;margin-top:16pt}h3{font-size:12pt}code{font-family:'Liberation Mono',monospace;font-size:9.5pt}
table{border-collapse:collapse;width:100%;margin:8pt 0;font-size:8.5pt}td{border-top:0.5pt solid #999;padding:2pt 4pt}
caption{font-size:8.5pt;text-align:left;margin-bottom:3pt}figure{margin:10pt 0}figcaption{font-size:9pt}
.abstract{font-size:10.5pt}.note{font-size:9pt;color:#555}.authors{font-size:11pt}pre{font-size:9pt;background:#f4f4f4;padding:6pt}</style>"""
    open(html_path,'w',encoding='utf-8').write('<html><head><meta charset="utf-8">'+css+'</head><body>'+'\n'.join(parts)+'</body></html>')

if __name__ == '__main__':
    tex = sys.argv[1]; outdir = sys.argv[2]
    base = os.path.splitext(os.path.basename(tex))[0]
    htmlp = os.path.join(outdir, base + '_preview.html')
    convert(tex, htmlp)
    subprocess.run(['soffice','--headless','--convert-to','pdf','--outdir',outdir,htmlp], check=True)
    print('wrote', htmlp)
