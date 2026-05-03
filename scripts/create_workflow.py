#!/usr/bin/env python3
"""
Crée un nouveau workflow en prod via POST /api/v1/workflows.
Met à jour le fichier JSON local avec l'id retourné par n8n.

Usage : python3 scripts/create_workflow.py "workflows/Mon workflow.json"

Variables d'environnement requises :
  N8N_URL      ex: https://n8n.example.com
  N8N_API_KEY  clé API n8n (Settings → n8n API → Create an API key)
"""
import json, os, sys, urllib.error, urllib.request

if len(sys.argv) < 2:
    print("Usage: python3 scripts/create_workflow.py <fichier.json>")
    sys.exit(1)

N8N_URL = os.environ["N8N_URL"].rstrip("/")
API_KEY  = os.environ["N8N_API_KEY"]
path     = sys.argv[1]

ALLOWED = ("name", "nodes", "connections", "settings", "staticData", "pinData", "tags")


def api_post(body):
    data = json.dumps(body).encode()
    req  = urllib.request.Request(
        f"{N8N_URL}/api/v1/workflows", data=data, method="POST",
        headers={"X-N8N-API-KEY": API_KEY, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"HTTP {e.code}: {e.read().decode()}") from e


wf   = json.load(open(path))
name = wf.get("name", path)

print(f"==> {name}")

payload = {k: wf[k] for k in ALLOWED if k in wf}
result  = api_post(payload)
wf_id   = result["id"]

wf["id"] = wf_id
open(path, "w").write(json.dumps(wf, indent=2, ensure_ascii=False) + "\n")

print(f"  [OK]  id: {wf_id}  (fichier local mis à jour)")
