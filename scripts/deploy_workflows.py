#!/usr/bin/env python3
"""
Met à jour les workflows n8n existants via l'API REST (PUT).

Les workflows absents de la prod sont ignorés — créez-les d'abord depuis
l'UI n8n (qui leur attribue un ID), exportez le JSON, puis relancez.

Variables d'environnement requises :
  N8N_URL      ex: https://n8n.example.com
  N8N_API_KEY  clé API n8n (Settings → n8n API → Create an API key)
"""
import glob, json, os, sys, urllib.error, urllib.request

N8N_URL = os.environ["N8N_URL"].rstrip("/")
API_KEY  = os.environ["N8N_API_KEY"]

ALLOWED = ("name", "nodes", "connections", "settings", "staticData", "pinData")


def api(method, path, body=None):
    data = json.dumps(body).encode() if body else None
    req  = urllib.request.Request(
        f"{N8N_URL}/api/v1{path}", data=data, method=method,
        headers={"X-N8N-API-KEY": API_KEY, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise RuntimeError(f"HTTP {e.code} {method} {path}: {e.read().decode()}") from e


filter_arg = sys.argv[1].lower() if len(sys.argv) > 1 else None

files = sorted(glob.glob("workflows/*.json"))
if filter_arg:
    files = [f for f in files if filter_arg in f.lower()]
    if not files:
        print(f"[ERREUR] Aucun fichier dans workflows/ ne correspond à '{sys.argv[1]}'")
        sys.exit(1)

missing = []

for path in files:
    wf   = json.load(open(path))
    wfid = wf.get("id", "")
    name = wf.get("name", path)

    if not wfid:
        print(f"[SKIP] {path} — pas de champ id")
        continue

    print(f"\n==> {name}  ({wfid})")

    existing = api("GET", f"/workflows/{wfid}")
    if not existing:
        print(f"  [ABSENT] créer depuis l'UI n8n, exporter le JSON, puis relancer")
        missing.append(name)
        continue

    payload = {k: wf[k] for k in ALLOWED if k in wf}
    if "settings" in payload:
        payload["settings"] = {k: v for k, v in payload["settings"].items()
                                if k != "binaryMode"}
    api("PUT", f"/workflows/{wfid}", payload)
    print(f"  [OK]  {'actif' if existing.get('active') else 'inactif'}")

print()
if missing:
    print(f"[ABSENT] {len(missing)} workflow(s) manquant(s) en prod : {', '.join(missing)}")
    sys.exit(1)

print("Déploiement terminé.")
