"""Génère docs/resultats.md et ses graphiques à partir des CSV Locust.

Fichiers lus : results/<mode>/<AAAA-MM-JJ>_<N>replicas_stats.csv
(produits par bench.ps1). Pour chaque mode et nombre de répliques,
seule la mesure la plus récente est affichée.
"""
import re
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FixedLocator, FuncFormatter, NullLocator
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
RESULTS = ROOT / "results"
DOCS = ROOT / "docs"
IMG = DOCS / "img"

# Ordre d'affichage et libellés des modes de cache
MODES = {
    "without_cache": "Sans cache",
    "randomly_cached": "Cache aléatoire (50 %)",
    "with_cache": "Avec cache",
}
# <date>_<N>replicas_stats.csv, or <date>_<HHMM>_<N>replicas_stats.csv since 17 Dec
FILE_PATTERN = re.compile(r"^(\d{4}-\d{2}-\d{2})(?:_(\d{4}))?_(\d+)replicas_stats\.csv$")
COLORS = {1: "#c6d4ea", 2: "#8fa9d1", 3: "#4f78b5", 4: "#1f4683"}


def load_runs() -> pd.DataFrame:
    """Lit la ligne Aggregated de chaque fichier de mesures."""
    rows = []
    for mode in MODES:
        for f in sorted((RESULTS / mode).glob("*_stats.csv")):
            match = FILE_PATTERN.match(f.name)
            if not match:
                continue  # ignore les anciens fichiers sans date
            date, hhmm, replicas = match.group(1), match.group(2) or "0000", int(match.group(3))
            agg = pd.read_csv(f).query("Name == 'Aggregated'").iloc[0]
            rows.append({
                "mode": mode,
                "date": date,
                "time": hhmm,
                "replicas": replicas,
                "requests": int(agg["Request Count"]),
                "failures": int(agg["Failure Count"]),
                "rps": float(agg["Requests/s"]),
                "p50": float(agg["50%"]),
                "p95": float(agg["95%"]),
                "p99": float(agg["99%"]),
            })
    runs = pd.DataFrame(rows)
    if runs.empty:
        return runs
    # Garde la mesure la plus récente de chaque configuration
    runs = runs.sort_values(["date", "time"]).groupby(["mode", "replicas"]).tail(1)
    runs["order"] = runs["mode"].map(list(MODES).index)
    return runs.sort_values(["order", "replicas"]).reset_index(drop=True)


def grouped_bars(runs, column, title, ylabel, filename, log=False):
    """Barres groupées : un groupe par mode, une barre par nombre de répliques."""
    replica_counts = sorted(runs["replicas"].unique())
    width = 0.8 / len(replica_counts)
    fig, ax = plt.subplots(figsize=(8, 4.2))
    for i, n in enumerate(replica_counts):
        sub = runs[runs["replicas"] == n].set_index("mode").reindex(list(MODES))
        x = [j + (i - (len(replica_counts) - 1) / 2) * width for j in range(len(MODES))]
        bars = ax.bar(x, sub[column], width, label=f"{n} réplique" + ("s" if n > 1 else ""),
                      color=COLORS.get(n, "#555"))
        ax.bar_label(bars, labels=[ms(v) if pd.notna(v) else "" for v in sub[column]],
                     padding=3, fontsize=9)
    ax.set_xticks(range(len(MODES)), list(MODES.values()))
    ax.set_title(title, loc="left", fontsize=12)
    ax.set_ylabel(ylabel)
    if log:
        ax.set_yscale("log")
        ax.yaxis.set_major_locator(FixedLocator([50, 100, 200, 500, 1000, 2000, 5000]))
        ax.yaxis.set_major_formatter(FuncFormatter(lambda v, _: f"{v:,.0f}".replace(",", "\u202f")))
        ax.yaxis.set_minor_locator(NullLocator())
    ax.spines[["top", "right"]].set_visible(False)
    ax.grid(axis="y", alpha=0.3)
    ax.set_axisbelow(True)
    ax.legend(frameon=False)
    ax.margins(y=0.15)
    fig.tight_layout()
    fig.savefig(IMG / filename, dpi=130)
    plt.close(fig)


def value(runs, mode, replicas, column):
    sub = runs[(runs["mode"] == mode) & (runs["replicas"] == replicas)]
    return None if sub.empty else float(sub[column].iloc[0])


def ms(v: float) -> str:
    """Nombre entier avec une espace fine comme séparateur de milliers."""
    return f"{v:,.0f}".replace(",", "\u202f")


def headline(runs) -> list[str]:
    """Phrases clés calculées à partir des mesures disponibles."""
    lines = []
    no_cache, cache = value(runs, "without_cache", 1, "rps"), value(runs, "with_cache", 1, "rps")
    if no_cache and cache:
        p95_no, p95_yes = value(runs, "without_cache", 1, "p95"), value(runs, "with_cache", 1, "p95")
        ratio = f"{cache / no_cache:.1f}".replace(".", ",")
        lines.append(f"**Cache Redis** : débit multiplié par {ratio} "
                     f"({no_cache:.0f} → {cache:.0f} req/s), p95 de {ms(p95_no)} ms à {ms(p95_yes)} ms.")
    scaling = runs[runs["mode"] == "without_cache"]
    if len(scaling) > 1:
        lo, hi = scaling["rps"].min(), scaling["rps"].max()
        counts = f"{scaling['replicas'].min()} à {scaling['replicas'].max()}"
        lines.append(f"**Répliques, sans cache** : de {counts} répliques, le débit reste entre "
                     f"{lo:.0f} et {hi:.0f} req/s sans progresser avec le nombre de pods : "
                     "à cette charge, la limite est en amont de TEI (enquête en cours).")
    one, two = value(runs, "with_cache", 1, "rps"), value(runs, "with_cache", 2, "rps")
    if one and two:
        lines.append(f"**2ᵉ réplique, avec cache** : débit {(two / one - 1) * 100:+.0f} %, "
                     "dans la marge de mesure : TEI n'est plus le goulot d'étranglement.")
    return lines


def main():
    IMG.mkdir(parents=True, exist_ok=True)
    out = DOCS / "resultats.md"
    runs = load_runs()
    if runs.empty:
        out.write_text("# Résultats\n\nPremières mesures à venir.\n", encoding="utf-8")
        return

    grouped_bars(runs, "rps", "Débit (plus haut = mieux)", "Requêtes par seconde", "debit.png")
    grouped_bars(runs, "p95", "Latence p95 (plus bas = mieux, échelle logarithmique)",
                 "Millisecondes", "latence_p95.png", log=True)

    table = pd.DataFrame({
        "Configuration": runs["mode"].map(MODES),
        "Répliques": runs["replicas"],
        "Débit (req/s)": runs["rps"].round(0).astype(int),
        "Médiane (ms)": runs["p50"].astype(int),
        "p95 (ms)": runs["p95"].astype(int),
        "p99 (ms)": runs["p99"].astype(int),
        "Échecs": runs["failures"],
    })

    md = [
        "# Résultats",
        "",
        f"Mesures du {runs['date'].max()} · page générée automatiquement à chaque push "
        "à partir des fichiers de `results/`.",
        "",
        "## En bref",
        "",
        *[f"- {line}" for line in headline(runs)],
        "",
        "## Débit",
        "",
        "![Débit par configuration](img/debit.png)",
        "",
        "## Latence p95",
        "",
        "95 % des requêtes ont reçu leur réponse en moins de ce temps.",
        "",
        "![Latence p95 par configuration](img/latence_p95.png)",
        "",
        "## Toutes les mesures",
        "",
        table.to_markdown(index=False),
        "",
        "## Conditions du test",
        "",
        "- 50 utilisateurs simulés avec Locust.",
        "- Série sans cache de 1 à 4 répliques : 1 minute par test, montée de 50 utilisateurs par seconde, "
        "1 cœur CPU maximum par pod TEI.",
        "- Tests avec cache et cache aléatoire : 2 minutes par test, montée de 10 utilisateurs par seconde, "
        "sans limite CPU par pod.",
        "- Chaîne testée : Locust → passerelle FastAPI → Redis → Service Kubernetes → pods TEI "
        "(`BAAI/bge-small-en-v1.5`, CPU).",
        "- Cache Redis vidé avant chaque test ; 200 textes différents.",
        "- Tout tourne sur un seul PC : les pods, la passerelle et Locust se partagent le processeur.",
        "",
    ]
    out.write_text("\n".join(md), encoding="utf-8")
    print(f"{len(runs)} configurations -> {out}")


if __name__ == "__main__":
    main()
