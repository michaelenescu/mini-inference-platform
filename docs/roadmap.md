# Feuille de route

Le projet avance par étapes, le soir. Chaque étape est mesurée, et ses résultats sont publiés sur la page [Résultats](resultats.md) et dans le [journal](journal/2026-12-13.md).

| Phase | Objectif | État |
| --- | --- | --- |
| 1 | Servir un modèle d'embeddings sur Kubernetes et mesurer cache et réplication | Terminée |
| 2 | Trouver et lever le goulot d'étranglement, fiabiliser les mesures | En cours |
| 3 | Observabilité, comptage des tokens et mise à l'échelle automatique | À venir |
| 4 | Servir un LLM de 7 milliards de paramètres avec vLLM | À venir |
| 5 | Réduire le coût en tokens, une technique à la fois | À venir |
| 6 | Un vrai usage : recherche dans une documentation technique (RAG) | À venir |
| 7 | Préparer une mise en production | À venir |

## Phase 1 · Embeddings sur Kubernetes · Terminée

- [x] Modèle `BAAI/bge-small-en-v1.5` servi avec Text Embeddings Inference (TEI)
- [x] Cluster kind, Deployment à plusieurs répliques et Service NodePort
- [x] Passerelle FastAPI asynchrone avec cache Redis (clé : modèle + empreinte SHA-256 du texte normalisé)
- [x] Tests de charge Locust : sans cache, avec cache, cache aléatoire, de 1 à 4 répliques
- [x] Scripts de démarrage, d'arrêt et de mesure, et génération automatique de la page Résultats

**Ce qu'elle a montré :** le cache multiplie le débit par près de 8 (42 → 342 req/s) et ramène la latence p95 de 2,9 s à 130 ms. En revanche, passer de 1 à 4 répliques TEI n'augmente pas le débit : la limite se trouve en amont de TEI.

## Phase 2 · Le goulot d'étranglement et des mesures fiables · En cours

- [x] Limite d'un cœur CPU par pod TEI, série de 1 à 4 répliques
- [ ] Mesurer la CPU du nœud pendant les tests (`docker stats`) et vérifier que chaque pod reçoit des requêtes
- [ ] Test de charge directement sur TEI, sans la passerelle : le débit suit-il le nombre de répliques ?
- [ ] Passerelle sur plusieurs processus (`uvicorn --workers`), image Docker déployée dans le cluster
- [ ] Locust sur une autre machine, pour ne plus partager le processeur
- [ ] Chaque test répété 3 fois, avec la moyenne et l'écart

## Phase 3 · Observabilité et tokens · À venir

- [ ] Nombre de tokens par requête compté par la passerelle, tokens économisés par le cache
- [ ] Métriques Prometheus de TEI et de la passerelle, taux de cache hits
- [ ] Tableau de bord Grafana : débit, tokens/s, latence p95, nombre de pods
- [ ] Mise à l'échelle automatique (HPA) des pods sous la charge

## Phase 4 · LLM de 7 milliards de paramètres · À venir

- [ ] Petit LLM avec llama.cpp en local : `--parallel 1` contre `--parallel 4`
- [ ] Qwen2.5-7B-Instruct servi avec vLLM sur GPU (Colab, Kaggle ou GPU loué à l'heure)
- [ ] Mesures de référence : tokens/s, temps jusqu'au premier token, latence p95
- [ ] Coût par million de tokens : prix de la machine par heure ÷ tokens produits par heure

## Phase 5 · Réduire le coût en tokens · À venir

Chaque technique est mesurée avant et après, avec le même test de charge.

- [ ] Quantification 4 bits (AWQ) : débit, mémoire GPU et qualité des réponses
- [ ] Prefix caching de vLLM : un prompt système commun calculé une seule fois
- [ ] Continuous batching : débit selon le nombre d'utilisateurs simultanés
- [ ] Cache sémantique : réutiliser une réponse si la question est assez proche d'une question déjà posée (avec le modèle d'embeddings de la phase 1)
- [ ] Routage : questions simples vers un petit modèle, questions difficiles vers le 7B
- [ ] Limiter la sortie : `max_tokens` adapté et prompts plus courts

## Phase 6 · Recherche documentaire · À venir

- [ ] Indexation d'une documentation technique publique (wiki FreeCAD)
- [ ] Route `/search` : les 3 passages les plus proches d'une question
- [ ] Réponse rédigée par le LLM à partir de ces passages (RAG)

## Phase 7 · Vers la production · À venir

- [ ] Sécurité : clé d'API, limite de débit, TLS, Redis protégé par mot de passe
- [ ] Cache optionnel : la passerelle répond même si Redis est indisponible
- [ ] CI/CD : tests, construction et publication de l'image à chaque push
