# =============================================================================
# 02_city_features.R - Stage 1b: city-only features (5-7 from the report).
#   5. Renovation-permit density   (permits / adjusted units per tract)
#   6. Code-violation density      (311 Code Compliance SRs / adjusted units)
#   7. Multi-tenant inspection mean (mean composite score per tract)
# Densities are computed here as raw COUNTS per tract; division by adjusted
# units happens in 03 after the boundary adjustment. Output keeps counts +
# inspection mean so 03/04 can finalize densities.
# Output: in-memory `city_features.rds` object (GEOID + counts + inspection_mean)
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root
suppressMessages(library(nanoparquet))

say_head("02", "City features — violations, inspections, permits")
say_step("Loading MSA tract polygons")
tracts <- get_tracts_sf()

# --- helper: count points (lon/lat) falling in each tract --------------------
count_points_by_tract <- function(lon, lat) {
  ok <- is.finite(lon) & is.finite(lat)
  pts <- st_as_sf(data.frame(lon = lon[ok], lat = lat[ok]),
                  coords = c("lon", "lat"), crs = 4326)
  idx <- st_within(pts, tracts)                    # list; length-1 or empty
  gid <- tracts$GEOID[vapply(idx, function(i) if (length(i)) i[1] else NA_integer_, integer(1))]
  tibble(GEOID = gid) |> filter(!is.na(GEOID)) |> count(GEOID, name = "n")
}

# --- 6. Code-violation counts from the local 311 file ------------------------
say_step("Reading 311 file: ", CFG$local_311_parquet)
d311 <- read_parquet(P(CFG$local_311_parquet))
viol <- d311 |> filter(department == CFG$violation_department)
say_kv(paste0("'", CFG$violation_department, "' SRs"), fmt_int(nrow(viol)))
viol_ct <- count_points_by_tract(viol$lon, viol$lat) |> rename(violation_count = n)

# --- 5. Renovation-permit counts (OPTIONAL, excluded by default) -------------
# Permits are excluded by default (config permits_tract_file: null): no current
# bulk public source exists and the feature carried ~0 weight. To re-enable,
# set permits_tract_file to a (GEOID, permit_count) CSV and add permit_density
# back to city_features. permit_ct stays NULL when disabled, so no permit
# columns are created downstream.
ptf <- CFG$permits_tract_file
permit_ct <- NULL
if (is.null(ptf)) {
  say_note("Permits disabled (permits_tract_file: null) — feature excluded")
} else if (file.exists(P(ptf))) {
  say_step("Reading tract-level permits: ", ptf)
  permit_ct <- readr::read_csv(P(ptf), show_col_types = FALSE) |>
    transmute(GEOID = as.character(GEOID), permit_count = as.numeric(permit_count))
} else if (file.exists(P("data/raw/permits.csv"))) {
  say_step("Reading data/raw/permits.csv (point fallback)")
  pp <- readr::read_csv(P("data/raw/permits.csv"), show_col_types = FALSE); names(pp) <- tolower(names(pp))
  if (all(c("lon","lat") %in% names(pp)))
    permit_ct <- count_points_by_tract(as.numeric(pp$lon), as.numeric(pp$lat)) |> rename(permit_count = n)
} else {
  say_note("permits_tract_file set (", ptf, ") but not found — permits skipped")
}

# --- 7. Multi-tenant inspection mean score -----------------------------------
# CSV with either GEOID or (lon,lat) plus composite_score. City-wide mean is
# imputed for tracts with no inspections downstream in 04 (per report).
if (!is.null(CFG$multitenant_csv) && file.exists(P(CFG$multitenant_csv))) {
  say_step("Reading multi-tenant inspections: ", CFG$multitenant_csv)
  mt <- readr::read_csv(P(CFG$multitenant_csv), show_col_types = FALSE)
  names(mt) <- tolower(names(mt))
  if ("geoid" %in% names(mt)) {
    insp <- mt |> group_by(GEOID = as.character(geoid)) |>
      summarise(inspection_mean = mean(composite_score, na.rm = TRUE), .groups = "drop")
  } else {
    ok <- is.finite(mt$lon) & is.finite(mt$lat)
    pts <- st_as_sf(mt[ok, ], coords = c("lon","lat"), crs = 4326)
    idx <- st_within(pts, tracts)
    pts$GEOID <- tracts$GEOID[vapply(idx, function(i) if (length(i)) i[1] else NA_integer_, integer(1))]
    insp <- st_drop_geometry(pts) |> filter(!is.na(GEOID)) |>
      group_by(GEOID) |> summarise(inspection_mean = mean(composite_score, na.rm = TRUE), .groups="drop")
  }
} else {
  say_note("No multi-tenant inspection CSV → inspection_mean = NA (imputed to city mean in 04)")
  insp <- tibble(GEOID = character(), inspection_mean = numeric())
}

city <- tracts |> st_drop_geometry() |>
  left_join(viol_ct, by = "GEOID") |>
  left_join(insp,    by = "GEOID") |>
  mutate(violation_count = coalesce(violation_count, 0))
if (!is.null(permit_ct)) {
  city <- city |> left_join(permit_ct, by = "GEOID") |>
    mutate(permit_count = coalesce(permit_count, 0))
}

say_step("Feature coverage across ", fmt_int(nrow(city)), " tracts:")
say_kv("tracts w/ any violation", fmt_int(sum(city$violation_count > 0)))
if (!is.null(permit_ct)) say_kv("tracts w/ any permit", fmt_int(sum(city$permit_count > 0)))
say_kv("tracts w/ any inspection", fmt_int(sum(!is.na(city$inspection_mean))))
saverds(city, "city_features.rds")
say_done("02")
