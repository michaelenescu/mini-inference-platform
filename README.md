# Mini plateforme d'inférence

![gateway](https://github.com/michaelenescu/mini-inference-platform/actions/workflows/gateway.yml/badge.svg)
![site](https://github.com/michaelenescu/mini-inference-platform/actions/workflows/site.yml/badge.svg)

Un modèle d'embeddings (`BAAI/bge-small-en-v1.5`, servi par Text Embeddings Inference) sur Kubernetes, derrière une passerelle FastAPI avec cache Redis. Chaque changement est mesuré : tests de charge Locust, traces OpenTelemetry dans Jaeger.

Résultats, journal et feuille de route : [michaelenescu.github.io/mini-inference-platform](https://michaelenescu.github.io/mini-inference-platform/)

## Architecture

```
Locust ──► passerelle FastAPI (pods, workers uvicorn) ──► TEI (répliques)
                    │                   │
                  Redis              Jaeger
              (cache des vecteurs)  (traces OpenTelemetry)
```

Tout tourne dans un cluster Kubernetes local (kind). L'image de la passerelle est testée et publiée sur `ghcr.io/michaelenescu/gateway` à chaque push.

## Résultats principaux

| Sans cache, 50 utilisateurs | Débit | Latence p95 |
|---|---|---|
| Passerelle sur Windows | 43 req/s | 2 800 ms |
| Passerelle dans le cluster, 4 workers, 2 répliques TEI | 330 req/s | 130 ms |
| Avec cache Redis | 342 req/s | 130 ms |

Les deux goulots d'étranglement (le détour réseau par Windows, puis la boucle d'événements unique de uvicorn) ont été trouvés avec les traces Jaeger.

## Lancer le projet

Prérequis : Docker Desktop, kind, kubectl, PowerShell 7, Python 3.10.

```powershell
.\up.ps1          # cluster kind, TEI, passerelle, Redis, Jaeger
.\test.ps1        # tests de la passerelle (TEI et Redis simulés)
.\bench.ps1 -Cluster -Workers 4 -Modes without_cache -Replicas 1
.\down.ps1        # tout arrêter
```

Traces : http://localhost:16686 · Passerelle : http://localhost:30081
