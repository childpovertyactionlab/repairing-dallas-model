# =============================================================================
# 03_boundary_adjust.R - Stage 1c: clip tracts to the City of Dallas boundary
# and adjust housing-unit counts proportionally (the report's "adjust
# households as a proportion" step). Then finalize the tract feature table:
# assemble ACS + city features, compute permit/violation DENSITIES on adjusted
# units, and flag which tracts are (partly) inside the city.
# Output: in-memory `tract_features.rds` object
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root

say_head("03", "Boundary adjustment + feature assembly")
say_step("Clipping MSA tracts to the City of Dallas boundary")
tracts <- get_tracts_sf()
city   <- get_city_sf()

# --- area fraction of each tract inside the city -----------------------------
tr_p   <- st_transform(tracts, CRS_PROJ)
city_p <- st_union(st_transform(city, CRS_PROJ))
tr_p$area_total <- as.numeric(st_area(tr_p))
inter <- suppressWarnings(st_intersection(tr_p, city_p))
inter$area_in <- as.numeric(st_area(inter))
area_in <- st_drop_geometry(inter) |>
  group_by(GEOID) |> summarise(area_in = sum(area_in), .groups = "drop")

adj <- st_drop_geometry(tr_p) |>
  select(GEOID, area_total) |>
  left_join(area_in, by = "GEOID") |>
  mutate(area_in = coalesce(area_in, 0),
         area_frac_in_city = pmin(1, area_in / area_total),
         in_city = area_frac_in_city > 0.01)   # >1% inside counts as a city tract

say_kv("city tracts (>1% inside)", paste0(fmt_int(sum(adj$in_city)), " of ", fmt_int(nrow(adj))))

# --- assemble features -------------------------------------------------------
say_step("Assembling ACS + city features and computing violation/permit densities on adjusted units")
acs      <- loadrds("acs_features.rds")
cityfeat <- loadrds("city_features.rds")

tract_features <- acs |>
  left_join(adj |> select(GEOID, area_frac_in_city, in_city), by = "GEOID") |>
  mutate(
    area_frac_in_city = coalesce(area_frac_in_city, 0),
    in_city = coalesce(in_city, FALSE),
    adjusted_units = total_housing_units * area_frac_in_city
  ) |>
  left_join(cityfeat |> select(GEOID, violation_count, inspection_mean,
                               dplyr::any_of("permit_count")), by = "GEOID") |>
  mutate(
    violation_count = coalesce(violation_count, 0),
    violation_density = ifelse(in_city & adjusted_units > 0,
                               violation_count / adjusted_units, NA_real_)
  )

# permit_density only if permits are enabled (permit_count present)
if ("permit_count" %in% names(tract_features)) {
  tract_features <- tract_features |>
    mutate(permit_count = coalesce(permit_count, 0),
           permit_density = ifelse(in_city & adjusted_units > 0,
                                   permit_count / adjusted_units, NA_real_))
}

say_kv("MSA tracts total", fmt_int(nrow(tract_features)))
say_kv("in-city tracts", fmt_int(sum(tract_features$in_city)))
say_kv("adjusted city units", fmt_int(sum(tract_features$adjusted_units[tract_features$in_city])))

saverds(tract_features, "tract_features.rds")
say_done("03")
