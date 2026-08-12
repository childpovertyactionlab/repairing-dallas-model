# Repairing Dallas — Housing-Quality Model (R rebuild)

An R re-implementation of the CUSP *Repairing Dallas* model
(`Formatted_Final Report_RepairingDallas2022_CUSP.docx`). It locates substandard
housing in Dallas from open data and reports who lives in it, in three stages:

1. **Housing-quality score** — z-score a set of tract features, orient them so
   *higher = better*, and combine via **PCA** (PC1 loadings = weights) into one
   weighted score. Run twice: **MSA** (4 ACS features) and **City** (6 features:
   the 4 ACS + code-violation density + inspection score; permits excluded — see below).
2. **Repair-need distribution** — distribute AHS metro-wide repair counts (14
   types) across tracts by score (linear, totals preserved); collapse to *homes
   needing repair* via External/Internal/MEP grouping with a 30% overlap.
3. **Equity breakdown** — split each tract's homes-needing-repair by tenure
   (owner/renter) and, within each, by income, householder age, race/ethnicity,
   and household composition; sum to City-of-Dallas totals. (Cost estimation from
   the original study is out of scope here.)

This rebuild uses **current data** (latest ACS, the local Dallas 311 file, live
open data), so numbers differ from the 2022 report — the *methodology* is what is
reproduced. Google Reviews and the paper survey (report §3.2, Appendix B) are out
of scope.

## Layout

```
R/
  install_packages.R   # one-time package install
  00_setup.R           # config, geographies (tigris), API + helpers
  01_acs_features.R    # ACS features 1-4 (income, bldg age, kitchen%, plumbing%) MSA-wide
  02_city_features.R   # city features: violation density (311), inspection mean (permits optional)
  03_boundary_adjust.R # clip tracts to city, areal-adjust housing units; assemble features
  04_score_pca.R       # z-scores + PCA weighting; MSA (4) and City (6) scores
  05_distribute.R      # AHS repair distribution + External/Internal/MEP collapse -> homes needing repair
  06_equity_breakdown.R# city-level owner/renter repair-need by income/age/race/household type (primary deliverable)
  07_maps_outputs.R    # choropleths + tract master CSV
  08_writeup.R         # generate the Word write-up (output/*.docx)
  fetch_ahs.R          # tabulate real DFW-metro AHS repair counts -> config/ahs_repairs.csv
  fetch_inspections.R  # multi-tenant inspection score per tract
config/
  config.yml           # all parameters (vintages, geography, ACS vars, sources)
  ahs_repairs.csv          # real DFW-metro AHS repair counts (from fetch_ahs.R)
  ahs_repairs_by_tenure.csv# owner/renter split by repair type (from fetch_ahs.R)
data/{raw,processed}/  # raw = cached geometry + inputs; processed = stage .rds artifacts
output/                # Repairing_Dallas_Analysis.docx + figures/ + tables/
run_all.R              # runs the full 00 -> 08 pipeline in order
```

## Setup

```sh
Rscript R/install_packages.R          # once
export CENSUS_API_KEY=xxxxxxxx        # required (see below); or put in .Renviron
```

- **Census API key is required.** The Census API no longer allows keyless
  requests. Get a free key at <https://api.census.gov/data/key_signup.html> and
  set `CENSUS_API_KEY` in the environment or `.Renviron`. Stage 01 errors with a
  clear message if it is missing.

## Run

```sh
Rscript run_all.R            # full pipeline from project root
# or run any stage standalone, e.g.:
Rscript R/04_score_pca.R
```

Stages communicate through `data/processed/*.rds`; each re-reads its inputs so you
can re-run a single stage after editing config.

## Data sources & what you must supply

| Input | Status | How to supply |
|---|---|---|
| ACS features 1-4 | **Live** via Census API | set `CENSUS_API_KEY` |
| Tract / city geometry | **Live** via `tigris` (cached in `data/raw/`) | automatic |
| Code-violation density | **Live** — local `_data/clean_311_2024-Q126.parquet`, `department == "Code Compliance"`, spatial-joined to tracts | present |
| Multi-tenant inspection mean | **Live** — `fetch_inspections.R` → `data/raw/inspections_by_tract.csv` | present |
| AHS repair counts | **Live** — `fetch_ahs.R` (2023 DFW-metro PUF) → `config/ahs_repairs.csv` | present |
| Renovation-permit density | **EXCLUDED** — no current bulk source; ~0 weight (see Limitations). Re-enable by setting `permits_tract_file` + adding `permit_density` to `city_features` | optional |
| Tenure / income / age / race / household type | **Live** via Census ACS (stage 06 equity breakdown) | present |

Missing optional sources degrade gracefully: inspection mean →
NA (imputed to the city mean in stage 04), so those features contribute no weight
until you supply data.

## Key methodology choices

- **Feature orientation** (`config.yml: feature_direction`): income / permit
  density / inspection score are "higher = better"; building age, kitchen%,
  plumbing%, violation density are "higher = worse". Applied to z-scores so a
  **low final score = poorer housing quality** (matches the report's dark = worse maps).
- **PCA sign** is oriented so the weighted score points toward better quality.
- **Boundary adjustment** (stage 03): tract housing units are scaled by the tract's
  area fraction inside the City of Dallas, so partial boundary tracts are not
  over-counted. A tract with >1% area inside the city is treated as a city tract.
- **Distribution** preserves each repair-type total exactly; allocation weight =
  `adjusted_units * max(0, 1 - z_score * beta)` (`distribution_beta`, default 0.5).
- **Homes needing repair** = `(External + Internal + MEP) * (1 - 0.30)`, capped at
  a tract's adjusted units.

## Configuration notes

- **MSA counties** default to the core four (Dallas, Tarrant, Collin, Denton),
  matching the report's "four counties, ~2.7M households." The OMB
  Dallas–Fort Worth–Arlington MSA has 11 counties — edit `msa_county_fips` to change.
- **ACS vintage** is `acs_year: 2023` (5-year). `current_year: 2026` converts
  median-year-built to building age.

## Verification

The pipeline has been run end-to-end (stages 02–07 on real geometry + real 311
data; 01 requires a key). Built-in checks:

- stage 05 prints the **total-preservation max abs diff** (should be ~0);
- `homes_needing_repair ≤ adjusted_units` per tract by construction;
- the code-violation-density map concentrates in **South/Southeast Dallas**,
  consistent with the report's central finding.

After a real run, sanity-check `output/tables/summary.csv` for order-of-magnitude
(the 2022 report cited ~130k homes / ~$4.5B; refreshed numbers will differ but a
wildly different figure usually signals a sign/normalization issue or a bad AHS/cost table).
