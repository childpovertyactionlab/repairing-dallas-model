# =============================================================================
# run_all.R - Run the full Repairing Dallas housing-quality pipeline in order.
# Usage:  Rscript run_all.R        (from the project root)
# Prereq: packages installed (see R/install_packages.R) and, for the ACS pull,
#         CENSUS_API_KEY set in the environment / .Renviron.
#
# Inputs are prepared once by R/fetch_ahs.R (AHS repair counts -> config/) and
# R/fetch_inspections.R (inspection scores -> data/raw/); run those if missing.
# =============================================================================

source("R/00_setup.R")            # resolves ROOT (walks up to config/config.yml)
for (s in sprintf("R/%s", c(
  "01_acs_features.R", "02_city_features.R", "03_boundary_adjust.R",
  "04_score_pca.R", "05_distribute.R", "06_equity_breakdown.R",
  "07_maps_outputs.R", "08_writeup.R"))) {
  source(P(s))
}

message("\n=== PIPELINE COMPLETE ===")
message("All results were printed to the console above (no files are written).")
