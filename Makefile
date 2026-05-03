.DEFAULT_GOAL := help
COMPOSE := docker compose
ENV_FILE := .env

##@ Setup

.PHONY: init
init: ## Initialise l'environnement (copie .env.example → .env)
	@if [ ! -f $(ENV_FILE) ]; then \
		cp .env.example $(ENV_FILE); \
		echo "[OK] .env créé — pense à personnaliser N8N_ENCRYPTION_KEY"; \
	else \
		echo "[SKIP] .env existe déjà"; \
	fi
	@$(MAKE) key

.PHONY: key
key: ## Génère et injecte une clé d'encryption aléatoire dans .env
	@if grep -q "changeme_generate_a_random_key" $(ENV_FILE) 2>/dev/null; then \
		KEY=$$(openssl rand -hex 32); \
		sed -i "s/changeme_generate_a_random_key/$$KEY/" $(ENV_FILE); \
		echo "[OK] N8N_ENCRYPTION_KEY générée et injectée dans .env"; \
	else \
		echo "[SKIP] N8N_ENCRYPTION_KEY déjà définie"; \
	fi

##@ Cycle de vie

.PHONY: up
up: ## Démarre n8n en arrière-plan
	$(COMPOSE) up -d
	@echo ""
	@echo "  n8n est disponible sur : http://localhost:$$(grep N8N_PORT $(ENV_FILE) 2>/dev/null | cut -d= -f2 || echo 5678)"
	@echo "  Logs : make logs"

.PHONY: down
down: ## Arrête les conteneurs (conserve les données)
	$(COMPOSE) down

.PHONY: restart
restart: ## Redémarre n8n
	$(COMPOSE) restart n8n

.PHONY: reset
reset: ## Arrête ET supprime les volumes (perte de données !)
	@echo "ATTENTION : cette commande supprime toutes les données n8n."
	@read -p "Confirmer ? [y/N] " CONFIRM && [ "$$CONFIRM" = "y" ] || exit 1
	$(COMPOSE) down -v

##@ Workflows

.PHONY: import
import: ## Importe tous les workflows depuis ./workflows/ vers l'instance locale
	@API_KEY=$$(grep '^N8N_API_KEY=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	PORT=$$(grep '^N8N_PORT=' $(ENV_FILE) 2>/dev/null | cut -d= -f2 || echo 5678); \
	N8N_URL="http://localhost:$${PORT}"; \
	FILTER="Permissions.*too wide|To automatically enforce|N8N_ENFORCE_SETTINGS|Error tracking disabled|Could not find workflow|Could not remove webhooks"; \
	if [ -z "$$API_KEY" ]; then \
		echo "[ERREUR] N8N_API_KEY manquante dans $(ENV_FILE)"; \
		echo "         Settings > n8n API > Create API key, puis ajoute N8N_API_KEY=<valeur> dans .env"; \
		exit 1; \
	fi; \
	echo "==> Nettoyage..."; \
	ids=$$(curl -sf -H "X-N8N-API-KEY: $$API_KEY" "$${N8N_URL}/api/v1/workflows?limit=250" | python3 -c "import sys,json,glob;names={json.load(open(f))['name'] for f in glob.glob('workflows/*.json')};d=json.load(sys.stdin);print(' '.join(w['id'] for w in d.get('data',[]) if w['name'] in names))"); \
	count=0; \
	for id in $$ids; do \
		curl -sf -X PATCH -H "X-N8N-API-KEY: $$API_KEY" -H "Content-Type: application/json" \
			-d '{"active":false}' "$${N8N_URL}/api/v1/workflows/$$id" > /dev/null 2>&1 || true; \
		curl -sf -X DELETE -H "X-N8N-API-KEY: $$API_KEY" "$${N8N_URL}/api/v1/workflows/$$id" > /dev/null \
			&& count=$$((count+1)); \
	done; \
	echo "  $$count workflow(s) supprimé(s)"; \
	for wf in workflows/*.json; do \
		printf "\n==> $$(python3 -c "import json; print(json.load(open('$$wf'))['name'])")\n"; \
		docker exec n8n n8n import:workflow --input="/workflows/$$(basename "$$wf")" 2>&1 | grep -Ev "$$FILTER" || true; \
	done
	@echo ""
	@echo "  Tous les workflows importés."

.PHONY: purge-workflows
purge-workflows: ## Supprime dans n8n tous les workflows correspondant aux fichiers de ./workflows/
	@API_KEY=$$(grep '^N8N_API_KEY=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	PORT=$$(grep '^N8N_PORT=' $(ENV_FILE) 2>/dev/null | cut -d= -f2 || echo 5678); \
	N8N_URL="http://localhost:$${PORT}"; \
	if [ -z "$$API_KEY" ]; then echo "[ERREUR] N8N_API_KEY manquante dans $(ENV_FILE)"; exit 1; fi; \
	echo "Récupération des workflows n8n..."; \
	ids=$$(curl -sf -H "X-N8N-API-KEY: $$API_KEY" "$${N8N_URL}/api/v1/workflows?limit=250" | python3 -c "import sys,json,glob;names={json.load(open(f))['name'] for f in glob.glob('workflows/*.json')};d=json.load(sys.stdin);print(' '.join(w['id'] for w in d.get('data',[]) if w['name'] in names))"); \
	if [ -z "$$ids" ]; then echo "  Aucun workflow trouvé (vérifier avec make api-test)."; exit 0; fi; \
	count=0; \
	for id in $$ids; do \
		curl -sf -X PATCH -H "X-N8N-API-KEY: $$API_KEY" -H "Content-Type: application/json" \
			-d '{"active":false}' "$${N8N_URL}/api/v1/workflows/$$id" > /dev/null 2>&1 || true; \
		curl -sf -X DELETE -H "X-N8N-API-KEY: $$API_KEY" "$${N8N_URL}/api/v1/workflows/$$id" > /dev/null \
			&& count=$$((count+1)) && echo "  supprimé: $$id"; \
	done; \
	echo "  Total: $$count workflow(s) supprimé(s)"

.PHONY: api-test
api-test: ## Teste l'API n8n et liste les workflows présents
	@API_KEY=$$(grep '^N8N_API_KEY=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	PORT=$$(grep '^N8N_PORT=' $(ENV_FILE) 2>/dev/null | cut -d= -f2 || echo 5678); \
	if [ -z "$$API_KEY" ]; then echo "[ERREUR] N8N_API_KEY manquante dans $(ENV_FILE)"; exit 1; fi; \
	echo "=== Workflows dans n8n ==="; \
	curl -s -H "X-N8N-API-KEY: $$API_KEY" "http://localhost:$${PORT}/api/v1/workflows?limit=250" \
		| python3 -c "\
import sys, json; \
d = json.load(sys.stdin); \
wfs = d.get('data', []); \
[print(f'  {w[\"id\"]} | {\"actif\" if w[\"active\"] else \"inactif\"} | {w[\"name\"]}') for w in wfs]; \
print(f'  --- Total: {len(wfs)} workflow(s)')"

.PHONY: export
export: ## Exporte tous les workflows vers ./workflows/ (un fichier par workflow)
	@mkdir -p workflows
	@docker exec n8n n8n export:workflow --all --output=/workflows/.export_tmp.json --pretty 2>&1 \
		| grep -Ev "Error tracking disabled" || true
	@python3 -c "\
import json, os; \
raw = open('workflows/.export_tmp.json').read(); \
data = json.loads(raw); \
wfs = data if isinstance(data, list) else [data]; \
[open(f'workflows/{w[\"name\"]}.json', 'w').write(json.dumps(w, indent=2, ensure_ascii=False)+'\n') for w in wfs]; \
os.remove('workflows/.export_tmp.json'); \
print(f'  {len(wfs)} workflow(s) exporté(s) dans ./workflows/')"

.PHONY: workflow-list
workflow-list: ## Liste les workflows présents dans ./workflows/
	@echo "=== Workflows disponibles ==="
	@for f in workflows/*.json; do \
		echo "  $$f : $$(python3 -c "import json,sys; d=json.load(open('$$f')); print(d.get('name','?'))" 2>/dev/null)"; \
	done

##@ Tunnel

.PHONY: tunnel
tunnel: ## Expose n8n sur internet via localhost.run (tunnel SSH persistant)
	ssh -o ServerAliveInterval=30 -o ServerAliveCountMax=6 \
		-R 80:localhost:$$(grep '^N8N_PORT=' $(ENV_FILE) 2>/dev/null | cut -d= -f2 || echo 5678) \
		nokey@localhost.run

##@ Observabilité

.PHONY: logs
logs: ## Affiche les logs en continu
	$(COMPOSE) logs -f n8n

.PHONY: status
status: ## Statut des conteneurs
	$(COMPOSE) ps

##@ Ollama

.PHONY: ollama-check
ollama-check: ## Vérifie qu'Ollama répond et liste les modèles disponibles
	@echo "=== Service Ollama ==="
	@curl -s http://localhost:11434/api/tags | python3 -m json.tool 2>/dev/null || \
		curl -s http://localhost:11434/api/tags || \
		echo "[ERREUR] Ollama ne répond pas sur le port 11434"

.PHONY: ollama-pull
ollama-pull: ## Télécharge llama3.2 si absent
	ollama pull llama3.2

.PHONY: ollama-test
ollama-test: ## Envoie un prompt de test à llama3.2 via l'API REST
	@curl -s http://localhost:11434/api/generate \
		-H "Content-Type: application/json" \
		-d '{"model":"llama3.2","prompt":"Réponds en une phrase : qui es-tu ?","stream":false}' \
		| python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('response','(pas de réponse)'))"

##@ Synchronisation production

.PHONY: export-prod
export-prod: ## Exporte les workflows depuis l'instance n8n de production vers ./workflows/
	@N8N_URL=$$(grep '^N8N_PROD_URL=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	N8N_API_KEY=$$(grep '^N8N_PROD_API_KEY=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	if [ -z "$$N8N_URL" ] || [ -z "$$N8N_API_KEY" ]; then \
		echo "[ERREUR] N8N_PROD_URL ou N8N_PROD_API_KEY manquant dans $(ENV_FILE)"; exit 1; \
	fi; \
	python3 -c "\
import json, urllib.request; \
headers = {'X-N8N-API-KEY': '$$N8N_API_KEY'}; \
def get(path): \
    req = urllib.request.Request('$$N8N_URL/api/v1' + path, headers=headers); \
    return json.loads(urllib.request.urlopen(req).read()); \
wfs = get('/workflows?limit=250').get('data', []); \
print(f'  {len(wfs)} workflow(s) trouvé(s)'); \
[open(f'workflows/{w[\"name\"]}.json', 'w').write(json.dumps(get(f'/workflows/{w[\"id\"]}'), indent=2, ensure_ascii=False) + '\n') or print(f'  exporté : {w[\"name\"]}.json') for w in wfs]; \
print('  Terminé.')"

##@ Déploiement production

.PHONY: deploy
deploy: ## Déploie tous les workflows vers la prod (PUT — workflows existants uniquement)
	@N8N_URL=$$(grep '^N8N_PROD_URL=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	N8N_API_KEY=$$(grep '^N8N_PROD_API_KEY=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	if [ -z "$$N8N_URL" ]; then \
		echo "[ERREUR] N8N_PROD_URL manquante dans $(ENV_FILE)"; \
		echo "         Ajoute : N8N_PROD_URL=https://ton-instance-n8n.com"; \
		exit 1; \
	fi; \
	if [ -z "$$N8N_API_KEY" ]; then \
		echo "[ERREUR] N8N_PROD_API_KEY manquante dans $(ENV_FILE)"; \
		echo "         n8n UI → Settings → n8n API → Create an API key"; \
		exit 1; \
	fi; \
	N8N_URL="$$N8N_URL" N8N_API_KEY="$$N8N_API_KEY" python3 scripts/deploy_workflows.py

.PHONY: update
update: ## Déploie un seul workflow (WF=nom_partiel, ex: WF=pipeline ou WF="Gitlab Mr")
	@[ -n "$(WF)" ] || { echo "[ERREUR] WF=<nom_partiel> requis  ex: make update WF=pipeline"; exit 1; }
	@N8N_URL=$$(grep '^N8N_PROD_URL=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	N8N_API_KEY=$$(grep '^N8N_PROD_API_KEY=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	if [ -z "$$N8N_URL" ] || [ -z "$$N8N_API_KEY" ]; then \
		echo "[ERREUR] N8N_PROD_URL ou N8N_PROD_API_KEY manquant dans $(ENV_FILE)"; exit 1; \
	fi; \
	N8N_URL="$$N8N_URL" N8N_API_KEY="$$N8N_API_KEY" python3 scripts/deploy_workflows.py "$(WF)"

.PHONY: create
create: ## Crée un nouveau workflow en prod et sauvegarde l'ID dans le JSON local (FILE=nom.json)
	@[ -n "$(FILE)" ] || { echo "[ERREUR] FILE=<nom.json> requis  ex: make create FILE=\"Test Deploy.json\""; exit 1; }
	@N8N_URL=$$(grep '^N8N_PROD_URL=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	N8N_API_KEY=$$(grep '^N8N_PROD_API_KEY=' $(ENV_FILE) 2>/dev/null | cut -d= -f2); \
	if [ -z "$$N8N_URL" ] || [ -z "$$N8N_API_KEY" ]; then \
		echo "[ERREUR] N8N_PROD_URL ou N8N_PROD_API_KEY manquant dans $(ENV_FILE)"; exit 1; \
	fi; \
	N8N_URL="$$N8N_URL" N8N_API_KEY="$$N8N_API_KEY" python3 scripts/create_workflow.py "workflows/$(FILE)"

##@ Aide

.PHONY: help
help: ## Affiche cette aide
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage: make \033[36m<cible>\033[0m\n"} \
		/^[a-zA-Z_-]+:.*?##/ { printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2 } \
		/^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) }' $(MAKEFILE_LIST)
