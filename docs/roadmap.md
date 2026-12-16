# Feuille de route

Le projet avance par étapes, le soir. Chaque étape est mesurée, et ses résultats sont publiés sur la page [Résultats](resultats.md) et dans le [journal](journal/2026-12-13.md).

| Phase | Objectif | État |
| --- | --- | --- |
| 1 | Servir un modèle d'embeddings sur Kubernetes et mesurer cache et réplication | Terminée |
| 2 | Lever le nouveau goulot d'étranglement : la passerelle | Prochaine |
| 3 | Servir un LLM : batching et quantification | À venir |
| 4 | Observabilité et mise à l'échelle automatique | À venir |
| 5 | Un vrai usage : recherche dans une documentation technique | À venir |
| 6 | Préparer une mise en production | À venir |

## Phase 1 · Embeddings sur Kubernetes · Terminée

- [x] Modèle `BAAI/bge-small-en-v1.5` servi avec Text Embeddings Inference (TEI)
- [x] Cluster kind, Deployment à 2 répliques et Service NodePort
- [x] Passerelle FastAPI asynchrone avec cache Redis (clé : modèle + empreinte SHA-256 du texte normalisé)
- [x] Tests de charge Locust : sans cache, avec cache, cache aléatoire, 1 et 2 répliques
- [x] Scripts de démarrage, d'arrêt et de mesure, et génération automatique de la page Résultats

**Ce qu'elle a montré :** le cache multiplie le débit par près de 9 ; sans cache, la 2ᵉ réplique réduit surtout la latence p95 ; avec cache, le goulot d'étranglement passe de TEI à la passerelle.

## Phase 2 · La passerelle · Prochaine

- [ ] Passerelle sur plusieurs processus (`uvicorn --workers`) et nouvelle mesure
- [ ] Image Docker de la passerelle, déployée dans le cluster à côté de TEI
- [ ] Locust sur une autre machine, pour ne plus partager le processeur
- [ ] Chaque test répété 3 fois, avec la moyenne et l'écart

## Phase 3 · LLM · À venir

- [ ] Petit LLM quantifié avec llama.cpp : `--parallel 1` contre `--parallel 4`
- [ ] vLLM sur GPU (Google Colab) : débit en tokens/s selon la taille de batch
- [ ] Quantification AWQ 4 bits : débit, mémoire GPU et qualité des réponses

## Phase 4 · Observabilité et mise à l'échelle · À venir

- [ ] Métriques Prometheus de TEI et de la passerelle, taux de cache hits
- [ ] Tableau de bord Grafana : débit, latence p95, nombre de pods
- [ ] Mise à l'échelle automatique (HPA) des pods TEI sous la charge

## Phase 5 · Recherche documentaire · À venir

- [ ] Indexation d'une documentation technique publique (wiki FreeCAD)
- [ ] Route `/search` : les 3 passages les plus proches d'une question
- [ ] Réponse rédigée par le LLM à partir de ces passages (RAG)

## Phase 6 · Vers la production · À venir

- [ ] Sécurité : clé d'API, limite de débit, TLS, Redis protégé par mot de passe
- [ ] Cache optionnel : la passerelle répond même si Redis est indisponible
- [ ] CI/CD : tests, construction et publication de l'image à chaque push
