# =============================================================================
# fetch_inspections.R - Prep the multi-tenant inspection feature (score #7).
# Preferred input: a pre-geocoded property file with a tract id + score
# (data/raw/properties_with_acs.csv, from the CPAL R-bridge). Falls back to
# geocoding _data/multitenant_inspections.dta if that file is absent.
# Computes the mean composite score per tract (each property weighted equally).
#   Output: data/raw/inspections_by_tract.csv  (GEOID, composite_score)
# Run:  Rscript R/fetch_inspections.R
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root
suppressMessages(library(readr))

acs_props <- P("data/raw/properties_with_acs.csv")

if (file.exists(acs_props)) {
  message("[insp] using pre-geocoded property file: ", basename(acs_props))
  d <- read_csv(acs_props, show_col_types = FALSE,
                col_types = cols(tract_geoid = col_character())) |>
    filter(!is.na(tract_geoid), !is.na(score_mean))
  message("  ", nrow(d), " properties across ",
          dplyr::n_distinct(d$tract_geoid), " tracts")
  by_tract <- d |>
    group_by(GEOID = tract_geoid) |>
    summarise(composite_score = mean(score_mean), .groups = "drop")
} else {
  stop("Pre-geocoded file not found. Run the geocoding path (see git history) ",
       "or provide data/raw/properties_with_acs.csv with tract_geoid + score_mean.")
}

out <- P("data/raw/inspections_by_tract.csv")
write_csv(by_tract, out)
message("[insp] wrote ", out, " (", nrow(by_tract), " tracts, mean score ",
        round(mean(by_tract$composite_score), 1), ")")
