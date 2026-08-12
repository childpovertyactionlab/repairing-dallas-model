# =============================================================================
# 08_writeup.R - Print the analysis brief to the console (headline, method,
# tenure split, method notes). Reads live pipeline results from memory, so it
# always reflects the current run. (No Word document is produced.)
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root

# --- live results (in memory) ------------------------------------------------
weights <- loadrds("pca_weights.rds")
summ    <- loadrds("summary")
eq      <- loadrds("equity_tbl")

val   <- function(m) summ$value[summ$metric == m]
homes <- val("total homes needing repair")
share <- val("share of city homes needing repair (%)")
own_t <- eq$units_need[eq$tenure == "Owner-occupied"  & eq$dimension == "TOTAL"]
rnt_t <- eq$units_need[eq$tenure == "Renter-occupied" & eq$dimension == "TOTAL"]
pct   <- function(x) sprintf("%.0f%%", 100 * x / (own_t + rnt_t))

say_head("08", "Analysis brief")

# --- headline ----------------------------------------------------------------
say_step("Headline")
message("      ~", fmt_int(homes), " housing units in the City of Dallas need physical repair")
message("      (", share, "% of the city's housing stock).")
message("        Owner-occupied ..... ", fmt_int(own_t), "  (", pct(own_t), ")")
message("        Renter-occupied .... ", fmt_int(rnt_t), "  (", pct(rnt_t), ")")

# --- how it's built ----------------------------------------------------------
say_step("How the estimate is built")
message("      1. Score  — combine six tract indicators (income, building age,")
message("                  kitchen/plumbing deficiency, code violations, inspections)")
message("                  via PCA; the data sets the weights.   → WHERE housing is worst")
message("      2. Anchor — distribute the American Housing Survey's measured metro")
message("                  repair counts across tracts by score; the survey total is")
message("                  never changed.                        → HOW MANY need repair")
message("      3. Split  — divide each tract's total by who lives there (ACS tenure,")
message("                  income, age, race, household type).   → WHO lives in them")

# --- equity highlights -------------------------------------------------------
say_step("Who lives in homes needing repair (citywide):")
hi <- eq |> filter(dimension != "TOTAL") |>
  group_by(tenure, dimension) |> slice_max(share_pct, n = 1, with_ties = FALSE) |>
  ungroup() |>
  transmute(tenure, dimension, top_group = category,
            units = fmt_int(units_need), share = sprintf("%.1f%%", share_pct))
print(as_tibble(hi), n = nrow(hi))
say_note("Full breakdown by income / age / race / household type printed above in stage 06.")

# --- data sources ------------------------------------------------------------
say_step("Data sources")
message("      • Income, building age, kitchen/plumbing, tenure & demographics — ACS 5-yr (tract, 2019-2023)")
message("      • Code-violation density — Dallas 311 Code Compliance (address, 2024-Q1 2026)")
message("      • Multi-tenant inspection score — City of Dallas inspections (property/tract)")
message("      • Repair counts by type (magnitude anchor) — American Housing Survey (DFW metro, 2023)")

# --- limitations -------------------------------------------------------------
say_step("Limitations")
message("      Within-tract tenure/demographic splits are proportional to ACS composition")
message("      (ecological), not measured unit-by-unit. Renovation permits are excluded")
message("      (no bulk source; ~0 weight). The score reflects housing distress, not reinvestment.")

say_done("08", "pipeline complete")
