# CLAUDE.md — POC n8n

## Agent expert n8n

Pour toute question ou tâche liée aux workflows n8n de ce projet, utilise l'agent `/n8n-expert` disponible dans `.claude/agents/n8n-expert.md`.

---

## Commandes de déploiement

```bash
make create FILE="Nom du workflow.json"   # Premier déploiement — crée en prod et sauvegarde l'ID
make update WF=<partiel>                  # Met à jour un seul workflow
make deploy                               # Met à jour tous les workflows
make import                               # Import dans n8n local (Docker)
make export                               # Export depuis n8n local
```

Les variables `N8N_PROD_URL` et `N8N_PROD_API_KEY` doivent être présentes dans `.env`.

---

## Règle absolue — sous-workflows

**Créer le sous-workflow en prod en premier (`make create`), récupérer son ID, l'injecter dans le parent, puis créer/mettre à jour le parent.**

Ne jamais référencer un ID qui n'existe pas encore en prod.

---

## Stack prod

- n8n 2.19.2 sur Kubernetes (RKE2 + ArgoCD)
- Chart Helm : `/home/maxime/www/cd/extranet/charts/preprod/n8n/`
