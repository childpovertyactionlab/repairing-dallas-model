# =============================================================================
# 07_maps_outputs.R - Assemble the tract-level master table in memory and print
# a clean citywide + top-tract summary to the console. (No maps or CSV files:
# the pipeline prints results rather than writing deliverables.)
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root

say_head("07", "Tract summary")
say_step("Assembling the tract-level master table in memory")

tf     <- loadrds("tract_features.rds")
scores <- loadrds("scores.rds")
homes  <- loadrds("homes_needing_repair.rds")

master <- tf |>
  left_join(scores |> select(GEOID, score_msa, score_city), by = "GEOID") |>
  left_join(homes |> select(GEOID, ext, int, mep, homes_needing), by = "GEOID") |>
  mutate(pct_repair = ifelse(adjusted_units > 0, 100 * homes_needing / adjusted_units, NA_real_))

city <- master |> filter(in_city)

# --- citywide rollup ---------------------------------------------------------
say_kv("MSA tracts", fmt_int(nrow(master)))
say_kv("in-city tracts", fmt_int(nrow(city)))
say_kv("adjusted city units", fmt_int(sum(city$adjusted_units, na.rm = TRUE)))
say_kv("homes needing repair", fmt_int(sum(city$homes_needing, na.rm = TRUE)))
say_kv("share of city stock", sprintf("%.1f%%",
       100 * sum(city$homes_needing, na.rm = TRUE) / sum(city$adjusted_units, na.rm = TRUE)))

# --- top in-city tracts by share of homes needing repair ---------------------
say_step("Top 10 in-city tracts by % of homes needing repair:")
top <- city |>
  filter(adjusted_units > 0) |>
  arrange(desc(pct_repair)) |>
  transmute(GEOID,
            units       = round(adjusted_units),
            homes_need  = round(homes_needing),
            pct_repair  = round(pct_repair, 1),
            score_city  = round(score_city, 2)) |>
  head(10)
print(as_tibble(top), n = 10)

say_done("07")
