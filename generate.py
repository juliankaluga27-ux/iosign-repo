"""Generate documented AltStore Classic sources and a browser-readable distribution catalog."""
import argparse
import fnmatch
import html
import json
import os
import re
import shutil
import urllib.request
from pathlib import Path

def releases(owner,repo,fixture=None):
    if fixture is not None:
        return fixture.get(repo,[])
    req=urllib.request.Request(
        f'https://api.github.com/repos/{owner}/{repo}/releases?per_page=100',
        headers={'Accept':'application/vnd.github+json','User-Agent':'first-party-ipa-catalog'})
    token=os.environ.get('GH_TOKEN')
    if token:
        req.add_header('Authorization',f'Bearer {token}')
    with urllib.request.urlopen(req,timeout=35) as result:
        return json.load(result)

def number(version):
    return tuple(map(int,(version.split('.')+['0','0'])[:3]))

def minimum_for(variant,version):
    # minimum_before: starsze wydania z wyzszym wymaganym systemem niz obecne
    older=variant.get('minimum_before')
    return older['minimum'] if older and number(version)<number(older['version']) else variant['minimum']

def changes_of(text):
    # Z opisu wydania zostaje to, co zmienilo sie w aplikacji, bez listy plikow i adresow
    parts=[part.strip() for part in re.split(r'\n\s*\n',text or '') if part.strip()]
    wanted=[part for part in parts if part.startswith(('Nowości','Co się zmieniło','Zmiany'))]
    return '\n\n'.join(wanted or parts[:1])

def build(config,out,owner,fixture=None):
    if not re.fullmatch(r'[A-Za-z0-9-]+',owner):
        raise ValueError('Invalid account')
    base=f'https://{owner}.github.io/iosign-repo/'
    # Pola zrodla i aplikacji jak w oficjalnym repo.json KSign: KSign, ESign i Feather odrzucaja zrodla bez nich
    sources={variant:{'name':f'Projekty – {variant}','identifier':f'io.github.{owner}.ipa.{variant}',
                      'subtitle':'Aplikacje '+owner,'description':'Aplikacje z GitHub Releases, wersja '+variant+'.',
                      'iconURL':base+'assets/'+config[0]['icon'],'website':base,'tintColor':'1454a7',
                      'sourceURL':base+variant+'.json','apps':[],'news':[]} for variant in ('modern','legacy')}
    rows=[]
    for app in config:
        repo=app['repo']
        changes=releases(owner,repo,fixture)
        for variant in app['variants']:
            versions=[]
            for release in changes:
                if release['draft']:
                    continue
                tag=release['tag_name']
                match=re.match(r'^v?(\d+(?:\.\d+){0,2})(?:[-+._].*)?$',tag)
                if not match:
                    continue
                links=(f'https://github.com/{owner}/{repo}/releases/download/',)
                ipa=next((x for x in release['assets'] if fnmatch.fnmatchcase(x['name'],variant['asset']) and x.get('state','uploaded')=='uploaded' and x['browser_download_url'].startswith(links)),None)
                if not ipa:
                    continue
                row={'version':match.group(1),'date':release['published_at'],'size':ipa['size'],
                     'downloadURL':ipa['browser_download_url'],'localizedDescription':release.get('body') or release.get('name') or tag,
                     'minOSVersion':minimum_for(variant,match.group(1))}
                if 'maximum' in variant:
                    row['maxOSVersion']=variant['maximum']
                versions.append(row)
            versions.sort(key=lambda version:(number(version['version']),version['date']),reverse=True)
            unique={}
            for version in versions:
                unique.setdefault(version['version'],version)
            versions=list(unique.values())
            v=variant['variant']
            if versions:
                newest=versions[0]
                listing={'name':app['name'],'bundleIdentifier':variant['bundle'],
                         'developerName':owner,'subtitle':variant.get('subtitle',app.get('subtitle',app['name'])),
                         'localizedDescription':variant.get('description',app['description']),
                         'iconURL':base+'assets/'+app['icon'],'tintColor':'1454a7',
                         'category':app.get('category','other'),'versions':versions,
                         'appPermissions':{},
                         # plaskie pola najnowszej wersji dla ESign, KSign i starszych klientow
                         'version':newest['version'],'versionDate':newest['date'],
                         'versionDescription':newest['localizedDescription'],
                         'downloadURL':newest['downloadURL'],'size':newest['size']}
                sources[v]['apps'].append(listing)
                caption=changes_of(newest['localizedDescription'])
                sources[v]['news'].append({'title':app['name']+' '+newest['version'],
                         'identifier':f"{variant['bundle']}-{newest['version']}",'caption':caption[:400],'date':newest['date'],
                         'tintColor':'1454a7','imageURL':base+'assets/'+app['icon'],'notify':False,
                         'url':f'https://github.com/{owner}/{repo}/releases','appID':variant['bundle']})
            escape=html.escape
            minimum=variant['minimum']
            link='Brak paczki w GitHub Releases'
            if versions:
                link=' · '.join(f'<a href="{escape(x["downloadURL"],quote=True)}">{escape(x["version"])} IPA</a>' for x in versions[:8])
            history=''.join(f'<details{" open" if n==0 else ""}><summary>Co się zmieniło w {escape(x["version"])}</summary><p class="text">{escape(changes_of(x["localizedDescription"]))}</p></details>' for n,x in enumerate(versions[:5]))
            rows.append(f'<section><h2>{escape(app["name"])} · {v}</h2><p class="text">{escape(variant.get("description",app["description"]))}</p><p>iOS {minimum}+</p><p>{link}</p>{history}<a href="https://github.com/{owner}/{escape(repo,quote=True)}/releases">Historia wydań</a></section>')
    out.mkdir(parents=True,exist_ok=True)
    for variant,source in sources.items():
        source['news'].sort(key=lambda item:item['date'],reverse=True)
        (out/(variant+'.json')).write_text(json.dumps(source,ensure_ascii=False,indent=2)+'\n')
    (out/'index.html').write_text('''<!doctype html><html lang="pl"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Katalog IPA</title><style>body{font:1rem system-ui;max-width:48rem;margin:3rem auto;padding:0 1rem;color:#17233a;background:#f7f9fd}section{padding:1rem 1.4rem;margin-bottom:1rem;background:#fff;border:1px solid #dfe6f3;border-radius:12px}a{color:#1454a7}.text{white-space:pre-line}summary{cursor:pointer;font-weight:600;margin:.5rem 0}</style><h1>Katalog IPA</h1><p>Źródła w udokumentowanym formacie AltStore Classic: <a href="modern.json">Modern</a> · <a href="legacy.json">Legacy</a>. Zgodność z aplikacją iOSign oczekuje na potwierdzenie. Pakiety IPA mogą wymagać podpisania.</p>'''+''.join(rows)+'</html>')
    shutil.copytree(Path(__file__).parent/'assets',out/'assets',dirs_exist_ok=True)
    (out/'.nojekyll').touch()

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--owner',required=True)
    parser.add_argument('--out',type=Path,default=Path('_site'))
    parser.add_argument('--fixture',type=Path)
    args=parser.parse_args()
    build(json.loads(Path('apps.json').read_text()),args.out,args.owner,json.loads(args.fixture.read_text()) if args.fixture else None)
