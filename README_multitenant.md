# Dallas Multitenant Inspection Analysis — Workstream README

**Owner:** Abel Koury, Director of Applied Analytics, CPAL
**Co-lead:** Taylor Crockett, CPAL
**Last updated:** July 2026 (Code Compliance follow-up reconciliation; see Change log). Prior: June 2026 post-rebuild for Rosanna's methodology corrections.

---

## What this workstream is

A multi-year analysis of City of Dallas Code Compliance multitenant property inspection data, covering FY2020-21 through FY2024-25. The work answers questions like:

- Which properties are chronically low-scoring, and who owns them?
- What do the compliance flags actually catch — and what do they miss?
- Where are true life hazards concentrated, and how do they differ from the raw `life_hazard` flag in the data?
- What does the inspection cadence look like in practice?
- How do property-level patterns map to neighborhood demographics?

The analysis produces stakeholder-facing CSV exports for Ashley Flores (CPAL Chief of Housing), Rosanna Garza (Dallas Code Compliance), and Taylor's mapping work, plus a written analytical narrative for internal use and external partners.

---

## Stakeholders and contacts

| Person | Role | Relationship |
|---|---|---|
| Ashley Flores | CPAL Chief of Housing | Primary internal consumer |
| Rosanna Garza | City of Dallas Code Compliance | Data source + methodology authority |
| Michelle Buendia | Chief, Dallas Community Prosecution | Referral destination for chronic properties |
| Renee Paramo | Code Compliance Manager | Operational contact |
| Taylor Crockett | CPAL Data Team | Co-lead, mapping work |
| Anusha | CPAL Data Team | Intern, supporting work |

---

## Data sources

1. **Code Compliance graded inspection extracts** — 5 fiscal years of FY2020-21 through FY2024-25 Excel files. One row per (inspection × observation/violation). Imported in Step 2 of the do file.
2. **DCAD parcel match** — property ownership lookup, joined in Step 7. Includes owner name, owner mailing state, and account name.
3. **ACS / Census Bureau** — tract-level demographic context. Joined via R bridge (Step 8). See `properties_with_acs.csv`.
4. **Code Compliance July 2026 follow-up delivery** — inspector-name file and multi-inspection reason file, stored in `_raw/_datafromcode2026/`. Reconciled in `Multitenant_CodeCompliance_Reconciliation_20260710.do`; inspector names merged into the pipeline at Step 4B.

---

## File structure

```
G:\Shared drives\CPAL Data Team\_Housing\_Multitenant_Inspection\
├── _code/
│   └── Dallas_Multitenant_Inspection_20260604.do   ← main Stata do file
├── _data/
│   ├── _raw/                                       ← 5 FY Excel imports
│   ├── _processed/                                 ← intermediate .dta files
│   │   ├── tier_observations.dta                   ← obs-level with tier (single source of truth)
│   │   ├── lh_tier_flags.dta                       ← property flags from LH=1 rows
│   │   ├── subject_tier_flags.dta                  ← property flags from all rows
│   │   └── current_flags.dta                       ← most-recent-inspection flags per property
│   └── _analytic/
│       ├── multitenant_observations.dta            ← cleaned observation level
│       ├── multitenant_inspections.dta             ← cleaned inspection level
│       └── multitenant_properties.dta              ← property-level master (everything merged in)
└── _output/
    ├── (13 current CSV deliverables — see "Outputs" below)
    ├── properties_with_acs.csv                     ← R bridge output (needed by Step 9B)
    ├── geocoded_properties.csv                     ← R bridge intermediate
    └── _archive/                                   ← superseded files from prior runs
```

---

## Pipeline overview

The do file is organized into 10 numbered steps. Run them in order from the top.

| Step | What it does | Output |
|---|---|---|
| **1** | Setup, globals, file paths | — |
| **2** | Import & append 5 raw Excel files | `multitenant_observations.dta` (86,904 rows) |
| **3** | Clean: addresses, dates, fiscal year, recode 35 negative scores at 2202 Hollybush | same file, cleaner |
| **4** | Collapse observations → inspections; define bottom 10% threshold | `multitenant_inspections.dta` (6,197 rows) |
| **5** | Collapse inspections → properties; compute chronic (2+ distinct FYs), total units | `multitenant_properties.dta` (2,797 rows) |
| **6** | Inspection-level flag analysis: elevation in bottom 10%, score drops, co-occurrence | display + saves n_flags |
| **7** | DCAD parcel merge, owner name standardization, priority owner identification | merged into properties.dta |
| **8** | (External) R script joins ACS tract data, geocodes addresses | `properties_with_acs.csv` |
| **9A–9J** | Stakeholder analysis & exports (see below) | 13 CSVs in `_output/` |
| **10** | (Not yet built) Cold verification do file — re-derives every cited number | — |

### Step 9 sub-structure

| Sub-step | What it does |
|---|---|
| 9A | Tier coding (single source of truth, 8 rubric-aligned tiers) |
| 9B | Most-recent-inspection flags + "true life hazard" definition |
| 9C | Active life-safety / critical-violation + passing score (the "30 properties" finding split) |
| 9D | Multi-inspection-in-same-year analysis (legacy vs corrected counts) |
| 9E | Days between inspections (empirical re-inspection cadence) |
| 9F | Out-of-state ownership + Rolling Cash roster |
| 9G | Property deep-dives (3221 Elihu, 5119 Live Oak) |
| 9H | Hidden risk analysis |
| 9I | Rosanna deliverables data prep |
| 9J | All CSV exports (consolidated) |

---

## Key methodology decisions

Recording these explicitly so anyone picking this up understands WHY the numbers are what they are.

### 1. Life hazard definition (per Rosanna Garza)

The raw `life_hazard` flag in the data is contaminated by historical pool-related flagging from a prior system-configuration issue. The city's five official life hazard categories are:

1. Raw sewage leaks
2. Lack of heat
3. Lack of air conditioning
4. Lack of hot water
5. Exposed electrical hazards

The analysis maintains **two parallel definitions:**

- **Raw `life_hazard`** — straight from the data flag. Use only when explicitly noting raw counts.
- **`life_hazard_true`** — restricted to tiers `life_safety`, `critical_violation`, `health_hazard`, `habitability`. Excludes pool, admin, and exterior-nuisance tiers. This is the methodologically defensible number.

### 2. Tier coding (8 tiers, rubric-aligned)

| Tier | Definition |
|---|---|
| life_safety | Rosanna's 5 (auto-zero per unit per the rubric) |
| critical_violation | Rubric −4 severity: smoke alarms, structural, handrails, balconies, steps, roofs |
| health_hazard | Sanitary, pest, ventilation, sewer |
| habitability | Interior conditions (walls, appliances, security devices) |
| pool_safety | Pool conditions (clarity, fences, depth markings) |
| pool_admin | Pool documentation (permits, MPO, pool rules) |
| administrative | Non-pool documentation (CO, MT cert, registration) |
| exterior_nuisance | Cosmetic exterior (graffiti, litter, weeds) |

Matching order (first match wins): life_safety → critical_violation → health_hazard → pool_safety → pool_admin → administrative → habitability → exterior_nuisance → uncoded.

Single regex chain in Step 9A, applied to all 86,904 observation rows. No parallel regex elsewhere.

### 3. Chronic definition

**Chronic = bottom 10% (score ≤86) in 2+ distinct fiscal years.**

The prior definition (2+ bottom-10 inspections, any timing) included 5 properties that were chronic only by within-year re-inspections. The new definition isolates persistent multi-year patterns. Yields 80 chronic properties (was 85).

### 4. "Bottom 10%" is statistical, not regulatory

Throughout: bottom 10% = score ≤86 (empirical 10th percentile). It is NOT a regulatory pass/fail threshold. **Code Compliance considers any score ≥70 as passing.** Do not call bottom-10 properties "failing" without qualification.

### 5. Active life hazard (most recent inspection)

Uses Approach 2: max(life_hazard) within most recent date_opened per address. Handles 23 properties with multiple inspections on the same most-recent date.

### 6. Variable label corrections

- **MPO** = Manager of Pool Operations Certificate (NOT "Multi-Tenant Property Owner")
- **Crime Prevention flag** = Crime Watch Attendance Addendum (NOT CPTED)

---

## Headline findings

A quick-reference summary. Full detail in the write-up document.

### Scope
- **2,797 unique properties** over 5 fiscal years
- **6,197 inspections** total
- **268,411 housing units** total

### Distress
- **550 properties (19.7%)** ever in bottom 10%
- **80 properties (2.9%)** chronic (bottom 10% in 2+ FYs)
- **41,992 units** in bottom-10 properties
- **6,211 units** in chronic properties

### True life hazards (vs raw flag)
| Metric | Raw | True | Reduction |
|---|---|---|---|
| Properties ever flagged | 444 | 154 | −65% |
| Currently active | 291 | 78 | −73% |
| Active + passing score (≥90) | 230 | 44 | −81% |

### "30 properties" finding split
- **35 properties** with active life_safety + passing (Rosanna's 5)
- **11 properties** with active critical_violation + passing (rubric −4 severity)
- **5 properties overlap** (most concerning)
- **41 unique** properties total

### Flag predictiveness (inspection level)
- 60% of bottom 10% inspections carry zero formal flags
- Strongest signal: master meter notice missing (5.7× elevation)
- Weakest signal: life hazard flag (1.4× elevation — raw flag is too noisy)

### Hidden risk
- **876 properties** never bottom 10%, never LH-flagged, but concerning subjects documented
- Mean current score 95.80 vs 98.60 for truly clean — 2.8 pt gap

### Ownership
- **1,914 unique owners** identified
- **51 priority owners** (2+ bottom 10% or PE/institutional)
- Top concentrations: 180 MF Cap (19), Rolling Cash (15, PE), Pecos (9), Lurin (8, PE), LA Villa (4)
- **Out-of-state owners NOT differentially concentrated** in problem properties (24.4% all, 25.7% bottom 10%, 23.9% chronic)

### Geography
- Top ZIPs for bottom 10%: 75215, 75228, 75231, 75219, 75214
- Top ZIPs for chronic: 75215, 75228, 75224, 75203, 75217
- Tract-level demographics for chronic vs non-chronic show meaningful differences in poverty rate (22.3% vs 14.8%), Black share (31.3% vs 20.5%), Hispanic share (43.6% vs 36.1%)

### Re-inspection cadence
- Median 551 days between inspections at the same property (~18 months)
- Consistent with the risk-based 1-2-3 year re-inspection schedule

---

## Outputs

13 CSV files in `_output/`, all from Step 9J. Listed by stakeholder use:

| File | Rows | Audience | Use |
|---|---|---|---|
| `active_life_safety_passing.csv` | 35 | Ashley | Properties with Rosanna's 5 active + passing score |
| `active_critical_violation_passing.csv` | 11 | Ashley | Properties with rubric −4 violations + passing score |
| `subject_flags_hidden_risk.csv` | 876 | Ashley | Hidden risk properties (no formal flag, no bottom 10%) |
| `ownership_roster.csv` | ~2,400 | Ashley | All properties with owner info |
| `rolling_cash_roster.csv` | 15 | Ashley | Rolling Cash properties for CoStar lookup |
| `bottom10_outofstate.csv` | 550 + label | Ashley | Bottom 10% with owner state, label row at top |
| `life_hazard_themes.csv` | 8 | Internal | Tier summary table |
| `life_hazard_detail.csv` | 1,899 | Internal | LH-flagged observation rows with tier |
| `subject_flags_all_properties.csv` | 2,797 | Internal | Full property-level tier flags |
| `life_hazard_map.csv` | ~2,796 | Taylor | Lat/long + tier flags for mapping |
| `taylor_units.csv` | 2,797 | Taylor | Address + unit counts |
| `rosanna_missing_inspector.csv` | 6 | Rosanna | SR-#s still missing inspector name after July 2026 backfill (was 4,054; now 6 documented exceptions) |
| `rosanna_multi_inspection.csv` | varies | Rosanna | Multi-visit address-years for Code Compliance review |

Plus reference data from prior work:
- `selfcert_inspection_timeline.csv` (in `_export/`) — inspection trajectory for 4414 Cedar Springs Rd and 6008 Ridgecrest Rd (self-cert candidate properties)

---

## How to reproduce

1. Open `_code/Dallas_Multitenant_Inspection_20260604.do` in Stata or Positron
2. Set the working globals at the top (paths to `_raw`, `_processed`, `_analytic`, `_output`)
3. Ensure the 5 FY Excel files are present in `_raw/`
4. Run from Step 1 through Step 9J top-to-bottom
5. Verify checkpoint outputs at each step against the numbers in the write-up
6. (External, separate) Run the R script for ACS / tract join — see Step 8 documentation

Estimated runtime: ~5-10 minutes for the full pipeline on a typical workstation.

---

## Known issues and pending items

### Pending verification
- **115 non-blank uncoded rows** in tier_observations.dta (~0.3% of non-blank rows). Worth a quick inspection to see if any systematic patterns are missed.
- **Step 10 (cold verification do file)** not yet built. Should re-derive every numeric claim in the write-up from saved files, independent of the build sequence.

### Data quality (referred to Rosanna)
- **Inspector name — RESOLVED (July 2026).** Originally missing on 4,054 SR-#s (non-monotonic FY pattern: 95.9% FY2020-21, 62.1% FY2021-22, 57.7% FY2022-23, 63.5% FY2023-24, 64.1% FY2024-25 — a degrading ORR/export-layer issue). Code supplied the names in their July 2026 delivery; 4,048 of 4,054 backfilled at Step 4B, 6 documented exceptions remain (high-scoring duplicate/error cases). `assessor_name` now carries a `inspector_backfilled` provenance flag. Recommend confirming with Code that the export issue is fixed at source.
- **86 address-years with 2+ distinct visit dates (214 inspections)** — categorized against Code's July 2026 per-record reasons: ~112 genuine (large-property splits, phased/completed re-inspections), ~71 administrative artifacts (inspector/system errors, wrong case types). See `multi_inspection_categorized.csv`. **Correction:** earlier drafts cited 87 address-years / 222 SR-#s; that double-counted 8 blank-address inspections as one phantom property. Correct figure is 86 / 214.
- **8 blank-address inspections [NEW, July 2026]** — 8 distinct properties (Walker Northwest, Rolling Cash 24-unit, Cara Cara, Newport, Courts of Bent Tree, 5329 Reiger, WWGA 4711 Reiger, Vue at Knoll Trail) lack an address in the analytic file. Same root cause as the known Walker Northwest lat/long parsing issue. Address is the property join key, so these 8 will not join cleanly. Fix: DCAD `account_name` → address backfill (account_name is populated for all 8), or flag to Rosanna.
- **Pool-related "life hazards"** — confirmed to be a prior system-configuration issue per Rosanna; the analysis now filters these out.

### Open methodology questions
- Whether to include pool_safety items in "true life hazard" (currently excluded — conservative; per Rosanna). Could be revisited if a stakeholder argues that broken pool fences or missing depth markers are genuine safety hazards.

### Outstanding outreach
- Community Prosecution follow-up on chronic properties
- CoStar lookup for Rolling Cash portfolio
- 311 integration (Taylor)

---

## Change log

- **July 2026** — Code Compliance follow-up reconciliation (`Multitenant_CodeCompliance_Reconciliation_20260710.do`). Inspector names backfilled at Step 4B (4,048 of 4,054; 6 exceptions). Multi-visit count corrected to 86 address-years / 214 SR-#s (was 87 / 222; 8 blank-address inspections had been double-counted). Multi-visit reasons categorized (112 genuine / 71 artifacts). 8 blank-address properties surfaced as a new data-quality item. Number-mover questions (inspection dates, scoreless records, artifact/split handling) reviewed and resolved as documentation-only: fiscal year is source-file-assigned so chronic is unaffected; 6,197 retained as an inspection-case count. Write-up §3/§4/§9/§12/§13 updated; life-safety finding reframed. Naming standardized to "Rosanna." Pending: standardize deliverable filenames to `rosanna_` and match the do-file export lines; blank-address backfill.
- **June 2026** — Full rebuild. Incorporated Rosanna's official life hazard definitions and the formal scoring rubric. Tier coding consolidated to a single regex with new `critical_violation` tier. Chronic definition tightened to 2+ distinct fiscal years (80 properties; was 85). Most recent inspection logic updated to handle ties. All numbers re-verified. Write-up rewritten.
- **March-May 2026** — Initial analysis pipeline. Tier coding scaffold. Stakeholder deliverables for Ashley and Rosanna. Self-cert candidate framing.

---

## Contact

For questions about this workstream:
- **Abel Koury** — methodology, do file structure, write-up
- **Taylor Crockett** — mapping outputs, R bridge / ACS work
- **Rosanna Garza (Code Compliance)** — data interpretation, scoring rubric

## License / sharing

Internal CPAL workstream. Stakeholder CSVs may be shared with Code Compliance, Community Prosecution, and CPAL partners as appropriate. Underlying raw data is from City of Dallas Code Compliance graded inspection records.
