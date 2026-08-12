# =============================================================================
# 01_acs_features.R - Stage 1a: ACS tract features for the whole MSA.
# Features 1-4 from the report: median income, building age, % lacking kitchen,
# % lacking plumbing. Also pulls total housing units (distribution denominator).
# Output: in-memory `acs_features.rds` object (one row per MSA tract)
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root

say_head("01", "ACS tract features")
say_step("Pulling ACS ", CFG$acs_year, " tract features for the MSA")
say_step("Features: median income · building age · % lacking kitchen · % lacking plumbing")

vars <- unlist(CFG$acs_vars)
raw <- acs_pull(vars, counties = CFG$msa_county_fips)

acs <- raw |>
  mutate(across(-GEOID, scrub_census)) |>
  transmute(
    GEOID,
    median_income        = median_income,
    building_age         = CFG$current_year - median_year_built,
    pct_lacking_kitchen  = 100 * kitchen_lacking  / na_if(kitchen_total, 0),
    pct_lacking_plumbing = 100 * plumbing_lacking / na_if(plumbing_total, 0),
    total_housing_units  = total_housing_units
  )

# Basic sanity: drop tracts with no housing units (unpopulated) from scoring,
# but keep them recorded.
n_zero <- sum(acs$total_housing_units == 0 | is.na(acs$total_housing_units))
say_step("Cleaned census sentinels and derived ", ncol(acs) - 1, " features")
say_kv("MSA tracts", fmt_int(nrow(acs)))
say_kv("zero / NA-unit tracts", fmt_int(n_zero))
say_kv("median income", paste0("$", fmt_rng(acs$median_income)))
say_kv("building age (yrs)", fmt_rng(acs$building_age))

saverds(acs, "acs_features.rds")
say_done("01")
